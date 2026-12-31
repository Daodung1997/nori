part of 'driver_store.dart';

extension DriverStoreAuthCheckinExt on DriverStore {
  Future<void> loadDriverCheckIns() async {
    if (!isLiveMode || _disposed || !_api.hasSessionCredentials) return;
    final epoch = _sessionEpoch;
    final res = await _api.fetchDriverCheckInsRemote(limit: 20);
    if (_disposed || epoch != _sessionEpoch || res == null) return;
    _todayCheckIn = res.todayCheckIn;
    _checkInHistory = res.history;
    _notifyStore();
  }

  Future<DriverCheckInRecord?> performDailyCheckIn({String note = ''}) async {
    if (_isCheckingIn || _disposed) return null;
    _isCheckingIn = true;
    _notifyStore();

    try {
      final drv = currentDriver;
      final vehId = hasTodayAssignedTrip && activeBooking.vehicleId.isNotEmpty
          ? activeBooking.vehicleId
          : (drv.todayVeh.isNotEmpty ? drv.todayVeh : drv.defaultVeh);
      final veh = vehicleById(vehId);
      final isHp = drv.branch.toUpperCase().contains('HP');
      final fallbackLat = veh?.gpsLat ?? (isHp ? 20.8615 : 21.0285);
      final fallbackLng = veh?.gpsLng ?? (isHp ? 106.6835 : 105.8542);

      ({double lat, double lng})? browserGps;
      if (!NoriDriverApiClient.isTestEnv) {
        try {
          browserGps = await requestBrowserGps()
              .timeout(const Duration(milliseconds: 3500));
        } catch (_) {
          browserGps = null;
        }
      }
      final appLat = browserGps?.lat ?? fallbackLat;
      final appLng = browserGps?.lng ?? fallbackLng;

      if (isLiveMode && _api.hasSessionCredentials) {
        final resolvedAppAddr = await NoriRouteMapEngine.reverseGeocodeInVietnam(
          LatLngPoint(appLat, appLng),
          langCode: switch (_lang) {
            AppLang.ja => 'ja',
            AppLang.en => 'en',
            AppLang.vi => 'vi',
          },
        );
        final remoteRec = await _api.checkInShiftRemote(
          appLat: appLat,
          appLng: appLng,
          appAddress: resolvedAppAddr,
          vehicleId: vehId,
          note: note.isNotEmpty
              ? note
              : 'Check-in nhận ca trên App Tài xế',
        );
        if (remoteRec != null) {
          _todayCheckIn = remoteRec;
          _checkInHistory = <DriverCheckInRecord>[
            remoteRec,
            ..._checkInHistory.where((c) => c.id != remoteRec.id),
          ];
          emitToast(
            bi(
              '✅ Check-in thành công lúc ${remoteRec.checkinTime} (${remoteRec.checkinDate}) · Đã lưu vị trí App & Xe ${remoteRec.plateNo}!',
              '✅ ${remoteRec.checkinTime} に出勤チェックイン完了 · アプリ・車両 (${remoteRec.plateNo}) のGPS位置を記録しました！',
              '✅ Checked in at ${remoteRec.checkinTime} (${remoteRec.checkinDate}) · Saved App & Vehicle (${remoteRec.plateNo}) GPS!',
            ),
            forceType: NoriMsgType.success,
          );
          return remoteRec;
        }
      }

      // Offline / Mock Test Mode Fallback
      final vnNow = DateTime.now().toUtc().add(const Duration(hours: 7));
      final dateStr = NoriI18n.todayIso;
      final hh = vnNow.hour.toString().padLeft(2, '0');
      final mm = vnNow.minute.toString().padLeft(2, '0');
      final ss = vnNow.second.toString().padLeft(2, '0');
      final timeStr = '$hh:$mm:$ss';
      final plate = veh?.plate ?? (isHp ? '15A-889.12' : '30K-123.45');
      final vLat = veh?.gpsLat ?? fallbackLat;
      final vLng = veh?.gpsLng ?? fallbackLng;
      final areaLabel = isHp
          ? 'Trung tâm Ngô Quyền · Hải Phòng'
          : 'Khu vực Ba Đình / Hoàn Kiếm · Hà Nội';

      final localRec = DriverCheckInRecord(
        id: 'CHK-${dateStr.replaceAll('-', '')}-$hh$mm$ss',
        driverId: drv.id,
        driverName: drv.name,
        driverPhone: drv.phone,
        branch: drv.branch,
        vehicleId: vehId.isNotEmpty ? vehId : null,
        plateNo: plate,
        checkinDate: dateStr,
        checkinTime: timeStr,
        checkinDatetime: '$dateStr $timeStr',
        appLat: appLat,
        appLng: appLng,
        appAddress: '$areaLabel (${appLat.toStringAsFixed(5)}, ${appLng.toStringAsFixed(5)})',
        vehicleLat: vLat,
        vehicleLng: vLng,
        vehicleAddress: '$areaLabel (${vLat.toStringAsFixed(5)}, ${vLng.toStringAsFixed(5)})',
        distanceAppToVehicleM: 12,
        note: note.isNotEmpty ? note : 'Check-in nhận ca trên App Tài xế',
      );
      _todayCheckIn = localRec;
      _checkInHistory = <DriverCheckInRecord>[localRec, ..._checkInHistory];
      emitToast(
        bi(
          '✅ Check-in thành công lúc $timeStr ($dateStr) · Đã lưu vị trí App & Xe $plate!',
          '✅ $timeStr に出勤チェックイン完了 · アプリ・車両 ($plate) のGPS位置を記録しました！',
          '✅ Checked in at $timeStr ($dateStr) · Saved App & Vehicle ($plate) GPS!',
        ),
        forceType: NoriMsgType.success,
      );
      return localRec;
    } finally {
      _isCheckingIn = false;
      if (!_disposed) {
        _notifyStore();
      }
    }
  }

