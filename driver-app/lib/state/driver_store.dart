import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../models/nori_models.dart';
import '../repositories/driver_repository.dart';
import '../services/nori_driver_api_client.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';

class DriverToastEvent {
  const DriverToastEvent({
    required this.message,
    required this.type,
    required this.timestamp,
  });

  final String message;
  final NoriMsgType type;
  final DateTime timestamp;
}

class DriverStore extends ChangeNotifier {
  DriverStore({
    DriverRepository? repository,
    NoriDriverApiClient? apiClient,
    this.forceLiveMode,
  })  : _repository = repository ?? MockDriverRepository(),
        _api = apiClient ?? NoriDriverApiClient() {
    _api.onSessionExpired = _handleRemoteSessionExpired;
    _api.onTokenRefreshed = NoriRouteMapEngine.setGatewayAuthToken;
    NoriRouteMapEngine.setGatewayAuthToken(_api.authToken);
    _loadPersistedTtsSettings();
    if (!isLiveMode) {
      if (_api.httpTransportOverride == null) {
        _api.clearDeviceBiometricEnrollment();
      }
      _applySnapshot(_repository.loadInitialSnapshot());
    } else {
      _loggedDriverId = readLocalKV('nori_drv_driver_id') ?? '';
      _selectedBookingId = '';
      _activeChatRoomId = '';
      _pendingResetEmail = '';
      unawaited(
        NoriRouteMapEngine.syncMapModeFromBackend(
          baseUrlOverride: _api.activeBaseUrl,
        ),
      );
      unawaited(initRemoteSync());
    }
  }

  final DriverRepository _repository;
  final NoriDriverApiClient _api;
  final bool? forceLiveMode;
  bool _disposed = false;

  bool get isLiveMode => forceLiveMode ?? !NoriDriverApiClient.isTestEnv;

  AppLang _lang = AppLang.vi;
  String _currentScreenId = 'SCR_DRV_001';
  String _previousMainScreenId = 'SCR_DRV_004';
  String _loggedDriverId = 'D01';
  String _selectedBookingId = 'BK-101';
  String _activeChatRoomId = 'ROOM-TRIP-101';
  String _pendingResetEmail = 'hung.driver@nori-car.vn';
  bool _resetOtpSentBanner = false;

  List<Vehicle> _vehicles = [];
  List<Driver> _drivers = [];
  List<CustomerContract> _contracts = [];
  List<Booking> _bookings = [];
  List<MileageLog> _mileageLogs = [];
  List<Map<String, dynamic>> _dailyWorkingReportsHistory = [];
  List<ChatRoom> _chatRooms = [];
  List<ChatMessage> _chatMessages = [];
  List<AppNotificationItem> _appNotifications = [];

  DriverToastEvent? _latestToast;
  AppNotificationItem? _activePushBanner;
  Timer? _pushBannerTimer;
  Timer? _livePollTimer;
  bool _syncInFlight = false;
  bool _hasCompletedInitialRemoteSync = false;
  bool _initialLoginSyncInProgress = false;
  int _sessionEpoch = 0;
  Map<String, Booking> _prevRemoteBookings = <String, Booking>{};
  final Set<String> _alertedNotifKeys = <String>{};
  final Set<String> _locallyReadNotifIds = <String>{};
  final Set<String> _seenChatMsgIds = <String>{};
  final Map<String, int> _localUnreadChatByRoom = <String, int>{};
  bool _showPostLoginBiometricPrompt = false;
  final Set<String> _dismissedBioPromptDriverIds = <String>{};
  String? _pendingFocusBookingId;

  static bool _isBookingActiveOnDate(Booking b, String iso) {
    final effEnd = b.endDate.isNotEmpty ? b.endDate : b.date;
    return b.date.compareTo(iso) <= 0 && effEnd.compareTo(iso) >= 0;
  }

  bool get isAuthScreen => const {
        'SCR_DRV_001',
        'SCR_DRV_002',
        'SCR_DRV_003',
      }.contains(_currentScreenId);

  AppLang get lang => _lang;
  String get currentScreenId => _currentScreenId;
  String get previousMainScreenId => _previousMainScreenId;
  String get loggedDriverId => _loggedDriverId;
  String get selectedBookingId => _selectedBookingId;
  String get activeChatRoomId => _activeChatRoomId;
  String get pendingResetEmail => _pendingResetEmail;
  bool get resetOtpSentBanner => _resetOtpSentBanner;
  DriverToastEvent? get latestToast => _latestToast;
  List<AppNotificationItem> get appNotifications =>
      List.unmodifiable(_appNotifications);
  int get unreadNotificationsCount =>
      _appNotifications.where((n) => !n.isRead).length;
  AppNotificationItem? get activePushBanner => _activePushBanner;
  int get unreadChatMessagesCount =>
      _localUnreadChatByRoom.values.fold<int>(0, (sum, c) => sum + c);
  bool _soundEnabled = true;
  bool get soundEnabled => _soundEnabled;

  // --- Senior / Elder-Friendly Large Menu & Button UI Mode ---
  bool _seniorUiMode = false;
  bool get seniorUiMode => _seniorUiMode;

  // --- Daily Shift Check-In State ---
  DriverCheckInRecord? _todayCheckIn;
  List<DriverCheckInRecord> _checkInHistory = const <DriverCheckInRecord>[];
  bool _isCheckingIn = false;

  DriverCheckInRecord? get todayCheckIn => _todayCheckIn;
  List<DriverCheckInRecord> get checkInHistory =>
      List.unmodifiable(_checkInHistory);
  bool get isCheckingIn => _isCheckingIn;
  bool get hasCheckedInToday =>
      _todayCheckIn != null && _todayCheckIn!.checkinDate == NoriI18n.todayIso;

  // --- In-Car & Chat Voice Readout (TTS) Settings & Playback State ---
  bool _ttsEnabled = true;
  String _ttsVoiceMode = 'auto'; // auto | ui | vi | ja | en
  double _ttsSpeechRate = 1.0; // 0.85 | 1.0 | 1.15
  bool _ttsAutoSpeakQuickSelect = false;
  bool _ttsAutoReadIncoming = false;

  bool _isTtsSpeaking = false;
  bool _isTtsTranslating = false;
  String _activeTtsSourceKey = '';
  String _activeTtsPreviewText = '';
  String _activeTtsLangCode = 'ja';
  int _ttsRequestSeq = 0;

  bool get ttsEnabled => _ttsEnabled;
  String get ttsVoiceMode => _ttsVoiceMode;
  double get ttsSpeechRate => _ttsSpeechRate;
  bool get ttsAutoSpeakQuickSelect => _ttsAutoSpeakQuickSelect;
  bool get ttsAutoReadIncoming => _ttsAutoReadIncoming;
  bool get isTtsSpeaking => _isTtsSpeaking;
  bool get isTtsTranslating => _isTtsTranslating;
  String get activeTtsSourceKey => _activeTtsSourceKey;
  String get activeTtsPreviewText => _activeTtsPreviewText;
  String get activeTtsLangCode => _activeTtsLangCode;

  void _loadPersistedTtsSettings() {
    if (NoriDriverApiClient.isTestEnv) return;
    _seniorUiMode = readLocalKV('nori_drv_senior_ui') == '1';
    final en = readLocalKV('nori_drv_tts_enabled');
    if (en != null) _ttsEnabled = en != '0';
    final mode = readLocalKV('nori_drv_tts_voice_mode');
    if (mode != null &&
        const {'auto', 'ui', 'vi', 'ja', 'en'}.contains(mode)) {
      _ttsVoiceMode = mode;
    }
    final rateRaw = double.tryParse(readLocalKV('nori_drv_tts_rate') ?? '');
    if (rateRaw != null && rateRaw >= 0.7 && rateRaw <= 1.35) {
      _ttsSpeechRate = rateRaw;
    }
    _ttsAutoSpeakQuickSelect = readLocalKV('nori_drv_tts_auto_select') == '1';
    _ttsAutoReadIncoming = readLocalKV('nori_drv_tts_auto_incoming') == '1';
  }

  void setTtsEnabled(bool value) {
    if (_ttsEnabled == value) return;
    _ttsEnabled = value;
    if (!value) {
      stopSpeakingChat(notify: false);
    }
    writeLocalKV('nori_drv_tts_enabled', value ? '1' : '0');
    notifyListeners();
  }

  void setTtsVoiceMode(String mode) {
    if (!const {'auto', 'ui', 'vi', 'ja', 'en'}.contains(mode)) return;
    if (_ttsVoiceMode == mode) return;
    _ttsVoiceMode = mode;
    writeLocalKV('nori_drv_tts_voice_mode', mode);
    notifyListeners();
  }

  void setTtsSpeechRate(double rate) {
    final clamped = rate.clamp(0.75, 1.25).toDouble();
    if ((_ttsSpeechRate - clamped).abs() < 0.01) return;
    _ttsSpeechRate = clamped;
    writeLocalKV('nori_drv_tts_rate', clamped.toStringAsFixed(2));
    notifyListeners();
  }

  void setTtsAutoSpeakQuickSelect(bool value) {
    if (_ttsAutoSpeakQuickSelect == value) return;
    _ttsAutoSpeakQuickSelect = value;
    writeLocalKV('nori_drv_tts_auto_select', value ? '1' : '0');
    notifyListeners();
  }

  void setTtsAutoReadIncoming(bool value) {
    if (_ttsAutoReadIncoming == value) return;
    _ttsAutoReadIncoming = value;
    writeLocalKV('nori_drv_tts_auto_incoming', value ? '1' : '0');
    notifyListeners();
  }

  void setSeniorUiMode(bool value) {
    if (_seniorUiMode == value) return;
    _seniorUiMode = value;
    writeLocalKV('nori_drv_senior_ui', value ? '1' : '0');
    if (isLiveMode && _api.hasSessionCredentials) {
      unawaited(_api.updateSettings(seniorUiMode: value));
    }
    emitToast(
      value
          ? bi(
              '👓 Đã bật Chế độ Người lớn tuổi: Menu & nút bấm to dễ thao tác.',
              '👓 シニア向け大文字・大ボタンモードを有効にしました。',
              '👓 Senior-Friendly Large Menu & Button Mode enabled.',
            )
          : bi(
              'Đã chuyển về giao diện kích thước tiêu chuẩn.',
              '標準サイズUIに戻しました。',
              'Switched back to standard UI size.',
            ),
      forceType: NoriMsgType.success,
    );
  }

  Future<void> loadDriverCheckIns() async {
    if (!isLiveMode || _disposed || !_api.hasSessionCredentials) return;
    final epoch = _sessionEpoch;
    final res = await _api.fetchDriverCheckInsRemote(limit: 20);
    if (_disposed || epoch != _sessionEpoch || res == null) return;
    _todayCheckIn = res.todayCheckIn;
    _checkInHistory = res.history;
    notifyListeners();
  }

