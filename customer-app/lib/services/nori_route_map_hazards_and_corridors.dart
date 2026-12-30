part of 'nori_route_map_engine.dart';

const List<({List<String> keys, LatLngPoint pt, String name, String area})>
    _noriVietnamLandmarks = [
    (
      keys: ['lotte', '54 lieu giai', 'ロッテ'],
      pt: LatLngPoint(21.0321, 105.8126),
      name: 'Lotte Center Hà Nội',
      area: '54 Liễu Giai, Ba Đình, Hà Nội',
    ),
    (
      keys: ['dao tan', 'myrcella', 'ダオタン'],
      pt: LatLngPoint(21.0342, 105.8112),
      name: 'Myrcella Đào Tấn',
      area: 'Ba Đình, Hà Nội',
    ),
    (
      keys: ['thang long iii', 'thang long 3', 'タンロンiii', 'binh xuyen tl3'],
      pt: LatLngPoint(21.2985, 105.6512),
      name: 'KCN Thăng Long III (Vĩnh Phúc)',
      area: 'Bình Xuyên, Vĩnh Phúc',
    ),
    (
      keys: ['thang long ii', 'thang long 2', 'タンロンii', 'yen my', 'pho noi'],
      pt: LatLngPoint(20.9235, 106.0512),
      name: 'KCN Thăng Long II (Hưng Yên)',
      area: 'Yên Mỹ, Hưng Yên',
    ),
    (
      keys: ['big c thang long'],
      pt: LatLngPoint(21.0079, 105.7998),
      name: 'Big C Thăng Long · Trần Duy Hưng',
      area: 'Cầu Giấy, Hà Nội',
    ),
    (
      keys: ['thang long', 'タンロン', 'dong anh', 'kim chung'],
      pt: LatLngPoint(21.1186, 105.7812),
      name: 'KCN Thăng Long (Đông Anh)',
      area: 'Đông Anh, Hà Nội',
    ),
    (
      keys: ['linh lang', 'azumaya', 'アズマヤ', 'phan ke binh'],
      pt: LatLngPoint(21.0357, 105.8095),
      name: 'Azumaya Linh Lang',
      area: 'Ba Đình, Hà Nội',
    ),
    (
      keys: ['metropolis', '29 lieu giai', 'lieu giai'],
      pt: LatLngPoint(21.0315, 105.8138),
      name: 'Vinhomes Metropolis Liễu Giai',
      area: '29 Liễu Giai, Ba Đình, Hà Nội',
    ),
    (
      keys: ['kim ma', 'キムマー', 'daeha', 'nui truc', 'lancaster'],
      pt: LatLngPoint(21.0313, 105.8194),
      name: 'Tòa nhà Kim Mã · Daeha',
      area: 'Kim Mã, Ba Đình, Hà Nội',
    ),
    (
      keys: ['du parc', 'hotel du parc', 'nikko', 'デュパルク', 'tran nhan tong'],
      pt: LatLngPoint(21.0185, 105.8427),
      name: 'Hotel du Parc Hanoi',
      area: '84 Trần Nhân Tông, Hai Bà Trưng, Hà Nội',
    ),
    (
      keys: ['vincom ba trieu', 'ba trieu', 'hai ba trung'],
      pt: LatLngPoint(21.0114, 105.8492),
      name: 'Vincom Center Bà Triệu',
      area: '191 Bà Triệu, Hai Bà Trưng, Hà Nội',
    ),
    (
      keys: ['tam trinh', 'minh khai', 'hoang mai', 'den lu', 'linh dam'],
      pt: LatLngPoint(20.9852, 105.8618),
      name: 'Tam Trinh · Hoàng Mai',
      area: 'Hoàng Mai, Hà Nội',
    ),
    (
      keys: ['times city', 'vinh tuy'],
      pt: LatLngPoint(20.9958, 105.8675),
      name: 'Vinhomes Times City',
      area: '458 Minh Khai, Hai Bà Trưng, Hà Nội',
    ),
    (
      keys: ['hoan kiem', 'pho co', 'nha hat lon', 'trang tien', 'capital place'],
      pt: LatLngPoint(21.0285, 105.8542),
      name: 'Trung tâm Hoàn Kiếm',
      area: 'Hoàn Kiếm, Hà Nội',
    ),
    (
      keys: ['tay ho', 'xuan dieu', 'quang an', 'ciputra', 'fraser'],
      pt: LatLngPoint(21.0645, 105.8256),
      name: 'Tây Hồ · Ciputra',
      area: 'Tây Hồ, Hà Nội',
    ),
    (
      keys: ['keangnam', 'landmark 72', 'pham hung'],
      pt: LatLngPoint(21.0168, 105.7838),
      name: 'Keangnam Landmark 72',
      area: 'Phạm Hùng, Nam Từ Liêm, Hà Nội',
    ),
    (
      keys: ['my dinh', 'ミーディン', 'the manor', 'me tri', 'roygent'],
      pt: LatLngPoint(21.0195, 105.7783),
      name: 'Mỹ Đình · The Manor',
      area: 'Nam Từ Liêm, Hà Nội',
    ),
    (
      keys: ['tran duy hung', 'grand plaza', 'trung hoa', 'big c thang long'],
      pt: LatLngPoint(21.0079, 105.7998),
      name: 'Grand Plaza · Trần Duy Hưng',
      area: 'Cầu Giấy, Hà Nội',
    ),
    (
      keys: ['nguyen chi thanh', 'lang ha', 'dong da'],
      pt: LatLngPoint(21.0198, 105.8091),
      name: 'Nguyễn Chí Thanh · Láng Hạ',
      area: 'Đống Đa, Hà Nội',
    ),
    (
      keys: ['royal city', 'nguyen trai', 'thanh xuan'],
      pt: LatLngPoint(21.0028, 105.8152),
      name: 'Royal City · Nguyễn Trãi',
      area: 'Thanh Xuân, Hà Nội',
    ),
    (
      keys: ['truong quoc te nhat ban', '日本人学校', 'japanese international', 'ha dong', 'to huu'],
      pt: LatLngPoint(20.9845, 105.7695),
      name: 'Trường Quốc tế Nhật Bản',
      area: 'Tố Hữu, Hà Đông, Hà Nội',
    ),
    (
      keys: ['cau giay', 'duy tan', 'dich vong', 'indochina', 'xuan thuy'],
      pt: LatLngPoint(21.0308, 105.7828),
      name: 'Duy Tân · Cầu Giấy',
      area: 'Cầu Giấy, Hà Nội',
    ),
    (
      keys: ['aeon long bien', 'long bien', 'savico', 'gia lam', 'vinhomes riverside'],
      pt: LatLngPoint(21.0272, 105.8992),
      name: 'AEON Mall Long Biên',
      area: 'Long Biên, Hà Nội',
    ),
    (
      keys: ['quang minh', 'me linh'],
      pt: LatLngPoint(21.1842, 105.7584),
      name: 'KCN Quang Minh',
      area: 'Mê Linh, Hà Nội',
    ),
    (
      keys: ['kcn noi bai', 'soc son'],
      pt: LatLngPoint(21.2335, 105.8260),
      name: 'KCN Nội Bài',
      area: 'Sóc Sơn, Hà Nội',
    ),
    (
      keys: ['hoa lac', 'ホアラック', 'hi-tech'],
      pt: LatLngPoint(21.0067, 105.5339),
      name: 'KCNC Hòa Lạc',
      area: 'Thạch Thất, Hà Nội',
    ),
    (
      keys: ['yen phong', 'イエンフォン', 'samsung bac ninh'],
      pt: LatLngPoint(21.1982, 105.9615),
      name: 'KCN Yên Phong (Bắc Ninh)',
      area: 'Yên Phong, Bắc Ninh',
    ),
    (
      keys: ['vsip bac ninh', 'tien son', 'tu son', 'dai dong'],
      pt: LatLngPoint(21.0885, 105.9682),
      name: 'KCN VSIP / Tiên Sơn (Bắc Ninh)',
      area: 'Từ Sơn, Bắc Ninh',
    ),
    (
      keys: ['que vo', 'クエヴォ', 'bac ninh'],
      pt: LatLngPoint(21.1578, 106.1322),
      name: 'KCN Quế Võ Bắc Ninh',
      area: 'Quế Võ, Bắc Ninh',
    ),
    (
      keys: ['quang chau', 'van trung', 'dinh tram', 'bac giang'],
      pt: LatLngPoint(21.2392, 106.1245),
      name: 'KCN Quang Châu (Bắc Giang)',
      area: 'Việt Yên, Bắc Giang',
    ),
    (
      keys: ['binh xuyen', 'ba thien', 'khai quang', 'vinh yen', 'vinh phuc'],
      pt: LatLngPoint(21.2680, 105.6610),
      name: 'KCN Bình Xuyên / Khai Quang',
      area: 'Vĩnh Phúc',
    ),
    (
      keys: ['yen binh', 'diem thuy', 'song cong', 'thai nguyen'],
      pt: LatLngPoint(21.4395, 105.8825),
      name: 'KCN Yên Bình (Thái Nguyên)',
      area: 'Phổ Yên, Thái Nguyên',
    ),
    (
      keys: ['dai an', 'phuc dien', 'tan truong', 'hai duong'],
      pt: LatLngPoint(20.9462, 106.2835),
      name: 'KCN Đại An / Phúc Điền (Hải Dương)',
      area: 'Hải Dương',
    ),
    (
      keys: ['dong van', 'ドンバン', 'chau son', 'phu ly', 'ha nam'],
      pt: LatLngPoint(20.6425, 105.9189),
      name: 'KCN Đồng Văn III (Hà Nam)',
      area: 'Duy Tiên, Hà Nam',
    ),
    (
      keys: ['vsip hai phong', 'thuy nguyen'],
      pt: LatLngPoint(20.9125, 106.6710),
      name: 'KCN VSIP Hải Phòng',
      area: 'Thủy Nguyên, Hải Phòng',
    ),
    (
      keys: ['trang due', 'an duong'],
      pt: LatLngPoint(20.8672, 106.5825),
      name: 'KCN Tràng Duệ (Hải Phòng)',
      area: 'An Dương, Hải Phòng',
    ),
    (
      keys: ['nomura'],
      pt: LatLngPoint(20.9102, 106.5784),
      name: 'KCN Nomura Hải Phòng',
      area: 'An Dương, Hải Phòng',
    ),
    (
      keys: ['avani', 'hai phong', 'ハイフォン', 'hong bang', 'lach tray', 'ngo quyen'],
      pt: LatLngPoint(20.8615, 106.6835),
      name: 'AVANI Hải Phòng',
      area: 'Hồng Bàng, Hải Phòng',
    ),
    (
      keys: ['dinh vu', 'deep c', 'cat hai'],
      pt: LatLngPoint(20.8354, 106.7621),
      name: 'KCN Đình Vũ Hải Phòng',
      area: 'Hải An, Hải Phòng',
    ),
    (
      keys: ['noi bai', 'ノイバイ', 'airport', 'san bay'],
      pt: LatLngPoint(21.2187, 105.8042),
      name: 'Nội Bài (Sóc Sơn)',
      area: 'Sóc Sơn, Hà Nội',
    ),
  ];

