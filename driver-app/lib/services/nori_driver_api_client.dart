import 'dart:async';
import 'dart:convert';

import '../repositories/driver_repository.dart';
import 'nori_transport.dart';

class DriverApiResult<T> {
  const DriverApiResult({
    required this.statusCode,
    required this.ok,
    this.code,
    this.data,
  });

  final int statusCode;
  final bool ok;
  final String? code;
  final T? data;
}

/// Pure-Dart REST + WebSocket client connecting Driver App (iOS & Android)
/// to the Rust Axum API server (`https://nori-api-server.onrender.com/api/v1`).
/// Falls back cleanly to offline mode when unreachable or during `flutter test`.
class NoriDriverApiClient {
  NoriDriverApiClient({String? baseUrl})
      : _configuredBaseUrl = baseUrl ??
            const String.fromEnvironment(
              'NORI_API_BASE',
              defaultValue: 'https://nori-api-server.onrender.com/api/v1',
            ) {
    if (!isTestEnv) {
      authToken = readLocalKV('nori_drv_auth_token');
      refreshToken = readLocalKV('nori_drv_refresh_token');
      biometricToken = readLocalKV('nori_drv_bio_enrolled') == '1'
          ? readLocalKV('nori_drv_bio_token')
          : null;
    }
  }

  String? pendingBiometricToken;

  void commitDeviceBiometricEnrollment({
    required String driverId,
    required String identifier,
    required String displayName,
    required String token,
  }) {
    biometricToken = token;
    pendingBiometricToken = token;
    writeLocalKV('nori_drv_bio_enrolled', '1');
    writeLocalKV('nori_drv_bio_driver_id', driverId);
    writeLocalKV('nori_drv_bio_ident', identifier);
    writeLocalKV('nori_drv_bio_name', displayName);
    writeLocalKV('nori_drv_bio_token', token);
  }

  void clearDeviceBiometricEnrollment() {
    biometricToken = null;
    writeLocalKV('nori_drv_bio_enrolled', null);
    writeLocalKV('nori_drv_bio_driver_id', null);
    writeLocalKV('nori_drv_bio_ident', null);
    writeLocalKV('nori_drv_bio_name', null);
    writeLocalKV('nori_drv_bio_token', null);
  }

  final String _configuredBaseUrl;
  String? _resolvedBaseUrl;
  String? authToken;
  String? refreshToken;
  String? biometricToken;
  String? lastOtpPreview;
  bool isOnline = false;
  Future<bool>? _activeRefreshFuture;

  NoriWsSubscription? _ws;
  Timer? _reconnectTimer;
  bool _disposed = false;
  int _suppressWsUntilMs = 0;

  static bool get isTestEnv => isFlutterTestEnv;

  String get activeBaseUrl =>
      resolveWebAwareBaseUrl(_resolvedBaseUrl ?? _configuredBaseUrl);

  void markLocalMutation() {
    _suppressWsUntilMs = DateTime.now().millisecondsSinceEpoch + 900;
  }

  bool _isAuthBypassRefreshPath(String path) {
    return path.startsWith('/auth/customer/login') ||
        path.startsWith('/auth/driver/login') ||
        path.startsWith('/auth/web/login') ||
        path.startsWith('/auth/refresh') ||
        path.startsWith('/auth/logout') ||
        path.startsWith('/auth/otp/') ||
        path.startsWith('/auth/password/');
  }

