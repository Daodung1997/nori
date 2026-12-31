import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../models/nori_models.dart';
import '../repositories/driver_repository.dart';
import '../services/nori_driver_api_client.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';

part 'driver_store_auth_checkin.dart';
part 'driver_store_trip_execution.dart';
part 'driver_store_reports_chat.dart';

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

/// 3-tier UI scale mode (Standard 1.0x, Senior 1.12x, Extra Large 1.344x = 1.2x Senior).
enum NoriDriverUiScaleMode {
  standard('0', 1.0),
  senior('1', 1.12),
  extraLarge('2', 1.344);

  const NoriDriverUiScaleMode(this.storageCode, this.textScaleFactor);

  final String storageCode;
  final double textScaleFactor;

  bool get isSenior => this != NoriDriverUiScaleMode.standard;
  bool get isExtraLarge => this == NoriDriverUiScaleMode.extraLarge;

  static NoriDriverUiScaleMode fromStorage(String? raw) {
    switch (raw?.trim()) {
      case '2':
      case 'extra_large':
      case 'xl':
        return NoriDriverUiScaleMode.extraLarge;
      case '1':
      case 'true':
      case 'senior':
        return NoriDriverUiScaleMode.senior;
      default:
        return NoriDriverUiScaleMode.standard;
    }
  }
}

class DriverStore extends ChangeNotifier {
  void _notifyStore() => notifyListeners();

  DriverStore({
    DriverRepository? repository,
    NoriDriverApiClient? apiClient,
    this.forceLiveMode,
    this.enableStartupSplashForTest = false,
  })  : _repository = repository ?? MockDriverRepository(),
        _api = apiClient ?? NoriDriverApiClient() {
    _bootstrapDriverStore();
  }

  final DriverRepository _repository;

  final NoriDriverApiClient _api;

  final bool? forceLiveMode;

  final bool enableStartupSplashForTest;

  bool _disposed = false;

  bool _isCheckingInitialSession = false;

  String _startupStage = 'checking';

  bool get isCheckingInitialSession => _isCheckingInitialSession;

  String get startupStage => _startupStage;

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

  // --- 3-Tier Display Size Mode (Standard / Senior / Extra Large 1.2x Senior) ---
  NoriDriverUiScaleMode _uiScaleMode = NoriDriverUiScaleMode.standard;

  NoriDriverUiScaleMode get uiScaleMode => _uiScaleMode;
  double get uiTextScaleFactor => _uiScaleMode.textScaleFactor;
  bool get seniorUiMode => _uiScaleMode.isSenior;
  bool get extraLargeUiMode => _uiScaleMode.isExtraLarge;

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

  bool _screenDeltaInFlight = false;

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

  static String roomIdForBooking(String bookingId) {
    final suffix = bookingId.replaceFirst(RegExp(r'^BK-'), '');
    return 'ROOM-TRIP-$suffix';
  }

  final Set<String> _translatingChatMsgIds = <String>{};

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
}

extension DriverStoreCoreExt on DriverStore {
  void _bootstrapDriverStore() {
    _api.onSessionExpired = _handleRemoteSessionExpired;
    _api.onTokenRefreshed = NoriRouteMapEngine.setGatewayAuthToken;
    NoriRouteMapEngine.setGatewayAuthToken(_api.authToken);
    _loadPersistedTtsSettings();
    if (!isLiveMode) {
      if (_api.httpTransportOverride == null) {
        _api.clearDeviceBiometricEnrollment();
      }
      _applySnapshot(_repository.loadInitialSnapshot());
      if (enableStartupSplashForTest) {
        _isCheckingInitialSession = true;
        _startupStage = 'checking';
        unawaited(initRemoteSync());
      }
    } else {
      _isCheckingInitialSession = true;
      _startupStage = 'checking';
      _loggedDriverId = readLocalKV('nori_drv_driver_id') ?? '';
      _selectedBookingId = '';
      _activeChatRoomId = '';
      _pendingResetEmail = '';
      if (!NoriDriverApiClient.isTestEnv) {
        unawaited(
          NoriRouteMapEngine.syncMapModeFromBackend(
            baseUrlOverride: _api.activeBaseUrl,
          ),
        );
      }
      unawaited(initRemoteSync());
    }
  }