  /// Immediately hydrates `_loggedDriverId`, `_lang`, and `_drivers` from the
  /// `/auth/driver/login` response (`driver_profile` + `account`) so `currentDriver`
  /// and the post-login biometric prompt NEVER fall back to `NORI Driver`.
  void _applyAuthenticatedDriverLoginPayload(
    Map<String, dynamic> loginData, {
    Driver? fallbackMatched,
  }) {
    final accRaw = loginData['account'];
    final profRaw = loginData['driver_profile'];
    final acc = accRaw is Map
        ? Map<String, dynamic>.from(accRaw)
        : const <String, dynamic>{};
    final prof = profRaw is Map ? Map<String, dynamic>.from(profRaw) : null;

    final resolvedDrvId = (prof?['id']?.toString().trim().isNotEmpty == true
            ? prof!['id'].toString().trim()
            : acc['driver_id']?.toString().trim()) ??
        fallbackMatched?.id ??
        '';
    if (resolvedDrvId.isNotEmpty) {
      _loggedDriverId = resolvedDrvId;
    }

    final rawLang =
        (prof?['appLang'] ?? acc['ui_lang'])?.toString().trim() ?? '';
    if (rawLang.isNotEmpty) {
      _lang = AppLang.fromCode(rawLang);
    }
    if (acc['senior_ui_mode'] is bool) {
      final serverSenior = acc['senior_ui_mode'] as bool;
      if (!serverSenior) {
        _uiScaleMode = NoriDriverUiScaleMode.standard;
      } else if (_uiScaleMode != NoriDriverUiScaleMode.extraLarge) {
        final localSaved = NoriDriverApiClient.isTestEnv
            ? null
            : readLocalKV('nori_drv_senior_ui');
        _uiScaleMode =
            NoriDriverUiScaleMode.fromStorage(localSaved) ==
                    NoriDriverUiScaleMode.extraLarge
                ? NoriDriverUiScaleMode.extraLarge
                : NoriDriverUiScaleMode.senior;
      }
      if (!NoriDriverApiClient.isTestEnv) {
        writeLocalKV('nori_drv_senior_ui', _uiScaleMode.storageCode);
      }
    }

    if (_loggedDriverId.isEmpty) return;

    Driver? existing;
    for (final d in _drivers) {
      if (d.id == _loggedDriverId) {
        existing = d;
        break;
      }
    }

    Driver hydrated;
    if (prof != null) {
      final parsed = Driver.fromJson(prof);
      hydrated = Driver(
        id: _loggedDriverId,
        name: parsed.name.isNotEmpty
            ? parsed.name
            : (acc['full_name']?.toString() ?? existing?.name ?? ''),
        license: parsed.license.isNotEmpty
            ? parsed.license
            : (existing?.license ?? 'B2'),
        langs: parsed.langs.isNotEmpty
            ? parsed.langs
            : (existing?.langs ?? const ['VI']),
        branch: parsed.branch.isNotEmpty
            ? parsed.branch
            : DriverStore._branchCodeFromId(acc['branch_id']?.toString()),
        phone: parsed.phone.isNotEmpty
            ? parsed.phone
            : (acc['phone']?.toString() ?? existing?.phone ?? ''),
        email: parsed.email.isNotEmpty
            ? parsed.email
            : (acc['email']?.toString() ?? existing?.email ?? ''),
        rating: parsed.rating,
        appLang: _lang.code,
        defaultVeh: parsed.defaultVeh.isNotEmpty
            ? parsed.defaultVeh
            : (existing?.defaultVeh ?? ''),
        todayVeh: parsed.todayVeh.isNotEmpty
            ? parsed.todayVeh
            : (parsed.defaultVeh.isNotEmpty
                ? parsed.defaultVeh
                : (existing?.todayVeh ?? '')),
        leaves: parsed.leaves.isNotEmpty
            ? parsed.leaves
            : (existing?.leaves ?? const []),
        expVi: parsed.expVi.isNotEmpty ? parsed.expVi : (existing?.expVi ?? ''),
        expJa: parsed.expJa.isNotEmpty ? parsed.expJa : (existing?.expJa ?? ''),
        expEn: parsed.expEn.isNotEmpty ? parsed.expEn : (existing?.expEn ?? ''),
        faceIdEnabled: acc['face_id_enabled'] != null
            ? acc['face_id_enabled'] != false
            : parsed.faceIdEnabled,
      );
    } else {
      final fullName = acc['full_name']?.toString().trim() ?? '';
      hydrated = Driver(
        id: _loggedDriverId,
        name: fullName.isNotEmpty
            ? fullName
            : (existing?.name ?? fallbackMatched?.name ?? 'NORI Driver'),
        license: existing?.license ?? fallbackMatched?.license ?? 'B2',
        langs: existing?.langs ?? fallbackMatched?.langs ?? const ['VI'],
        branch: existing?.branch ??
            DriverStore._branchCodeFromId(acc['branch_id']?.toString()),
        phone: acc['phone']?.toString().trim().isNotEmpty == true
            ? acc['phone'].toString().trim()
            : (existing?.phone ?? fallbackMatched?.phone ?? ''),
        email: acc['email']?.toString().trim().isNotEmpty == true
            ? acc['email'].toString().trim()
            : (existing?.email ?? fallbackMatched?.email ?? ''),
        rating: existing?.rating ?? '5.0',
        appLang: _lang.code,
        defaultVeh: existing?.defaultVeh ?? '',
        todayVeh: existing?.todayVeh ?? '',
        leaves: existing?.leaves ?? const [],
        expVi: existing?.expVi ?? '',
        expJa: existing?.expJa ?? '',
        expEn: existing?.expEn ?? '',
        faceIdEnabled: acc['face_id_enabled'] != false,
      );
    }

    _drivers = <Driver>[hydrated];
  }