  Future<DriverApiResult<Map<String, dynamic>>> _sendOnce(
    String path, {
    required String method,
    Object? body,
    required bool includeAuthHeader,
    required Duration timeout,
  }) async {
    if (isTestEnv || _disposed) {
      return const DriverApiResult(statusCode: 0, ok: false);
    }

    final candidates = <String>[activeBaseUrl];
    if (_resolvedBaseUrl == null &&
        isAndroidPlatform &&
        activeBaseUrl.contains('localhost')) {
      candidates.add(activeBaseUrl.replaceFirst('localhost', '10.0.2.2'));
    }

    for (final base in candidates) {
      try {
        final uri = Uri.parse('$base$path');
        final headers = <String, String>{
          'Accept': 'application/json',
        };
        if (includeAuthHeader && authToken != null && authToken!.isNotEmpty) {
          headers['Authorization'] = 'Bearer $authToken';
        }
        String? encodedBody;
        if (body != null) {
          encodedBody = jsonEncode(body);
          headers['Content-Type'] = 'application/json; charset=utf-8';
        }
        final resp = await transportHttpRequest(
          method: method,
          uri: uri,
          headers: headers,
          body: encodedBody,
          timeout: timeout,
        );
        _resolvedBaseUrl = base;
        isOnline = true;

        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) {
          final ok = decoded['ok'] == true;
          final code = decoded['code']?.toString();
          final dataField = decoded['data'];
          return DriverApiResult<Map<String, dynamic>>(
            statusCode: resp.statusCode,
            ok: ok,
            code: code,
            data: dataField is Map<String, dynamic>
                ? dataField
                : <String, dynamic>{'value': dataField},
          );
        }
      } catch (_) {
        // try next candidate
      }
    }

