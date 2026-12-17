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

  @override
  State<LiveGpsMapWidget> createState() => _LiveGpsMapWidgetState();
}

class _LiveGpsMapWidgetState extends State<LiveGpsMapWidget> {
  late ResolvedTripStops _stops;
  late DrivingRouteGeometry _approachRoute;
  List<DrivingRouteGeometry> _routeOptions = const [];
  int _selectedRouteIndex = 0;

  LatLngPoint? _userCenter;
  int? _userZoom;
  int _pinchStartZoom = 13;
  String _routeKey = '';

  DrivingRouteGeometry get _serviceRoute =>
      _routeOptions[_selectedRouteIndex.clamp(0, _routeOptions.length - 1)];

  DrivingRouteGeometry? get _alternateRoute => _routeOptions.length > 1
      ? _routeOptions[_selectedRouteIndex == 0 ? 1 : 0]
      : null;

  @override
  void initState() {
    super.initState();
    _syncStopsAndLoadRoute(resetCamera: true);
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
      return (
        carPos: sample.position,
        traveledPoly: sample.traveled,
        activePoly: <LatLngPoint>[
          ...sample.remaining,
          ..._serviceRoute.points.skip(1),
        ],
        statusLeft: bi(
          lang,
          'Xe đang tới điểm đón · cách ${remKm.toStringAsFixed(1)} km',
          '迎車地点へ移動中 · 残り ${remKm.toStringAsFixed(1)} km',
          'Approaching pickup · ${remKm.toStringAsFixed(1)} km away',
        ),
        statusRight: '~$etaMin ${bi(lang, 'phút', '分', 'min')}',
        showPickupApproachFocus: false,
      );
    } else if (stage == 2) {
      return (
        carPos: _stops.pickup,
        traveledPoly: _approachRoute.points,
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
      final sample =
          NoriRouteMapEngine.sampleAlongPolyline(_serviceRoute.points, 0.52);
      final etaMin =
          math.max(2, (_serviceRoute.durationMinutes * 0.48).round());
      return (
        carPos: sample.position,
        traveledPoly: <LatLngPoint>[
          ..._approachRoute.points,
          ...sample.traveled.skip(1),
        ],
        activePoly: sample.remaining,
        statusLeft: bi(
          lang,
          '🛣️ Đang di chuyển trên tuyến · còn ${sample.remainingKm.toStringAsFixed(1)} km',
          '🛣️ 目的地へ走行中 · 残り ${sample.remainingKm.toStringAsFixed(1)} km',
          '🛣️ En route to destination · ${sample.remainingKm.toStringAsFixed(1)} km left',
        ),
        statusRight: '~$etaMin ${bi(lang, 'phút', '分', 'min')}',
        showPickupApproachFocus: false,
      );
    } else {
      return (
        carPos: _stops.dropoff,
        traveledPoly: <LatLngPoint>[
          ..._approachRoute.points,
          ..._serviceRoute.points.skip(1),
        ],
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
                            }
                            ..onUpdate = (ScaleUpdateDetails details) {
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

                        // Real Road Route Polyline Overlay (Alternative Option + Traveled + Active + Chevrons)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _RealRoutePolylinePainter(
                                alternateOffsets: altRoute != null
                                    ? altRoute.points.map(project).toList()
                                    : const <Offset>[],
                                traveledOffsets:
                                    vehState.traveledPoly.map(project).toList(),
                                activeOffsets:
                                    vehState.activePoly.map(project).toList(),
                                primaryColor: const Color(0xFF2563EB),
                                casingColor: const Color(0xFF1E3A8A),
                              ),
                            ),
                          ),
                        ),

                        // Intermediate Stop Markers (Amber 1, 2, ...)
                        for (var i = 0; i < _stops.midWaypoints.length; i++)
                          _buildClampedMarker(
                            pos: project(_stops.midWaypoints[i]),
                            vw: vw,
                            vh: vh,
                            child: _RouteEndpointPin(
                              icon: '🟠',
                              label: () {
                                final raw = i < _stops.midLabels.length
                                    ? _stops.midLabels[i].trim()
                                    : '';
                                final shortLbl = raw.length > 14
                                    ? '${raw.substring(0, 13)}…'
                                    : raw;
                                return shortLbl.isNotEmpty
                                    ? '${i + 1}. $shortLbl'
                                    : '${bi(lang, 'Dừng', '経由', 'Stop')} ${i + 1}';
                              }(),
                              bgColor: const Color(0xFFD97706),
                            ),
                          ),

                        // Pickup Marker (Green A)
                        _buildClampedMarker(
                          pos: pickupPx,
                          vw: vw,
                          vh: vh,
                          child: _RouteEndpointPin(
                            icon: '🟢',
                            label: bi(lang, 'Đón', '迎車', 'Pickup'),
                            bgColor: const Color(0xFF15803D),
                          ),
                        ),

                        // Dropoff Marker (Red Flag B)
                        _buildClampedMarker(
                          pos: dropoffPx,
                          vw: vw,
                          vh: vh,
                          child: _RouteEndpointPin(
                            icon: '🏁',
                            label: bi(lang, 'Đến', '到着', 'Drop-off'),
                            bgColor: const Color(0xFFDC2626),
                          ),
                        ),

                        // Live Vehicle Marker riding directly on the OSRM road
                        if (!widget.needSubstitute)
                          _buildClampedMarker(
                            pos: carPx,
                            vw: vw,
                            vh: vh,
                            isCar: true,
                            child: _VehicleLivePin(
                              plate: widget.plate.isNotEmpty
                                  ? widget.plate
                                  : 'NORI',
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              // Interactive Floating Chip on Map for Alternative Route Option (1-tap switch)
              if (altRoute != null && altRoute.corridorAnchorPoint != null)
                Builder(
                  builder: (_) {
                    final altMidPx = project(altRoute.corridorAnchorPoint!);
                    if (altMidPx.dx < 36 ||
                        altMidPx.dx > vw - 86 ||
                        altMidPx.dy < 26 ||
                        altMidPx.dy > vh - 66) {
                      return const SizedBox.shrink();
                    }
                    final altIdx = _selectedRouteIndex == 0 ? 1 : 0;
                    return Positioned(
                      left: altMidPx.dx - 42,
                      top: altMidPx.dy - 12,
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
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFF64748B),
                              width: 1.2,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x260F172A),
                                blurRadius: 5,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Text(
                            '🔀 ${altRoute.distanceKm.toStringAsFixed(1)}km · ~${altRoute.durationMinutes}${bi(lang, 'p', '分', 'm')}',
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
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
                            Navigator.of(context).maybePop();
                          } else {
                            _openFullscreenMap(context);
                          }
                        },
                      ),
                    ],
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
                    child: const Text(
                      '© OpenStreetMap · Valhalla · OSRM',
                      style: TextStyle(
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
                    onPressed: () => Navigator.of(context).maybePop(),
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
                  const SizedBox(width: 6),
                  InkWell(
                    key: const Key('btn_cus_map_fullscreen'),
                    onTap: () => _openFullscreenMap(context),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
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
                          const SizedBox(width: 3.5),
                          Text(
                            bi(lang, 'Toàn màn', '全画面', 'Full'),
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                InkWell(
                  onTap: _handleOpenGoogleMaps,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: NoriTheme.primaryLight,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: NoriTheme.primaryBorder),
                    ),
                    child: Text(
                      bi(lang, '↗ Google Maps', '↗ マップ起動', '↗ Google Maps'),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.primary,
                      ),
                    ),
                  ),
                ),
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
                                      '$badgeTitle · ${opt.distanceKm.toStringAsFixed(1)} km (~${opt.durationMinutes}${bi(lang, 'p', '分', 'm')})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: selected
                                            ? const Color(0xFF1D4ED8)
                                            : const Color(0xFF334155),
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

  Widget _buildClampedMarker({
    required Offset pos,
    required double vw,
    required double vh,
    required Widget child,
    bool isCar = false,
  }) {
    if (pos.dx < -40 || pos.dx > vw + 40 || pos.dy < -40 || pos.dy > vh + 40) {
      return const SizedBox.shrink();
    }
    final dx = isCar ? 54.0 : 34.0;
    final dy = isCar ? 30.0 : 28.0;
    return Positioned(
      left: pos.dx - dx,
      top: pos.dy - dy,
      child: IgnorePointer(child: child),
    );
  }
}

