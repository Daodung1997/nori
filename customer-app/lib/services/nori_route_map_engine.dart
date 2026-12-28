import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueNotifier;

import 'nori_transport.dart';

class NoriMapModeConfig {
  const NoriMapModeConfig({
    this.engineMode = 'LEGACY_OSM_OSRM',
    this.gpsSourceMode = 'APP_DEVICE_GPS',
    this.isPeakHourNowVn = false,
    this.useVietmapTiles = false,
    this.useVietmapPlaces = false,
    this.demoPeakTrafficSimulation = false,
    this.trafficAwareActive = false,
    this.modeBadgeVi = '🟢 Option 1: OSM + OSRM',
    this.modeBadgeJa = '🟢 Option 1: OSM + OSRM',
    this.modeBadgeEn = '🟢 Option 1: OSM + OSRM',
    this.attribution = '© OpenStreetMap · Valhalla · OSRM',
    this.loaded = false,
    this.revision = 0,
  });

  final String engineMode;
  final String gpsSourceMode;
  final bool isPeakHourNowVn;
  final bool useVietmapTiles;
  final bool useVietmapPlaces;
  final bool demoPeakTrafficSimulation;
  final bool trafficAwareActive;
  final String modeBadgeVi;
  final String modeBadgeJa;
  final String modeBadgeEn;
  final String attribution;
  final bool loaded;
  final int revision;

  bool get isCommercialMode =>
      engineMode == 'PURE_VIETMAP' ||
      engineMode == 'HYBRID_VIETMAP_GOOGLE_PEAK';

  String badgeForLangCode(String code) {
    if (code == 'ja') return modeBadgeJa;
    if (code == 'en') return modeBadgeEn;
    return modeBadgeVi;
  }
}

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

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.name,
    required this.subtitle,
    required this.point,
    this.isLiveGeocode = false,
  });

  final String name;
  final String subtitle;
  final LatLngPoint point;
  final bool isLiveGeocode;
}

class ResolvedTripStops {
  const ResolvedTripStops({
    required this.pickupLabel,
    required this.dropoffLabel,
    required this.approachStart,
    required this.pickup,
    required this.midWaypoints,
    required this.dropoff,
    this.midLabels = const <String>[],
    this.pickupResolved = true,
    this.midResolved = const <bool>[],
    this.dropoffResolved = true,
  });

  final String pickupLabel;
  final List<String> midLabels;
  final String dropoffLabel;
  final LatLngPoint approachStart;
  final LatLngPoint pickup;
  final List<LatLngPoint> midWaypoints;
  final LatLngPoint dropoff;
  final bool pickupResolved;
  final List<bool> midResolved;
  final bool dropoffResolved;

  List<LatLngPoint> get serviceWaypoints => [
        pickup,
        ...midWaypoints,
        dropoff,
      ];

  List<String> get allStopLabels => [
        pickupLabel,
        ...midLabels,
        dropoffLabel,
      ];

  bool get hasUnresolvedStops =>
      !pickupResolved ||
      !dropoffResolved ||
      midResolved.any((ok) => !ok);

  String get googleMapsDirectionsUrl => googleMapsDirectionsUrlFor(null);

  static String _encodeAddressStop(String label) {
    final trimmed = label.trim();
    final lower = trimmed.toLowerCase();
    final full = (lower.contains('việt nam') || lower.contains('vietnam'))
        ? trimmed
        : '$trimmed, Việt Nam';
    return Uri.encodeQueryComponent(full);
  }

