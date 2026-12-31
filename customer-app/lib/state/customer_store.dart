import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/models.dart';
import '../repositories/customer_repository.dart';
import '../services/nori_api_client.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';

part 'customer_store_auth_session.dart';
part 'customer_store_bookings_trips.dart';
part 'customer_store_calendar_plans.dart';
part 'customer_store_chat_notifs.dart';

class ToastEvent {
  const ToastEvent({
    required this.message,
    required this.type,
    required this.timestamp,
  });

  final String message;
  final NoriMsgType type;
  final int timestamp;
}

class ConflictSlot {
  const ConflictSlot({
    required this.start,
    required this.end,
    required this.label,
  });

  final String start;
  final String end;
  final String label;
}

class AuthOutcome {
  const AuthOutcome({
    required this.ok,
    this.msgId,
    this.isWarning = false,
    this.fieldTri,
  });

  final bool ok;
  final String? msgId;
  final bool isWarning;
  final List<String>? fieldTri;
}

/// Reactive state container managing language, current screen navigation,
/// logged-in customer profile, bookings, member approvals, monthly off calendar,
/// mileage logs, and 3-party auto-translated chat.
/// 3-tier UI scale mode (Standard 1.0x, Senior 1.12x, Extra Large 1.344x = 1.2x Senior).
enum NoriUiScaleMode {
  standard('0', 1.0),
  senior('1', 1.12),
  extraLarge('2', 1.344);

  const NoriUiScaleMode(this.storageCode, this.textScaleFactor);

  final String storageCode;
  final double textScaleFactor;

  bool get isSenior => this != NoriUiScaleMode.standard;
  bool get isExtraLarge => this == NoriUiScaleMode.extraLarge;

  static NoriUiScaleMode fromStorage(String? raw) {
    switch (raw?.trim()) {
      case '2':
      case 'extra_large':
      case 'xl':
        return NoriUiScaleMode.extraLarge;
      case '1':
      case 'true':
      case 'senior':
        return NoriUiScaleMode.senior;
      default:
        return NoriUiScaleMode.standard;
    }
  }
}

class CustomerStore extends ChangeNotifier {
  void _notifyStore() => notifyListeners();

  CustomerStore({
    CustomerRepository? repository,
    NoriCustomerApiClient? apiClient,
    this.enableStartupSplashForTest = false,
  })  : _repository = repository ?? MockCustomerRepository(),
        _api = apiClient ?? NoriCustomerApiClient() {
    _bootstrapCustomerStore();
  }

  final CustomerRepository _repository;

  final NoriCustomerApiClient _api;

  final bool enableStartupSplashForTest;

  bool _disposed = false;

  bool _isCheckingInitialSession = false;

  String _startupStage = 'checking';

  int _remoteSyncEpoch = 0;

  final Set<String> _submittingApprovalIds = <String>{};

  bool get isCheckingInitialSession => _isCheckingInitialSession;

  String get startupStage => _startupStage;

  bool isApprovalSubmitting(String id) => _submittingApprovalIds.contains(id);

  AppLang _lang = AppLang.vi;

  CustomerScreenId _currentScreen = CustomerScreenId.scrCus001;

  CustomerScreenId _previousScreen = CustomerScreenId.scrCus005;

  late String _today;

  late List<Vehicle> _vehicles;

  late List<Driver> _drivers;

  late List<CustomerCompanyProfile> _companyProfiles;

  late List<UserProfile> _users;

  late List<CustomerContract> _contracts;

  late List<Booking> _bookings;

  late List<MonthlyOffItem> _monthlyOffPool;

  late List<MemberRequest> _memberRequests;

  late List<MileageLog> _mileageLogs;

  late List<ChatRoom> _chatRooms;

  List<ChatMessage> _chatMessages = <ChatMessage>[];

  late List<SubReminder> _subReminders;

  List<AppNotificationItem> _appNotifications = <AppNotificationItem>[];

  late UserProfile _currentUser;

  String _activeHomeBookingId = 'BK-101';

  int _gpsPosStep = 0;

  String _resetTargetEmail = 'tanaka@sakura-vn.co.jp';

  bool _resetOtpSent = false;

  ToastEvent? _latestToast;

  AppNotificationItem? _activePushBanner;

  Timer? _pushBannerTimer;

  Timer? _livePollTimer;

  bool _syncInFlight = false;

  bool _hasCompletedInitialRemoteSync = false;

  Map<String, Booking> _prevRemoteBookings = <String, Booking>{};

  final Set<String> _alertedNotifKeys = <String>{};

  final Set<String> _locallyReadNotifIds = <String>{};

  final Set<String> _seenChatMsgIds = <String>{};

  final Map<String, int> _localUnreadChatByRoom = <String, int>{};

  bool _chatSupportTabSelected = false;

  String _selectedTripChatRoomId = '';

  bool _explicitScenarioSet = false;

  bool _showPostLoginBiometricPrompt = false;

  final Set<String> _dismissedBioPromptUserIds = <String>{};

  String? _pendingFocusBookingId;

