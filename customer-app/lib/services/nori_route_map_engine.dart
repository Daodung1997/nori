import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueNotifier;

import 'nori_transport.dart';

part 'nori_route_map_hazards_and_corridors.dart';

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
      _landmarks = _noriVietnamLandmarks;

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

  static DrivingRouteGeometry buildFallbackGeometry(List<LatLngPoint> stops) =>
      _NoriRouteCorridors.buildFallbackGeometry(stops);

  static DrivingRouteGeometry buildSecondaryFallbackGeometry(
    List<LatLngPoint> stops,
  ) =>
      _NoriRouteCorridors.buildSecondaryFallbackGeometry(stops);

  static List<DrivingRouteGeometry> buildFallbackRouteOptions(
    List<LatLngPoint> stops,
  ) =>
      _NoriRouteCorridors.buildFallbackRouteOptions(stops);

  static List<LatLngPoint> decodePolyline6(String encoded) =>
      _NoriRouteCorridors.decodePolyline6(encoded);

  static ({LatLngPoint selectedAnchor, LatLngPoint? alternateAnchor})
      computeSeparatedRouteAnchors(
    DrivingRouteGeometry selected,
    DrivingRouteGeometry? alternate,
  ) =>
          _NoriRouteCorridors.computeSeparatedRouteAnchors(selected, alternate);

  static Future<List<DrivingRouteGeometry>> fetchDrivingRouteOptions(
    List<LatLngPoint> stops, {
    String? vehicleId,
  }) =>
      _NoriRouteCorridors.fetchDrivingRouteOptions(stops, vehicleId: vehicleId);

  static Future<DrivingRouteGeometry> fetchDrivingRoute(
    List<LatLngPoint> stops, {
    String? vehicleId,
  }) =>
      _NoriRouteCorridors.fetchDrivingRoute(stops, vehicleId: vehicleId);

  static PolylineSample sampleAlongPolyline(
    List<LatLngPoint> poly,
    double progress01, {
    double? reportedTotalKm,
  }) =>
      _NoriRouteCorridors.sampleAlongPolyline(
        poly,
        progress01,
        reportedTotalKm: reportedTotalKm,
      );
}
