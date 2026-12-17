import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../models/booking.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';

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
    _syncStopsAndLoadRoute(resetCamera: true);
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
    List<LatLngPoint> traveledPoly,
    List<LatLngPoint> activePoly,
    String statusLeft,
    String statusRight,
  }) _computeDriverNavState() {
    final step = widget.booking.tripStep;
    switch (step) {
      case TripStep.waiting:
        final sample =
            NoriRouteMapEngine.sampleAlongPolyline(_approachRoute.points, 0.12);
        return (
          carPos: sample.position,
          traveledPoly: sample.traveled,
          activePoly: <LatLngPoint>[
            ...sample.remaining,
            ..._serviceRoute.points.skip(1),
          ],
          statusLeft: _bi(
            'Chờ xuất phát · Điểm đón cách ${sample.remainingKm.toStringAsFixed(1)} km',
            '出発待機中 · 迎車地点まで ${sample.remainingKm.toStringAsFixed(1)} km',
            'Ready to depart · Pickup ${sample.remainingKm.toStringAsFixed(1)} km ahead',
          ),
          statusRight:
              '${_serviceRoute.distanceKm.toStringAsFixed(1)} km · ~${_serviceRoute.durationMinutes}m',
        );

      case TripStep.pickup:
        final sample =
            NoriRouteMapEngine.sampleAlongPolyline(_approachRoute.points, 0.65);
        final remKm = math.max(0.2, sample.remainingKm);
        final eta = math.max(1, (remKm / 26.0 * 60.0).round());
        return (
          carPos: sample.position,
          traveledPoly: sample.traveled,
          activePoly: <LatLngPoint>[
            ...sample.remaining,
            ..._serviceRoute.points.skip(1),
          ],
          statusLeft: _bi(
            '1. Đang tới điểm đón · còn ${remKm.toStringAsFixed(1)} km',
            '1. 迎車地点へ走行中 · 残り ${remKm.toStringAsFixed(1)} km',
            '1. En route to pickup · ${remKm.toStringAsFixed(1)} km',
          ),
          statusRight: '~$eta ${_bi('phút', '分', 'min')}',
        );

      case TripStep.onboard:
        // Advance smoothly between 35% and 88% as driver simulates +15km
        final extraFrac = ((widget.booking.kmToday % 90) / 140.0).clamp(0.0, 0.48);
        final frac = (0.38 + extraFrac).clamp(0.25, 0.88);
        final sample =
            NoriRouteMapEngine.sampleAlongPolyline(_serviceRoute.points, frac);
        final eta =
            math.max(2, (_serviceRoute.durationMinutes * (1.0 - frac)).round());
        return (
          carPos: sample.position,
          traveledPoly: <LatLngPoint>[
            ..._approachRoute.points,
            ...sample.traveled.skip(1),
          ],
          activePoly: sample.remaining,
          statusLeft: _bi(
            '2. Khách trên xe (GPS đang đo) · còn ${sample.remainingKm.toStringAsFixed(1)} km',
            '2. 乗車中（GPS計測中）· 残り ${sample.remainingKm.toStringAsFixed(1)} km',
            '2. On board (GPS active) · ${sample.remainingKm.toStringAsFixed(1)} km left',
          ),
          statusRight: '~$eta ${_bi('phút', '分', 'min')}',
        );

      case TripStep.done:
        return (
          carPos: _stops.dropoff,
          traveledPoly: <LatLngPoint>[
            ..._approachRoute.points,
            ..._serviceRoute.points.skip(1),
          ],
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
    final navUrl = _stops.googleMapsDirectionsUrlFor(_serviceRoute);
    final opened = openExternalUrl(navUrl);
    if (opened) {
      widget.onToast?.call(
        _bi(
          '🗺️ Đã mở chỉ đường Google Maps trong tab mới.',
          '🗺️ 新しいタブでGoogleマップ経路案内を開きました。',
          '🗺️ Opened Google Maps turn-by-turn navigation.',
        ),
      );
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
                                traveledOffsets:
                                    navState.traveledPoly.map(project).toList(),
                                activeOffsets:
                                    navState.activePoly.map(project).toList(),
                                isCompleted:
                                    widget.booking.tripStep == TripStep.done,
                              ),
                            ),
                          ),
                        ),
                        for (var i = 0; i < _stops.midWaypoints.length; i++)
                          _buildMarker(
                            pos: project(_stops.midWaypoints[i]),
                            vw: vw,
                            vh: vh,
                            child: _DriverPin(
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
                                    : '${_bi('Dừng', '経由', 'Stop')} ${i + 1}';
                              }(),
                              bgColor: const Color(0xFFD97706),
                            ),
                          ),
                        _buildMarker(
                          pos: pickupPx,
                          vw: vw,
                          vh: vh,
                          child: _DriverPin(
                            icon: '🟢',
                            label: _bi('Đón', '迎車', 'Pickup'),
                            bgColor: const Color(0xFF15803D),
                          ),
                        ),
                        _buildMarker(
                          pos: dropoffPx,
                          vw: vw,
                          vh: vh,
                          child: _DriverPin(
                            icon: '🏁',
                            label: _bi('Đến', '到着', 'Drop-off'),
                            bgColor: const Color(0xFFDC2626),
                          ),
                        ),
                        _buildMarker(
                          pos: carPx,
                          vw: vw,
                          vh: vh,
                          isCar: true,
                          child: _DriverVehiclePin(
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
                        key: const ValueKey('chip_drv_alt_route_map'),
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
                            '🔀 ${altRoute.distanceKm.toStringAsFixed(1)}km · ~${altRoute.durationMinutes}${_bi('p', '分', 'm')}',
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
                    onPressed: () => Navigator.of(context).maybePop(),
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
                                      '$badgeTitle · ${opt.distanceKm.toStringAsFixed(1)} km (~${opt.durationMinutes}${_bi('p', '分', 'm')})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: selected
                                            ? NoriColors.tealDark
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

  Widget _buildMarker({
    required Offset pos,
    required double vw,
    required double vh,
    required Widget child,
    bool isCar = false,
  }) {
    if (pos.dx < -40 || pos.dx > vw + 40 || pos.dy < -40 || pos.dy > vh + 40) {
      return const SizedBox.shrink();
    }
    return Positioned(
      left: pos.dx - (isCar ? 54.0 : 34.0),
      top: pos.dy - (isCar ? 30.0 : 28.0),
      child: IgnorePointer(child: child),
    );
  }
}

class _DriverEagerMapScaleRecognizer extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _DriverSlippyTileLayer extends StatelessWidget {
  const _DriverSlippyTileLayer({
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
      return CustomPaint(painter: _DriverGridPainter());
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
            key: ValueKey('drv_osm_tile_${zoom}_${wrappedTx}_$ty'),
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
        Positioned.fill(child: CustomPaint(painter: _DriverGridPainter())),
        ...tiles,
      ],
    );
  }
}