  void _loadPersistedTtsSettings() {
    if (NoriDriverApiClient.isTestEnv) return;
    _uiScaleMode = NoriDriverUiScaleMode.fromStorage(
      readLocalKV('nori_drv_senior_ui'),
    );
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
    _notifyStore();
  }

  void setTtsVoiceMode(String mode) {
    if (!const {'auto', 'ui', 'vi', 'ja', 'en'}.contains(mode)) return;
    if (_ttsVoiceMode == mode) return;
    _ttsVoiceMode = mode;
    writeLocalKV('nori_drv_tts_voice_mode', mode);
    _notifyStore();
  }

  void setTtsSpeechRate(double rate) {
    final clamped = rate.clamp(0.75, 1.25).toDouble();
    if ((_ttsSpeechRate - clamped).abs() < 0.01) return;
    _ttsSpeechRate = clamped;
    writeLocalKV('nori_drv_tts_rate', clamped.toStringAsFixed(2));
    _notifyStore();
  }

  void setTtsAutoSpeakQuickSelect(bool value) {
    if (_ttsAutoSpeakQuickSelect == value) return;
    _ttsAutoSpeakQuickSelect = value;
    writeLocalKV('nori_drv_tts_auto_select', value ? '1' : '0');
    _notifyStore();
  }

  void setTtsAutoReadIncoming(bool value) {
    if (_ttsAutoReadIncoming == value) return;
    _ttsAutoReadIncoming = value;
    writeLocalKV('nori_drv_tts_auto_incoming', value ? '1' : '0');
    _notifyStore();
  }

  void setUiScaleMode(NoriDriverUiScaleMode mode) {
    if (_uiScaleMode == mode) return;
    _uiScaleMode = mode;
    writeLocalKV('nori_drv_senior_ui', mode.storageCode);
    if (isLiveMode && _api.hasSessionCredentials) {
      unawaited(_api.updateSettings(seniorUiMode: mode.isSenior));
    }
    emitToast(
      switch (mode) {
        NoriDriverUiScaleMode.standard => bi(
            'Đã chuyển về giao diện kích thước tiêu chuẩn (1.0×).',
            '標準サイズUI（1.0×）に切り替えました。',
            'Switched to Standard UI size (1.0×).',
          ),
        NoriDriverUiScaleMode.senior => bi(
            '👓 Đã bật Chế độ Người lớn tuổi: Menu & nút bấm lớn (1.12×).',
            '👓 シニア向けモード（1.12×）を有効にしました。',
            '👓 Senior UI Mode enabled (1.12×).',
          ),
        NoriDriverUiScaleMode.extraLarge => bi(
            '🔍 Đã bật Chế độ Siêu lớn (+20% so với Người lớn tuổi · 1.34×).',
            '🔍 特大サイズモード（シニアの1.2倍 · 1.34×）を有効にしました。',
            '🔍 Extra Large UI Mode enabled (1.2× Senior · 1.34×).',
          ),
      },
      forceType: NoriMsgType.success,
    );
  }

  void setSeniorUiMode(bool value) {
    setUiScaleMode(
      value ? NoriDriverUiScaleMode.senior : NoriDriverUiScaleMode.standard,
    );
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
      _notifyStore();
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
        _notifyStore();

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
    _notifyStore();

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
    _notifyStore();
  }

  void toggleAlertSound() {
    _soundEnabled = !_soundEnabled;
    if (_soundEnabled && !NoriDriverApiClient.isTestEnv) {
      playAlertSound(isChat: true);
    }
    _notifyStore();
  }

  String _currentVnHhMm() {
    final vn = DateTime.now().toUtc().add(const Duration(hours: 7));
    return '${vn.hour.toString().padLeft(2, '0')}:${vn.minute.toString().padLeft(2, '0')}';
  }

