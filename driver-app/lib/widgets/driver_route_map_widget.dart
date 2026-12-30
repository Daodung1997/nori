import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../models/booking.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';
import 'nori_driver_mobile_web_overlays.dart';

part 'driver_route_map_painters_and_pins.dart';

/// Notifies `MaterialApp.builder` on Web to temporarily expand out of the 430px
/// phone preview frame to 100% full browser viewport while Fullscreen Map is open.
final ValueNotifier<bool> noriDriverMapFullscreen = ValueNotifier<bool>(false);

/// Interactive Real Street Map & Turn-by-Turn OSRM Route Card for Driver App (`SCR_DRV_004` & `SCR_DRV_005`).
/// Synchronizes vehicle GPS position along the real road geometry with `TripStep`
/// (`waiting` -> `pickup` -> `onboard` -> `done`) and `kmToday`.
class DriverRouteMapWidget extends StatefulWidget {
  const DriverRouteMapWidget({
    super.key,
    required this.lang,
    required this.booking,
    required this.plate,
    this.mapHeight = 220,
    this.showDirectionsButton = true,
    this.onToast,
    this.isFullscreen = false,
    this.initialRouteIndex = 0,
    this.onRouteIndexChanged,
    this.onCloseFullscreen,
  });

  final AppLang lang;
  final Booking booking;
  final String plate;
  final double mapHeight;
  final bool showDirectionsButton;
  final ValueChanged<String>? onToast;
  final bool isFullscreen;
  final int initialRouteIndex;
  final ValueChanged<int>? onRouteIndexChanged;
  final VoidCallback? onCloseFullscreen;

  @override
  State<DriverRouteMapWidget> createState() => _DriverRouteMapWidgetState();
}

class _DriverRouteMapWidgetState extends State<DriverRouteMapWidget> {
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

  String _bi(String vi, String ja, [String? en]) =>
      NoriI18n.tr(widget.lang, vi, ja, en);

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
  void didUpdateWidget(covariant DriverRouteMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final b = widget.booking;
    final nextKey = '${b.id}|${b.routeVi}|${b.mapsUrl}|${b.branch}';
    if (nextKey != _routeKey) {
      _syncStopsAndLoadRoute(resetCamera: true);
    }
  }

