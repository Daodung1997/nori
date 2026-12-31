part of 'customer_store.dart';

extension CustomerStoreAuthSessionExt on CustomerStore {
  void switchActiveCustomerUser(String userId) {
    final hit = _users.where((u) => u.id == userId).toList();
    if (hit.isEmpty) return;
    _currentUser = hit.first;
    _resetTargetEmail = _currentUser.email;
    _explicitScenarioSet = false;
    _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
    if (!hasTripGroupChat) {
      _chatSupportTabSelected = true;
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      _appNotifications = <AppNotificationItem>[];
      _hasCompletedInitialRemoteSync = false;
      unawaited(
        _api
            .loginCustomer(
              identifier: _currentUser.phone,
              password: _currentUser.password ?? 'Nori@2026',
            )
            .then((res) async {
          if (res.ok && !_disposed) {
            await refreshFromRemote(detectDiffs: false);
            _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
            if (!hasTripGroupChat) {
              _chatSupportTabSelected = true;
            }
            _startLiveRealtimeSync(forceWsReconnect: true);
            _notifyStore();
          }
        }),
      );
    }
    _notifyStore();
  }

  String? checkUniqueContact({String? phone, String? email, String? excludeId}) {
    final np = phone != null ? CustomerStore.normPhone(phone) : '';
    final ne = email != null ? CustomerStore.normEmail(email) : '';
    if (np.isNotEmpty) {
      for (final u in _users) {
        if (excludeId != null && u.id == excludeId) continue;
        if (CustomerStore.normPhone(u.phone) == np) return 'MSG-WEB-E04';
      }
      for (final d in _drivers) {
        if (CustomerStore.normPhone(d.phone) == np) return 'MSG-WEB-E04';
      }
    }
    if (ne.isNotEmpty) {
      for (final u in _users) {
        if (excludeId != null && u.id == excludeId) continue;
        if (CustomerStore.normEmail(u.email) == ne) return 'MSG-WEB-E06';
      }
      for (final d in _drivers) {
        if (CustomerStore.normEmail(d.email) == ne) return 'MSG-WEB-E06';
      }
    }
    return null;
  }

  bool get showPostLoginBiometricPrompt => _showPostLoginBiometricPrompt;

  bool get hasEnrolledBiometric =>
      readLocalKV('nori_cus_bio_enrolled') == '1';

  String? get enrolledBiometricAccountId =>
      hasEnrolledBiometric ? readLocalKV('nori_cus_bio_account_id') : null;

  String? get enrolledBiometricIdentifier =>
      hasEnrolledBiometric ? readLocalKV('nori_cus_bio_ident') : null;

  String? get enrolledBiometricName =>
      hasEnrolledBiometric ? readLocalKV('nori_cus_bio_name') : null;

  bool get isCurrentAccountBiometricEnrolled =>
      hasEnrolledBiometric && enrolledBiometricAccountId == _currentUser.id;

  bool get isBiometricEnabled => hasEnrolledBiometric;

  String get enrolledBiometricLabel {
    if (!hasEnrolledBiometric) return '';
    final savedName = (enrolledBiometricName ?? '').trim();
    final savedIdent = (enrolledBiometricIdentifier ?? '').trim();
    final masked = CustomerStore.maskIdentifier(savedIdent);
    if (savedName.isNotEmpty && masked.isNotEmpty) {
      return '$savedName · $masked';
    }
    if (savedName.isNotEmpty) return savedName;
    return masked;
  }

  void _evaluatePostLoginBiometricPrompt() {
    if (!isCurrentAccountBiometricEnrolled &&
        !_dismissedBioPromptUserIds.contains(_currentUser.id)) {
      _showPostLoginBiometricPrompt = true;
    } else {
      _showPostLoginBiometricPrompt = false;
    }
  }

  void dismissPostLoginBiometricPrompt() {
    _showPostLoginBiometricPrompt = false;
    _dismissedBioPromptUserIds.add(_currentUser.id);
    _notifyStore();
  }

