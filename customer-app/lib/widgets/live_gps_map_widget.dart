import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';
import 'nori_mobile_web_overlays.dart';

part 'live_gps_map_painters_and_pins.dart';

/// Notifies `MaterialApp.builder` on Web to temporarily expand out of the 430px
/// phone preview frame to 100% full browser viewport while Fullscreen Map is open.
final ValueNotifier<bool> noriCustomerMapFullscreen = ValueNotifier<bool>(false);

/// Interactive Real Street Map & OSRM Road Route Widget (`SCR_CUS_005`):
/// Renders OpenStreetMap street tiles, multi-engine dual driving routes,
/// interactive drag/pan, zoom & fullscreen view, `🟢` pickup & `🏁` drop-off pins,
/// `🚘` live vehicle marker moving along the actual road, and Google Maps launcher.
class LiveGpsMapWidget extends StatefulWidget {
  const LiveGpsMapWidget({
    super.key,
    required this.lang,
    required this.plate,
    required this.posStep,
    required this.needSubstitute,
    required this.onRefreshGps,
    this.routeText = '',
    this.fallbackRouteVi = '',
    this.mapsUrl = '',
    this.branch = 'HN',
    this.tripStep = 'pickup',
    this.onOpenExternalMapToast,
    this.isFullscreen = false,
    this.initialRouteIndex = 0,
    this.onRouteIndexChanged,
    this.onCloseFullscreen,
    this.hideExternalMapsChip = false,
  });

  final AppLang lang;
  final String plate;
  final int posStep;
  final bool needSubstitute;
  final VoidCallback onRefreshGps;
  final String routeText;
  final String fallbackRouteVi;
  final String mapsUrl;
  final String branch;
  final String tripStep;
  final ValueChanged<String>? onOpenExternalMapToast;
  final bool isFullscreen;
  final int initialRouteIndex;
  final ValueChanged<int>? onRouteIndexChanged;
  final VoidCallback? onCloseFullscreen;
  final bool hideExternalMapsChip;

  @override
  State<LiveGpsMapWidget> createState() => _LiveGpsMapWidgetState();
}

class _LiveGpsMapWidgetState extends State<LiveGpsMapWidget> {
  void _rebuildMapState(VoidCallback fn) => setState(fn);

  late ResolvedTripStops _stops;
  late DrivingRouteGeometry _approachRoute;
  List<DrivingRouteGeometry> _routeOptions = const [];
  int _selectedRouteIndex = 0;

  LatLngPoint? _userCenter;
  int? _userZoom;
  int _pinchStartZoom = 13;
  String _routeKey = '';
  String? _hoveredMarkerId;
  String? _tappedMarkerId;
  bool _panDidMove = false;

  DrivingRouteGeometry get _serviceRoute =>
      _routeOptions[_selectedRouteIndex.clamp(0, _routeOptions.length - 1)];

  DrivingRouteGeometry? get _alternateRoute => _routeOptions.length > 1
      ? _routeOptions[_selectedRouteIndex == 0 ? 1 : 0]
      : null;

  @override
  void initState() {
    super.initState();
    NoriRouteMapEngine.mapModeNotifier.addListener(_onMapModeChanged);
    _syncStopsAndLoadRoute(resetCamera: true);
  }

  @override
  void dispose() {
    NoriRouteMapEngine.mapModeNotifier.removeListener(_onMapModeChanged);
    super.dispose();
  }

  void _onMapModeChanged() {
    if (!mounted) return;
    _syncStopsAndLoadRoute(resetCamera: false);
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant LiveGpsMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextKey =
        '${widget.fallbackRouteVi}|${widget.routeText}|${widget.mapsUrl}|${widget.branch}';
    if (nextKey != _routeKey) {
      _syncStopsAndLoadRoute(resetCamera: true);
    }
  }

  void _syncStopsAndLoadRoute({required bool resetCamera}) {
    _routeKey =
        '${widget.fallbackRouteVi}|${widget.routeText}|${widget.mapsUrl}|${widget.branch}';
    _stops = NoriRouteMapEngine.resolveTripStops(
      routeText: widget.routeText,
      fallbackRouteVi: widget.fallbackRouteVi,
      mapsUrl: widget.mapsUrl,
      branch: widget.branch,
    );
    _approachRoute = NoriRouteMapEngine.buildFallbackGeometry([
      _stops.approachStart,
      _stops.pickup,
    ]);
    _routeOptions =
        NoriRouteMapEngine.buildFallbackRouteOptions(_stops.serviceWaypoints);
    _selectedRouteIndex =
        widget.initialRouteIndex.clamp(0, _routeOptions.length - 1);

    if (resetCamera) {
      _userCenter = null;
      _userZoom = null;
      _hoveredMarkerId = null;
      _tappedMarkerId = null;
    }

    if (!isFlutterTestEnv) {
      final capturedKey = _routeKey;
      unawaited(_loadOsrmGeometry(capturedKey));
    }
  }