  Future<DriverCheckInRecord?> performDailyCheckIn({String note = ''}) async {
    if (_isCheckingIn || _disposed) return null;
    _isCheckingIn = true;
    notifyListeners();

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
        notifyListeners();
      }
    }
  }

  /// Resolves the target spoken language for composer / quick-select speech
  /// on Driver App: in `auto` mode, detects the passenger's language from
  /// live chat history, booking `reqLang` (synced with customer `ui_lang`),
  /// or passenger/company profile (`ja` / `en` / `vi`) so a VI or EN phrase
  /// selected by the driver is automatically spoken in Japanese for a Japanese
  /// guest (and vice versa across all VI ⇄ JA ⇄ EN pairs).
  String resolveComposerTtsLang({
    required String roomId,
    required bool isAdminRoom,
    Booking? booking,
    String passengerHint = '',
  }) {
    switch (_ttsVoiceMode) {
      case 'vi':
        return 'vi';
      case 'ja':
        return 'ja';
      case 'en':
        return 'en';
      case 'ui':
        return _lang.code;
      default:
        if (isAdminRoom) {
          if (roomId.isNotEmpty) {
            final msgs = messagesForRoom(roomId);
            for (var i = msgs.length - 1; i >= 0; i--) {
              if (msgs[i].sender == 'admin') {
                final al = msgs[i].effectiveOrigLang.toLowerCase();
                if (al == 'vi' || al == 'ja' || al == 'en') return al;
                break;
              }
            }
          }
          return 'vi';
        }
        if (roomId.isNotEmpty) {
          final msgs = messagesForRoom(roomId);
          for (var i = msgs.length - 1; i >= 0; i--) {
            if (msgs[i].sender == 'cus') {
              final cl = msgs[i].effectiveOrigLang.toLowerCase();
              if (cl == 'ja' || cl == 'en' || cl == 'vi') return cl;
              break;
            }
          }
        }
        final reqL = (booking?.reqLang ?? '').trim().toLowerCase();
        if (reqL == 'ja' || reqL == 'en') {
          return reqL;
        }
        String companyHint = '';
        if (booking != null && booking.cusId.isNotEmpty) {
          for (final c in _contracts) {
            if (c.id == booking.cusId) {
              companyHint = c.name;
              break;
            }
          }
        }
        final combinedHint =
            '${booking?.passenger ?? ''} $passengerHint $companyHint'.trim();
        if (RegExp(r'[\u3040-\u30ff\u3400-\u9fff]').hasMatch(combinedHint) ||
            RegExp(
              r'\b(tanaka|takahashi|sato|suzuki|yamamoto|watanabe|ito|nakamura|kobayashi|kato|yoshida|yamada|sasaki|yamaguchi|matsumoto|inoue|kimura|hayashi|shimizu|sakura|nihon|nippon|honda|toyota|canon|panasonic|mitsubishi|sumitomo|fujitsu)\b|\.co\.jp',
              caseSensitive: false,
            ).hasMatch(combinedHint)) {
          return 'ja';
        }
        final hasViDiacritics = RegExp(
          r'[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]',
          caseSensitive: false,
        ).hasMatch(booking?.passenger ?? passengerHint);
        final hasViSurname = RegExp(
          r'\b(nguyen|tran|le|pham|hoang|huynh|phan|vu|vo|dang|bui|do|ho|ngo|duong|ly|dao|dinh|trinh|doan|truong)\b',
          caseSensitive: false,
        ).hasMatch(booking?.passenger ?? passengerHint);
        if (!hasViDiacritics &&
            !hasViSurname &&
            RegExp(
              r'\b(mr\.?|ms\.?|mrs\.?|john|david|michael|robert|james|william|richard|smith|brown|wilson|taylor|arino)\b',
              caseSensitive: false,
            ).hasMatch(combinedHint)) {
          return 'en';
        }
        if (hasViDiacritics || hasViSurname || reqL == 'vi') {
          return 'vi';
        }
        return _lang == AppLang.ja ? 'vi' : 'ja';
    }
  }

  void stopSpeakingChat({bool notify = true}) {
    _ttsRequestSeq++;
    stopTtsPhrase();
    final changed = _isTtsSpeaking ||
        _isTtsTranslating ||
        _activeTtsPreviewText.isNotEmpty;
    _isTtsSpeaking = false;
    _isTtsTranslating = false;
    _activeTtsSourceKey = '';
    _activeTtsPreviewText = '';
    if (notify && changed && !_disposed) {
      notifyListeners();
    }
  }

  Future<void> speakChatPhrase({
    required String rawText,
    required String targetLang,
    String sourceKey = 'composer',
    Map<String, String>? exactTrilingual,
  }) async {
    final trimmed = sanitizeTextForTts(rawText);
    if (trimmed.isEmpty) return;

    if ((_isTtsSpeaking || _isTtsTranslating) &&
        _activeTtsSourceKey == sourceKey) {
      stopSpeakingChat();
      return;
    }

    stopSpeakingChat(notify: false);
    final reqId = ++_ttsRequestSeq;
    final normTarget = targetLang.toLowerCase().startsWith('ja')
        ? 'ja'
        : (targetLang.toLowerCase().startsWith('en') ? 'en' : 'vi');

    String spokenText = trimmed;
    final exactHit = exactTrilingual?[normTarget]?.trim();
    if (exactHit != null && exactHit.isNotEmpty) {
      spokenText = sanitizeTextForTts(exactHit);
    } else {
      final detected = NoriI18n.detectSourceLang(
        trimmed,
        fallbackLang: _lang.code,
      );
      if (detected != normTarget) {
        _isTtsTranslating = true;
        _activeTtsSourceKey = sourceKey;
        _activeTtsLangCode = normTarget;
        _activeTtsPreviewText = trimmed;
        notifyListeners();

        final remote = await NoriI18n.translateMessageRemote(
          trimmed,
          fallbackLang: _lang.code,
        );
        if (_disposed || reqId != _ttsRequestSeq) return;
        final payload = remote ??
            NoriI18n.translateMessage(
              trimmed,
              fallbackLang: _lang.code,
            );
        final candidate = normTarget == 'ja'
            ? payload.ja
            : (normTarget == 'en' ? payload.en : payload.vi);
        if (candidate.trim().isNotEmpty) {
          spokenText = sanitizeTextForTts(candidate);
        }
      }
    }

    if (_disposed || reqId != _ttsRequestSeq || spokenText.isEmpty) return;
    _isTtsTranslating = false;
    _isTtsSpeaking = true;
    _activeTtsSourceKey = sourceKey;
    _activeTtsLangCode = normTarget;
    _activeTtsPreviewText = spokenText;
    notifyListeners();

    await speakTtsPhrase(
      text: spokenText,
      langCode: normTarget,
      rate: _ttsSpeechRate,
    );

    if (_disposed || reqId != _ttsRequestSeq) return;
    _isTtsSpeaking = false;
    _activeTtsSourceKey = '';
    if (NoriDriverApiClient.isTestEnv) {
      _activeTtsPreviewText = spokenText;
    }
    notifyListeners();
  }

  void toggleAlertSound() {
    _soundEnabled = !_soundEnabled;
    if (_soundEnabled && !NoriDriverApiClient.isTestEnv) {
      playAlertSound(isChat: true);
    }
    notifyListeners();
  }

  String _currentVnHhMm() {
    final vn = DateTime.now().toUtc().add(const Duration(hours: 7));
    return '${vn.hour.toString().padLeft(2, '0')}:${vn.minute.toString().padLeft(2, '0')}';
  }
  bool get apiOnline => _api.isOnline;
  NoriDriverApiClient get apiClient => _api;
  bool get hasCompletedInitialRemoteSync => _hasCompletedInitialRemoteSync;
  bool get isInitialSyncLoading =>
      _initialLoginSyncInProgress && !_hasCompletedInitialRemoteSync;

  @override
  void dispose() {
    _disposed = true;
    stopTtsPhrase();
    _livePollTimer?.cancel();
    _pushBannerTimer?.cancel();
    _api.dispose();
    super.dispose();
  }

  void dismissPushBanner() {
    _pushBannerTimer?.cancel();
    if (_activePushBanner != null) {
      _activePushBanner = null;
      notifyListeners();
    }
  }

  void markNotificationRead(String id) {
    _locallyReadNotifIds.add(id);
    final nowHhMm = _currentVnHhMm();
    var changed = false;
    _appNotifications = _appNotifications.map((n) {
      if (n.id == id && !n.isRead) {
        changed = true;
        return n.copyWith(
          isRead: true,
          readTimeVn: n.readTimeVn ?? nowHhMm,
        );
      }
      return n;
    }).toList();
    if (!NoriDriverApiClient.isTestEnv && id.startsWith('AN-')) {
      unawaited(_api.markAppNotificationReadRemote(id));
    }
    if (changed) notifyListeners();
  }

  void markAllNotificationsRead() {
    final nowHhMm = _currentVnHhMm();
    var changed = false;
    _appNotifications = _appNotifications.map((n) {
      _locallyReadNotifIds.add(n.id);
      if (!n.isRead) {
        changed = true;
        return n.copyWith(
          isRead: true,
          readTimeVn: n.readTimeVn ?? nowHhMm,
        );
      }
      return n;
    }).toList();
    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(_api.markAllAppNotificationsReadRemote());
    }
    if (changed) notifyListeners();
  }

  void openNotificationBooking(AppNotificationItem item) {
    markNotificationRead(item.id);
    _pushBannerTimer?.cancel();
    _activePushBanner = null;
    if (item.kind == 'CHAT_MESSAGE') {
      final targetRoom = item.bookingNo; // stores roomId for CHAT_MESSAGE
      if (item.bookingId.isNotEmpty &&
          _bookings.any((b) => b.id == item.bookingId)) {
        _selectedBookingId = item.bookingId;
      }
      if (targetRoom.isNotEmpty) {
        _activeChatRoomId = targetRoom;
        markChatRoomRead(targetRoom);
      }
      if (!isAuthScreen) {
        _currentScreenId = 'SCR_DRV_006';
      }
      notifyListeners();
      return;
    }
    if (item.bookingId.isNotEmpty &&
        _bookings.any((b) => b.id == item.bookingId)) {
      _selectedBookingId = item.bookingId;
      _activeChatRoomId = resolveRoomIdForBooking(item.bookingId);
    }
    if (!isAuthScreen) {
      _currentScreenId = 'SCR_DRV_004';
    }
    notifyListeners();
    if (!NoriDriverApiClient.isTestEnv && !isAuthScreen) {
      unawaited(syncScreenFromRemote(screenId: _currentScreenId));
    }
  }

  void _triggerLiveBanner(
    AppNotificationItem item, {
    bool autoSelectBooking = true,
  }) {
    final dedupKey = '${item.kind}:${item.bookingId}:${item.id}';
    if (!_alertedNotifKeys.add(dedupKey)) return;

    final existingIdx = _appNotifications.indexWhere((n) => n.id == item.id);
    if (existingIdx >= 0) {
      _appNotifications[existingIdx] = item;
    } else {
      _appNotifications = <AppNotificationItem>[item, ..._appNotifications];
    }

    if (autoSelectBooking &&
        (item.kind == 'NEW_TRIP' || item.kind == 'SUB_ASSIGNED') &&
        item.bookingId.isNotEmpty) {
      if (_bookings.any((b) => b.id == item.bookingId)) {
        _selectedBookingId = item.bookingId;
        _activeChatRoomId = resolveRoomIdForBooking(item.bookingId);
      } else {
        _pendingFocusBookingId = item.bookingId;
      }
    }

    _activePushBanner = item;
    _pushBannerTimer?.cancel();
    if (!NoriDriverApiClient.isTestEnv) {
      if (_soundEnabled) {
        playAlertSound(isChat: item.kind == 'CHAT_MESSAGE');
      }
      final notifTitle = _lang == AppLang.ja
          ? item.titleJa
          : (_lang == AppLang.en ? item.titleEn : item.titleVi);
      final notifBody = _lang == AppLang.ja
          ? item.bodyJa
          : (_lang == AppLang.en ? item.bodyEn : item.bodyVi);
      showLocalNotification(
        id: item.id,
        title: notifTitle,
        body: notifBody,
        sound: _soundEnabled,
      );
      try {
        HapticFeedback.mediumImpact();
      } catch (_) {}
      _pushBannerTimer = Timer(const Duration(seconds: 7), () {
        if (!_disposed && _activePushBanner?.id == item.id) {
          _activePushBanner = null;
          notifyListeners();
        }
      });
    }
    notifyListeners();
  }

  static String _screenSyncCode(String screenId) {
    switch (screenId) {
      case 'SCR_DRV_004':
        return 'drv_home';
      case 'SCR_DRV_005':
        return 'drv_mileage';
      case 'SCR_DRV_006':
        return 'drv_chat';
      case 'SCR_DRV_007':
        return 'drv_settings';
      case 'SCR_DRV_008':
        return 'drv_home';
      default:
        return 'drv_home';
    }
  }

  void _handleIncomingWsGpsUpdated(Map<String, dynamic> payload) {
    if (_disposed) return;
    final vid = (payload['vehicle_id'] ?? '').toString();
    final lat = (payload['lat'] as num?)?.toDouble();
    final lng = (payload['lng'] as num?)?.toDouble();
    final spd = (payload['speed_kmh'] as num?)?.toDouble();
    if (vid.isEmpty || lat == null || lng == null) return;
    final idx = _vehicles.indexWhere((v) => v.id == vid);
    if (idx >= 0) {
      _vehicles[idx] = _vehicles[idx].copyWith(
        gpsLat: lat,
        gpsLng: lng,
        gpsSpeedKmh: spd,
      );
      notifyListeners();
    }
  }

  void onAppResumed() {
    if (NoriDriverApiClient.isTestEnv || _disposed || isAuthScreen) return;
    if (_api.enforceDailyReLoginBoundary(notify: true)) {
      return;
    }
    if (_api.hasSessionCredentials) {
      _startLiveRealtimeSync();
      unawaited(syncScreenFromRemote(screenId: _currentScreenId));
      unawaited(loadDriverCheckIns());
    }
  }

  Future<void> syncNotificationsFromRemote() async {
    if (!_api.useLiveTransport || _disposed) return;
    await syncScreenFromRemote(collection: 'appNotifications');
  }

  void _startLiveRealtimeSync({bool forceWsReconnect = false}) {
    if (NoriDriverApiClient.isTestEnv || _disposed || !_api.hasSessionCredentials) {
      return;
    }
    _api.connectRealtimeWs(
      () {
        unawaited(syncScreenFromRemote(screenId: _currentScreenId));
      },
      forceReconnect: forceWsReconnect,
      onStateSynced: (collection) {
        if (_disposed) return;
        if (collection == 'mapEngineSettings') {
          unawaited(
            NoriRouteMapEngine.syncMapModeFromBackend(
              force: true,
              baseUrlOverride: _api.activeBaseUrl,
            ),
          );
          return;
        }
        if (collection == 'checkins') {
          unawaited(loadDriverCheckIns());
          return;
        }
        if (collection == 'calendar_schedules') {
          unawaited(loadAssignedCustomerCalendar());
          return;
        }
        unawaited(
          syncScreenFromRemote(
            screenId: _currentScreenId,
            collection: collection,
          ),
        );
      },
      onGpsUpdated: _handleIncomingWsGpsUpdated,
      onAppNotification: (payload) {
        if (_disposed) return;
        final item = AppNotificationItem.fromJson(payload);
        _triggerLiveBanner(item, autoSelectBooking: true);
      },
      onChatMessage: _handleIncomingWsChatMessage,
      onChatRoomRead: _handleIncomingWsChatRoomRead,
    );
    _livePollTimer?.cancel();
    _livePollTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_disposed || isAuthScreen) return;
      if (_api.enforceDailyReLoginBoundary(notify: true)) return;
      if (_api.isWsConnected) return;
      if (_api.hasSessionCredentials) {
        unawaited(syncScreenFromRemote(screenId: _currentScreenId));
      }
    });
  }

  void _handleIncomingWsChatMessage(Map<String, dynamic> payload) {
    if (_disposed) return;
    final msg = ChatMessage.fromWsPayload(payload);
    if (msg.id.isEmpty || msg.roomId.isEmpty) return;

    final alreadyHad = _chatMessages.any((m) => m.id == msg.id);
    if (!alreadyHad) {
      if (msg.sender == 'drv') {
        final optIdx = _chatMessages.lastIndexWhere(
          (m) =>
              m.id.startsWith('OPT-CM-') &&
              m.roomId == msg.roomId &&
              m.sender == 'drv' &&
              m.originalText == msg.originalText,
        );
        if (optIdx >= 0) {
          _chatMessages[optIdx] = msg;
        } else {
          _chatMessages.add(msg);
        }
      } else {
        _chatMessages.add(msg);
      }
    }
    _seenChatMsgIds.add(msg.id);
    if (msg.sender != 'drv' && msg.needsLiveTranslationFor(_lang)) {
      ensureChatMessageTranslated(msg);
    }

    if (msg.sender != 'drv' && !alreadyHad) {
      final viewingRoom =
          _currentScreenId == 'SCR_DRV_006' ? _activeChatRoomId : '';
      if (viewingRoom == msg.roomId) {
        if (_soundEnabled && !NoriDriverApiClient.isTestEnv) {
          playAlertSound(isChat: true);
        }
        markChatRoomRead(msg.roomId, notify: false);
      } else {
        _localUnreadChatByRoom[msg.roomId] =
            (_localUnreadChatByRoom[msg.roomId] ?? 0) + 1;
        ChatRoom? hitRoom;
        for (final r in _chatRooms) {
          if (r.id == msg.roomId) {
            hitRoom = r;
            break;
          }
        }
        final whoVi = msg.sender == 'admin'
            ? 'Admin NORI'
            : (msg.senderName.isNotEmpty ? 'Khách ${msg.senderName}' : 'Khách hàng');
        final whoJa = msg.sender == 'admin'
            ? '管理者 NORI'
            : (msg.senderName.isNotEmpty ? '顧客 ${msg.senderName}' : '顧客');
        final whoEn = msg.sender == 'admin'
            ? 'NORI Admin'
            : (msg.senderName.isNotEmpty ? 'Customer ${msg.senderName}' : 'Customer');
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'CHAT-${msg.id}',
            kind: 'CHAT_MESSAGE',
            severity: 'INFO',
            bookingId: hitRoom?.bookingId ?? '',
            bookingNo: msg.roomId,
            titleVi: '💬 Tin nhắn mới từ $whoVi',
            titleJa: '💬 $whoJa からの新着メッセージ',
            titleEn: '💬 New message from $whoEn',
            bodyVi: msg.vi,
            bodyJa: msg.ja,
            bodyEn: msg.en,
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: false,
        );
      }
    }
    notifyListeners();
  }

  void _handleIncomingWsChatRoomRead(Map<String, dynamic> payload) {
    if (_disposed) return;
    final roomId = (payload['room_id'] ?? '').toString();
    final readerRole = (payload['reader_role'] ?? '').toString().toUpperCase();
    var readTime = (payload['read_time_vn'] ?? '').toString().trim();
    if (readTime.isEmpty) {
      readTime = _currentVnHhMm();
    }
    if (roomId.isEmpty || readerRole.isEmpty) return;

    var changed = false;
    _chatMessages = _chatMessages.map((m) {
      if (m.roomId != roomId) return m;
      if (readerRole == 'CUS' &&
          m.sender != 'cus' &&
          (m.readByCusTime == null || m.readByCusTime!.isEmpty)) {
        changed = true;
        return m.copyWith(readByCusTime: readTime);
      }
      if (readerRole == 'ADMIN' &&
          m.sender != 'admin' &&
          (m.readByAdminTime == null || m.readByAdminTime!.isEmpty)) {
        changed = true;
        return m.copyWith(readByAdminTime: readTime);
      }
      if (readerRole == 'DRV' &&
          m.sender != 'drv' &&
          (m.readByDrvTime == null || m.readByDrvTime!.isEmpty)) {
        changed = true;
        return m.copyWith(readByDrvTime: readTime);
      }
      return m;
    }).toList();

    if (changed) {
      notifyListeners();
    }
  }

  void _seedPrevBookingsBaseline() {
    _prevRemoteBookings = <String, Booking>{
      for (final b in _bookings)
        if (b.driverId == _loggedDriverId) b.id: b,
    };
    for (final n in _appNotifications) {
      _alertedNotifKeys.add('${n.kind}:${n.bookingId}:${n.id}');
    }
    for (final m in _chatMessages) {
      _seenChatMsgIds.add(m.id);
    }
    _localUnreadChatByRoom.clear();
    for (final r in _chatRooms) {
      if (r.unreadDrv > 0) {
        _localUnreadChatByRoom[r.id] = r.unreadDrv;
      }
    }
    _hasCompletedInitialRemoteSync = true;
  }

  static String _branchCodeFromId(String? rawBranchId) {
    final clean = (rawBranchId ?? '').trim().toUpperCase();
    return switch (clean) {
      'BR-01' => 'HN',
      'BR-02' => 'HP',
      'BR-03' => 'JS',
      'BR-04' => 'HN-TL',
      'BR-05' => 'HN-CG',
      'BR-06' => 'HN-LB',
      'BR-07' => 'HN-HL',
      'BR-08' => 'HN-NB',
      'BR-09' => 'HP-DV',
      'BR-10' => 'HP-ND',
      'BR-11' => 'VP',
      'BR-12' => 'HY',
      _ => clean.isNotEmpty && !clean.startsWith('BR-') ? clean : 'HN',
    };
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
      _seniorUiMode = acc['senior_ui_mode'] as bool;
      if (!NoriDriverApiClient.isTestEnv) {
        writeLocalKV('nori_drv_senior_ui', _seniorUiMode ? '1' : '0');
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
            : _branchCodeFromId(acc['branch_id']?.toString()),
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
            _branchCodeFromId(acc['branch_id']?.toString()),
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
      notifyListeners();
    }
  }

  Future<void> initRemoteSync() async {
    final expiredDailyOnBoot = _api.consumeDailyBoundaryExpiryNotice();
    if (expiredDailyOnBoot) {
      _loggedDriverId = '';
      _currentScreenId = 'SCR_DRV_001';
      emitToast(
        bi(
          '🔒 Phiên làm việc ngày mới: Vui lòng đăng nhập lại (1 lần/ngày) để bảo mật tài khoản.',
          '🔒 日次セキュリティ確認：新しい日付になったため、1日1回の再ログインをお願いします。',
          '🔒 Daily Security Check: Please sign in once for the new day to protect your account.',
        ),
        forceType: NoriMsgType.warning,
      );
      return;
    }
    final savedDrvId = readLocalKV('nori_drv_driver_id');
    if (savedDrvId != null && savedDrvId.isNotEmpty) {
      _loggedDriverId = savedDrvId;
    }
    final hasActiveSession = !_api.enforceDailyReLoginBoundary(notify: false) &&
        readLocalKV('nori_drv_active_session') == '1' &&
        _loggedDriverId.isNotEmpty &&
        _api.hasSessionCredentials;
    if (!hasActiveSession) {
      return;
    }

    final epoch = ++_sessionEpoch;
    await _hydrateAuthenticatedDriverSession(epoch: epoch);
    if (_disposed || epoch != _sessionEpoch) return;

    _syncDriverDefaultBookingAndChatRoom();
    if (_currentScreenId == 'SCR_DRV_001' && _api.hasSessionCredentials) {
      _currentScreenId = 'SCR_DRV_004';
    }
    notifyListeners();
    if (_api.hasSessionCredentials) {
      _startLiveRealtimeSync();
    }
  }

  bool _screenDeltaInFlight = false;

  void _applyScreenDeltaMap(
    Map<String, dynamic> delta, {
    required bool detectDiffs,
  }) {
    final hadBaseline = _hasCompletedInitialRemoteSync && detectDiffs;
    final oldMap = Map<String, Booking>.from(_prevRemoteBookings);
    final parsedPart = DriverSeedSnapshot.fromBootstrapJson(delta);

    if (delta.containsKey('drivers')) {
      final matchedDrivers =
          parsedPart.drivers.where((d) => d.id == _loggedDriverId).toList();
      if (matchedDrivers.isNotEmpty) {
        _drivers = matchedDrivers;
        final remoteLang = matchedDrivers.first.appLang.trim();
        if (!hadBaseline && remoteLang.isNotEmpty) {
          _lang = AppLang.fromCode(remoteLang);
        }
      }
    }
    if (delta.containsKey('bookings')) {
      _bookings = parsedPart.bookings
          .where((b) => b.driverId == _loggedDriverId)
          .toList();
    }
    if (delta.containsKey('mileageLogs')) {
      _mileageLogs = parsedPart.mileageLogs
          .where((m) => m.driverId == _loggedDriverId)
          .toList();
    }
    if (delta.containsKey('vehicles')) {
      _vehicles = List<Vehicle>.from(parsedPart.vehicles);
    }
    if (delta.containsKey('contracts')) {
      _contracts = List<CustomerContract>.from(parsedPart.contracts);
    }
    if (delta.containsKey('chatRooms')) {
      _chatRooms = List<ChatRoom>.from(parsedPart.chatRooms);
      for (final r in _chatRooms) {
        if (r.unreadDrv > 0) {
          _localUnreadChatByRoom[r.id] = r.unreadDrv;
        } else {
          _localUnreadChatByRoom.remove(r.id);
        }
      }
    }
    if (delta.containsKey('chatMessages')) {
      final roomIds = _chatRooms.map((r) => r.id).toSet();
      final filteredRemote = parsedPart.chatMessages
          .where((m) => roomIds.isEmpty || roomIds.contains(m.roomId))
          .toList();
      _chatMessages = _mergeRemoteChatMessages(filteredRemote);
    }
    if (delta.containsKey('appNotifications') &&
        parsedPart.appNotifications.isNotEmpty) {
      final merged = <AppNotificationItem>[];
      final seenIds = <String>{};
      for (final n in parsedPart.appNotifications) {
        if (seenIds.add(n.id)) {
          merged.add(
            _locallyReadNotifIds.contains(n.id)
                ? n.copyWith(isRead: true)
                : n,
          );
        }
      }
      for (final local in _appNotifications) {
        if (local.id.startsWith('LOCAL-') && seenIds.add(local.id)) {
          merged.add(local);
        }
      }
      _appNotifications = merged;
    }

    if (delta.containsKey('bookings')) {
      if (_pendingFocusBookingId != null &&
          _bookings.any((b) =>
              b.id == _pendingFocusBookingId &&
              b.driverId == _loggedDriverId &&
              b.status != 'cancelled' &&
              b.status != 'rejected')) {
        _selectedBookingId = _pendingFocusBookingId!;
        _activeChatRoomId = resolveRoomIdForBooking(_selectedBookingId);
        _pendingFocusBookingId = null;
      } else {
        final activeShifts = todayTripsForCurrentDriver;
        if (activeShifts.isNotEmpty &&
            !activeShifts.any((b) => b.id == _selectedBookingId)) {
          _selectedBookingId = activeShifts.first.id;
          _activeChatRoomId = resolveRoomIdForBooking(_selectedBookingId);
        }
      }
    }

    if (!hadBaseline) {
      if (delta.containsKey('bookings')) {
        _seedPrevBookingsBaseline();
      }
    } else {
      if (delta.containsKey('bookings') ||
          delta.containsKey('appNotifications')) {
        final syntheticSnap = DriverSeedSnapshot(
          vehicles: _vehicles,
          drivers: _drivers,
          contracts: _contracts,
          bookings: _bookings,
          mileageLogs: _mileageLogs,
          chatRooms: _chatRooms,
          chatMessages: _chatMessages,
          appNotifications: delta.containsKey('appNotifications')
              ? parsedPart.appNotifications
              : const <AppNotificationItem>[],
        );
        _detectRealtimeDriverDiffs(oldMap, syntheticSnap);
        if (delta.containsKey('bookings')) {
          _prevRemoteBookings = <String, Booking>{
            for (final b in _bookings)
              if (b.driverId == _loggedDriverId) b.id: b,
          };
        }
      }
      if (delta.containsKey('chatMessages')) {
        _detectNewPolledChatMessages(_chatMessages);
      }
    }
  }

  /// Fast per-page & WebSocket delta sync (`GET /api/v1/mobile/screen-sync`):
  /// Fetches ONLY the SQL-scoped records belonging to `_loggedDriverId` for [screenId] or [collection].
  Future<void> syncScreenFromRemote({
    String? screenId,
    String? collection,
    bool detectDiffs = true,
    bool force = false,
  }) async {
    if (!_api.useLiveTransport || _disposed || _loggedDriverId.isEmpty) return;
    if (!force && (_syncInFlight || _screenDeltaInFlight)) {
      return;
    }
    if (!_api.hasSessionCredentials) return;

    final epoch = _sessionEpoch;
    _screenDeltaInFlight = true;
    try {
      final targetScr = screenId ?? _currentScreenId;
      final delta = await _api.fetchScreenSync(
        screen: _screenSyncCode(targetScr),
        collection: collection,
      );
      if (_disposed || epoch != _sessionEpoch || delta == null) return;

      _applyScreenDeltaMap(delta, detectDiffs: detectDiffs);
      notifyListeners();
    } finally {
      _screenDeltaInFlight = false;
    }
  }

  Future<void> refreshFromRemote({
    bool detectDiffs = true,
    bool force = false,
  }) async {
    if (_disposed || (!force && _syncInFlight)) return;
    final epoch = _sessionEpoch;
    _syncInFlight = true;
    try {
      final snap = await _api.fetchBootstrapSnapshot();
      if (_disposed || epoch != _sessionEpoch || snap == null) return;
      final hadBaseline = _hasCompletedInitialRemoteSync && detectDiffs;
      final oldMap = Map<String, Booking>.from(_prevRemoteBookings);

      _applySnapshot(snap);

      if (_pendingFocusBookingId != null &&
          _bookings.any((b) =>
              b.id == _pendingFocusBookingId &&
              b.driverId == _loggedDriverId &&
              b.status != 'cancelled' &&
              b.status != 'rejected')) {
        _selectedBookingId = _pendingFocusBookingId!;
        _activeChatRoomId = resolveRoomIdForBooking(_selectedBookingId);
        _pendingFocusBookingId = null;
      } else {
        final activeShifts = todayTripsForCurrentDriver;
        if (activeShifts.isNotEmpty &&
            !activeShifts.any((b) => b.id == _selectedBookingId)) {
          _selectedBookingId = activeShifts.first.id;
          _activeChatRoomId = resolveRoomIdForBooking(_selectedBookingId);
        }
      }

      if (!hadBaseline) {
        _seedPrevBookingsBaseline();
      } else {
        _detectRealtimeDriverDiffs(oldMap, snap);
        _detectNewPolledChatMessages(snap.chatMessages);
        _prevRemoteBookings = <String, Booking>{
          for (final b in _bookings)
            if (b.driverId == _loggedDriverId) b.id: b,
        };
      }
      notifyListeners();
    } finally {
      _syncInFlight = false;
    }
  }

  void _detectRealtimeDriverDiffs(
    Map<String, Booking> oldMap,
    DriverSeedSnapshot snap,
  ) {
    final today = NoriI18n.todayIso;
    final serverNewKinds = <String>{};
    for (final n in snap.appNotifications) {
      final key = '${n.kind}:${n.bookingId}:${n.id}';
      if (!n.isRead && !_alertedNotifKeys.contains(key)) {
        serverNewKinds.add('${n.kind}:${n.bookingId}');
        _triggerLiveBanner(n, autoSelectBooking: true);
      }
    }

    final myBookings = _bookings
        .where((b) => b.driverId == _loggedDriverId && !b.monthlyOff)
        .toList();
    final newMap = <String, Booking>{for (final b in myBookings) b.id: b};

    for (final b in myBookings) {
      final bno = b.bookingNo.isNotEmpty ? b.bookingNo : b.id;
      final prev = oldMap[b.id];

      if (prev == null) {
        if (b.status != 'cancelled' &&
            b.status != 'rejected' &&
            b.status != 'draft' &&
            !serverNewKinds.contains('NEW_TRIP:${b.id}') &&
            !serverNewKinds.contains('SUB_ASSIGNED:${b.id}')) {
          final isBu = b.status == 'sub_assigned';
          _triggerLiveBanner(
            AppNotificationItem(
              id: 'LOCAL-DRV-NEW-${b.id}',
              kind: isBu ? 'SUB_ASSIGNED' : 'NEW_TRIP',
              severity: 'SUCCESS',
              bookingId: b.id,
              bookingNo: bno,
              titleVi: '🆕 Chuyến chạy mới được phân công (#$bno)',
              titleJa: '🆕 新しい運行シフトが割り当てられました（#$bno）',
              titleEn: '🆕 New driving shift assigned (#$bno)',
              bodyVi: 'Khách: ${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeVi}',
              bodyJa: '乗客: ${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeJa}',
              bodyEn: 'Passenger: ${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeEn}',
              createdAt: DateTime.now().toUtc().toIso8601String(),
            ),
            autoSelectBooking: _isBookingActiveOnDate(b, today),
          );
        }
        continue;
      }

      if ((b.status == 'cancelled' || b.status == 'rejected') &&
          prev.status != 'cancelled' &&
          prev.status != 'rejected' &&
          !serverNewKinds.contains('TRIP_CANCELLED:${b.id}')) {
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'LOCAL-DRV-CANCEL-${b.id}',
            kind: 'TRIP_CANCELLED',
            severity: 'ERROR',
            bookingId: b.id,
            bookingNo: bno,
            titleVi: '❌ Hủy ca chạy #$bno',
            titleJa: '❌ 運行シフトキャンセル（#$bno）',
            titleEn: '❌ Shift #$bno cancelled',
            bodyVi: 'Chuyến đón ${b.passenger} ngày ${b.date} (${b.start}–${b.end}) đã bị hủy.',
            bodyJa: '${b.passenger}様 ${b.date}（${b.start}–${b.end}）の運行はキャンセルされました。',
            bodyEn: 'Shift for ${b.passenger} on ${b.date} (${b.start}–${b.end}) was cancelled.',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: false,
        );
        continue;
      }

      if (prev.status != 'need_sub' &&
          b.status == 'need_sub' &&
          !serverNewKinds.contains('NEED_SUB:${b.id}')) {
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'LOCAL-DRV-NEEDSUB-${b.id}',
            kind: 'NEED_SUB',
            severity: 'WARNING',
            bookingId: b.id,
            bookingNo: bno,
            titleVi: '⚠️ Ca #$bno đang chờ đổi xe/tài xế thay thế (BU)',
            titleJa: '⚠️ シフト #$bno は代替手配（BU）待ちです',
            titleEn: '⚠️ Shift #$bno awaiting BU substitute assignment',
            bodyVi: 'Khách: ${b.passenger} · ${b.date} (${b.start}–${b.end})',
            bodyJa: '乗客: ${b.passenger} · ${b.date} (${b.start}–${b.end})',
            bodyEn: 'Passenger: ${b.passenger} · ${b.date} (${b.start}–${b.end})',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: false,
        );
      } else if (prev.status == 'need_sub' &&
          (b.status == 'sub_assigned' || b.status == 'confirmed') &&
          !serverNewKinds.contains('SUB_ASSIGNED:${b.id}') &&
          !serverNewKinds.contains('NEW_TRIP:${b.id}')) {
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'LOCAL-DRV-SUBOK-${b.id}',
            kind: 'SUB_ASSIGNED',
            severity: 'SUCCESS',
            bookingId: b.id,
            bookingNo: bno,
            titleVi: '🔄 Đã xác nhận ca chạy thay thế BU (#$bno)',
            titleJa: '🔄 代替運行シフト（BU）確定（#$bno）',
            titleEn: '🔄 BU substitute shift confirmed (#$bno)',
            bodyVi: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeVi}',
            bodyJa: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeJa}',
            bodyEn: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeEn}',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: _isBookingActiveOnDate(b, today),
        );
      } else if ((prev.start != b.start ||
              prev.end != b.end ||
              prev.routeVi != b.routeVi ||
              prev.vehicleId != b.vehicleId) &&
          !serverNewKinds.contains('TRIP_UPDATED:${b.id}')) {
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'LOCAL-DRV-UPD-${b.id}-${b.start}-${b.vehicleId}',
            kind: 'TRIP_UPDATED',
            severity: 'INFO',
            bookingId: b.id,
            bookingNo: bno,
            titleVi: '🔔 Cập nhật ca chạy #$bno',
            titleJa: '🔔 運行シフト情報更新 #$bno',
            titleEn: '🔔 Shift details updated #$bno',
            bodyVi: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeVi}',
            bodyJa: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeJa}',
            bodyEn: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeEn}',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: false,
        );
      }

      // Upcoming shift departure reminder within 25 minutes on today's waiting trip
      if (_isBookingActiveOnDate(b, today) &&
          b.tripStep == TripStep.waiting &&
          b.start.length >= 5) {
        final parts = b.start.split(':');
        final hh = int.tryParse(parts[0]);
        final mm = parts.length > 1 ? int.tryParse(parts[1]) : null;
        if (hh != null && mm != null) {
          final vnNow = DateTime.now().toUtc().add(const Duration(hours: 7));
          final nowMin = vnNow.hour * 60 + vnNow.minute;
          final tripMin = hh * 60 + mm;
          final diff = tripMin - nowMin;
          if (diff >= 0 && diff <= 25) {
            _triggerLiveBanner(
              AppNotificationItem(
                id: 'LOCAL-DRV-SOON-${b.id}-$today',
                kind: 'DRIVER_APPROACHING',
                severity: 'WARNING',
                bookingId: b.id,
                bookingNo: bno,
                titleVi: '⏰ Sắp tới giờ xuất phát đón khách (~$diff phút · #$bno)',
                titleJa: '⏰ まもなく出発・迎車時刻です（約$diff分・#$bno）',
                titleEn: '⏰ Departure for pickup soon (~$diff min · #$bno)',
                bodyVi: 'Khách: ${b.passenger} · ${b.start} · ${b.routeVi}',
                bodyJa: '乗客: ${b.passenger} · ${b.start} · ${b.routeJa}',
                bodyEn: 'Passenger: ${b.passenger} · ${b.start} · ${b.routeEn}',
                createdAt: DateTime.now().toUtc().toIso8601String(),
              ),
              autoSelectBooking: false,
            );
          }
        }
      }
    }

    for (final entry in oldMap.entries) {
      final oldB = entry.value;
      if (!newMap.containsKey(entry.key) &&
          oldB.status != 'cancelled' &&
          oldB.status != 'rejected') {
        final bno = oldB.bookingNo.isNotEmpty ? oldB.bookingNo : oldB.id;
        if (!serverNewKinds.contains('TRIP_CANCELLED:${oldB.id}')) {
          _triggerLiveBanner(
            AppNotificationItem(
              id: 'LOCAL-DRV-REMOVED-${oldB.id}',
              kind: 'TRIP_CANCELLED',
              severity: 'WARNING',
              bookingId: oldB.id,
              bookingNo: bno,
              titleVi: '❌ Hủy / Điều chuyển ca chạy #$bno',
              titleJa: '❌ 運行シフト解除・変更（#$bno）',
              titleEn: '❌ Shift #$bno cancelled or reassigned',
              bodyVi: '${oldB.passenger} · ${oldB.date} (${oldB.start}–${oldB.end}) · ${oldB.routeVi}',
              bodyJa: '${oldB.passenger} · ${oldB.date} (${oldB.start}–${oldB.end}) · ${oldB.routeJa}',
              bodyEn: '${oldB.passenger} · ${oldB.date} (${oldB.start}–${oldB.end}) · ${oldB.routeEn}',
              createdAt: DateTime.now().toUtc().toIso8601String(),
            ),
            autoSelectBooking: false,
          );
        }
      }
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

  List<Vehicle> get vehicles {
    if (_loggedDriverId.isEmpty) return const <Vehicle>[];
    final allowedIds = <String>{
      if (currentDriver.defaultVeh.isNotEmpty) currentDriver.defaultVeh,
      if (currentDriver.todayVeh.isNotEmpty) currentDriver.todayVeh,
      for (final b in bookings)
        if (b.vehicleId.isNotEmpty) b.vehicleId,
      for (final m in mileageLogs)
        if (m.vehicleId.isNotEmpty) m.vehicleId,
    };
    return List.unmodifiable(
      _vehicles.where((v) => allowedIds.contains(v.id)),
    );
  }

  List<Driver> get drivers => _loggedDriverId.isEmpty
      ? const <Driver>[]
      : List.unmodifiable(_drivers.where((d) => d.id == _loggedDriverId));
  List<CustomerContract> get contracts => List.unmodifiable(_contracts);
  List<Booking> get bookings => _loggedDriverId.isEmpty
      ? const <Booking>[]
      : List.unmodifiable(
          _bookings.where((b) => b.driverId == _loggedDriverId),
        );
  List<MileageLog> get mileageLogs => _loggedDriverId.isEmpty
      ? const <MileageLog>[]
      : List.unmodifiable(
          _mileageLogs.where((m) => m.driverId == _loggedDriverId),
        );
  List<ChatRoom> get chatRooms => List.unmodifiable(_chatRooms);

  String bi(String vi, String ja, [String? en]) =>
      NoriI18n.tr(_lang, vi, ja, en);

  String msg(
    String msgId, {
    String? fieldVi,
    String? fieldJa,
    String? fieldEn,
  }) {
    return NoriI18n.msg(
      msgId,
      _lang,
      fieldVi: fieldVi,
      fieldJa: fieldJa,
      fieldEn: fieldEn,
    );
  }

  void _applySnapshot(DriverSeedSnapshot snap) {
    final scopedLive = isLiveMode && _loggedDriverId.isNotEmpty;
    if (scopedLive) {
      final remoteDrivers =
          snap.drivers.where((d) => d.id == _loggedDriverId).toList();
      if (remoteDrivers.isNotEmpty) {
        _drivers = remoteDrivers;
      }
      _bookings =
          snap.bookings.where((b) => b.driverId == _loggedDriverId).toList();
      _mileageLogs =
          snap.mileageLogs.where((m) => m.driverId == _loggedDriverId).toList();
      final allowedVehIds = <String>{
        for (final d in _drivers) ...[
          if (d.defaultVeh.isNotEmpty) d.defaultVeh,
          if (d.todayVeh.isNotEmpty) d.todayVeh,
        ],
        for (final b in _bookings)
          if (b.vehicleId.isNotEmpty) b.vehicleId,
        for (final m in _mileageLogs)
          if (m.vehicleId.isNotEmpty) m.vehicleId,
      };
      _vehicles =
          snap.vehicles.where((v) => allowedVehIds.contains(v.id)).toList();
      final allowedCusIds = <String>{
        for (final b in _bookings)
          if (b.cusId.isNotEmpty) b.cusId,
        for (final m in _mileageLogs)
          if (m.cusId.isNotEmpty) m.cusId,
      };
      _contracts = snap.contracts
          .where((c) =>
              c.pairDriver == _loggedDriverId || allowedCusIds.contains(c.id))
          .toList();
      _chatRooms = List<ChatRoom>.from(snap.chatRooms);
      final roomIds = _chatRooms.map((r) => r.id).toSet();
      _chatMessages = _mergeRemoteChatMessages(
        snap.chatMessages
            .where((m) => roomIds.isEmpty || roomIds.contains(m.roomId))
            .toList(),
      );
    } else {
      _vehicles = List<Vehicle>.from(snap.vehicles);
      _drivers = List<Driver>.from(snap.drivers);
      _contracts = List<CustomerContract>.from(snap.contracts);
      _bookings = List<Booking>.from(snap.bookings);
      _mileageLogs = List<MileageLog>.from(snap.mileageLogs);
      _chatRooms = List<ChatRoom>.from(snap.chatRooms);
      _chatMessages = _mergeRemoteChatMessages(snap.chatMessages);
    }

    if (snap.appNotifications.isNotEmpty) {
      final merged = <AppNotificationItem>[];
      final seenIds = <String>{};
      for (final n in snap.appNotifications) {
        if (seenIds.add(n.id)) {
          merged.add(
            _locallyReadNotifIds.contains(n.id) ? n.copyWith(isRead: true) : n,
          );
        }
      }
      for (final local in _appNotifications) {
        if (local.id.startsWith('LOCAL-') && seenIds.add(local.id)) {
          merged.add(local);
        }
      }
      _appNotifications = merged;
    }

    if (isLiveMode) {
      _syncDriverDefaultBookingAndChatRoom();
    }
  }

  void emitToast(
    String msgIdOrText, {
    NoriMsgType? forceType,
    String? fieldVi,
    String? fieldJa,
    String? fieldEn,
  }) {
    final spec = NoriI18n.messages[msgIdOrText];
    final text = spec != null
        ? msg(msgIdOrText, fieldVi: fieldVi, fieldJa: fieldJa, fieldEn: fieldEn)
        : msgIdOrText;
    final resolvedType = forceType ?? spec?.type ?? NoriMsgType.info;
    _latestToast = DriverToastEvent(
      message: text,
      type: resolvedType,
      timestamp: DateTime.now(),
    );
    notifyListeners();
  }

  void clearToast() {
    _latestToast = null;
  }

  void setLang(AppLang nextLang, {bool silent = false}) {
    if (_lang == nextLang && silent) return;
    _lang = nextLang;
    final idx = _drivers.indexWhere((d) => d.id == _loggedDriverId);
    if (idx >= 0) {
      _drivers[idx] = _drivers[idx].copyWith(appLang: nextLang.code);
    }
    if (!silent) {
      emitToast('MSG-COM-S02', forceType: NoriMsgType.success);
    } else {
      notifyListeners();
    }
  }

  void cycleLang() {
    const order = [AppLang.vi, AppLang.ja, AppLang.en];
    final next = order[(order.indexOf(_lang) + 1) % order.length];
    setLang(next);
  }

  void navigateTo(
    String screenId, {
    String? bookingId,
    String? chatRoomId,
    String? resetEmail,
    bool otpSent = false,
  }) {
    if (const {'SCR_DRV_004', 'SCR_DRV_005', 'SCR_DRV_008', 'SCR_DRV_006'}
        .contains(_currentScreenId)) {
      _previousMainScreenId = _currentScreenId;
    }
    if (bookingId != null && bookingId.isNotEmpty) {
      _selectedBookingId = bookingId;
      _activeChatRoomId = resolveRoomIdForBooking(bookingId);
    }
    if (chatRoomId != null && chatRoomId.isNotEmpty) {
      _activeChatRoomId = chatRoomId;
    }
    if (resetEmail != null) {
      _pendingResetEmail = resetEmail;
    }
    _resetOtpSentBanner = otpSent;
    _currentScreenId = screenId;
    notifyListeners();
    if (!NoriDriverApiClient.isTestEnv && !isAuthScreen) {
      if (screenId == 'SCR_DRV_008') {
        unawaited(loadDriverCheckIns());
      }
      unawaited(syncScreenFromRemote(screenId: screenId));
    }
  }

  void resetDemoData() {
    _applySnapshot(_repository.resetDemoData());
    _loggedDriverId = 'D01';
    _selectedBookingId = 'BK-101';
    _activeChatRoomId = 'ROOM-TRIP-101';
    _pendingResetEmail = 'hung.driver@nori-car.vn';
    _resetOtpSentBanner = false;
    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(
        _api.resetDemoRemote().then((remoteSnap) {
          if (!_disposed && remoteSnap != null) {
            _applySnapshot(remoteSnap);
            notifyListeners();
          }
        }),
      );
    }
    emitToast(
      bi(
        '🔄 Đã khôi phục toàn bộ dữ liệu mẫu NORI v0.2.',
        '🔄 NORI v0.2 デモデータを初期状態にリセットしました。',
        '🔄 NORI v0.2 demo data has been reset.',
      ),
      forceType: NoriMsgType.success,
    );
  }

  Driver get currentDriver {
    for (final d in _drivers) {
      if (d.id == _loggedDriverId) return d;
    }
    return Driver(
      id: _loggedDriverId,
      name: 'NORI Driver',
      license: 'D',
      langs: const ['VI'],
      branch: 'HN',
      phone: '',
      email: '',
    );
  }

  Driver? driverById(String id) {
    if (id != _loggedDriverId) return null;
    for (final d in _drivers) {
      if (d.id == id) return d;
    }
    return null;
  }

  Vehicle? vehicleById(String id) {
    if (id.isEmpty) return null;
    for (final v in _vehicles) {
      if (v.id == id) return v;
    }
    return null;
  }

  CustomerContract? contractById(String id) {
    if (id.isEmpty) return null;
    for (final c in _contracts) {
      if (c.id == id) return c;
    }
    return null;
  }

  Vehicle? get currentDriverVehicle {
    final drv = currentDriver;
    final vehId = drv.todayVeh.isNotEmpty ? drv.todayVeh : drv.defaultVeh;
    return vehicleById(vehId);
  }

  bool _isOwnAssignedShift(Booking b) {
    return _loggedDriverId.isNotEmpty &&
        b.driverId == _loggedDriverId &&
        !b.monthlyOff &&
        b.status != 'rejected' &&
        b.status != 'cancelled' &&
        b.status != 'pending_corp' &&
        b.status != 'unassigned' &&
        b.status != 'draft';
  }

  List<Booking> get todayOnlyTripsForCurrentDriver {
    final today = NoriI18n.todayIso;
    final mine = _bookings
        .where((b) => _isOwnAssignedShift(b) && _isBookingActiveOnDate(b, today))
        .toList()
      ..sort((a, b) {
        final sp = _driverTripStepPriority(a.tripStep)
            .compareTo(_driverTripStepPriority(b.tripStep));
        return sp != 0 ? sp : a.start.compareTo(b.start);
      });
    return mine;
  }

  List<Booking> get upcomingTripsForCurrentDriver {
    final today = NoriI18n.todayIso;
    final list = _bookings
        .where((b) => _isOwnAssignedShift(b) && b.date.compareTo(today) > 0)
        .toList()
      ..sort((a, b) {
        final dp = a.date.compareTo(b.date);
        return dp != 0 ? dp : a.start.compareTo(b.start);
      });
    return list;
  }

  List<Booking> get historyTripsForCurrentDriver {
    final today = NoriI18n.todayIso;
    final list = _bookings
        .where((b) =>
            _loggedDriverId.isNotEmpty &&
            b.driverId == _loggedDriverId &&
            !b.monthlyOff &&
            !const {'pending_corp', 'unassigned', 'draft'}.contains(b.status) &&
            (b.status == 'cancelled' ||
                b.status == 'rejected' ||
                b.date.compareTo(today) < 0 ||
                b.tripStep == TripStep.done))
        .toList()
      ..sort((a, b) {
        final dp = b.date.compareTo(a.date);
        return dp != 0 ? dp : b.start.compareTo(a.start);
      });
    return list;
  }

  List<MileageLog> get driverMileageHistory {
    if (_loggedDriverId.isEmpty) return const <MileageLog>[];
    final list =
        _mileageLogs.where((m) => m.driverId == _loggedDriverId).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  List<Map<String, dynamic>> get dailyWorkingReportsHistory =>
      List<Map<String, dynamic>>.unmodifiable(_dailyWorkingReportsHistory);

  Map<String, dynamic>? dailyWorkingReportForDate(
    String dateIso, [
    String? vehicleId,
  ]) {
    for (final r in _dailyWorkingReportsHistory) {
      if (r['report_date']?.toString() == dateIso) {
        if (vehicleId == null ||
            vehicleId.isEmpty ||
            r['vehicle_id']?.toString() == vehicleId) {
          return r;
        }
      }
    }
    return null;
  }

  Map<String, dynamic>? todayDailyWorkingReportForVehicle(String vehicleId) =>
      dailyWorkingReportForDate(NoriI18n.todayIso, vehicleId);

  Future<void> loadDailyWorkingReportsHistory() async {
    if (!isLiveMode || !_api.hasSessionCredentials) return;
    final list = await _api.fetchDailyWorkingReportsHistoryRemote();
    if (_disposed) return;
    _dailyWorkingReportsHistory = list;
    final todayRep = dailyWorkingReportForDate(NoriI18n.todayIso);
    if (todayRep != null) {
      final vid = (todayRep['vehicle_id'] ?? '').toString();
      final dist = (todayRep['distance_km'] as num?)?.toDouble() ?? 0.0;
      final os = (todayRep['odo_start_km'] as num?)?.toInt();
      final oe = (todayRep['odo_end_km'] as num?)?.toInt();
      if (vid.isNotEmpty && dist > 0) {
        _syncDailyMileageForVehicle(
          vid,
          activeBooking.cusId,
          overrideKm: dist,
          odoStart: os,
          odoEnd: oe,
        );
      }
    }
    notifyListeners();
  }

  void applySubmittedDailyWorkingReportLocal(Map<String, dynamic> payload) {
    final dt = (payload['report_date'] ?? NoriI18n.todayIso).toString();
    final vid = (payload['vehicle_id'] ?? activeBooking.vehicleId).toString();
    final os = (payload['odo_start_km'] as num?)?.toInt() ?? 0;
    final oe = (payload['odo_end_km'] as num?)?.toInt() ?? 0;
    final rawLegs = (payload['legs'] is List) ? (payload['legs'] as List) : const [];
    var legsDistSum = 0;
    var minLegOdo = 0;
    var maxLegOdo = 0;
    for (final l in rawLegs) {
      if (l is Map) {
        final los = (l['odo_start_km'] as num?)?.toInt() ?? 0;
        final loe = (l['odo_end_km'] as num?)?.toInt() ?? 0;
        if (los > 0 && (minLegOdo == 0 || los < minLegOdo)) minLegOdo = los;
        if (loe > maxLegOdo) maxLegOdo = loe;
        if (los > 0 && loe >= los) legsDistSum += (loe - los);
      }
    }
    final effOs = os > 0 ? os : minLegOdo;
    final effOe = oe > 0 ? oe : maxLegOdo;
    // Strictly sum per-trip (odo_end_km - odo_start_km) whenever trip legs are present
    final dist = rawLegs.isNotEmpty
        ? legsDistSum
        : ((effOs > 0 && effOe >= effOs) ? (effOe - effOs) : 0);
    final veh = vehicleById(vid);
    if (effOe > 0) {
      final vIdx = _vehicles.indexWhere((v) => v.id == vid);
      if (vIdx >= 0 && effOe > _vehicles[vIdx].odo) {
        _vehicles[vIdx] = _vehicles[vIdx].copyWith(odo: effOe);
      }
    }

    final chkMap = payload['checklist'] is Map ? (payload['checklist'] as Map) : const {};
    final passedCnt = chkMap.isEmpty
        ? 16
        : chkMap.values.where((v) => v == true).length;

    final summaryRow = <String, dynamic>{
      'report_date': dt,
      'read_only': dt.compareTo(NoriI18n.todayIso) < 0,
      'vehicle_id': vid,
      'plate_no': veh?.plate ?? vid,
      'vehicle_fuel_type': veh?.fuelType ?? 'GASOLINE',
      'work_start_time': (payload['work_start_time'] ?? '').toString(),
      'work_end_time': (payload['work_end_time'] ?? '').toString(),
      'odo_start_km': effOs,
      'odo_end_km': effOe,
      'distance_km': dist,
      'leg_count': rawLegs.isNotEmpty ? rawLegs.length : 1,
      'parking_bridge_fee_vnd':
          (payload['parking_bridge_fee_vnd'] as num?)?.toInt() ?? 0,
      'acv_airport_fee_vnd':
          (payload['acv_airport_fee_vnd'] as num?)?.toInt() ?? 0,
      'vetc_ex_vat_vnd': (payload['vetc_ex_vat_vnd'] as num?)?.toInt() ?? 0,
      'refuel_odo_km': (payload['refuel_odo_km'] as num?)?.toInt() ?? 0,
      'refuel_station': (payload['refuel_station'] ?? '').toString(),
      'fuel_gasoline_liters':
          (payload['fuel_gasoline_liters'] as num?)?.toDouble() ?? 0.0,
      'fuel_diesel_liters':
          (payload['fuel_diesel_liters'] as num?)?.toDouble() ?? 0.0,
      'checklist_passed_count': passedCnt,
      'status': (payload['status'] ?? 'SUBMITTED').toString(),
      'legs': rawLegs,
    };

    final existingIdx = _dailyWorkingReportsHistory.indexWhere(
      (r) =>
          r['report_date']?.toString() == dt &&
          r['vehicle_id']?.toString() == vid,
    );
    if (existingIdx >= 0) {
      _dailyWorkingReportsHistory[existingIdx] = summaryRow;
    } else {
      _dailyWorkingReportsHistory = [summaryRow, ..._dailyWorkingReportsHistory]
        ..sort(
          (a, b) => (b['report_date'] ?? '')
              .toString()
              .compareTo((a['report_date'] ?? '').toString()),
        );
    }

    if (dt == NoriI18n.todayIso && dist > 0) {
      _syncDailyMileageForVehicle(
        vid,
        activeBooking.cusId,
        overrideKm: dist.toDouble(),
        odoStart: os,
        odoEnd: oe,
      );
    }
    notifyListeners();
  }

  int suggestedNextOdoForVehicle(String vehicleId) {
    var best = vehicleById(vehicleId)?.odo ?? 45200;
    for (final b in sameDayLegsForVehicle(vehicleId)) {
      if (b.odoEndKm > best) best = b.odoEndKm;
      if (b.odoStartKm > best) best = b.odoStartKm;
    }
    final todayRep = todayDailyWorkingReportForVehicle(vehicleId);
    if (todayRep != null) {
      final repEnd = (todayRep['odo_end_km'] as num?)?.toInt() ?? 0;
      if (repEnd > best) best = repEnd;
    }
    return best;
  }

  int _driverTripStepPriority(TripStep step) {
    return switch (step) {
      TripStep.onboard => 0,
      TripStep.pickup => 1,
      TripStep.waiting => 2,
      TripStep.done => 3,
    };
  }

  List<Booking> get todayTripsForCurrentDriver {
    final mine = todayOnlyTripsForCurrentDriver;
    if (mine.isNotEmpty) return mine;

    if (!isLiveMode) {
      final upcomingMine = upcomingTripsForCurrentDriver;
      if (upcomingMine.isNotEmpty) return upcomingMine;

      final anyDateMine = _bookings
          .where(
            (b) =>
                b.driverId == _loggedDriverId &&
                !b.monthlyOff &&
                b.status != 'rejected' &&
                b.status != 'cancelled' &&
                b.status != 'pending_corp' &&
                b.status != 'draft' &&
                b.status != 'unassigned',
          )
          .toList()
        ..sort((a, b) {
          final dp = b.date.compareTo(a.date);
          return dp != 0 ? dp : a.start.compareTo(b.start);
        });
      return anyDateMine;
    }

    return const <Booking>[];
  }

  bool get hasTodayAssignedTrip => todayTripsForCurrentDriver.isNotEmpty;

  Booking get activeBooking {
    final trips = todayTripsForCurrentDriver;
    if (trips.isNotEmpty) {
      for (final b in trips) {
        if (b.id == _selectedBookingId) return b;
      }
      return trips.first;
    }

    final drv = currentDriver;
    final isHp = drv.branch.toUpperCase().contains('HP');
    return Booking(
      id: 'BK-STANDBY',
      bookingNo: 'NORI-STANDBY',
      date: NoriI18n.todayIso,
      endDate: NoriI18n.todayIso,
      start: '08:00',
      end: '17:30',
      cusId: '',
      passenger: bi(
        'Chưa có ca chạy gán hôm nay',
        '本日の割当便はありません',
        'No assigned trip today',
      ),
      branch: drv.branch,
      vehicleId: drv.todayVeh.isNotEmpty ? drv.todayVeh : drv.defaultVeh,
      driverId: drv.id,
      routeVi: isHp
          ? 'AVANI Hải Phòng → KCN Đình Vũ Hải Phòng'
          : 'Myrcella Đào Tấn → KCN Thăng Long',
      routeJa: isHp
          ? 'AVANIハイフォン → ディンヴー工業団地'
          : 'ダオタン Myrcella → タンロン工業団地',
      routeEn: isHp
          ? 'AVANI Hai Phong → Dinh Vu Industrial Park'
          : 'Myrcella Dao Tan → Thang Long Industrial Park',
      status: 'confirmed',
      tripStep: TripStep.waiting,
    );
  }

  void selectBooking(String bookingId) {
    _selectedBookingId = bookingId;
    notifyListeners();
  }

  List<Booking> sameDayLegsForVehicle(String vehicleId) {
    if (vehicleId.isEmpty) return [activeBooking];
    final today = NoriI18n.todayIso;
    final legs = _bookings
        .where(
          (b) =>
              b.driverId == _loggedDriverId &&
              _isBookingActiveOnDate(b, today) &&
              b.vehicleId == vehicleId &&
              !b.monthlyOff &&
              b.status != 'cancelled' &&
              b.status != 'rejected' &&
              b.status != 'draft' &&
              b.status != 'unassigned',
        )
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    return legs.isNotEmpty ? legs : [activeBooking];
  }

  /// Sequential 3-step trip status progression (`waiting` -> `pickup` -> `onboard` -> `done`).
  bool advanceTripStep(
    String bookingId,
    TripStep targetStep, {
    int? odoKm,
    String? actualTime,
    String? locationText,
    int? parkingTollFeeVnd,
    int? acvAirportFeeVnd,
    int? vetcExVatVnd,
  }) {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx < 0) return false;
    final current = _bookings[idx];
    if (targetStep.order != current.tripStep.order + 1) {
      return false;
    }

    final now = DateTime.now();
    final nowHhMm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final effTime = (actualTime != null && actualTime.trim().isNotEmpty)
        ? actualTime.trim()
        : nowHhMm;

    var nextOdoStart = current.odoStartKm;
    var nextOdoEnd = current.odoEndKm;
    var nextPickupTime = current.actualPickupTime;
    var nextDropoffTime = current.actualDropoffTime;
    var nextPickupLoc = current.actualPickupLocation;
    var nextDropoffLoc = current.actualDropoffLocation;
    var nextKmToday = current.kmToday;

    if (targetStep == TripStep.onboard) {
      if (odoKm != null && odoKm > 0) {
        nextOdoStart = odoKm;
      }
      nextPickupTime = effTime;
      nextPickupLoc = (locationText != null && locationText.trim().isNotEmpty)
          ? locationText.trim()
          : current.pickupStopGuess;
      if (nextOdoStart > 0) {
        final vIdx = _vehicles.indexWhere((v) => v.id == current.vehicleId);
        if (vIdx >= 0 && nextOdoStart > _vehicles[vIdx].odo) {
          _vehicles[vIdx] = _vehicles[vIdx].copyWith(odo: nextOdoStart);
        }
      }
    } else if (targetStep == TripStep.done) {
      if (odoKm != null && odoKm > 0) {
        nextOdoEnd = odoKm;
      }
      if (nextOdoStart <= 0 && nextOdoEnd > 0) {
        nextOdoStart =
            (nextOdoEnd - current.kmToday.round().clamp(1, 500)).clamp(0, nextOdoEnd);
      }
      if (nextOdoEnd >= nextOdoStart && nextOdoEnd > 0 && nextOdoStart > 0) {
        nextKmToday = (nextOdoEnd - nextOdoStart).toDouble();
      }
      nextDropoffTime = effTime;
      nextDropoffLoc = (locationText != null && locationText.trim().isNotEmpty)
          ? locationText.trim()
          : current.dropoffStopGuess;
      if (nextOdoEnd > 0) {
        final vIdx = _vehicles.indexWhere((v) => v.id == current.vehicleId);
        if (vIdx >= 0 && nextOdoEnd > _vehicles[vIdx].odo) {
          _vehicles[vIdx] = _vehicles[vIdx].copyWith(odo: nextOdoEnd);
        }
      }
    }

    final updated = current.copyWith(
      tripStep: targetStep,
      kmToday: nextKmToday,
      actualPickupTime: nextPickupTime,
      actualDropoffTime: nextDropoffTime,
      actualPickupLocation: nextPickupLoc,
      actualDropoffLocation: nextDropoffLoc,
      odoStartKm: nextOdoStart,
      odoEndKm: nextOdoEnd,
      parkingTollFeeVnd: parkingTollFeeVnd ?? current.parkingTollFeeVnd,
      acvAirportFeeVnd: acvAirportFeeVnd ?? current.acvAirportFeeVnd,
      vetcExVatVnd: vetcExVatVnd ?? current.vetcExVatVnd,
    );
    _bookings[idx] = updated;

    // Keep local today report snapshot synced immediately when ODO is entered on trip steps
    if (targetStep == TripStep.onboard || targetStep == TripStep.done) {
      final activeTodayLegs = sameDayLegsForVehicle(updated.vehicleId)
          .where((b) =>
              b.tripStep == TripStep.onboard ||
              b.tripStep == TripStep.done ||
              b.odoStartKm > 0)
          .toList();
      if (activeTodayLegs.isNotEmpty) {
        final existingTodayRep =
            todayDailyWorkingReportForVehicle(updated.vehicleId);
        var minOs = 0;
        var maxOe = 0;
        for (final legBk in activeTodayLegs) {
          if (legBk.odoStartKm > 0 &&
              (minOs == 0 || legBk.odoStartKm < minOs)) {
            minOs = legBk.odoStartKm;
          }
          final legEnd =
              legBk.odoEndKm > 0 ? legBk.odoEndKm : legBk.odoStartKm;
          if (legEnd > maxOe) maxOe = legEnd;
        }
        final hasCompletedOdoLeg =
            activeTodayLegs.any((b) => b.hasRecordedOdoPair);
        if (minOs > 0 && (hasCompletedOdoLeg || existingTodayRep != null)) {
          applySubmittedDailyWorkingReportLocal({
            ...?existingTodayRep,
            'report_date': NoriI18n.todayIso,
            'vehicle_id': updated.vehicleId,
            'work_start_time': activeTodayLegs.first.actualPickupTime.isNotEmpty
                ? activeTodayLegs.first.actualPickupTime
                : activeTodayLegs.first.start,
            'work_end_time': activeTodayLegs.last.actualDropoffTime.isNotEmpty
                ? activeTodayLegs.last.actualDropoffTime
                : activeTodayLegs.last.end,
            'odo_start_km': minOs,
            'odo_end_km': maxOe,
            'parking_bridge_fee_vnd': activeTodayLegs.fold<int>(
              0,
              (s, b) => s + b.parkingTollFeeVnd,
            ),
            'acv_airport_fee_vnd': activeTodayLegs.fold<int>(
              0,
              (s, b) => s + b.acvAirportFeeVnd,
            ),
            'vetc_ex_vat_vnd': activeTodayLegs.fold<int>(
              0,
              (s, b) => s + b.vetcExVatVnd,
            ),
            'legs': [
              for (var i = 0; i < activeTodayLegs.length; i++)
                {
                  'leg_seq': i + 1,
                  'booking_id': activeTodayLegs[i].id,
                  'from_place': activeTodayLegs[i].pickupStopGuess,
                  'to_place': activeTodayLegs[i].dropoffStopGuess,
                  'start_time':
                      activeTodayLegs[i].actualPickupTime.isNotEmpty
                          ? activeTodayLegs[i].actualPickupTime
                          : activeTodayLegs[i].start,
                  'end_time':
                      activeTodayLegs[i].actualDropoffTime.isNotEmpty
                          ? activeTodayLegs[i].actualDropoffTime
                          : activeTodayLegs[i].end,
                  'odo_start_km': activeTodayLegs[i].odoStartKm,
                  'odo_end_km': activeTodayLegs[i].odoEndKm > 0
                      ? activeTodayLegs[i].odoEndKm
                      : activeTodayLegs[i].odoStartKm,
                  'parking_toll_fee_vnd': activeTodayLegs[i].parkingTollFeeVnd,
                  'acv_airport_fee_vnd': activeTodayLegs[i].acvAirportFeeVnd,
                  'vetc_ex_vat_vnd': activeTodayLegs[i].vetcExVatVnd,
                },
            ],
          });
        }
      }
    }

    if (targetStep == TripStep.done) {
      _syncDailyMileageForVehicle(updated.vehicleId, updated.cusId);
      // Auto-focus next unfinished trip of today for ultra-smooth multi-trip workflow
      final nextOpen = todayTripsForCurrentDriver
          .where((b) => b.tripStep != TripStep.done)
          .toList();
      if (nextOpen.isNotEmpty) {
        _selectedBookingId = nextOpen.first.id;
      }
      final contract = contractById(updated.cusId);
      final limit = contract?.limitKm ?? updated.limitKm;
      final totalKm = totalGpsKmTodayForVehicle(updated.vehicleId);
      if (totalKm > limit) {
        emitToast('MSG-DRV-W01', forceType: NoriMsgType.warning);
      } else {
        emitToast('MSG-DRV-S01', forceType: NoriMsgType.success);
      }
    } else {
      emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    }
    notifyListeners();

    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(() async {
        final ok = await _api.advanceTripStepRemote(
          bookingId: bookingId,
          nextStepUpper: targetStep.code.toUpperCase(),
          gpsServiceKm: updated.kmToday,
          odoKm: odoKm,
          actualTime: effTime,
          locationText: locationText,
          parkingTollFeeVnd: parkingTollFeeVnd,
          acvAirportFeeVnd: acvAirportFeeVnd,
          vetcExVatVnd: vetcExVatVnd,
        );
        if (ok) {
          await refreshFromRemote();
          await loadDailyWorkingReportsHistory();
        }
      }());
    }
    return true;
  }

  /// Strictly computes today's cumulative served trip distance as `Σ (KM cuối - KM đầu)`
  /// across each completed/recorded pickup→dropoff leg, NEVER `max(odoEnd) - min(odoStart)`
  /// and NEVER adding unstarted (`WAITING`/`PICKUP`) afternoon trips' estimated km!
  double totalGpsKmTodayForVehicle(String vehicleId) {
    final todayRep = todayDailyWorkingReportForVehicle(vehicleId);
    if (todayRep != null) {
      if (todayRep['legs'] is List && (todayRep['legs'] as List).isNotEmpty) {
        var repLegsSum = 0;
        for (final rawLeg in todayRep['legs'] as List) {
          if (rawLeg is Map) {
            final los = (rawLeg['odo_start_km'] as num?)?.toInt() ?? 0;
            final loe = (rawLeg['odo_end_km'] as num?)?.toInt() ?? 0;
            if (los > 0 && loe >= los) {
              repLegsSum += (loe - los);
            }
          }
        }
        if (repLegsSum > 0) return repLegsSum.toDouble();
      }
      final repKm = (todayRep['distance_km'] as num?)?.toDouble() ?? 0.0;
      if (repKm > 0) return repKm;
    }

    final legs = sameDayLegsForVehicle(vehicleId);
    final anyRecordedOdo = legs.any((b) => b.hasRecordedOdoPair);
    if (anyRecordedOdo || isLiveMode) {
      var odoSum = 0.0;
      for (final b in legs) {
        if (b.hasRecordedOdoPair) {
          odoSum += b.recordedOdoDeltaKm.toDouble();
        } else if (b.tripStep == TripStep.done && b.kmToday > 0) {
          odoSum += b.kmToday;
        }
      }
      if (odoSum > 0 || anyRecordedOdo) return odoSum;
      final onboardFallback = legs
          .where((b) => b.tripStep == TripStep.onboard && b.odoStartKm <= 0)
          .fold<double>(0, (acc, b) => acc + b.kmToday);
      if (onboardFallback > 0) return onboardFallback;
      return 0.0;
    }

    // Offline simulation / widget-test fallback when no ODO pairs have been recorded yet
    final sum = legs.fold<double>(0, (acc, b) => acc + b.effectiveKm);
    if (sum > 0) return sum;
    final log = todayMileageLogForVehicle(vehicleId);
    return log?.gpsKm ?? 0.0;
  }

  /// Simulate "+ Chạy thêm 15 km" on SCR_DRV_005.
  void simulateAdd15Km() {
    final cur = activeBooking;
    final idx = _bookings.indexWhere((b) => b.id == cur.id);
    if (idx < 0) return;
    final prevTotalKm = totalGpsKmTodayForVehicle(cur.vehicleId);
    _bookings[idx] = _bookings[idx].copyWith(kmToday: cur.kmToday + 15);
    final todayRepIdx = _dailyWorkingReportsHistory.indexWhere(
      (r) =>
          r['report_date']?.toString() == NoriI18n.todayIso &&
          r['vehicle_id']?.toString() == cur.vehicleId,
    );
    if (todayRepIdx >= 0) {
      final prevEnd =
          (_dailyWorkingReportsHistory[todayRepIdx]['odo_end_km'] as num?)
                  ?.toInt() ??
              0;
      final existingLegs = _dailyWorkingReportsHistory[todayRepIdx]['legs'];
      List<dynamic>? updatedLegs;
      if (existingLegs is List && existingLegs.isNotEmpty) {
        updatedLegs = List<dynamic>.from(existingLegs);
        final lastIdx = updatedLegs.length - 1;
        final lastLeg = updatedLegs[lastIdx];
        if (lastLeg is Map) {
          final lOs = (lastLeg['odo_start_km'] as num?)?.toInt() ?? 0;
          final lOe = (lastLeg['odo_end_km'] as num?)?.toInt() ?? lOs;
          if (lOs > 0) {
            updatedLegs[lastIdx] = {
              ...lastLeg,
              'odo_end_km': (lOe >= lOs ? lOe : lOs) + 15,
            };
          }
        }
      }
      _dailyWorkingReportsHistory[todayRepIdx] = {
        ..._dailyWorkingReportsHistory[todayRepIdx],
        'distance_km': (prevTotalKm + 15).round(),
        if (prevEnd > 0) 'odo_end_km': prevEnd + 15,
        'legs': ?updatedLegs,
      };
    }
    _syncDailyMileageForVehicle(cur.vehicleId, cur.cusId);
    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(
        _api.pushGpsTelemetryRemote(
          vehicleId: cur.vehicleId,
          lat: 21.0285 + ((cur.kmToday % 100) * 0.0005),
          lng: 105.8542 + ((cur.kmToday % 100) * 0.0004),
          speedKmh: 45.0,
        ),
      );
      unawaited(_api.simulateKmRemote(bookingId: cur.id, deltaKm: 15.0));
    }
    final contract = contractById(cur.cusId);
    final limit = contract?.limitKm ?? cur.limitKm;
    final total = totalGpsKmTodayForVehicle(cur.vehicleId);
    if (total > limit) {
      emitToast('MSG-DRV-W01', forceType: NoriMsgType.warning);
    } else {
      emitToast('MSG-DRV-S01', forceType: NoriMsgType.success);
    }
  }

  /// Save & confirm daily ODO meter values on SCR_DRV_005.
  /// Returns null on success or an error message string if validation fails.
  String? confirmDailyOdo({
    required int startOdo,
    required int endOdo,
  }) {
    if (endOdo < startOdo) {
      final err = msg('MSG-DRV-E01');
      emitToast('MSG-DRV-E01', forceType: NoriMsgType.error);
      return err;
    }

    final cur = activeBooking;
    final vehIdx = _vehicles.indexWhere((v) => v.id == cur.vehicleId);
    if (vehIdx >= 0) {
      _vehicles[vehIdx] = _vehicles[vehIdx].copyWith(odo: endOdo);
    }

    final odoDistance = (endOdo - startOdo).toDouble();
    final gpsTotal = totalGpsKmTodayForVehicle(cur.vehicleId);
    final recordedKm = odoDistance > 0 ? odoDistance : gpsTotal;

    _syncDailyMileageForVehicle(
      cur.vehicleId,
      cur.cusId,
      overrideKm: recordedKm,
      odoStart: startOdo,
      odoEnd: endOdo,
    );
    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(
        _api.confirmOdoRemote(
          vehicleId: cur.vehicleId,
          endOdoKm: endOdo,
        ),
      );
    }

    final contract = contractById(cur.cusId);
    final limit = contract?.limitKm ?? cur.limitKm;
    if (recordedKm > limit) {
      emitToast('MSG-DRV-W01', forceType: NoriMsgType.warning);
    } else {
      emitToast('MSG-DRV-S01', forceType: NoriMsgType.success);
    }
    return null;
  }

  void _syncDailyMileageForVehicle(
    String vehicleId,
    String cusId, {
    double? overrideKm,
    int? odoStart,
    int? odoEnd,
  }) {
    final total = overrideKm ?? totalGpsKmTodayForVehicle(vehicleId);
    final contract = contractById(cusId);
    final limit = contract?.limitKm ?? 100;
    final rate = contract?.overRate ?? 15000;
    final existingIdx = _mileageLogs.indexWhere(
      (m) => m.date == NoriI18n.todayIso && m.vehicleId == vehicleId,
    );
    if (existingIdx >= 0) {
      final existing = _mileageLogs[existingIdx];
      _mileageLogs[existingIdx] = existing.copyWith(
        gpsKm: total,
        odoStart: odoStart ?? existing.odoStart,
        odoEnd: odoEnd ?? existing.odoEnd,
      );
    } else {
      _mileageLogs.insert(
        0,
        MileageLog(
          id: 'ML-${(_mileageLogs.length + 1).toString().padLeft(2, '0')}',
          date: NoriI18n.todayIso,
          vehicleId: vehicleId,
          driverId: _loggedDriverId,
          cusId: cusId,
          gpsKm: total,
          limitKm: limit,
          overRate: rate,
          odoStart: odoStart,
          odoEnd: odoEnd,
        ),
      );
    }
  }

  MileageLog? todayMileageLogForVehicle(String vehicleId) {
    for (final m in _mileageLogs) {
      if (m.driverId == _loggedDriverId &&
          m.date == NoriI18n.todayIso &&
          m.vehicleId == vehicleId) {
        return m;
      }
    }
    return null;
  }

  // ---------------- Authentication & Settings ----------------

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
        notifyListeners();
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
    notifyListeners();
    return null;
  }

  static String maskIdentifier(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    if (s.contains('@')) {
      final parts = s.split('@');
      final local = parts.first;
      final domain = parts.sublist(1).join('@');
      final prefix = local.length >= 2 ? local.substring(0, 2) : local;
      return '$prefix***@$domain';
    }
    final digits = s.replaceAll(RegExp(r'[\s\-().]'), '');
    if (digits.length >= 7) {
      return '${digits.substring(0, 3)}****${digits.substring(digits.length - 3)}';
    }
    return s;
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
    final masked = maskIdentifier(savedIdent);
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
    notifyListeners();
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
      subtitle: '${drv.name} · ${maskIdentifier(ident)}',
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
    notifyListeners();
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
      notifyListeners();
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
        notifyListeners();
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
      notifyListeners();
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
      notifyListeners();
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
          notifyListeners();
          return null;
        }
      }
      _api.clearDeviceBiometricEnrollment();
      notifyListeners();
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
    notifyListeners();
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
      notifyListeners();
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
    notifyListeners();
  }

  void _detectNewPolledChatMessages(List<ChatMessage> snapMessages) {
    final viewingRoom =
        _currentScreenId == 'SCR_DRV_006' ? _activeChatRoomId : '';
    for (final m in snapMessages) {
      if (m.id.isEmpty || !_seenChatMsgIds.add(m.id)) continue;
      if (m.sender == 'drv') continue;
      if (viewingRoom == m.roomId) {
        if (_soundEnabled && !NoriDriverApiClient.isTestEnv) {
          playAlertSound(isChat: true);
        }
        markChatRoomRead(m.roomId, notify: false);
      } else {
        _localUnreadChatByRoom[m.roomId] =
            (_localUnreadChatByRoom[m.roomId] ?? 0) + 1;
        ChatRoom? hitRoom;
        for (final r in _chatRooms) {
          if (r.id == m.roomId) {
            hitRoom = r;
            break;
          }
        }
        final whoVi = m.sender == 'admin'
            ? 'Admin NORI'
            : (m.senderName.isNotEmpty ? 'Khách ${m.senderName}' : 'Khách hàng');
        final whoJa = m.sender == 'admin'
            ? '管理者 NORI'
            : (m.senderName.isNotEmpty ? '顧客 ${m.senderName}' : '顧客');
        final whoEn = m.sender == 'admin'
            ? 'NORI Admin'
            : (m.senderName.isNotEmpty ? 'Customer ${m.senderName}' : 'Customer');
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'CHAT-${m.id}',
            kind: 'CHAT_MESSAGE',
            severity: 'INFO',
            bookingId: hitRoom?.bookingId ?? '',
            bookingNo: m.roomId,
            titleVi: '💬 Tin nhắn mới từ $whoVi',
            titleJa: '💬 $whoJa からの新着メッセージ',
            titleEn: '💬 New message from $whoEn',
            bodyVi: m.vi,
            bodyJa: m.ja,
            bodyEn: m.en,
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: false,
        );
      }
    }
  }

  // ---------------- 3-Party Auto-Translated Chat ----------------

  void markChatRoomRead(String roomId, {bool notify = true}) {
    if (roomId.isEmpty) return;
    final removed = _localUnreadChatByRoom.remove(roomId);
    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(_api.markChatRoomReadRemote(roomId));
    }
    if (notify && removed != null && removed > 0) {
      notifyListeners();
    }
  }

  int unreadCountForRoom(String roomId) => _localUnreadChatByRoom[roomId] ?? 0;

  String resolveRoomIdForBooking(String bookingId) {
    Booking? bk;
    for (final b in _bookings) {
      if (b.id == bookingId) {
        bk = b;
        break;
      }
    }
    if (bk != null) {
      final uid = bk.userId.trim();
      final paxLow = bk.passenger.trim().toLowerCase();
      if (uid.isNotEmpty) {
        for (final r in _chatRooms) {
          if (r.type == 'trip_group' &&
              r.id.isNotEmpty &&
              r.customerAccountId == uid &&
              (r.driverId.isEmpty || r.driverId == _loggedDriverId)) {
            return r.id;
          }
        }
      }
      for (final r in _chatRooms) {
        if (r.type == 'trip_group' &&
            r.bookingId == bookingId &&
            r.id.isNotEmpty) {
          return r.id;
        }
      }
      if (paxLow.isNotEmpty) {
        for (final r in _chatRooms) {
          if (r.type == 'trip_group' &&
              r.id.isNotEmpty &&
              r.customerLabel.trim().toLowerCase() == paxLow &&
              (r.driverId.isEmpty || r.driverId == _loggedDriverId)) {
            return r.id;
          }
        }
      }
      if ((uid == 'U-C01' || paxLow == 'tanaka kenji') &&
          _loggedDriverId == 'D01') {
        return 'ROOM-TRIP-101';
      }
      if (uid.isNotEmpty && _loggedDriverId.isNotEmpty) {
        return 'ROOM-3P-$uid-$_loggedDriverId';
      }
    } else {
      for (final r in _chatRooms) {
        if (r.bookingId == bookingId && r.id.isNotEmpty) return r.id;
      }
    }
    return roomIdForBooking(bookingId);
  }

  /// Consolidated 3-party chat groups (`Khách hàng · Lái xe · Admin`) —
  /// strictly ONE group per distinct Customer Account paired with this logged-in Driver!
  List<
      ({
        String roomId,
        String customerKey,
        String customerName,
        int tripCount,
        Booking? sampleBooking,
      })> get driverThreePartyGroups {
    final byCustomer = <
        String,
        ({
          String roomId,
          String customerKey,
          String customerName,
          int tripCount,
          Booking? sampleBooking,
        })>{};

    for (final b in driverChatEligibleTrips) {
      final uid = b.userId.trim();
      final pax = b.passenger.trim();
      final key = uid.isNotEmpty ? 'ACC:$uid' : 'PAX:${pax.toLowerCase()}';
      final rmId = resolveRoomIdForBooking(b.id);
      final existing = byCustomer[key];
      if (existing == null) {
        byCustomer[key] = (
          roomId: rmId,
          customerKey: key,
          customerName: pax.isNotEmpty ? pax : uid,
          tripCount: 1,
          sampleBooking: b,
        );
      } else {
        byCustomer[key] = (
          roomId: existing.roomId,
          customerKey: existing.customerKey,
          customerName: existing.customerName,
          tripCount: existing.tripCount + 1,
          sampleBooking: existing.sampleBooking ?? b,
        );
      }
    }

    final coveredRoomIds = byCustomer.values.map((g) => g.roomId).toSet();
    for (final r in driverTripGroupRooms) {
      if (coveredRoomIds.contains(r.id)) continue;
      final uid = r.customerAccountId.trim();
      var pax = r.customerLabel.trim();
      Booking? linkedBk;
      if (r.bookingId.isNotEmpty) {
        for (final b in _bookings) {
          if (b.id == r.bookingId) {
            linkedBk = b;
            if (pax.isEmpty) pax = b.passenger.trim();
            break;
          }
        }
      }
      final key = uid.isNotEmpty
          ? 'ACC:$uid'
          : (pax.isNotEmpty ? 'PAX:${pax.toLowerCase()}' : 'RM:${r.id}');
      if (byCustomer.containsKey(key)) continue;
      coveredRoomIds.add(r.id);
      byCustomer[key] = (
        roomId: r.id,
        customerKey: key,
        customerName: pax.isNotEmpty ? pax : r.title(AppLang.vi),
        tripCount: linkedBk != null ? 1 : 0,
        sampleBooking: linkedBk,
      );
    }

    return byCustomer.values.toList();
  }

  static String roomIdForBooking(String bookingId) {
    final suffix = bookingId.replaceFirst(RegExp(r'^BK-'), '');
    return 'ROOM-TRIP-$suffix';
  }

  String get activeDriverAdminRoomId {
    final drvRooms = _chatRooms.where((r) => r.type == 'drv_admin').toList();
    if (drvRooms.isNotEmpty) {
      final exact = drvRooms
          .where((r) =>
              _loggedDriverId == 'D01'
                  ? r.id == 'ROOM-DRV-ADMIN'
                  : r.id == 'ROOM-DRV-ADMIN-$_loggedDriverId')
          .toList();
      if (exact.isNotEmpty) return exact.first.id;
    }
    return _loggedDriverId == 'D01'
        ? 'ROOM-DRV-ADMIN'
        : 'ROOM-DRV-ADMIN-$_loggedDriverId';
  }

  bool isDriverAdminRoomId(String roomId) {
    return roomId == 'ROOM-DRV-ADMIN' ||
        roomId == activeDriverAdminRoomId ||
        roomId.startsWith('ROOM-DRV-ADMIN-');
  }

  List<ChatRoom> get driverTripGroupRooms {
    return _chatRooms.where((r) {
      if (r.type != 'trip_group' || r.id.isEmpty) return false;
      if (r.bookingId.isNotEmpty) {
        Booking? hit;
        for (final b in _bookings) {
          if (b.id == r.bookingId) {
            hit = b;
            break;
          }
        }
        if (hit != null) {
          return _isOwnAssignedShift(hit) && !hit.isWalkIn;
        }
        if (NoriDriverApiClient.isTestEnv) return false;
      } else if (NoriDriverApiClient.isTestEnv && _loggedDriverId != 'D01') {
        return false;
      }
      return true;
    }).toList();
  }

  List<Booking> get driverChatEligibleTrips {
    final source = NoriDriverApiClient.isTestEnv
        ? todayTripsForCurrentDriver
        : <Booking>[
            ...todayOnlyTripsForCurrentDriver,
            ...upcomingTripsForCurrentDriver,
          ];
    final seen = <String>{};
    final out = <Booking>[];
    for (final b in source) {
      if (!b.isWalkIn && b.id != 'BK-STANDBY' && seen.add(b.id)) {
        out.add(b);
      }
    }
    return out;
  }

  bool get hasDriverTripGroupChat =>
      driverTripGroupRooms.isNotEmpty || driverChatEligibleTrips.isNotEmpty;

  void _syncDriverDefaultBookingAndChatRoom() {
    final trips = todayTripsForCurrentDriver;
    if (trips.isNotEmpty) {
      if (!trips.any((t) => t.id == _selectedBookingId)) {
        _selectedBookingId = trips.first.id;
      }
    } else {
      _selectedBookingId = '';
    }

    if (!hasDriverTripGroupChat) {
      _activeChatRoomId = activeDriverAdminRoomId;
    } else if (_activeChatRoomId.isEmpty ||
        (!isDriverAdminRoomId(_activeChatRoomId) &&
            !driverTripGroupRooms.any((r) => r.id == _activeChatRoomId) &&
            !driverChatEligibleTrips.any(
              (b) => resolveRoomIdForBooking(b.id) == _activeChatRoomId,
            ))) {
      final eligible = driverChatEligibleTrips;
      _activeChatRoomId = eligible.isNotEmpty
          ? resolveRoomIdForBooking(eligible.first.id)
          : driverTripGroupRooms.first.id;
    }
  }

  void selectChatRoom(String roomId) {
    if (!isDriverAdminRoomId(roomId) && !hasDriverTripGroupChat) {
      _activeChatRoomId = activeDriverAdminRoomId;
      emitToast(
        bi(
          '🔒 Chưa có nhóm chat 3 bên nào. Nhóm chỉ mở khi bạn có chuyến xe khách App được phân công.',
          '🔒 現在3者グループチャットはありません。アプリ顧客の配車割当後に開きます。',
          '🔒 No 3-party trip chat group yet. It opens automatically once an app-passenger trip is assigned to you.',
        ),
        forceType: NoriMsgType.warning,
      );
      return;
    }
    _activeChatRoomId = roomId;
    markChatRoomRead(roomId, notify: false);
    notifyListeners();
  }

  List<ChatMessage> _mergeRemoteChatMessages(List<ChatMessage> remoteMsgs) {
    final pendingOpts = _chatMessages
        .where((m) => m.id.startsWith('OPT-CM-'))
        .where(
          (opt) => !remoteMsgs.any(
            (r) =>
                r.roomId == opt.roomId &&
                r.sender == opt.sender &&
                r.originalText == opt.originalText,
          ),
        )
        .toList();
    return <ChatMessage>[...remoteMsgs, ...pendingOpts];
  }

  List<ChatMessage> messagesForRoom(String roomId) {
    final indexed = <(int, ChatMessage)>[];
    var i = 0;
    for (final m in _chatMessages) {
      if (m.roomId == roomId) {
        indexed.add((i, m));
      }
      i++;
    }
    indexed.sort((a, b) {
      final ta = a.$2.createdAtEpochMs;
      final tb = b.$2.createdAtEpochMs;
      if (ta != null && tb != null && ta != tb) {
        return ta.compareTo(tb);
      }
      return a.$1.compareTo(b.$1);
    });
    final sorted = indexed.map((e) => e.$2).toList();
    if (!NoriDriverApiClient.isTestEnv) {
      for (final m in sorted) {
        if (!m.isDriver && m.needsLiveTranslationFor(_lang)) {
          ensureChatMessageTranslated(m);
        }
      }
    }
    return sorted;
  }

  final Set<String> _translatingChatMsgIds = <String>{};

  void ensureChatMessageTranslated(ChatMessage msg) {
    if (_disposed || NoriDriverApiClient.isTestEnv || msg.id.isEmpty) return;
    if (_translatingChatMsgIds.contains(msg.id)) return;
    _translatingChatMsgIds.add(msg.id);
    unawaited(
      NoriI18n.translateMessageRemote(
        msg.originalText,
        fallbackLang: msg.origLang,
      ).then((payload) {
        _translatingChatMsgIds.remove(msg.id);
        if (_disposed || payload == null) return;
        final idx = _chatMessages.indexWhere((m) => m.id == msg.id);
        if (idx < 0) return;
        final cur = _chatMessages[idx];
        _chatMessages[idx] = cur.copyWith(
          origLang: payload.origLang,
          vi: payload.vi,
          ja: payload.ja,
          en: payload.en,
        );
        notifyListeners();
      }),
    );
  }

  void sendDriverChatMessage(String roomId, String rawText) {
    final clean = rawText.trim();
    if (clean.isEmpty || roomId.trim().isEmpty) return;
    if (!isDriverAdminRoomId(roomId) && !hasDriverTripGroupChat) {
      return;
    }

    final translated = NoriI18n.translateMessage(
      clean,
      fallbackLang: _lang.code,
    );
    final utcNow = DateTime.now().toUtc();
    final now = NoriDriverApiClient.isTestEnv
        ? DateTime.now()
        : utcNow.add(const Duration(hours: 7));
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final hhmm = '$hh:$mm';
    final tempId = 'OPT-CM-${DateTime.now().microsecondsSinceEpoch}';

    _chatMessages.add(
      ChatMessage(
        id: tempId,
        roomId: roomId,
        sender: 'drv',
        senderName: currentDriver.name,
        origLang: translated.origLang,
        origText: clean,
        createdAt: NoriDriverApiClient.isTestEnv ? '' : utcNow.toIso8601String(),
        time: hhmm,
        vi: translated.vi,
        ja: translated.ja,
        en: translated.en,
        readByDrvTime: hhmm,
      ),
    );
    markChatRoomRead(roomId, notify: false);
    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(
        _api
            .sendChatMessageRemote(
              roomId: roomId,
              text: clean,
              origLang: translated.origLang,
            )
            .then((dto) {
          if (_disposed) return;
          if (dto == null) {
            _chatMessages.removeWhere((m) => m.id == tempId);
            notifyListeners();
            return;
          }
          final serverId = (dto['id'] ?? '').toString();
          final serverRoomId = (dto['room_id'] ?? roomId).toString();
          final tr = dto['translations'] is Map
              ? Map<String, dynamic>.from(dto['translations'] as Map)
              : <String, dynamic>{};
          if (serverId.isNotEmpty) {
            _seenChatMsgIds.add(serverId);
            final idx = _chatMessages.indexWhere((m) => m.id == tempId);
            final prevOpt = idx >= 0 ? _chatMessages[idx] : null;
            final canonicalMsg = ChatMessage(
              id: serverId,
              roomId: serverRoomId,
              sender: 'drv',
              senderName: (dto['sender_name'] ?? currentDriver.name).toString(),
              origLang: (dto['orig_lang'] ?? translated.origLang).toString(),
              origText: (dto['orig_text'] ?? clean).toString(),
              createdAt:
                  (dto['created_at'] ?? utcNow.toIso8601String()).toString(),
              time: (dto['time'] ?? hhmm).toString(),
              vi: (tr['vi'] ?? translated.vi).toString(),
              ja: (tr['ja'] ?? translated.ja).toString(),
              en: (tr['en'] ?? translated.en).toString(),
              readByDrvTime: (dto['read_by_drv_time'] ?? hhmm).toString(),
              readByCusTime: dto['read_by_cus_time']?.toString() ??
                  prevOpt?.readByCusTime,
              readByAdminTime: dto['read_by_admin_time']?.toString() ??
                  prevOpt?.readByAdminTime,
            );
            if (_chatMessages.any((m) => m.id == serverId)) {
              if (idx >= 0) _chatMessages.removeAt(idx);
            } else if (idx >= 0) {
              _chatMessages[idx] = canonicalMsg;
            } else {
              _chatMessages.add(canonicalMsg);
            }
            notifyListeners();
          }
        }),
      );
    }
    notifyListeners();
  }

  // ===========================================================================
  // Assigned Customer Google Calendar Itinerary & S3 Chat File/HEIC Upload
  // ===========================================================================

  final List<CalendarScheduleItem> _customerCalendarItems =
      <CalendarScheduleItem>[];
  bool _drvCalendarSeededForTests = false;
  bool _uploadingChatFile = false;
  int _uploadingChatBatchIndex = 0;
  int _uploadingChatBatchTotal = 0;

  bool get uploadingChatFile => _uploadingChatFile;
  String get uploadingChatProgressLabel =>
      (_uploadingChatFile && _uploadingChatBatchTotal > 1)
          ? '$_uploadingChatBatchIndex/$_uploadingChatBatchTotal'
          : '';

  void _ensureTestDriverCalendarSeeded() {
    if (_drvCalendarSeededForTests || !NoriDriverApiClient.isTestEnv) return;
    _drvCalendarSeededForTests = true;
    final baseDate =
        DateTime.tryParse(NoriI18n.todayIso) ?? DateTime(2026, 12, 7);
    final mon = baseDate.subtract(Duration(days: baseDate.weekday - 1));
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    _customerCalendarItems.addAll([
      CalendarScheduleItem(
        id: 'CAL-DRV-D01-1',
        ownerAccountId: 'U-C01',
        companyName: 'Sakura Electronics VN',
        contractId: 'C01',
        assignedDriverId: 'D01',
        driverName: 'Nguyễn Văn Hùng',
        driverPhone: '0912345678',
        assignedVehicleId: 'V01',
        plateNo: '29LD-321.10',
        passengerName: 'Tanaka Kenji',
        passengerPhone: '0901234567',
        deptName: 'Ban Giám đốc',
        scheduleDate: fmt(mon),
        startTime: '07:30',
        endTime: '11:45',
        title: 'Đi nhà máy KCN Thăng Long',
        routeText: 'Myrcella Đào Tấn -> KCN Thăng Long',
        mapsUrl:
            'https://www.google.com/maps/dir/?api=1&origin=Myrcella+Dao+Tan&destination=KCN+Thang+Long&travelmode=driving',
        note: 'Đón trước sảnh 07:25',
        colorTag: 'BLUE',
      ),
      CalendarScheduleItem(
        id: 'CAL-DRV-D01-2',
        ownerAccountId: 'U-C01',
        companyName: 'Sakura Electronics VN',
        contractId: 'C01',
        assignedDriverId: 'D01',
        driverName: 'Nguyễn Văn Hùng',
        driverPhone: '0912345678',
        assignedVehicleId: 'V01',
        plateNo: '29LD-321.10',
        passengerName: 'Tanaka Kenji',
        passengerPhone: '0901234567',
        deptName: 'Ban Giám đốc',
        scheduleDate: fmt(mon.add(const Duration(days: 2))),
        startTime: '08:00',
        endTime: '12:00',
        title: 'Khảo sát KCN Yên Phong Bắc Ninh',
        routeText: 'Myrcella Đào Tấn -> KCN Yên Phong (Bắc Ninh)',
        mapsUrl:
            'https://www.google.com/maps/dir/?api=1&origin=Myrcella+Dao+Tan&destination=KCN+Yen+Phong&travelmode=driving',
        note: 'Kiểm tra kho ngoại quan',
        colorTag: 'VIOLET',
      ),
    ]);
  }

  List<CalendarScheduleItem> get assignedCustomerCalendar {
    _ensureTestDriverCalendarSeeded();
    final did = currentDriver.id;
    final list = _customerCalendarItems
        .where((s) =>
            s.status != 'CANCELLED' &&
            (s.assignedDriverId.isEmpty || s.assignedDriverId == did))
        .toList()
      ..sort((a, b) {
        final c = a.scheduleDate.compareTo(b.scheduleDate);
        if (c != 0) return c;
        return a.startTime.compareTo(b.startTime);
      });
    return list;
  }

  Future<void> loadAssignedCustomerCalendar({String? from, String? to}) async {
    if (NoriDriverApiClient.isTestEnv) {
      _ensureTestDriverCalendarSeeded();
      notifyListeners();
      return;
    }
    if (!_api.hasSessionCredentials || _disposed) return;
    final items =
        await _api.fetchAssignedCustomerCalendar(from: from, to: to);
    if (items == null || _disposed) return;
    _customerCalendarItems
      ..clear()
      ..addAll(items);
    notifyListeners();
  }

  String buildChatAttachmentUrl(String relPath) =>
      _api.buildAttachmentUrl(relPath);

  Future<bool> pickAndSendChatAttachment({
    required String roomId,
    String caption = '',
  }) async {
    if (_uploadingChatFile || roomId.trim().isEmpty) return false;
    final pickedList = await pickPlatformChatFiles();
    if (pickedList.isEmpty) return false;

    const allowedExts = {
      'xlsx',
      'xls',
      'csv',
      'docx',
      'doc',
      'pdf',
      'jpg',
      'jpeg',
      'png',
      'webp',
      'gif',
      'heic',
      'heif',
    };
    final validFiles =
        <({String fileName, String contentType, String dataBase64, String ext})>[];
    for (final picked in pickedList) {
      final ext = picked.fileName.contains('.')
          ? picked.fileName.split('.').last.toLowerCase()
          : '';
      if (!allowedExts.contains(ext)) {
        emitToast(
          bi(
            'Chỉ hỗ trợ gửi file Excel, Word, PDF và Ảnh (bao gồm HEIC iPhone).',
            'Excel・Word・PDF・画像（iPhone HEIC含む）のみ送信できます。',
            'Only Excel, Word, PDF, and Images (incl. iPhone HEIC) are supported.',
          ),
          forceType: NoriMsgType.error,
        );
        continue;
      }
      validFiles.add((
        fileName: picked.fileName,
        contentType: picked.contentType,
        dataBase64: picked.dataBase64,
        ext: ext,
      ));
    }
    if (validFiles.isEmpty) return false;

    _uploadingChatFile = true;
    _uploadingChatBatchTotal = validFiles.length;
    _uploadingChatBatchIndex = 0;
    notifyListeners();
    var sentCount = 0;
    try {
      for (var i = 0; i < validFiles.length; i++) {
        final item = validFiles[i];
        _uploadingChatBatchIndex = i + 1;
        notifyListeners();
        final itemCaption = (i == 0 && caption.trim().isNotEmpty)
            ? caption.trim()
            : '';

        if (!NoriDriverApiClient.isTestEnv && _api.hasSessionCredentials) {
          final res = await _api.uploadChatAttachment(
            roomId: roomId,
            fileName: item.fileName,
            contentType: item.contentType,
            dataBase64: item.dataBase64,
            caption: itemCaption.isNotEmpty ? itemCaption : null,
            origLang: lang.code,
          );
          if (res.ok && res.data != null) {
            final msg = res.data!;
            _seenChatMsgIds.add(msg.id);
            if (!_chatMessages.any((m) => m.id == msg.id)) {
              _chatMessages.add(msg);
            }
            sentCount++;
            notifyListeners();
          }
          continue;
        }

        final cat = switch (item.ext) {
          'xlsx' || 'xls' || 'csv' => 'EXCEL',
          'docx' || 'doc' => 'WORD',
          'pdf' => 'PDF',
          _ => 'IMAGE',
        };
        final isHeic = item.ext == 'heic' || item.ext == 'heif';
        final att = ChatAttachment(
          id: 'ATT-DRV-${_chatMessages.length + 1}',
          fileName: item.fileName,
          fileExt: item.ext,
          contentType: isHeic ? 'image/heic' : item.contentType,
          category: cat,
          sizeBytes: (item.dataBase64.length * 3) ~/ 4,
          storageBackend: 'S3',
          s3Key: 'chat-attachments/2026/12/$roomId/${item.fileName}',
          downloadPath: '/chat/attachments/ATT-DRV-${_chatMessages.length + 1}/download',
          previewPath: (cat == 'IMAGE' && !isHeic)
              ? '/chat/attachments/ATT-DRV-${_chatMessages.length + 1}/preview'
              : null,
          isHeic: isHeic,
        );
        final textVi =
            itemCaption.isNotEmpty ? itemCaption : '📎 Đã gửi tệp: ${item.fileName}';
        final textJa =
            itemCaption.isNotEmpty ? itemCaption : '📎 ファイルを送信: ${item.fileName}';
        final textEn =
            itemCaption.isNotEmpty ? itemCaption : '📎 Sent file: ${item.fileName}';
        _chatMessages.add(
          ChatMessage(
            id: 'CM-DRV-ATT-${_chatMessages.length + 1}',
            roomId: roomId,
            sender: 'drv',
            senderName: currentDriver.name,
            origLang: lang.code,
            origText: textVi,
            createdAt: DateTime.now().toUtc().toIso8601String(),
            time: '10:36',
            vi: textVi,
            ja: textJa,
            en: textEn,
            attachment: att,
            readByDrvTime: '10:36',
          ),
        );
        sentCount++;
        notifyListeners();
      }

      if (sentCount == 0) {
        emitToast(
          bi(
            'Không thể tải tệp lên S3.',
            'S3へのアップロードに失敗しました。',
            'Failed to upload file to S3.',
          ),
          forceType: NoriMsgType.error,
        );
        return false;
      }
      return true;
    } finally {
      _uploadingChatFile = false;
      _uploadingChatBatchIndex = 0;
      _uploadingChatBatchTotal = 0;
      notifyListeners();
    }
  }
}
