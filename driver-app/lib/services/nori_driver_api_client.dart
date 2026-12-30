import 'dart:async';
import 'dart:convert';

import '../models/calendar_schedule_item.dart';
import '../models/chat_models.dart';
import '../models/driver_checkin.dart';
import '../repositories/driver_repository.dart';
import 'nori_transport.dart';

class DriverApiResult<T> {
  const DriverApiResult({
    required this.statusCode,
    required this.ok,
    this.code,
    this.detail,
    this.data,
  });

  final int statusCode;
  final bool ok;
  final String? code;
  final String? detail;
  final T? data;
}

typedef DriverHttpTransportFn = Future<({int statusCode, String body})> Function({
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  String? body,
  required Duration timeout,
});

/// Pure-Dart REST + WebSocket client connecting Driver App (iOS & Android)
/// to the Rust Axum API server (`https://nori-api-server.onrender.com/api/v1`).
/// Falls back cleanly to offline mode when unreachable or during `flutter test`.
class NoriDriverApiClient {
  NoriDriverApiClient({
    String? baseUrl,
    this.httpTransportOverride,
  }) : _configuredBaseUrl = baseUrl ??
            const String.fromEnvironment(
              'NORI_API_BASE',
              defaultValue: '',
            ) {
    if (!isTestEnv) {
      final savedTok = readLocalKV('nori_drv_auth_token');
      final savedRt = readLocalKV('nori_drv_refresh_token');
      final savedActive = readLocalKV('nori_drv_active_session') == '1';
      final savedLoginDay = readLocalKV('nori_drv_login_day');
      final todayVn = currentVietnamDayIso();
      final hasStoredSession = (savedTok != null && savedTok.isNotEmpty) ||
          (savedRt != null && savedRt.isNotEmpty) ||
          savedActive;

      biometricToken = readLocalKV('nori_drv_bio_enrolled') == '1'
          ? readLocalKV('nori_drv_bio_token')
          : null;

      if (hasStoredSession &&
          (savedLoginDay == null ||
              savedLoginDay.isEmpty ||
              savedLoginDay != todayVn)) {
        // Daily Re-Login Security Policy: session from a previous calendar day must re-authenticate once today.
        _expiredByDailyBoundary = true;
        _authToken = savedTok;
        _refreshToken = savedRt;
        unawaited(logout());
      } else {
        _authToken = savedTok;
        _refreshToken = savedRt;
        _sessionLoginDayVn = savedLoginDay;
      }
    }
  }

  final DriverHttpTransportFn? httpTransportOverride;
  void Function()? onSessionExpired;
  void Function(String newAccessToken)? onTokenRefreshed;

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
  String? _authToken;
  String? _refreshToken;
  String? _sessionLoginDayVn;
  bool _expiredByDailyBoundary = false;
  String? biometricToken;
  String? lastOtpPreview;
  bool isOnline = false;
  Future<bool>? _activeRefreshFuture;

  String? get authToken => _authToken;
  set authToken(String? value) {
    _authToken = value;
    if (value != null && value.isNotEmpty) {
      _sessionLoginDayVn ??= currentVietnamDayIso();
    }
  }

  String? get refreshToken => _refreshToken;
  set refreshToken(String? value) {
    _refreshToken = value;
    if (value != null && value.isNotEmpty) {
      _sessionLoginDayVn ??= currentVietnamDayIso();
    }
  }

  String? get sessionLoginDayVn => _sessionLoginDayVn;

  void debugSetSessionLoginDay(String? dayVn) {
    _sessionLoginDayVn = dayVn;
    if (!isTestEnv) {
      writeLocalKV('nori_drv_login_day', dayVn);
    }
  }

  bool consumeDailyBoundaryExpiryNotice() {
    final v = _expiredByDailyBoundary;
    _expiredByDailyBoundary = false;
    return v;
  }

