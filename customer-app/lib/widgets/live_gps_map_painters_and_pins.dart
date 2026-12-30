part of 'live_gps_map_widget.dart';

extension _LiveGpsMapMarkersExt on _LiveGpsMapWidgetState {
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
        onEnter: (_) => _rebuildMapState(() => _hoveredMarkerId = markerId),
        onExit: (_) {
          if (_hoveredMarkerId == markerId) {
            _rebuildMapState(() => _hoveredMarkerId = null);
          }
        },
        child: GestureDetector(
          key: markerKey,
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _rebuildMapState(() {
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
    required _MapMarkerMeta meta,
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
            key: const Key('callout_cus_map_marker'),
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
    final tileTag =
        NoriRouteMapEngine.mapModeNotifier.value.useVietmapTiles ? 'vm' : 'osm';
    final tiles = <Widget>[];
    for (var tx = minTx; tx <= maxTx; tx++) {
      final wrappedTx = ((tx % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1);
      for (var ty = minTy; ty <= maxTy; ty++) {
        final left = tx * 256.0 - topLeftWx;
        final top = ty * 256.0 - topLeftWy;
        final primaryOsmUrl =
            NoriRouteMapEngine.buildStreetTileUrl(zoom, wrappedTx, ty);
        final fallbackOsmDeUrl =
            'https://tile.openstreetmap.de/$zoom/$wrappedTx/$ty.png';
        final fallbackEsriUrl =
            'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/$zoom/$ty/$wrappedTx';

        tiles.add(
          Positioned(
            key: ValueKey('${tileTag}_tile_${zoom}_${wrappedTx}_$ty'),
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
    this.approachOffsets = const [],
    this.selectedFullOffsets = const [],
    required this.traveledOffsets,
    required this.activeOffsets,
    required this.primaryColor,
    required this.casingColor,
  });

  final List<Offset> alternateOffsets;
  final List<Offset> approachOffsets;
  final List<Offset> selectedFullOffsets;
  final List<Offset> traveledOffsets;
  final List<Offset> activeOffsets;
  final Color primaryColor;
  final Color casingColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // 0. Alternative selectable route option (white halo + dashed slate corridor)
    if (alternateOffsets.length >= 2) {
      final altPath = _buildPath(alternateOffsets);
      canvas.drawPath(
        altPath,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.88)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      _drawDashedPath(
        canvas,
        alternateOffsets,
        Paint()
          ..color = const Color(0xFF64748B).withValues(alpha: 0.82)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round,
      );
    }

    // 0a. Vehicle -> Pickup A approach indicator (distinct emerald dashed line so A->B route stays pure)
    if (approachOffsets.length >= 2) {
      final appPath = _buildPath(approachOffsets);
      canvas.drawPath(
        appPath,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.90)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      _drawDashedPath(
        canvas,
        approachOffsets,
        Paint()
          ..color = const Color(0xFF16A34A).withValues(alpha: 0.92)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round,
      );
    }

    // 0b. Selected full route base corridor (ensures selected option A->B stays visibly highlighted in every stage)
    if (selectedFullOffsets.length >= 2) {
      final selBase = _buildPath(selectedFullOffsets);
      canvas.drawPath(
        selBase,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.92)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(
        selBase,
        Paint()
          ..color = primaryColor.withValues(alpha: 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 1. Traveled path (tinted steel-blue so it stays distinct from dashed grey alt route)
    if (traveledOffsets.length >= 2) {
      final tPath = _buildPath(traveledOffsets);
      canvas.drawPath(
        tPath,
        Paint()
          ..color = primaryColor.withValues(alpha: 0.52)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.2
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

class _MapMarkerMeta {
  const _MapMarkerMeta({
    required this.id,
    required this.pos,
    required this.accentColor,
    required this.title,
    required this.subtitle,
  });

  final String id;
  final Offset pos;
  final Color accentColor;
  final String title;
  final String subtitle;
}

class _RouteEndpointPin extends StatelessWidget {
  const _RouteEndpointPin({
    required this.shortCode,
    required this.bgColor,
    this.diameter = 20,
    this.highlighted = false,
  });

  final String shortCode;
  final Color bgColor;
  final double diameter;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final effSize = highlighted ? diameter + 3.0 : diameter;
    return Container(
      width: effSize,
      height: effSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bgColor,
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white,
          width: highlighted ? 2.2 : 1.8,
        ),
        boxShadow: [
          BoxShadow(
            color: highlighted
                ? bgColor.withValues(alpha: 0.55)
                : const Color(0x3D0F172A),
            blurRadius: highlighted ? 7 : 4,
            offset: const Offset(0, 1.5),
          ),
        ],
      ),
      child: Text(
        shortCode,
        style: TextStyle(
          color: Colors.white,
          fontSize: diameter <= 18 ? 9.0 : 9.8,
          fontWeight: FontWeight.w900,
          height: 1.0,
        ),
      ),
    );
  }
}

class _VehicleLivePin extends StatelessWidget {
  const _VehicleLivePin({
    required this.headingRad,
    required this.bodyColor,
    this.highlighted = false,
  });

  final double headingRad;
  final Color bodyColor;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 30,
      height: 30,
      child: CustomPaint(
        painter: _TopDownCarVectorPainter(
          headingRad: headingRad,
          bodyColor: bodyColor,
          highlighted: highlighted,
        ),
      ),
    );
  }
}

class _TopDownCarVectorPainter extends CustomPainter {
  const _TopDownCarVectorPainter({
    required this.headingRad,
    required this.bodyColor,
    required this.highlighted,
  });

  final double headingRad;
  final Color bodyColor;
  final bool highlighted;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2.0, size.height / 2.0);

    // Subtle soft ambient GPS halo so car is easy to spot without blocking streets
    canvas.drawCircle(
      center,
      highlighted ? 14.5 : 12.0,
      Paint()
        ..color = bodyColor.withValues(alpha: highlighted ? 0.28 : 0.16),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(headingRad);

    const halfW = 6.2;
    const halfH = 11.2;

    // Soft drop shadow beneath car chassis
    final shadowRect = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-halfW - 0.6, -halfH + 0.8, halfW + 0.6, halfH + 1.4),
      const Radius.circular(4.2),
    );
    canvas.drawRRect(
      shadowRect,
      Paint()
        ..color = const Color(0x470F172A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
    );

    // Side mirrors
    final mirrorPaint = Paint()..color = Colors.white;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-halfW - 1.7, -4.4, -halfW + 0.2, -2.0),
        const Radius.circular(1.0),
      ),
      mirrorPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(halfW - 0.2, -4.4, halfW + 1.7, -2.0),
        const Radius.circular(1.0),
      ),
      mirrorPaint,
    );

    // Crisp white outer trim around car chassis
    final outerChassis = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-halfW - 1.1, -halfH - 1.1, halfW + 1.1, halfH + 1.1),
      const Radius.circular(4.4),
    );
    canvas.drawRRect(outerChassis, Paint()..color = Colors.white);