  static String resolveLiveTodayIso() {
    if (NoriCustomerApiClient.isTestEnv) {
      return MockCustomerRepository.seedToday;
    }
    final vn = DateTime.now().toUtc().add(const Duration(hours: 7));
    final y = vn.year.toString().padLeft(4, '0');
    final m = vn.month.toString().padLeft(2, '0');
    final d = vn.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static bool _isBookingActiveOnDate(Booking b, String iso) {
    final effEnd = b.endDate.isNotEmpty ? b.endDate : b.date;
    return b.date.compareTo(iso) <= 0 && effEnd.compareTo(iso) >= 0;
  }

  // Getters
  AppLang get lang => _lang;

  CustomerScreenId get currentScreen => _currentScreen;

  CustomerScreenId get previousScreen => _previousScreen;

  String get today => _today;

  List<Vehicle> get vehicles => List.unmodifiable(_vehicles);

  List<Driver> get drivers => List.unmodifiable(_drivers);

  List<CustomerCompanyProfile> get companyProfiles =>
      List.unmodifiable(_companyProfiles);

  List<UserProfile> get users => List.unmodifiable(_users);

  List<CustomerContract> get contracts => List.unmodifiable(_contracts);

  List<Booking> get bookings => List.unmodifiable(_bookings);

  List<MonthlyOffItem> get monthlyOffPool => List.unmodifiable(_monthlyOffPool);

  List<MemberRequest> get memberRequests => List.unmodifiable(_memberRequests);

  List<MileageLog> get mileageLogs => List.unmodifiable(_mileageLogs);

  List<ChatRoom> get chatRooms => List.unmodifiable(_chatRooms);

  List<ChatMessage> get chatMessages => List.unmodifiable(_chatMessages);

  List<SubReminder> get subReminders => List.unmodifiable(_subReminders);

  List<AppNotificationItem> get appNotifications =>
      List.unmodifiable(_appNotifications);

  int get unreadNotificationsCount =>
      _appNotifications.where((n) => !n.isRead).length;

  AppNotificationItem? get activePushBanner => _activePushBanner;

  bool get chatSupportTabSelected =>
      !hasTripGroupChat ? true : _chatSupportTabSelected;

  int get unreadChatMessagesCount =>
      _localUnreadChatByRoom.values.fold<int>(0, (sum, c) => sum + c);

  bool _soundEnabled = true;

  bool get soundEnabled => _soundEnabled;

  // --- 3-Tier Display Size Mode (Standard / Senior / Extra Large 1.2x Senior) ---
  NoriUiScaleMode _uiScaleMode = NoriUiScaleMode.standard;

  NoriUiScaleMode get uiScaleMode => _uiScaleMode;
  double get uiTextScaleFactor => _uiScaleMode.textScaleFactor;
  bool get seniorUiMode => _uiScaleMode.isSenior;
  bool get extraLargeUiMode => _uiScaleMode.isExtraLarge;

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

  String _activeTtsLangCode = 'vi';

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

  String get currentVnHhMm => _currentVnHhMm();

  UserProfile get currentUser => _currentUser;

  String get activeHomeBookingId => _activeHomeBookingId;

  int get gpsPosStep => _gpsPosStep;

  String get resetTargetEmail => _resetTargetEmail;

  bool get resetOtpSent => _resetOtpSent;

  ToastEvent? get latestToast => _latestToast;

  bool get apiOnline => _api.isOnline;

  NoriCustomerApiClient get apiClient => _api;

  @override
  void dispose() {
    _disposed = true;
    stopTtsPhrase();
    _livePollTimer?.cancel();
    _pushBannerTimer?.cancel();
    _api.dispose();
    super.dispose();
  }

  static String _screenSyncCode(CustomerScreenId scr) {
    switch (scr) {
      case CustomerScreenId.scrCus005:
        return 'cus_home';
      case CustomerScreenId.scrCus006:
        return 'cus_booking';
      case CustomerScreenId.scrCus007:
        return 'cus_history';
      case CustomerScreenId.scrCus008:
        return 'cus_approvals';
      case CustomerScreenId.scrCus009:
        return 'cus_chat';
      case CustomerScreenId.scrCus010:
        return 'cus_settings';
      default:
        return 'cus_home';
    }
  }

  bool _screenDeltaInFlight = false;

  // Validation helpers
  static String normPhone(String raw) =>
      raw.replaceAll(RegExp(r'[\s\-().]'), '').trim();

  static String normEmail(String raw) => raw.trim().toLowerCase();

  static final RegExp emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  static final RegExp phoneRegex = RegExp(r'^\d{9,11}$');

  static bool isValidPassword(String pw) {
    if (pw.length < 8 || pw.length > 64) return false;
    if (RegExp(r'\s').hasMatch(pw)) return false;
    if (!RegExp(r'[A-Za-z]').hasMatch(pw)) return false;
    if (!RegExp(r'\d').hasMatch(pw)) return false;
    return true;
  }

  static bool isValidOtp(String otp) {
    final clean = otp.trim();
    return clean == '123456' || clean == '682419';
  }

  // SCR_CUS_001 Authentication & Explicit Biometric Enrollment Lifecycle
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
    final digits = normPhone(s);
    if (digits.length >= 7) {
      return '${digits.substring(0, 3)}****${digits.substring(digits.length - 3)}';
    }
    return s;
  }

