import 'dart:convert';
import 'dart:math' as math;

import 'nori_transport.dart';

class LatLngPoint {
  const LatLngPoint(this.lat, this.lng);

  final double lat;
  final double lng;

  double distanceKmTo(LatLngPoint other) {
    const r = 6371.0;
    final dLat = _deg2rad(other.lat - lat);
    final dLng = _deg2rad(other.lng - lng);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_deg2rad(lat)) *
            math.cos(_deg2rad(other.lat)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return r * c;
  }

  static double _deg2rad(double deg) => deg * (math.pi / 180.0);
}

class MercatorProjection {
  static const double tileSize = 256.0;

  static double worldSize(double zoom) =>
      tileSize * math.pow(2.0, zoom).toDouble();

  static double lonToWorldX(double lng, double zoom) {
    return ((lng + 180.0) / 360.0) * worldSize(zoom);
  }

  static double latToWorldY(double lat, double zoom) {
    final clamped = lat.clamp(-85.0511, 85.0511);
    final rad = clamped * math.pi / 180.0;
    final mercN = math.log(math.tan((math.pi / 4.0) + (rad / 2.0)));
    return (0.5 - mercN / (2.0 * math.pi)) * worldSize(zoom);
  }

  static double worldXToLon(double x, double zoom) {
    return (x / worldSize(zoom)) * 360.0 - 180.0;
  }

  static double worldYToLat(double y, double zoom) {
    final n = math.pi - (2.0 * math.pi * y) / worldSize(zoom);
    return (180.0 / math.pi) * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
  }

  static ({LatLngPoint center, int zoom}) fitBounds(
    List<LatLngPoint> points, {
    required double viewportWidth,
    required double viewportHeight,
    double padding = 44.0,
    int minZoom = 8,
    int maxZoom = 15,
  }) {
    if (points.isEmpty) {
      return (center: const LatLngPoint(21.0342, 105.8112), zoom: 13);
    }
    var minLat = points.first.lat;
    var maxLat = points.first.lat;
    var minLng = points.first.lng;
    var maxLng = points.first.lng;
    for (final p in points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lng < minLng) minLng = p.lng;
      if (p.lng > maxLng) maxLng = p.lng;
    }

    final usableW = math.max(80.0, viewportWidth - padding * 2);
    final usableH = math.max(80.0, viewportHeight - padding * 2);

    var bestZoom = minZoom;
    for (var z = maxZoom; z >= minZoom; z--) {
      final zDouble = z.toDouble();
      final dx =
          (lonToWorldX(maxLng, zDouble) - lonToWorldX(minLng, zDouble)).abs();
      final dy =
          (latToWorldY(minLat, zDouble) - latToWorldY(maxLat, zDouble)).abs();
      if (dx <= usableW && dy <= usableH) {
        bestZoom = z;
        break;
      }
    }

    final zD = bestZoom.toDouble();
    final cx =
        (lonToWorldX(minLng, zD) + lonToWorldX(maxLng, zD)) / 2.0;
    final cy =
        (latToWorldY(minLat, zD) + latToWorldY(maxLat, zD)) / 2.0;
    return (
      center: LatLngPoint(worldYToLat(cy, zD), worldXToLon(cx, zD)),
      zoom: bestZoom,
    );
  }
}

class ResolvedTripStops {
  const ResolvedTripStops({
    required this.pickupLabel,
    required this.dropoffLabel,
    required this.approachStart,
    required this.pickup,
    required this.midWaypoints,
    required this.dropoff,
  });

  final String pickupLabel;
  final String dropoffLabel;
  final LatLngPoint approachStart;
  final LatLngPoint pickup;
  final List<LatLngPoint> midWaypoints;
  final LatLngPoint dropoff;

  List<LatLngPoint> get serviceWaypoints => [
        pickup,
        ...midWaypoints,
        dropoff,
      ];

  String get googleMapsDirectionsUrl {
    final origin = '${pickup.lat},${pickup.lng}';
    final dest = '${dropoff.lat},${dropoff.lng}';
    final wp = midWaypoints.isNotEmpty
        ? '&waypoints=${midWaypoints.map((p) => '${p.lat},${p.lng}').join('|')}'
        : '';
    return 'https://www.google.com/maps/dir/?api=1&origin=$origin&destination=$dest$wp&travelmode=driving';
  }
}