    // Colored car body
    final bodyChassis = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-halfW, -halfH, halfW, halfH),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(bodyChassis, Paint()..color = bodyColor);

    // Front windshield (nose points toward -Y)
    final windshield = Path()
      ..moveTo(-4.4, -5.6)
      ..lineTo(4.4, -5.6)
      ..lineTo(3.7, -1.8)
      ..lineTo(-3.7, -1.8)
      ..close();
    canvas.drawPath(windshield, Paint()..color = const Color(0xFF0F172A));

    // Cabin roof panel
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-3.7, -1.5, 3.7, 4.4),
        const Radius.circular(1.4),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.26),
    );

    // Rear window
    final rearGlass = Path()
      ..moveTo(-3.6, 4.9)
      ..lineTo(3.6, 4.9)
      ..lineTo(4.1, 7.6)
      ..lineTo(-4.1, 7.6)
      ..close();
    canvas.drawPath(rearGlass, Paint()..color = const Color(0xFF0F172A));

    // Front headlights (-Y nose)
    final headlightPaint = Paint()..color = const Color(0xFFFEF9C3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-4.8, -halfH + 0.5, -2.2, -halfH + 1.8),
        const Radius.circular(0.8),
      ),
      headlightPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(2.2, -halfH + 0.5, 4.8, -halfH + 1.8),
        const Radius.circular(0.8),
      ),
      headlightPaint,
    );

    // Rear brake taillights (+Y tail)
    final tailPaint = Paint()..color = const Color(0xFFF87171);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-4.6, halfH - 1.7, -2.2, halfH - 0.6),
        const Radius.circular(0.7),
      ),
      tailPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(2.2, halfH - 1.7, 4.6, halfH - 0.6),
        const Radius.circular(0.7),
      ),
      tailPaint,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TopDownCarVectorPainter oldDelegate) =>
      oldDelegate.headingRad != headingRad ||
      oldDelegate.bodyColor != bodyColor ||
      oldDelegate.highlighted != highlighted;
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