  Future<String?> enrollBiometricForCurrentUser() async {
    final ident = _currentUser.phone.isNotEmpty
        ? _currentUser.phone
        : _currentUser.email;
    final sensorStatus = await requestPlatformBiometricPrompt(
      title: tr(
        'Cấp quyền Sinh trắc học NORI',
        'NORI 生体認証の許可',
        'Authorize NORI Biometrics',
      ),
      subtitle: '${_currentUser.name} · ${CustomerStore.maskIdentifier(ident)}',
      description: tr(
        'Xác thực Face ID hoặc Vân tay để liên kết đăng nhập nhanh 1 chạm với tài khoản này trên thiết bị.',
        'この端末でワンタップログインを有効にするため、生体認証を行ってください。',
        'Verify Face ID or Fingerprint to bind one-tap sign-in for this account on this device.',
      ),
      cancelLabel: tr('Hủy', 'キャンセル', 'Cancel'),
      userId: _currentUser.id,
      userName: _currentUser.name,
      isEnrollment: true,
    );

    if (sensorStatus == 'CANCELLED') {
      return tr(
        'Đã hủy cấp quyền sinh trắc học.',
        '生体認証の登録をキャンセルしました。',
        'Biometric authorization was cancelled.',
      );
    }
    if (sensorStatus == 'NOT_ENROLLED') {
      return tr(
        'Thiết bị chưa cài đặt Face ID hoặc Vân tay trong Cài đặt hệ thống của điện thoại.',
        '端末のシステム設定にFace IDまたは指紋が登録されていません。',
        'No Face ID or Fingerprint is registered in your device OS Settings.',
      );
    }
    if (sensorStatus == 'FAILED') {
      return tr(
        'Không nhận diện được sinh trắc học. Vui lòng thử lại.',
        '生体認証に失敗しました。もう一度お試しください。',
        'Biometric verification failed. Please try again.',
      );
    }

    if (NoriCustomerApiClient.isTestEnv) {
      _api.commitDeviceBiometricEnrollment(
        accountId: _currentUser.id,
        identifier: ident,
        displayName: _currentUser.name,
        token: 'test_bio_${_currentUser.id}',
      );
    } else {
      await _api.updateSettings(faceIdEnabled: true);
      final tok = _api.pendingBiometricToken ??
          _api.biometricToken ??
          (_api.isOnline ? '' : 'offline_bio_${_currentUser.id}');
      if (tok.isEmpty) {
        return tr(
          'Không thể khởi tạo khóa bảo mật sinh trắc học từ máy chủ. Vui lòng đăng nhập lại bằng mật khẩu.',
          'サーバーから生体認証トークンを発行できませんでした。再度ログインしてください。',
          'Could not issue biometric security token from server. Please sign in again.',
        );
      }
      _api.commitDeviceBiometricEnrollment(
        accountId: _currentUser.id,
        identifier: ident,
        displayName: _currentUser.name,
        token: tok,
      );
    }

    _currentUser = _currentUser.copyWith(faceId: true);
    final idx = _users.indexWhere((u) => u.id == _currentUser.id);
    if (idx != -1) {
      _users[idx] = _currentUser;
    }
    _showPostLoginBiometricPrompt = false;
    _dismissedBioPromptUserIds.remove(_currentUser.id);
    emitToast(
      tr(
        'Đã cấp quyền & liên kết Face ID / Vân tay cho ${_currentUser.name}.',
        'この端末で ${_currentUser.name} の生体認証ログインを有効にしました。',
        'Enabled Face ID / Fingerprint sign-in for ${_currentUser.name}.',
      ),
      forceType: NoriMsgType.success,
    );
    _notifyStore();
    return null;
  }

  Future<void> revokeBiometricEnrollment({bool silent = false}) async {
    final wasCurrent = isCurrentAccountBiometricEnrolled;
    _api.clearDeviceBiometricEnrollment();
    if (wasCurrent) {
      _currentUser = _currentUser.copyWith(faceId: false);
      final idx = _users.indexWhere((u) => u.id == _currentUser.id);
      if (idx != -1) {
        _users[idx] = _currentUser;
      }
      if (!NoriCustomerApiClient.isTestEnv && _api.authToken != null) {
        unawaited(_api.updateSettings(faceIdEnabled: false));
      }
    }
    if (!silent) {
      emitToast(
        tr(
          'Đã hủy liên kết đăng nhập Face ID / Vân tay trên thiết bị này.',
          'この端末の生体認証リンクを解除しました。',
          'Unlinked Face ID / Fingerprint sign-in on this device.',
        ),
        forceType: NoriMsgType.info,
      );
    } else {
      _notifyStore();
    }
  }

  void _applyAuthenticatedAccountMap(Map<dynamic, dynamic> acc) {
    final accId = acc['id']?.toString() ?? '';
    final accName = acc['full_name']?.toString() ?? '';
    final accPhone = acc['phone']?.toString() ?? '';
    final accEmail = acc['email']?.toString() ?? '';
    final accRole = acc['role']?.toString() ?? _currentUser.role;
    final accLang = acc['ui_lang']?.toString() ?? _currentUser.lang;
    final faceEnabled = acc['face_id_enabled'] != false;
    if (acc['senior_ui_mode'] is bool) {
      final serverSenior = acc['senior_ui_mode'] as bool;
      if (!serverSenior) {
        _uiScaleMode = NoriUiScaleMode.standard;
      } else if (_uiScaleMode != NoriUiScaleMode.extraLarge) {
        final localSaved = NoriCustomerApiClient.isTestEnv
            ? null
            : readLocalKV('nori_cus_senior_ui');
        _uiScaleMode =
            NoriUiScaleMode.fromStorage(localSaved) == NoriUiScaleMode.extraLarge
                ? NoriUiScaleMode.extraLarge
                : NoriUiScaleMode.senior;
      }
      if (!NoriCustomerApiClient.isTestEnv) {
        writeLocalKV('nori_cus_senior_ui', _uiScaleMode.storageCode);
      }
    }

    final hit = _users.where((u) =>
        (accId.isNotEmpty && u.id == accId) ||
        (accPhone.isNotEmpty && CustomerStore.normPhone(u.phone) == CustomerStore.normPhone(accPhone)) ||
        (accEmail.isNotEmpty && CustomerStore.normEmail(u.email) == CustomerStore.normEmail(accEmail))).toList();
    final accCprof = acc['customer_profile_id']?.toString() ?? '';
    var resolvedCompCode = '';
    if (accCprof.isNotEmpty) {
      final cpHit = _companyProfiles.where((cp) => cp.id == accCprof).toList();
      if (cpHit.isNotEmpty && cpHit.first.type == 'corp') {
        resolvedCompCode = cpHit.first.code;
      }
    }
    if (hit.isNotEmpty) {
      _currentUser = hit.first.copyWith(
        role: accRole.isNotEmpty ? accRole : hit.first.role,
        name: accName.isNotEmpty ? accName : hit.first.name,
        phone: accPhone.isNotEmpty ? accPhone : hit.first.phone,
        email: accEmail.isNotEmpty ? accEmail : hit.first.email,
        companyCode:
            resolvedCompCode.isNotEmpty ? resolvedCompCode : hit.first.companyCode,
        faceId: faceEnabled,
        lang: accLang,
      );
    } else if (accId.isNotEmpty) {
      _currentUser = _currentUser.copyWith(
        id: accId,
        role: accRole,
        group: accRole == 'R05' ? 'spot' : 'corp',
        companyCode: accRole == 'R05' ? '' : resolvedCompCode,
        name: accName.isNotEmpty ? accName : _currentUser.name,
        phone: accPhone.isNotEmpty ? accPhone : _currentUser.phone,
        email: accEmail.isNotEmpty ? accEmail : _currentUser.email,
        faceId: faceEnabled,
        lang: accLang,
      );
    }
    _resetTargetEmail = _currentUser.email;
  }