  String googleMapsDirectionsUrlFor(DrivingRouteGeometry? selectedRoute) {
    final origin = pickupResolved
        ? '${pickup.lat.toStringAsFixed(5)},${pickup.lng.toStringAsFixed(5)}'
        : _encodeAddressStop(pickupLabel);
    final dest = dropoffResolved
        ? '${dropoff.lat.toStringAsFixed(5)},${dropoff.lng.toStringAsFixed(5)}'
        : _encodeAddressStop(dropoffLabel);

    final wpTokens = <String>[];
    final midCount = math.max(midWaypoints.length, midLabels.length);
    for (var i = 0; i < midCount; i++) {
      final isOk = i < midResolved.length ? midResolved[i] : (i < midWaypoints.length);
      if (isOk && i < midWaypoints.length) {
        final p = midWaypoints[i];
        wpTokens.add('${p.lat.toStringAsFixed(5)},${p.lng.toStringAsFixed(5)}');
      } else if (i < midLabels.length && midLabels[i].trim().isNotEmpty) {
        wpTokens.add(_encodeAddressStop(midLabels[i]));
      }
    }

    if (wpTokens.isEmpty &&
        selectedRoute != null &&
        pickupResolved &&
        dropoffResolved) {
      final anchor = selectedRoute.corridorAnchorPoint;
      if (anchor != null &&
          anchor.distanceKmTo(pickup) > 0.45 &&
          anchor.distanceKmTo(dropoff) > 0.45) {
        wpTokens.add(
          '${anchor.lat.toStringAsFixed(5)},${anchor.lng.toStringAsFixed(5)}',
        );
      }
    }

    final wp = wpTokens.isNotEmpty ? '&waypoints=${wpTokens.join('%7C')}' : '';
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
    this.congestionDelayMinutes = 0,
    this.trafficLevel = 'NORMAL',
  });

  final List<LatLngPoint> points;
  final double distanceKm;
  final int durationMinutes;
  final bool fromOsrm;
  final String viaSummary;
  final String engineSource;
  final bool isOptimal;
  final int congestionDelayMinutes;
  final String trafficLevel;

  bool get isTrafficJam =>
      trafficLevel == 'TRAFFIC_JAM' || congestionDelayMinutes >= 12;

  bool get isSlowTraffic =>
      !isTrafficJam &&
      (trafficLevel == 'SLOW' || congestionDelayMinutes >= 5);

  LatLngPoint? get corridorAnchorPoint {
    if (points.length < 2) return null;
    return NoriRouteMapEngine.sampleAlongPolyline(points, 0.50).position;
  }

  DrivingRouteGeometry copyWith({
    double? distanceKm,
    int? durationMinutes,
    bool? isOptimal,
    String? viaSummary,
    String? engineSource,
    int? congestionDelayMinutes,
    String? trafficLevel,
  }) {
    return DrivingRouteGeometry(
      points: points,
      distanceKm: distanceKm ?? this.distanceKm,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      fromOsrm: fromOsrm,
      viaSummary: viaSummary ?? this.viaSummary,
      engineSource: engineSource ?? this.engineSource,
      isOptimal: isOptimal ?? this.isOptimal,
      congestionDelayMinutes:
          congestionDelayMinutes ?? this.congestionDelayMinutes,
      trafficLevel: trafficLevel ?? this.trafficLevel,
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
  static final Map<String, LatLngPoint> _geocodeCache = {};

  static final ValueNotifier<NoriMapModeConfig> mapModeNotifier =
      ValueNotifier<NoriMapModeConfig>(const NoriMapModeConfig());
  static String? _customGatewayBaseUrl;
  static String? _gatewayAuthToken;
  static Future<void>? _inflightModeSync;

  static void setGatewayAuthToken(String? token) {
    _gatewayAuthToken = token;
  }

  static Map<String, String> _buildGatewayHeaders({bool jsonBody = false}) {
    final tok = (_gatewayAuthToken != null && _gatewayAuthToken!.isNotEmpty)
        ? _gatewayAuthToken
        : (isFlutterTestEnv ? null : readLocalKV('nori_cus_auth_token'));
    return <String, String>{
      'Accept': 'application/json',
      if (jsonBody) 'Content-Type': 'application/json',
      if (tok != null && tok.isNotEmpty) 'Authorization': 'Bearer $tok',
      if (mapTileHttpHeaders != null &&
          mapTileHttpHeaders!['User-Agent'] != null)
        'User-Agent': mapTileHttpHeaders!['User-Agent']!,
    };
  }

  static String get gatewayBaseUrl => resolveWebAwareBaseUrl(
        _customGatewayBaseUrl ??
            const String.fromEnvironment('NORI_API_BASE', defaultValue: ''),
      );

  static String buildStreetTileUrl(int zoom, int wrappedTx, int ty) {
    if (mapModeNotifier.value.useVietmapTiles) {
      return '$gatewayBaseUrl/map-engine/tiles/$zoom/$wrappedTx/$ty.png';
    }
    return 'https://tile.openstreetmap.de/$zoom/$wrappedTx/$ty.png';
  }

  static void applyMapModeJson(Map<String, dynamic> data) {
    final cur = mapModeNotifier.value;
    final nextEngine =
        (data['engine_mode'] ?? cur.engineMode).toString().trim();
    final nextGpsMode =
        (data['gps_source_mode'] ?? cur.gpsSourceMode).toString().trim();
    final nextPeakNow = data['is_peak_hour_now_vn'] is bool
        ? data['is_peak_hour_now_vn'] as bool
        : cur.isPeakHourNowVn;
    final nextVmTiles = data['use_vietmap_tiles'] is bool
        ? data['use_vietmap_tiles'] as bool
        : cur.useVietmapTiles;
    final nextVmPlaces = data['use_vietmap_places'] is bool
        ? data['use_vietmap_places'] as bool
        : cur.useVietmapPlaces;
    final nextDemoSim = data['demo_peak_traffic_simulation'] is bool
        ? data['demo_peak_traffic_simulation'] as bool
        : cur.demoPeakTrafficSimulation;
    final nextTrafficActive = data['traffic_aware_active'] is bool
        ? data['traffic_aware_active'] as bool
        : cur.trafficAwareActive;
    final nextBadgeVi =
        (data['mode_badge_vi'] ?? cur.modeBadgeVi).toString().trim();
    final nextBadgeJa =
        (data['mode_badge_ja'] ?? cur.modeBadgeJa).toString().trim();
    final nextBadgeEn =
        (data['mode_badge_en'] ?? cur.modeBadgeEn).toString().trim();
    final nextAttr =
        (data['attribution'] ?? cur.attribution).toString().trim();

    final changed = cur.engineMode != nextEngine ||
        cur.useVietmapTiles != nextVmTiles ||
        cur.useVietmapPlaces != nextVmPlaces ||
        cur.trafficAwareActive != nextTrafficActive ||
        cur.demoPeakTrafficSimulation != nextDemoSim;

    if (changed) {
      _osrmCache.clear();
      _routeOptionsCache.clear();
    }

    mapModeNotifier.value = NoriMapModeConfig(
      engineMode: nextEngine.isNotEmpty ? nextEngine : cur.engineMode,
      gpsSourceMode: nextGpsMode.isNotEmpty ? nextGpsMode : cur.gpsSourceMode,
      isPeakHourNowVn: nextPeakNow,
      useVietmapTiles: nextVmTiles,
      useVietmapPlaces: nextVmPlaces,
      demoPeakTrafficSimulation: nextDemoSim,
      trafficAwareActive: nextTrafficActive,
      modeBadgeVi: nextBadgeVi.isNotEmpty ? nextBadgeVi : cur.modeBadgeVi,
      modeBadgeJa: nextBadgeJa.isNotEmpty ? nextBadgeJa : cur.modeBadgeJa,
      modeBadgeEn: nextBadgeEn.isNotEmpty ? nextBadgeEn : cur.modeBadgeEn,
      attribution: nextAttr.isNotEmpty ? nextAttr : cur.attribution,
      loaded: true,
      revision: changed ? cur.revision + 1 : cur.revision,
    );
  }

  static Future<void> syncMapModeFromBackend({
    bool force = false,
    String? baseUrlOverride,
  }) async {
    if (isFlutterTestEnv) return;
    if (baseUrlOverride != null && baseUrlOverride.trim().isNotEmpty) {
      _customGatewayBaseUrl = baseUrlOverride.trim();
    }
    if (mapModeNotifier.value.loaded && !force) return;
    if (_inflightModeSync != null && !force) {
      return _inflightModeSync!;
    }
    final fut = () async {
      try {
        final uri = Uri.parse('$gatewayBaseUrl/map-engine/client-config');
        final resp = await transportHttpRequest(
          method: 'GET',
          uri: uri,
          headers: const <String, String>{'Accept': 'application/json'},
          timeout: const Duration(milliseconds: 3500),
        );
        if (resp.statusCode == 200 && resp.body.isNotEmpty) {
          final decoded = jsonDecode(resp.body);
          if (decoded is Map &&
              decoded['ok'] == true &&
              decoded['data'] is Map) {
            applyMapModeJson(
              Map<String, dynamic>.from(decoded['data'] as Map),
            );
          }
        }
      } catch (_) {
        // Keep safe Option 1 defaults if offline
      } finally {
        _inflightModeSync = null;
      }
    }();
    _inflightModeSync = fut;
    return fut;
  }

  static void cachePlaceCoordinate(String label, LatLngPoint point) {
    final key = _stripVi(label).trim();
    if (key.isNotEmpty) {
      _geocodeCache[key] = point;
    }
  }

  static const List<({List<String> keys, LatLngPoint pt, String name, String area})>
      _landmarks = [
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

  static LatLngPoint branchHubPoint(String branch) {
    final up = branch.trim().toUpperCase();
    if (up.contains('HP')) return const LatLngPoint(20.8615, 106.6835);
    if (up == 'HY') return const LatLngPoint(20.9235, 106.0512);
    if (up.contains('BN')) return const LatLngPoint(21.1578, 106.1322);
    if (up == 'VP') return const LatLngPoint(21.2680, 105.6610);
    if (up.contains('HL')) return const LatLngPoint(21.0067, 105.5339);
    if (up.contains('TL')) return const LatLngPoint(21.1186, 105.7812);
    return const LatLngPoint(21.0321, 105.8126);
  }

  static bool _isVietnamCoord(double lat, double lng) =>
      lat >= 8.0 && lat <= 23.8 && lng >= 102.0 && lng <= 110.2;

  /// Splits `"Điểm đón → Điểm dừng 1 → Điểm trả (Mục đích)"` into ordered stops + optional purpose note.
  static ({List<String> stops, String purposeNote}) parseRouteStopsAndPurpose(
    String raw,
  ) {
    var source = raw.trim();
    if (source.isEmpty) {
      return (stops: const <String>[], purposeNote: '');
    }

    var purpose = '';
    final openIdx = source.lastIndexOf('(');
    if (openIdx >= 3 && source.endsWith(')')) {
      final insideRaw = source.substring(openIdx + 1, source.length - 1).trim();
      final insideNorm = _stripVi(insideRaw);
      const geoHints = [
        'ha noi', 'hai phong', 'bac ninh', 'hung yen', 'vinh phuc',
        'ha nam', 'hai duong', 'bac giang', 'thai nguyen', 'quang ninh',
        'dong anh', 'ha dong', 'soc son', 'me linh',
      ];
      final isGeo = geoHints.any(insideNorm.contains);
      if (!isGeo) {
        purpose = insideRaw;
        source = source.substring(0, openIdx).trim();
      }
    }

    final protected = source.replaceAllMapped(
      RegExp(r'hi-tech', caseSensitive: false),
      (m) => m.group(0)!.replaceAll('-', '__HYPHEN__'),
    );

    final parts = protected
        .split(RegExp(r'\s*(?:→|↔|->|=>|—|–|-|;|\r?\n)\s*'))
        .map((s) => s.replaceAll('__HYPHEN__', '-').trim())
        .where((s) => s.isNotEmpty)
        .toList();

    return (stops: parts, purposeNote: purpose);
  }

  /// Composes clean multi-stop route string `"Điểm 1 → Điểm 2 → Điểm 3 (Mục đích)"`.
  static String composeMultiStopRouteString(
    List<String> stops, {
    String purposeNote = '',
  }) {
    final cleanStops = stops
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (cleanStops.isEmpty) return '';
    final joined = cleanStops.join(' → ');
    final cleanNote = purposeNote.trim();
    return cleanNote.isNotEmpty ? '$joined ($cleanNote)' : joined;
  }

  static LatLngPoint? _parseCoordToken(String raw) {
    var decoded = raw.trim();
    if (decoded.contains('%')) {
      try {
        decoded = Uri.decodeQueryComponent(decoded).trim();
      } catch (_) {}
    }
    final m = RegExp(r'^(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{2,3}\.\d{3,})$')
        .firstMatch(decoded);
    if (m != null) {
      final lat = double.tryParse(m.group(1)!);
      final lng = double.tryParse(m.group(2)!);
      if (lat != null && lng != null && _isVietnamCoord(lat, lng)) {
        return LatLngPoint(lat, lng);
      }
    }
    return null;
  }

  /// Extracts ordered coordinates embedded inside a Google Maps URL (`origin`, `waypoints`, `destination`, `!3d!4d`, `@lat,lng`).
  static List<LatLngPoint> extractCoordsFromGoogleMapsUrl(String mapsUrl) {
    final raw = mapsUrl.trim();
    if (raw.isEmpty) return const <LatLngPoint>[];
    final out = <LatLngPoint>[];

    try {
      final uri = Uri.tryParse(raw);
      if (uri != null) {
        final origin = uri.queryParameters['origin'];
        final dest = uri.queryParameters['destination'];
        final wps = uri.queryParameters['waypoints'];
        final q = uri.queryParameters['q'] ?? uri.queryParameters['query'];

        if (origin != null || dest != null) {
          final oPt = origin != null ? _matchLandmark(origin) : null;
          if (oPt != null) out.add(oPt);
          if (wps != null && wps.isNotEmpty) {
            for (final token in wps.split('|')) {
              final wPt = _matchLandmark(token);
              if (wPt != null) out.add(wPt);
            }
          }
          final dPt = dest != null ? _matchLandmark(dest) : null;
          if (dPt != null) out.add(dPt);
          if (out.isNotEmpty) return out;
        }
        if (q != null) {
          final qPt = _matchLandmark(q);
          if (qPt != null) out.add(qPt);
        }
      }
    } catch (_) {}

    // Extract `!3dLAT!4dLNG` pairs in order
    for (final m
        in RegExp(r'!3d(-?\d{1,2}\.\d{3,})!4d(-?\d{2,3}\.\d{3,})').allMatches(raw)) {
      final lat = double.tryParse(m.group(1)!);
      final lng = double.tryParse(m.group(2)!);
      if (lat != null && lng != null && _isVietnamCoord(lat, lng)) {
        final pt = LatLngPoint(lat, lng);
        if (out.isEmpty || out.last.distanceKmTo(pt) > 0.05) {
          out.add(pt);
        }
      }
    }
    if (out.isNotEmpty) return out;

    // Extract `@LAT,LNG`
    final atMatch =
        RegExp(r'@(-?\d{1,2}\.\d{3,}),(-?\d{2,3}\.\d{3,})').firstMatch(raw);
    if (atMatch != null) {
      final lat = double.tryParse(atMatch.group(1)!);
      final lng = double.tryParse(atMatch.group(2)!);
      if (lat != null && lng != null && _isVietnamCoord(lat, lng)) {
        out.add(LatLngPoint(lat, lng));
      }
    }
    return out;
  }

  static LatLngPoint? matchPlaceCoordinate(String segment) =>
      _matchLandmark(segment);

  static bool isValidVietnamCoord(double lat, double lng) =>
      _isVietnamCoord(lat, lng);

  /// Cleans a single picked place name so internal hyphens or arrows never split a single stop into two.
  static String sanitizeStopLabelForRoute(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final protectedHiTech = trimmed.replaceAllMapped(
      RegExp(r'hi-tech', caseSensitive: false),
      (m) => m.group(0)!.replaceAll('-', '__HYPHEN__'),
    );
    final cleaned = protectedHiTech
        .replaceAll(RegExp(r'\s*(?:→|↔|->|=>)\s*'), ', ')
        .replaceAll(RegExp(r'\s+[—–-]\s+'), ', ')
        .replaceAll('-', '·')
        .replaceAll(';', ',')
        .replaceAll('__HYPHEN__', '-')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    return cleaned.length > 78
        ? '${cleaned.substring(0, 75).trim()}...'
        : cleaned;
  }

  static String buildSinglePointGoogleMapsUrl(
    String label, {
    LatLngPoint? point,
  }) {
    if (point != null && _isVietnamCoord(point.lat, point.lng)) {
      return 'https://www.google.com/maps/search/?api=1&query=${point.lat.toStringAsFixed(5)},${point.lng.toStringAsFixed(5)}';
    }
    final q = label.trim().isNotEmpty ? label.trim() : 'Hanoi, Vietnam';
    return 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeQueryComponent(q)}';
  }

  static PlaceSuggestion? findNearestLandmark(
    LatLngPoint pt, {
    double maxDistanceKm = 0.22,
  }) {
    PlaceSuggestion? best;
    var bestDist = maxDistanceKm;
    for (final lm in _landmarks) {
      final d = lm.pt.distanceKmTo(pt);
      if (d <= bestDist) {
        bestDist = d;
        best = PlaceSuggestion(
          name: lm.name,
          subtitle: lm.area,
          point: lm.pt,
        );
      }
    }
    return best;
  }

  /// Reverse-geocodes a tapped `(lat, lng)` pin on the interactive Map Picker into a clean Vietnamese/JA/EN address.
  static Future<({String label, String fullAddress, LatLngPoint point})>
      reverseGeocodeInVietnam(
    LatLngPoint pt, {
    String langCode = 'vi',
  }) async {
    final nearest = findNearestLandmark(pt, maxDistanceKm: 0.16);
    if (!isFlutterTestEnv) {
      await syncMapModeFromBackend();
      final reqHeaders = <String, String>{
        'Accept': 'application/json',
        if (mapTileHttpHeaders != null &&
            mapTileHttpHeaders!['User-Agent'] != null)
          'User-Agent': mapTileHttpHeaders!['User-Agent']!,
      };
      if (mapModeNotifier.value.useVietmapPlaces) {
        try {
          final gwUrl =
              '$gatewayBaseUrl/map-engine/places/reverse?lat=${pt.lat.toStringAsFixed(6)}&lng=${pt.lng.toStringAsFixed(6)}&lang=${Uri.encodeQueryComponent(langCode)}';
          final gwResp = await transportHttpRequest(
            method: 'GET',
            uri: Uri.parse(gwUrl),
            headers: _buildGatewayHeaders(),
            timeout: const Duration(milliseconds: 3500),
          );
          if (gwResp.statusCode == 200 && gwResp.body.isNotEmpty) {
            final gwJson = jsonDecode(gwResp.body);
            if (gwJson is Map &&
                gwJson['ok'] == true &&
                gwJson['data'] is Map) {
              final d = gwJson['data'] as Map;
              final rawLabel = (d['label'] ?? '').toString().trim();
              final cleanGw = sanitizeStopLabelForRoute(rawLabel);
              if (cleanGw.isNotEmpty) {
                cachePlaceCoordinate(cleanGw, pt);
                final fullAddr = (d['full_address'] ?? '').toString().trim();
                return (
                  label: cleanGw,
                  fullAddress: fullAddr.isNotEmpty ? fullAddr : cleanGw,
                  point: pt,
                );
              }
            }
          }
        } catch (_) {}
      }
      final acceptLang = langCode == 'ja'
          ? 'ja,vi,en'
          : (langCode == 'en' ? 'en,vi' : 'vi,en');
      try {
        final revUrl =
            'https://nominatim.openstreetmap.org/reverse?format=jsonv2&accept-language=${Uri.encodeQueryComponent(acceptLang)}&lat=${pt.lat.toStringAsFixed(6)}&lon=${pt.lng.toStringAsFixed(6)}';
        final resp = await transportHttpRequest(
          method: 'GET',
          uri: Uri.parse(revUrl),
          headers: reqHeaders,
          timeout: const Duration(milliseconds: 3500),
        );
        if (resp.statusCode == 200 && resp.body.isNotEmpty) {
          final decoded = jsonDecode(resp.body);
          if (decoded is Map) {
            final addr = decoded['address'] is Map
                ? (decoded['address'] as Map)
                : const <String, dynamic>{};
            final poi = (decoded['name'] ??
                    addr['building'] ??
                    addr['industrial'] ??
                    addr['office'] ??
                    addr['amenity'] ??
                    addr['tourism'] ??
                    addr['shop'] ??
                    '')
                .toString()
                .trim();
            final house = (addr['house_number'] ?? '').toString().trim();
            final road = (addr['road'] ?? '').toString().trim();
            final houseRoad = [
              if (house.isNotEmpty) house,
              if (road.isNotEmpty) road,
            ].join(' ').trim();
            final district = (addr['city_district'] ??
                    addr['district'] ??
                    addr['county'] ??
                    addr['town'] ??
                    addr['suburb'] ??
                    addr['quarter'] ??
                    '')
                .toString()
                .trim();
            final city =
                (addr['city'] ?? addr['state'] ?? '').toString().trim();

            final parts = <String>[
              if (poi.isNotEmpty) poi else if (houseRoad.isNotEmpty) houseRoad,
              if (poi.isNotEmpty && houseRoad.isNotEmpty && poi != houseRoad)
                houseRoad,
              if (district.isNotEmpty) district,
              if (city.isNotEmpty) city,
            ];
            var shortLabel = parts.take(3).join(', ');
            final display = (decoded['display_name'] ?? '').toString().trim();
            if (shortLabel.isEmpty && display.isNotEmpty) {
              shortLabel = display
                  .split(',')
                  .map((s) => s.trim())
                  .where((s) =>
                      s.isNotEmpty &&
                      !RegExp(r'^\d{5,6}$').hasMatch(s) &&
                      !RegExp(r'^(việt nam|vietnam)$', caseSensitive: false)
                          .hasMatch(s))
                  .take(3)
                  .join(', ');
            }
            final cleanLabel = sanitizeStopLabelForRoute(shortLabel);
            if (cleanLabel.isNotEmpty) {
              cachePlaceCoordinate(cleanLabel, pt);
              return (
                label: cleanLabel,
                fullAddress: display.isNotEmpty ? display : cleanLabel,
                point: pt,
              );
            }
          }
        }
      } catch (_) {}
    }

    if (nearest != null) {
      final cleanNearest = sanitizeStopLabelForRoute(nearest.name);
      cachePlaceCoordinate(cleanNearest, pt);
      return (
        label: cleanNearest,
        fullAddress: '${nearest.name} (${nearest.subtitle})',
        point: pt,
      );
    }

    final coordLabel =
        '${pt.lat.toStringAsFixed(5)}, ${pt.lng.toStringAsFixed(5)}';
    return (label: coordLabel, fullAddress: coordLabel, point: pt);
  }

  /// Applies a picked stop into `currentRoute` (`pickup`, `dropoff`, `add`, or `index`), preserving any trailing `(purposeNote)`.
  static String applyPickedStopToRoute({
    required String currentRoute,
    required String targetKind,
    int targetIndex = 0,
    required String rawStopLabel,
    LatLngPoint? point,
  }) {
    final cleanStop = sanitizeStopLabelForRoute(rawStopLabel);
    if (cleanStop.isEmpty) return currentRoute;
    if (point != null && _isVietnamCoord(point.lat, point.lng)) {
      cachePlaceCoordinate(cleanStop, point);
    }

    final parsed = parseRouteStopsAndPurpose(currentRoute);
    final next = List<String>.from(parsed.stops);

    if (targetKind == 'pickup') {
      if (next.isEmpty) {
        next.add(cleanStop);
      } else {
        next[0] = cleanStop;
      }
    } else if (targetKind == 'dropoff') {
      if (next.length <= 1) {
        next.add(cleanStop);
      } else {
        next[next.length - 1] = cleanStop;
      }
    } else if (targetKind == 'index') {
      if (targetIndex >= 0 && targetIndex < next.length) {
        next[targetIndex] = cleanStop;
      } else {
        next.add(cleanStop);
      }
    } else {
      next.add(cleanStop);
    }

    return composeMultiStopRouteString(next, purposeNote: parsed.purposeNote);
  }

  static String removeStopFromRoute(String currentRoute, int index) {
    final parsed = parseRouteStopsAndPurpose(currentRoute);
    if (index < 0 || index >= parsed.stops.length) return currentRoute;
    final next = List<String>.from(parsed.stops)..removeAt(index);
    return composeMultiStopRouteString(next, purposeNote: parsed.purposeNote);
  }

  static LatLngPoint? _matchLandmark(String segment) {
    final cleanSeg = parseRouteStopsAndPurpose(segment).stops.isNotEmpty
        ? parseRouteStopsAndPurpose(segment).stops.first
        : segment.trim();
    if (cleanSeg.isEmpty) return null;

    final directCoord = _parseCoordToken(cleanSeg);
    if (directCoord != null) return directCoord;

    final coordMatch =
        RegExp(r'(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{2,3}\.\d{3,})')
            .firstMatch(cleanSeg);
    if (coordMatch != null) {
      final lat = double.tryParse(coordMatch.group(1)!);
      final lng = double.tryParse(coordMatch.group(2)!);
      if (lat != null && lng != null && _isVietnamCoord(lat, lng)) {
        return LatLngPoint(lat, lng);
      }
    }

    final norm = _stripVi(cleanSeg).trim();
    final cached = _geocodeCache[norm];
    if (cached != null) return cached;

    for (final lm in _landmarks) {
      for (final k in lm.keys) {
        if (norm.contains(k) || cleanSeg.contains(k)) {
          return lm.pt;
        }
      }
    }
    return null;
  }

  /// Builds a multi-stop Google Maps Directions URL right from a list of stop labels or route string.
  static String buildMultiStopGoogleMapsUrl(
    List<String> stops, {
    String branch = 'HN',
  }) {
    final clean = stops
        .map((s) => parseRouteStopsAndPurpose(s).stops.isNotEmpty
            ? parseRouteStopsAndPurpose(s).stops.first
            : s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (clean.isEmpty) return '';

    String encodeStop(String label) {
      final pt = _matchLandmark(label);
      if (pt != null) {
        return '${pt.lat.toStringAsFixed(5)},${pt.lng.toStringAsFixed(5)}';
      }
      return ResolvedTripStops._encodeAddressStop(label);
    }

    if (clean.length == 1) {
      return 'https://www.google.com/maps/search/?api=1&query=${encodeStop(clean.first)}';
    }
    final origin = encodeStop(clean.first);
    final dest = encodeStop(clean.last);
    final mids = clean.length > 2
        ? clean.sublist(1, clean.length - 1).map(encodeStop).join('%7C')
        : '';
    final wp = mids.isNotEmpty ? '&waypoints=$mids' : '';
    return 'https://www.google.com/maps/dir/?api=1&origin=$origin&destination=$dest$wp&travelmode=driving';
  }

  /// Resolves unknown Vietnamese addresses online via OSM Nominatim/Photon first,
  /// then builds an accurate coordinate-backed multi-stop Google Maps Directions URL.
  static Future<String> buildMultiStopGoogleMapsUrlAsync(
    String routeText, {
    String branch = 'HN',
  }) async {
    final stops = parseRouteStopsAndPurpose(routeText).stops;
    if (stops.isEmpty) return '';
    if (!isFlutterTestEnv) {
      final tasks = <Future<void>>[];
      for (final seg in stops) {
        if (_matchLandmark(seg) == null && seg.trim().length >= 3) {
          tasks.add(geocodeAddressInVietnam(seg, branch: branch));
        }
      }
      if (tasks.isNotEmpty) {
        await Future.wait(tasks);
      }
    }
    return buildMultiStopGoogleMapsUrl(stops, branch: branch);
  }

  /// Instant local + online OpenStreetMap (Photon + Nominatim) Vietnam address suggestions for Autocomplete.
  static List<PlaceSuggestion> localPlaceSuggestions(
    String query, {
    String branch = 'HN',
    int limit = 6,
  }) {
    final clean = query.trim();
    final norm = _stripVi(clean);
    final hub = branchHubPoint(branch);
    final scored = <({PlaceSuggestion item, double score})>[];

    for (final lm in _landmarks) {
      final normName = _stripVi(lm.name);
      final normArea = _stripVi(lm.area);
      var matched = clean.isEmpty;
      var boost = 0.0;
      if (!matched) {
        if (normName.startsWith(norm)) {
          matched = true;
          boost = 100.0;
        } else if (normName.contains(norm) || normArea.contains(norm)) {
          matched = true;
          boost = 60.0;
        } else if (lm.keys.any((k) => k.contains(norm) || norm.contains(k))) {
          matched = true;
          boost = 45.0;
        }
      }
      if (matched) {
        final distPenalty = hub.distanceKmTo(lm.pt) * 0.25;
        scored.add((
          item: PlaceSuggestion(
            name: lm.name,
            subtitle: lm.area,
            point: lm.pt,
          ),
          score: boost - distPenalty,
        ));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(limit).map((e) => e.item).toList();
  }

  static Future<List<PlaceSuggestion>> searchPlaceSuggestions(
    String query, {
    String branch = 'HN',
    int limit = 7,
  }) async {
    final local = localPlaceSuggestions(query, branch: branch, limit: limit);
    final clean = query.trim();
    if (clean.length < 3 || isFlutterTestEnv) {
      return local;
    }

    final hub = branchHubPoint(branch);
    final reqHeaders = <String, String>{
      'Accept': 'application/json',
      if (mapTileHttpHeaders != null &&
          mapTileHttpHeaders!['User-Agent'] != null)
        'User-Agent': mapTileHttpHeaders!['User-Agent']!,
    };

    final liveResults = <PlaceSuggestion>[];
    await syncMapModeFromBackend();

    if (mapModeNotifier.value.useVietmapPlaces) {
      try {
        final gwUrl =
            '$gatewayBaseUrl/map-engine/places/search?q=${Uri.encodeQueryComponent(clean)}&limit=$limit';
        final gwResp = await transportHttpRequest(
          method: 'GET',
          uri: Uri.parse(gwUrl),
          headers: _buildGatewayHeaders(),
          timeout: const Duration(milliseconds: 3500),
        );
        if (gwResp.statusCode == 200 && gwResp.body.isNotEmpty) {
          final gwJson = jsonDecode(gwResp.body);
          if (gwJson is Map &&
              gwJson['ok'] == true &&
              gwJson['data'] is Map &&
              (gwJson['data'] as Map)['items'] is List) {
            for (final item in (gwJson['data'] as Map)['items'] as List) {
              if (item is! Map) continue;
              final lat = (item['lat'] as num?)?.toDouble();
              final lng = (item['lng'] as num?)?.toDouble();
              final name = (item['name'] ?? '').toString().trim();
              if (lat == null ||
                  lng == null ||
                  name.isEmpty ||
                  !_isVietnamCoord(lat, lng)) {
                continue;
              }
              final subtitle =
                  (item['subtitle'] ?? 'Việt Nam').toString().trim();
              final pt = LatLngPoint(lat, lng);
              cachePlaceCoordinate(name, pt);
              liveResults.add(
                PlaceSuggestion(
                  name: name,
                  subtitle: subtitle,
                  point: pt,
                  isLiveGeocode: true,
                ),
              );
            }
          }
        }
      } catch (_) {}
    }

    // 1. Try OpenStreetMap Nominatim strictly within Vietnam (`countrycodes=vn`)
    if (liveResults.isEmpty) {
      try {
        final qParam = Uri.encodeQueryComponent('$clean, Việt Nam');
        final nomUrl =
            'https://nominatim.openstreetmap.org/search?format=jsonv2&countrycodes=vn&addressdetails=1&limit=5&accept-language=vi&q=$qParam';
        final resp = await transportHttpRequest(
          method: 'GET',
          uri: Uri.parse(nomUrl),
          headers: reqHeaders,
          timeout: const Duration(milliseconds: 3500),
        );
        if (resp.statusCode == 200 && resp.body.isNotEmpty) {
          final decoded = jsonDecode(resp.body);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is! Map) continue;
              final lat = double.tryParse(item['lat']?.toString() ?? '');
              final lng = double.tryParse(item['lon']?.toString() ?? '');
              final display = (item['display_name'] ?? '').toString().trim();
              if (lat == null ||
                  lng == null ||
                  display.isEmpty ||
                  !_isVietnamCoord(lat, lng)) {
                continue;
              }
              final parts = display
                  .split(',')
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty && s.toLowerCase() != 'việt nam')
                  .toList();
              final title = parts.take(2).join(', ');
              final sub =
                  parts.length > 2 ? parts.skip(2).take(3).join(', ') : display;
              final pt = LatLngPoint(lat, lng);
              cachePlaceCoordinate(title, pt);
              liveResults.add(
                PlaceSuggestion(
                  name: title.isNotEmpty ? title : clean,
                  subtitle: sub,
                  point: pt,
                  isLiveGeocode: true,
                ),
              );
            }
          }
        }
      } catch (_) {}
    }

    // 2. Fallback to Photon Komoot OSM search biased to branch hub if Nominatim had 0 results
    if (liveResults.isEmpty) {
      try {
        final qParam = Uri.encodeQueryComponent(clean);
        final photonUrl =
            'https://photon.komoot.io/api/?q=$qParam&lat=${hub.lat}&lon=${hub.lng}&limit=5';
        final resp = await transportHttpRequest(
          method: 'GET',
          uri: Uri.parse(photonUrl),
          headers: reqHeaders,
          timeout: const Duration(milliseconds: 3200),
        );
        if (resp.statusCode == 200 && resp.body.isNotEmpty) {
          final decoded = jsonDecode(resp.body);
          if (decoded is Map && decoded['features'] is List) {
            for (final feat in decoded['features'] as List) {
              if (feat is! Map) continue;
              final geom = feat['geometry'];
              final props = feat['properties'];
              if (geom is! Map || props is! Map) continue;
              final coords = geom['coordinates'];
              if (coords is! List || coords.length < 2) continue;
              final lng = (coords[0] as num).toDouble();
              final lat = (coords[1] as num).toDouble();
              if (!_isVietnamCoord(lat, lng)) continue;
              final name = (props['name'] ?? props['street'] ?? '').toString().trim();
              if (name.isEmpty) continue;
              final subParts = <String>[
                if (props['street'] != null && props['street'].toString() != name)
                  props['street'].toString(),
                if (props['district'] != null) props['district'].toString(),
                if (props['city'] != null) props['city'].toString(),
              ];
              final pt = LatLngPoint(lat, lng);
              cachePlaceCoordinate(name, pt);
              liveResults.add(
                PlaceSuggestion(
                  name: name,
                  subtitle: subParts.isNotEmpty ? subParts.join(', ') : 'Việt Nam',
                  point: pt,
                  isLiveGeocode: true,
                ),
              );
            }
          }
        }
      } catch (_) {}
    }

    final merged = <PlaceSuggestion>[...local];
    for (final lr in liveResults) {
      final dup = merged.any(
        (m) =>
            m.point.distanceKmTo(lr.point) < 0.18 ||
            _stripVi(m.name) == _stripVi(lr.name),
      );
      if (!dup) {
        merged.add(lr);
      }
    }
    return merged.take(limit).toList();
  }

  /// Geocodes a single arbitrary Vietnamese address string via cache -> landmark -> OSM Nominatim/Photon.
  static Future<LatLngPoint?> geocodeAddressInVietnam(
    String rawSegment, {
    String branch = 'HN',
  }) async {
    final direct = _matchLandmark(rawSegment);
    if (direct != null) return direct;
    if (isFlutterTestEnv) return null;

    final parsed = parseRouteStopsAndPurpose(rawSegment);
    final clean = parsed.stops.isNotEmpty ? parsed.stops.first : rawSegment.trim();
    if (clean.length < 2) return null;

    final suggestions = await searchPlaceSuggestions(
      clean,
      branch: branch,
      limit: 3,
    );
    final liveHits = suggestions.where((s) => s.isLiveGeocode).toList();
    if (liveHits.isNotEmpty) {
      final best = liveHits.first.point;
      cachePlaceCoordinate(clean, best);
      cachePlaceCoordinate(rawSegment, best);
      return best;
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
    final parsed = parseRouteStopsAndPurpose(source);
    final rawParts = parsed.stops;
    final urlCoords = extractCoordsFromGoogleMapsUrl(mapsUrl);

    final hub = branchHubPoint(branch);
    final isHp = branch.toUpperCase().contains('HP');
    final defaultOrigin = isHp
        ? const LatLngPoint(20.8615, 106.6835)
        : hub;
    final defaultDest = isHp
        ? const LatLngPoint(20.8354, 106.7621)
        : const LatLngPoint(21.1186, 105.7812);

    if (rawParts.length >= 2) {
      final pts = <LatLngPoint?>[];
      for (var i = 0; i < rawParts.length; i++) {
        var hit = _matchLandmark(rawParts[i]);
        if (hit == null && urlCoords.length == rawParts.length) {
          hit = urlCoords[i];
        } else if (hit == null && i == 0 && urlCoords.isNotEmpty) {
          hit = urlCoords.first;
        } else if (hit == null &&
            i == rawParts.length - 1 &&
            urlCoords.length >= 2) {
          hit = urlCoords.last;
        }
        pts.add(hit);
      }

      final pickupOk = pts.first != null;
      final dropoffOk = pts.last != null;
      final pickup = pts.first ?? defaultOrigin;
      final dropoff = pts.last ??
          (pickup.distanceKmTo(defaultDest) > 1.0
              ? defaultDest
              : const LatLngPoint(21.0285, 105.8542));

      final midLabels = rawParts.length > 2
          ? rawParts.sublist(1, rawParts.length - 1)
          : const <String>[];
      final midPts = <LatLngPoint>[];
      final midOk = <bool>[];
      for (var i = 0; i < midLabels.length; i++) {
        final p = pts[i + 1];
        if (p != null) {
          midPts.add(p);
          midOk.add(true);
        } else {
          // Smoothly interpolate provisional midpoint along pickup -> dropoff until async geocoder resolves exact coord
          final frac = (i + 1) / (midLabels.length + 1);
          midPts.add(
            LatLngPoint(
              pickup.lat + (dropoff.lat - pickup.lat) * frac,
              pickup.lng + (dropoff.lng - pickup.lng) * frac,
            ),
          );
          midOk.add(false);
        }
      }

      return ResolvedTripStops(
        pickupLabel: rawParts.first,
        midLabels: midLabels,
        dropoffLabel: rawParts.last,
        approachStart: LatLngPoint(pickup.lat - 0.0095, pickup.lng - 0.0090),
        pickup: pickup,
        midWaypoints: midPts,
        dropoff: dropoff,
        pickupResolved: pickupOk,
        midResolved: midOk,
        dropoffResolved: dropoffOk,
      );
    }

    // Fallback when fewer than 2 explicit arrow-delimited segments exist
    final resolvedPts = <LatLngPoint>[];
    final labels = <String>[];
    for (final part in rawParts) {
      final hit = _matchLandmark(part);
      if (hit != null) {
        resolvedPts.add(hit);
        labels.add(part);
      }
    }
    if (resolvedPts.length < 2) {
      for (final c in urlCoords) {
        if (!resolvedPts.any((p) => p.distanceKmTo(c) < 0.20)) {
          resolvedPts.add(c);
          labels.add('${c.lat.toStringAsFixed(4)}, ${c.lng.toStringAsFixed(4)}');
        }
      }
    }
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

    final pickupOk = resolvedPts.isNotEmpty;
    final dropoffOk = resolvedPts.length >= 2;
    final pickup = pickupOk ? resolvedPts.first : defaultOrigin;
    final dropoff = dropoffOk
        ? resolvedPts.last
        : (pickup.distanceKmTo(defaultDest) > 1.0
            ? defaultDest
            : const LatLngPoint(21.0285, 105.8542));
    final mids = resolvedPts.length > 2
        ? resolvedPts.sublist(1, resolvedPts.length - 1)
        : const <LatLngPoint>[];
    final midLbls = labels.length > 2
        ? labels.sublist(1, labels.length - 1)
        : const <String>[];

    return ResolvedTripStops(
      pickupLabel: rawParts.isNotEmpty
          ? rawParts.first
          : (labels.isNotEmpty ? labels.first : 'Điểm đón'),
      midLabels: midLbls,
      dropoffLabel: rawParts.length >= 2
          ? rawParts.last
          : (labels.length >= 2
              ? labels.last
              : (rawParts.isNotEmpty ? rawParts.first : 'Điểm đến')),
      approachStart: LatLngPoint(pickup.lat - 0.0095, pickup.lng - 0.0090),
      pickup: pickup,
      midWaypoints: mids,
      dropoff: dropoff,
      pickupResolved: pickupOk,
      midResolved: List<bool>.filled(mids.length, true),
      dropoffResolved: dropoffOk,
    );
  }

  /// Asynchronously geocodes any custom street/building stops not yet in `_landmarks`
  /// so multi-stop text routes without a Google Maps URL still pinpoint every stop accurately.
  static Future<ResolvedTripStops> resolveTripStopsAsync({
    required String routeText,
    String fallbackRouteVi = '',
    String mapsUrl = '',
    String branch = 'HN',
  }) async {
    final initial = resolveTripStops(
      routeText: routeText,
      fallbackRouteVi: fallbackRouteVi,
      mapsUrl: mapsUrl,
      branch: branch,
    );
    if (!initial.hasUnresolvedStops || isFlutterTestEnv) {
      return initial;
    }

    final tasks = <Future<void>>[];
    if (!initial.pickupResolved && initial.pickupLabel.trim().isNotEmpty) {
      tasks.add(geocodeAddressInVietnam(initial.pickupLabel, branch: branch));
    }
    for (var i = 0; i < initial.midLabels.length; i++) {
      final ok = i < initial.midResolved.length && initial.midResolved[i];
      if (!ok && initial.midLabels[i].trim().isNotEmpty) {
        tasks.add(geocodeAddressInVietnam(initial.midLabels[i], branch: branch));
      }
    }
    if (!initial.dropoffResolved && initial.dropoffLabel.trim().isNotEmpty) {
      tasks.add(geocodeAddressInVietnam(initial.dropoffLabel, branch: branch));
    }

    if (tasks.isNotEmpty) {
      await Future.wait(tasks);
    }

    return resolveTripStops(
      routeText: routeText,
      fallbackRouteVi: fallbackRouteVi,
      mapsUrl: mapsUrl,
      branch: branch,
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
        if (lat != null && lng != null && _isVietnamCoord(lat, lng)) {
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
        uri: Uri.parse('$gatewayBaseUrl/map-engine/route'),
        headers: _buildGatewayHeaders(jsonBody: true),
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

    await syncMapModeFromBackend();
    final modeCfg = mapModeNotifier.value;
    final rawCoordKey = stops
        .map((p) => '${p.lng.toStringAsFixed(5)},${p.lat.toStringAsFixed(5)}')
        .join(';');
    final cacheKey =
        '${modeCfg.engineMode}:${modeCfg.revision}:${vehicleId ?? ''}:$rawCoordKey';
    final cached = _routeOptionsCache[cacheKey];
    if (cached != null && cached.isNotEmpty) return cached;

    if (modeCfg.isCommercialMode) {
      final gwPair = await _queryGatewayRouteOptions(
        stops,
        vehicleId: vehicleId,
      );
      if (gwPair != null && gwPair.isNotEmpty) {
        _routeOptionsCache[cacheKey] = gwPair;
        _osrmCache[cacheKey] = gwPair.first;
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

    _routeOptionsCache[cacheKey] = pair;
    _osrmCache[cacheKey] = pair.first;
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

    await syncMapModeFromBackend();
    final modeCfg = mapModeNotifier.value;
    final rawCoordKey = stops
        .map((p) => '${p.lng.toStringAsFixed(5)},${p.lat.toStringAsFixed(5)}')
        .join(';');
    final cacheKey =
        '${modeCfg.engineMode}:${modeCfg.revision}:${vehicleId ?? ''}:$rawCoordKey';
    final cached = _osrmCache[cacheKey];
    if (cached != null) return cached;

    if (modeCfg.isCommercialMode) {
      final gwPair = await _queryGatewayRouteOptions(
        stops,
        vehicleId: vehicleId,
      );
      if (gwPair != null && gwPair.isNotEmpty) {
        _osrmCache[cacheKey] = gwPair.first;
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
                  _osrmCache[cacheKey] = result;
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