  Future<void> initRemoteSync() async {
    final minFloor = Duration(
      milliseconds: NoriDriverApiClient.isTestEnv ? 80 : 620,
    );
    final bootWatch = Stopwatch()..start();
    var showDailyRolloverToast = false;

    try {
      _startupStage = 'checking';
      final expiredDailyOnBoot = _api.consumeDailyBoundaryExpiryNotice();
      if (expiredDailyOnBoot ||
          _api.enforceDailyReLoginBoundary(notify: false)) {
        _api.consumeDailyBoundaryExpiryNotice();
        _loggedDriverId = '';
        _currentScreenId = 'SCR_DRV_001';
        showDailyRolloverToast = expiredDailyOnBoot;
        return;
      }

      final savedDrvId = readLocalKV('nori_drv_driver_id');
      if (savedDrvId != null && savedDrvId.isNotEmpty) {
        _loggedDriverId = savedDrvId;
      }

      final hasActiveSession =
          readLocalKV('nori_drv_active_session') == '1' &&
              _api.hasSessionCredentials;
      if (!hasActiveSession) {
        _currentScreenId = 'SCR_DRV_001';
        return;
      }

      _startupStage = 'verifying';
      if (!_disposed) _notifyStore();

      final meRes = await _api.fetchMeRemote();
      if (_disposed) return;
      if (!meRes.ok || meRes.data == null) {
        if (meRes.statusCode == 401 || meRes.statusCode == 403) {
          _api.forceExpireSession(notify: false);
        }
        if (isLiveMode) {
          _resetInMemoryDriverSession();
        }
        _currentScreenId = 'SCR_DRV_001';
        return;
      }

      final accMap = meRes.data!['account'] is Map
          ? Map<String, dynamic>.from(meRes.data!['account'] as Map)
          : Map<String, dynamic>.from(meRes.data!);
      final meDrvId = accMap['driver_id']?.toString().trim() ?? '';
      if (meDrvId.isNotEmpty) {
        _loggedDriverId = meDrvId;
      }
      final meLang = accMap['ui_lang']?.toString().trim() ?? '';
      if (meLang.isNotEmpty) {
        _lang = AppLang.fromCode(meLang);
      }

      if (_loggedDriverId.isEmpty) {
        _currentScreenId = 'SCR_DRV_001';
        return;
      }

      _startupStage = 'syncing';
      if (!_disposed) _notifyStore();

      final epoch = ++_sessionEpoch;
      await _hydrateAuthenticatedDriverSession(epoch: epoch);
      if (_disposed || epoch != _sessionEpoch) return;

      if (_api.hasSessionCredentials) {
        _syncDriverDefaultBookingAndChatRoom();
        _currentScreenId = 'SCR_DRV_004';
        if (!NoriDriverApiClient.isTestEnv) {
          _startLiveRealtimeSync();
        }
      } else {
        _currentScreenId = 'SCR_DRV_001';
      }
    } finally {
      final elapsed = bootWatch.elapsed;
      if (elapsed < minFloor && !_disposed) {
        await Future<void>.delayed(minFloor - elapsed);
      }
      if (!_disposed) {
        _isCheckingInitialSession = false;
        if (showDailyRolloverToast) {
          emitToast(
            bi(
              '🔒 Phiên làm việc ngày mới: Vui lòng đăng nhập lại (1 lần/ngày) để bảo mật tài khoản.',
              '🔒 日次セキュリティ確認：新しい日付になったため、1日1回の再ログインをお願いします。',
              '🔒 Daily Security Check: Please sign in once for the new day to protect your account.',
            ),
            forceType: NoriMsgType.warning,
          );
        } else {
          _notifyStore();
        }
      }
    }
  }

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
        screen: DriverStore._screenSyncCode(targetScr),
        collection: collection,
      );
      if (_disposed || epoch != _sessionEpoch || delta == null) return;

      _applyScreenDeltaMap(delta, detectDiffs: detectDiffs);
      _notifyStore();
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
      _notifyStore();
    } finally {
      _syncInFlight = false;
    }
  }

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
    _notifyStore();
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
      _notifyStore();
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
    _notifyStore();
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
            _notifyStore();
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
}