class _EagerMapScaleGestureRecognizer extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _SlippyTileLayer extends StatelessWidget {
  const _SlippyTileLayer({
    required this.viewportWidth,
    required this.viewportHeight,
    required this.zoom,
    required this.centerWorldX,
    required this.centerWorldY,
  });

  final double viewportWidth;
  final double viewportHeight;
  final int zoom;
  final double centerWorldX;
  final double centerWorldY;

  @override
  Widget build(BuildContext context) {
    if (isFlutterTestEnv) {
      return CustomPaint(painter: _OfflineGridBackdropPainter());
    }

    final maxTile = (1 << zoom) - 1;
    final topLeftWx = centerWorldX - viewportWidth / 2.0;
    final topLeftWy = centerWorldY - viewportHeight / 2.0;

    final minTx = (topLeftWx / 256.0).floor();
    final maxTx = ((topLeftWx + viewportWidth) / 256.0).floor();
    final minTy = (topLeftWy / 256.0).floor().clamp(0, maxTile);
    final maxTy =
        ((topLeftWy + viewportHeight) / 256.0).floor().clamp(0, maxTile);

    final tileHeaders = mapTileHttpHeaders;
    final tiles = <Widget>[];
    for (var tx = minTx; tx <= maxTx; tx++) {
      final wrappedTx = ((tx % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1);
      for (var ty = minTy; ty <= maxTy; ty++) {
        final left = tx * 256.0 - topLeftWx;
        final top = ty * 256.0 - topLeftWy;
        final primaryOsmUrl =
            'https://tile.openstreetmap.de/$zoom/$wrappedTx/$ty.png';
        final fallbackOsmDeUrl =
            'https://a.tile.openstreetmap.fr/hot/$zoom/$wrappedTx/$ty.png';
        final fallbackEsriUrl =
            'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/$zoom/$ty/$wrappedTx';

        tiles.add(
          Positioned(
            key: ValueKey('osm_tile_${zoom}_${wrappedTx}_$ty'),
            left: left,
            top: top,
            width: 256.5,
            height: 256.5,
            child: Image.network(
              primaryOsmUrl,
              headers: tileHeaders,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => Image.network(
                fallbackOsmDeUrl,
                headers: tileHeaders,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Image.network(
                  fallbackEsriUrl,
                  headers: tileHeaders,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
      }
    }

    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(painter: _OfflineGridBackdropPainter()),
        ),
        ...tiles,
      ],
    );
  }
}

class _OfflineGridBackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFD8E2EE)
      ..strokeWidth = 1.0;
    for (double x = 0; x <= size.width; x += 32) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = 0; y <= size.height; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _RealRoutePolylinePainter extends CustomPainter {
  const _RealRoutePolylinePainter({
    this.alternateOffsets = const [],
    required this.traveledOffsets,
    required this.activeOffsets,
    required this.primaryColor,
    required this.casingColor,
  });

  final List<Offset> alternateOffsets;
  final List<Offset> traveledOffsets;
  final List<Offset> activeOffsets;
  final Color primaryColor;
  final Color casingColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // 0. Alternative selectable route option (white halo + dashed slate-indigo corridor)
    if (alternateOffsets.length >= 2) {
      final altPath = _buildPath(alternateOffsets);
      canvas.drawPath(
        altPath,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.88)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      _drawDashedPath(
        canvas,
        alternateOffsets,
        Paint()
          ..color = const Color(0xFF64748B).withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.8
          ..strokeCap = StrokeCap.round,
      );
    }

    // 1. Traveled path (muted slate)
    if (traveledOffsets.length >= 2) {
      final tPath = _buildPath(traveledOffsets);
      canvas.drawPath(
        tPath,
        Paint()
          ..color = const Color(0xFF64748B).withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 2. Active remaining road route (outer dark casing + bright inner line + white chevrons)
    if (activeOffsets.length >= 2) {
      final aPath = _buildPath(activeOffsets);
      canvas.drawPath(
        aPath,
        Paint()
          ..color = casingColor.withValues(alpha: 0.92)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(
        aPath,
        Paint()
          ..color = primaryColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      _drawDirectionChevrons(canvas, activeOffsets);
    }

    canvas.restore();
  }

  Path _buildPath(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    return path;
  }

  void _drawDashedPath(Canvas canvas, List<Offset> pts, Paint paint) {
    const dashLen = 8.5;
    const gapLen = 6.0;
    var drawing = true;
    var remainingInPhase = dashLen;

    for (var i = 0; i < pts.length - 1; i++) {
      var a = pts[i];
      final b = pts[i + 1];
      var seg = (b - a).distance;
      if (seg < 0.5) continue;
      final dir = (b - a) / seg;

      while (seg > 0) {
        final step = math.min(seg, remainingInPhase);
        final next = a + dir * step;
        if (drawing) {
          canvas.drawLine(a, next, paint);
        }
        a = next;
        seg -= step;
        remainingInPhase -= step;
        if (remainingInPhase <= 0.01) {
          drawing = !drawing;
          remainingInPhase = drawing ? dashLen : gapLen;
        }
      }
    }
  }

  void _drawDirectionChevrons(Canvas canvas, List<Offset> pts) {
    final arrowPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    var distSinceLast = 24.0;
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final seg = (b - a).distance;
      if (seg < 2.0) continue;
      final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);

      var cursor = 52.0 - distSinceLast;
      while (cursor <= seg) {
        if (cursor >= 0) {
          final t = cursor / seg;
          final cx = a.dx + (b.dx - a.dx) * t;
          final cy = a.dy + (b.dy - a.dy) * t;
          const wing = 3.6;
          final p1 = Offset(
            cx - wing * math.cos(angle - 0.65),
            cy - wing * math.sin(angle - 0.65),
          );
          final p2 = Offset(
            cx - wing * math.cos(angle + 0.65),
            cy - wing * math.sin(angle + 0.65),
          );
          final chev = Path()
            ..moveTo(p1.dx, p1.dy)
            ..lineTo(cx, cy)
            ..lineTo(p2.dx, p2.dy);
          canvas.drawPath(chev, arrowPaint);
        }
        cursor += 52.0;
      }
      distSinceLast = (distSinceLast + seg) % 52.0;
    }
  }

  @override
  bool shouldRepaint(covariant _RealRoutePolylinePainter oldDelegate) => true;
}

class _RouteEndpointPin extends StatelessWidget {
  const _RouteEndpointPin({
    required this.icon,
    required this.label,
    required this.bgColor,
  });

  final String icon;
  final String label;
  final Color bgColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white, width: 1.5),
            boxShadow: const [
              BoxShadow(
                color: Color(0x40000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            '$icon $label',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: bgColor,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.2),
          ),
        ),
      ],
    );
  }
}

class _VehicleLivePin extends StatelessWidget {
  const _VehicleLivePin({required this.plate});

  final String plate;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
          decoration: BoxDecoration(
            color: const Color(0xFF1E3A8A),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x550F172A),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Text(
            '🚘 $plate',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: const Color(0xFF2563EB),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.8),
          ),
        ),
      ],
    );
  }
}

class _MapCtrlIconBtn extends StatelessWidget {
  const _MapCtrlIconBtn({
    this.btnKey,
    this.label,
    this.iconData,
    required this.tooltip,
    required this.onTap,
    this.width = 28,
    this.height = 26,
  });

  final Key? btnKey;
  final String? label;
  final IconData? iconData;
  final String tooltip;
  final VoidCallback onTap;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: btnKey,
        onTap: onTap,
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: iconData != null
                ? Icon(
                    iconData,
                    size: width >= 34 ? 16 : 13.5,
                    color: const Color(0xFF0F172A),
                  )
                : Text(
                    label ?? '',
                    style: TextStyle(
                      fontSize: width >= 34 ? 14 : 13,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
