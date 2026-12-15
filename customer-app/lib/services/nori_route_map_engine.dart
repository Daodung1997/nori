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

  String get googleMapsDirectionsUrl => googleMapsDirectionsUrlFor(null);

  String googleMapsDirectionsUrlFor(DrivingRouteGeometry? selectedRoute) {
    final origin = '${pickup.lat},${pickup.lng}';
    final dest = '${dropoff.lat},${dropoff.lng}';
    final waypointsList = <LatLngPoint>[...midWaypoints];
    if (waypointsList.isEmpty && selectedRoute != null) {
      final anchor = selectedRoute.corridorAnchorPoint;
      if (anchor != null &&
          anchor.distanceKmTo(pickup) > 0.45 &&
          anchor.distanceKmTo(dropoff) > 0.45) {
        waypointsList.add(anchor);
      }
    }
    final wp = waypointsList.isNotEmpty
        ? '&waypoints=${waypointsList.map((p) => '${p.lat.toStringAsFixed(5)},${p.lng.toStringAsFixed(5)}').join('|')}'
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
    this.viaSummary = '',
    this.engineSource = 'NORI Corridor',
    this.isOptimal = true,
  });

  final List<LatLngPoint> points;
  final double distanceKm;
  final int durationMinutes;
  final bool fromOsrm;
  final String viaSummary;
  final String engineSource;
  final bool isOptimal;

  LatLngPoint? get corridorAnchorPoint {
    if (points.length < 3) return null;
    return points[points.length ~/ 2];
  }

  DrivingRouteGeometry copyWith({
    bool? isOptimal,
    String? viaSummary,
    String? engineSource,
  }) {
    return DrivingRouteGeometry(
      points: points,
      distanceKm: distanceKm,
      durationMinutes: durationMinutes,
      fromOsrm: fromOsrm,
      viaSummary: viaSummary ?? this.viaSummary,
      engineSource: engineSource ?? this.engineSource,
      isOptimal: isOptimal ?? this.isOptimal,
    );
  }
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
  static final Map<String, List<DrivingRouteGeometry>> _routeOptionsCache = {};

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
    var viaHint = 'Trục chính đô thị';
    for (var i = 0; i < stops.length - 1; i++) {
      final a = stops[i];
      final b = stops[i + 1];

      // Crossing Red River between central Hanoi (lat < 21.07) and Dong Anh / Noi Bai (lat > 21.10)
      if (a.lat < 21.07 && b.lat > 21.10) {
        viaHint = 'Võ Chí Công · Cầu Nhật Tân';
        poly.add(const LatLngPoint(21.0485, 105.8065)); // Hoàng Quốc Việt / Võ Chí Công
        poly.add(const LatLngPoint(21.0695, 105.8118)); // Võ Chí Công
        poly.add(const LatLngPoint(21.0920, 105.8212)); // Cầu Nhật Tân
        poly.add(const LatLngPoint(21.1110, 105.8165)); // Võ Nguyên Giáp
      } else if (a.lat > 21.10 && b.lat < 21.07) {
        viaHint = 'Võ Nguyên Giáp · Cầu Nhật Tân';
        poly.add(const LatLngPoint(21.1350, 105.8125)); // Võ Nguyên Giáp
        poly.add(const LatLngPoint(21.0920, 105.8212)); // Cầu Nhật Tân
        poly.add(const LatLngPoint(21.0695, 105.8118)); // Võ Chí Công
        poly.add(const LatLngPoint(21.0450, 105.8145)); // Bưởi / Đào Tấn
      } else if ((b.lng - a.lng).abs() > 0.25 && b.lng > 106.0) {
        // Heading East toward Bac Ninh / Hai Phong via Vinh Tuy / CT.04
        viaHint = 'Cầu Vĩnh Tuy · Cao tốc CT.04';
        poly.add(const LatLngPoint(21.0035, 105.8760));
        poly.add(LatLngPoint(
          (a.lat + b.lat) / 2,
          (a.lng + b.lng) / 2,
        ));
      } else if ((a.lng - b.lng) > 0.18 && b.lng < 105.65) {
        // Heading West along Thang Long Boulevard toward Hoa Lac
        viaHint = 'Đại lộ Thăng Long';
        poly.add(const LatLngPoint(21.0075, 105.7640));
        poly.add(const LatLngPoint(20.9985, 105.6520));
      } else {
        viaHint = 'Vành đai 2 · Trục nhanh nhất';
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
      viaSummary: viaHint,
      engineSource: 'NORI Corridor',
      isOptimal: true,
    );
  }

  /// Builds a distinct 2nd alternative corridor route (`isOptimal: false`) for dual-route comparison.
  static DrivingRouteGeometry buildSecondaryFallbackGeometry(
    List<LatLngPoint> stops,
  ) {
    final primary = buildFallbackGeometry(stops);
    if (stops.length < 2) {
      return primary.copyWith(isOptimal: false);
    }

    final poly = <LatLngPoint>[stops.first];
    var viaHint = 'Trục thay thế · Tránh ùn tắc';
    for (var i = 0; i < stops.length - 1; i++) {
      final a = stops[i];
      final b = stops[i + 1];

      if (a.lat < 21.07 && b.lat > 21.10) {
        viaHint = 'Vành đai 3 · Cầu Thăng Long';
        poly.add(const LatLngPoint(21.0410, 105.7815)); // Phạm Văn Đồng
        poly.add(const LatLngPoint(21.0725, 105.7838)); // Phạm Văn Đồng
        poly.add(const LatLngPoint(21.0967, 105.7863)); // Cầu Thăng Long
        poly.add(const LatLngPoint(21.1145, 105.7835)); // Võ Văn Kiệt
      } else if (a.lat > 21.10 && b.lat < 21.07) {
        viaHint = 'Võ Văn Kiệt · Cầu Thăng Long';
        poly.add(const LatLngPoint(21.1145, 105.7835));
        poly.add(const LatLngPoint(21.0967, 105.7863)); // Cầu Thăng Long
        poly.add(const LatLngPoint(21.0680, 105.7830)); // Phạm Văn Đồng
        poly.add(const LatLngPoint(21.0365, 105.7920)); // Cầu Giấy
      } else if ((b.lng - a.lng).abs() > 0.25 && b.lng > 106.0) {
        viaHint = 'Cầu Thanh Trì · QL.5';
        poly.add(const LatLngPoint(20.9942, 105.9015)); // Cầu Thanh Trì
        poly.add(LatLngPoint(
          (a.lat + b.lat) / 2 + 0.032,
          (a.lng + b.lng) / 2 - 0.015,
        ));
      } else if ((a.lng - b.lng) > 0.18 && b.lng < 105.65) {
        viaHint = 'QL.32 · Trục Hồ Tây – Ba Vì';
        poly.add(const LatLngPoint(21.0425, 105.7510));
        poly.add(const LatLngPoint(21.0340, 105.6410));
      } else {
        viaHint = ' Kim Mã · Nguyễn Chí Thanh';
        final dLat = b.lat - a.lat;
        final dLng = b.lng - a.lng;
        // Perpendicular offset vector to form a genuine alternative urban loop
        final perpLat = -dLng * 0.24;
        final perpLng = dLat * 0.24;
        final safePerpLat =
            perpLat.abs() < 0.003 ? (perpLat >= 0 ? 0.0055 : -0.0055) : perpLat;
        final safePerpLng =
            perpLng.abs() < 0.003 ? (perpLng >= 0 ? 0.0055 : -0.0055) : perpLng;
        poly.add(LatLngPoint(
          a.lat + dLat * 0.32 + safePerpLat,
          a.lng + dLng * 0.32 + safePerpLng,
        ));
        poly.add(LatLngPoint(
          a.lat + dLat * 0.70 + safePerpLat * 0.75,
          a.lng + dLng * 0.70 + safePerpLng * 0.75,
        ));
      }
      poly.add(b);
    }

    var totalKm = 0.0;
    for (var i = 0; i < poly.length - 1; i++) {
      totalKm += poly[i].distanceKmTo(poly[i + 1]);
    }
    final roadKm = totalKm * 1.14;
    final mins = math.max(
      primary.durationMinutes + 2,
      (roadKm / 34.0 * 60.0).round(),
    );
    return DrivingRouteGeometry(
      points: poly,
      distanceKm: roadKm,
      durationMinutes: mins,
      fromOsrm: false,
      viaSummary: viaHint.trim(),
      engineSource: 'NORI Alt Corridor',
      isOptimal: false,
    );
  }

  /// Always returns 2 distinct route options `[optimalOption1, alternativeOption2]`.
  static List<DrivingRouteGeometry> buildFallbackRouteOptions(
    List<LatLngPoint> stops,
  ) {
    final opt1 = buildFallbackGeometry(stops);
    if (stops.length < 2) return [opt1];
    final opt2 = buildSecondaryFallbackGeometry(stops);
    return [opt1, opt2];
  }

  /// Cross-platform VM + JS/Web safe decoder for Valhalla `polyline6` (`1e-6` precision).
  static List<LatLngPoint> decodePolyline6(String encoded) {
    final points = <LatLngPoint>[];
    var index = 0;
    final len = encoded.length;
    var lat = 0;
    var lng = 0;

    while (index < len) {
      var shift = 0;
      var result = 0;
      int b;
      do {
        if (index >= len) return points;
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final halfLat = result ~/ 2;
      final dlat = (result & 1) != 0 ? -(halfLat + 1) : halfLat;
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        if (index >= len) return points;
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final halfLng = result ~/ 2;
      final dlng = (result & 1) != 0 ? -(halfLng + 1) : halfLng;
      lng += dlng;

      points.add(LatLngPoint(lat / 1e6, lng / 1e6));
    }
    return points;
  }

  static double _pointToSegmentKm(
    LatLngPoint p,
    LatLngPoint a,
    LatLngPoint b,
  ) {
    final cosLat = math.cos(p.lat * math.pi / 180.0);
    const ky = 110.574;
    final kx = 111.320 * cosLat;

    final px = (p.lng - a.lng) * kx;
    final py = (p.lat - a.lat) * ky;
    final vx = (b.lng - a.lng) * kx;
    final vy = (b.lat - a.lat) * ky;

    final lenSq = vx * vx + vy * vy;
    final t = lenSq > 1e-10 ? ((px * vx + py * vy) / lenSq).clamp(0.0, 1.0) : 0.0;
    final dx = px - t * vx;
    final dy = py - t * vy;
    return math.sqrt(dx * dx + dy * dy);
  }

  static double _minDistanceToPolylineKm(
    LatLngPoint target,
    List<LatLngPoint> poly,
  ) {
    if (poly.isEmpty) return 999.0;
    if (poly.length == 1) return target.distanceKmTo(poly.first);
    var best = double.infinity;
    for (var i = 0; i < poly.length - 1; i++) {
      final d = _pointToSegmentKm(target, poly[i], poly[i + 1]);
      if (d < best) best = d;
    }
    return best;
  }

  static bool _isDistinctRoute(
    DrivingRouteGeometry candidate,
    DrivingRouteGeometry reference,
  ) {
    if (candidate.points.length < 2 || reference.points.length < 2) {
      return false;
    }
    if (candidate.viaSummary.isNotEmpty &&
        candidate.viaSummary == reference.viaSummary &&
        (candidate.distanceKm - reference.distanceKm).abs() < 0.35) {
      return false;
    }
    var maxSepKm = 0.0;
    for (final frac in const [0.20, 0.35, 0.50, 0.65, 0.80]) {
      final pt = sampleAlongPolyline(candidate.points, frac).position;
      final sep = _minDistanceToPolylineKm(pt, reference.points);
      if (sep > maxSepKm) maxSepKm = sep;
    }
    return maxSepKm >= 0.45;
  }

  static String _extractOsrmRoadSummary(Map<String, dynamic> routeJson) {
    final names = <String>[];
    final legs = routeJson['legs'];
    if (legs is List) {
      for (final leg in legs) {
        if (leg is Map<String, dynamic>) {
          final sum = (leg['summary'] ?? '').toString().trim();
          if (sum.isNotEmpty) {
            for (final part in sum.split(RegExp(r'\s*[,/]\s*'))) {
              final clean = part.trim();
              if (clean.length >= 3 && !names.contains(clean)) {
                names.add(clean);
              }
            }
          }
          final steps = leg['steps'];
          if (names.length < 2 && steps is List) {
            for (final st in steps) {
              if (st is Map<String, dynamic>) {
                final n = (st['name'] ?? '').toString().trim();
                final dist = (st['distance'] as num?)?.toDouble() ?? 0.0;
                if (n.length >= 3 && dist >= 400 && !names.contains(n)) {
                  names.add(n);
                }
              }
            }
          }
        }
      }
    }
    if (names.isEmpty) return '';
    return names.take(2).join(' · ');
  }

  static Future<List<DrivingRouteGeometry>> _queryOsrmEndpoint(
    String endpointUrl,
    String engineLabel,
    Map<String, String> reqHeaders,
  ) async {
    final out = <DrivingRouteGeometry>[];
    try {
      final resp = await transportHttpRequest(
        method: 'GET',
        uri: Uri.parse(endpointUrl),
        headers: reqHeaders,
        timeout: const Duration(milliseconds: 5500),
      );
      if (resp.statusCode == 200 && resp.body.isNotEmpty) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic> && decoded['code'] == 'Ok') {
          final routes = decoded['routes'];
          if (routes is List) {
            for (final r in routes) {
              if (r is! Map<String, dynamic>) continue;
              final geom = r['geometry'] as Map<String, dynamic>?;
              final coords = geom?['coordinates'];
              if (coords is! List || coords.length < 2) continue;
              final pts = <LatLngPoint>[];
              for (final c in coords) {
                if (c is List && c.length >= 2) {
                  pts.add(
                    LatLngPoint(
                      (c[1] as num).toDouble(),
                      (c[0] as num).toDouble(),
                    ),
                  );
                }
              }
              if (pts.length >= 2) {
                final distKm =
                    ((r['distance'] as num?)?.toDouble() ?? 0.0) / 1000.0;
                final durMin = math.max(
                  1,
                  (((r['duration'] as num?)?.toDouble() ?? 0.0) / 60.0).round(),
                );
                out.add(
                  DrivingRouteGeometry(
                    points: pts,
                    distanceKm: distKm,
                    durationMinutes: durMin,
                    fromOsrm: true,
                    viaSummary: _extractOsrmRoadSummary(r),
                    engineSource: engineLabel,
                  ),
                );
              }
            }
          }
        }
      }
    } catch (_) {}
    return out;
  }

  static Future<List<DrivingRouteGeometry>> _queryValhallaCandidates(
    List<LatLngPoint> stops,
    Map<String, String> baseHeaders,
  ) async {
    final out = <DrivingRouteGeometry>[];
    try {
      final payload = jsonEncode({
        'locations': stops
            .map((p) => {'lat': p.lat, 'lon': p.lng})
            .toList(growable: false),
        'costing': 'auto',
        'alternates': 1,
        'units': 'kilometers',
        'language': 'vi-VN',
      });
      final resp = await transportHttpRequest(
        method: 'POST',
        uri: Uri.parse('https://valhalla1.openstreetmap.de/route'),
        headers: <String, String>{
          ...baseHeaders,
          'Content-Type': 'application/json',
        },
        body: payload,
        timeout: const Duration(milliseconds: 5800),
      );
      if (resp.statusCode == 200 && resp.body.isNotEmpty) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) {
          final tripEntries = <Map<String, dynamic>>[];
          if (decoded['trip'] is Map<String, dynamic>) {
            tripEntries.add(decoded['trip'] as Map<String, dynamic>);
          }
          final alts = decoded['alternates'];
          if (alts is List) {
            for (final a in alts) {
              if (a is Map<String, dynamic> &&
                  a['trip'] is Map<String, dynamic>) {
                tripEntries.add(a['trip'] as Map<String, dynamic>);
              }
            }
          }
          for (final trip in tripEntries) {
            final summary = trip['summary'] as Map<String, dynamic>?;
            final legs = trip['legs'];
            if (summary == null || legs is! List || legs.isEmpty) continue;
            final allPts = <LatLngPoint>[];
            final streets = <String>[];
            for (final leg in legs) {
              if (leg is! Map<String, dynamic>) continue;
              final shape = (leg['shape'] ?? '').toString();
              if (shape.isNotEmpty) {
                final decodedPts = decodePolyline6(shape);
                if (allPts.isNotEmpty && decodedPts.isNotEmpty) {
                  allPts.addAll(decodedPts.skip(1));
                } else {
                  allPts.addAll(decodedPts);
                }
              }
              final maneuvers = leg['maneuvers'];
              if (maneuvers is List) {
                for (final m in maneuvers) {
                  if (m is! Map<String, dynamic>) continue;
                  final lenKm = (m['length'] as num?)?.toDouble() ?? 0.0;
                  final sNames = m['street_names'];
                  if (lenKm >= 0.45 && sNames is List) {
                    for (final sn in sNames) {
                      final clean = sn.toString().trim();
                      if (clean.length >= 3 &&
                          !clean.toLowerCase().startsWith('ngõ ') &&
                          !streets.contains(clean)) {
                        streets.add(clean);
                      }
                    }
                  }
                }
              }
            }
            if (allPts.length >= 2) {
              final distKm = (summary['length'] as num?)?.toDouble() ?? 0.0;
              final durMin = math.max(
                1,
                (((summary['time'] as num?)?.toDouble() ?? 0.0) / 60.0).round(),
              );
              out.add(
                DrivingRouteGeometry(
                  points: allPts,
                  distanceKm: distKm,
                  durationMinutes: durMin,
                  fromOsrm: true,
                  viaSummary: streets.take(2).join(' · '),
                  engineSource: 'Valhalla',
                ),
              );
            }
          }
        }
      }
    } catch (_) {}
    return out;
  }

  static LatLngPoint _computeAlternativeViaPoint(
    LatLngPoint origin,
    LatLngPoint dest,
    List<LatLngPoint> primaryPoly,
  ) {
    // Crossing Red River in Hanoi: toggle between Cau Nhat Tan & Cau Thang Long
    final crossesRedRiver = (origin.lat < 21.07 && dest.lat > 21.10) ||
        (origin.lat > 21.10 && dest.lat < 21.07);
    if (crossesRedRiver) {
      const nhatTan = LatLngPoint(21.0920, 105.8212);
      const thangLong = LatLngPoint(21.0967, 105.7863);
      final distToNhatTan = _minDistanceToPolylineKm(nhatTan, primaryPoly);
      final distToThangLong = _minDistanceToPolylineKm(thangLong, primaryPoly);
      return distToNhatTan < distToThangLong ? thangLong : nhatTan;
    }

    // Eastbound Hanoi -> Bac Ninh / Hai Phong: toggle Cau Vinh Tuy vs Cau Thanh Tri
    if ((dest.lng - origin.lng).abs() > 0.25 &&
        (dest.lng > 106.0 || origin.lng > 106.0)) {
      const vinhTuy = LatLngPoint(21.0035, 105.8760);
      const thanhTri = LatLngPoint(20.9942, 105.9015);
      final dVt = _minDistanceToPolylineKm(vinhTuy, primaryPoly);
      final dTt = _minDistanceToPolylineKm(thanhTri, primaryPoly);
      return dVt < dTt ? thanhTri : vinhTuy;
    }

    // General perpendicular arterial waypoint (~20% offset from midpoint)
    final midLat = (origin.lat + dest.lat) / 2.0;
    final midLng = (origin.lng + dest.lng) / 2.0;
    final dLat = dest.lat - origin.lat;
    final dLng = dest.lng - origin.lng;
    var offLat = -dLng * 0.22;
    var offLng = dLat * 0.22;
    if (offLat.abs() < 0.004 && offLng.abs() < 0.004) {
      offLat = 0.0075;
      offLng = -0.0065;
    }
    final candA = LatLngPoint(midLat + offLat, midLng + offLng);
    final candB = LatLngPoint(midLat - offLat, midLng - offLng);
    return _minDistanceToPolylineKm(candA, primaryPoly) >=
            _minDistanceToPolylineKm(candB, primaryPoly)
        ? candA
        : candB;
  }

  /// Queries multiple open routing engines (Valhalla + OSRM + FOSSGIS), cross-checks
  /// travel duration & distance, and returns 2 distinct selectable route options:
  /// - Index 0: Optimal / Fastest route (`isOptimal: true`)
  /// - Index 1: Distinct Alternative route (`isOptimal: false`)
  static Future<List<DrivingRouteGeometry>> fetchDrivingRouteOptions(
    List<LatLngPoint> stops,
  ) async {
    final fallbackOptions = buildFallbackRouteOptions(stops);
    if (stops.length < 2 || isFlutterTestEnv) {
      return fallbackOptions;
    }

    final key = stops
        .map((p) => '${p.lng.toStringAsFixed(5)},${p.lat.toStringAsFixed(5)}')
        .join(';');
    final cached = _routeOptionsCache[key];
    if (cached != null && cached.isNotEmpty) return cached;

    final reqHeaders = <String, String>{
      'Accept': 'application/json',
      if (mapTileHttpHeaders != null &&
          mapTileHttpHeaders!['User-Agent'] != null)
        'User-Agent': mapTileHttpHeaders!['User-Agent']!,
    };

    // Fan-out in parallel across OSRM, FOSSGIS, and Valhalla
    final results = await Future.wait<List<DrivingRouteGeometry>>([
      _queryOsrmEndpoint(
        'https://router.project-osrm.org/route/v1/driving/$key?alternatives=true&steps=true&overview=full&geometries=geojson',
        'OSRM',
        reqHeaders,
      ),
      _queryOsrmEndpoint(
        'https://routing.openstreetmap.de/routed-car/route/v1/driving/$key?alternatives=true&steps=true&overview=full&geometries=geojson',
        'FOSSGIS',
        reqHeaders,
      ),
      _queryValhallaCandidates(stops, reqHeaders),
    ]);

    final osrmCands = [...results[0], ...results[1]];
    final valhallaCands = results[2];

    // Normalize duration across engines so free-flow OSRM and turn-penalized Valhalla compare apples-to-apples
    final allCands = <DrivingRouteGeometry>[
      ...osrmCands,
      ...valhallaCands,
    ];
    if (allCands.isEmpty) {
      return fallbackOptions;
    }

    // Score each candidate by realistic urban travel cost (distance + calibrated duration)
    double routeCostScore(DrivingRouteGeometry g) {
      // Blend reported minutes with realistic 36 km/h urban baseline so neither engine biases unfairly
      final baselineMin = (g.distanceKm / 36.0) * 60.0;
      return g.durationMinutes * 0.55 + baselineMin * 0.45;
    }

    allCands.sort((a, b) => routeCostScore(a).compareTo(routeCostScore(b)));

    final bestRaw = allCands.first;
    final opt1 = bestRaw.copyWith(
      isOptimal: true,
      viaSummary: bestRaw.viaSummary.isNotEmpty
          ? bestRaw.viaSummary
          : fallbackOptions.first.viaSummary,
      engineSource: (osrmCands.isNotEmpty && valhallaCands.isNotEmpty)
          ? '${bestRaw.engineSource} · Multi-Engine'
          : bestRaw.engineSource,
    );

    DrivingRouteGeometry? opt2;
    for (final cand in allCands.skip(1)) {
      if (_isDistinctRoute(cand, opt1)) {
        opt2 = cand.copyWith(
          isOptimal: false,
          viaSummary: cand.viaSummary.isNotEmpty
              ? cand.viaSummary
              : fallbackOptions.last.viaSummary,
        );
        break;
      }
    }

    // If all engines converged on the exact same road path, query a smart alternative bridge/arterial corridor
    if (opt2 == null) {
      final viaPt = _computeAlternativeViaPoint(
        stops.first,
        stops.last,
        opt1.points,
      );
      final viaKey =
          '${stops.first.lng.toStringAsFixed(5)},${stops.first.lat.toStringAsFixed(5)};'
          '${viaPt.lng.toStringAsFixed(5)},${viaPt.lat.toStringAsFixed(5)};'
          '${stops.last.lng.toStringAsFixed(5)},${stops.last.lat.toStringAsFixed(5)}';
      final viaRoutes = await _queryOsrmEndpoint(
        'https://router.project-osrm.org/route/v1/driving/$viaKey?steps=true&overview=full&geometries=geojson',
        'OSRM Alt',
        reqHeaders,
      );
      if (viaRoutes.isNotEmpty && _isDistinctRoute(viaRoutes.first, opt1)) {
        final v0 = viaRoutes.first;
        opt2 = v0.copyWith(
          isOptimal: false,
          viaSummary: v0.viaSummary.isNotEmpty
              ? v0.viaSummary
              : fallbackOptions.last.viaSummary,
        );
      } else {
        opt2 = fallbackOptions.last;
      }
    }

    // Ensure if opt2 actually beats opt1 on both distance and duration, rank the truly optimal one first!
    List<DrivingRouteGeometry> pair;
    if (opt2.durationMinutes < opt1.durationMinutes &&
        opt2.distanceKm <= opt1.distanceKm + 0.3) {
      pair = [
        opt2.copyWith(isOptimal: true),
        opt1.copyWith(isOptimal: false),
      ];
    } else {
      pair = [opt1, opt2];
    }

    _routeOptionsCache[key] = pair;
    _osrmCache[key] = pair.first;
    return pair;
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

    final osrmEndpoints = <String>[
      'https://router.project-osrm.org/route/v1/driving/$key?overview=full&geometries=geojson',
      'https://routing.openstreetmap.de/routed-car/route/v1/driving/$key?overview=full&geometries=geojson',
    ];
    final reqHeaders = <String, String>{
      'Accept': 'application/json',
      if (mapTileHttpHeaders != null &&
          mapTileHttpHeaders!['User-Agent'] != null)
        'User-Agent': mapTileHttpHeaders!['User-Agent']!,
    };

    for (final endpoint in osrmEndpoints) {
      try {
        final uri = Uri.parse(endpoint);
        final resp = await transportHttpRequest(
          method: 'GET',
          uri: uri,
          headers: reqHeaders,
          timeout: const Duration(milliseconds: 6000),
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
        // try next free OSRM mirror or gracefully fall back to corridor polyline
      }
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
