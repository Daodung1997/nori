import 'dart:async';
import 'dart:convert';

import '../models/calendar_schedule_item.dart';
import '../models/chat_models.dart';
import '../repositories/customer_repository.dart';
import 'nori_transport.dart';

class NoriApiResult<T> {
  const NoriApiResult({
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

typedef NoriHttpTransportFn = Future<({int statusCode, String body})> Function({
  required String method,
  required Uri uri,
  required Map<String, String> headers,
  String? body,
  required Duration timeout,
});

/// Pure-Dart REST + WebSocket client connecting Customer App (iOS & Android)
/// to the Rust Axum API server (`https://nori-api-server.onrender.com/api/v1`).
/// Gracefully falls back to offline mode when the backend is unreachable or in `flutter test`.
class NoriCustomerApiClient {
  NoriCustomerApiClient({
    String? baseUrl,
    this.httpTransportOverride,
  }) : _configuredBaseUrl = baseUrl ??
            const String.fromEnvironment(
              'NORI_API_BASE',
              defaultValue: '',
            ) {
    if (!isTestEnv) {
      final savedTok = readLocalKV('nori_cus_auth_token');
      final savedRt = readLocalKV('nori_cus_refresh_token');
      final savedActive = readLocalKV('nori_cus_active_session') == '1';
      final savedLoginDay = readLocalKV('nori_cus_login_day');
      final todayVn = currentVietnamDayIso();
      final hasStoredSession = (savedTok != null && savedTok.isNotEmpty) ||
          (savedRt != null && savedRt.isNotEmpty) ||
          savedActive;

      biometricToken = readLocalKV('nori_cus_bio_enrolled') == '1'
          ? readLocalKV('nori_cus_bio_token')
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

  final NoriHttpTransportFn? httpTransportOverride;
  void Function()? onSessionExpired;
  void Function(String newAccessToken)? onTokenRefreshed;

  String? pendingBiometricToken;

  void commitDeviceBiometricEnrollment({
    required String accountId,
    required String identifier,
    required String displayName,
    required String token,
  }) {
    biometricToken = token;
    pendingBiometricToken = token;
    writeLocalKV('nori_cus_bio_enrolled', '1');
    writeLocalKV('nori_cus_bio_account_id', accountId);
    writeLocalKV('nori_cus_bio_ident', identifier);
    writeLocalKV('nori_cus_bio_name', displayName);
    writeLocalKV('nori_cus_bio_token', token);
  }

  void clearDeviceBiometricEnrollment() {
    biometricToken = null;
    writeLocalKV('nori_cus_bio_enrolled', null);
    writeLocalKV('nori_cus_bio_account_id', null);
    writeLocalKV('nori_cus_bio_ident', null);
    writeLocalKV('nori_cus_bio_name', null);
    writeLocalKV('nori_cus_bio_token', null);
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
      writeLocalKV('nori_cus_login_day', dayVn);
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
  void Function()? _rebindWsWithFreshToken;
  bool _wsConnecting = false;
  bool _disposed = false;
  int _suppressWsUntilMs = 0;

  static bool get isTestEnv => isFlutterTestEnv;

  bool get useLiveTransport => !isTestEnv || httpTransportOverride != null;

  bool get hasSessionCredentials =>
      (authToken != null && authToken!.isNotEmpty) ||
      (refreshToken != null && refreshToken!.isNotEmpty);

  bool get isWsConnected => _ws != null;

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
      writeLocalKV('nori_cus_auth_token', null);
      writeLocalKV('nori_cus_refresh_token', null);
      writeLocalKV('nori_cus_login_day', null);
      writeLocalKV('nori_cus_active_session', null);
      writeLocalKV('nori_cus_account_id', null);
    }
    _rebindWsWithFreshToken = null;
    _wsConnecting = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _ws?.close();
    _ws = null;
  }

  /// Clears expired/revoked tokens, closes active WebSocket & timers,
  /// and notifies [CustomerStore] to redirect the user back to `SCR_CUS_001`.
  void forceExpireSession({bool notify = true}) {
    final hadSession =
        hasSessionCredentials || readLocalKV('nori_cus_active_session') == '1';
    _clearSessionCredentialsAndCloseWs();
    if (notify && hadSession && !_disposed) {
      onSessionExpired?.call();
    }
  }

  Future<NoriApiResult<Map<String, dynamic>>> _sendOnce(
    String path, {
    required String method,
    Object? body,
    required bool includeAuthHeader,
    required Duration timeout,
  }) async {
    if (!useLiveTransport || _disposed) {
      return const NoriApiResult(statusCode: 0, ok: false);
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
          return NoriApiResult<Map<String, dynamic>>(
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
        // try next candidate or mark offline
      }
    }

    isOnline = false;
    return const NoriApiResult(statusCode: 0, ok: false);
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
              writeLocalKV('nori_cus_login_day', srvDay);
            }
            writeLocalKV('nori_cus_auth_token', newTok);
            writeLocalKV('nori_cus_refresh_token', newRt);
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

  Future<NoriApiResult<Map<String, dynamic>>> requestJson(
    String path, {
    String method = 'GET',
    Object? body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final bypassAuth = _isAuthBypassRefreshPath(path);
    if (!bypassAuth && useLiveTransport && !_disposed) {
      if (enforceDailyReLoginBoundary(notify: true)) {
        return const NoriApiResult(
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
          return const NoriApiResult(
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

  Future<NoriApiResult<Map<String, dynamic>>> fetchMeRemote() async {
    if (!hasSessionCredentials) {
      return const NoriApiResult(statusCode: 401, ok: false);
    }
    return requestJson(
      '/auth/me',
      timeout: const Duration(seconds: 12),
    );
  }

  Future<CustomerDataSnapshot?> fetchBootstrapSnapshot() async {
    if (!hasSessionCredentials) return null;
    final res = await requestJson('/bootstrap');
    if (res.ok && res.data != null) {
      return CustomerDataSnapshot.fromBootstrapJson(res.data!);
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

  Future<CustomerDataSnapshot?> resetDemoRemote() async {
    markLocalMutation();
    final res = await requestJson('/demo/reset', method: 'POST');
    if (res.ok && res.data != null) {
      return CustomerDataSnapshot.fromBootstrapJson(res.data!);
    }
    return null;
  }

  Future<NoriApiResult<Map<String, dynamic>>> loginCustomer({
    required String identifier,
    String? password,
    bool useFaceId = false,
  }) async {
    final res = await requestJson(
      '/auth/customer/login',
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
        writeLocalKV('nori_cus_login_day', effectiveDay);
      }
      final tok = res.data!['token']?.toString();
      if (tok != null && tok.isNotEmpty) {
        _authToken = tok;
        if (!isTestEnv) writeLocalKV('nori_cus_auth_token', tok);
      }
      final rt = res.data!['refresh_token']?.toString();
      if (rt != null && rt.isNotEmpty) {
        _refreshToken = rt;
        if (!isTestEnv) writeLocalKV('nori_cus_refresh_token', rt);
      }
      final acc = res.data!['account'];
      final faceEnabledOnServer =
          acc is Map ? (acc['face_id_enabled'] != false) : true;
      final bio = res.data!['biometric_token']?.toString();
      pendingBiometricToken =
          (faceEnabledOnServer && bio != null && bio.isNotEmpty) ? bio : null;

      if (acc is Map) {
        final accId = acc['id']?.toString() ?? '';
        final accPhone = acc['phone']?.toString() ?? identifier;
        final accName = acc['full_name']?.toString() ?? '';
        if (!isTestEnv) {
          if (accId.isNotEmpty) writeLocalKV('nori_cus_account_id', accId);
          writeLocalKV('nori_cus_active_session', '1');
        }
        final alreadyEnrolledForThisAccount =
            readLocalKV('nori_cus_bio_enrolled') == '1' &&
                readLocalKV('nori_cus_bio_account_id') == accId &&
                accId.isNotEmpty;
        if (alreadyEnrolledForThisAccount) {
          if (faceEnabledOnServer && bio != null && bio.isNotEmpty) {
            commitDeviceBiometricEnrollment(
              accountId: accId,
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

  Future<NoriApiResult<Map<String, dynamic>>> registerCustomer({
    required String registerType, // 'INDIVIDUAL' | 'CORPORATE'
    required String fullName,
    required String phone,
    required String email,
    required String password,
    String? companyCode,
    String? department,
    String uiLang = 'vi',
  }) {
    markLocalMutation();
    return requestJson(
      '/auth/customer/register',
      method: 'POST',
      body: {
        'register_type': registerType,
        'full_name': fullName,
        'phone': phone,
        'email': email,
        'password': password,
        'confirm_password': password,
        if (companyCode != null && companyCode.isNotEmpty)
          'company_code': companyCode,
        if (department != null && department.isNotEmpty)
          'department': department,
        'ui_lang': uiLang,
      },
    );
  }

  Future<NoriApiResult<Map<String, dynamic>>> requestOtp({
    required String email,
    String purpose = 'RESET_PW',
    String uiLang = 'vi',
    String? appScope = 'CUSTOMER',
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

  Future<NoriApiResult<Map<String, dynamic>>> resetPassword({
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
        if (!isTestEnv) writeLocalKV('nori_cus_auth_token', newTok);
      }
      if (newRt != null && newRt.isNotEmpty) {
        _refreshToken = newRt;
        final effDay = (srvDay != null && srvDay.isNotEmpty)
            ? srvDay
            : currentVietnamDayIso();
        _sessionLoginDayVn = effDay;
        if (!isTestEnv) {
          writeLocalKV('nori_cus_refresh_token', newRt);
          writeLocalKV('nori_cus_login_day', effDay);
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
        if (readLocalKV('nori_cus_bio_enrolled') == '1') {
          writeLocalKV('nori_cus_bio_token', bio);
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
      '/app-versions/check?app_code=CUSTOMER&platform=${Uri.encodeQueryComponent(platform)}&current_version=${Uri.encodeQueryComponent(currentVersion)}&current_build=$currentBuild',
    );
    if (res.ok && res.data != null) {
      return res.data;
    }
    return null;
  }

  Future<Map<String, String>?> validateUnique({
    String? phone,
    String? email,
    String? companyCode,
    String? excludeAccountId,
  }) async {
    final res = await requestJson(
      '/validate/unique',
      method: 'POST',
      body: {
        'phone': ?phone,
        'email': ?email,
        'company_code': ?companyCode,
        'exclude_account_id': ?excludeAccountId,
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

  Future<NoriApiResult<Map<String, dynamic>>> requestCustomerBookingRemote({
    String? contractId,
    String? passengerName,
    required String startDate,
    String? endDate,
    required String startTime,
    required String endTime,
    required int requestedSeats,
    String? flightInfo,
    required String routeVi,
    String? mapsUrl,
    String? purpose,
  }) async {
    if (!hasSessionCredentials) {
      return const NoriApiResult(statusCode: 401, ok: false);
    }
    markLocalMutation();
    return requestJson(
      '/bookings/customer-request',
      method: 'POST',
      body: {
        'contract_id': ?contractId,
        'passenger_name': ?passengerName,
        'start_date': startDate,
        'end_date': ?endDate,
        'start_time': startTime,
        'end_time': endTime,
        'requested_seats': requestedSeats,
        'flight_info': ?flightInfo,
        'route_vi': routeVi,
        'maps_url': ?mapsUrl,
        'purpose': ?purpose,
      },
    );
  }

  Future<bool> remindSubstituteRemote(String bookingId) async {
    if (!hasSessionCredentials) return false;
    markLocalMutation();
    final res = await requestJson(
      '/bookings/${Uri.encodeComponent(bookingId)}/remind-substitute',
      method: 'POST',
    );
    return res.ok;
  }

  Future<bool> reportMonthlyOffRemote({
    String? contractId,
    required String vehicleId,
    required String offDate,
    String? noteVi,
  }) async {
    if (!hasSessionCredentials) return false;
    markLocalMutation();
    final res = await requestJson(
      '/monthly-off',
      method: 'POST',
      body: {
        'contract_id': ?contractId,
        'vehicle_id': vehicleId,
        'off_date': offDate,
        'note_vi': ?noteVi,
      },
    );
    return res.ok;
  }

  Future<bool> deleteMonthlyOffRemote(String monthlyOffId) async {
    if (!hasSessionCredentials || monthlyOffId.isEmpty) return false;
    markLocalMutation();
    final res = await requestJson(
      '/monthly-off/${Uri.encodeComponent(monthlyOffId)}',
      method: 'DELETE',
    );
    return res.ok;
  }

  Future<NoriApiResult<Map<String, dynamic>>> reviewMemberRequestRemote({
    required String reqId,
    required bool approve,
    String? reason,
  }) async {
    if (!hasSessionCredentials) {
      return const NoriApiResult(statusCode: 401, ok: false);
    }
    markLocalMutation();
    return requestJson(
      '/corporate/member-requests/${Uri.encodeComponent(reqId)}/review',
      method: 'POST',
      body: {
        'decision': approve ? 'APPROVE' : 'REJECT',
        'reason': ?reason,
      },
    );
  }

  Future<NoriApiResult<Map<String, dynamic>>> reviewBookingRequestRemote({
    required String bookingId,
    required bool approve,
    String? reason,
  }) async {
    if (!hasSessionCredentials) {
      return const NoriApiResult(statusCode: 401, ok: false);
    }
    markLocalMutation();
    return requestJson(
      '/corporate/booking-requests/${Uri.encodeComponent(bookingId)}/review',
      method: 'POST',
      body: {
        'decision': approve ? 'APPROVE' : 'REJECT',
        'reason': ?reason,
      },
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

  Future<
      ({
        List<CalendarScheduleItem> items,
        AssignedCalendarDriver? assignedDriver,
        List<DriverBusySlot> driverBusySlots,
      })?> fetchCalendarSchedulesRemote({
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
    final items = rawItems
        .whereType<Map>()
        .map((e) => CalendarScheduleItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final assignedDriver = map['assigned_driver'] is Map
        ? AssignedCalendarDriver.fromJson(
            Map<String, dynamic>.from(map['assigned_driver'] as Map),
          )
        : null;
    final rawBusy = map['driver_busy_slots'] is List
        ? map['driver_busy_slots'] as List
        : const [];
    final driverBusySlots = rawBusy
        .whereType<Map>()
        .map((e) => DriverBusySlot.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return (
      items: items,
      assignedDriver: assignedDriver,
      driverBusySlots: driverBusySlots,
    );
  }

  Future<NoriApiResult<Map<String, dynamic>>> createCalendarSchedulesRemote({
    required List<String> dates,
    required String startTime,
    required String endTime,
    required String title,
    required String routeText,
    String? mapsUrl,
    String? note,
    String colorTag = 'BLUE',
  }) async {
    markLocalMutation();
    final res = await requestJson(
      '/calendar-schedules',
      method: 'POST',
      body: {
        'dates': dates,
        'start_time': startTime,
        'end_time': endTime,
        'title': title,
        'route_text': routeText,
        'maps_url': ?mapsUrl,
        'note': ?note,
        'color_tag': colorTag,
      },
    );
    return NoriApiResult<Map<String, dynamic>>(
      statusCode: res.statusCode,
      ok: res.ok,
      code: res.code,
      detail: res.detail,
      data: res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : null,
    );
  }

  Future<NoriApiResult<Map<String, dynamic>>> updateCalendarScheduleRemote({
    required String id,
    required String scheduleDate,
    required String startTime,
    required String endTime,
    required String title,
    required String routeText,
    String? mapsUrl,
    String? note,
    String colorTag = 'BLUE',
  }) async {
    markLocalMutation();
    final res = await requestJson(
      '/calendar-schedules/${Uri.encodeComponent(id)}',
      method: 'PUT',
      body: {
        'schedule_date': scheduleDate,
        'start_time': startTime,
        'end_time': endTime,
        'title': title,
        'route_text': routeText,
        'maps_url': ?mapsUrl,
        'note': ?note,
        'color_tag': colorTag,
      },
    );
    return NoriApiResult<Map<String, dynamic>>(
      statusCode: res.statusCode,
      ok: res.ok,
      code: res.code,
      detail: res.detail,
      data: res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : null,
    );
  }

  Future<bool> deleteCalendarScheduleRemote(
    String id, {
    bool deleteSeries = false,
  }) async {
    if (!hasSessionCredentials) return false;
    markLocalMutation();
    final qs = deleteSeries ? '?scope=series' : '';
    final res = await requestJson(
      '/calendar-schedules/${Uri.encodeComponent(id)}$qs',
      method: 'DELETE',
    );
    return res.ok;
  }

  Future<int?> copyWeekCalendarSchedulesRemote({
    required String sourceWeekStart,
    required String targetWeekStart,
  }) async {
    if (!hasSessionCredentials) return null;
    markLocalMutation();
    final res = await requestJson(
      '/calendar-schedules/copy-week',
      method: 'POST',
      body: {
        'source_week_start': sourceWeekStart,
        'target_week_start': targetWeekStart,
      },
    );
    if (!res.ok || res.data is! Map) return null;
    return ((res.data as Map)['copied_count'] as num?)?.toInt() ?? 0;
  }

  Future<NoriApiResult<ChatMessage>> uploadChatAttachmentRemote({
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
    return NoriApiResult<ChatMessage>(
      statusCode: res.statusCode,
      ok: res.ok,
      code: res.code,
      detail: res.detail,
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