class _DriverGridPainter extends CustomPainter {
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

class _DriverRoutePolylinePainter extends CustomPainter {
  const _DriverRoutePolylinePainter({
    this.alternateOffsets = const [],
    required this.traveledOffsets,
    required this.activeOffsets,
    required this.isCompleted,
  });

  final List<Offset> alternateOffsets;
  final List<Offset> traveledOffsets;
  final List<Offset> activeOffsets;
  final bool isCompleted;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);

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

    if (traveledOffsets.length >= 2) {
      final tPath = _buildPath(traveledOffsets);
      if (isCompleted) {
        canvas.drawPath(
          tPath,
          Paint()
            ..color = const Color(0xFF15803D)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6.5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      } else {
        canvas.drawPath(
          tPath,
          Paint()
            ..color = const Color(0xFF64748B).withValues(alpha: 0.58)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5.5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }

    if (activeOffsets.length >= 2) {
      final aPath = _buildPath(activeOffsets);
      canvas.drawPath(
        aPath,
        Paint()
          ..color = const Color(0xFF115E59)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(
        aPath,
        Paint()
          ..color = const Color(0xFF0D9488)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      _drawChevrons(canvas, activeOffsets);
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

  void _drawChevrons(Canvas canvas, List<Offset> pts) {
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
  bool shouldRepaint(covariant _DriverRoutePolylinePainter oldDelegate) => true;
}

class _DriverPin extends StatelessWidget {
  const _DriverPin({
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

class _DriverVehiclePin extends StatelessWidget {
  const _DriverVehiclePin({required this.plate});

  final String plate;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
          decoration: BoxDecoration(
            color: NoriColors.tealDark,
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
            color: NoriColors.teal,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.8),
          ),
        ),
      ],
    );
  }
}

class _DrvZoomBtn extends StatelessWidget {
  const _DrvZoomBtn({
    this.btnKey,
    this.label,
    this.iconData,
    this.tooltip,
    required this.onTap,
    this.width = 28,
    this.height = 26,
  });

  final Key? btnKey;
  final String? label;
  final IconData? iconData;
  final String? tooltip;
  final VoidCallback onTap;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final btn = InkWell(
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
    );
    return tooltip != null ? Tooltip(message: tooltip!, child: btn) : btn;
  }
}
