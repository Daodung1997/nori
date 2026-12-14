import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';

/// Interactive Real Street Map & OSRM Road Route Widget (`SCR_CUS_005`):
/// Renders CARTO Voyager HD street tiles, real street-by-street OSRM driving route,
/// interactive drag/pan & zoom (`+ / - / 🎯`), `🟢` pickup & `🏁` drop-off pins,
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

  @override
  State<LiveGpsMapWidget> createState() => _LiveGpsMapWidgetState();
}

class _LiveGpsMapWidgetState extends State<LiveGpsMapWidget> {
  late ResolvedTripStops _stops;
  late DrivingRouteGeometry _approachRoute;
  late DrivingRouteGeometry _serviceRoute;

  LatLngPoint? _userCenter;
  int? _userZoom;
  String _routeKey = '';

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
    _serviceRoute =
        NoriRouteMapEngine.buildFallbackGeometry(_stops.serviceWaypoints);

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
    final results = await Future.wait([
      NoriRouteMapEngine.fetchDrivingRoute([
        _stops.approachStart,
        _stops.pickup,
      ]),
      NoriRouteMapEngine.fetchDrivingRoute(_stops.serviceWaypoints),
    ]);
    if (!mounted || _routeKey != expectedKey) return;
    setState(() {
      _approachRoute = results[0];
      _serviceRoute = results[1];
    });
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
    final url = _stops.googleMapsDirectionsUrl;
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

    final allBoundsPts = <LatLngPoint>[
      ..._serviceRoute.points,
      vehState.carPos,
      _stops.pickup,
      _stops.dropoff,
    ];

    return Container(
      decoration: BoxDecoration(
        color: NoriTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: NoriTheme.border),
        boxShadow: NoriTheme.cardShadow,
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
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_serviceRoute.distanceKm.toStringAsFixed(1)} km · ~${_serviceRoute.durationMinutes} ${bi(lang, 'phút chạy xe', '分（標準ルート）', 'min drive')}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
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

          // 2. Pickup -> Dropoff route summary strip + Open Google Maps link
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
                    '🟢 ${_stops.pickupLabel}  ➔  🏁 ${_stops.dropoffLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E3A8A),
                    ),
                  ),
                ),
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

          // 3. Interactive Slippy Street Map + OSRM Polyline Canvas
          SizedBox(
            height: 232,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final vw = constraints.maxWidth;
                final vh = constraints.maxHeight;
                final autoFit = MercatorProjection.fitBounds(
                  allBoundsPts,
                  viewportWidth: vw,
                  viewportHeight: vh,
                  padding: 46.0,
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

                return Listener(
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
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (details) {
                      final nextWx = centerWx - details.delta.dx;
                      final nextWy = centerWy - details.delta.dy;
                      setState(() {
                        _userZoom = zoom;
                        _userCenter = LatLngPoint(
                          MercatorProjection.worldYToLat(nextWy, zDouble)
                              .clamp(-84.0, 84.0),
                          MercatorProjection.worldXToLon(nextWx, zDouble)
                              .clamp(-179.9, 179.9),
                        );
                      });
                    },
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        // Base background & Real Carto Voyager HD Street Map Tiles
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

                        // Real Road Route Polyline Overlay (Traveled + Active + Direction Chevrons)
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _RealRoutePolylinePainter(
                              traveledOffsets:
                                  vehState.traveledPoly.map(project).toList(),
                              activeOffsets:
                                  vehState.activePoly.map(project).toList(),
                              primaryColor: const Color(0xFF2563EB),
                              casingColor: const Color(0xFF1E3A8A),
                            ),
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

                        // Top-right Zoom & Fit Controls (+ / - / 🎯)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.94),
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
                                  tooltip: 'Zoom in',
                                  onTap: () {
                                    setState(() {
                                      _userCenter = center;
                                      _userZoom = (zoom + 1).clamp(7, 17);
                                    });
                                  },
                                ),
                                const Divider(
                                    height: 1, color: Color(0xFFE2E8F0)),
                                _MapCtrlIconBtn(
                                  label: '－',
                                  tooltip: 'Zoom out',
                                  onTap: () {
                                    setState(() {
                                      _userCenter = center;
                                      _userZoom = (zoom - 1).clamp(7, 17);
                                    });
                                  },
                                ),
                                const Divider(
                                    height: 1, color: Color(0xFFE2E8F0)),
                                _MapCtrlIconBtn(
                                  label: '🎯',
                                  tooltip: 'Fit route',
                                  onTap: () {
                                    setState(() {
                                      _userCenter = null;
                                      _userZoom = null;
                                    });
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
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.82),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              '© OpenStreetMap · OSRM Free',
                              style: TextStyle(
                                fontSize: 8.5,
                                color: Color(0xFF475569),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),

                        // Bottom Dark ETA Overlay Bar
                        Positioned(
                          left: 10,
                          right: 10,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A)
                                  .withValues(alpha: 0.90),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    vehState.statusLeft,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  vehState.statusRight,
                                  style: const TextStyle(
                                    color: Color(0xFF38BDF8),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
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

  static const _hotSubdomains = ['a', 'b', 'c'];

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

    final tiles = <Widget>[];
    for (var tx = minTx; tx <= maxTx; tx++) {
      final wrappedTx = ((tx % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1);
      for (var ty = minTy; ty <= maxTy; ty++) {
        final left = tx * 256.0 - topLeftWx;
        final top = ty * 256.0 - topLeftWy;
        final sub =
            _hotSubdomains[(wrappedTx + ty).abs() % _hotSubdomains.length];
        final primaryOsmUrl =
            'https://tile.openstreetmap.org/$zoom/$wrappedTx/$ty.png';
        final fallbackHotUrl =
            'https://$sub.tile.openstreetmap.fr/hot/$zoom/$wrappedTx/$ty.png';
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
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => Image.network(
                fallbackHotUrl,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Image.network(
                  fallbackEsriUrl,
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
    required this.traveledOffsets,
    required this.activeOffsets,
    required this.primaryColor,
    required this.casingColor,
  });

  final List<Offset> traveledOffsets;
  final List<Offset> activeOffsets;
  final Color primaryColor;
  final Color casingColor;

  @override
  void paint(Canvas canvas, Size size) {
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
  }

  Path _buildPath(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    return path;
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
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 28,
          height: 26,
          child: Center(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