    isOnline = false;
    return const DriverApiResult(statusCode: 0, ok: false);
  }

  Future<bool> refreshAccessToken() {
    if (_activeRefreshFuture != null) return _activeRefreshFuture!;
    final rt = refreshToken;
    if (rt == null || rt.isEmpty || isTestEnv || _disposed) {
      return Future<bool>.value(false);
    }
    final fut = () async {
      try {
        final res = await _sendOnce(
          '/auth/refresh',
          method: 'POST',
          body: {'refresh_token': rt},
          includeAuthHeader: false,
          timeout: const Duration(seconds: 20),
        );
        if (res.statusCode == 200 && res.ok && res.data != null) {
          final newTok = res.data!['token']?.toString();
          final newRt = res.data!['refresh_token']?.toString();
          if (newTok != null &&
              newTok.isNotEmpty &&
              newRt != null &&
              newRt.isNotEmpty) {
            authToken = newTok;
            refreshToken = newRt;
            writeLocalKV('nori_drv_auth_token', newTok);
            writeLocalKV('nori_drv_refresh_token', newRt);
            return true;
          }
        }
        if (res.statusCode == 401) {
          authToken = null;
          refreshToken = null;
          writeLocalKV('nori_drv_auth_token', null);
          writeLocalKV('nori_drv_refresh_token', null);
        }
        return false;
      } finally {
        _activeRefreshFuture = null;
      }
    }();
    _activeRefreshFuture = fut;
    return fut;
  }

  Future<void> logout({bool allDevices = false}) async {
    final prevTok = authToken;
    final prevRt = refreshToken;
    authToken = null;
    refreshToken = null;
    if (!isTestEnv) {
      writeLocalKV('nori_drv_auth_token', null);
      writeLocalKV('nori_drv_refresh_token', null);
      writeLocalKV('nori_drv_active_session', null);
    }
    _reconnectTimer?.cancel();
    _ws?.close();
    _ws = null;
    if (isTestEnv || _disposed || (prevRt == null && prevTok == null)) return;
    try {
      final base = activeBaseUrl;
      final headers = <String, String>{
        'Accept': 'application/json',
        'Content-Type': 'application/json; charset=utf-8',
      };
      if (prevTok != null && prevTok.isNotEmpty) {
        headers['Authorization'] = 'Bearer $prevTok';
      }
      await transportHttpRequest(
        method: 'POST',
        uri: Uri.parse('$base/auth/logout'),
        headers: headers,
        body: jsonEncode({
          'refresh_token': prevRt,
          'all_devices': allDevices,
        }),
        timeout: const Duration(seconds: 10),
      );
    } catch (_) {
      // ignore network error during client sign-out
    }
  }

  Future<DriverApiResult<Map<String, dynamic>>> requestJson(
    String path, {
    String method = 'GET',
    Object? body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final res = await _sendOnce(
      path,
      method: method,
      body: body,
      includeAuthHeader: true,
      timeout: timeout,
    );
    if (res.statusCode == 401 &&
        !_isAuthBypassRefreshPath(path) &&
        refreshToken != null &&
        refreshToken!.isNotEmpty) {
      final refreshed = await refreshAccessToken();
      if (refreshed) {
        return _sendOnce(
          path,
          method: method,
          body: body,
          includeAuthHeader: true,
          timeout: timeout,
        );
      }
    }
    return res;
  }

  Future<DriverSeedSnapshot?> fetchBootstrapSnapshot() async {
    if ((authToken == null || authToken!.isEmpty) &&
        refreshToken != null &&
        refreshToken!.isNotEmpty) {
      await refreshAccessToken();
    }
    if (authToken == null || authToken!.isEmpty) return null;
    final res = await requestJson('/bootstrap');
    if (res.ok && res.data != null) {
      return DriverSeedSnapshot.fromBootstrapJson(res.data!);
    }
    return null;
  }

  Future<Map<String, dynamic>?> fetchScreenSync({
    required String screen,
    String? collection,
  }) async {
    if ((authToken == null || authToken!.isEmpty) &&
        refreshToken != null &&
        refreshToken!.isNotEmpty) {
      await refreshAccessToken();
    }
    if (authToken == null || authToken!.isEmpty) return null;
    final qp = <String>[
      if (screen.isNotEmpty) 'screen=${Uri.encodeQueryComponent(screen)}',
      if (collection != null && collection.isNotEmpty)
        'collection=${Uri.encodeQueryComponent(collection)}',
    ].join('&');
    final path = qp.isEmpty ? '/mobile/screen-sync' : '/mobile/screen-sync?$qp';
    final res = await requestJson(path, timeout: const Duration(seconds: 20));
    if (res.ok && res.data != null) {
      return res.data;
    }
    return null;
  }

  Future<DriverSeedSnapshot?> resetDemoRemote() async {
    markLocalMutation();
    final res = await requestJson('/demo/reset', method: 'POST');
    if (res.ok && res.data != null) {
      return DriverSeedSnapshot.fromBootstrapJson(res.data!);
    }
    return null;
  }

  Future<DriverApiResult<Map<String, dynamic>>> loginDriver({
    required String identifier,
    String? password,
    bool useFaceId = false,
  }) async {
    final res = await requestJson(
      '/auth/driver/login',
      method: 'POST',
      body: {
        'identifier': identifier,
        'password': ?password,
        'use_face_id': useFaceId,
        if (useFaceId && biometricToken != null) 'biometric_token': biometricToken,
      },
    );
    if (res.ok && res.data != null) {
      final tok = res.data!['token']?.toString();
      if (tok != null && tok.isNotEmpty) {
        authToken = tok;
        if (!isTestEnv) writeLocalKV('nori_drv_auth_token', tok);
      }
      final rt = res.data!['refresh_token']?.toString();
      if (rt != null && rt.isNotEmpty) {
        refreshToken = rt;
        if (!isTestEnv) writeLocalKV('nori_drv_refresh_token', rt);
      }
      final acc = res.data!['account'];
      final faceEnabledOnServer =
          acc is Map ? (acc['face_id_enabled'] != false) : true;
      final bio = res.data!['biometric_token']?.toString();
      pendingBiometricToken =
          (faceEnabledOnServer && bio != null && bio.isNotEmpty) ? bio : null;

      if (acc is Map) {
        final drvId = acc['driver_id']?.toString() ?? '';
        final accPhone = acc['phone']?.toString() ?? identifier;
        final accName = acc['full_name']?.toString() ?? '';
        if (!isTestEnv) {
          if (drvId.isNotEmpty) writeLocalKV('nori_drv_driver_id', drvId);
          writeLocalKV('nori_drv_active_session', '1');
        }
        final alreadyEnrolledForThisDriver =
            readLocalKV('nori_drv_bio_enrolled') == '1' &&
                readLocalKV('nori_drv_bio_driver_id') == drvId &&
                drvId.isNotEmpty;
        if (alreadyEnrolledForThisDriver) {
          if (faceEnabledOnServer && bio != null && bio.isNotEmpty) {
            commitDeviceBiometricEnrollment(
              driverId: drvId,
              identifier: accPhone,
              displayName: accName,
              token: bio,
            );
          } else if (!faceEnabledOnServer) {
            clearDeviceBiometricEnrollment();
          }
        }
      }
    }
    return res;
  }

  Future<DriverApiResult<Map<String, dynamic>>> requestOtp({
    required String email,
    String purpose = 'RESET_PW',
    String uiLang = 'vi',
  }) async {
    lastOtpPreview = null;
    final res = await requestJson(
      '/auth/otp/request',
      method: 'POST',
      body: {
        'email': email,
        'purpose': purpose,
        'ui_lang': uiLang,
      },
    );
    if (res.ok && res.data != null) {
      final preview =
          (res.data!['dev_otp_preview'] ?? res.data!['otp_preview'])
              ?.toString();
      if (preview != null && preview.isNotEmpty) {
        lastOtpPreview = preview;
      }
    }
    return res;
  }

  Future<DriverApiResult<Map<String, dynamic>>> resetPassword({
    required String email,
    required String otpCode,
    required String newPassword,
    required String confirmPassword,
    String purpose = 'RESET_PW',
  }) async {
    markLocalMutation();
    final res = await requestJson(
      '/auth/password/reset',
      method: 'POST',
      body: {
        'email': email,
        'otp_code': otpCode,
        'new_password': newPassword,
        'confirm_password': confirmPassword,
        'purpose': purpose,
      },
    );
    if (res.ok && res.data != null) {
      final newTok = res.data!['token']?.toString();
      final newRt = res.data!['refresh_token']?.toString();
      if (newTok != null && newTok.isNotEmpty) {
        authToken = newTok;
      }
      if (newRt != null && newRt.isNotEmpty) {
        refreshToken = newRt;
      }
    }
    return res;
  }

  Future<void> updateSettings({
    String? email,
    String? uiLang,
    bool? faceIdEnabled,
  }) async {
    if (authToken == null) return;
    final res = await requestJson(
      '/auth/settings',
      method: 'PATCH',
      body: {
        'email': ?email,
        'ui_lang': ?uiLang,
        'face_id_enabled': ?faceIdEnabled,
      },
    );
    if (faceIdEnabled == false) {
      clearDeviceBiometricEnrollment();
    } else if (res.ok && res.data != null) {
      final bio = res.data!['biometric_token']?.toString();
      if (bio != null && bio.isNotEmpty) {
        pendingBiometricToken = bio;
        biometricToken = bio;
        if (readLocalKV('nori_drv_bio_enrolled') == '1') {
          writeLocalKV('nori_drv_bio_token', bio);
        }
      }
    }
  }

  Future<Map<String, dynamic>?> checkAppVersion({
    String platform = 'ANDROID',
    String currentVersion = '1.0.3',
    int currentBuild = 4,
  }) async {
    final res = await requestJson(
      '/app-versions/check?app_code=DRIVER&platform=${Uri.encodeQueryComponent(platform)}&current_version=${Uri.encodeQueryComponent(currentVersion)}&current_build=$currentBuild',
    );
    if (res.ok && res.data != null) {
      return res.data;
    }
    return null;
  }

  Future<Map<String, String>?> validateUnique({
    String? email,
    String? phone,
    String? excludeDriverId,
  }) async {
    final res = await requestJson(
      '/validate/unique',
      method: 'POST',
      body: {
        'email': ?email,
        'phone': ?phone,
        'exclude_driver_id': ?excludeDriverId,
      },
      timeout: const Duration(milliseconds: 2000),
    );
    if (res.ok && res.data != null) {
      final rawErrs = res.data!['errors'];
      if (rawErrs is Map) {
        return rawErrs.map(
          (k, v) => MapEntry(k.toString(), v.toString()),
        );
      }
    }
    return null;
  }

  Future<bool> advanceTripStepRemote({
    required String bookingId,
    required String nextStepUpper,
    required double gpsServiceKm,
  }) async {
    markLocalMutation();
    if (authToken != null) {
      final res = await requestJson(
        '/driver/trips/${Uri.encodeComponent(bookingId)}/step',
        method: 'POST',
        body: {
          'next_step': nextStepUpper,
          'gps_service_km': gpsServiceKm,
        },
      );
      return res.ok;
    }
    return false;
  }

  Future<bool> pushGpsTelemetryRemote({
    required String vehicleId,
    required double lat,
    required double lng,
    double speedKmh = 42.0,
  }) async {
    if (authToken == null || vehicleId.isEmpty) return false;
    markLocalMutation();
    final res = await requestJson(
      '/driver/gps',
      method: 'POST',
      body: {
        'vehicle_id': vehicleId,
        'lat': lat,
        'lng': lng,
        'speed_kmh': speedKmh,
      },
    );
    return res.ok;
  }

  Future<bool> swapTodayVehicleRemote(String? todayVehicleId) async {
    if (authToken == null) return false;
    markLocalMutation();
    final res = await requestJson(
      '/driver/vehicle-swap',
      method: 'POST',
      body: {
        'today_vehicle_id': todayVehicleId,
      },
    );
    return res.ok;
  }

  Future<bool> confirmOdoRemote({
    required String vehicleId,
    required int endOdoKm,
  }) async {
    if (authToken == null || vehicleId.isEmpty) return false;
    markLocalMutation();
    final res = await requestJson(
      '/driver/odo',
      method: 'POST',
      body: {
        'vehicle_id': vehicleId,
        'end_odo_km': endOdoKm,
      },
    );
    return res.ok;
  }

  Future<bool> simulateKmRemote({
    String? bookingId,
    double deltaKm = 15.0,
  }) async {
    if (authToken == null) return false;
    markLocalMutation();
    final res = await requestJson(
      '/driver/simulate-km',
      method: 'POST',
      body: {
        'booking_id': ?bookingId,
        'delta_km': deltaKm,
      },
    );
    return res.ok;
  }

  Future<Map<String, dynamic>?> sendChatMessageRemote({
    required String roomId,
    required String text,
    required String origLang,
  }) async {
    if (authToken == null) return null;
    markLocalMutation();
    final res = await requestJson(
      '/chat/rooms/${Uri.encodeComponent(roomId)}/messages',
      method: 'POST',
      body: {
        'text': text,
        'orig_lang': origLang,
      },
    );
    if (res.ok && res.data != null) {
      return res.data;
    }
    return null;
  }

  Future<void> markChatRoomReadRemote(String roomId) async {
    if (authToken == null || roomId.isEmpty) return;
    await requestJson(
      '/chat/rooms/${Uri.encodeComponent(roomId)}/read',
      method: 'POST',
    );
  }

  Future<void> syncCollection(
    String collection,
    List<Map<String, dynamic>> items,
  ) async {
    markLocalMutation();
    await requestJson(
      '/sync/$collection',
      method: 'PUT',
      body: items,
    );
  }

  Future<void> markAppNotificationReadRemote(String notifId) async {
    if (authToken == null || notifId.isEmpty) return;
    await requestJson(
      '/app-notifications/${Uri.encodeComponent(notifId)}/read',
      method: 'PATCH',
    );
  }

  Future<void> markAllAppNotificationsReadRemote() async {
    if (authToken == null) return;
    await requestJson(
      '/app-notifications/read-all',
      method: 'POST',
    );
  }

  void connectRealtimeWs(
    void Function() onExternalChange, {
    bool forceReconnect = false,
    void Function(String? collection)? onStateSynced,
    void Function(Map<String, dynamic> payload)? onGpsUpdated,
    void Function(Map<String, dynamic> payload)? onAppNotification,
    void Function(Map<String, dynamic> payload)? onChatMessage,
    void Function(Map<String, dynamic> payload)? onChatRoomRead,
  }) {
    if (isTestEnv || _disposed) return;
    if (forceReconnect) {
      _reconnectTimer?.cancel();
      _ws?.close();
      _ws = null;
    } else if (_ws != null) {
      return;
    }
    final tok = authToken;
    if (tok == null || tok.isEmpty) return;
    final wsUrl =
        '${activeBaseUrl.replaceFirst(RegExp(r'^http', caseSensitive: false), 'ws')}/ws/chat?token=${Uri.encodeQueryComponent(tok)}';
    transportConnectWs(
      wsUrl,
      timeout: const Duration(seconds: 12),
      onMessage: (raw) {
        try {
          final parsed = jsonDecode(raw);
          if (parsed is Map && parsed['event'] != null) {
            final evtName = parsed['event'].toString();
            if (evtName == 'GpsUpdated' &&
                parsed['payload'] is Map &&
                onGpsUpdated != null) {
              onGpsUpdated(
                Map<String, dynamic>.from(parsed['payload'] as Map),
              );
              return;
            }
            if (evtName == 'AppNotification' &&
                parsed['payload'] is Map &&
                onAppNotification != null) {
              onAppNotification(
                Map<String, dynamic>.from(parsed['payload'] as Map),
              );
              if (onStateSynced != null) {
                onStateSynced('bookings');
              } else {
                onExternalChange();
              }
              return;
            }
            if (evtName == 'ChatMessage' &&
                parsed['payload'] is Map &&
                onChatMessage != null) {
              onChatMessage(
                Map<String, dynamic>.from(parsed['payload'] as Map),
              );
              return;
            }
            if (evtName == 'ChatRoomRead' &&
                parsed['payload'] is Map &&
                onChatRoomRead != null) {
              onChatRoomRead(
                Map<String, dynamic>.from(parsed['payload'] as Map),
              );
              return;
            }
            if (DateTime.now().millisecondsSinceEpoch < _suppressWsUntilMs &&
                evtName != 'DatabaseReset' &&
                evtName != 'ChatMessage' &&
                evtName != 'ChatRoomRead') {
              return;
            }
            if (evtName == 'StateSynced' && onStateSynced != null) {
              final col = parsed['payload'] is Map
                  ? (parsed['payload'] as Map)['collection']?.toString()
                  : parsed['collection']?.toString();
              onStateSynced(col);
              return;
            }
            onExternalChange();
          }
        } catch (_) {}
      },
      onDisconnected: () {
        _ws = null;
        _scheduleReconnect(
          onExternalChange,
          onStateSynced: onStateSynced,
          onGpsUpdated: onGpsUpdated,
          onAppNotification: onAppNotification,
          onChatMessage: onChatMessage,
          onChatRoomRead: onChatRoomRead,
        );
      },
    ).then((sub) {
      if (_disposed) {
        sub.close();
        return;
      }
      _ws = sub;
      isOnline = true;
    }).catchError((_) {
      _ws = null;
      _scheduleReconnect(
        onExternalChange,
        onStateSynced: onStateSynced,
        onGpsUpdated: onGpsUpdated,
        onAppNotification: onAppNotification,
        onChatMessage: onChatMessage,
        onChatRoomRead: onChatRoomRead,
      );
    });
  }

  void _scheduleReconnect(
    void Function() onExternalChange, {
    void Function(String? collection)? onStateSynced,
    void Function(Map<String, dynamic> payload)? onGpsUpdated,
    void Function(Map<String, dynamic> payload)? onAppNotification,
    void Function(Map<String, dynamic> payload)? onChatMessage,
    void Function(Map<String, dynamic> payload)? onChatRoomRead,
  }) {
    if (isTestEnv || _disposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      if (!_disposed) {
        connectRealtimeWs(
          onExternalChange,
          onStateSynced: onStateSynced,
          onGpsUpdated: onGpsUpdated,
          onAppNotification: onAppNotification,
          onChatMessage: onChatMessage,
          onChatRoomRead: onChatRoomRead,
        );
      }
    });
  }

  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _ws?.close();
    _ws = null;
  }
}
