part of 'nori_map_picker_dialog.dart';

class _SlotChoiceChip extends StatelessWidget {
  const _SlotChoiceChip({
    required this.chipKey,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final Key chipKey;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: chipKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? activeColor : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? activeColor : const Color(0xFFCBD5E1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : NoriTheme.text,
          ),
        ),
      ),
    );
  }
}

class _MapCtrlBtn extends StatelessWidget {
  const _MapCtrlBtn({
    required this.btnKey,
    required this.icon,
    required this.onTap,
    this.color = const Color(0xFF334155),
  });

  final Key btnKey;
  final IconData icon;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      borderRadius: BorderRadius.circular(7),
      elevation: 1.5,
      child: InkWell(
        key: btnKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          width: 30,
          height: 30,
          child: Icon(icon, size: 17, color: color),
        ),
      ),
    );
  }
}

class _PickerSlippyTiles extends StatelessWidget {
  const _PickerSlippyTiles({
    required this.viewportWidth,
    required this.viewportHeight,
    required this.zoom,
    required this.centerWorldX,
    required this.centerWorldY,
    required this.satellite,
  });

  final double viewportWidth;
  final double viewportHeight;
  final int zoom;
  final double centerWorldX;
  final double centerWorldY;
  final bool satellite;

  @override
  Widget build(BuildContext context) {
    if (isFlutterTestEnv) {
      return CustomPaint(painter: _PickerGridBackdropPainter());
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

        final primaryUrl = satellite
            ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/$zoom/$ty/$wrappedTx'
            : NoriRouteMapEngine.buildStreetTileUrl(zoom, wrappedTx, ty);
        final fallbackUrl = satellite
            ? 'https://tile.openstreetmap.de/$zoom/$wrappedTx/$ty.png'
            : 'https://tile.openstreetmap.de/$zoom/$wrappedTx/$ty.png';
        final fallbackEsriStreet =
            'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/$zoom/$ty/$wrappedTx';

        tiles.add(
          Positioned(
            key: ValueKey(
              'picker_tile_${satellite ? 'sat' : tileTag}_${zoom}_${wrappedTx}_$ty',
            ),
            left: left,
            top: top,
            width: 256.5,
            height: 256.5,
            child: Image.network(
              primaryUrl,
              headers: tileHeaders,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => Image.network(
                fallbackUrl,
                headers: tileHeaders,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Image.network(
                  fallbackEsriStreet,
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
          child: CustomPaint(painter: _PickerGridBackdropPainter()),
        ),
        ...tiles,
      ],
    );
  }
}

class _PickerGridBackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..strokeWidth = 1.0;
    for (double x = 0; x <= size.width; x += 28) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = 0; y <= size.height; y += 28) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CarRoadPolylinePainter extends CustomPainter {
  const _CarRoadPolylinePainter({
    required this.points,
    this.provisional = false,
  });

  final List<Offset> points;
  final bool provisional;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    if (provisional) {
      final dashPaint = Paint()
        ..color = const Color(0xCC2563EB)
        ..strokeWidth = 3.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      for (var i = 0; i < points.length - 1; i++) {
        var a = points[i];
        final b = points[i + 1];
        var dist = (b - a).distance;
        if (dist < 1) continue;
        final dir = (b - a) / dist;
        var draw = true;
        while (dist > 0) {
          final seg = math.min(dist, draw ? 8.0 : 6.0);
          final next = a + dir * seg;
          if (draw) canvas.drawLine(a, next, dashPaint);
          a = next;
          dist -= seg;
          draw = !draw;
        }
      }
      canvas.restore();
      return;
    }

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }

    // 1. White contrast halo
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 2. Deep navy road casing
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF1E3A8A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 3. Vibrant royal-blue car route fill
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF2563EB)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 4. White directional chevrons along the road direction
    final arrowPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.94)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    var distSinceLast = 22.0;
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      final seg = (b - a).distance;
      if (seg < 2.0) continue;
      final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
      var cursor = 54.0 - distSinceLast;
      while (cursor <= seg) {
        if (cursor >= 0) {
          final t = cursor / seg;
          final cx = a.dx + (b.dx - a.dx) * t;
          final cy = a.dy + (b.dy - a.dy) * t;
          const wing = 3.5;
          final chev = Path()
            ..moveTo(
              cx - wing * math.cos(angle - 0.65),
              cy - wing * math.sin(angle - 0.65),
            )
            ..lineTo(cx, cy)
            ..lineTo(
              cx - wing * math.cos(angle + 0.65),
              cy - wing * math.sin(angle + 0.65),
            );
          canvas.drawPath(chev, arrowPaint);
        }
        cursor += 54.0;
      }
      distSinceLast = (distSinceLast + seg) % 54.0;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CarRoadPolylinePainter oldDelegate) => true;
}