class _NoriRouteCorridors {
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
        viaHint = 'Kim Mã · Nguyễn Chí Thanh';
        final dLat = b.lat - a.lat;
        final dLng = b.lng - a.lng;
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

  static double _round1(double v) => (v * 10.0).roundToDouble() / 10.0;

  /// Calibrates raw free-flow OSRM durations to realistic Vietnam urban / ring-road / highway speeds
  /// so distances and travel times are realistic and 100% consistent across options.
  static int _calibrateVietnamDurationMinutes(
    double distKm,
    int rawMinutes, {
    required bool fromValhalla,
  }) {
    if (distKm <= 0.2) return 1;
    if (fromValhalla) {
      // Valhalla applies heavy intersection penalties (~22 km/h); nudge slightly toward ~28-32 km/h arterial flow
      final blendedSpeed = (distKm / (math.max(1, rawMinutes) / 60.0)) * 1.14;
      final clampedSpeed = blendedSpeed.clamp(20.0, 68.0);
      return math.max(2, ((distKm / clampedSpeed) * 60.0).round());
    }
    // OSRM uses unpenalized OSM maxspeed tags (~48 km/h in Hanoi). Apply realistic traffic multiplier:
    // 1.35x for short inner-city (<10km), 1.30x for metro ring-roads (10-25km), tapering to 1.12x on intercity highways (>55km).
    final trafficFactor = distKm <= 10.0
        ? 1.35
        : (distKm <= 25.0
            ? 1.30
            : (distKm <= 55.0
                ? 1.30 - ((distKm - 25.0) / 30.0) * 0.18
                : 1.12));
    final calibrated = (rawMinutes * trafficFactor).round();
    final minRealistic = ((distKm / 62.0) * 60.0).round();
    final maxRealistic = ((distKm / 18.0) * 60.0).round();
    return math.max(2, calibrated.clamp(minRealistic, math.max(minRealistic + 1, maxRealistic)));
  }