  static String _normRouteCompareKey(String raw) {
    final base = raw.split('(').first.trim().toLowerCase();
    return base
        .replaceAll('→', '->')
        .replaceAll(RegExp(r'\s*->\s*'), '->')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  final Set<String> _translatingChatMsgIds = <String>{};

  final List<CalendarScheduleItem> _calendarSchedules = <CalendarScheduleItem>[];

  final List<DriverBusySlot> _driverBusySlots = <DriverBusySlot>[];

  AssignedCalendarDriver? _remoteAssignedDriver;

  bool _calendarSeededForTests = false;

  bool _uploadingChatFile = false;

  int _uploadingChatBatchIndex = 0;

  int _uploadingChatBatchTotal = 0;

  bool get uploadingChatFile => _uploadingChatFile;

  String get uploadingChatProgressLabel =>
      (_uploadingChatFile && _uploadingChatBatchTotal > 1)
          ? '$_uploadingChatBatchIndex/$_uploadingChatBatchTotal'
          : '';

  static int _clockToMin(String hhmm) {
    final p = hhmm.trim().split(':');
    final h = int.tryParse(p.first) ?? 0;
    final m = p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0;
    return h * 60 + m;
  }
}

extension CustomerStoreCoreExt on CustomerStore {
  void _bootstrapCustomerStore() {
    _api.onSessionExpired = _handleRemoteSessionExpired;
    _api.onTokenRefreshed = NoriRouteMapEngine.setGatewayAuthToken;
    NoriRouteMapEngine.setGatewayAuthToken(_api.authToken);
    if (NoriCustomerApiClient.isTestEnv && _api.httpTransportOverride == null) {
      _api.clearDeviceBiometricEnrollment();
    }
    _loadPersistedTtsSettings();
    _applySnapshot(_repository.loadInitialData());
    if (!NoriCustomerApiClient.isTestEnv || enableStartupSplashForTest) {
      _isCheckingInitialSession = true;
      _startupStage = 'checking';
      if (!NoriCustomerApiClient.isTestEnv) {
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
    if (NoriCustomerApiClient.isTestEnv) return;
    _uiScaleMode = NoriUiScaleMode.fromStorage(readLocalKV('nori_cus_senior_ui'));
    final en = readLocalKV('nori_cus_tts_enabled');
    if (en != null) _ttsEnabled = en != '0';
    final mode = readLocalKV('nori_cus_tts_voice_mode');
    if (mode != null &&
        const {'auto', 'ui', 'vi', 'ja', 'en'}.contains(mode)) {
      _ttsVoiceMode = mode;
    }
    final rateRaw = double.tryParse(readLocalKV('nori_cus_tts_rate') ?? '');
    if (rateRaw != null && rateRaw >= 0.7 && rateRaw <= 1.35) {
      _ttsSpeechRate = rateRaw;
    }
    _ttsAutoSpeakQuickSelect = readLocalKV('nori_cus_tts_auto_select') == '1';
    _ttsAutoReadIncoming = readLocalKV('nori_cus_tts_auto_incoming') == '1';
  }

  void setTtsEnabled(bool value) {
    if (_ttsEnabled == value) return;
    _ttsEnabled = value;
    if (!value) {
      stopSpeakingChat(notify: false);
    }
    writeLocalKV('nori_cus_tts_enabled', value ? '1' : '0');
    _notifyStore();
  }

  void setUiScaleMode(NoriUiScaleMode mode) {
    if (_uiScaleMode == mode) return;
    _uiScaleMode = mode;
    writeLocalKV('nori_cus_senior_ui', mode.storageCode);
    if (_api.hasSessionCredentials) {
      unawaited(_api.updateSettings(seniorUiMode: mode.isSenior));
    }
    emitToast(
      switch (mode) {
        NoriUiScaleMode.standard => tr(
            'Đã chuyển về giao diện kích thước tiêu chuẩn (1.0×).',
            '標準サイズUI（1.0×）に切り替えました。',
            'Switched to Standard UI size (1.0×).',
          ),
        NoriUiScaleMode.senior => tr(
            '👓 Đã bật Chế độ Người lớn tuổi: Menu & nút bấm lớn (1.12×).',
            '👓 シニア向けモード（1.12×）を有効にしました。',
            '👓 Senior UI Mode enabled (1.12×).',
          ),
        NoriUiScaleMode.extraLarge => tr(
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
      value ? NoriUiScaleMode.senior : NoriUiScaleMode.standard,
    );
  }

  void setTtsVoiceMode(String mode) {
    if (!const {'auto', 'ui', 'vi', 'ja', 'en'}.contains(mode)) return;
    if (_ttsVoiceMode == mode) return;
    _ttsVoiceMode = mode;
    writeLocalKV('nori_cus_tts_voice_mode', mode);
    _notifyStore();
  }

  void setTtsSpeechRate(double rate) {
    final clamped = rate.clamp(0.75, 1.25).toDouble();
    if ((_ttsSpeechRate - clamped).abs() < 0.01) return;
    _ttsSpeechRate = clamped;
    writeLocalKV('nori_cus_tts_rate', clamped.toStringAsFixed(2));
    _notifyStore();
  }

  void setTtsAutoSpeakQuickSelect(bool value) {
    if (_ttsAutoSpeakQuickSelect == value) return;
    _ttsAutoSpeakQuickSelect = value;
    writeLocalKV('nori_cus_tts_auto_select', value ? '1' : '0');
    _notifyStore();
  }

  void setTtsAutoReadIncoming(bool value) {
    if (_ttsAutoReadIncoming == value) return;
    _ttsAutoReadIncoming = value;
    writeLocalKV('nori_cus_tts_auto_incoming', value ? '1' : '0');
    _notifyStore();
  }

  /// Resolves the target spoken language for composer / quick-select speech.
  /// In `auto` mode on Customer App, detects the assigned driver's language
  /// (from live chat messages or `Driver.appLang`, defaulting to `vi`) so any
  /// phrase selected/typed in VI, JA, or EN is spoken in the driver's language.
  String resolveComposerTtsLang({
    bool isSupportRoom = false,
    String? driverId,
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
        if (isSupportRoom) {
          final supRoom = activeSupportChatRoomId;
          if (supRoom.isNotEmpty) {
            final msgs = messagesForRoom(supRoom);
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
        final roomId = activeTripChatRoomId;
        if (roomId.isNotEmpty) {
          final msgs = messagesForRoom(roomId);
          for (var i = msgs.length - 1; i >= 0; i--) {
            if (msgs[i].sender == 'drv') {
              final dl = msgs[i].effectiveOrigLang.toLowerCase();
              if (dl == 'vi' || dl == 'ja' || dl == 'en') return dl;
              break;
            }
          }
        }
        final effDrvId = (driverId != null && driverId.isNotEmpty)
            ? driverId
            : (hasTodayTrip ? activeHomeBooking.driverId : '');
        if (effDrvId.isNotEmpty) {
          final drv = driverById(effDrvId);
          final drvLang = (drv?.appLang ?? '').trim().toLowerCase();
          if (drvLang == 'vi' || drvLang == 'ja' || drvLang == 'en') {
            return drvLang;
          }
        }
        return 'vi';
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
      final detected = NoriTranslator.detectSourceLang(
        trimmed,
        fallbackLang: _lang.code,
      );
      if (detected != normTarget) {
        _isTtsTranslating = true;
        _activeTtsSourceKey = sourceKey;
        _activeTtsLangCode = normTarget;
        _activeTtsPreviewText = trimmed;
        _notifyStore();

        final remote = await NoriTranslator.translateMessageRemote(
          trimmed,
          fallbackLang: _lang.code,
        );
        if (_disposed || reqId != _ttsRequestSeq) return;
        final payload = remote ??
            NoriTranslator.translateMessage(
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
    if (NoriCustomerApiClient.isTestEnv) {
      _activeTtsPreviewText = spokenText;
    }
    _notifyStore();
  }

  void toggleAlertSound() {
    _soundEnabled = !_soundEnabled;
    if (_soundEnabled && !NoriCustomerApiClient.isTestEnv) {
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
      milliseconds: NoriCustomerApiClient.isTestEnv ? 80 : 620,
    );
    final bootWatch = Stopwatch()..start();
    var showDailyRolloverToast = false;

    try {
      _today = CustomerStore.resolveLiveTodayIso();
      _startupStage = 'checking';
      final expiredDailyOnBoot = _api.consumeDailyBoundaryExpiryNotice();
      if (expiredDailyOnBoot || _api.enforceDailyReLoginBoundary(notify: false)) {
        _api.consumeDailyBoundaryExpiryNotice();
        _currentScreen = CustomerScreenId.scrCus001;
        showDailyRolloverToast = expiredDailyOnBoot;
        return;
      }

      final hasSavedActiveSession =
          readLocalKV('nori_cus_active_session') == '1' &&
              _api.hasSessionCredentials;
      if (!hasSavedActiveSession) {
        _currentScreen = CustomerScreenId.scrCus001;
        return;
      }

      final savedAccId = readLocalKV('nori_cus_account_id');
      if (savedAccId != null && savedAccId.isNotEmpty) {
        final hit = _users.where((u) => u.id == savedAccId).toList();
        if (hit.isNotEmpty) {
          _currentUser = hit.first;
        }
      }

      _startupStage = 'verifying';
      if (!_disposed) _notifyStore();

      final meRes = await _api.fetchMeRemote();
      if (_disposed) return;

      if (!meRes.ok || meRes.data == null) {
        if (meRes.statusCode == 401 || meRes.statusCode == 403) {
          _api.forceExpireSession(notify: false);
        }
        _currentScreen = CustomerScreenId.scrCus001;
        return;
      }

      final accMap = meRes.data!['account'] is Map
          ? Map<dynamic, dynamic>.from(meRes.data!['account'] as Map)
          : Map<dynamic, dynamic>.from(meRes.data!);
      _applyAuthenticatedAccountMap(accMap);
      final meLang = accMap['ui_lang']?.toString().trim() ?? '';
      if (meLang.isNotEmpty) {
        _lang = AppLang.fromCode(meLang);
      }

      _startupStage = 'syncing';
      if (!_disposed) _notifyStore();

      // Fast initial home screen delta so startup settles rapidly without loading unrelated tables
      final delta = await _api.fetchScreenSync(screen: 'cus_home');
      if (_disposed) return;

      if (delta != null) {
        final parsedPart = CustomerDataSnapshot.fromBootstrapJson(delta);
        if (delta.containsKey('vehicles')) {
          _vehicles = List<Vehicle>.from(parsedPart.vehicles);
        }
        if (delta.containsKey('drivers')) {
          _drivers = List<Driver>.from(parsedPart.drivers);
        }
        if (delta.containsKey('customerProfiles')) {
          _companyProfiles =
              List<CustomerCompanyProfile>.from(parsedPart.companyProfiles);
        }
        if (delta.containsKey('users') && parsedPart.users.isNotEmpty) {
          _users = List<UserProfile>.from(parsedPart.users);
        }
        if (delta.containsKey('contracts')) {
          _contracts = List<CustomerContract>.from(parsedPart.contracts);
        }
        if (delta.containsKey('bookings')) {
          _bookings = List<Booking>.from(parsedPart.bookings);
        }
        _applyAuthenticatedAccountMap(accMap);
        _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
        _seedPrevBookingsBaseline();
      } else {
        final snap = await _api.fetchBootstrapSnapshot();
        if (_disposed) return;
        if (snap != null) {
          _applySnapshot(snap, preserveSession: true);
          _applyAuthenticatedAccountMap(accMap);
          _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
          _seedPrevBookingsBaseline();
        }
      }

      if (_api.hasSessionCredentials) {
        _currentScreen = CustomerScreenId.scrCus005;
        if (!NoriCustomerApiClient.isTestEnv) {
          _startLiveRealtimeSync();
          unawaited(loadCalendarSchedules());
          unawaited(refreshFromRemote(detectDiffs: false));
        }
      } else {
        _currentScreen = CustomerScreenId.scrCus001;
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
            tr(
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

  void _seedPrevBookingsBaseline() {
    _prevRemoteBookings = <String, Booking>{
      for (final b in _bookings)
        if (!b.id.startsWith('OPT-BK-')) b.id: b,
    };
    for (final n in _appNotifications) {
      _alertedNotifKeys.add('${n.kind}:${n.bookingId}:${n.id}');
    }
    for (final m in _chatMessages) {
      _seenChatMsgIds.add(m.id);
    }
    _localUnreadChatByRoom.clear();
    for (final r in _chatRooms) {
      if (r.unreadCus > 0) {
        _localUnreadChatByRoom[r.id] = r.unreadCus;
      }
    }
    _hasCompletedInitialRemoteSync = true;
  }

  /// Fast per-page & WebSocket delta sync (`GET /api/v1/mobile/screen-sync`):
  /// Fetches ONLY the SQL-scoped collections needed for [screen] or [collection]
  /// and merges them in-place without querying unrelated tables.
  Future<void> syncScreenFromRemote({
    CustomerScreenId? screen,
    String? collection,
    bool detectDiffs = true,
    bool force = false,
  }) async {
    if (!_api.useLiveTransport || _disposed) return;
    if (!force && (_syncInFlight || _screenDeltaInFlight)) return;
    if (!_api.hasSessionCredentials) return;

    final syncEpochAtStart = _remoteSyncEpoch;
    _screenDeltaInFlight = true;
    try {
      final targetScreen = screen ?? _currentScreen;
      final delta = await _api.fetchScreenSync(
        screen: CustomerStore._screenSyncCode(targetScreen),
        collection: collection,
      );
      if (_disposed) return;
      // Discard stale pre-mutation polls so an approved/rejected item never flashes back to pending!
      if (!force && syncEpochAtStart != _remoteSyncEpoch) {
        return;
      }
      if (delta == null) {
        return;
      }

      final hadBaseline = _hasCompletedInitialRemoteSync && detectDiffs;
      final oldMap = Map<String, Booking>.from(_prevRemoteBookings);

      final parsedPart = CustomerDataSnapshot.fromBootstrapJson(delta);
      final serverToday = delta['today']?.toString() ?? '';
      if (serverToday.isNotEmpty &&
          serverToday != MockCustomerRepository.seedToday) {
        _today = serverToday;
      } else {
        _today = CustomerStore.resolveLiveTodayIso();
      }

      if (delta.containsKey('vehicles')) {
        _vehicles = List<Vehicle>.from(parsedPart.vehicles);
      }
      if (delta.containsKey('drivers')) {
        _drivers = List<Driver>.from(parsedPart.drivers);
      }
      if (delta.containsKey('customerProfiles')) {
        _companyProfiles =
            List<CustomerCompanyProfile>.from(parsedPart.companyProfiles);
      }
      if (delta.containsKey('users') && parsedPart.users.isNotEmpty) {
        _users = List<UserProfile>.from(parsedPart.users);
        final hit = _users.where((u) => u.id == _currentUser.id).toList();
        if (hit.isNotEmpty) {
          _currentUser = hit.first;
        }
      }
      if (delta.containsKey('contracts')) {
        _contracts = List<CustomerContract>.from(parsedPart.contracts);
      }
      if (delta.containsKey('bookings')) {
        final optLocals =
            _bookings.where((b) => b.id.startsWith('OPT-BK-')).toList();
        _bookings = <Booking>[...optLocals, ...parsedPart.bookings];
      }
      if (delta.containsKey('monthlyOffPool')) {
        _monthlyOffPool = List<MonthlyOffItem>.from(parsedPart.monthlyOffPool);
      }
      if (delta.containsKey('memberRequests')) {
        _memberRequests = List<MemberRequest>.from(parsedPart.memberRequests);
      }
      if (delta.containsKey('mileageLogs')) {
        _mileageLogs = List<MileageLog>.from(parsedPart.mileageLogs);
      }
      if (delta.containsKey('subReminders')) {
        _subReminders = List<SubReminder>.from(parsedPart.subReminders);
      }
      if (delta.containsKey('chatRooms')) {
        _chatRooms = List<ChatRoom>.from(parsedPart.chatRooms);
        for (final r in _chatRooms) {
          if (r.unreadCus > 0) {
            _localUnreadChatByRoom[r.id] = r.unreadCus;
          } else {
            _localUnreadChatByRoom.remove(r.id);
          }
        }
      }
      if (delta.containsKey('chatMessages')) {
        _chatMessages = _mergeRemoteChatMessages(parsedPart.chatMessages);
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
                b.status != 'draft' &&
                b.status != 'pending_corp' &&
                b.status != 'cancelled' &&
                b.status != 'rejected')) {
          _activeHomeBookingId = _pendingFocusBookingId!;
          _gpsPosStep = 0;
          _pendingFocusBookingId = null;
        } else {
          final curHit = todayAllTrips
              .where((b) => b.id == _activeHomeBookingId)
              .toList();
          final hasUnfinishedToday =
              todayAllTrips.any((b) => !isHomeTripCompleted(b));
          final shouldAdvanceFromCompleted = curHit.isNotEmpty &&
              isHomeTripCompleted(curHit.first) &&
              hasUnfinishedToday;
          if (_activeHomeBookingId == 'BK-STANDBY' ||
              shouldAdvanceFromCompleted ||
              (curHit.isEmpty &&
                  !_bookings.any((b) =>
                      b.id == _activeHomeBookingId &&
                      !b.monthlyOff &&
                      b.status != 'cancelled' &&
                      b.status != 'rejected' &&
                      b.status != 'draft' &&
                      b.status != 'pending_corp'))) {
            if (shouldAdvanceFromCompleted) {
              _explicitScenarioSet = false;
            }
            final bestId = pickBestTodayHomeTripId();
            if (bestId != _activeHomeBookingId) {
              _activeHomeBookingId = bestId;
              _gpsPosStep = 0;
            }
          }
        }
      }

      if (targetScreen == CustomerScreenId.scrCus005 ||
          targetScreen == CustomerScreenId.scrCus006) {
        unawaited(loadCalendarSchedules());
      }

      if (!hadBaseline) {
        if (delta.containsKey('bookings')) {
          _seedPrevBookingsBaseline();
        }
      } else {
        if (delta.containsKey('bookings') ||
            delta.containsKey('appNotifications')) {
          final syntheticSnap = CustomerDataSnapshot(
            today: _today,
            vehicles: _vehicles,
            drivers: _drivers,
            companyProfiles: _companyProfiles,
            users: _users,
            contracts: _contracts,
            bookings: _bookings,
            monthlyOffPool: _monthlyOffPool,
            memberRequests: _memberRequests,
            mileageLogs: _mileageLogs,
            chatRooms: _chatRooms,
            chatMessages: _chatMessages,
            subReminders: _subReminders,
            appNotifications: delta.containsKey('appNotifications')
                ? parsedPart.appNotifications
                : const <AppNotificationItem>[],
          );
          _detectRealtimeBookingDiffs(oldMap, syntheticSnap);
          if (delta.containsKey('bookings')) {
            _prevRemoteBookings = <String, Booking>{
              for (final b in _bookings)
                if (!b.id.startsWith('OPT-BK-')) b.id: b,
            };
          }
        }
        if (delta.containsKey('chatMessages')) {
          _detectNewPolledChatMessages(_chatMessages);
        }
      }

      _notifyStore();
    } finally {
      _screenDeltaInFlight = false;
    }
  }

  Future<void> refreshFromRemote({bool detectDiffs = true}) async {
    if (_syncInFlight || _disposed) return;
    final syncEpochAtStart = _remoteSyncEpoch;
    _syncInFlight = true;
    try {
      final snap = await _api.fetchBootstrapSnapshot();
      if (_disposed || snap == null || syncEpochAtStart != _remoteSyncEpoch) {
        return;
      }
      final hadBaseline = _hasCompletedInitialRemoteSync && detectDiffs;
      final oldMap = Map<String, Booking>.from(_prevRemoteBookings);

      _applySnapshot(snap, preserveSession: true);

      if (_pendingFocusBookingId != null &&
          _bookings.any((b) =>
              b.id == _pendingFocusBookingId &&
              b.status != 'draft' &&
              b.status != 'pending_corp' &&
              b.status != 'cancelled' &&
              b.status != 'rejected')) {
        _activeHomeBookingId = _pendingFocusBookingId!;
        _gpsPosStep = 0;
        _pendingFocusBookingId = null;
      } else {
        final curHit =
            todayAllTrips.where((b) => b.id == _activeHomeBookingId).toList();
        final hasUnfinishedToday =
            todayAllTrips.any((b) => !isHomeTripCompleted(b));
        final shouldAdvanceFromCompleted = curHit.isNotEmpty &&
            isHomeTripCompleted(curHit.first) &&
            hasUnfinishedToday;
        if (_activeHomeBookingId == 'BK-STANDBY' ||
            shouldAdvanceFromCompleted ||
            (curHit.isEmpty &&
                !_bookings.any((b) =>
                    b.id == _activeHomeBookingId &&
                    !b.monthlyOff &&
                    b.status != 'cancelled' &&
                    b.status != 'rejected' &&
                    b.status != 'draft' &&
                    b.status != 'pending_corp'))) {
          if (shouldAdvanceFromCompleted) {
            _explicitScenarioSet = false;
          }
          final bestId = pickBestTodayHomeTripId();
          if (bestId != _activeHomeBookingId) {
            _activeHomeBookingId = bestId;
            _gpsPosStep = 0;
          }
        }
      }

      if (!NoriCustomerApiClient.isTestEnv && _api.hasSessionCredentials) {
        unawaited(loadCalendarSchedules());
      }

      if (!hadBaseline) {
        _seedPrevBookingsBaseline();
      } else {
        _detectRealtimeBookingDiffs(oldMap, snap);
        _detectNewPolledChatMessages(snap.chatMessages);
        _prevRemoteBookings = <String, Booking>{
          for (final b in _bookings)
            if (!b.id.startsWith('OPT-BK-')) b.id: b,
        };
      }
      _notifyStore();
    } finally {
      _syncInFlight = false;
    }
  }

  void _applySnapshot(
    CustomerDataSnapshot snap, {
    bool preserveSession = false,
  }) {
    final prevUser = preserveSession ? _currentUser : null;
    final prevUserId = preserveSession ? _currentUser.id : 'U-C01';
    final prevBookingId = preserveSession ? _activeHomeBookingId : 'BK-101';
    final prevResetEmail = preserveSession ? _resetTargetEmail : '';
    final prevOtpSent = preserveSession ? _resetOtpSent : false;

    if (NoriCustomerApiClient.isTestEnv) {
      _today = snap.today;
    } else {
      final realToday = CustomerStore.resolveLiveTodayIso();
      _today = (snap.today.isEmpty || snap.today == MockCustomerRepository.seedToday)
          ? realToday
          : snap.today;
    }
    _vehicles = List<Vehicle>.from(snap.vehicles);
    _drivers = List<Driver>.from(snap.drivers);
    _companyProfiles = List<CustomerCompanyProfile>.from(snap.companyProfiles);
    _users = List<UserProfile>.from(snap.users);
    _contracts = List<CustomerContract>.from(snap.contracts);
    _bookings = List<Booking>.from(snap.bookings);
    _monthlyOffPool = List<MonthlyOffItem>.from(snap.monthlyOffPool);
    _memberRequests = List<MemberRequest>.from(snap.memberRequests);
    _mileageLogs = List<MileageLog>.from(snap.mileageLogs);
    _chatRooms = List<ChatRoom>.from(snap.chatRooms);
    _chatMessages = _mergeRemoteChatMessages(snap.chatMessages);
    _subReminders = List<SubReminder>.from(snap.subReminders);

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

    final nonStaff = _users.where((u) => u.group != 'staff').toList();
    if (nonStaff.isNotEmpty) {
      _currentUser = nonStaff.firstWhere(
        (u) =>
            u.id == prevUserId ||
            (prevUser != null &&
                (CustomerStore.normEmail(u.email) == CustomerStore.normEmail(prevUser.email) ||
                    CustomerStore.normPhone(u.phone) == CustomerStore.normPhone(prevUser.phone))),
        orElse: () => nonStaff.firstWhere(
          (u) => u.id == 'U-C01',
          orElse: () => nonStaff.first,
        ),
      );
    }

    if (NoriCustomerApiClient.isTestEnv) {
      if (_bookings.any((b) => b.id == prevBookingId)) {
        _activeHomeBookingId = prevBookingId;
      } else if (_bookings.any((b) => b.id == 'BK-101')) {
        _activeHomeBookingId = 'BK-101';
      } else if (_bookings.isNotEmpty) {
        final todayActive = _bookings
            .where((b) =>
                CustomerStore._isBookingActiveOnDate(b, _today) &&
                !b.monthlyOff &&
                b.status != 'cancelled')
            .toList();
        _activeHomeBookingId =
            todayActive.isNotEmpty ? todayActive.first.id : _bookings.first.id;
      } else {
        _activeHomeBookingId = 'BK-STANDBY';
      }
    } else {
      final prevHit = _bookings.where((b) => b.id == prevBookingId).toList();
      final keepPrev = preserveSession &&
          prevHit.isNotEmpty &&
          prevHit.first.status != 'cancelled' &&
          prevHit.first.status != 'rejected' &&
          (CustomerStore._isBookingActiveOnDate(prevHit.first, _today) ||
              !_bookings.any((b) =>
                  !b.monthlyOff &&
                  b.status != 'cancelled' &&
                  b.status != 'rejected' &&
                  CustomerStore._isBookingActiveOnDate(b, _today)));
      _activeHomeBookingId =
          keepPrev ? prevBookingId : _pickBestBookingIdForCurrentUser();
    }
    if (!preserveSession) {
      _gpsPosStep = 0;
    }
    _resetTargetEmail =
        prevResetEmail.isNotEmpty ? prevResetEmail : _currentUser.email;
    _resetOtpSent = prevOtpSent;
  }

  String tr(String vi, String ja, [String? en]) => bi(_lang, vi, ja, en);

  String msgText(String id, {List<String>? fieldTri}) =>
      NoriMessages.text(_lang, id, fieldTri: fieldTri);

  void emitToast(
    String msgIdOrText, {
    NoriMsgType? forceType,
    List<String>? fieldTri,
  }) {
    final spec = NoriMessages.catalog[msgIdOrText];
    final text = spec != null
        ? NoriMessages.text(_lang, msgIdOrText, fieldTri: fieldTri)
        : msgIdOrText;
    final type = forceType ?? spec?.type ?? NoriMsgType.info;
    _latestToast = ToastEvent(
      message: text,
      type: type,
      timestamp: DateTime.now().microsecondsSinceEpoch,
    );
    _notifyStore();
  }

  void clearToast() {
    _latestToast = null;
  }

  void setLang(AppLang newLang, {bool silent = false}) {
    if (_lang == newLang) return;
    _lang = newLang;
    _currentUser = _currentUser.copyWith(lang: newLang.code);
    final idx = _users.indexWhere((u) => u.id == _currentUser.id);
    if (idx != -1) {
      _users[idx] = _currentUser;
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(_api.updateSettings(uiLang: newLang.code));
    }
    if (!silent) {
      emitToast('MSG-COM-S02', forceType: NoriMsgType.success);
    } else {
      _notifyStore();
    }
  }

  void navigate(CustomerScreenId target) {
    final screenChanged = _currentScreen != target;
    if (screenChanged &&
        !_currentScreen.isAuth &&
        target == CustomerScreenId.scrCus010) {
      _previousScreen = _currentScreen;
    } else if (screenChanged &&
        target == CustomerScreenId.scrCus007 &&
        !_currentScreen.isAuth) {
      _previousScreen = _currentScreen;
    }
    _currentScreen = target;
    _notifyStore();
    if (!NoriCustomerApiClient.isTestEnv && !target.isAuth) {
      unawaited(syncScreenFromRemote(screen: target));
    }
  }

  void goBackFromSubScreen() {
    final target = _previousScreen.isAuth
        ? CustomerScreenId.scrCus005
        : _previousScreen;
    _currentScreen = target;
    _notifyStore();
    if (!NoriCustomerApiClient.isTestEnv && !target.isAuth) {
      unawaited(syncScreenFromRemote(screen: target));
    }
  }

  void resetDemoData() {
    _applySnapshot(_repository.resetDemoData());
    if (!NoriCustomerApiClient.isTestEnv && _currentUser.role == 'R01') {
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
      tr(
        '🔄 Đã khôi phục toàn bộ dữ liệu mẫu NORI v0.2.',
        '🔄 NORI v0.2 デモデータを初期状態にリセットしました。',
        '🔄 NORI v0.2 demo data restored to initial state.',
      ),
      forceType: NoriMsgType.success,
    );
  }

  // Entity lookups
  Vehicle? vehicleById(String id) {
    for (final v in _vehicles) {
      if (v.id == id) return v;
    }
    return null;
  }

  Driver? driverById(String id) {
    for (final d in _drivers) {
      if (d.id == id) return d;
    }
    return null;
  }

  CustomerContract? contractById(String id) {
    for (final c in _contracts) {
      if (c.id == id) return c;
    }
    return null;
  }

  CustomerCompanyProfile? companyByCode(String code) {
    for (final cp in _companyProfiles) {
      if (cp.code.toUpperCase() == code.toUpperCase()) return cp;
    }
    return null;
  }
}

/// InheritedNotifier scope for idiomatic, dependency-free reactive rebuilds.
class CustomerStoreScope extends InheritedNotifier<CustomerStore> {
  const CustomerStoreScope({
    super.key,
    required CustomerStore store,
    required super.child,
  }) : super(notifier: store);

  static CustomerStore of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<CustomerStoreScope>();
    assert(scope != null, 'CustomerStoreScope not found in widget tree');
    return scope!.notifier!;
  }
}