class DrivingRouteGeometry {
  const DrivingRouteGeometry({
    required this.points,
    required this.distanceKm,
    required this.durationMinutes,
    required this.fromOsrm,
  });

  final List<LatLngPoint> points;
  final double distanceKm;
  final int durationMinutes;
  final bool fromOsrm;
}

class PolylineSample {
  const PolylineSample({
    required this.position,
    required this.remainingKm,
    required this.traveled,
    required this.remaining,
  });

  final LatLngPoint position;
  final double remainingKm;
  final List<LatLngPoint> traveled;
  final List<LatLngPoint> remaining;
}

class NoriRouteMapEngine {
  static final Map<String, DrivingRouteGeometry> _osrmCache = {};

  static const List<({List<String> keys, LatLngPoint pt, String name})>
      _landmarks = [
    (
      keys: ['noi bai', 'ノイバイ', 'airport', 'san bay'],
      pt: LatLngPoint(21.2187, 105.8042),
      name: 'Sân bay Nội Bài T2',
    ),
    (
      keys: ['thang long', 'タンロン', 'dong anh'],
      pt: LatLngPoint(21.1186, 105.7812),
      name: 'KCN Thăng Long',
    ),
    (
      keys: ['dao tan', 'myrcella', 'ダオタン'],
      pt: LatLngPoint(21.0342, 105.8112),
      name: 'Myrcella Đào Tấn',
    ),
    (
      keys: ['linh lang', 'azumaya', 'アズマヤ'],
      pt: LatLngPoint(21.0357, 105.8095),
      name: 'Azumaya Linh Lang',
    ),
    (
      keys: ['lotte', 'lieu giai', 'ロッテ'],
      pt: LatLngPoint(21.0321, 105.8126),
      name: 'Lotte Center Hà Nội',
    ),
    (
      keys: ['kim ma', 'キムマー'],
      pt: LatLngPoint(21.0313, 105.8194),
      name: 'VP Kim Mã',
    ),
    (
      keys: ['du parc', 'hotel du parc', 'デュパルク', 'tran nhan tong'],
      pt: LatLngPoint(21.0185, 105.8427),
      name: 'Hotel Du Parc Hanoi',
    ),
    (
      keys: ['hoan kiem', 'pho co', 'nha hat lon'],
      pt: LatLngPoint(21.0285, 105.8542),
      name: 'Hoàn Kiếm',
    ),
    (
      keys: ['tay ho', 'xuan dieu', 'quang an'],
      pt: LatLngPoint(21.0645, 105.8256),
      name: 'Tây Hồ',
    ),
    (
      keys: ['my dinh', 'keangnam', 'ミーディン', 'pham hung'],
      pt: LatLngPoint(21.0285, 105.7783),
      name: 'Mỹ Đình',
    ),
    (
      keys: ['truong quoc te nhat ban', '日本人学校', 'japanese international', 'ha dong', 'to huu'],
      pt: LatLngPoint(20.9845, 105.7695),
      name: 'Trường Quốc tế Nhật Bản',
    ),
    (
      keys: ['cau giay', 'duy tan', 'dich vong'],
      pt: LatLngPoint(21.0308, 105.7828),
      name: 'Cầu Giấy',
    ),
    (
      keys: ['hoa lac', 'ホアラック', 'hi-tech'],
      pt: LatLngPoint(21.0067, 105.5339),
      name: 'KCNC Hòa Lạc',
    ),
    (
      keys: ['que vo', 'クエヴォ', 'bac ninh', 'vsip'],
      pt: LatLngPoint(21.1578, 106.1322),
      name: 'KCN Quế Võ Bắc Ninh',
    ),
    (
      keys: ['dong van', 'ドンバン', 'ha nam'],
      pt: LatLngPoint(20.6425, 105.9189),
      name: 'KCN Đồng Văn III',
    ),
    (
      keys: ['avani', 'hai phong', 'ハイフォン', 'hong bang'],
      pt: LatLngPoint(20.8615, 106.6835),
      name: 'AVANI Hải Phòng',
    ),
    (
      keys: ['dinh vu', 'trang due', 'nomura'],
      pt: LatLngPoint(20.8354, 106.7621),
      name: 'KCN Đình Vũ Hải Phòng',
    ),
  ];