  Future<void> _loadOsrmGeometry(String expectedKey) async {
    if (_stops.hasUnresolvedStops) {
      final geocodedStops = await NoriRouteMapEngine.resolveTripStopsAsync(
        routeText: widget.routeText,
        fallbackRouteVi: widget.fallbackRouteVi,
        mapsUrl: widget.mapsUrl,
        branch: widget.branch,
      );
      if (!mounted || _routeKey != expectedKey) return;
      setState(() {
        _stops = geocodedStops;
        _approachRoute = NoriRouteMapEngine.buildFallbackGeometry([
          _stops.approachStart,
          _stops.pickup,
        ]);
        _routeOptions = NoriRouteMapEngine.buildFallbackRouteOptions(
          _stops.serviceWaypoints,
        );
      });
    }

    final approachFuture = NoriRouteMapEngine.fetchDrivingRoute([
      _stops.approachStart,
      _stops.pickup,
    ]);
    final optionsFuture =
        NoriRouteMapEngine.fetchDrivingRouteOptions(_stops.serviceWaypoints);
    final approachRes = await approachFuture;
    final optionsRes = await optionsFuture;
    if (!mounted || _routeKey != expectedKey) return;
    setState(() {
      _approachRoute = approachRes;
      if (optionsRes.isNotEmpty) {
        _routeOptions = optionsRes;
        if (_selectedRouteIndex >= _routeOptions.length) {
          _selectedRouteIndex = 0;
        }
      }
    });
  }

  void _selectRouteOption(int index) {
    if (index < 0 ||
        index >= _routeOptions.length ||
        index == _selectedRouteIndex) {
      return;
    }
    setState(() {
      _selectedRouteIndex = index;
      _userCenter = null;
      _userZoom = null;
    });
    widget.onRouteIndexChanged?.call(index);
  }