  static bool _sharesSameRedRiverBridge(
    List<LatLngPoint> polyA,
    List<LatLngPoint> polyB,
  ) {
    if (polyA.length < 2 || polyB.length < 2) return false;
    final origin = polyA.first;
    final dest = polyA.last;

    final crossesNorth = (origin.lat < 21.075 && dest.lat > 21.098) ||
        (origin.lat > 21.098 && dest.lat < 21.075);
    if (crossesNorth) {
      const thangLong = LatLngPoint(21.0967, 105.7863);
      const nhatTan = LatLngPoint(21.0935, 105.8215);
      final bothThangLong = _minDistanceToPolylineKm(thangLong, polyA) < 0.75 &&
          _minDistanceToPolylineKm(thangLong, polyB) < 0.75;
      final bothNhatTan = _minDistanceToPolylineKm(nhatTan, polyA) < 0.75 &&
          _minDistanceToPolylineKm(nhatTan, polyB) < 0.75;
      if (bothThangLong || bothNhatTan) return true;
    }

    final crossesEast = (dest.lng - origin.lng).abs() > 0.18 &&
        (dest.lng > 105.90 || origin.lng > 105.90);
    if (crossesEast) {
      const vinhTuy = LatLngPoint(21.0035, 105.8760);
      const thanhTri = LatLngPoint(20.9942, 105.9015);
      final bothVinhTuy = _minDistanceToPolylineKm(vinhTuy, polyA) < 0.75 &&
          _minDistanceToPolylineKm(vinhTuy, polyB) < 0.75;
      final bothThanhTri = _minDistanceToPolylineKm(thanhTri, polyA) < 0.75 &&
          _minDistanceToPolylineKm(thanhTri, polyB) < 0.75;
      if (bothVinhTuy || bothThanhTri) return true;
    }

    return false;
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
        (candidate.distanceKm - reference.distanceKm).abs() < 0.45) {
      return false;
    }
    if (_sharesSameRedRiverBridge(candidate.points, reference.points)) {
      return false;
    }