  static String _stripVi(String input) {
    var s = input.toLowerCase();
    const map = {
      'à': 'a', 'á': 'a', 'ạ': 'a', 'ả': 'a', 'ã': 'a',
      'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ậ': 'a', 'ẩ': 'a', 'ẫ': 'a',
      'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ặ': 'a', 'ẳ': 'a', 'ẵ': 'a',
      'è': 'e', 'é': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
      'ê': 'e', 'ề': 'e', 'ế': 'e', 'ệ': 'e', 'ể': 'e', 'ễ': 'e',
      'ì': 'i', 'í': 'i', 'ị': 'i', 'ỉ': 'i', 'ĩ': 'i',
      'ò': 'o', 'ó': 'o', 'ọ': 'o', 'ỏ': 'o', 'õ': 'o',
      'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ộ': 'o', 'ổ': 'o', 'ỗ': 'o',
      'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ợ': 'o', 'ở': 'o', 'ỡ': 'o',
      'ù': 'u', 'ú': 'u', 'ụ': 'u', 'ủ': 'u', 'ũ': 'u',
      'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ự': 'u', 'ử': 'u', 'ữ': 'u',
      'ỳ': 'y', 'ý': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y',
      'đ': 'd',
    };
    map.forEach((k, v) {
      s = s.replaceAll(k, v);
    });
    return s;
  }

  static LatLngPoint? _matchLandmark(String segment) {
    final coordMatch =
        RegExp(r'(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{2,3}\.\d{3,})')
            .firstMatch(segment);
    if (coordMatch != null) {
      final lat = double.tryParse(coordMatch.group(1)!);
      final lng = double.tryParse(coordMatch.group(2)!);
      if (lat != null && lng != null) return LatLngPoint(lat, lng);
    }

    final norm = _stripVi(segment);
    for (final lm in _landmarks) {
      for (final k in lm.keys) {
        if (norm.contains(k) || segment.contains(k)) {
          return lm.pt;
        }
      }
    }
    return null;
  }