  void _syncStopsAndLoadRoute({required bool resetCamera}) {
    final b = widget.booking;
    _routeKey = '${b.id}|${b.routeVi}|${b.mapsUrl}|${b.branch}';
    _stops = NoriRouteMapEngine.resolveTripStops(
      routeText: b.route(widget.lang),
      fallbackRouteVi: b.routeVi,
      mapsUrl: b.mapsUrl,
      branch: b.branch,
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
      final b = widget.booking;
      final geocodedStops = await NoriRouteMapEngine.resolveTripStopsAsync(
        routeText: b.route(widget.lang),
        fallbackRouteVi: b.routeVi,
        mapsUrl: b.mapsUrl,
        branch: b.branch,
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

    final vehId = widget.booking.vehicleId.trim();
    final approachFuture = NoriRouteMapEngine.fetchDrivingRoute(
      [_stops.approachStart, _stops.pickup],
      vehicleId: vehId.isNotEmpty ? vehId : null,
    );
    final optionsFuture = NoriRouteMapEngine.fetchDrivingRouteOptions(
      _stops.serviceWaypoints,
      vehicleId: vehId.isNotEmpty ? vehId : null,
    );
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
    noriDriverMapFullscreen.value = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (routeCtx) {
            return Scaffold(
              key: const ValueKey('dlg_drv_fullscreen_map'),
              backgroundColor: Colors.white,
              body: SafeArea(
                child: DriverRouteMapWidget(
                  lang: widget.lang,
                  booking: widget.booking,
                  plate: widget.plate,
                  showDirectionsButton: true,
                  onToast: widget.onToast,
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
      noriDriverMapFullscreen.value = false;
    }
  }

  ({
    LatLngPoint carPos,
    List<LatLngPoint> approachPoly,
    List<LatLngPoint> traveledPoly,
    List<LatLngPoint> activePoly,
    String statusLeft,
    String statusRight,
  }) _computeDriverNavState() {
    final step = widget.booking.tripStep;
    switch (step) {
      case TripStep.waiting:
        final approachKm = math.max(0.2, _approachRoute.distanceKm);
        return (
          carPos: _stops.approachStart,
          approachPoly: _approachRoute.points,
          traveledPoly: const <LatLngPoint>[],
          activePoly: _serviceRoute.points,
          statusLeft: _bi(
            '⏳ Chưa đón · Điểm đón cách ${approachKm.toStringAsFixed(1)} km',
            '⏳ 未迎車 · 迎車地点まで ${approachKm.toStringAsFixed(1)} km',
            '⏳ Not picked up · Pickup ${approachKm.toStringAsFixed(1)} km ahead',
          ),
          statusRight:
              '${_bi('Đón', '迎車', 'Pickup')} ${widget.booking.start}',
        );

      case TripStep.pickup:
        final sample =
            NoriRouteMapEngine.sampleAlongPolyline(_approachRoute.points, 0.65);
        final remKm = math.max(0.2, sample.remainingKm);
        final eta = math.max(1, (remKm / 26.0 * 60.0).round());
        final routeKmTxt = _serviceRoute.distanceKm.toStringAsFixed(1);
        final optTag = _selectedRouteIndex == 0
            ? _bi('Tối ưu', '最適', 'Optimal')
            : _bi('Tuyến 2', 'ルート2', 'Option 2');
        return (
          carPos: sample.position,
          approachPoly: sample.remaining,
          traveledPoly: const <LatLngPoint>[],
          activePoly: _serviceRoute.points,
          statusLeft: _bi(
            '🚗 Đang đi đón (${remKm.toStringAsFixed(1)} km · ~${eta}p) · $optTag $routeKmTxt km',
            '🚗 迎車中（残り ${remKm.toStringAsFixed(1)} km · ~$eta分）· $optTag $routeKmTxt km',
            '🚗 En route (${remKm.toStringAsFixed(1)} km · ~${eta}m) · $optTag $routeKmTxt km',
          ),
          statusRight:
              '~${_serviceRoute.durationMinutes} ${_bi('phút', '分', 'min')}',
        );

      case TripStep.onboard:
        final extraFrac = ((widget.booking.kmToday % 90) / 140.0).clamp(0.0, 0.48);
        final frac = (0.38 + extraFrac).clamp(0.25, 0.88);
        final sample = NoriRouteMapEngine.sampleAlongPolyline(
          _serviceRoute.points,
          frac,
          reportedTotalKm: _serviceRoute.distanceKm,
        );
        final eta =
            math.max(2, (_serviceRoute.durationMinutes * (1.0 - frac)).round());
        return (
          carPos: sample.position,
          approachPoly: const <LatLngPoint>[],
          traveledPoly: sample.traveled,
          activePoly: sample.remaining,
          statusLeft: _bi(
            '2. Khách trên xe (${_serviceRoute.distanceKm.toStringAsFixed(1)} km) · còn ${sample.remainingKm.toStringAsFixed(1)} km',
            '2. 乗車中（${_serviceRoute.distanceKm.toStringAsFixed(1)} km）· 残り ${sample.remainingKm.toStringAsFixed(1)} km',
            '2. On board (${_serviceRoute.distanceKm.toStringAsFixed(1)} km) · ${sample.remainingKm.toStringAsFixed(1)} km left',
          ),
          statusRight: '~$eta ${_bi('phút', '分', 'min')}',
        );

      case TripStep.done:
        return (
          carPos: _stops.dropoff,
          approachPoly: const <LatLngPoint>[],
          traveledPoly: _serviceRoute.points,
          activePoly: <LatLngPoint>[_stops.dropoff],
          statusLeft: _bi(
            '3. Đã hoàn thành lộ trình (${_serviceRoute.distanceKm.toStringAsFixed(1)} km)',
            '3. 運行完了（${_serviceRoute.distanceKm.toStringAsFixed(1)} km）',
            '3. Trip completed (${_serviceRoute.distanceKm.toStringAsFixed(1)} km)',
          ),
          statusRight: _bi('Hoàn thành', '完了', 'Done'),
        );
    }
  }

  Future<void> _launchGoogleMapsNavigation(BuildContext context) async {
    NoriDriverWebMapContext.setNext(
      NoriDriverWebMapHint(
        booking: widget.booking,
        plate: widget.plate,
        routeIndex: _selectedRouteIndex,
      ),
    );
    final navUrl = _stops.googleMapsDirectionsUrlFor(_serviceRoute);
    final opened = openExternalUrl(navUrl);
    if (opened) {
      if (!kIsWeb) {
        widget.onToast?.call(
          _bi(
            '🗺️ Đã mở chỉ đường Google Maps trong tab mới.',
            '🗺️ 新しいタブでGoogleマップ経路案内を開きました。',
            '🗺️ Opened Google Maps turn-by-turn navigation.',
          ),
        );
      }
      return;
    }

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dlgCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: Row(
            children: [
              const Text('🗺️ ', style: TextStyle(fontSize: 19)),
              Expanded(
                child: Text(
                  _bi(
                    'Chỉ đường Google Maps',
                    'Googleマップ経路案内',
                    'Google Maps Navigation',
                  ),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _stops.midLabels.isEmpty
                    ? '🟢 ${_stops.pickupLabel} ➔ 🏁 ${_stops.dropoffLabel}'
                    : '🟢 ${_stops.pickupLabel} ➔ 🟠 ${_stops.midLabels.asMap().entries.map((e) => '${e.key + 1}. ${e.value}').join(' ➔ ')} ➔ 🏁 ${_stops.dropoffLabel}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: NoriColors.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '📏 ${_serviceRoute.distanceKm.toStringAsFixed(1)} km · ~${_serviceRoute.durationMinutes} ${_bi('phút', '分', 'min')}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: NoriColors.tealDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: NoriColors.primaryLight,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: NoriColors.primaryBorder),
                ),
                child: SelectableText(
                  navUrl,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: NoriColors.primaryDark,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: navUrl));
                if (dlgCtx.mounted) Navigator.of(dlgCtx).pop();
                widget.onToast?.call(
                  _bi(
                    '📋 Đã sao chép đường dẫn chỉ đường Google Maps.',
                    '📋 Googleマップ経路URLをコピーしました。',
                    '📋 Google Maps directions URL copied.',
                  ),
                );
              },
              child: Text(_bi('Sao chép Link', 'URLコピー', 'Copy URL')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: NoriColors.teal,
              ),
              child: Text(_bi('Đóng', '閉じる', 'Close')),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final navState = _computeDriverNavState();
    final altRoute = _alternateRoute;
    final allBoundsPts = <LatLngPoint>[
      ..._serviceRoute.points,
      if (altRoute != null) ...altRoute.points,
      navState.carPos,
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
            padding: isFull ? 64.0 : 44.0,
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
          final carPx = project(navState.carPos);
          final approachOffsets = navState.approachPoly.map(project).toList();
          final traveledOffsets = navState.traveledPoly.map(project).toList();
          final activeOffsets = navState.activePoly.map(project).toList();
          final carHeadingRad = _computeCarHeadingRad(
            approachOffsets.length >= 2 ? approachOffsets : activeOffsets,
            traveledOffsets,
          );

          final markerEntries = <_DrvMapMarkerMeta>[
            for (var i = 0; i < _stops.midWaypoints.length; i++)
              _DrvMapMarkerMeta(
                id: 'wp_$i',
                pos: project(_stops.midWaypoints[i]),
                accentColor: const Color(0xFFD97706),
                title:
                    '🟠 ${_bi('Điểm đi qua', '経由地', 'Waypoint')} ${i + 1}',
                subtitle: (i < _stops.midLabels.length &&
                        _stops.midLabels[i].trim().isNotEmpty)
                    ? _stops.midLabels[i].trim()
                    : '${_bi('Điểm dừng', '経由', 'Stop')} ${i + 1}',
              ),
            _DrvMapMarkerMeta(
              id: 'pickup',
              pos: pickupPx,
              accentColor: const Color(0xFF15803D),
              title: '🟢 ${_bi('Điểm đón', '迎車地点', 'Pickup')}',
              subtitle: _stops.pickupLabel,
            ),
            _DrvMapMarkerMeta(
              id: 'dropoff',
              pos: dropoffPx,
              accentColor: const Color(0xFFDC2626),
              title: '🏁 ${_bi('Điểm đến', '目的地', 'Drop-off')}',
              subtitle: _stops.dropoffLabel,
            ),
            _DrvMapMarkerMeta(
              id: 'car',
              pos: carPx,
              accentColor: NoriColors.teal,
              title:
                  '🚘 ${widget.plate.isNotEmpty ? widget.plate : 'NORI'}',
              subtitle: '${navState.statusLeft} · ${navState.statusRight}',
            ),
          ];

          final activeMarkerId = _hoveredMarkerId ?? _tappedMarkerId;
          _DrvMapMarkerMeta? activeCalloutMeta;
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
                      _DriverEagerMapScaleRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                              _DriverEagerMapScaleRecognizer>(
                        _DriverEagerMapScaleRecognizer.new,
                        (_DriverEagerMapScaleRecognizer instance) {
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
                        Positioned.fill(
                          child: ColoredBox(
                            color: const Color(0xFFE8EEF5),
                            child: _DriverSlippyTileLayer(
                              viewportWidth: vw,
                              viewportHeight: vh,
                              zoom: zoom,
                              centerWorldX: centerWx,
                              centerWorldY: centerWy,
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _DriverRoutePolylinePainter(
                                alternateOffsets: altRoute != null
                                    ? altRoute.points.map(project).toList()
                                    : const <Offset>[],
                                approachOffsets: approachOffsets,
                                selectedFullOffsets:
                                    _serviceRoute.points.map(project).toList(),
                                traveledOffsets: traveledOffsets,
                                activeOffsets: activeOffsets,
                                isCompleted:
                                    widget.booking.tripStep == TripStep.done,
                                primaryColor: _serviceRoute.isTrafficJam
                                    ? const Color(0xFFDC2626)
                                    : (_serviceRoute.isSlowTraffic
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF0D9488)),
                                casingColor: _serviceRoute.isTrafficJam
                                    ? const Color(0xFF7F1D1D)
                                    : (_serviceRoute.isSlowTraffic
                                        ? const Color(0xFF78350F)
                                        : const Color(0xFF115E59)),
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
                  markerKey: ValueKey('pin_drv_map_wp_$i'),
                  pos: project(_stops.midWaypoints[i]),
                  vw: vw,
                  vh: vh,
                  hitSize: 20,
                  tooltip:
                      '${_bi('Điểm đi qua', '経由地', 'Waypoint')} ${i + 1}: ${(i < _stops.midLabels.length && _stops.midLabels[i].trim().isNotEmpty) ? _stops.midLabels[i].trim() : '${i + 1}'}',
                  child: _DriverPin(
                    shortCode: '${i + 1}',
                    bgColor: const Color(0xFFD97706),
                    diameter: 18,
                    highlighted: activeMarkerId == 'wp_$i',
                  ),
                ),

              _buildInteractiveMarker(
                markerId: 'pickup',
                markerKey: const ValueKey('pin_drv_map_pickup'),
                pos: pickupPx,
                vw: vw,
                vh: vh,
                hitSize: 22,
                tooltip:
                    '${_bi('Điểm đón', '迎車地点', 'Pickup')}: ${_stops.pickupLabel}',
                child: _DriverPin(
                  shortCode: 'A',
                  bgColor: const Color(0xFF15803D),
                  diameter: 20,
                  highlighted: activeMarkerId == 'pickup',
                ),
              ),

              _buildInteractiveMarker(
                markerId: 'dropoff',
                markerKey: const ValueKey('pin_drv_map_dropoff'),
                pos: dropoffPx,
                vw: vw,
                vh: vh,
                hitSize: 22,
                tooltip:
                    '${_bi('Điểm đến', '目的地', 'Drop-off')}: ${_stops.dropoffLabel}',
                child: _DriverPin(
                  shortCode: 'B',
                  bgColor: const Color(0xFFDC2626),
                  diameter: 20,
                  highlighted: activeMarkerId == 'dropoff',
                ),
              ),

              // Sleek Top-Down Rotated Car Icon on Road (Hover or Tap reveals Plate & Live Status)
              _buildInteractiveMarker(
                markerId: 'car',
                markerKey: const ValueKey('pin_drv_map_car'),
                pos: carPx,
                vw: vw,
                vh: vh,
                hitSize: 24,
                tooltip:
                    '🚘 ${widget.plate.isNotEmpty ? widget.plate : 'NORI'} · ${navState.statusLeft}',
                child: _DriverVehiclePin(
                  headingRad: carHeadingRad,
                  bodyColor: NoriColors.teal,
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
              if (_serviceRoute.points.length >= 2)
                Positioned.fill(
                  child: Builder(
                    builder: (_) {
                      final anchors =
                          NoriRouteMapEngine.computeSeparatedRouteAnchors(
                        _serviceRoute,
                        altRoute,
                      );
                      final unit = _bi('p', '分', 'm');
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

                        for (final pinPx in [dropoffPx, pickupPx]) {
                          if ((pinPx.dx - (altLeft + 46.0)).abs() < 56.0 &&
                              (pinPx.dy - (altTop + 11.0)).abs() < 22.0) {
                            altTop = (altTop + 22.0 <= maxBottom)
                                ? altTop + 22.0
                                : math.max(8.0, altTop - 22.0);
                          }
                        }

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
                              key: const ValueKey('chip_drv_alt_route_map'),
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
                                  key: const ValueKey(
                                    'chip_drv_active_route_map',
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _serviceRoute.isTrafficJam
                                        ? const Color(0xFFDC2626)
                                        : (_serviceRoute.isSlowTraffic
                                            ? const Color(0xFFD97706)
                                            : NoriColors.tealDark),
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
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: NoriColors.border),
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
                      _DrvZoomBtn(
                        label: '＋',
                        tooltip: _bi('Phóng to', '拡大', 'Zoom in'),
                        width: ctrlWidth,
                        height: ctrlHeight,
                        onTap: () => setState(() {
                          _userCenter = center;
                          _userZoom = (zoom + 1).clamp(7, 17);
                        }),
                      ),
                      const Divider(height: 1, color: Color(0xFFE2E8F0)),
                      _DrvZoomBtn(
                        label: '－',
                        tooltip: _bi('Thu nhỏ', '縮小', 'Zoom out'),
                        width: ctrlWidth,
                        height: ctrlHeight,
                        onTap: () => setState(() {
                          _userCenter = center;
                          _userZoom = (zoom - 1).clamp(7, 17);
                        }),
                      ),
                      const Divider(height: 1, color: Color(0xFFE2E8F0)),
                      _DrvZoomBtn(
                        btnKey: const ValueKey('btn_drv_map_focus_car'),
                        label: '🚘',
                        tooltip: _bi(
                          'Theo dõi xe',
                          '車両位置へ移動',
                          'Focus vehicle',
                        ),
                        width: ctrlWidth,
                        height: ctrlHeight,
                        onTap: () => setState(() {
                          _userCenter = navState.carPos;
                          _userZoom = 15;
                        }),
                      ),
                      const Divider(height: 1, color: Color(0xFFE2E8F0)),
                      _DrvZoomBtn(
                        label: '🎯',
                        tooltip: _bi('Toàn lộ trình', '全体表示', 'Fit route'),
                        width: ctrlWidth,
                        height: ctrlHeight,
                        onTap: () => setState(() {
                          _userCenter = null;
                          _userZoom = null;
                        }),
                      ),
                      const Divider(height: 1, color: Color(0xFFE2E8F0)),
                      _DrvZoomBtn(
                        btnKey: ValueKey(
                          isFull
                              ? 'btn_drv_map_collapse_icon'
                              : 'btn_drv_map_expand_icon',
                        ),
                        iconData: isFull
                            ? Icons.close_fullscreen_rounded
                            : Icons.open_in_full_rounded,
                        tooltip: isFull
                            ? _bi(
                                'Thoát toàn màn hình',
                                '全画面を閉じる',
                                'Exit fullscreen',
                              )
                            : _bi(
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
              if (NoriRouteMapEngine.mapModeNotifier.value.isCommercialMode)
                Positioned(
                  top: 8,
                  left: 8,
                  child: IgnorePointer(
                    child: Container(
                      key: const ValueKey('badge_drv_active_map_mode'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: NoriRouteMapEngine
                                .mapModeNotifier.value.trafficAwareActive
                            ? const Color(0xFFFEF3C7).withValues(alpha: 0.96)
                            : const Color(0xFFF0FDFA).withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: NoriRouteMapEngine
                                  .mapModeNotifier.value.trafficAwareActive
                              ? const Color(0xFFF59E0B)
                              : NoriColors.teal,
                        ),
                      ),
                      child: Text(
                        NoriRouteMapEngine
                            .mapModeNotifier.value
                            .badgeForLangCode(
                              switch (widget.lang) {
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
                              : NoriColors.tealDark,
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: 8,
                bottom: 46,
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
              Positioned(
                left: 10,
                right: 10,
                bottom: 8,
                child: IgnorePointer(
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: isFull ? 14 : 11,
                      vertical: isFull ? 9.5 : 7.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            navState.statusLeft,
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
                          navState.statusRight,
                          style: TextStyle(
                            color: const Color(0xFF2DD4BF),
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
        color: Colors.white,
        borderRadius: isFull ? BorderRadius.zero : BorderRadius.circular(12),
        border: isFull ? null : Border.all(color: NoriColors.border),
        boxShadow: isFull
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0D0F172A),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Header Strip
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                if (isFull) ...[
                  OutlinedButton.icon(
                    key: const ValueKey('btn_drv_map_exit_fullscreen'),
                    onPressed: () {
                      if (widget.onCloseFullscreen != null) {
                        widget.onCloseFullscreen!();
                      } else {
                        Navigator.of(context).maybePop();
                      }
                    },
                    icon: const Icon(Icons.close_fullscreen_rounded, size: 15),
                    label: Text(
                      _bi('Thu nhỏ', '縮小', 'Collapse'),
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
                      foregroundColor: NoriColors.tealDark,
                      backgroundColor: NoriColors.tealLight,
                      side: const BorderSide(color: NoriColors.teal),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    '🗺️ ${_bi('Bản đồ lộ trình & Dẫn đường GPS', '走行ルートマップ・GPSナビ', 'Route Map & GPS Navigation')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: NoriColors.text,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: NoriColors.tealLight,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF99F6E4)),
                  ),
                  child: Text(
                    '${_serviceRoute.distanceKm.toStringAsFixed(1)} km · ~${_serviceRoute.durationMinutes}m',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: NoriColors.tealDark,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Origin -> Destination Strip + Fullscreen Button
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
                      color: NoriColors.tealDark,
                    ),
                  ),
                ),
                if (!isFull) ...[
                  const SizedBox(width: 6),
                  InkWell(
                    key: const ValueKey('btn_drv_map_fullscreen'),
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
                            _bi('Toàn màn', '全画面', 'Full'),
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
                      ? _bi('⚡ Tối ưu', '⚡ 最適ルート', '⚡ Optimal')
                      : _bi('🔀 Tuyến 2', '🔀 ルート2', '🔀 Option 2');
                  final viaLabel = opt.viaSummary.isNotEmpty
                      ? opt.viaSummary
                      : (idx == 0
                          ? _bi('Nhanh nhất', '最速経路', 'Fastest route')
                          : _bi('Lộ trình thay thế', '代替経路', 'Alt route'));
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: idx == 0 ? 0 : 4,
                        right: idx == 0 ? 4 : 0,
                      ),
                      child: InkWell(
                        key: ValueKey(
                          isFull
                              ? 'btn_drv_full_route_opt_$idx'
                              : 'btn_drv_route_opt_$idx',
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
                                ? NoriColors.tealLight
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected
                                  ? NoriColors.teal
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
                                      '$badgeTitle · ${opt.distanceKm.toStringAsFixed(1)} km (~${opt.durationMinutes}${_bi('p', '分', 'm')})${opt.congestionDelayMinutes > 0 ? ' 🚦+${opt.congestionDelayMinutes}${_bi('p', '分', 'm')}' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: opt.isTrafficJam
                                            ? const Color(0xFFDC2626)
                                            : (selected
                                                ? NoriColors.tealDark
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
                                        color: NoriColors.tealDark,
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
                                      ? NoriColors.tealDark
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

          // 3. Map Viewport (Expanded 100% height in Fullscreen Mode, inline mapHeight otherwise)
          if (isFull)
            Expanded(child: mapViewport)
          else
            SizedBox(
              height: widget.mapHeight,
              width: double.infinity,
              child: mapViewport,
            ),

          if (widget.showDirectionsButton)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: SizedBox(
                height: 36,
                child: OutlinedButton(
                  key: ValueKey(isFull ? 'lnk_drv_map_full' : 'lnk_drv_map'),
                  onPressed: () => _launchGoogleMapsNavigation(context),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: NoriColors.tealLight,
                    foregroundColor: NoriColors.tealDark,
                    side: const BorderSide(color: NoriColors.teal),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    _bi(
                      '🗺️ Mở chỉ đường Google Maps theo lộ trình này',
                      '🗺️ このルートでGoogleマップナビを起動',
                      '🗺️ Open Turn-by-Turn Google Maps Navigation',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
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

  Widget _buildInteractiveMarker({
    required String markerId,
    required Key markerKey,
    required Offset pos,
    required double vw,
    required double vh,
    required double hitSize,
    required String tooltip,
    required Widget child,
  }) {
    if (pos.dx < -24 || pos.dx > vw + 24 || pos.dy < -24 || pos.dy > vh + 24) {
      return const SizedBox.shrink();
    }
    final half = hitSize / 2.0;
    return Positioned(
      left: pos.dx - half,
      top: pos.dy - half,
      width: hitSize,
      height: hitSize,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hoveredMarkerId = markerId),
        onExit: (_) {
          if (_hoveredMarkerId == markerId) {
            setState(() => _hoveredMarkerId = null);
          }
        },
        child: GestureDetector(
          key: markerKey,
          behavior: HitTestBehavior.opaque,
          onTap: () {
            setState(() {
              _tappedMarkerId = (_tappedMarkerId == markerId) ? null : markerId;
            });
          },
          child: Semantics(
            label: tooltip,
            button: true,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }

  Widget _buildMarkerCallout({
    required _DrvMapMarkerMeta meta,
    required double vw,
    required double vh,
  }) {
    if (meta.pos.dx < -20 ||
        meta.pos.dx > vw + 20 ||
        meta.pos.dy < -20 ||
        meta.pos.dy > vh + 20) {
      return const SizedBox.shrink();
    }
    const maxW = 206.0;
    final left = (meta.pos.dx - maxW / 2.0)
        .clamp(8.0, math.max(8.0, vw - maxW - 8.0))
        .toDouble();
    final showBelow = meta.pos.dy < 64.0;
    final top = (showBelow
            ? (meta.pos.dy + 16.0).clamp(8.0, math.max(8.0, vh - 56.0))
            : (meta.pos.dy - 54.0).clamp(6.0, math.max(6.0, vh - 56.0)))
        .toDouble();

    return Positioned(
      left: left,
      top: top,
      width: math.min(maxW, math.max(120.0, vw - 16.0)),
      child: IgnorePointer(
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            key: const ValueKey('callout_drv_map_marker'),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5.5),
            decoration: BoxDecoration(
              color: const Color(0xF20F172A),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: meta.accentColor.withValues(alpha: 0.85),
                width: 1.2,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x4D0F172A),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meta.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  meta.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 9.8,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