  Future<void> _openFullscreenMap(BuildContext context) async {
    if (widget.isFullscreen) return;
    pushWebInAppHistoryGuard();
    noriCustomerMapFullscreen.value = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (routeCtx) {
            final scopeStore = routeCtx
                .dependOnInheritedWidgetOfExactType<CustomerStoreScope>()
                ?.notifier;
            final liveLang = scopeStore?.lang ?? widget.lang;
            final livePosStep = scopeStore?.gpsPosStep ?? widget.posStep;
            return Scaffold(
              key: const Key('dlg_cus_fullscreen_map'),
              backgroundColor: NoriTheme.surface,
              body: SafeArea(
                child: LiveGpsMapWidget(
                  lang: liveLang,
                  plate: widget.plate,
                  posStep: livePosStep,
                  needSubstitute: widget.needSubstitute,
                  onRefreshGps: widget.onRefreshGps,
                  routeText: widget.routeText,
                  fallbackRouteVi: widget.fallbackRouteVi,
                  mapsUrl: widget.mapsUrl,
                  branch: widget.branch,
                  tripStep: widget.tripStep,
                  onOpenExternalMapToast: widget.onOpenExternalMapToast,
                  isFullscreen: true,
                  initialRouteIndex: _selectedRouteIndex,
                  onRouteIndexChanged: _selectRouteOption,
                ),
              ),
            );
          },
        ),
      );
    } finally {
      noriCustomerMapFullscreen.value = false;
    }
  }

  /// Resolves vehicle phase & progress along actual road geometry:
  /// Steps 0..1: approaching pickup; Step 2: arrived at pickup; Steps 3..4: cruising to destination.
  ({
    LatLngPoint carPos,
    List<LatLngPoint> approachPoly,
    List<LatLngPoint> traveledPoly,
    List<LatLngPoint> activePoly,
    String statusLeft,
    String statusRight,
    bool showPickupApproachFocus,
  }) _computeVehicleState() {
    final lang = widget.lang;
    if (widget.needSubstitute) {
      return (
        carPos: _stops.pickup,
        approachPoly: const <LatLngPoint>[],
        traveledPoly: const <LatLngPoint>[],
        activePoly: _serviceRoute.points,
        statusLeft: bi(
          lang,
          'Đang chờ điều phối gán xe thay thế (BU)',
          '代替車両（BU）の割当待ち',
          'Awaiting substitute vehicle (BU)',
        ),
        statusRight: '${_serviceRoute.distanceKm.toStringAsFixed(1)} km',
        showPickupApproachFocus: false,
      );
    }

    final stepLower = widget.tripStep.toLowerCase();
    if (widget.posStep == 0 && stepLower == 'waiting') {
      final approachKm = math.max(0.3, _approachRoute.distanceKm);
      return (
        carPos: _stops.approachStart,
        approachPoly: _approachRoute.points,
        traveledPoly: const <LatLngPoint>[],
        activePoly: _serviceRoute.points,
        statusLeft: bi(
          lang,
          '⏳ Chưa đón · Cách điểm đón ${approachKm.toStringAsFixed(1)} km',
          '⏳ 未迎車 · 迎車地まで ${approachKm.toStringAsFixed(1)} km',
          '⏳ Not picked up · Pickup ${approachKm.toStringAsFixed(1)} km away',
        ),
        statusRight:
            '${_serviceRoute.distanceKm.toStringAsFixed(1)} km · ~${_serviceRoute.durationMinutes}m',
        showPickupApproachFocus: false,
      );
    }

    int stage;
    if (widget.posStep > 0) {
      stage = widget.posStep % 5;
    } else if (stepLower == 'done') {
      stage = 4;
    } else if (stepLower == 'onboard') {
      stage = 3;
    } else {
      stage = 0;
    }

    if (stage == 0 || stage == 1) {
      final frac = stage == 0 ? 0.25 : 0.68;
      final sample =
          NoriRouteMapEngine.sampleAlongPolyline(_approachRoute.points, frac);
      final remKm = math.max(0.3, sample.remainingKm);
      final etaMin = math.max(1, (remKm / 26.0 * 60.0).round());
      final routeKmTxt = _serviceRoute.distanceKm.toStringAsFixed(1);
      final optTag = _selectedRouteIndex == 0
          ? bi(lang, 'Tối ưu', '最適', 'Optimal')
          : bi(lang, 'Tuyến 2', 'ルート2', 'Option 2');
      return (
        carPos: sample.position,
        approachPoly: sample.remaining,
        traveledPoly: const <LatLngPoint>[],
        activePoly: _serviceRoute.points,
        statusLeft: bi(
          lang,
          'Xe tới đón (${remKm.toStringAsFixed(1)} km · ~${etaMin}p) · $optTag $routeKmTxt km',
          '迎車中（残り ${remKm.toStringAsFixed(1)} km · ~$etaMin分）· $optTag $routeKmTxt km',
          'Approaching (${remKm.toStringAsFixed(1)} km · ~${etaMin}m) · $optTag $routeKmTxt km',
        ),
        statusRight:
            '~${_serviceRoute.durationMinutes} ${bi(lang, 'phút', '分', 'min')}',
        showPickupApproachFocus: false,
      );
    } else if (stage == 2) {
      return (
        carPos: _stops.pickup,
        approachPoly: const <LatLngPoint>[],
        traveledPoly: const <LatLngPoint>[],
        activePoly: _serviceRoute.points,
        statusLeft: bi(
          lang,
          '✅ Xe đã tới điểm đón · Lộ trình ${_serviceRoute.distanceKm.toStringAsFixed(1)} km',
          '✅ 迎車地点に到着 · ルート ${_serviceRoute.distanceKm.toStringAsFixed(1)} km',
          '✅ Arrived at pickup · Route ${_serviceRoute.distanceKm.toStringAsFixed(1)} km',
        ),
        statusRight:
            '~${_serviceRoute.durationMinutes} ${bi(lang, 'phút', '分', 'min')}',
        showPickupApproachFocus: false,
      );
    } else if (stage == 3) {
      final sample = NoriRouteMapEngine.sampleAlongPolyline(
        _serviceRoute.points,
        0.52,
        reportedTotalKm: _serviceRoute.distanceKm,
      );
      final etaMin =
          math.max(2, (_serviceRoute.durationMinutes * 0.48).round());
      return (
        carPos: sample.position,
        approachPoly: const <LatLngPoint>[],
        traveledPoly: sample.traveled,
        activePoly: sample.remaining,
        statusLeft: bi(
          lang,
          '🛣️ Đang di chuyển (${_serviceRoute.distanceKm.toStringAsFixed(1)} km) · còn ${sample.remainingKm.toStringAsFixed(1)} km',
          '🛣️ 走行中（${_serviceRoute.distanceKm.toStringAsFixed(1)} km）· 残り ${sample.remainingKm.toStringAsFixed(1)} km',
          '🛣️ En route (${_serviceRoute.distanceKm.toStringAsFixed(1)} km) · ${sample.remainingKm.toStringAsFixed(1)} km left',
        ),
        statusRight: '~$etaMin ${bi(lang, 'phút', '分', 'min')}',
        showPickupApproachFocus: false,
      );
    } else {
      return (
        carPos: _stops.dropoff,
        approachPoly: const <LatLngPoint>[],
        traveledPoly: _serviceRoute.points,
        activePoly: <LatLngPoint>[_stops.dropoff],
        statusLeft: bi(
          lang,
          '🏁 Đã tới điểm đến (${_serviceRoute.distanceKm.toStringAsFixed(1)} km)',
          '🏁 目的地に到着しました（${_serviceRoute.distanceKm.toStringAsFixed(1)} km）',
          '🏁 Arrived at destination (${_serviceRoute.distanceKm.toStringAsFixed(1)} km)',
        ),
        statusRight: bi(lang, 'Hoàn tất', '完了', 'Arrived'),
        showPickupApproachFocus: false,
      );
    }
  }

  Future<void> _handleOpenGoogleMaps() async {
    NoriCustomerWebMapContext.setNext(
      NoriCustomerWebMapHint(
        routeText: widget.routeText,
        fallbackRouteVi: widget.fallbackRouteVi,
        branch: widget.branch,
        plate: widget.plate,
        tripStep: widget.tripStep,
        posStep: widget.posStep,
        routeIndex: _selectedRouteIndex,
      ),
    );
    final url = _stops.googleMapsDirectionsUrlFor(_serviceRoute);
    final opened = openExternalUrl(url);
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: url));
      widget.onOpenExternalMapToast?.call(
        bi(
          widget.lang,
          '📋 Đã sao chép link chỉ đường Google Maps.',
          '📋 Googleマップ経路URLをコピーしました。',
          '📋 Google Maps directions URL copied.',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang;
    final vehState = _computeVehicleState();
    final altRoute = _alternateRoute;

    final allBoundsPts = <LatLngPoint>[
      ..._serviceRoute.points,
      if (altRoute != null) ...altRoute.points,
      vehState.carPos,
      _stops.pickup,
      ..._stops.midWaypoints,
      _stops.dropoff,
    ];

    final isFull = widget.isFullscreen;
    final ctrlWidth = isFull ? 38.0 : 28.0;
    final ctrlHeight = isFull ? 34.0 : 26.0;

    final mapViewport = ClipRect(
      clipBehavior: Clip.hardEdge,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final vw = constraints.maxWidth;
          final vh = constraints.maxHeight;
          final autoFit = MercatorProjection.fitBounds(
            allBoundsPts,
            viewportWidth: vw,
            viewportHeight: vh,
            padding: isFull ? 64.0 : 46.0,
            maxZoom: isFull ? 16 : 15,
          );
          final zoom = (_userZoom ?? autoFit.zoom).clamp(7, 17);
          final zDouble = zoom.toDouble();
          final center = _userCenter ?? autoFit.center;
          final centerWx =
              MercatorProjection.lonToWorldX(center.lng, zDouble);
          final centerWy =
              MercatorProjection.latToWorldY(center.lat, zDouble);

          Offset project(LatLngPoint p) {
            final wx = MercatorProjection.lonToWorldX(p.lng, zDouble);
            final wy = MercatorProjection.latToWorldY(p.lat, zDouble);
            return Offset(
              vw / 2.0 + (wx - centerWx),
              vh / 2.0 + (wy - centerWy),
            );
          }

          final pickupPx = project(_stops.pickup);
          final dropoffPx = project(_stops.dropoff);
          final carPx = project(vehState.carPos);
          final approachOffsets = vehState.approachPoly.map(project).toList();
          final traveledOffsets = vehState.traveledPoly.map(project).toList();
          final activeOffsets = vehState.activePoly.map(project).toList();
          final carHeadingRad = _computeCarHeadingRad(
            approachOffsets.length >= 2 ? approachOffsets : activeOffsets,
            traveledOffsets,
          );

          final markerEntries = <_MapMarkerMeta>[
            for (var i = 0; i < _stops.midWaypoints.length; i++)
              _MapMarkerMeta(
                id: 'wp_$i',
                pos: project(_stops.midWaypoints[i]),
                accentColor: const Color(0xFFD97706),
                title:
                    '🟠 ${bi(lang, 'Điểm đi qua', '経由地', 'Waypoint')} ${i + 1}',
                subtitle: (i < _stops.midLabels.length &&
                        _stops.midLabels[i].trim().isNotEmpty)
                    ? _stops.midLabels[i].trim()
                    : '${bi(lang, 'Điểm dừng', '経由', 'Stop')} ${i + 1}',
              ),
            _MapMarkerMeta(
              id: 'pickup',
              pos: pickupPx,
              accentColor: const Color(0xFF15803D),
              title: '🟢 ${bi(lang, 'Điểm đón', '迎車地点', 'Pickup')}',
              subtitle: _stops.pickupLabel,
            ),
            _MapMarkerMeta(
              id: 'dropoff',
              pos: dropoffPx,
              accentColor: const Color(0xFFDC2626),
              title: '🏁 ${bi(lang, 'Điểm đến', '目的地', 'Drop-off')}',
              subtitle: _stops.dropoffLabel,
            ),
            if (!widget.needSubstitute)
              _MapMarkerMeta(
                id: 'car',
                pos: carPx,
                accentColor: const Color(0xFF2563EB),
                title:
                    '🚘 ${widget.plate.isNotEmpty ? widget.plate : 'NORI'}',
                subtitle: '${vehState.statusLeft} · ${vehState.statusRight}',
              ),
          ];

          final activeMarkerId = _hoveredMarkerId ?? _tappedMarkerId;
          _MapMarkerMeta? activeCalloutMeta;
          if (activeMarkerId != null) {
            for (final m in markerEntries) {
              if (m.id == activeMarkerId) {
                activeCalloutMeta = m;
                break;
              }
            }
          }

          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              // Interactive pan + pinch-to-zoom map canvas (wins arena over outer vertical scroll)
              Positioned.fill(
                child: Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent) {
                      final delta = event.scrollDelta.dy < 0 ? 1 : -1;
                      final nextZ = (zoom + delta).clamp(7, 17);
                      if (nextZ != zoom) {
                        setState(() {
                          _userCenter = center;
                          _userZoom = nextZ;
                        });
                      }
                    }
                  },
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    gestures: <Type, GestureRecognizerFactory>{
                      _EagerMapScaleGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                              _EagerMapScaleGestureRecognizer>(
                        _EagerMapScaleGestureRecognizer.new,
                        (_EagerMapScaleGestureRecognizer instance) {
                          instance
                            ..onStart = (_) {
                              _pinchStartZoom = zoom;
                              _panDidMove = false;
                            }
                            ..onUpdate = (ScaleUpdateDetails details) {
                              if (details.focalPointDelta.distance > 2.5 ||
                                  (details.scale - 1.0).abs() > 0.04) {
                                _panDidMove = true;
                              }
                              var nextZoom = zoom;
                              if (details.pointerCount >= 2 &&
                                  (details.scale - 1.0).abs() > 0.12) {
                                final zDelta =
                                    (math.log(details.scale) / math.ln2)
                                        .round();
                                nextZoom =
                                    (_pinchStartZoom + zDelta).clamp(7, 17);
                              }
                              final nextWx =
                                  centerWx - details.focalPointDelta.dx;
                              final nextWy =
                                  centerWy - details.focalPointDelta.dy;
                              setState(() {
                                _userZoom = nextZoom;
                                _userCenter = LatLngPoint(
                                  MercatorProjection.worldYToLat(
                                          nextWy, zDouble)
                                      .clamp(-84.0, 84.0),
                                  MercatorProjection.worldXToLon(
                                          nextWx, zDouble)
                                      .clamp(-179.9, 179.9),
                                );
                              });
                            }
                            ..onEnd = (_) {
                              if (!_panDidMove && _tappedMarkerId != null) {
                                setState(() => _tappedMarkerId = null);
                              }
                            };
                        },
                      ),
                    },
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        // Base background & Real OpenStreetMap Street Tiles
                        Positioned.fill(
                          child: ColoredBox(
                            color: const Color(0xFFE8EEF5),
                            child: _SlippyTileLayer(
                              viewportWidth: vw,
                              viewportHeight: vh,
                              zoom: zoom,
                              centerWorldX: centerWx,
                              centerWorldY: centerWy,
                            ),
                          ),
                        ),

                        // Real Road Route Polyline Overlay (Alternative Option + Selected Corridor + Traveled + Active + Chevrons)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _RealRoutePolylinePainter(
                                alternateOffsets: altRoute != null
                                    ? altRoute.points.map(project).toList()
                                    : const <Offset>[],
                                approachOffsets: approachOffsets,
                                selectedFullOffsets:
                                    _serviceRoute.points.map(project).toList(),
                                traveledOffsets: traveledOffsets,
                                activeOffsets: activeOffsets,
                                primaryColor: _serviceRoute.isTrafficJam
                                    ? const Color(0xFFDC2626)
                                    : (_serviceRoute.isSlowTraffic
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF2563EB)),
                                casingColor: _serviceRoute.isTrafficJam
                                    ? const Color(0xFF7F1D1D)
                                    : (_serviceRoute.isSlowTraffic
                                        ? const Color(0xFF78350F)
                                        : const Color(0xFF1E3A8A)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Compact Interactive Stop Pins (Waypoints 1..N, Pickup A, Drop-off B)
              for (var i = 0; i < _stops.midWaypoints.length; i++)
                _buildInteractiveMarker(
                  markerId: 'wp_$i',
                  markerKey: Key('pin_cus_map_wp_$i'),
                  pos: project(_stops.midWaypoints[i]),
                  vw: vw,
                  vh: vh,
                  hitSize: 20,
                  tooltip:
                      '${bi(lang, 'Điểm đi qua', '経由地', 'Waypoint')} ${i + 1}: ${(i < _stops.midLabels.length && _stops.midLabels[i].trim().isNotEmpty) ? _stops.midLabels[i].trim() : '${i + 1}'}',
                  child: _RouteEndpointPin(
                    shortCode: '${i + 1}',
                    bgColor: const Color(0xFFD97706),
                    diameter: 18,
                    highlighted: activeMarkerId == 'wp_$i',
                  ),
                ),

              _buildInteractiveMarker(
                markerId: 'pickup',
                markerKey: const Key('pin_cus_map_pickup'),
                pos: pickupPx,
                vw: vw,
                vh: vh,
                hitSize: 22,
                tooltip:
                    '${bi(lang, 'Điểm đón', '迎車地点', 'Pickup')}: ${_stops.pickupLabel}',
                child: _RouteEndpointPin(
                  shortCode: 'A',
                  bgColor: const Color(0xFF15803D),
                  diameter: 20,
                  highlighted: activeMarkerId == 'pickup',
                ),
              ),

              _buildInteractiveMarker(
                markerId: 'dropoff',
                markerKey: const Key('pin_cus_map_dropoff'),
                pos: dropoffPx,
                vw: vw,
                vh: vh,
                hitSize: 22,
                tooltip:
                    '${bi(lang, 'Điểm đến', '目的地', 'Drop-off')}: ${_stops.dropoffLabel}',
                child: _RouteEndpointPin(
                  shortCode: 'B',
                  bgColor: const Color(0xFFDC2626),
                  diameter: 20,
                  highlighted: activeMarkerId == 'dropoff',
                ),
              ),

              // Sleek Top-Down Rotated Car Icon on Road (Hover or Tap reveals Plate & Live Status)
              if (!widget.needSubstitute)
                _buildInteractiveMarker(
                  markerId: 'car',
                  markerKey: const Key('pin_cus_map_car'),
                  pos: carPx,
                  vw: vw,
                  vh: vh,
                  hitSize: 24,
                  tooltip:
                      '🚘 ${widget.plate.isNotEmpty ? widget.plate : 'NORI'} · ${vehState.statusLeft}',
                  child: _VehicleLivePin(
                    headingRad: carHeadingRad,
                    bodyColor: const Color(0xFF2563EB),
                    highlighted: activeMarkerId == 'car',
                  ),
                ),

              // Floating Hover / Tap Info Callout Bubble
              if (activeCalloutMeta != null)
                _buildMarkerCallout(
                  meta: activeCalloutMeta,
                  vw: vw,
                  vh: vh,
                ),

              // Dual On-Map Route Badges: Highlighted Selected Route Pill + Separated Alternative Route Pill
              if (_serviceRoute.points.length >= 2)
                Positioned.fill(
                  child: Builder(
                    builder: (_) {
                      final anchors =
                          NoriRouteMapEngine.computeSeparatedRouteAnchors(
                        _serviceRoute,
                        altRoute,
                      );
                      final unit = bi(lang, 'p', '分', 'm');
                      final selIcon = _selectedRouteIndex == 0 ? '⚡' : '🔀';
                      final selMidPx = project(anchors.selectedAnchor);
                      final altRawPx = anchors.alternateAnchor != null
                          ? project(anchors.alternateAnchor!)
                          : null;
                      final maxRight = math.max(12.0, vw - 142.0);
                      final maxBottom = math.max(12.0, vh - 72.0);
                      final selBiasX = (altRawPx != null &&
                              (selMidPx.dx - altRawPx.dx).abs() >= 6.0)
                          ? (selMidPx.dx <= altRawPx.dx ? -82.0 : -20.0)
                          : -54.0;
                      var selLeft = (selMidPx.dx + selBiasX)
                          .clamp(8.0, maxRight)
                          .toDouble();
                      var selTop =
                          (selMidPx.dy - 13.0).clamp(8.0, maxBottom).toDouble();

                      Widget? altChip;
                      if (altRoute != null && altRawPx != null) {
                        final altIdx = _selectedRouteIndex == 0 ? 1 : 0;
                        final altIcon = altIdx == 0 ? '⚡' : '🔀';
                        final altMidPx = altRawPx;
                        final altBiasX =
                            (altMidPx.dx - selMidPx.dx).abs() >= 6.0
                                ? (altMidPx.dx >= selMidPx.dx ? -16.0 : -76.0)
                                : -46.0;
                        var altLeft = (altMidPx.dx + altBiasX)
                            .clamp(8.0, maxRight)
                            .toDouble();
                        var altTop = (altMidPx.dy - 12.0)
                            .clamp(8.0, maxBottom)
                            .toDouble();

                        // Keep alt pill clear of Pickup (A) & Dropoff (B) pins
                        for (final pinPx in [dropoffPx, pickupPx]) {
                          if ((pinPx.dx - (altLeft + 46.0)).abs() < 56.0 &&
                              (pinPx.dy - (altTop + 11.0)).abs() < 22.0) {
                            altTop = (altTop + 22.0 <= maxBottom)
                                ? altTop + 22.0
                                : math.max(8.0, altTop - 22.0);
                          }
                        }

                        // Prevent screen-space collision so unselected pill never covers selected route pill
                        if ((altLeft - selLeft).abs() < 104.0 &&
                            (altTop - selTop).abs() < 27.0) {
                          if (selTop <= altTop) {
                            selTop = math.max(8.0, selTop - 14.0);
                            altTop = math.min(maxBottom, selTop + 28.0);
                          } else {
                            altTop = math.max(8.0, altTop - 14.0);
                            selTop = math.min(maxBottom, altTop + 28.0);
                          }
                        }

                        if (altMidPx.dx >= 12 &&
                            altMidPx.dx <= vw - 24 &&
                            altMidPx.dy >= 12 &&
                            altMidPx.dy <= vh - 36) {
                          altChip = Positioned(
                            left: altLeft,
                            top: altTop,
                            child: InkWell(
                              key: const Key('chip_alt_route_map'),
                              onTap: () => _selectRouteOption(altIdx),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: const Color(0xFF94A3B8),
                                    width: 1.1,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x220F172A),
                                      blurRadius: 4,
                                      offset: Offset(0, 1.5),
                                    ),
                                  ],
                                ),
                                child: Text(
                                  '$altIcon ${altRoute.distanceKm.toStringAsFixed(1)}km · ~${altRoute.durationMinutes}$unit',
                                  style: const TextStyle(
                                    fontSize: 9.3,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }
                      }

                      final showSel = selMidPx.dx >= 8 &&
                          selMidPx.dx <= vw - 16 &&
                          selMidPx.dy >= 8 &&
                          selMidPx.dy <= vh - 30;

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ?altChip,
                          if (showSel)
                            Positioned(
                              left: selLeft,
                              top: selTop,
                              child: IgnorePointer(
                                child: Container(
                                  key: const Key('chip_active_route_map'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _serviceRoute.isTrafficJam
                                        ? const Color(0xFFDC2626)
                                        : (_serviceRoute.isSlowTraffic
                                            ? const Color(0xFFD97706)
                                            : const Color(0xFF1D4ED8)),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 1.4,
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x380F172A),
                                        blurRadius: 6,
                                        offset: Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Text(
                                    '$selIcon ${_serviceRoute.distanceKm.toStringAsFixed(1)}km · ~${_serviceRoute.durationMinutes}$unit${_serviceRoute.congestionDelayMinutes > 0 ? ' · 🚦+${_serviceRoute.congestionDelayMinutes}$unit' : ''} ✓',
                                    style: const TextStyle(
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),

              // Top-right Zoom, Vehicle Focus, Fit & Fullscreen Controls
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: NoriTheme.border),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1F0F172A),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MapCtrlIconBtn(
                        label: '＋',
                        tooltip: bi(lang, 'Phóng to', '拡大', 'Zoom in'),
                        width: ctrlWidth,
                        height: ctrlHeight,
                        onTap: () {
                          setState(() {
                            _userCenter = center;
                            _userZoom = (zoom + 1).clamp(7, 17);
                          });
                        },
                      ),
                      const Divider(height: 1, color: Color(0xFFE2E8F0)),
                      _MapCtrlIconBtn(
                        label: '－',
                        tooltip: bi(lang, 'Thu nhỏ', '縮小', 'Zoom out'),
                        width: ctrlWidth,
                        height: ctrlHeight,
                        onTap: () {
                          setState(() {
                            _userCenter = center;
                            _userZoom = (zoom - 1).clamp(7, 17);
                          });
                        },
                      ),
                      if (!widget.needSubstitute) ...[
                        const Divider(height: 1, color: Color(0xFFE2E8F0)),
                        _MapCtrlIconBtn(
                          btnKey: const Key('btn_cus_map_focus_car'),
                          label: '🚘',
                          tooltip: bi(
                            lang,
                            'Theo dõi xe',
                            '車両位置へ移動',
                            'Focus vehicle',
                          ),
                          width: ctrlWidth,
                          height: ctrlHeight,
                          onTap: () {
                            setState(() {
                              _userCenter = vehState.carPos;
                              _userZoom = 15;
                            });
                          },
                        ),
                      ],
                      const Divider(height: 1, color: Color(0xFFE2E8F0)),
                      _MapCtrlIconBtn(
                        label: '🎯',
                        tooltip:
                            bi(lang, 'Toàn lộ trình', '全体表示', 'Fit route'),
                        width: ctrlWidth,
                        height: ctrlHeight,
                        onTap: () {
                          setState(() {
                            _userCenter = null;
                            _userZoom = null;
                          });
                        },
                      ),
                      const Divider(height: 1, color: Color(0xFFE2E8F0)),
                      _MapCtrlIconBtn(
                        btnKey: Key(
                          isFull
                              ? 'btn_cus_map_collapse_icon'
                              : 'btn_cus_map_expand_icon',
                        ),
                        iconData: isFull
                            ? Icons.close_fullscreen_rounded
                            : Icons.open_in_full_rounded,
                        tooltip: isFull
                            ? bi(
                                lang,
                                'Thoát toàn màn hình',
                                '全画面を閉じる',
                                'Exit fullscreen',
                              )
                            : bi(
                                lang,
                                'Phóng to toàn màn hình',
                                '全画面で地図を表示',
                                'Fullscreen map',
                              ),
                        width: ctrlWidth,
                        height: ctrlHeight,
                        onTap: () {
                          if (isFull) {
                            if (widget.onCloseFullscreen != null) {
                              widget.onCloseFullscreen!();
                            } else {
                              Navigator.of(context).maybePop();
                            }
                          } else {
                            _openFullscreenMap(context);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),

              // Top-left Active Map Mode Pill (shown when Option 2 / Option 3 is active)
              if (NoriRouteMapEngine.mapModeNotifier.value.isCommercialMode)
                Positioned(
                  top: 8,
                  left: 8,
                  child: IgnorePointer(
                    child: Container(
                      key: const Key('badge_cus_active_map_mode'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: NoriRouteMapEngine
                                .mapModeNotifier.value.trafficAwareActive
                            ? const Color(0xFFFEF3C7).withValues(alpha: 0.96)
                            : const Color(0xFFEFF6FF).withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: NoriRouteMapEngine
                                  .mapModeNotifier.value.trafficAwareActive
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF3B82F6),
                        ),
                      ),
                      child: Text(
                        NoriRouteMapEngine
                            .mapModeNotifier.value
                            .badgeForLangCode(
                              switch (lang) {
                                AppLang.ja => 'ja',
                                AppLang.en => 'en',
                                AppLang.vi => 'vi',
                              },
                            ),
                        style: TextStyle(
                          fontSize: 9.2,
                          fontWeight: FontWeight.w800,
                          color: NoriRouteMapEngine
                                  .mapModeNotifier.value.trafficAwareActive
                              ? const Color(0xFF92400E)
                              : const Color(0xFF1E3A8A),
                        ),
                      ),
                    ),
                  ),
                ),

              // Map attribution subtle badge
              Positioned(
                right: 8,
                bottom: 48,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.84),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      NoriRouteMapEngine.mapModeNotifier.value.attribution,
                      style: const TextStyle(
                        fontSize: 8.5,
                        color: Color(0xFF475569),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),

              // Bottom Dark ETA Overlay Bar
              Positioned(
                left: 10,
                right: 10,
                bottom: 8,
                child: IgnorePointer(
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: isFull ? 14 : 11,
                      vertical: isFull ? 10 : 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            vehState.statusLeft,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: isFull ? 12.5 : 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          vehState.statusRight,
                          style: TextStyle(
                            color: const Color(0xFF38BDF8),
                            fontSize: isFull ? 13 : 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: NoriTheme.surface,
        borderRadius: isFull ? BorderRadius.zero : BorderRadius.circular(12),
        border: isFull ? null : Border.all(color: NoriTheme.border),
        boxShadow: isFull ? null : NoriTheme.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Header bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                if (isFull) ...[
                  OutlinedButton.icon(
                    key: const Key('btn_cus_map_exit_fullscreen'),
                    onPressed: () {
                      if (widget.onCloseFullscreen != null) {
                        widget.onCloseFullscreen!();
                      } else {
                        Navigator.of(context).maybePop();
                      }
                    },
                    icon: const Icon(Icons.close_fullscreen_rounded, size: 15),
                    label: Text(
                      bi(lang, 'Thu nhỏ', '縮小', 'Collapse'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      minimumSize: const Size(0, 30),
                      foregroundColor: NoriTheme.primary,
                      backgroundColor: NoriTheme.primaryLight,
                      side: const BorderSide(color: NoriTheme.primaryBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        bi(
                          lang,
                          '📍 Bản đồ xe & Lộ trình trực tiếp',
                          '📍 リアルタイム車両位置・走行ルート',
                          '📍 Live Vehicle & Route Map',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_serviceRoute.distanceKm.toStringAsFixed(1)} km · ~${_serviceRoute.durationMinutes} ${bi(lang, 'phút chạy xe', '分（推奨ルート）', 'min drive')}${_serviceRoute.viaSummary.isNotEmpty ? ' · ${_serviceRoute.viaSummary}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: widget.onRefreshGps,
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: const Size(0, 28),
                    side: const BorderSide(color: NoriTheme.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  child: Text(
                    bi(
                      lang,
                      '🔄 Cập nhật GPS',
                      '🔄 現在地更新',
                      '🔄 Refresh GPS',
                    ),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: NoriTheme.text,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Pickup -> Dropoff route summary strip + Fullscreen + Open Google Maps link
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              border: Border.symmetric(
                horizontal: BorderSide(color: Color(0xFFEEF2F6)),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _stops.midLabels.isEmpty
                        ? '🟢 ${_stops.pickupLabel}  ➔  🏁 ${_stops.dropoffLabel}'
                        : '🟢 ${_stops.pickupLabel}  ➔  🟠 ${_stops.midLabels.asMap().entries.map((e) => '(${e.key + 1}) ${e.value}').join('  ➔  ')}  ➔  🏁 ${_stops.dropoffLabel}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E3A8A),
                    ),
                  ),
                ),
                if (!isFull) ...[
                  const SizedBox(width: 5),
                  InkWell(
                    key: const Key('btn_cus_map_fullscreen'),
                    onTap: () => _openFullscreenMap(context),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.open_in_full_rounded,
                            size: 11.5,
                            color: Color(0xFF0F172A),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            bi(lang, 'Mở rộng', '全画面', 'Full'),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (!widget.hideExternalMapsChip) ...[
                  const SizedBox(width: 5),
                  InkWell(
                    onTap: _handleOpenGoogleMaps,
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: NoriTheme.primaryLight,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: NoriTheme.primaryBorder),
                      ),
                      child: Text(
                        bi(lang, '↗ Bản đồ', '↗ マップ', '↗ Maps'),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 2b. Multi-Engine 2-Option Route Selector Strip (Optimal vs Alternative)
          if (_routeOptions.length >= 2)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  bottom: BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
              child: Row(
                children: List.generate(2, (idx) {
                  final opt = _routeOptions[idx];
                  final selected = idx == _selectedRouteIndex;
                  final badgeTitle = idx == 0
                      ? bi(lang, '⚡ Tối ưu', '⚡ 最適ルート', '⚡ Optimal')
                      : bi(lang, '🔀 Tuyến 2', '🔀 ルート2', '🔀 Option 2');
                  final viaLabel = opt.viaSummary.isNotEmpty
                      ? opt.viaSummary
                      : (idx == 0
                          ? bi(lang, 'Nhanh nhất', '最速経路', 'Fastest route')
                          : bi(lang, 'Lộ trình thay thế', '代替経路', 'Alt route'));
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: idx == 0 ? 0 : 4,
                        right: idx == 0 ? 4 : 0,
                      ),
                      child: InkWell(
                        key: Key(
                          isFull
                              ? 'btn_full_route_opt_$idx'
                              : 'btn_route_opt_$idx',
                        ),
                        onTap: () => _selectRouteOption(idx),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFFEFF6FF)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFF2563EB)
                                  : const Color(0xFFCBD5E1),
                              width: selected ? 1.5 : 1.0,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '$badgeTitle · ${opt.distanceKm.toStringAsFixed(1)} km (~${opt.durationMinutes}${bi(lang, 'p', '分', 'm')})${opt.congestionDelayMinutes > 0 ? ' 🚦+${opt.congestionDelayMinutes}${bi(lang, 'p', '分', 'm')}' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: opt.isTrafficJam
                                            ? const Color(0xFFDC2626)
                                            : (selected
                                                ? const Color(0xFF1D4ED8)
                                                : const Color(0xFF334155)),
                                      ),
                                    ),
                                  ),
                                  if (selected)
                                    const Text(
                                      '✓',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF1D4ED8),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 1.5),
                              Text(
                                viaLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: selected
                                      ? const Color(0xFF1E40AF)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),

          // 3. Map Viewport (Expanded 100% height in Fullscreen Mode, 232px inline)
          if (isFull)
            Expanded(child: mapViewport)
          else
            SizedBox(
              height: 232,
              width: double.infinity,
              child: mapViewport,
            ),
        ],
      ),
    );
  }

  static double _computeCarHeadingRad(
    List<Offset> activeOffsets,
    List<Offset> traveledOffsets,
  ) {
    if (activeOffsets.length >= 2) {
      final origin = activeOffsets.first;
      for (var i = 1; i < activeOffsets.length; i++) {
        final d = activeOffsets[i] - origin;
        if (d.distance >= 2.5) {
          return math.atan2(d.dy, d.dx) + math.pi / 2.0;
        }
      }
    }
    if (traveledOffsets.length >= 2) {
      final tip = traveledOffsets.last;
      for (var i = traveledOffsets.length - 2; i >= 0; i--) {
        final d = tip - traveledOffsets[i];
        if (d.distance >= 2.5) {
          return math.atan2(d.dy, d.dx) + math.pi / 2.0;
        }
      }
    }
    return 0.0;
  }

}
