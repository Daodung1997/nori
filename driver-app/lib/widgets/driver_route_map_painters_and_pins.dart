part of 'driver_route_map_widget.dart';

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
            key: ValueKey('drv_${tileTag}_tile_${zoom}_${wrappedTx}_$ty'),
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
    this.approachOffsets = const [],
    this.selectedFullOffsets = const [],
    required this.traveledOffsets,
    required this.activeOffsets,
    required this.isCompleted,
    this.primaryColor = const Color(0xFF0D9488),
    this.casingColor = const Color(0xFF115E59),
  });

  final List<Offset> alternateOffsets;
  final List<Offset> approachOffsets;
  final List<Offset> selectedFullOffsets;
  final List<Offset> traveledOffsets;
  final List<Offset> activeOffsets;
  final bool isCompleted;
  final Color primaryColor;
  final Color casingColor;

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

    if (selectedFullOffsets.length >= 2 && !isCompleted) {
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
          ..color = primaryColor.withValues(alpha: 0.40)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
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
            ..color = primaryColor.withValues(alpha: 0.52)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5.2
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
          ..color = casingColor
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

class _DrvMapMarkerMeta {
  const _DrvMapMarkerMeta({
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

class _DriverPin extends StatelessWidget {
  const _DriverPin({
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

class _DriverVehiclePin extends StatelessWidget {
  const _DriverVehiclePin({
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
        painter: _DrvTopDownCarPainter(
          headingRad: headingRad,
          bodyColor: bodyColor,
          highlighted: highlighted,
        ),
      ),
    );
  }
}

class _DrvTopDownCarPainter extends CustomPainter {
  const _DrvTopDownCarPainter({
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

    final outerChassis = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-halfW - 1.1, -halfH - 1.1, halfW + 1.1, halfH + 1.1),
      const Radius.circular(4.4),
    );
    canvas.drawRRect(outerChassis, Paint()..color = Colors.white);

    final bodyChassis = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-halfW, -halfH, halfW, halfH),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(bodyChassis, Paint()..color = bodyColor);

    final windshield = Path()
      ..moveTo(-4.4, -5.6)
      ..lineTo(4.4, -5.6)
      ..lineTo(3.7, -1.8)
      ..lineTo(-3.7, -1.8)
      ..close();
    canvas.drawPath(windshield, Paint()..color = const Color(0xFF0F172A));

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-3.7, -1.5, 3.7, 4.4),
        const Radius.circular(1.4),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.26),
    );

    final rearGlass = Path()
      ..moveTo(-3.6, 4.9)
      ..lineTo(3.6, 4.9)
      ..lineTo(4.1, 7.6)
      ..lineTo(-4.1, 7.6)
      ..close();
    canvas.drawPath(rearGlass, Paint()..color = const Color(0xFF0F172A));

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
  bool shouldRepaint(covariant _DrvTopDownCarPainter oldDelegate) =>
      oldDelegate.headingRad != headingRad ||
      oldDelegate.bodyColor != bodyColor ||
      oldDelegate.highlighted != highlighted;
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