  static String currentVietnamDayIso([DateTime? nowUtc]) {
    final vn = (nowUtc ?? DateTime.now().toUtc()).add(const Duration(hours: 7));
    final y = vn.year.toString().padLeft(4, '0');
    final m = vn.month.toString().padLeft(2, '0');
    final d = vn.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  bool isDailySessionExpired({DateTime? nowUtc}) {
    if (!hasSessionCredentials) return false;
    final day = _sessionLoginDayVn;
    if (day == null || day.isEmpty) return false;
    return day != currentVietnamDayIso(nowUtc);
  }

  bool enforceDailyReLoginBoundary({DateTime? nowUtc, bool notify = true}) {
    if (!isDailySessionExpired(nowUtc: nowUtc)) return false;
    _expiredByDailyBoundary = true;
    final prevTok = _authToken;
    final prevRt = _refreshToken;
    forceExpireSession(notify: notify);
    if (useLiveTransport && !_disposed && (prevRt != null || prevTok != null)) {
      unawaited(_dispatchBestEffortLogout(prevTok, prevRt, false));
    }
    return true;
  }

  NoriWsSubscription? _ws;
  Timer? _reconnectTimer;

  bool get isWsConnected => _ws != null;
  void Function()? _rebindWsWithFreshToken;
  bool _wsConnecting = false;
  bool _disposed = false;
  int _suppressWsUntilMs = 0;

  static bool get isTestEnv => isFlutterTestEnv;

  bool get useLiveTransport => !isTestEnv || httpTransportOverride != null;

  bool get hasSessionCredentials =>
      (authToken != null && authToken!.isNotEmpty) ||
      (refreshToken != null && refreshToken!.isNotEmpty);

  /// Decodes JWT `exp` claim locally without external dependencies.
  /// Returns `true` if `exp` is present and within [skewSeconds] of expiring.
  static bool isJwtExpired(
    String? token, {
    int skewSeconds = 45,
    int? nowEpochSeconds,
  }) {
    if (token == null || token.isEmpty) return false;
    final parts = token.split('.');
    if (parts.length != 3 || parts[1].isEmpty) return false;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payloadJson = utf8.decode(base64Url.decode(normalized));
      final decoded = jsonDecode(payloadJson);
      if (decoded is Map && decoded['exp'] is num) {
        final exp = (decoded['exp'] as num).toInt();
        final nowSec =
            nowEpochSeconds ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
        return nowSec >= exp - skewSeconds;
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  String get activeBaseUrl =>
      resolveWebAwareBaseUrl(_resolvedBaseUrl ?? _configuredBaseUrl);

  void markLocalMutation() {
    _suppressWsUntilMs = DateTime.now().millisecondsSinceEpoch + 900;
  }

  bool _isAuthBypassRefreshPath(String path) {
    return path.startsWith('/auth/customer/login') ||
        path.startsWith('/auth/customer/register') ||
        path.startsWith('/auth/driver/login') ||
        path.startsWith('/auth/web/login') ||
        path.startsWith('/auth/refresh') ||
        path.startsWith('/auth/logout') ||
        path.startsWith('/auth/otp/') ||
        path.startsWith('/auth/password/') ||
        path.startsWith('/app-versions/check') ||
        path.startsWith('/validate/unique');
  }

  void _clearSessionCredentialsAndCloseWs() {
    _authToken = null;
    _refreshToken = null;
    _sessionLoginDayVn = null;
    if (useLiveTransport) {
      writeLocalKV('nori_drv_auth_token', null);
      writeLocalKV('nori_drv_refresh_token', null);
      writeLocalKV('nori_drv_login_day', null);
      writeLocalKV('nori_drv_active_session', null);
      writeLocalKV('nori_drv_driver_id', null);
    }
    _rebindWsWithFreshToken = null;
    _wsConnecting = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _ws?.close();
    _ws = null;
  }

  /// Clears expired/revoked tokens, closes active WebSocket & timers,
  /// and notifies [DriverStore] to redirect the driver back to `SCR_DRV_001`.
  void forceExpireSession({bool notify = true}) {
    final hadSession =
        hasSessionCredentials || readLocalKV('nori_drv_active_session') == '1';
    _clearSessionCredentialsAndCloseWs();
    if (notify && hadSession && !_disposed) {
      onSessionExpired?.call();
    }
  }

  Future<DriverApiResult<Map<String, dynamic>>> _sendOnce(
    String path, {
    required String method,
    Object? body,
    required bool includeAuthHeader,
    required Duration timeout,
  }) async {
    if (!useLiveTransport || _disposed) {
      return const DriverApiResult(statusCode: 0, ok: false);
    }

    final candidates = <String>[activeBaseUrl];
    if (_resolvedBaseUrl == null &&
        isAndroidPlatform &&
        activeBaseUrl.contains('localhost')) {
      candidates.add(activeBaseUrl.replaceFirst('localhost', '10.0.2.2'));
    }

    final transport = httpTransportOverride ?? transportHttpRequest;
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
        final resp = await transport(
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
          final detail = decoded['detail']?.toString();
          final dataField = decoded['data'];
          return DriverApiResult<Map<String, dynamic>>(
            statusCode: resp.statusCode,
            ok: ok,
            code: code,
            detail: detail,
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
    if (enforceDailyReLoginBoundary(notify: true)) {
      return Future<bool>.value(false);
    }
    if (_activeRefreshFuture != null) return _activeRefreshFuture!;
    final rt = refreshToken;
    if (rt == null || rt.isEmpty || !useLiveTransport || _disposed) {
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
            final hadWsOrTimer = _ws != null || _reconnectTimer != null;
            _authToken = newTok;
            _refreshToken = newRt;
            final srvDay = res.data!['login_day_vn']?.toString().trim();
            if (srvDay != null && srvDay.isNotEmpty) {
              _sessionLoginDayVn = srvDay;
              writeLocalKV('nori_drv_login_day', srvDay);
            }
            writeLocalKV('nori_drv_auth_token', newTok);
            writeLocalKV('nori_drv_refresh_token', newRt);
            onTokenRefreshed?.call(newTok);
            if (hadWsOrTimer && _rebindWsWithFreshToken != null) {
              _rebindWsWithFreshToken!.call();
            }
            return true;
          }
        }
        if (res.statusCode == 401 || res.statusCode == 403) {
          if (res.detail == 'DAILY_RELOGIN_REQUIRED') {
            _expiredByDailyBoundary = true;
          }
          forceExpireSession(notify: true);
        }
        return false;
      } finally {
        _activeRefreshFuture = null;
      }
    }();
    _activeRefreshFuture = fut;
    return fut;
  }

  Future<void> _dispatchBestEffortLogout(
    String? prevTok,
    String? prevRt,
    bool allDevices,
  ) async {
    try {
      final base = activeBaseUrl;
      final headers = <String, String>{
        'Accept': 'application/json',
        'Content-Type': 'application/json; charset=utf-8',
      };
      if (prevTok != null && prevTok.isNotEmpty) {
        headers['Authorization'] = 'Bearer $prevTok';
      }
      final transport = httpTransportOverride ?? transportHttpRequest;
      await transport(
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

  Future<void> logout({bool allDevices = false}) async {
    final prevTok = _authToken;
    final prevRt = _refreshToken;
    _clearSessionCredentialsAndCloseWs();
    if (!useLiveTransport || _disposed || (prevRt == null && prevTok == null)) {
      return;
    }
    await _dispatchBestEffortLogout(prevTok, prevRt, allDevices);
  }

  Future<DriverApiResult<Map<String, dynamic>>> requestJson(
    String path, {
    String method = 'GET',
    Object? body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final bypassAuth = _isAuthBypassRefreshPath(path);
    if (!bypassAuth && useLiveTransport && !_disposed) {
      if (enforceDailyReLoginBoundary(notify: true)) {
        return const DriverApiResult(
          statusCode: 401,
          ok: false,
          code: 'MSG-AUTH-E99',
          detail: 'DAILY_RELOGIN_REQUIRED',
        );
      }
      final needsRefresh = authToken == null ||
          authToken!.isEmpty ||
          isJwtExpired(authToken);
      if (needsRefresh && refreshToken != null && refreshToken!.isNotEmpty) {
        await refreshAccessToken();
        if (!hasSessionCredentials) {
          return const DriverApiResult(
            statusCode: 401,
            ok: false,
            code: 'MSG-AUTH-E99',
          );
        }
      }
    }

    final res = await _sendOnce(
      path,
      method: method,
      body: body,
      includeAuthHeader: true,
      timeout: timeout,
    );
    if (res.statusCode == 401 && !bypassAuth) {
      if (refreshToken != null && refreshToken!.isNotEmpty) {
        final refreshed = await refreshAccessToken();
        if (refreshed) {
          final retryRes = await _sendOnce(
            path,
            method: method,
            body: body,
            includeAuthHeader: true,
            timeout: timeout,
          );
          if (retryRes.statusCode == 401) {
            forceExpireSession(notify: true);
          }
          return retryRes;
        }
      } else {
        forceExpireSession(notify: true);
      }
    }
    return res;
  }

  Future<DriverApiResult<Map<String, dynamic>>> fetchMeRemote() async {
    if (!hasSessionCredentials) {
      return const DriverApiResult(statusCode: 401, ok: false);
    }
    return requestJson(
      '/auth/me',
      timeout: const Duration(seconds: 12),
    );
  }

  Future<DriverSeedSnapshot?> fetchBootstrapSnapshot() async {
    if (!hasSessionCredentials) return null;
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
    if (!hasSessionCredentials) return null;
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
      final srvDay = res.data!['login_day_vn']?.toString().trim();
      final effectiveDay = (srvDay != null && srvDay.isNotEmpty)
          ? srvDay
          : currentVietnamDayIso();
      _sessionLoginDayVn = effectiveDay;
      _expiredByDailyBoundary = false;
      if (!isTestEnv) {
        writeLocalKV('nori_drv_login_day', effectiveDay);
      }
      final tok = res.data!['token']?.toString();
      if (tok != null && tok.isNotEmpty) {
        _authToken = tok;
        if (!isTestEnv) writeLocalKV('nori_drv_auth_token', tok);
      }
      final rt = res.data!['refresh_token']?.toString();
      if (rt != null && rt.isNotEmpty) {
        _refreshToken = rt;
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
    String? appScope = 'DRIVER',
  }) async {
    lastOtpPreview = null;
    final res = await requestJson(
      '/auth/otp/request',
      method: 'POST',
      body: {
        'email': email,
        'purpose': purpose,
        'ui_lang': uiLang,
        if (appScope != null && appScope.isNotEmpty) 'app_scope': appScope,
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
      final srvDay = res.data!['login_day_vn']?.toString().trim();
      if (newTok != null && newTok.isNotEmpty) {
        _authToken = newTok;
        if (!isTestEnv) writeLocalKV('nori_drv_auth_token', newTok);
      }
      if (newRt != null && newRt.isNotEmpty) {
        _refreshToken = newRt;
        final effDay = (srvDay != null && srvDay.isNotEmpty)
            ? srvDay
            : currentVietnamDayIso();
        _sessionLoginDayVn = effDay;
        if (!isTestEnv) {
          writeLocalKV('nori_drv_refresh_token', newRt);
          writeLocalKV('nori_drv_login_day', effDay);
        }
      }
    }
    return res;
  }

  Future<void> updateSettings({
    String? email,
    String? uiLang,
    bool? faceIdEnabled,
    bool? seniorUiMode,
  }) async {
    if (!hasSessionCredentials) return;
    final res = await requestJson(
      '/auth/settings',
      method: 'PATCH',
      body: {
        'email': ?email,
        'ui_lang': ?uiLang,
        'face_id_enabled': ?faceIdEnabled,
        'senior_ui_mode': ?seniorUiMode,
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
    String currentVersion = '1.0.12',
    int currentBuild = 13,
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
    int? odoKm,
    String? actualTime,
    String? locationText,
    int? parkingTollFeeVnd,
    int? acvAirportFeeVnd,
    int? vetcExVatVnd,
  }) async {
    markLocalMutation();
    if (hasSessionCredentials) {
      final res = await requestJson(
        '/driver/trips/${Uri.encodeComponent(bookingId)}/step',
        method: 'POST',
        body: {
          'next_step': nextStepUpper,
          'gps_service_km': gpsServiceKm,
          if (odoKm != null && odoKm > 0) 'odo_km': odoKm,
          if (actualTime != null && actualTime.trim().isNotEmpty)
            'actual_time': actualTime.trim(),
          if (locationText != null && locationText.trim().isNotEmpty)
            'location_text': locationText.trim(),
          if (parkingTollFeeVnd != null && parkingTollFeeVnd > 0)
            'parking_toll_fee_vnd': parkingTollFeeVnd,
          if (acvAirportFeeVnd != null && acvAirportFeeVnd > 0)
            'acv_airport_fee_vnd': acvAirportFeeVnd,
          if (vetcExVatVnd != null && vetcExVatVnd > 0)
            'vetc_ex_vat_vnd': vetcExVatVnd,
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
    if (!hasSessionCredentials || vehicleId.isEmpty) return false;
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
    if (!hasSessionCredentials) return false;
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
    if (!hasSessionCredentials || vehicleId.isEmpty) return false;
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
    if (!hasSessionCredentials) return false;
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

  Future<DriverCheckInRecord?> checkInShiftRemote({
    double? appLat,
    double? appLng,
    String? appAddress,
    String? vehicleId,
    String? note,
  }) async {
    if (!hasSessionCredentials) return null;
    markLocalMutation();
    final res = await requestJson(
      '/driver/check-in',
      method: 'POST',
      body: {
        'app_lat': ?appLat,
        'app_lng': ?appLng,
        if (appAddress != null && appAddress.trim().isNotEmpty)
          'app_address': appAddress.trim(),
        if (vehicleId != null && vehicleId.trim().isNotEmpty)
          'vehicle_id': vehicleId.trim(),
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    if (res.ok && res.data != null) {
      final raw = res.data!['checkin'];
      if (raw is Map) {
        return DriverCheckInRecord.fromJson(Map<String, dynamic>.from(raw));
      }
    }
    return null;
  }

  Future<({DriverCheckInRecord? todayCheckIn, List<DriverCheckInRecord> history})?>
      fetchDriverCheckInsRemote({int limit = 20}) async {
    if (!hasSessionCredentials) return null;
    final res = await requestJson('/driver/check-ins?limit=$limit');
    if (res.ok && res.data != null) {
      DriverCheckInRecord? todayRec;
      final rawToday = res.data!['today_checkin'];
      if (rawToday is Map) {
        todayRec =
            DriverCheckInRecord.fromJson(Map<String, dynamic>.from(rawToday));
      }
      final rawList = res.data!['history'];
      final history = <DriverCheckInRecord>[];
      if (rawList is List) {
        for (final item in rawList) {
          if (item is Map) {
            history.add(
              DriverCheckInRecord.fromJson(Map<String, dynamic>.from(item)),
            );
          }
        }
      }
      return (todayCheckIn: todayRec, history: history);
    }
    return null;
  }

  Future<Map<String, dynamic>?> fetchDailyWorkingReportRemote({
    required String dateIso,
    required String vehicleId,
  }) async {
    if (!hasSessionCredentials || vehicleId.isEmpty) return null;
    final res = await requestJson(
      '/driver/daily-working-report?date=${Uri.encodeQueryComponent(dateIso)}&vehicle_id=${Uri.encodeQueryComponent(vehicleId)}',
    );
    if (res.ok && res.data != null) {
      return res.data;
    }
    return null;
  }

  Future<bool> submitDailyWorkingReportRemote(
    Map<String, dynamic> payload,
  ) async {
    if (!hasSessionCredentials) return false;
    markLocalMutation();
    final res = await requestJson(
      '/driver/daily-working-report',
      method: 'POST',
      body: payload,
    );
    return res.ok;
  }

  Future<List<Map<String, dynamic>>> fetchDailyWorkingReportsHistoryRemote() async {
    if (!hasSessionCredentials) return const [];
    final res = await requestJson('/driver/daily-working-reports/history');
    if (res.ok && res.data != null && res.data!['items'] is List) {
      return (res.data!['items'] as List)
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    }
    return const [];
  }

  Future<Map<String, dynamic>?> scanDailyWorkingReportImageRemote({
    required String fileName,
    required String contentType,
    required String dataBase64,
    String nativeOcrText = '',
    String vehicleId = '',
    String reportDate = '',
    int fallbackOdoKm = 20000,
  }) async {
    if (!hasSessionCredentials || dataBase64.isEmpty) return null;
    final res = await requestJson(
      '/driver/daily-working-report/ocr-scan',
      method: 'POST',
      timeout: const Duration(seconds: 48),
      body: <String, dynamic>{
        'file_name': fileName,
        'content_type': contentType,
        'data_base64': dataBase64,
        'native_ocr_text': nativeOcrText,
        'vehicle_id': vehicleId,
        if (reportDate.isNotEmpty) 'report_date': reportDate,
        'fallback_odo_km': fallbackOdoKm,
      },
    );
    if (res.ok && res.data != null) {
      return res.data;
    }
    return null;
  }

  Future<Map<String, dynamic>?> parseDailyWorkingReportVoiceRemote({
    String transcript = '',
    String audioBase64 = '',
    String audioMimeType = '',
    String lang = 'vi',
    String vehicleId = '',
    String reportDate = '',
    int fallbackOdoKm = 20000,
    String targetField = 'full_leg',
  }) async {
    if (!hasSessionCredentials ||
        (transcript.trim().isEmpty && audioBase64.trim().isEmpty)) {
      return null;
    }
    final res = await requestJson(
      '/driver/daily-working-report/voice-parse',
      method: 'POST',
      timeout: const Duration(seconds: 26),
      body: <String, dynamic>{
        if (transcript.trim().isNotEmpty) 'transcript': transcript.trim(),
        if (audioBase64.trim().isNotEmpty) 'audio_base64': audioBase64.trim(),
        if (audioMimeType.trim().isNotEmpty)
          'audio_mime_type': audioMimeType.trim(),
        'lang': lang,
        if (vehicleId.isNotEmpty) 'vehicle_id': vehicleId,
        if (reportDate.isNotEmpty) 'report_date': reportDate,
        'fallback_odo_km': fallbackOdoKm,
        'target_field': targetField,
      },
    );
    if (res.ok && res.data != null) {
      return res.data;
    }
    return null;
  }

  Future<Map<String, dynamic>?> sendChatMessageRemote({
    required String roomId,
    required String text,
    required String origLang,
  }) async {
    if (!hasSessionCredentials) return null;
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
    if (!hasSessionCredentials || roomId.isEmpty) return;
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
    if (!hasSessionCredentials || notifId.isEmpty) return;
    await requestJson(
      '/app-notifications/${Uri.encodeComponent(notifId)}/read',
      method: 'PATCH',
    );
  }

  Future<void> markAllAppNotificationsReadRemote() async {
    if (!hasSessionCredentials) return;
    await requestJson(
      '/app-notifications/read-all',
      method: 'POST',
    );
  }

  String buildAttachmentUrl(String relPath) {
    final tok = authToken;
    if (tok == null || tok.isEmpty) {
      return '$activeBaseUrl$relPath';
    }
    final sep = relPath.contains('?') ? '&' : '?';
    return '$activeBaseUrl$relPath${sep}token=${Uri.encodeQueryComponent(tok)}';
  }

  Future<List<CalendarScheduleItem>?> fetchAssignedCustomerCalendar({
    String? from,
    String? to,
  }) async {
    if (!hasSessionCredentials) return null;
    final qp = <String>[
      if (from != null && from.isNotEmpty)
        'from=${Uri.encodeQueryComponent(from)}',
      if (to != null && to.isNotEmpty) 'to=${Uri.encodeQueryComponent(to)}',
    ];
    final qs = qp.isEmpty ? '' : '?${qp.join('&')}';
    final res = await requestJson('/calendar-schedules$qs');
    if (!res.ok || res.data is! Map) return null;
    final map = Map<String, dynamic>.from(res.data as Map);
    final rawItems = map['items'] is List ? map['items'] as List : const [];
    return rawItems
        .whereType<Map>()
        .map((e) => CalendarScheduleItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<DriverApiResult<ChatMessage>> uploadChatAttachment({
    required String roomId,
    required String fileName,
    required String contentType,
    required String dataBase64,
    String? caption,
    String? origLang,
  }) async {
    markLocalMutation();
    final res = await requestJson(
      '/chat/rooms/${Uri.encodeComponent(roomId)}/attachments',
      method: 'POST',
      body: {
        'file_name': fileName,
        'content_type': contentType,
        'data_base64': dataBase64,
        'caption': ?caption,
        'orig_lang': ?origLang,
      },
    );
    return DriverApiResult<ChatMessage>(
      statusCode: res.statusCode,
      ok: res.ok,
      code: res.code,
      data: res.data is Map
          ? ChatMessage.fromJson(Map<String, dynamic>.from(res.data as Map))
          : null,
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
    if (isTestEnv || _disposed || !hasSessionCredentials) return;
    _rebindWsWithFreshToken = () {
      connectRealtimeWs(
        onExternalChange,
        forceReconnect: true,
        onStateSynced: onStateSynced,
        onGpsUpdated: onGpsUpdated,
        onAppNotification: onAppNotification,
        onChatMessage: onChatMessage,
        onChatRoomRead: onChatRoomRead,
      );
    };
    if (forceReconnect) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _ws?.close();
      _ws = null;
      _wsConnecting = false;
    } else if (_ws != null || _wsConnecting) {
      return;
    }
    _wsConnecting = true;
    unawaited(
      _connectRealtimeWsAsync(
        onExternalChange,
        onStateSynced: onStateSynced,
        onGpsUpdated: onGpsUpdated,
        onAppNotification: onAppNotification,
        onChatMessage: onChatMessage,
        onChatRoomRead: onChatRoomRead,
      ),
    );
  }

  Future<void> _connectRealtimeWsAsync(
    void Function() onExternalChange, {
    void Function(String? collection)? onStateSynced,
    void Function(Map<String, dynamic> payload)? onGpsUpdated,
    void Function(Map<String, dynamic> payload)? onAppNotification,
    void Function(Map<String, dynamic> payload)? onChatMessage,
    void Function(Map<String, dynamic> payload)? onChatRoomRead,
  }) async {
    try {
      if ((authToken == null ||
              authToken!.isEmpty ||
              isJwtExpired(authToken)) &&
          refreshToken != null &&
          refreshToken!.isNotEmpty) {
        final refreshed = await refreshAccessToken();
        if (!refreshed || _disposed) {
          _wsConnecting = false;
          return;
        }
      }
      final tok = authToken;
      if (_disposed || tok == null || tok.isEmpty) {
        _wsConnecting = false;
        return;
      }
      final wsUrl =
          '${activeBaseUrl.replaceFirst(RegExp(r'^http', caseSensitive: false), 'ws')}/ws/chat?token=${Uri.encodeQueryComponent(tok)}';
      final sub = await transportConnectWs(
        wsUrl,
        timeout: const Duration(seconds: 12),
        onMessage: (raw) {
          try {
            final parsed = jsonDecode(raw);
            if (parsed is Map && parsed['event'] != null) {
              final evtName = parsed['event'].toString();
              if (evtName == 'Pong') return;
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
      );
      _wsConnecting = false;
      if (_disposed || !hasSessionCredentials) {
        sub.close();
        return;
      }
      _ws = sub;
      isOnline = true;
    } catch (_) {
      _wsConnecting = false;
      _ws = null;
      _scheduleReconnect(
        onExternalChange,
        onStateSynced: onStateSynced,
        onGpsUpdated: onGpsUpdated,
        onAppNotification: onAppNotification,
        onChatMessage: onChatMessage,
        onChatRoomRead: onChatRoomRead,
      );
    }
  }

  void _scheduleReconnect(
    void Function() onExternalChange, {
    void Function(String? collection)? onStateSynced,
    void Function(Map<String, dynamic> payload)? onGpsUpdated,
    void Function(Map<String, dynamic> payload)? onAppNotification,
    void Function(Map<String, dynamic> payload)? onChatMessage,
    void Function(Map<String, dynamic> payload)? onChatRoomRead,
  }) {
    if (isTestEnv || _disposed || !hasSessionCredentials) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      _reconnectTimer = null;
      if (!_disposed && hasSessionCredentials) {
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
    _rebindWsWithFreshToken = null;
    _wsConnecting = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _ws?.close();
    _ws = null;
  }
}