    final directKm = math.max(
      1.0,
      reference.points.first.distanceKmTo(reference.points.last),
    );
    final minMaxSep = (directKm * 0.16).clamp(0.55, 1.25);
    final minAvgSep = (directKm * 0.08).clamp(0.28, 0.55);

    const checkFracs = [0.18, 0.32, 0.46, 0.56, 0.70, 0.82];
    var maxSepKm = 0.0;
    var sumSepKm = 0.0;
    var firstHalfSep = 0;
    var secondHalfSep = 0;
    for (var idx = 0; idx < checkFracs.length; idx++) {
      final pt = sampleAlongPolyline(candidate.points, checkFracs[idx]).position;
      final sep = _minDistanceToPolylineKm(pt, reference.points);
      if (sep > maxSepKm) maxSepKm = sep;
      sumSepKm += sep;
      if (sep >= minAvgSep) {
        if (idx < 3) {
          firstHalfSep++;
        } else {
          secondHalfSep++;
        }
      }
    }
    final avgSepKm = sumSepKm / checkFracs.length;
    return maxSepKm >= minMaxSep &&
        avgSepKm >= minAvgSep &&
        (firstHalfSep + secondHalfSep) >= 3 &&
        firstHalfSep >= 1 &&
        secondHalfSep >= 1;
  }

  /// Computes well-separated geographic label anchor points along cumulative road distance
  /// so the Selected Route badge and Alternate Route badge never collide on complex interchanges.
  static ({LatLngPoint selectedAnchor, LatLngPoint? alternateAnchor})
      computeSeparatedRouteAnchors(
    DrivingRouteGeometry selected,
    DrivingRouteGeometry? alternate,
  ) {
    final defaultSel = sampleAlongPolyline(selected.points, 0.48).position;
    if (alternate == null || alternate.points.length < 2) {
      return (selectedAnchor: defaultSel, alternateAnchor: null);
    }

    final originPt = selected.points.first;
    final destPt = selected.points.last;

    var bestAltScore = -999.0;
    var bestAlt = sampleAlongPolyline(alternate.points, 0.50).position;
    for (final frac in const [0.34, 0.42, 0.50, 0.58, 0.64]) {
      final pt = sampleAlongPolyline(alternate.points, frac).position;
      final sep = _minDistanceToPolylineKm(pt, selected.points);
      final endClearance =
          math.min(pt.distanceKmTo(originPt), pt.distanceKmTo(destPt));
      final score = sep * 1.6 + math.min(2.5, endClearance) * 0.55;
      if (score > bestAltScore) {
        bestAltScore = score;
        bestAlt = pt;
      }
    }

    var bestSelScore = -999.0;
    var bestSel = defaultSel;
    for (final frac in const [0.34, 0.42, 0.50, 0.58, 0.64]) {
      final pt = sampleAlongPolyline(selected.points, frac).position;
      final sepFromAltPoly = _minDistanceToPolylineKm(pt, alternate.points);
      final sepFromAltBadge = pt.distanceKmTo(bestAlt);
      final endClearance =
          math.min(pt.distanceKmTo(originPt), pt.distanceKmTo(destPt));
      final score = sepFromAltPoly * 1.3 +
          sepFromAltBadge +
          math.min(2.5, endClearance) * 0.55;
      if (score > bestSelScore) {
        bestSelScore = score;
        bestSel = pt;
      }
    }

    return (selectedAnchor: bestSel, alternateAnchor: bestAlt);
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

  static List<LatLngPoint> _computeAlternativeViaPoints(
    LatLngPoint origin,
    LatLngPoint dest,
    List<LatLngPoint> primaryPoly,
  ) {
    final crossesRedRiver = (origin.lat < 21.075 && dest.lat > 21.098) ||
        (origin.lat > 21.098 && dest.lat < 21.075);
    if (crossesRedRiver) {
      const nhatTan = LatLngPoint(21.09350, 105.82150);
      const thangLong = LatLngPoint(21.09670, 105.78630);
      final distToNhatTan = _minDistanceToPolylineKm(nhatTan, primaryPoly);
      final distToThangLong = _minDistanceToPolylineKm(thangLong, primaryPoly);
      return [distToNhatTan < distToThangLong ? thangLong : nhatTan];
    }

    if ((dest.lng - origin.lng).abs() > 0.18 &&
        (dest.lng > 105.90 || origin.lng > 105.90)) {
      const vinhTuy = LatLngPoint(21.00350, 105.87600);
      const thanhTri = LatLngPoint(20.99420, 105.90150);
      final dVt = _minDistanceToPolylineKm(vinhTuy, primaryPoly);
      final dTt = _minDistanceToPolylineKm(thanhTri, primaryPoly);
      return [dVt < dTt ? thanhTri : vinhTuy];
    }

    final midPt = sampleAlongPolyline(primaryPoly, 0.50).position;
    final dLat = dest.lat - origin.lat;
    final dLng = dest.lng - origin.lng;
    final chord = math.max(0.015, math.sqrt(dLat * dLat + dLng * dLng));
    final offDeg = (chord * 0.24).clamp(0.012, 0.038);
    final offLat = (-dLng / chord) * offDeg;
    final offLng = (dLat / chord) * offDeg;
    final candA = LatLngPoint(midPt.lat + offLat, midPt.lng + offLng);
    final candB = LatLngPoint(midPt.lat - offLat, midPt.lng - offLng);
    return _minDistanceToPolylineKm(candA, primaryPoly) >=
            _minDistanceToPolylineKm(candB, primaryPoly)
        ? [candA, candB]
        : [candB, candA];
  }

  static String _buildStopsCoordKeyWithVia(
    List<LatLngPoint> stops,
    LatLngPoint viaPt,
  ) {
    var longestIdx = 0;
    var longestKm = -1.0;
    for (var i = 0; i < stops.length - 1; i++) {
      final d = stops[i].distanceKmTo(stops[i + 1]);
      if (d > longestKm) {
        longestKm = d;
        longestIdx = i;
      }
    }
    final augmented = <LatLngPoint>[
      ...stops.sublist(0, longestIdx + 1),
      viaPt,
      ...stops.sublist(longestIdx + 1),
    ];
    return augmented
        .map((p) => '${p.lng.toStringAsFixed(5)},${p.lat.toStringAsFixed(5)}')
        .join(';');
  }

  static bool _isSameSpeedFamily(String a, String b) {
    final aVal = a.contains('Valhalla');
    final bVal = b.contains('Valhalla');
    return aVal == bVal;
  }

  static DrivingRouteGeometry _normalizeRouteMetrics(
    DrivingRouteGeometry g, {
    DrivingRouteGeometry? speedReference,
  }) {
    final cleanKm = math.max(0.3, _round1(g.distanceKm));
    final isValhalla = g.engineSource.contains('Valhalla');
    var cleanMin = g.fromOsrm
        ? _calibrateVietnamDurationMinutes(
            cleanKm,
            g.durationMinutes,
            fromValhalla: isValhalla,
          )
        : math.max(2, g.durationMinutes);

    if (speedReference != null &&
        !_isSameSpeedFamily(g.engineSource, speedReference.engineSource) &&
        speedReference.distanceKm > 0.5 &&
        speedReference.durationMinutes > 0) {
      final refSpeedKmh = (speedReference.distanceKm /
              (speedReference.durationMinutes / 60.0))
          .clamp(20.0, 58.0);
      cleanMin = math.max(2, ((cleanKm / refSpeedKmh) * 60.0).round());
    }
    return g.copyWith(
      distanceKm: cleanKm,
      durationMinutes: cleanMin,
    );
  }

  static DrivingRouteGeometry? _parseGatewayRouteOption(
    Map<dynamic, dynamic>? rawOpt, {
    required String providerUsed,
    required bool isOptimal,
  }) {
    if (rawOpt == null || rawOpt['polyline'] is! List) return null;
    final pts = <LatLngPoint>[];
    for (final pair in rawOpt['polyline'] as List) {
      if (pair is List && pair.length >= 2) {
        final lat = (pair[0] as num?)?.toDouble();
        final lng = (pair[1] as num?)?.toDouble();
        if (lat != null && lng != null && NoriRouteMapEngine._isVietnamCoord(lat, lng)) {
          pts.add(LatLngPoint(lat, lng));
        }
      }
    }
    if (pts.length < 2) return null;
    final distKm =
        math.max(0.3, _round1((rawOpt['distance_km'] as num?)?.toDouble() ?? 1.0));
    final durMin = math.max(
      2,
      (rawOpt['traffic_duration_minutes'] as num?)?.toInt() ?? 5,
    );
    final delayMin = math.max(
      0,
      (rawOpt['congestion_delay_minutes'] as num?)?.toInt() ?? 0,
    );
    final level = (rawOpt['traffic_level'] ?? 'NORMAL').toString().trim();
    final via = (rawOpt['via_summary'] ?? '').toString().trim();
    return DrivingRouteGeometry(
      points: pts,
      distanceKm: distKm,
      durationMinutes: durMin,
      fromOsrm: true,
      viaSummary: via,
      engineSource: providerUsed,
      isOptimal: isOptimal,
      congestionDelayMinutes: delayMin,
      trafficLevel: level.isNotEmpty ? level : 'NORMAL',
    );
  }

  static Future<List<DrivingRouteGeometry>?> _queryGatewayRouteOptions(
    List<LatLngPoint> stops, {
    String? vehicleId,
  }) async {
    try {
      final resp = await transportHttpRequest(
        method: 'POST',
        uri: Uri.parse('$NoriRouteMapEngine.gatewayBaseUrl/map-engine/route'),
        headers: NoriRouteMapEngine._buildGatewayHeaders(jsonBody: true),
        body: jsonEncode(<String, dynamic>{
          'stops': [
            for (final s in stops) <String, double>{'lat': s.lat, 'lng': s.lng},
          ],
          if (vehicleId != null && vehicleId.trim().isNotEmpty)
            'vehicle_id': vehicleId.trim(),
        }),
        timeout: const Duration(milliseconds: 5500),
      );
      if (resp.statusCode == 200 && resp.body.isNotEmpty) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map &&
            decoded['ok'] == true &&
            decoded['data'] is Map) {
          final data = decoded['data'] as Map;
          final provider =
              (data['provider_used'] ?? 'VIETMAP').toString().trim();
          final opt1 = _parseGatewayRouteOption(
            data['primary'] is Map ? data['primary'] as Map : null,
            providerUsed: provider,
            isOptimal: true,
          );
          if (opt1 != null) {
            final parsedAlt = _parseGatewayRouteOption(
              data['alternative'] is Map ? data['alternative'] as Map : null,
              providerUsed: provider,
              isOptimal: false,
            );
            final opt2 = parsedAlt ??
                _normalizeRouteMetrics(
                  buildSecondaryFallbackGeometry(stops),
                  speedReference: opt1,
                ).copyWith(isOptimal: false);
            return <DrivingRouteGeometry>[opt1, opt2];
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Queries Rust Map Gateway first in Mode 2 / Mode 3, then OSRM / FOSSGIS (with Valhalla fallback),
  /// calibrates realistic Vietnam driving times, and returns 2 genuinely distinct corridors:
  /// - Index 0: Optimal / Fastest route (`isOptimal: true`)
  /// - Index 1: Distinct Alternative corridor (`isOptimal: false`)
  static Future<List<DrivingRouteGeometry>> fetchDrivingRouteOptions(
    List<LatLngPoint> stops, {
    String? vehicleId,
  }) async {
    final fallbackOptions = buildFallbackRouteOptions(stops)
        .map((g) => _normalizeRouteMetrics(g))
        .toList();
    if (stops.length < 2 || isFlutterTestEnv) {
      return fallbackOptions;
    }

    await NoriRouteMapEngine.syncMapModeFromBackend();
    final modeCfg = NoriRouteMapEngine.mapModeNotifier.value;
    final rawCoordKey = stops
        .map((p) => '${p.lng.toStringAsFixed(5)},${p.lat.toStringAsFixed(5)}')
        .join(';');
    final cacheKey =
        '${modeCfg.engineMode}:${modeCfg.revision}:${vehicleId ?? ''}:$rawCoordKey';
    final cached = NoriRouteMapEngine._routeOptionsCache[cacheKey];
    if (cached != null && cached.isNotEmpty) return cached;

    if (modeCfg.isCommercialMode) {
      final gwPair = await _queryGatewayRouteOptions(
        stops,
        vehicleId: vehicleId,
      );
      if (gwPair != null && gwPair.isNotEmpty) {
        NoriRouteMapEngine._routeOptionsCache[cacheKey] = gwPair;
        NoriRouteMapEngine._osrmCache[cacheKey] = gwPair.first;
        return gwPair;
      }
    }

    final key = rawCoordKey;

    final reqHeaders = <String, String>{
      'Accept': 'application/json',
      if (mapTileHttpHeaders != null &&
          mapTileHttpHeaders!['User-Agent'] != null)
        'User-Agent': mapTileHttpHeaders!['User-Agent']!,
    };

    // 1. Query OSRM & FOSSGIS first so both options share one consistent routing graph & speed model
    final osrmResults = await Future.wait<List<DrivingRouteGeometry>>([
      _queryOsrmEndpoint(
        'https://router.project-osrm.org/route/v1/driving/$key?alternatives=3&steps=true&overview=full&geometries=geojson',
        'OSRM',
        reqHeaders,
      ),
      _queryOsrmEndpoint(
        'https://routing.openstreetmap.de/routed-car/route/v1/driving/$key?alternatives=3&steps=true&overview=full&geometries=geojson',
        'FOSSGIS',
        reqHeaders,
      ),
    ]);

    final osrmCands = [...osrmResults[0], ...osrmResults[1]];
    final valhallaCands = osrmCands.isEmpty
        ? await _queryValhallaCandidates(stops, reqHeaders)
        : const <DrivingRouteGeometry>[];

    final allCands = <DrivingRouteGeometry>[
      ...osrmCands,
      ...valhallaCands,
    ];
    if (allCands.isEmpty) {
      return fallbackOptions;
    }

    final normalizedCands =
        allCands.map((c) => _normalizeRouteMetrics(c)).toList();

    double routeCostScore(DrivingRouteGeometry g) {
      final baselineMin = (g.distanceKm / 34.0) * 60.0;
      return g.durationMinutes * 0.60 + baselineMin * 0.40;
    }

    normalizedCands
        .sort((a, b) => routeCostScore(a).compareTo(routeCostScore(b)));

    final bestRaw = normalizedCands.first;
    final opt1 = bestRaw.copyWith(
      isOptimal: true,
      viaSummary: bestRaw.viaSummary.isNotEmpty
          ? bestRaw.viaSummary
          : fallbackOptions.first.viaSummary,
    );

    // 2. Check if direct alternatives already contain a genuinely distinct corridor (different bridge & separated halves)
    DrivingRouteGeometry? opt2;
    for (final cand in normalizedCands.skip(1)) {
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

    // 3. Probe strategic alternate bridge (e.g. Cầu Nhật Tân vs Cầu Thăng Long) or perpendicular corridor via OSRM
    if (opt2 == null) {
      final viaPts = _computeAlternativeViaPoints(
        stops.first,
        stops.last,
        opt1.points,
      );
      final viaRouteBatches = await Future.wait<List<DrivingRouteGeometry>>(
        viaPts.map((viaPt) async {
          final viaKey = _buildStopsCoordKeyWithVia(stops, viaPt);
          final primaryVia = await _queryOsrmEndpoint(
            'https://router.project-osrm.org/route/v1/driving/$viaKey?steps=true&overview=full&geometries=geojson',
            'OSRM Alt',
            reqHeaders,
          );
          if (primaryVia.isNotEmpty) return primaryVia;
          return _queryOsrmEndpoint(
            'https://routing.openstreetmap.de/routed-car/route/v1/driving/$viaKey?steps=true&overview=full&geometries=geojson',
            'FOSSGIS Alt',
            reqHeaders,
          );
        }),
      );
      final validDetours = viaRouteBatches
          .expand((list) => list)
          .map((r) => _normalizeRouteMetrics(r, speedReference: opt1))
          .where(
            (r) =>
                _isDistinctRoute(r, opt1) &&
                r.distanceKm <= opt1.distanceKm * 1.95,
          )
          .toList()
        ..sort((a, b) => a.durationMinutes.compareTo(b.durationMinutes));

      if (validDetours.isNotEmpty) {
        final v0 = validDetours.first;
        opt2 = v0.copyWith(
          isOptimal: false,
          viaSummary: v0.viaSummary.isNotEmpty
              ? v0.viaSummary
              : fallbackOptions.last.viaSummary,
        );
      } else {
        opt2 = _normalizeRouteMetrics(
          fallbackOptions.last,
          speedReference: opt1,
        );
      }
    }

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

    NoriRouteMapEngine._routeOptionsCache[cacheKey] = pair;
    NoriRouteMapEngine._osrmCache[cacheKey] = pair.first;
    return pair;
  }

  static Future<DrivingRouteGeometry> fetchDrivingRoute(
    List<LatLngPoint> stops, {
    String? vehicleId,
  }) async {
    final fallback = buildFallbackGeometry(stops);
    if (stops.length < 2 || isFlutterTestEnv) {
      return fallback;
    }

    await NoriRouteMapEngine.syncMapModeFromBackend();
    final modeCfg = NoriRouteMapEngine.mapModeNotifier.value;
    final rawCoordKey = stops
        .map((p) => '${p.lng.toStringAsFixed(5)},${p.lat.toStringAsFixed(5)}')
        .join(';');
    final cacheKey =
        '${modeCfg.engineMode}:${modeCfg.revision}:${vehicleId ?? ''}:$rawCoordKey';
    final cached = NoriRouteMapEngine._osrmCache[cacheKey];
    if (cached != null) return cached;

    if (modeCfg.isCommercialMode) {
      final gwPair = await _queryGatewayRouteOptions(
        stops,
        vehicleId: vehicleId,
      );
      if (gwPair != null && gwPair.isNotEmpty) {
        NoriRouteMapEngine._osrmCache[cacheKey] = gwPair.first;
        return gwPair.first;
      }
    }

    final key = rawCoordKey;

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
                  NoriRouteMapEngine._osrmCache[cacheKey] = result;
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
    double progress01, {
    double? reportedTotalKm,
  }) {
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

    final effectiveTotalKm =
        (reportedTotalKm != null && reportedTotalKm > 0.05)
            ? reportedTotalKm
            : totalLen;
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
          remainingKm: math.max(0.0, effectiveTotalKm * (1.0 - clamped)),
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