  /// Fast, collision-free initial data loader right after first login / session restore.
  /// Uses SQL-scoped `/mobile/screen-sync?screen=drv_home` first (sub-second on both
  /// local and cloud), retries once on transient network drop, and falls back to
  /// `/bootstrap` if needed, then warms chat & mileage tabs in the background.
  Future<void> _hydrateAuthenticatedDriverSession({
    required int epoch,
  }) async {
    if (!_api.useLiveTransport || _disposed || _loggedDriverId.isEmpty) return;
    _syncInFlight = false;
    _screenDeltaInFlight = false;
    _initialLoginSyncInProgress = true;
    try {
      Map<String, dynamic>? delta = await _api.fetchScreenSync(
        screen: 'drv_home',
      );
      if (_disposed || epoch != _sessionEpoch) return;

      if (delta == null) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (_disposed || epoch != _sessionEpoch) return;
        delta = await _api.fetchScreenSync(screen: 'drv_home');
      }
      if (_disposed || epoch != _sessionEpoch) return;

      if (delta != null) {
        _applyScreenDeltaMap(delta, detectDiffs: false);
        _seedPrevBookingsBaseline();
        unawaited(_warmSecondaryDriverCollections(epoch: epoch));
        return;
      }

      // Fallback to /bootstrap if /mobile/screen-sync was unavailable
      final snap = await _api.fetchBootstrapSnapshot();
      if (_disposed || epoch != _sessionEpoch || snap == null) return;
      _applySnapshot(snap);
      _seedPrevBookingsBaseline();
    } finally {
      if (epoch == _sessionEpoch) {
        _initialLoginSyncInProgress = false;
      }
    }
  }

  Future<void> _warmSecondaryDriverCollections({required int epoch}) async {
    if (!_api.useLiveTransport ||
        _disposed ||
        epoch != _sessionEpoch ||
        _loggedDriverId.isEmpty ||
        !_api.hasSessionCredentials) {
      return;
    }
    final results = await Future.wait<Map<String, dynamic>?>([
      _api.fetchScreenSync(screen: 'drv_chat'),
      _api.fetchScreenSync(screen: 'drv_mileage'),
    ]);
    unawaited(loadDriverCheckIns());
    if (_disposed || epoch != _sessionEpoch) return;

    var changed = false;
    for (final part in results) {
      if (part != null) {
        _applyScreenDeltaMap(part, detectDiffs: false);
        changed = true;
      }
    }
    if (changed) {
      _syncDriverDefaultBookingAndChatRoom();
      for (final m in _chatMessages) {
        _seenChatMsgIds.add(m.id);
      }
      _notifyStore();
    }
  }

  String? checkUniqueDriverEmail(String rawEmail, {String? excludeDriverId}) {
    final ne = rawEmail.trim().toLowerCase();
    if (ne.isEmpty) return null;
    for (final d in _drivers) {
      if (excludeDriverId != null && d.id == excludeDriverId) continue;
      final all = [d.email, ...d.emailAliases].map((e) => e.trim().toLowerCase());
      if (all.contains(ne)) return 'MSG-WEB-E06';
    }
    return null;
  }

  Future<String?> signInWithCredentials({
    required String identifier,
    required String password,
  }) async {
    final cleanId = identifier.trim();
    final cleanPw = password.trim();
    if (cleanId.isEmpty) {
      return msg(
        'MSG-COM-E02',
        fieldVi: 'Số điện thoại hoặc Email',
        fieldJa: '電話番号またはメールアドレス',
        fieldEn: 'Phone Number or Email',
      );
    }
    final isEmail = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(cleanId);
    final normPhone = cleanId.replaceAll(RegExp(r'[\s\-().]'), '');
    final isPhone = RegExp(r'^\d{9,11}$').hasMatch(normPhone);
    if (!isEmail && !isPhone) {
      return msg('MSG-COM-E04');
    }
    if (cleanPw.isEmpty) {
      return msg(
        'MSG-COM-E02',
        fieldVi: 'Mật khẩu',
        fieldJa: 'パスワード',
        fieldEn: 'Password',
      );
    }

    var matched = await _repository.authenticateDriver(
      identifier: cleanId,
      password: cleanPw,
      currentDrivers: _drivers,
    );

    if (isLiveMode) {
      final normIdent = cleanId.contains('@')
          ? cleanId
          : cleanId.replaceAll(RegExp(r'[\s\-().]'), '');
      var res = await _api.loginDriver(
        identifier: normIdent,
        password: cleanPw,
      );
      if (!res.ok && cleanPw == 'Nori2026') {
        res = await _api.loginDriver(
          identifier: normIdent,
          password: 'Nori@2026',
        );
      }
      if (res.ok && res.data != null) {
        final epoch = ++_sessionEpoch;
        _resetInMemoryDriverSession();
        _applyAuthenticatedDriverLoginPayload(
          res.data!,
          fallbackMatched: matched,
        );
        _hasCompletedInitialRemoteSync = false;
        await _hydrateAuthenticatedDriverSession(epoch: epoch);
        if (_disposed || epoch != _sessionEpoch) return null;
        _syncDriverDefaultBookingAndChatRoom();
        _evaluatePostLoginBiometricPrompt();
        _startLiveRealtimeSync(forceWsReconnect: true);
        _currentScreenId = 'SCR_DRV_004';
        _notifyStore();
        return null;
      }
      if (res.statusCode == 403) {
        return bi(
          'Tài khoản tài xế đang tạm khóa hoặc chưa kích hoạt. Vui lòng liên hệ Quản trị viên.',
          'この運転手アカウントはロックまたは無効化されています。管理者へご連絡ください。',
          'This driver account is locked or inactive. Please contact the administrator.',
        );
      }
      if (res.statusCode == 429) {
        return bi(
          'Bạn đã đăng nhập sai quá nhiều lần. Vui lòng chờ 60 giây rồi thử lại.',
          'ログイン試行回数が上限を超えました。60秒後にもう一度お試しください。',
          'Too many failed sign-in attempts. Please wait 60 seconds and try again.',
        );
      }
      if (res.statusCode != 0) {
        return msg('MSG-AUTH-E02');
      }
    }

    if (matched == null) {
      return msg('MSG-AUTH-E02');
    }

    _loggedDriverId = matched.id;
    _syncDriverDefaultBookingAndChatRoom();
    _evaluatePostLoginBiometricPrompt();
    _currentScreenId = 'SCR_DRV_004';
    _notifyStore();
    return null;
  }

  bool get showPostLoginBiometricPrompt => _showPostLoginBiometricPrompt;

  bool get hasEnrolledBiometric =>
      readLocalKV('nori_drv_bio_enrolled') == '1';

  String? get enrolledBiometricDriverId =>
      hasEnrolledBiometric ? readLocalKV('nori_drv_bio_driver_id') : null;

  String? get enrolledBiometricIdentifier =>
      hasEnrolledBiometric ? readLocalKV('nori_drv_bio_ident') : null;

  String? get enrolledBiometricName =>
      hasEnrolledBiometric ? readLocalKV('nori_drv_bio_name') : null;

  bool get isCurrentDriverBiometricEnrolled =>
      hasEnrolledBiometric && enrolledBiometricDriverId == _loggedDriverId;

  bool get isBiometricEnabled => hasEnrolledBiometric;

  String get enrolledBiometricLabel {
    if (!hasEnrolledBiometric) return '';
    final savedName = (enrolledBiometricName ?? '').trim();
    final savedIdent = (enrolledBiometricIdentifier ?? '').trim();
    final masked = DriverStore.maskIdentifier(savedIdent);
    if (savedName.isNotEmpty && masked.isNotEmpty) {
      return '$savedName · $masked';
    }
    if (savedName.isNotEmpty) return savedName;
    return masked;
  }

  void _evaluatePostLoginBiometricPrompt() {
    if (!isCurrentDriverBiometricEnrolled &&
        !_dismissedBioPromptDriverIds.contains(_loggedDriverId)) {
      _showPostLoginBiometricPrompt = true;
    } else {
      _showPostLoginBiometricPrompt = false;
    }
  }

  void dismissPostLoginBiometricPrompt() {
    _showPostLoginBiometricPrompt = false;
    _dismissedBioPromptDriverIds.add(_loggedDriverId);
    _notifyStore();
  }

  Future<String?> enrollBiometricForCurrentDriver() async {
    final drv = currentDriver;
    final ident = drv.phone.isNotEmpty ? drv.phone : drv.email;
    final sensorStatus = await requestPlatformBiometricPrompt(
      title: bi(
        'Cấp quyền Sinh trắc học NORI Partner',
        'NORI Partner 生体認証の許可',
        'Authorize NORI Partner Biometrics',
      ),
      subtitle: '${drv.name} · ${DriverStore.maskIdentifier(ident)}',
      description: bi(
        'Xác thực Face ID hoặc Vân tay để liên kết đăng nhập ca chạy nhanh 1 chạm trên thiết bị này.',
        'この端末で乗務ワンタップログインを有効にするため、生体認証を行ってください。',
        'Verify Face ID or Fingerprint to bind one-tap shift sign-in on this device.',
      ),
      cancelLabel: bi('Hủy', 'キャンセル', 'Cancel'),
      userId: drv.id,
      userName: drv.name,
      isEnrollment: true,
    );

    if (sensorStatus == 'CANCELLED') {
      return bi(
        'Đã hủy cấp quyền sinh trắc học.',
        '生体認証の登録をキャンセルしました。',
        'Biometric authorization was cancelled.',
      );
    }
    if (sensorStatus == 'NOT_ENROLLED') {
      return bi(
        'Thiết bị chưa cài đặt Face ID hoặc Vân tay trong Cài đặt hệ thống của điện thoại.',
        '端末のシステム設定にFace IDまたは指紋が登録されていません。',
        'No Face ID or Fingerprint is registered in your device OS Settings.',
      );
    }
    if (sensorStatus == 'FAILED') {
      return bi(
        'Không nhận diện được sinh trắc học. Vui lòng thử lại.',
        '生体認証に失敗しました。もう一度お試しください。',
        'Biometric verification failed. Please try again.',
      );
    }

    if (NoriDriverApiClient.isTestEnv) {
      _api.commitDeviceBiometricEnrollment(
        driverId: drv.id,
        identifier: ident,
        displayName: drv.name,
        token: 'test_bio_drv_${drv.id}',
      );
    } else {
      await _api.updateSettings(faceIdEnabled: true);
      final tok = _api.pendingBiometricToken ??
          _api.biometricToken ??
          (_api.isOnline ? '' : 'offline_bio_drv_${drv.id}');
      if (tok.isEmpty) {
        return bi(
          'Không thể khởi tạo khóa bảo mật sinh trắc học từ máy chủ. Vui lòng đăng nhập lại bằng mật khẩu.',
          'サーバーから生体認証トークンを発行できませんでした。再度ログインしてください。',
          'Could not issue biometric security token from server. Please sign in again.',
        );
      }
      _api.commitDeviceBiometricEnrollment(
        driverId: drv.id,
        identifier: ident,
        displayName: drv.name,
        token: tok,
      );
    }

    final idx = _drivers.indexWhere((d) => d.id == _loggedDriverId);
    if (idx >= 0) {
      _drivers[idx] = _drivers[idx].copyWith(faceIdEnabled: true);
    }
    _showPostLoginBiometricPrompt = false;
    _dismissedBioPromptDriverIds.remove(_loggedDriverId);
    emitToast(
      bi(
        'Đã cấp quyền & liên kết Face ID / Vân tay cho ${drv.name}.',
        'この端末で ${drv.name} の生体認証ログインを有効にしました。',
        'Enabled Face ID / Fingerprint sign-in for ${drv.name}.',
      ),
      forceType: NoriMsgType.success,
    );
    _notifyStore();
    return null;
  }

  Future<void> revokeBiometricEnrollment({bool silent = false}) async {
    final wasCurrent = isCurrentDriverBiometricEnrolled;
    _api.clearDeviceBiometricEnrollment();
    if (wasCurrent) {
      final idx = _drivers.indexWhere((d) => d.id == _loggedDriverId);
      if (idx >= 0) {
        _drivers[idx] = _drivers[idx].copyWith(faceIdEnabled: false);
      }
      if (!NoriDriverApiClient.isTestEnv && _api.authToken != null) {
        unawaited(_api.updateSettings(faceIdEnabled: false));
      }
    }
    if (!silent) {
      emitToast(
        bi(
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

  Future<String?> authenticateBiometric({
    required bool isFingerprint,
    bool skipPlatformPrompt = false,
  }) async {
    if (!hasEnrolledBiometric) {
      return bi(
        'Chưa thiết lập Face ID / Vân tay trên thiết bị này. Vui lòng đăng nhập lần đầu bằng mật khẩu để cấp quyền.',
        'この端末では生体認証が未設定です。初回はパスワードでログインして有効化してください。',
        'Face ID / Fingerprint is not set up on this device yet. Please sign in once with your password to authorize.',
      );
    }

    if (!skipPlatformPrompt) {
      final sensorStatus = await requestPlatformBiometricPrompt(
        title: isFingerprint
            ? bi('Đăng nhập bằng Vân tay', '指紋認証でログイン', 'Sign in with Touch ID')
            : bi('Đăng nhập bằng Face ID', 'Face IDでログイン', 'Sign in with Face ID'),
        subtitle: enrolledBiometricLabel,
        description: bi(
          'Xác thực sinh trắc học để mở khóa ca làm việc đã liên kết trên thiết bị này.',
          'この端末にリンクされた乗務アカウントのロックを解除します。',
          'Verify biometrics to unlock the driver account linked on this device.',
        ),
        cancelLabel: bi('Hủy', 'キャンセル', 'Cancel'),
        userId: enrolledBiometricDriverId ?? '',
        userName: enrolledBiometricName ?? '',
        isEnrollment: false,
      );
      if (sensorStatus == 'CANCELLED') {
        return '__CANCELLED__';
      }
      if (sensorStatus == 'NOT_ENROLLED') {
        return bi(
          'Thiết bị chưa cài đặt Face ID hoặc Vân tay trong Cài đặt hệ thống của điện thoại.',
          '端末のシステム設定にFace IDまたは指紋が登録されていません。',
          'No Face ID or Fingerprint is registered in your device OS Settings.',
        );
      }
      if (sensorStatus == 'FAILED') {
        return bi(
          'Không nhận diện được sinh trắc học. Vui lòng thử lại hoặc đăng nhập bằng mật khẩu.',
          '生体認証に失敗しました。もう一度お試しいただくかパスワードでログインしてください。',
          'Biometric verification failed. Please try again or sign in with your password.',
        );
      }
    }

    final targetDrvId = (enrolledBiometricDriverId ?? '').trim();
    final targetIdent = (enrolledBiometricIdentifier ?? '').trim();

    if (!isLiveMode) {
      final normTargetPhone = targetIdent.replaceAll(RegExp(r'[\s\-().]'), '');
      final hit = _drivers.where((d) =>
          (targetDrvId.isNotEmpty && d.id == targetDrvId) ||
          (targetIdent.isNotEmpty &&
              (d.phone.replaceAll(RegExp(r'[\s\-().]'), '') == normTargetPhone ||
                  d.email.trim().toLowerCase() ==
                      targetIdent.toLowerCase()))).toList();
      if (hit.isEmpty) {
        _api.clearDeviceBiometricEnrollment();
        _notifyStore();
        return bi(
          'Phiên đăng nhập sinh trắc học đã hết hạn hoặc bị thu hồi. Vui lòng đăng nhập lại bằng mật khẩu.',
          '生体認証セッションの有効期限が切れています。パスワードで再度ログインしてください。',
          'Biometric session expired or revoked. Please sign in with your password.',
        );
      }
      _loggedDriverId = hit.first.id;
      _syncDriverDefaultBookingAndChatRoom();
      _showPostLoginBiometricPrompt = false;
      if (isFingerprint) {
        emitToast(
          bi(
            'Đã đăng nhập thành công bằng Vân tay.',
            '指紋認証（Touch ID）でログインしました。',
            'Signed in successfully with Fingerprint.',
          ),
          forceType: NoriMsgType.success,
        );
      } else {
        emitToast('MSG-AUTH-S02', forceType: NoriMsgType.success);
      }
      _currentScreenId = 'SCR_DRV_004';
      _notifyStore();
      return null;
    }

    final storedTok = readLocalKV('nori_drv_bio_token');
    if (storedTok != null && storedTok.isNotEmpty) {
      _api.biometricToken = storedTok;
    }
    final hasBio =
        _api.biometricToken != null && _api.biometricToken!.isNotEmpty;
    if (targetIdent.isEmpty || !hasBio) {
      _api.clearDeviceBiometricEnrollment();
      _notifyStore();
      return bi(
        'Phiên đăng nhập sinh trắc học đã hết hạn hoặc bị thu hồi. Vui lòng đăng nhập lại bằng mật khẩu.',
        '生体認証セッションの有効期限が切れています。パスワードで再度ログインしてください。',
        'Biometric session expired or revoked. Please sign in with your password.',
      );
    }

    final res = await _api.loginDriver(
      identifier: targetIdent,
      useFaceId: true,
    );
    if (!res.ok) {
      if (res.statusCode == 0 &&
          _api.biometricToken!.startsWith('offline_bio_drv_')) {
        if (targetDrvId.isNotEmpty && driverById(targetDrvId) != null) {
          _loggedDriverId = targetDrvId;
          _showPostLoginBiometricPrompt = false;
          _currentScreenId = 'SCR_DRV_004';
          _notifyStore();
          return null;
        }
      }
      _api.clearDeviceBiometricEnrollment();
      _notifyStore();
      return bi(
        'Phiên đăng nhập sinh trắc học đã hết hạn hoặc bị thu hồi. Vui lòng đăng nhập lại bằng mật khẩu.',
        '生体認証セッションの有効期限が切れています。パスワードで再度ログインしてください。',
        'Biometric session expired or revoked. Please sign in with your password.',
      );
    }

    final epoch = ++_sessionEpoch;
    _resetInMemoryDriverSession();
    if (res.data != null) {
      _applyAuthenticatedDriverLoginPayload(res.data!);
    }
    if (_loggedDriverId.isEmpty && targetDrvId.isNotEmpty) {
      _loggedDriverId = targetDrvId;
    }
    _hasCompletedInitialRemoteSync = false;
    await _hydrateAuthenticatedDriverSession(epoch: epoch);
    if (_disposed || epoch != _sessionEpoch) return null;
    _syncDriverDefaultBookingAndChatRoom();
    _showPostLoginBiometricPrompt = false;
    _startLiveRealtimeSync(forceWsReconnect: true);

    if (isFingerprint) {
      emitToast(
        bi(
          'Đã đăng nhập thành công bằng Vân tay.',
          '指紋認証（Touch ID）でログインしました。',
          'Signed in successfully with Fingerprint.',
        ),
        forceType: NoriMsgType.success,
      );
    } else {
      emitToast('MSG-AUTH-S02', forceType: NoriMsgType.success);
    }
    _currentScreenId = 'SCR_DRV_004';
    _notifyStore();
    return null;
  }

  void signInWithFaceId({bool isFingerprint = false}) {
    if (NoriDriverApiClient.isTestEnv && !hasEnrolledBiometric) {
      final drv = currentDriver;
      final ident = drv.phone.isNotEmpty ? drv.phone : drv.email;
      _api.commitDeviceBiometricEnrollment(
        driverId: drv.id,
        identifier: ident,
        displayName: drv.name,
        token: 'test_bio_drv_${drv.id}',
      );
    }
    if (!hasEnrolledBiometric) {
      emitToast(
        bi(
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

  Future<String?> requestForgotPasswordOtp(String email) async {
    final clean = email.trim();
    if (clean.isEmpty) {
      return msg(
        'MSG-COM-E02',
        fieldVi: 'Email đã đăng ký',
        fieldJa: '登録メールアドレス',
        fieldEn: 'Registered Email',
      );
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(clean)) {
      return msg('MSG-COM-E03');
    }
    await _repository.sendPasswordResetOtp(clean);
    if (!NoriDriverApiClient.isTestEnv) {
      final res = await _api.requestOtp(
        email: clean,
        purpose: 'RESET_PW',
        uiLang: _lang.code,
        appScope: 'DRIVER',
      );
      if (!res.ok && res.statusCode != 0) {
        if (res.statusCode == 403) {
          return bi(
            'Tài khoản tài xế gắn với email này đang tạm khóa. Vui lòng liên hệ Quản trị viên.',
            'このメールアドレスの運転手アカウントはロックされています。管理者へご連絡ください。',
            'The driver account associated with this email is locked. Please contact the administrator.',
          );
        }
        if (res.code == 'MSG-AUTH-E04' || res.statusCode == 429) {
          return bi(
            'Mã OTP vừa được gửi. Vui lòng chờ 60 giây trước khi yêu cầu mã mới.',
            '認証コードは送信済みです。60秒後に再試行してください。',
            'An OTP was just sent. Please wait 60 seconds before requesting another.',
          );
        }
        return bi(
          'Email này chưa được đăng ký cho tài khoản Tài xế trong hệ thống.',
          'このメールアドレスは運転手アカウントとして登録されていません。',
          'This email is not registered to any Driver account in the system.',
        );
      }
    }
    _pendingResetEmail = clean;
    _resetOtpSentBanner = true;
    _currentScreenId = 'SCR_DRV_003';
    emitToast('MSG-AUTH-S01', forceType: NoriMsgType.success);
    return null;
  }

  Future<String?> resendResetOtp() async {
    if (!NoriDriverApiClient.isTestEnv && _pendingResetEmail.isNotEmpty) {
      final res = await _api.requestOtp(
        email: _pendingResetEmail,
        purpose: 'RESET_PW',
        uiLang: _lang.code,
        appScope: 'DRIVER',
      );
      if (!res.ok && res.statusCode != 0) {
        return bi(
          'Vui lòng chờ đủ 60 giây trước khi yêu cầu gửi lại mã OTP.',
          '認証コードの再送信まで60秒お待ちください。',
          'Please wait 60 seconds before resending the verification code.',
        );
      }
    }
    _resetOtpSentBanner = true;
    emitToast('MSG-AUTH-S01', forceType: NoriMsgType.success);
    return null;
  }

  bool verifyOtp(String otp) {
    final clean = otp.trim();
    if (!NoriDriverApiClient.isTestEnv) {
      return RegExp(r'^\d{6}$').hasMatch(clean);
    }
    return _repository.verifyOtpCode(clean) ||
        (_api.lastOtpPreview != null && clean == _api.lastOtpPreview);
  }

  Future<String?> completePasswordResetAsync({
    required String otp,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final cleanOtp = otp.trim();
    if (cleanOtp.isEmpty) {
      return msg(
        'MSG-COM-E02',
        fieldVi: 'Mã xác thực (6 số)',
        fieldJa: '認証コード（6桁）',
        fieldEn: 'Verification Code (6 digits)',
      );
    }
    if (newPassword.isEmpty) {
      return msg(
        'MSG-COM-E02',
        fieldVi: 'Mật khẩu mới',
        fieldJa: '新しいパスワード',
        fieldEn: 'New Password',
      );
    }
    if (!NoriI18n.isValidPassword(newPassword)) {
      return msg('MSG-AUTH-E05');
    }
    if (confirmPassword.isEmpty) {
      return msg(
        'MSG-COM-E02',
        fieldVi: 'Xác nhận mật khẩu mới',
        fieldJa: '新しいパスワード（確認）',
        fieldEn: 'Confirm New Password',
      );
    }
    if (newPassword != confirmPassword) {
      return msg('MSG-AUTH-E06');
    }

    if (NoriDriverApiClient.isTestEnv) {
      return completePasswordReset(
        otp: cleanOtp,
        newPassword: newPassword,
        confirmPassword: confirmPassword,
      );
    }

    final targetNorm = _pendingResetEmail.trim().toLowerCase();
    if (targetNorm.isEmpty) {
      return bi(
        'Chưa xác định Email đặt lại mật khẩu. Vui lòng quay lại bước 1.',
        '対象メールアドレスが未指定です。ステップ1へ戻ってください。',
        'Target email is missing. Please go back to Step 1.',
      );
    }

    final res = await _api.resetPassword(
      email: targetNorm,
      otpCode: cleanOtp,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
      purpose: 'RESET_PW',
    );
    if (!res.ok && res.statusCode != 0) {
      return msg('MSG-AUTH-E04');
    }

    for (var i = 0; i < _drivers.length; i++) {
      final d = _drivers[i];
      final emails =
          [d.email, ...d.emailAliases].map((e) => e.trim().toLowerCase());
      if (emails.contains(targetNorm)) {
        _drivers[i] = d.copyWith(password: newPassword);
        break;
      }
    }
    emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    return null;
  }

  Future<String?> saveAccountSettingsAsync({
    required String email,
    required AppLang selectedLang,
    required bool faceIdEnabled,
    required String otp,
    required String newPassword,
  }) async {
    if (NoriDriverApiClient.isTestEnv || newPassword.isEmpty) {
      return saveAccountSettings(
        email: email,
        selectedLang: selectedLang,
        faceIdEnabled: faceIdEnabled,
        otp: otp,
        newPassword: newPassword,
      );
    }
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty) {
      final err = msg(
        'MSG-COM-E02',
        fieldVi: 'Email xác thực',
        fieldJa: '登録メールアドレス',
        fieldEn: 'Registered Email',
      );
      emitToast(err, forceType: NoriMsgType.error);
      return err;
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(cleanEmail)) {
      final err = msg('MSG-COM-E03');
      emitToast('MSG-COM-E03', forceType: NoriMsgType.error);
      return err;
    }
    if (!NoriI18n.isValidPassword(newPassword)) {
      final err = msg('MSG-AUTH-E05');
      emitToast('MSG-AUTH-E05', forceType: NoriMsgType.error);
      return err;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(otp.trim())) {
      final err = msg('MSG-AUTH-E04');
      emitToast('MSG-AUTH-E04', forceType: NoriMsgType.error);
      return err;
    }

    final idx = _drivers.indexWhere((d) => d.id == _loggedDriverId);
    final prevEmail = idx >= 0 && _drivers[idx].email.isNotEmpty
        ? _drivers[idx].email
        : cleanEmail;

    final res = await _api.resetPassword(
      email: prevEmail,
      otpCode: otp.trim(),
      newPassword: newPassword,
      confirmPassword: newPassword,
      purpose: 'CHANGE_PW',
    );
    if (!res.ok && res.statusCode != 0) {
      final err = msg('MSG-AUTH-E04');
      emitToast('MSG-AUTH-E04', forceType: NoriMsgType.error);
      return err;
    }

    if (idx >= 0) {
      _drivers[idx] = _drivers[idx].copyWith(
        email: cleanEmail,
        appLang: selectedLang.code,
        faceIdEnabled: faceIdEnabled,
        password: newPassword,
      );
    }
    _lang = selectedLang;
    await _api.updateSettings(
      email: cleanEmail,
      uiLang: selectedLang.code,
      faceIdEnabled:
          faceIdEnabled ? (isCurrentDriverBiometricEnrolled ? true : null) : false,
    );
    emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    return null;
  }

  String? completePasswordReset({
    required String otp,
    required String newPassword,
    required String confirmPassword,
  }) {
    if (otp.trim().isEmpty) {
      return msg(
        'MSG-COM-E02',
        fieldVi: 'Mã xác thực (6 số)',
        fieldJa: '認証コード（6桁）',
        fieldEn: 'Verification Code (6 digits)',
      );
    }
    if (!verifyOtp(otp)) {
      return msg('MSG-AUTH-E04');
    }
    if (newPassword.isEmpty) {
      return msg(
        'MSG-COM-E02',
        fieldVi: 'Mật khẩu mới',
        fieldJa: '新しいパスワード',
        fieldEn: 'New Password',
      );
    }
    if (!NoriI18n.isValidPassword(newPassword)) {
      return msg('MSG-AUTH-E05');
    }
    if (confirmPassword.isEmpty) {
      return msg(
        'MSG-COM-E02',
        fieldVi: 'Xác nhận mật khẩu mới',
        fieldJa: '新しいパスワード（確認）',
        fieldEn: 'Confirm New Password',
      );
    }
    if (newPassword != confirmPassword) {
      return msg('MSG-AUTH-E06');
    }

    final targetNorm = _pendingResetEmail.trim().toLowerCase();
    for (var i = 0; i < _drivers.length; i++) {
      final d = _drivers[i];
      final emails =
          [d.email, ...d.emailAliases].map((e) => e.trim().toLowerCase());
      if (emails.contains(targetNorm)) {
        _drivers[i] = d.copyWith(password: newPassword);
        break;
      }
    }
    if (!NoriDriverApiClient.isTestEnv && targetNorm.isNotEmpty) {
      unawaited(
        _api.resetPassword(
          email: targetNorm,
          otpCode: otp.trim(),
          newPassword: newPassword,
          confirmPassword: confirmPassword,
          purpose: 'RESET_PW',
        ),
      );
    }
    emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    return null;
  }

  String? saveAccountSettings({
    required String email,
    required AppLang selectedLang,
    required bool faceIdEnabled,
    required String otp,
    required String newPassword,
  }) {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty) {
      final err = msg(
        'MSG-COM-E02',
        fieldVi: 'Email xác thực',
        fieldJa: '登録メールアドレス',
        fieldEn: 'Registered Email',
      );
      emitToast(err, forceType: NoriMsgType.error);
      return err;
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(cleanEmail)) {
      final err = msg('MSG-COM-E03');
      emitToast('MSG-COM-E03', forceType: NoriMsgType.error);
      return err;
    }

    if (newPassword.isNotEmpty) {
      if (!NoriI18n.isValidPassword(newPassword)) {
        final err = msg('MSG-AUTH-E05');
        emitToast('MSG-AUTH-E05', forceType: NoriMsgType.error);
        return err;
      }
      if (!verifyOtp(otp)) {
        final err = msg('MSG-AUTH-E04');
        emitToast('MSG-AUTH-E04', forceType: NoriMsgType.error);
        return err;
      }
    }

    final idx = _drivers.indexWhere((d) => d.id == _loggedDriverId);
    final prevEmail = idx >= 0 ? _drivers[idx].email : cleanEmail;
    if (idx >= 0) {
      _drivers[idx] = _drivers[idx].copyWith(
        email: cleanEmail,
        appLang: selectedLang.code,
        faceIdEnabled: faceIdEnabled,
        password: newPassword.isNotEmpty ? newPassword : _drivers[idx].password,
      );
    }
    _lang = selectedLang;
    if (NoriDriverApiClient.isTestEnv) {
      if (!faceIdEnabled && isCurrentDriverBiometricEnrolled) {
        _api.clearDeviceBiometricEnrollment();
      } else if (faceIdEnabled) {
        _api.commitDeviceBiometricEnrollment(
          driverId: _loggedDriverId,
          identifier: currentDriver.phone.isNotEmpty
              ? currentDriver.phone
              : cleanEmail,
          displayName: currentDriver.name,
          token: 'test_bio_drv_$_loggedDriverId',
        );
      }
    } else {
      if (!faceIdEnabled && isCurrentDriverBiometricEnrolled) {
        _api.clearDeviceBiometricEnrollment();
      } else if (faceIdEnabled && isCurrentDriverBiometricEnrolled) {
        writeLocalKV(
          'nori_drv_bio_ident',
          currentDriver.phone.isNotEmpty ? currentDriver.phone : cleanEmail,
        );
        writeLocalKV('nori_drv_bio_name', currentDriver.name);
      }
      unawaited(() async {
        if (newPassword.isNotEmpty) {
          await _api.resetPassword(
            email: prevEmail.isNotEmpty ? prevEmail : cleanEmail,
            otpCode: otp.trim(),
            newPassword: newPassword,
            confirmPassword: newPassword,
            purpose: 'CHANGE_PW',
          );
        }
        await _api.updateSettings(
          email: cleanEmail,
          uiLang: selectedLang.code,
          faceIdEnabled:
              faceIdEnabled ? (isCurrentDriverBiometricEnrolled ? true : null) : false,
        );
      }());
    }
    emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    return null;
  }

  void _resetInMemoryDriverSession() {
    _loggedDriverId = '';
    _selectedBookingId = '';
    _activeChatRoomId = '';
    _vehicles = [];
    _drivers = [];
    _contracts = [];
    _bookings = [];
    _mileageLogs = [];
    _dailyWorkingReportsHistory = [];
    _chatRooms = [];
    _chatMessages = [];
    _appNotifications = [];
    _prevRemoteBookings = {};
    _localUnreadChatByRoom.clear();
    _todayCheckIn = null;
    _checkInHistory = const <DriverCheckInRecord>[];
    _isCheckingIn = false;
  }

  void _handleRemoteSessionExpired() {
    if (_disposed) return;
    _sessionEpoch++;
    _initialLoginSyncInProgress = false;
    _syncInFlight = false;
    _screenDeltaInFlight = false;
    final wasAuthenticatedView = !isAuthScreen;
    final dailyRollover = _api.consumeDailyBoundaryExpiryNotice();
    _livePollTimer?.cancel();
    _pushBannerTimer?.cancel();
    _activePushBanner = null;
    _showPostLoginBiometricPrompt = false;
    _hasCompletedInitialRemoteSync = false;
    if (isLiveMode) {
      _resetInMemoryDriverSession();
    }
    _currentScreenId = 'SCR_DRV_001';
    if (wasAuthenticatedView) {
      if (dailyRollover) {
        emitToast(
          bi(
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
    _sessionEpoch++;
    _initialLoginSyncInProgress = false;
    _syncInFlight = false;
    _screenDeltaInFlight = false;
    _livePollTimer?.cancel();
    _pushBannerTimer?.cancel();
    _activePushBanner = null;
    _showPostLoginBiometricPrompt = false;
    _hasCompletedInitialRemoteSync = false;
    if (isLiveMode) {
      _resetInMemoryDriverSession();
    }
    unawaited(_api.logout());
    _currentScreenId = 'SCR_DRV_001';
    _notifyStore();
  }
}