  Future<AuthOutcome> authenticateBiometric({
    required bool isFingerprint,
    bool skipPlatformPrompt = false,
  }) async {
    if (!hasEnrolledBiometric) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-AUTH-BIO-NOT-SETUP',
        isWarning: true,
      );
    }

    if (!skipPlatformPrompt) {
      final sensorStatus = await requestPlatformBiometricPrompt(
        title: isFingerprint
            ? tr('Đăng nhập bằng Vân tay', '指紋認証でログイン', 'Sign in with Touch ID')
            : tr('Đăng nhập bằng Face ID', 'Face IDでログイン', 'Sign in with Face ID'),
        subtitle: enrolledBiometricLabel,
        description: tr(
          'Xác thực sinh trắc học để mở khóa tài khoản đã liên kết trên thiết bị này.',
          'この端末にリンクされたアカウントのロックを解除します。',
          'Verify biometrics to unlock the account linked on this device.',
        ),
        cancelLabel: tr('Hủy', 'キャンセル', 'Cancel'),
        userId: enrolledBiometricAccountId ?? '',
        userName: enrolledBiometricName ?? '',
        isEnrollment: false,
      );
      if (sensorStatus == 'CANCELLED') {
        return const AuthOutcome(
          ok: false,
          msgId: 'MSG-AUTH-BIO-CANCELLED',
          isWarning: true,
        );
      }
      if (sensorStatus == 'NOT_ENROLLED') {
        return const AuthOutcome(
          ok: false,
          msgId: 'MSG-AUTH-BIO-OS-NONE',
          isWarning: true,
        );
      }
      if (sensorStatus == 'FAILED') {
        return const AuthOutcome(
          ok: false,
          msgId: 'MSG-AUTH-BIO-FAILED',
        );
      }
    }

    final targetAccId = (enrolledBiometricAccountId ?? '').trim();
    final targetIdent = (enrolledBiometricIdentifier ?? '').trim();

    if (NoriCustomerApiClient.isTestEnv) {
      final hit = _users.where((u) =>
          (targetAccId.isNotEmpty && u.id == targetAccId) ||
          (targetIdent.isNotEmpty &&
              (CustomerStore.normPhone(u.phone) == CustomerStore.normPhone(targetIdent) ||
                  CustomerStore.normEmail(u.email) == CustomerStore.normEmail(targetIdent)))).toList();
      if (hit.isEmpty || hit.first.status != 'active') {
        _api.clearDeviceBiometricEnrollment();
        _notifyStore();
        return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-BIO-EXPIRED');
      }
      _currentUser = hit.first;
      _resetTargetEmail = _currentUser.email;
      _explicitScenarioSet = false;
      _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
      if (!hasTripGroupChat) {
        _chatSupportTabSelected = true;
      }
      _showPostLoginBiometricPrompt = false;
      if (isFingerprint) {
        emitToast(
          tr(
            'Đã đăng nhập thành công bằng Vân tay.',
            '指紋認証（Touch ID）でログインしました。',
            'Signed in successfully with Fingerprint.',
          ),
          forceType: NoriMsgType.success,
        );
      } else {
        emitToast('MSG-AUTH-S02', forceType: NoriMsgType.success);
      }
      _currentScreen = CustomerScreenId.scrCus005;
      _notifyStore();
      return const AuthOutcome(ok: true);
    }

    _today = CustomerStore.resolveLiveTodayIso();
    final storedTok = readLocalKV('nori_cus_bio_token');
    if (storedTok != null && storedTok.isNotEmpty) {
      _api.biometricToken = storedTok;
    }
    final hasBioToken =
        _api.biometricToken != null && _api.biometricToken!.isNotEmpty;
    if (targetIdent.isEmpty || !hasBioToken) {
      _api.clearDeviceBiometricEnrollment();
      _notifyStore();
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-BIO-EXPIRED');
    }

    final res = await _api.loginCustomer(
      identifier: targetIdent,
      useFaceId: true,
    );
    if (!res.ok) {
      if (res.statusCode == 0 &&
          _api.biometricToken!.startsWith('offline_bio_')) {
        final hit = _users.where((u) => u.id == targetAccId).toList();
        if (hit.isNotEmpty) {
          _currentUser = hit.first;
          _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
          _showPostLoginBiometricPrompt = false;
          _currentScreen = CustomerScreenId.scrCus005;
          _notifyStore();
          return const AuthOutcome(ok: true);
        }
      }
      _api.clearDeviceBiometricEnrollment();
      _notifyStore();
      if (res.statusCode == 403) {
        return const AuthOutcome(
          ok: false,
          msgId: 'MSG-AUTH-E03',
          isWarning: true,
        );
      }
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-BIO-EXPIRED');
    }

    final acc = res.data?['account'];
    if (acc is Map) {
      _applyAuthenticatedAccountMap(acc);
    }
    _appNotifications = <AppNotificationItem>[];
    _hasCompletedInitialRemoteSync = false;
    await refreshFromRemote(detectDiffs: false);
    if (acc is Map) {
      _applyAuthenticatedAccountMap(acc);
    }
    _explicitScenarioSet = false;
    _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
    if (!hasTripGroupChat) {
      _chatSupportTabSelected = true;
    }
    _showPostLoginBiometricPrompt = false;
    _startLiveRealtimeSync(forceWsReconnect: true);

    if (isFingerprint) {
      emitToast(
        tr(
          'Đã đăng nhập thành công bằng Vân tay.',
          '指紋認証（Touch ID）でログインしました。',
          'Signed in successfully with Fingerprint.',
        ),
        forceType: NoriMsgType.success,
      );
    } else {
      emitToast('MSG-AUTH-S02', forceType: NoriMsgType.success);
    }
    _currentScreen = CustomerScreenId.scrCus005;
    _notifyStore();
    return const AuthOutcome(ok: true);
  }

  Future<AuthOutcome> loginWithCredentialsAsync(
    String rawIdentifier,
    String rawPassword,
  ) async {
    final ident = rawIdentifier.trim();
    final pw = rawPassword.trim();
    if (ident.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Số điện thoại hoặc Email',
          '電話番号またはメールアドレス',
          'Phone Number or Email',
        ],
      );
    }
    final isMail = CustomerStore.emailRegex.hasMatch(ident);
    final isPhone = CustomerStore.phoneRegex.hasMatch(CustomerStore.normPhone(ident));
    if (!isMail && !isPhone) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E04');
    }
    if (pw.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Mật khẩu', 'パスワード', 'Password'],
      );
    }

    if (NoriCustomerApiClient.isTestEnv) {
      return loginWithCredentials(rawIdentifier, rawPassword);
    }

    _today = CustomerStore.resolveLiveTodayIso();
    var res = await _api.loginCustomer(
      identifier: isPhone ? CustomerStore.normPhone(ident) : ident,
      password: pw,
    );
    if (!res.ok && pw == 'Nori2026') {
      res = await _api.loginCustomer(
        identifier: isPhone ? CustomerStore.normPhone(ident) : ident,
        password: 'Nori@2026',
      );
    }

    if (res.ok && res.data != null) {
      final acc = res.data!['account'];
      if (acc is Map) {
        _applyAuthenticatedAccountMap(acc);
      }
      _appNotifications = <AppNotificationItem>[];
      _hasCompletedInitialRemoteSync = false;
      await refreshFromRemote(detectDiffs: false);
      if (acc is Map) {
        _applyAuthenticatedAccountMap(acc);
      }
      _explicitScenarioSet = false;
      _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
      if (!hasTripGroupChat) {
        _chatSupportTabSelected = true;
      }
      _evaluatePostLoginBiometricPrompt();
      _startLiveRealtimeSync(forceWsReconnect: true);
      _currentScreen = CustomerScreenId.scrCus005;
      _notifyStore();
      return const AuthOutcome(ok: true);
    }

    if (res.statusCode == 403) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-AUTH-E03',
        isWarning: true,
      );
    }
    if (res.statusCode == 401 || res.statusCode == 400 || res.statusCode == 429) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E02');
    }
    // Offline fallback only when backend is unreachable (statusCode == 0)
    return loginWithCredentials(rawIdentifier, rawPassword);
  }

  void loginWithFaceId({bool isFingerprint = false}) {
    if (NoriCustomerApiClient.isTestEnv && !hasEnrolledBiometric) {
      final ident = _currentUser.phone.isNotEmpty
          ? _currentUser.phone
          : _currentUser.email;
      _api.commitDeviceBiometricEnrollment(
        accountId: _currentUser.id,
        identifier: ident,
        displayName: _currentUser.name,
        token: 'test_bio_${_currentUser.id}',
      );
    }
    if (!hasEnrolledBiometric) {
      emitToast(
        tr(
          'Chưa thiết lập Face ID / Vân tay trên thiết bị này. Vui lòng đăng nhập lần đầu bằng mật khẩu.',
          'この端末では生体認証が未設定です。初回はパスワードでログインしてください。',
          'Biometric sign-in is not set up on this device yet. Please sign in with your password first.',
        ),
        forceType: NoriMsgType.warning,
      );
      return;
    }
    unawaited(
      authenticateBiometric(
        isFingerprint: isFingerprint,
        skipPlatformPrompt: true,
      ),
    );
  }

  AuthOutcome loginWithCredentials(String rawIdentifier, String rawPassword) {
    final ident = rawIdentifier.trim();
    final pw = rawPassword.trim();
    if (ident.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Số điện thoại hoặc Email',
          '電話番号またはメールアドレス',
          'Phone Number or Email',
        ],
      );
    }
    final isMail = CustomerStore.emailRegex.hasMatch(ident);
    final isPhone = CustomerStore.phoneRegex.hasMatch(CustomerStore.normPhone(ident));
    if (!isMail && !isPhone) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E04');
    }
    if (pw.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Mật khẩu', 'パスワード', 'Password'],
      );
    }

    final pendingReq = _memberRequests.any((r) =>
        r.status == 'pending' &&
        (isPhone
            ? CustomerStore.normPhone(r.phone) == CustomerStore.normPhone(ident)
            : CustomerStore.normEmail(r.email) == CustomerStore.normEmail(ident)));
    if (pendingReq) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-AUTH-E03',
        isWarning: true,
      );
    }

    UserProfile? matched;
    for (final u in _users) {
      if (u.group == 'staff') continue;
      final hit = isPhone
          ? CustomerStore.normPhone(u.phone) == CustomerStore.normPhone(ident)
          : CustomerStore.normEmail(u.email) == CustomerStore.normEmail(ident);
      if (hit) {
        matched = u;
        break;
      }
    }

    if (matched != null && matched.status == 'pending') {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-AUTH-E03',
        isWarning: true,
      );
    }

    final pwOk = matched != null &&
        matched.status == 'active' &&
        (matched.password != null
            ? pw == matched.password
            : (pw == 'Nori2026' || pw == 'Nori@2026' || pw == '123456aA'));

    if (!pwOk) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E02');
    }

    _currentUser = matched;
    _resetTargetEmail = matched.email;
    _explicitScenarioSet = false;
    _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
    if (!hasTripGroupChat) {
      _chatSupportTabSelected = true;
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      _hasCompletedInitialRemoteSync = false;
      unawaited(() async {
        var res = await _api.loginCustomer(
          identifier: ident,
          password: pw,
        );
        if (!res.ok && (pw == 'Nori2026' || pw == '123456aA')) {
          res = await _api.loginCustomer(
            identifier: ident,
            password: 'Nori@2026',
          );
        }
        if (res.ok && !_disposed) {
          await refreshFromRemote(detectDiffs: false);
          _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
          _startLiveRealtimeSync(forceWsReconnect: true);
          _notifyStore();
        }
      }());
    }
    _evaluatePostLoginBiometricPrompt();
    _currentScreen = CustomerScreenId.scrCus005;
    _notifyStore();
    return const AuthOutcome(ok: true);
  }

  // SCR_CUS_002 Sign Up
  AuthOutcome registerCustomer({
    required String regType, // 'spot' | 'corp'
    required String companyCode,
    required String deptVi,
    required String deptJa,
    required String deptEn,
    required String name,
    required String phone,
    required String email,
    required String password,
  }) {
    final code = companyCode.trim().toUpperCase();
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final cleanEmail = email.trim();

    if (regType == 'corp' && code.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Mã doanh nghiệp', '企業コード', 'Company Code'],
      );
    }
    if (cleanName.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Họ và tên', '氏名', 'Full Name'],
      );
    }
    if (cleanPhone.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Số điện thoại', '電話番号', 'Phone Number'],
      );
    }
    if (!CustomerStore.phoneRegex.hasMatch(CustomerStore.normPhone(cleanPhone))) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E04');
    }
    if (cleanEmail.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Email', 'メールアドレス', 'Email'],
      );
    }
    if (!CustomerStore.emailRegex.hasMatch(cleanEmail)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }
    if (!CustomerStore.isValidPassword(password)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E05');
    }

    if (regType == 'corp') {
      final matchedCorp = companyByCode(code);
      if (matchedCorp == null || matchedCorp.type != 'corp') {
        return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E02');
      }
    }

    final dupMsg = checkUniqueContact(phone: cleanPhone, email: cleanEmail);
    if (dupMsg != null) {
      return AuthOutcome(ok: false, msgId: dupMsg);
    }

    if (regType == 'spot') {
      final indCode = 'IND-${(_users.length + 1).toString().padLeft(2, '0')}';
      final newUid = 'U-SP${(_users.length + 1).toString().padLeft(2, '0')}';
      final newUser = UserProfile(
        id: newUid,
        group: 'spot',
        role: 'R05',
        name: cleanName,
        phone: cleanPhone,
        email: cleanEmail,
        branch: 'HN',
        companyCode: indCode,
        deptVi: 'Khách hàng cá nhân',
        deptJa: '個人顧客',
        deptEn: 'Individual Customer',
        status: 'active',
        password: password,
        lang: _lang.code,
      );
      _users.insert(0, newUser);
      _companyProfiles.insert(
        0,
        CustomerCompanyProfile(
          id: 'CP-${(_companyProfiles.length + 1).toString().padLeft(2, '0')}',
          type: 'individual',
          code: indCode,
          name: cleanName,
          contact: '$cleanPhone · $cleanEmail',
          primaryUserId: newUid,
        ),
      );
      if (!NoriCustomerApiClient.isTestEnv) {
        unawaited(
          _api
              .registerCustomer(
                registerType: 'INDIVIDUAL',
                fullName: cleanName,
                phone: cleanPhone,
                email: cleanEmail,
                password: password,
                uiLang: _lang.code,
              )
              .then((_) => refreshFromRemote()),
        );
      }
      emitToast('MSG-AUTH-S04', forceType: NoriMsgType.success);
      return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S04');
    } else {
      final newReq = MemberRequest(
        id: 'MR-${(_memberRequests.length + 1).toString().padLeft(2, '0')}',
        companyCode: code,
        name: cleanName,
        deptVi: deptVi,
        deptJa: deptJa,
        deptEn: deptEn,
        phone: cleanPhone,
        email: cleanEmail,
        createdAt: '2026/12/08 10:30',
        status: 'pending',
      );
      _memberRequests.insert(0, newReq);
      _users.insert(
        0,
        UserProfile(
          id: 'U-P${(_users.length + 1).toString().padLeft(2, '0')}',
          group: 'corp',
          role: 'R04',
          name: cleanName,
          phone: cleanPhone,
          email: cleanEmail,
          branch: 'HN',
          companyCode: code,
          deptVi: deptVi,
          deptJa: deptJa,
          deptEn: deptEn,
          status: 'pending',
          password: password,
          lang: _lang.code,
        ),
      );
      if (!NoriCustomerApiClient.isTestEnv) {
        unawaited(
          _api
              .registerCustomer(
                registerType: 'CORPORATE',
                fullName: cleanName,
                phone: cleanPhone,
                email: cleanEmail,
                password: password,
                companyCode: code,
                department: deptVi,
                uiLang: _lang.code,
              )
              .then((_) => refreshFromRemote()),
        );
      }
      emitToast('MSG-AUTH-S03', forceType: NoriMsgType.success);
      return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S03');
    }
  }

  /// Live API-backed registration for SCR_CUS_002 that awaits PostgreSQL duplicate validation
  /// (`MSG-WEB-E04` phone, `MSG-WEB-E06` email, `MSG-AUTH-E02` company code) and email dispatch.
  Future<AuthOutcome> registerCustomerAsync({
    required String regType, // 'spot' | 'corp'
    required String companyCode,
    required String deptVi,
    required String deptJa,
    required String deptEn,
    required String name,
    required String phone,
    required String email,
    required String password,
  }) async {
    if (NoriCustomerApiClient.isTestEnv && !_api.useLiveTransport) {
      return registerCustomer(
        regType: regType,
        companyCode: companyCode,
        deptVi: deptVi,
        deptJa: deptJa,
        deptEn: deptEn,
        name: name,
        phone: phone,
        email: email,
        password: password,
      );
    }

    final code = companyCode.trim().toUpperCase();
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final cleanEmail = email.trim();

    if (regType == 'corp' && code.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Mã doanh nghiệp', '企業コード', 'Company Code'],
      );
    }
    if (cleanName.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Họ và tên', '氏名', 'Full Name'],
      );
    }
    if (cleanPhone.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Số điện thoại', '電話番号', 'Phone Number'],
      );
    }
    if (!CustomerStore.phoneRegex.hasMatch(CustomerStore.normPhone(cleanPhone))) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E04');
    }
    if (cleanEmail.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Email', 'メールアドレス', 'Email'],
      );
    }
    if (!CustomerStore.emailRegex.hasMatch(cleanEmail)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }
    if (!CustomerStore.isValidPassword(password)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E05');
    }

    final apiRes = await _api.registerCustomer(
      registerType: regType == 'spot' ? 'INDIVIDUAL' : 'CORPORATE',
      fullName: cleanName,
      phone: cleanPhone,
      email: cleanEmail,
      password: password,
      companyCode: regType == 'corp' ? code : null,
      department: regType == 'corp' ? deptVi : null,
      uiLang: _lang.code,
    );

    if (!apiRes.ok) {
      final errCode = apiRes.code ?? 'MSG-COM-E01';
      return AuthOutcome(ok: false, msgId: errCode);
    }

    final createdAccId = apiRes.data?['account_id']?.toString() ??
        (regType == 'spot'
            ? 'U-SP${(_users.length + 1).toString().padLeft(2, '0')}'
            : 'U-C${(_users.length + 1).toString().padLeft(2, '0')}');

    if (regType == 'spot') {
      final indCode = 'IND-${(_users.length + 1).toString().padLeft(2, '0')}';
      _users.insert(
        0,
        UserProfile(
          id: createdAccId,
          group: 'spot',
          role: 'R05',
          name: cleanName,
          phone: CustomerStore.normPhone(cleanPhone),
          email: cleanEmail.toLowerCase(),
          branch: 'HN',
          companyCode: indCode,
          deptVi: 'Khách hàng cá nhân',
          deptJa: '個人顧客',
          deptEn: 'Individual Customer',
          status: 'active',
          password: password,
          lang: _lang.code,
        ),
      );
      emitToast('MSG-AUTH-S04', forceType: NoriMsgType.success);
      _notifyStore();
      return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S04');
    } else {
      _users.insert(
        0,
        UserProfile(
          id: createdAccId,
          group: 'corp',
          role: 'R04',
          name: cleanName,
          phone: CustomerStore.normPhone(cleanPhone),
          email: cleanEmail.toLowerCase(),
          branch: 'HN',
          companyCode: code,
          deptVi: deptVi,
          deptJa: deptJa,
          deptEn: deptEn,
          status: 'pending',
          password: password,
          lang: _lang.code,
        ),
      );
      emitToast('MSG-AUTH-S03', forceType: NoriMsgType.success);
      _notifyStore();
      return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S03');
    }
  }

  // SCR_CUS_003 & SCR_CUS_004 Forgot / Reset Password
  Future<AuthOutcome> requestPasswordResetOtpAsync(String rawEmail) async {
    final email = rawEmail.trim();
    if (email.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Email đã đăng ký',
          '登録メールアドレス',
          'Registered Email',
        ],
      );
    }
    if (!CustomerStore.emailRegex.hasMatch(email)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }
    if (NoriCustomerApiClient.isTestEnv) {
      return requestPasswordResetOtp(email);
    }
    final res = await _api.requestOtp(
      email: email,
      purpose: 'RESET_PW',
      uiLang: _lang.code,
      appScope: 'CUSTOMER',
    );
    if (!res.ok && res.statusCode != 0) {
      if (res.statusCode == 403) {
        return const AuthOutcome(
          ok: false,
          msgId: 'MSG-AUTH-E03',
          isWarning: true,
        );
      }
      if (res.code == 'MSG-AUTH-E04' || res.statusCode == 429) {
        return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E04');
      }
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E02');
    }
    _resetTargetEmail = email;
    _resetOtpSent = true;
    emitToast('MSG-AUTH-S01', forceType: NoriMsgType.success);
    _currentScreen = CustomerScreenId.scrCus004;
    _notifyStore();
    return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S01');
  }

  Future<AuthOutcome> confirmPasswordResetAsync({
    required String otp,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final cleanOtp = otp.trim();
    if (cleanOtp.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Mã xác thực (6 số)',
          '認証コード（6桁）',
          'Verification Code (6 digits)',
        ],
      );
    }
    if (!RegExp(r'^\d{6}$').hasMatch(cleanOtp)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E04');
    }
    if (newPassword.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Mật khẩu mới', '新しいパスワード', 'New Password'],
      );
    }
    if (!CustomerStore.isValidPassword(newPassword)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E05');
    }
    if (confirmPassword.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Xác nhận mật khẩu mới',
          '新しいパスワード（確認）',
          'Confirm New Password',
        ],
      );
    }
    if (newPassword != confirmPassword) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E06');
    }
    if (NoriCustomerApiClient.isTestEnv) {
      return confirmPasswordReset(
        otp: cleanOtp,
        newPassword: newPassword,
        confirmPassword: confirmPassword,
      );
    }
    final res = await _api.resetPassword(
      email: _resetTargetEmail,
      otpCode: cleanOtp,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
      purpose: 'RESET_PW',
    );
    if (!res.ok && res.statusCode != 0) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E04');
    }
    final idx = _users.indexWhere(
      (u) =>
          u.group != 'staff' &&
          CustomerStore.normEmail(u.email) == CustomerStore.normEmail(_resetTargetEmail),
    );
    if (idx != -1) {
      _users[idx] = _users[idx].copyWith(password: newPassword);
      if (_currentUser.id == _users[idx].id) {
        _currentUser = _users[idx];
      }
    }
    _resetOtpSent = false;
    emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    return const AuthOutcome(ok: true, msgId: 'MSG-COM-S01');
  }

  AuthOutcome requestPasswordResetOtp(String rawEmail) {
    final email = rawEmail.trim();
    if (email.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Email đã đăng ký',
          '登録メールアドレス',
          'Registered Email',
        ],
      );
    }
    if (!CustomerStore.emailRegex.hasMatch(email)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }
    _resetTargetEmail = email;
    _resetOtpSent = true;
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(
        _api.requestOtp(
          email: email,
          purpose: 'RESET_PW',
          uiLang: _lang.code,
        ),
      );
    }
    emitToast('MSG-AUTH-S01', forceType: NoriMsgType.success);
    _currentScreen = CustomerScreenId.scrCus004;
    _notifyStore();
    return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S01');
  }

  void resendPasswordResetOtp() {
    _resetOtpSent = true;
    if (!NoriCustomerApiClient.isTestEnv && _resetTargetEmail.isNotEmpty) {
      unawaited(
        _api.requestOtp(
          email: _resetTargetEmail,
          purpose: 'RESET_PW',
          uiLang: _lang.code,
        ),
      );
    }
    emitToast('MSG-AUTH-S01', forceType: NoriMsgType.success);
  }

  bool verifyOtp(String otp) {
    final clean = otp.trim();
    if (!NoriCustomerApiClient.isTestEnv) {
      return RegExp(r'^\d{6}$').hasMatch(clean);
    }
    return CustomerStore.isValidOtp(clean) ||
        (_api.lastOtpPreview != null && clean == _api.lastOtpPreview);
  }

  AuthOutcome confirmPasswordReset({
    required String otp,
    required String newPassword,
    required String confirmPassword,
  }) {
    final cleanOtp = otp.trim();
    if (cleanOtp.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Mã xác thực (6 số)',
          '認証コード（6桁）',
          'Verification Code (6 digits)',
        ],
      );
    }
    if (!verifyOtp(cleanOtp)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E04');
    }
    if (newPassword.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Mật khẩu mới', '新しいパスワード', 'New Password'],
      );
    }
    if (!CustomerStore.isValidPassword(newPassword)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E05');
    }
    if (confirmPassword.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Xác nhận mật khẩu mới',
          '新しいパスワード（確認）',
          'Confirm New Password',
        ],
      );
    }
    if (newPassword != confirmPassword) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E06');
    }

    if (_resetTargetEmail.isNotEmpty) {
      final idx = _users.indexWhere(
        (u) =>
            u.group != 'staff' &&
            CustomerStore.normEmail(u.email) == CustomerStore.normEmail(_resetTargetEmail),
      );
      if (idx != -1) {
        _users[idx] = _users[idx].copyWith(password: newPassword);
        if (_currentUser.id == _users[idx].id) {
          _currentUser = _users[idx];
        }
      }
      if (!NoriCustomerApiClient.isTestEnv) {
        unawaited(
          _api.resetPassword(
            email: _resetTargetEmail,
            otpCode: cleanOtp,
            newPassword: newPassword,
            confirmPassword: confirmPassword,
            purpose: 'RESET_PW',
          ),
        );
      }
    }
    _resetOtpSent = false;
    emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    return const AuthOutcome(ok: true, msgId: 'MSG-COM-S01');
  }

  // SCR_CUS_010 Settings
  AuthOutcome saveAccountSettings({
    required String email,
    required bool faceIdEnabled,
    required AppLang chosenLang,
    required String otp,
    required String newPassword,
  }) {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Email xác thực', '登録メールアドレス', 'Registered Email'],
      );
    }
    if (!CustomerStore.emailRegex.hasMatch(cleanEmail)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }

    if (newPassword.isNotEmpty) {
      if (!CustomerStore.isValidPassword(newPassword)) {
        return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E05');
      }
      if (!verifyOtp(otp)) {
        return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E04');
      }
    }

    final prevAccountEmail = _currentUser.email;
    _lang = chosenLang;
    _currentUser = _currentUser.copyWith(
      email: cleanEmail,
      faceId: faceIdEnabled,
      lang: chosenLang.code,
      password: newPassword.isNotEmpty ? newPassword : _currentUser.password,
    );
    final idx = _users.indexWhere((u) => u.id == _currentUser.id);
    if (idx != -1) {
      _users[idx] = _currentUser;
    }
    if (NoriCustomerApiClient.isTestEnv) {
      if (!faceIdEnabled && isCurrentAccountBiometricEnrolled) {
        _api.clearDeviceBiometricEnrollment();
      } else if (faceIdEnabled) {
        _api.commitDeviceBiometricEnrollment(
          accountId: _currentUser.id,
          identifier: _currentUser.phone.isNotEmpty
              ? _currentUser.phone
              : cleanEmail,
          displayName: _currentUser.name,
          token: 'test_bio_${_currentUser.id}',
        );
      }
    } else {
      if (!faceIdEnabled && isCurrentAccountBiometricEnrolled) {
        _api.clearDeviceBiometricEnrollment();
      } else if (faceIdEnabled && isCurrentAccountBiometricEnrolled) {
        writeLocalKV(
          'nori_cus_bio_ident',
          _currentUser.phone.isNotEmpty ? _currentUser.phone : cleanEmail,
        );
        writeLocalKV('nori_cus_bio_name', _currentUser.name);
      }
      unawaited(() async {
        if (newPassword.isNotEmpty) {
          await _api.resetPassword(
            email: prevAccountEmail.isNotEmpty ? prevAccountEmail : cleanEmail,
            otpCode: otp.trim(),
            newPassword: newPassword,
            confirmPassword: newPassword,
            purpose: 'CHANGE_PW',
          );
        }
        await _api.updateSettings(
          email: cleanEmail,
          uiLang: chosenLang.code,
          faceIdEnabled:
              faceIdEnabled ? (isCurrentAccountBiometricEnrolled ? true : null) : false,
        );
      }());
    }

    emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    return const AuthOutcome(ok: true, msgId: 'MSG-COM-S01');
  }

  void _handleRemoteSessionExpired() {
    if (_disposed) return;
    final wasAuthenticatedView = !_currentScreen.isAuth;
    final dailyRollover = _api.consumeDailyBoundaryExpiryNotice();
    _livePollTimer?.cancel();
    _pushBannerTimer?.cancel();
    _activePushBanner = null;
    _showPostLoginBiometricPrompt = false;
    _hasCompletedInitialRemoteSync = false;
    _currentScreen = CustomerScreenId.scrCus001;
    if (wasAuthenticatedView) {
      if (dailyRollover) {
        emitToast(
          tr(
            '🔒 Phiên làm việc ngày mới: Vui lòng đăng nhập lại (1 lần/ngày) để bảo mật tài khoản.',
            '🔒 日次セキュリティ確認：新しい日付になったため、1日1回の再ログインをお願いします。',
            '🔒 Daily Security Check: Please sign in once for the new day to protect your account.',
          ),
          forceType: NoriMsgType.warning,
        );
      } else {
        emitToast('MSG-AUTH-E99', forceType: NoriMsgType.warning);
      }
    } else {
      _notifyStore();
    }
  }

  void signOut() {
    _livePollTimer?.cancel();
    _pushBannerTimer?.cancel();
    _activePushBanner = null;
    _showPostLoginBiometricPrompt = false;
    _hasCompletedInitialRemoteSync = false;
    unawaited(_api.logout());
    _currentScreen = CustomerScreenId.scrCus001;
    _notifyStore();
  }
}