  static ResolvedTripStops resolveTripStops({
    required String routeText,
    String fallbackRouteVi = '',
    String mapsUrl = '',
    String branch = 'HN',
  }) {
    final source = routeText.trim().isNotEmpty
        ? routeText.trim()
        : fallbackRouteVi.trim();
    final rawParts = source
        .split(RegExp(r'\s*(?:→|↔|->|—| - )\s*'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final resolvedPts = <LatLngPoint>[];
    final labels = <String>[];

    for (final part in rawParts) {
      final hit = _matchLandmark(part);
      if (hit != null) {
        resolvedPts.add(hit);
        labels.add(part);
      }
    }

    // If fewer than 2 stops matched from segments, also scan full string & mapsUrl
    if (resolvedPts.length < 2) {
      final combined = '$source $fallbackRouteVi $mapsUrl';
      final norm = _stripVi(combined);
      for (final lm in _landmarks) {
        if (lm.keys.any((k) => norm.contains(k) || combined.contains(k))) {
          final dup = resolvedPts.any((p) => p.distanceKmTo(lm.pt) < 0.25);
          if (!dup) {
            resolvedPts.add(lm.pt);
            labels.add(lm.name);
          }
        }
      }
    }

    final isHp = branch.toUpperCase().contains('HP');
    final defaultOrigin = isHp
        ? const LatLngPoint(20.8560, 106.6822)
        : const LatLngPoint(21.0342, 105.8112);
    final defaultDest = isHp
        ? const LatLngPoint(20.8354, 106.7621)
        : const LatLngPoint(21.1186, 105.7812);

    final pickup = resolvedPts.isNotEmpty ? resolvedPts.first : defaultOrigin;
    final dropoff = resolvedPts.length >= 2
        ? resolvedPts.last
        : (pickup.distanceKmTo(defaultDest) > 1.0
            ? defaultDest
            : const LatLngPoint(21.0285, 105.8542));
    final mids = resolvedPts.length > 2
        ? resolvedPts.sublist(1, resolvedPts.length - 1)
        : const <LatLngPoint>[];

    final pickupLbl = rawParts.isNotEmpty
        ? rawParts.first
        : (labels.isNotEmpty ? labels.first : 'Điểm đón');
    final dropoffLbl = rawParts.length >= 2
        ? rawParts.last
        : (labels.length >= 2 ? labels.last : 'Điểm đến');

    // Realistic approach start ~1.4 km along arterial road before pickup
    final approachStart = LatLngPoint(
      pickup.lat - 0.0095,
      pickup.lng - 0.0090,
    );

    return ResolvedTripStops(
      pickupLabel: pickupLbl,
      dropoffLabel: dropoffLbl,
      approachStart: approachStart,
      pickup: pickup,
      midWaypoints: mids,
      dropoff: dropoff,
    );
  }

  /// Builds a realistic corridor polyline passing through real Hanoi bridges/highways
  /// when offline or while OSRM street geometry is loading.
  static DrivingRouteGeometry buildFallbackGeometry(List<LatLngPoint> stops) {
    if (stops.length < 2) {
      return DrivingRouteGeometry(
        points: stops,
        distanceKm: 0,
        durationMinutes: 0,
        fromOsrm: false,
      );
    }

    final poly = <LatLngPoint>[stops.first];
    for (var i = 0; i < stops.length - 1; i++) {
      final a = stops[i];
      final b = stops[i + 1];

      // Crossing Red River between central Hanoi (lat < 21.07) and Dong Anh / Noi Bai (lat > 21.10)
      if (a.lat < 21.07 && b.lat > 21.10) {
        poly.add(const LatLngPoint(21.0485, 105.8065)); // Hoàng Quốc Việt / Võ Chí Công
        poly.add(const LatLngPoint(21.0695, 105.8118)); // Võ Chí Công
        poly.add(const LatLngPoint(21.0920, 105.8212)); // Cầu Nhật Tân
        poly.add(const LatLngPoint(21.1110, 105.8165)); // Võ Nguyên Giáp
      } else if (a.lat > 21.10 && b.lat < 21.07) {
        poly.add(const LatLngPoint(21.1350, 105.8125)); // Võ Nguyên Giáp
        poly.add(const LatLngPoint(21.0920, 105.8212)); // Cầu Nhật Tân
        poly.add(const LatLngPoint(21.0695, 105.8118)); // Võ Chí Công
        poly.add(const LatLngPoint(21.0450, 105.8145)); // Bưởi / Đào Tấn
      } else if ((b.lng - a.lng).abs() > 0.25 && b.lng > 106.0) {
        // Heading East toward Bac Ninh / Hai Phong via Vinh Tuy / Thanh Tri bridge
        poly.add(const LatLngPoint(21.0035, 105.8760));
        poly.add(LatLngPoint(
          (a.lat + b.lat) / 2,
          (a.lng + b.lng) / 2,
        ));
      } else if ((a.lng - b.lng) > 0.18 && b.lng < 105.65) {
        // Heading West along Thang Long Boulevard toward Hoa Lac
        poly.add(const LatLngPoint(21.0075, 105.7640));
        poly.add(const LatLngPoint(20.9985, 105.6520));
      } else {
        // Smooth L/S urban street curve intermediate vertices
        poly.add(LatLngPoint(
          a.lat + (b.lat - a.lat) * 0.35,
          a.lng + (b.lng - a.lng) * 0.22,
        ));
        poly.add(LatLngPoint(
          a.lat + (b.lat - a.lat) * 0.72,
          a.lng + (b.lng - a.lng) * 0.80,
        ));
      }
      poly.add(b);
    }

    var totalKm = 0.0;
    for (var i = 0; i < poly.length - 1; i++) {
      totalKm += poly[i].distanceKmTo(poly[i + 1]);
    }
    final roadKm = totalKm * 1.12;
    final mins = math.max(2, (roadKm / 38.0 * 60.0).round());
    return DrivingRouteGeometry(
      points: poly,
      distanceKm: roadKm,
      durationMinutes: mins,
      fromOsrm: false,
    );
  }

  static Future<DrivingRouteGeometry> fetchDrivingRoute(
    List<LatLngPoint> stops,
  ) async {
    final fallback = buildFallbackGeometry(stops);
    if (stops.length < 2 || isFlutterTestEnv) {
      return fallback;
    }

    final key = stops
        .map((p) => '${p.lng.toStringAsFixed(5)},${p.lat.toStringAsFixed(5)}')
        .join(';');
    final cached = _osrmCache[key];
    if (cached != null) return cached;

    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/$key?overview=full&geometries=geojson',
      );
      final resp = await transportHttpRequest(
        method: 'GET',
        uri: uri,
        headers: const {'Accept': 'application/json'},
        timeout: const Duration(milliseconds: 4200),
      );
      if (resp.statusCode == 200 && resp.body.isNotEmpty) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic> && decoded['code'] == 'Ok') {
          final routes = decoded['routes'];
          if (routes is List && routes.isNotEmpty) {
            final r0 = routes.first as Map<String, dynamic>;
            final geom = r0['geometry'] as Map<String, dynamic>?;
            final coords = geom?['coordinates'];
            if (coords is List && coords.length >= 2) {
              final pts = <LatLngPoint>[];
              for (final c in coords) {
                if (c is List && c.length >= 2) {
                  final lng = (c[0] as num).toDouble();
                  final lat = (c[1] as num).toDouble();
                  pts.add(LatLngPoint(lat, lng));
                }
              }
              if (pts.length >= 2) {
                final distM = (r0['distance'] as num?)?.toDouble() ?? 0.0;
                final durS = (r0['duration'] as num?)?.toDouble() ?? 0.0;
                final result = DrivingRouteGeometry(
                  points: pts,
                  distanceKm: distM / 1000.0,
                  durationMinutes: math.max(1, (durS / 60.0).round()),
                  fromOsrm: true,
                );
                _osrmCache[key] = result;
                return result;
              }
            }
          }
        }
      }
    } catch (_) {
      // gracefully use realistic corridor fallback
    }
    return fallback;
  }

  static PolylineSample sampleAlongPolyline(
    List<LatLngPoint> poly,
    double progress01,
  ) {
    if (poly.isEmpty) {
      const p = LatLngPoint(21.0342, 105.8112);
      return const PolylineSample(
        position: p,
        remainingKm: 0,
        traveled: [p],
        remaining: [p],
      );
    }
    if (poly.length == 1) {
      return PolylineSample(
        position: poly.first,
        remainingKm: 0,
        traveled: poly,
        remaining: poly,
      );
    }

    final clamped = progress01.clamp(0.0, 1.0);
    final segLens = <double>[];
    var totalLen = 0.0;
    for (var i = 0; i < poly.length - 1; i++) {
      final d = poly[i].distanceKmTo(poly[i + 1]);
      segLens.add(d);
      totalLen += d;
    }

    if (totalLen <= 0.0001) {
      return PolylineSample(
        position: poly.last,
        remainingKm: 0,
        traveled: poly,
        remaining: [poly.last],
      );
    }

    final targetDist = totalLen * clamped;
    var acc = 0.0;
    final traveled = <LatLngPoint>[poly.first];

    for (var i = 0; i < segLens.length; i++) {
      final seg = segLens[i];
      if (acc + seg >= targetDist || i == segLens.length - 1) {
        final t = seg > 0 ? ((targetDist - acc) / seg).clamp(0.0, 1.0) : 1.0;
        final a = poly[i];
        final b = poly[i + 1];
        final pos = LatLngPoint(
          a.lat + (b.lat - a.lat) * t,
          a.lng + (b.lng - a.lng) * t,
        );
        traveled.add(pos);
        final remaining = <LatLngPoint>[pos, ...poly.sublist(i + 1)];
        return PolylineSample(
          position: pos,
          remainingKm: math.max(0.0, totalLen - targetDist),
          traveled: traveled,
          remaining: remaining,
        );
      }
      acc += seg;
      traveled.add(poly[i + 1]);
    }

    return PolylineSample(
      position: poly.last,
      remainingKm: 0,
      traveled: poly,
      remaining: [poly.last],
    );
  }
}
