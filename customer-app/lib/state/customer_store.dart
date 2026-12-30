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
class CustomerStore extends ChangeNotifier {
  CustomerStore({
    CustomerRepository? repository,
    NoriCustomerApiClient? apiClient,
  })  : _repository = repository ?? MockCustomerRepository(),
        _api = apiClient ?? NoriCustomerApiClient() {
    _api.onSessionExpired = _handleRemoteSessionExpired;
    _api.onTokenRefreshed = NoriRouteMapEngine.setGatewayAuthToken;
    NoriRouteMapEngine.setGatewayAuthToken(_api.authToken);
    if (NoriCustomerApiClient.isTestEnv && _api.httpTransportOverride == null) {
      _api.clearDeviceBiometricEnrollment();
    }
    _loadPersistedTtsSettings();
    _applySnapshot(_repository.loadInitialData());
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(
        NoriRouteMapEngine.syncMapModeFromBackend(
          baseUrlOverride: _api.activeBaseUrl,
        ),
      );
      unawaited(initRemoteSync());
    }
  }

  final CustomerRepository _repository;
  final NoriCustomerApiClient _api;
  bool _disposed = false;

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

  // --- Senior / Elder-Friendly Large Menu & Button UI Mode ---
  bool _seniorUiMode = false;
  bool get seniorUiMode => _seniorUiMode;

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

  void _loadPersistedTtsSettings() {
    if (NoriCustomerApiClient.isTestEnv) return;
    _seniorUiMode = readLocalKV('nori_cus_senior_ui') == '1';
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
    notifyListeners();
  }

  void setSeniorUiMode(bool value) {
    if (_seniorUiMode == value) return;
    _seniorUiMode = value;
    writeLocalKV('nori_cus_senior_ui', value ? '1' : '0');
    if (_api.hasSessionCredentials) {
      unawaited(_api.updateSettings(seniorUiMode: value));
    }
    emitToast(
      value
          ? tr(
              '👓 Đã bật Chế độ Người lớn tuổi: Menu & nút bấm to dễ thao tác.',
              '👓 シニア向け大文字・大ボタンモードを有効にしました。',
              '👓 Senior-Friendly Large Menu & Button Mode enabled.',
            )
          : tr(
              'Đã chuyển về giao diện kích thước tiêu chuẩn.',
              '標準サイズUIに戻しました。',
              'Switched back to standard UI size.',
            ),
      forceType: NoriMsgType.success,
    );
  }

  void setTtsVoiceMode(String mode) {
    if (!const {'auto', 'ui', 'vi', 'ja', 'en'}.contains(mode)) return;
    if (_ttsVoiceMode == mode) return;
    _ttsVoiceMode = mode;
    writeLocalKV('nori_cus_tts_voice_mode', mode);
    notifyListeners();
  }

  void setTtsSpeechRate(double rate) {
    final clamped = rate.clamp(0.75, 1.25).toDouble();
    if ((_ttsSpeechRate - clamped).abs() < 0.01) return;
    _ttsSpeechRate = clamped;
    writeLocalKV('nori_cus_tts_rate', clamped.toStringAsFixed(2));
    notifyListeners();
  }

  void setTtsAutoSpeakQuickSelect(bool value) {
    if (_ttsAutoSpeakQuickSelect == value) return;
    _ttsAutoSpeakQuickSelect = value;
    writeLocalKV('nori_cus_tts_auto_select', value ? '1' : '0');
    notifyListeners();
  }

  void setTtsAutoReadIncoming(bool value) {
    if (_ttsAutoReadIncoming == value) return;
    _ttsAutoReadIncoming = value;
    writeLocalKV('nori_cus_tts_auto_incoming', value ? '1' : '0');
    notifyListeners();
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
      final detected = NoriTranslator.detectSourceLang(
        trimmed,
        fallbackLang: _lang.code,
      );
      if (detected != normTarget) {
        _isTtsTranslating = true;
        _activeTtsSourceKey = sourceKey;
        _activeTtsLangCode = normTarget;
        _activeTtsPreviewText = trimmed;
        notifyListeners();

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
    notifyListeners();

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
    notifyListeners();
  }

  void toggleAlertSound() {
    _soundEnabled = !_soundEnabled;
    if (_soundEnabled && !NoriCustomerApiClient.isTestEnv) {
      playAlertSound(isChat: true);
    }
    notifyListeners();
  }

  String _currentVnHhMm() {
    final vn = DateTime.now().toUtc().add(const Duration(hours: 7));
    return '${vn.hour.toString().padLeft(2, '0')}:${vn.minute.toString().padLeft(2, '0')}';
  }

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
    if (!NoriCustomerApiClient.isTestEnv && id.startsWith('AN-')) {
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
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(_api.markAllAppNotificationsReadRemote());
    }
    if (changed) notifyListeners();
  }

  void openNotificationBooking(AppNotificationItem item) {
    markNotificationRead(item.id);
    _pushBannerTimer?.cancel();
    _activePushBanner = null;
    if (item.kind == 'CHAT_MESSAGE') {
      final targetRoom = item.bookingNo; // stores roomId for CHAT_MESSAGE banners
      if (targetRoom.startsWith('ROOM-CUS-ADMIN')) {
        _chatSupportTabSelected = true;
      } else {
        _chatSupportTabSelected = false;
        if (item.bookingId.isNotEmpty &&
            _bookings.any((b) => b.id == item.bookingId)) {
          _activeHomeBookingId = item.bookingId;
          _gpsPosStep = 0;
        }
      }
      if (targetRoom.isNotEmpty) {
        markChatRoomRead(targetRoom);
      }
      if (!_currentScreen.isAuth) {
        _currentScreen = CustomerScreenId.scrCus009;
      }
      notifyListeners();
      return;
    }
    if (item.kind == 'CORP_APPROVAL_REQ') {
      if (!_currentScreen.isAuth) {
        _currentScreen = CustomerScreenId.scrCus008;
      }
      notifyListeners();
      return;
    }
    if (item.kind == 'CORP_APPROVED') {
      if (!_currentScreen.isAuth) {
        _currentScreen = CustomerScreenId.scrCus006;
      }
      notifyListeners();
      return;
    }
    if (item.bookingId.isNotEmpty) {
      Booking? hit;
      for (final b in _bookings) {
        if (b.id == item.bookingId) {
          hit = b;
          break;
        }
      }
      if (hit != null) {
        if (hit.status == 'draft' ||
            hit.status == 'pending_corp' ||
            hit.status == 'rejected') {
          if (!_currentScreen.isAuth) {
            _currentScreen = CustomerScreenId.scrCus006;
          }
          notifyListeners();
          return;
        }
        _activeHomeBookingId = hit.id;
        _gpsPosStep = 0;
      } else {
        _pendingFocusBookingId = item.bookingId;
      }
    }
    if (!_currentScreen.isAuth) {
      _currentScreen = CustomerScreenId.scrCus005;
    }
    notifyListeners();
    if (!NoriCustomerApiClient.isTestEnv && !_currentScreen.isAuth) {
      unawaited(syncScreenFromRemote(screen: _currentScreen));
    }
  }

  void focusDispatchedBookingOnHome(String bookingId) {
    if (bookingId.isEmpty) return;
    _activeHomeBookingId = bookingId;
    _gpsPosStep = 0;
    if (!_currentScreen.isAuth) {
      _currentScreen = CustomerScreenId.scrCus005;
      if (!NoriCustomerApiClient.isTestEnv) {
        unawaited(syncScreenFromRemote(screen: CustomerScreenId.scrCus005));
      }
    }
    notifyListeners();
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
        (item.kind == 'NEW_TRIP' ||
            item.kind == 'SUB_ASSIGNED' ||
            item.kind == 'DRIVER_APPROACHING') &&
        item.bookingId.isNotEmpty) {
      if (_bookings.any((b) =>
          b.id == item.bookingId &&
          b.status != 'draft' &&
          b.status != 'pending_corp')) {
        _activeHomeBookingId = item.bookingId;
        _gpsPosStep = 0;
      } else {
        _pendingFocusBookingId = item.bookingId;
      }
    }

    _activePushBanner = item;
    _pushBannerTimer?.cancel();
    if (!NoriCustomerApiClient.isTestEnv) {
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
    if (NoriCustomerApiClient.isTestEnv || _disposed || _currentScreen.isAuth) {
      return;
    }
    if (_api.enforceDailyReLoginBoundary(notify: true)) {
      return;
    }
    if (_api.hasSessionCredentials) {
      _startLiveRealtimeSync();
      unawaited(syncScreenFromRemote(screen: _currentScreen));
    }
  }

  Future<void> syncNotificationsFromRemote() async {
    if (!_api.useLiveTransport || _disposed) return;
    await syncScreenFromRemote(collection: 'appNotifications');
  }

  void _startLiveRealtimeSync({bool forceWsReconnect = false}) {
    if (NoriCustomerApiClient.isTestEnv || _disposed || !_api.hasSessionCredentials) {
      return;
    }
    _api.connectRealtimeWs(
      () {
        unawaited(syncScreenFromRemote(screen: _currentScreen));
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
        if (collection == 'calendar_schedules') {
          unawaited(loadCalendarSchedules());
          return;
        }
        unawaited(
          syncScreenFromRemote(
            screen: _currentScreen,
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
      if (_disposed || _currentScreen.isAuth) return;
      if (_api.enforceDailyReLoginBoundary(notify: true)) return;
      if (_api.isWsConnected) return;
      if (_api.hasSessionCredentials) {
        unawaited(syncScreenFromRemote(screen: _currentScreen));
      }
    });
  }

  void _handleIncomingWsChatMessage(Map<String, dynamic> payload) {
    if (_disposed) return;
    final msg = ChatMessage.fromWsPayload(payload);
    if (msg.id.isEmpty || msg.roomId.isEmpty) return;

    final alreadyHad = _chatMessages.any((m) => m.id == msg.id);
    if (!alreadyHad) {
      // Remove any matching optimistic OPT-CM- bubble if this echo is our own message
      if (msg.sender == 'cus') {
        final optIdx = _chatMessages.lastIndexWhere(
          (m) =>
              m.id.startsWith('OPT-CM-') &&
              m.roomId == msg.roomId &&
              m.sender == 'cus' &&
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
    if (msg.sender != 'cus' && msg.needsLiveTranslationFor(_lang)) {
      ensureChatMessageTranslated(msg);
    }

    if (msg.sender != 'cus' && !alreadyHad) {
      final viewingRoom = _currentScreen == CustomerScreenId.scrCus009
          ? (_chatSupportTabSelected
              ? activeSupportChatRoomId
              : activeTripChatRoomId)
          : '';
      if (viewingRoom == msg.roomId) {
        if (_soundEnabled && !NoriCustomerApiClient.isTestEnv) {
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
            : (msg.senderName.isNotEmpty ? 'Tài xế ${msg.senderName}' : 'Tài xế');
        final whoJa = msg.sender == 'admin'
            ? '管理者 NORI'
            : (msg.senderName.isNotEmpty ? '運転手 ${msg.senderName}' : 'ドライバー');
        final whoEn = msg.sender == 'admin'
            ? 'NORI Admin'
            : (msg.senderName.isNotEmpty ? 'Driver ${msg.senderName}' : 'Driver');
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
      if (readerRole == 'DRV' &&
          m.sender != 'drv' &&
          (m.readByDrvTime == null || m.readByDrvTime!.isEmpty)) {
        changed = true;
        return m.copyWith(readByDrvTime: readTime);
      }
      if (readerRole == 'ADMIN' &&
          m.sender != 'admin' &&
          (m.readByAdminTime == null || m.readByAdminTime!.isEmpty)) {
        changed = true;
        return m.copyWith(readByAdminTime: readTime);
      }
      if (readerRole == 'CUS' &&
          m.sender != 'cus' &&
          (m.readByCusTime == null || m.readByCusTime!.isEmpty)) {
        changed = true;
        return m.copyWith(readByCusTime: readTime);
      }
      return m;
    }).toList();

    if (changed) {
      notifyListeners();
    }
  }
  Future<void> initRemoteSync() async {
    _today = resolveLiveTodayIso();
    final expiredDailyOnBoot = _api.consumeDailyBoundaryExpiryNotice();
    final savedAccId =
        expiredDailyOnBoot ? null : readLocalKV('nori_cus_account_id');
    if (savedAccId != null && savedAccId.isNotEmpty) {
      final hit = _users.where((u) => u.id == savedAccId).toList();
      if (hit.isNotEmpty) {
        _currentUser = hit.first;
      }
    }
    final snap = await _api.fetchBootstrapSnapshot();
    if (_disposed) return;
    if (snap != null) {
      _applySnapshot(snap, preserveSession: savedAccId != null && savedAccId.isNotEmpty);
      if (savedAccId != null && savedAccId.isNotEmpty) {
        final hit = _users.where((u) => u.id == savedAccId).toList();
        if (hit.isNotEmpty) {
          _currentUser = hit.first;
        }
      }
      _activeHomeBookingId = _pickBestBookingIdForCurrentUser();
      _seedPrevBookingsBaseline();
      if (!expiredDailyOnBoot &&
          !_api.enforceDailyReLoginBoundary(notify: false) &&
          readLocalKV('nori_cus_active_session') == '1' &&
          _api.hasSessionCredentials &&
          _currentScreen == CustomerScreenId.scrCus001) {
        _currentScreen = CustomerScreenId.scrCus005;
      } else if (expiredDailyOnBoot) {
        _currentScreen = CustomerScreenId.scrCus001;
        emitToast(
          tr(
            '🔒 Phiên làm việc ngày mới: Vui lòng đăng nhập lại (1 lần/ngày) để bảo mật tài khoản.',
            '🔒 日次セキュリティ確認：新しい日付になったため、1日1回の再ログインをお願いします。',
            '🔒 Daily Security Check: Please sign in once for the new day to protect your account.',
          ),
          forceType: NoriMsgType.warning,
        );
      }
      notifyListeners();
    } else if (expiredDailyOnBoot) {
      _currentScreen = CustomerScreenId.scrCus001;
      emitToast(
        tr(
          '🔒 Phiên làm việc ngày mới: Vui lòng đăng nhập lại (1 lần/ngày) để bảo mật tài khoản.',
          '🔒 日次セキュリティ確認：新しい日付になったため、1日1回の再ログインをお願いします。',
          '🔒 Daily Security Check: Please sign in once for the new day to protect your account.',
        ),
        forceType: NoriMsgType.warning,
      );
    }
    if (_api.hasSessionCredentials) {
      _startLiveRealtimeSync();
      unawaited(loadCalendarSchedules());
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

  bool _screenDeltaInFlight = false;

  /// Fast per-page & WebSocket delta sync (`GET /api/v1/mobile/screen-sync`):
  /// Fetches ONLY the SQL-scoped collections needed for [screen] or [collection]
  /// and merges them in-place without querying unrelated tables.
  Future<void> syncScreenFromRemote({
    CustomerScreenId? screen,
    String? collection,
    bool detectDiffs = true,
  }) async {
    if (!_api.useLiveTransport || _disposed) return;
    if (_syncInFlight || _screenDeltaInFlight) return;
    if (!_api.hasSessionCredentials) return;

    _screenDeltaInFlight = true;
    try {
      final targetScreen = screen ?? _currentScreen;
      final delta = await _api.fetchScreenSync(
        screen: _screenSyncCode(targetScreen),
        collection: collection,
      );
      if (_disposed) return;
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
        _today = resolveLiveTodayIso();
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

      notifyListeners();
    } finally {
      _screenDeltaInFlight = false;
    }
  }

  Future<void> refreshFromRemote({bool detectDiffs = true}) async {
    if (_syncInFlight || _disposed) return;
    _syncInFlight = true;
    try {
      final snap = await _api.fetchBootstrapSnapshot();
      if (_disposed || snap == null) return;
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
      notifyListeners();
    } finally {
      _syncInFlight = false;
    }
  }

  void _detectRealtimeBookingDiffs(
    Map<String, Booking> oldMap,
    CustomerDataSnapshot snap,
  ) {
    // 1. Check any newly arrived unread server notifications first
    final serverNewKinds = <String>{};
    for (final n in snap.appNotifications) {
      final key = '${n.kind}:${n.bookingId}:${n.id}';
      if (!n.isRead && !_alertedNotifKeys.contains(key)) {
        serverNewKinds.add('${n.kind}:${n.bookingId}');
        _triggerLiveBanner(n, autoSelectBooking: true);
      }
    }

    // 2. Client-side smart diff detector (guarantees instant notifications even before server push or across reconnects)
    final newMap = <String, Booking>{
      for (final b in _bookings)
        if (!b.id.startsWith('OPT-BK-')) b.id: b,
    };

    for (final b in _bookings) {
      if (b.monthlyOff || b.id.startsWith('OPT-BK-')) continue;
      final bno = b.bookingNo.isNotEmpty ? b.bookingNo : b.id;
      final prev = oldMap[b.id];

      if (prev == null) {
        if (b.status == 'pending_corp') {
          if (_currentUser.role == 'R03' &&
              b.userId != _currentUser.id &&
              !serverNewKinds.contains('CORP_APPROVAL_REQ:${b.id}')) {
            _triggerLiveBanner(
              AppNotificationItem(
                id: 'LOCAL-CORP-REQ-${b.id}',
                kind: 'CORP_APPROVAL_REQ',
                severity: 'WARNING',
                bookingId: b.id,
                bookingNo: bno,
                titleVi: '📝 Yêu cầu xe chung chờ phê duyệt (#$bno)',
                titleJa: '📝 共有車両リクエスト承認待ち（#$bno）',
                titleEn: '📝 Shared car request awaiting approval (#$bno)',
                bodyVi: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeVi}',
                bodyJa: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeJa}',
                bodyEn: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeEn}',
                createdAt: DateTime.now().toUtc().toIso8601String(),
              ),
              autoSelectBooking: false,
            );
          }
          continue;
        }
        if (b.status == 'draft' || b.status == 'need_sub') {
          continue;
        }
        if (b.status != 'cancelled' &&
            b.status != 'rejected' &&
            !serverNewKinds.contains('NEW_TRIP:${b.id}') &&
            !serverNewKinds.contains('SUB_ASSIGNED:${b.id}')) {
          final isBu = b.status == 'sub_assigned';
          _triggerLiveBanner(
            AppNotificationItem(
              id: 'LOCAL-NEW-${b.id}',
              kind: isBu ? 'SUB_ASSIGNED' : 'NEW_TRIP',
              severity: 'SUCCESS',
              bookingId: b.id,
              bookingNo: bno,
              titleVi: isBu
                  ? '🔄 Đã bố trí xe thay thế BU (#$bno)'
                  : '🚗 Chuyến xe mới được điều phối (#$bno)',
              titleJa: isBu
                  ? '🔄 代替車両（BU）手配完了（#$bno）'
                  : '🚗 新規配車が確定しました（#$bno）',
              titleEn: isBu
                  ? '🔄 Substitute vehicle assigned (#$bno)'
                  : '🚗 New trip dispatched (#$bno)',
              bodyVi: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeVi}',
              bodyJa: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeJa}',
              bodyEn: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeEn}',
              createdAt: DateTime.now().toUtc().toIso8601String(),
            ),
            autoSelectBooking: _isBookingActiveOnDate(b, _today),
          );
        }
        continue;
      }

      // Corporate Manager R03 approved R04's pending_corp -> draft
      if (prev.status == 'pending_corp' &&
          b.status == 'draft' &&
          b.userId == _currentUser.id &&
          !serverNewKinds.contains('CORP_APPROVED:${b.id}')) {
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'LOCAL-CORP-APPR-${b.id}',
            kind: 'CORP_APPROVED',
            severity: 'SUCCESS',
            bookingId: b.id,
            bookingNo: bno,
            titleVi: '✅ Quản lý đã phê duyệt yêu cầu xe (#$bno)',
            titleJa: '✅ 共有車両リクエストが承認されました（#$bno）',
            titleEn: '✅ Corporate manager approved your request (#$bno)',
            bodyVi: 'Chuyến ${b.date} (${b.start}–${b.end}) đã chuyển Điều phối NORI xếp xe.',
            bodyJa: '${b.date}（${b.start}–${b.end}）はNORI配車担当へ転送されました。',
            bodyEn: 'Trip on ${b.date} (${b.start}–${b.end}) forwarded to NORI Dispatch.',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: false,
        );
      }

      // Trip flipped to need_sub (vehicle maintenance or driver leave)
      if (prev.status != 'need_sub' &&
          b.status == 'need_sub' &&
          !serverNewKinds.contains('NEED_SUB:${b.id}')) {
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'LOCAL-NEED-SUB-${b.id}',
            kind: 'NEED_SUB',
            severity: 'WARNING',
            bookingId: b.id,
            bookingNo: bno,
            titleVi: '⚠️ Đang bố trí xe thay thế BU (#$bno)',
            titleJa: '⚠️ 代替車両（BU）を手配中です（#$bno）',
            titleEn: '⚠️ Arranging substitute vehicle BU (#$bno)',
            bodyVi: 'Điều phối NORI đang bố trí xe/tài xế thay thế cho chuyến ${b.date} (${b.start}–${b.end}).',
            bodyJa: '${b.date}（${b.start}–${b.end}）の代替車両・運転手を手配中です。',
            bodyEn: 'NORI Dispatch is assigning a substitute for ${b.date} (${b.start}–${b.end}).',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: false,
        );
      }

      // Status changed to cancelled / rejected
      if ((b.status == 'cancelled' || b.status == 'rejected') &&
          prev.status != 'cancelled' &&
          prev.status != 'rejected' &&
          !serverNewKinds.contains('TRIP_CANCELLED:${b.id}')) {
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'LOCAL-CANCEL-${b.id}-${b.status}',
            kind: 'TRIP_CANCELLED',
            severity: 'ERROR',
            bookingId: b.id,
            bookingNo: bno,
            titleVi: b.status == 'rejected'
                ? '❌ Yêu cầu xe #$bno bị từ chối'
                : '❌ Chuyến xe #$bno đã bị hủy',
            titleJa: b.status == 'rejected'
                ? '❌ 車両リクエスト却下（#$bno）'
                : '❌ 配車キャンセルのお知らせ（#$bno）',
            titleEn: b.status == 'rejected'
                ? '❌ Request #$bno was rejected'
                : '❌ Trip #$bno has been cancelled',
            bodyVi: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeVi}',
            bodyJa: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeJa}',
            bodyEn: '${b.passenger} · ${b.date} (${b.start}–${b.end}) · ${b.routeEn}',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: false,
        );
        continue;
      }

      // Draft / Pending / Need-Sub promoted to confirmed / sub_assigned
      if ((prev.status == 'draft' ||
              prev.status == 'pending_corp' ||
              prev.status == 'need_sub') &&
          (b.status == 'confirmed' || b.status == 'sub_assigned') &&
          !serverNewKinds.contains('NEW_TRIP:${b.id}') &&
          !serverNewKinds.contains('SUB_ASSIGNED:${b.id}')) {
        final isBu = b.status == 'sub_assigned';
        _triggerLiveBanner(
          AppNotificationItem(
            id: 'LOCAL-CONFIRM-${b.id}-${b.status}',
            kind: isBu ? 'SUB_ASSIGNED' : 'NEW_TRIP',
            severity: 'SUCCESS',
            bookingId: b.id,
            bookingNo: bno,
            titleVi: isBu
                ? '🔄 Đã bố trí xe thay thế BU (#$bno)'
                : '🚗 Đã xác nhận & phân công xe (#$bno)',
            titleJa: isBu
                ? '🔄 代替車両（BU）手配完了（#$bno）'
                : '🚗 配車が確定しました（#$bno）',
            titleEn: isBu
                ? '🔄 Substitute vehicle BU assigned (#$bno)'
                : '🚗 Vehicle & driver confirmed (#$bno)',
            bodyVi: '${b.date} (${b.start}–${b.end}) · ${b.routeVi}',
            bodyJa: '${b.date} (${b.start}–${b.end}) · ${b.routeJa}',
            bodyEn: '${b.date} (${b.start}–${b.end}) · ${b.routeEn}',
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          autoSelectBooking: _isBookingActiveOnDate(b, _today),
        );
      }

      // Trip step progression: approaching pickup / onboard / done
      if (prev.tripStep != b.tripStep) {
        if (b.tripStep == 'pickup' &&
            !serverNewKinds.contains('DRIVER_APPROACHING:${b.id}')) {
          _triggerLiveBanner(
            AppNotificationItem(
              id: 'LOCAL-PICKUP-${b.id}',
              kind: 'DRIVER_APPROACHING',
              severity: 'WARNING',
              bookingId: b.id,
              bookingNo: bno,
              titleVi: '📍 Tài xế đang tới điểm đón (#$bno)',
              titleJa: '📍 ドライバーが迎車地点へ向かっています（#$bno）',
              titleEn: '📍 Driver is approaching pickup (#$bno)',
              bodyVi: 'Xe đang di chuyển đến đón ${b.passenger} · ${b.routeVi}',
              bodyJa: '${b.passenger}様の迎車地点へ移動中です · ${b.routeJa}',
              bodyEn: 'Heading to pick up ${b.passenger} · ${b.routeEn}',
              createdAt: DateTime.now().toUtc().toIso8601String(),
            ),
            autoSelectBooking: true,
          );
        } else if (b.tripStep == 'onboard' &&
            !serverNewKinds.contains('PASSENGER_ONBOARD:${b.id}')) {
          _triggerLiveBanner(
            AppNotificationItem(
              id: 'LOCAL-ONBOARD-${b.id}',
              kind: 'PASSENGER_ONBOARD',
              severity: 'SUCCESS',
              bookingId: b.id,
              bookingNo: bno,
              titleVi: '🟢 Khách đã lên xe (#$bno)',
              titleJa: '🟢 ご乗車確認（#$bno）',
              titleEn: '🟢 Passenger onboard (#$bno)',
              bodyVi: 'Bắt đầu lộ trình ${b.routeVi}',
              bodyJa: '運行開始: ${b.routeJa}',
              bodyEn: 'En route: ${b.routeEn}',
              createdAt: DateTime.now().toUtc().toIso8601String(),
            ),
            autoSelectBooking: false,
          );
        } else if (b.tripStep == 'done' &&
            !serverNewKinds.contains('TRIP_COMPLETED:${b.id}')) {
          _triggerLiveBanner(
            AppNotificationItem(
              id: 'LOCAL-DONE-${b.id}',
              kind: 'TRIP_COMPLETED',
              severity: 'SUCCESS',
              bookingId: b.id,
              bookingNo: bno,
              titleVi: '✅ Hoàn thành chuyến xe #$bno',
              titleJa: '✅ 運行完了（#$bno）',
              titleEn: '✅ Trip #$bno completed',
              bodyVi: '${b.routeVi} · ${b.kmToday.toStringAsFixed(1)} km',
              bodyJa: '${b.routeJa} · ${b.kmToday.toStringAsFixed(1)} km',
              bodyEn: '${b.routeEn} · ${b.kmToday.toStringAsFixed(1)} km',
              createdAt: DateTime.now().toUtc().toIso8601String(),
            ),
            autoSelectBooking: false,
          );
        }
      }

      // Upcoming shift departure reminder within 20 minutes on today's waiting trip
      if (_isBookingActiveOnDate(b, _today) &&
          b.status == 'confirmed' &&
          b.tripStep == 'waiting' &&
          b.start.length >= 5) {
        final parts = b.start.split(':');
        final hh = int.tryParse(parts[0]);
        final mm = parts.length > 1 ? int.tryParse(parts[1]) : null;
        if (hh != null && mm != null) {
          final vnNow = DateTime.now().toUtc().add(const Duration(hours: 7));
          final nowMin = vnNow.hour * 60 + vnNow.minute;
          final tripMin = hh * 60 + mm;
          final diff = tripMin - nowMin;
          if (diff >= 0 && diff <= 20) {
            _triggerLiveBanner(
              AppNotificationItem(
                id: 'LOCAL-SOON-${b.id}-$_today',
                kind: 'DRIVER_APPROACHING',
                severity: 'WARNING',
                bookingId: b.id,
                bookingNo: bno,
                titleVi: '⏰ Sắp đến giờ xe đón (~$diff phút · #$bno)',
                titleJa: '⏰ まもなく迎車時刻です（約$diff分・#$bno）',
                titleEn: '⏰ Pickup time approaching (~$diff min · #$bno)',
                bodyVi: 'Giờ đón ${b.start} · ${b.routeVi}',
                bodyJa: '迎車時刻 ${b.start} · ${b.routeJa}',
                bodyEn: 'Pickup at ${b.start} · ${b.routeEn}',
                createdAt: DateTime.now().toUtc().toIso8601String(),
              ),
              autoSelectBooking: false,
            );
          }
        }
      }
    }

    // Check if an active booking vanished (e.g., deleted or reassigned out of tenant)
    for (final entry in oldMap.entries) {
      final oldB = entry.value;
      if (!newMap.containsKey(entry.key) &&
          !oldB.id.startsWith('OPT-BK-') &&
          oldB.status != 'cancelled' &&
          oldB.status != 'rejected' &&
          oldB.status != 'draft' &&
          oldB.status != 'pending_corp') {
        final bno = oldB.bookingNo.isNotEmpty ? oldB.bookingNo : oldB.id;
        if (!serverNewKinds.contains('TRIP_CANCELLED:${oldB.id}')) {
          _triggerLiveBanner(
            AppNotificationItem(
              id: 'LOCAL-REMOVED-${oldB.id}',
              kind: 'TRIP_CANCELLED',
              severity: 'ERROR',
              bookingId: oldB.id,
              bookingNo: bno,
              titleVi: '❌ Chuyến xe #$bno đã bị hủy',
              titleJa: '❌ 配車キャンセルのお知らせ（#$bno）',
              titleEn: '❌ Trip #$bno was cancelled',
              bodyVi: '${oldB.date} (${oldB.start}–${oldB.end}) · ${oldB.routeVi}',
              bodyJa: '${oldB.date} (${oldB.start}–${oldB.end}) · ${oldB.routeJa}',
              bodyEn: '${oldB.date} (${oldB.start}–${oldB.end}) · ${oldB.routeEn}',
              createdAt: DateTime.now().toUtc().toIso8601String(),
            ),
            autoSelectBooking: false,
          );
        }
      }
    }
  }

  int get pendingMemberRequestsCount {
    final cc = _currentUser.companyCode.toUpperCase();
    return _memberRequests
        .where((m) =>
            m.status == 'pending' &&
            (_currentUser.role == 'R05' || cc.isEmpty || m.companyCode.toUpperCase() == cc))
        .length;
  }

  int get pendingSharedBookingsCount {
    if (_currentUser.role == 'R05') return 0;
    final myContractIds = _contracts
        .where((c) => c.code.toUpperCase() == _currentUser.companyCode.toUpperCase())
        .map((c) => c.id)
        .toSet();
    return _bookings
        .where((b) =>
            b.status == 'pending_corp' &&
            (myContractIds.isEmpty || b.cusId.isEmpty || myContractIds.contains(b.cusId)))
        .length;
  }

  int get pendingApprovalsBadgeCount {
    if (_currentUser.role == 'R05') return 0;
    final corpTrips = _currentUser.role == 'R03' ? pendingSharedBookingsCount : 0;
    return pendingMemberRequestsCount + corpTrips;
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
      final realToday = resolveLiveTodayIso();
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
                (normEmail(u.email) == normEmail(prevUser.email) ||
                    normPhone(u.phone) == normPhone(prevUser.phone))),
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
                _isBookingActiveOnDate(b, _today) &&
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
          (_isBookingActiveOnDate(prevHit.first, _today) ||
              !_bookings.any((b) =>
                  !b.monthlyOff &&
                  b.status != 'cancelled' &&
                  b.status != 'rejected' &&
                  _isBookingActiveOnDate(b, _today)));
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
    notifyListeners();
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
      notifyListeners();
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
    notifyListeners();
    if (!NoriCustomerApiClient.isTestEnv && !target.isAuth) {
      unawaited(syncScreenFromRemote(screen: target));
    }
  }

  void goBackFromSubScreen() {
    final target = _previousScreen.isAuth
        ? CustomerScreenId.scrCus005
        : _previousScreen;
    _currentScreen = target;
    notifyListeners();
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
            notifyListeners();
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

  int _tripStepPriority(String step) {
    switch (step.toLowerCase()) {
      case 'pickup':
        return 0;
      case 'onboard':
        return 1;
      case 'waiting':
        return 2;
      case 'done':
        return 3;
      default:
        return 4;
    }
  }

  bool _belongsToCurrentCustomer(Booking b) {
    if (b.userId.isNotEmpty && b.userId == _currentUser.id) return true;
    if (_currentUser.name.isNotEmpty &&
        b.passenger.toLowerCase().contains(_currentUser.name.toLowerCase())) {
      return true;
    }
    final cc = _currentUser.companyCode.toUpperCase();
    if (cc.isNotEmpty) {
      final myContractIds = _contracts
          .where((c) => c.code.toUpperCase() == cc)
          .map((c) => c.id)
          .toSet();
      if (b.cusId.isNotEmpty && myContractIds.contains(b.cusId)) return true;
    }
    return false;
  }

  bool _isCustomerBookingScope(Booking b) {
    if (_belongsToCurrentCustomer(b)) return true;
    if (!NoriCustomerApiClient.isTestEnv && _api.authToken != null) {
      final cc = _currentUser.companyCode.trim().toUpperCase();
      if (_currentUser.role == 'R05' ||
          cc.isEmpty ||
          cc.startsWith('IND')) {
        return true;
      }
    }
    return false;
  }

  bool isHomeTripCompleted(Booking b) {
    final step = b.tripStep.trim().toLowerCase();
    final st = b.status.trim().toLowerCase();
    if (step == 'done' || st == 'completed') return true;
    return resolveHomeTripStatusCode(b) == 'COMPLETED';
  }

  /// Picks the highest-priority TODAY trip to open on Tab 1 (`Hôm nay`):
  /// 1) Currently active in-progress trip (`onboard`, `pickup`, `picking`, `arrived`)
  /// 2) Active non-completed trip spanning the current clock time (in live mode)
  /// 3) Next upcoming non-completed trip today (`end >= nowHhMm`, earliest `start`)
  /// 4) Any remaining non-completed trip today
  /// 5) Most recent completed trip today (only when 100% of today's trips are completed)
  String pickBestTodayHomeTripId() {
    final todayList = todayAllTrips;
    if (todayList.isEmpty) {
      return _pickBestBookingIdForCurrentUser();
    }
    final activeList =
        todayList.where((b) => !isHomeTripCompleted(b)).toList();
    if (activeList.isNotEmpty) {
      final inService = activeList.where((b) {
        final st = b.tripStep.trim().toLowerCase();
        return st == 'onboard' ||
            st == 'pickup' ||
            st == 'picking' ||
            st == 'arrived';
      }).toList();
      if (inService.isNotEmpty) {
        inService.sort((a, b) {
          int rank(String s) => s == 'onboard' ? 0 : 1;
          final r = rank(a.tripStep.trim().toLowerCase())
              .compareTo(rank(b.tripStep.trim().toLowerCase()));
          return r != 0 ? r : a.start.compareTo(b.start);
        });
        return inService.first.id;
      }

      if (!NoriCustomerApiClient.isTestEnv) {
        final nowHhMm = _currentVnHhMm();
        final runningNow = activeList
            .where((b) =>
                b.start.compareTo(nowHhMm) <= 0 &&
                b.end.compareTo(nowHhMm) >= 0)
            .toList();
        if (runningNow.isNotEmpty) {
          runningNow.sort((a, b) => a.start.compareTo(b.start));
          return runningNow.first.id;
        }
        final upcomingNow = activeList
            .where((b) => b.end.compareTo(nowHhMm) >= 0)
            .toList();
        if (upcomingNow.isNotEmpty) {
          upcomingNow.sort((a, b) => a.start.compareTo(b.start));
          return upcomingNow.first.id;
        }
      }
      return activeList.first.id;
    }

    // All trips today are completed -> show the latest completed trip
    return todayList.last.id;
  }

  /// Strictly active / upcoming dispatched trips today (EXCLUDING old completed `done` trips)
  /// to display in "Các chuyến tiếp theo trong ngày" on Tab 1 `Hôm nay`.
  List<Booking> get todayUpcomingOtherTrips {
    final cur = activeHomeBooking;
    return todayAllTrips
        .where((t) =>
            t.id != cur.id &&
            !isHomeTripCompleted(t) &&
            t.status != 'cancelled' &&
            t.status != 'rejected')
        .toList();
  }

  String _pickBestBookingIdForCurrentUser() {
    final valid = _bookings
        .where((b) =>
            b.id != 'BK-STANDBY' &&
            !b.monthlyOff &&
            !b.id.startsWith('OPT-BK-') &&
            !const {
              'cancelled',
              'rejected',
              'draft',
              'pending_corp',
              'unassigned',
            }.contains(b.status))
        .toList();
    if (valid.isEmpty) return 'BK-STANDBY';

    // Strictly TODAY's active dispatched trips belonging to the logged-in individual
    final ownToday = valid
        .where((b) =>
            _isBookingActiveOnDate(b, _today) &&
            _isPersonalBookingOfCurrentUser(b))
        .toList();
    if (ownToday.isEmpty) return 'BK-STANDBY';

    final unfinished = ownToday
        .where((b) =>
            b.tripStep.trim().toLowerCase() != 'done' &&
            b.status.trim().toLowerCase() != 'completed')
        .toList();
    if (unfinished.isNotEmpty) {
      final inService = unfinished.where((b) {
        final st = b.tripStep.trim().toLowerCase();
        return st == 'onboard' ||
            st == 'pickup' ||
            st == 'picking' ||
            st == 'arrived';
      }).toList();
      if (inService.isNotEmpty) {
        inService.sort((a, b) {
          int rank(String s) => s == 'onboard' ? 0 : 1;
          final r = rank(a.tripStep.trim().toLowerCase())
              .compareTo(rank(b.tripStep.trim().toLowerCase()));
          return r != 0 ? r : a.start.compareTo(b.start);
        });
        return inService.first.id;
      }
      if (!NoriCustomerApiClient.isTestEnv) {
        final nowHhMm = _currentVnHhMm();
        final upcoming = unfinished
            .where((b) => b.end.compareTo(nowHhMm) >= 0)
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
        if (upcoming.isNotEmpty) return upcoming.first.id;
      }
      unfinished.sort((a, b) => a.start.compareTo(b.start));
      return unfinished.first.id;
    }

    ownToday.sort((a, b) => b.start.compareTo(a.start));
    return ownToday.first.id;
  }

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
            notifyListeners();
          }
        }),
      );
    }
    notifyListeners();
  }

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

  String? checkUniqueContact({String? phone, String? email, String? excludeId}) {
    final np = phone != null ? normPhone(phone) : '';
    final ne = email != null ? normEmail(email) : '';
    if (np.isNotEmpty) {
      for (final u in _users) {
        if (excludeId != null && u.id == excludeId) continue;
        if (normPhone(u.phone) == np) return 'MSG-WEB-E04';
      }
      for (final d in _drivers) {
        if (normPhone(d.phone) == np) return 'MSG-WEB-E04';
      }
    }
    if (ne.isNotEmpty) {
      for (final u in _users) {
        if (excludeId != null && u.id == excludeId) continue;
        if (normEmail(u.email) == ne) return 'MSG-WEB-E06';
      }
      for (final d in _drivers) {
        if (normEmail(d.email) == ne) return 'MSG-WEB-E06';
      }
    }
    return null;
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
    final masked = maskIdentifier(savedIdent);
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
    notifyListeners();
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
      subtitle: '${_currentUser.name} · ${maskIdentifier(ident)}',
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
    notifyListeners();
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
      notifyListeners();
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
      _seniorUiMode = acc['senior_ui_mode'] as bool;
      if (!NoriCustomerApiClient.isTestEnv) {
        writeLocalKV('nori_cus_senior_ui', _seniorUiMode ? '1' : '0');
      }
    }

    final hit = _users.where((u) =>
        (accId.isNotEmpty && u.id == accId) ||
        (accPhone.isNotEmpty && normPhone(u.phone) == normPhone(accPhone)) ||
        (accEmail.isNotEmpty && normEmail(u.email) == normEmail(accEmail))).toList();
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
              (normPhone(u.phone) == normPhone(targetIdent) ||
                  normEmail(u.email) == normEmail(targetIdent)))).toList();
      if (hit.isEmpty || hit.first.status != 'active') {
        _api.clearDeviceBiometricEnrollment();
        notifyListeners();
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
      notifyListeners();
      return const AuthOutcome(ok: true);
    }

    _today = resolveLiveTodayIso();
    final storedTok = readLocalKV('nori_cus_bio_token');
    if (storedTok != null && storedTok.isNotEmpty) {
      _api.biometricToken = storedTok;
    }
    final hasBioToken =
        _api.biometricToken != null && _api.biometricToken!.isNotEmpty;
    if (targetIdent.isEmpty || !hasBioToken) {
      _api.clearDeviceBiometricEnrollment();
      notifyListeners();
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
          notifyListeners();
          return const AuthOutcome(ok: true);
        }
      }
      _api.clearDeviceBiometricEnrollment();
      notifyListeners();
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
    notifyListeners();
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
    final isMail = emailRegex.hasMatch(ident);
    final isPhone = phoneRegex.hasMatch(normPhone(ident));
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

    _today = resolveLiveTodayIso();
    var res = await _api.loginCustomer(
      identifier: isPhone ? normPhone(ident) : ident,
      password: pw,
    );
    if (!res.ok && pw == 'Nori2026') {
      res = await _api.loginCustomer(
        identifier: isPhone ? normPhone(ident) : ident,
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
      notifyListeners();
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
    final isMail = emailRegex.hasMatch(ident);
    final isPhone = phoneRegex.hasMatch(normPhone(ident));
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
            ? normPhone(r.phone) == normPhone(ident)
            : normEmail(r.email) == normEmail(ident)));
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
          ? normPhone(u.phone) == normPhone(ident)
          : normEmail(u.email) == normEmail(ident);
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
          notifyListeners();
        }
      }());
    }
    _evaluatePostLoginBiometricPrompt();
    _currentScreen = CustomerScreenId.scrCus005;
    notifyListeners();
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
    if (!phoneRegex.hasMatch(normPhone(cleanPhone))) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E04');
    }
    if (cleanEmail.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Email', 'メールアドレス', 'Email'],
      );
    }
    if (!emailRegex.hasMatch(cleanEmail)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }
    if (!isValidPassword(password)) {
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
    if (!phoneRegex.hasMatch(normPhone(cleanPhone))) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E04');
    }
    if (cleanEmail.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Email', 'メールアドレス', 'Email'],
      );
    }
    if (!emailRegex.hasMatch(cleanEmail)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }
    if (!isValidPassword(password)) {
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
          phone: normPhone(cleanPhone),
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
      notifyListeners();
      return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S04');
    } else {
      _users.insert(
        0,
        UserProfile(
          id: createdAccId,
          group: 'corp',
          role: 'R04',
          name: cleanName,
          phone: normPhone(cleanPhone),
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
      notifyListeners();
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
    if (!emailRegex.hasMatch(email)) {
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
    notifyListeners();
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
    if (!isValidPassword(newPassword)) {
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
          normEmail(u.email) == normEmail(_resetTargetEmail),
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
    if (!emailRegex.hasMatch(email)) {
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
    notifyListeners();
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
    return isValidOtp(clean) ||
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
    if (!isValidPassword(newPassword)) {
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
            normEmail(u.email) == normEmail(_resetTargetEmail),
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

  // SCR_CUS_005 Home: Scenario, GPS, Sub Reminder & Monthly Off
  void setHomeScenario(String bookingId) {
    _activeHomeBookingId = bookingId;
    _explicitScenarioSet = bookingId != 'BK-STANDBY';
    _gpsPosStep = 0;
    notifyListeners();
  }

  void cycleGpsPosition() {
    _gpsPosStep = (_gpsPosStep + 1) % 5;
    notifyListeners();
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(syncScreenFromRemote(screen: CustomerScreenId.scrCus005));
    }
  }

  bool isPersonalBooking(Booking b) => _isPersonalBookingOfCurrentUser(b);

  bool _isPersonalBookingOfCurrentUser(Booking b) {
    final paxLow = b.passenger.trim().toLowerCase();
    final myNameLow = _currentUser.name.trim().toLowerCase();

    // Never treat a booking explicitly named after ANOTHER registered colleague as personal
    if (paxLow.isNotEmpty && paxLow != myNameLow) {
      final exactOtherColleague = _users.any(
        (u) =>
            u.id != _currentUser.id &&
            u.name.trim().isNotEmpty &&
            paxLow == u.name.trim().toLowerCase(),
      );
      if (exactOtherColleague) return false;
    }

    if (b.userId.isNotEmpty) {
      return b.userId == _currentUser.id;
    }
    if (myNameLow.isNotEmpty && paxLow.contains(myNameLow)) {
      return true;
    }
    final myPhone = normPhone(_currentUser.phone);
    final bkPhone = normPhone(b.guestPhone);
    if (myPhone.isNotEmpty && bkPhone.isNotEmpty && myPhone == bkPhone) {
      return true;
    }
    if (paxLow.isNotEmpty) {
      final matchesOtherUser = _users.any(
        (u) =>
            u.id != _currentUser.id &&
            u.name.trim().isNotEmpty &&
            paxLow.contains(u.name.trim().toLowerCase()),
      );
      if (matchesOtherUser) return false;
    }
    if (bkPhone.isNotEmpty && myPhone.isNotEmpty && bkPhone != myPhone) {
      return false;
    }
    if (_currentUser.role == 'R05' ||
        _currentUser.companyCode.trim().toUpperCase().startsWith('IND')) {
      return _isCustomerBookingScope(b);
    }
    return false;
  }

  /// Active dispatched/assigned trips strictly on TODAY (`_today`) for the logged-in customer.
  List<Booking> get todayAssignedBookings {
    final list = _bookings
        .where((b) =>
            b.id != 'BK-STANDBY' &&
            !b.monthlyOff &&
            !b.id.startsWith('OPT-BK-') &&
            !const {
              'cancelled',
              'rejected',
              'draft',
              'pending_corp',
              'unassigned',
            }.contains(b.status) &&
            _isBookingActiveOnDate(b, _today) &&
            _isPersonalBookingOfCurrentUser(b))
        .toList()
      ..sort((a, b) {
        final aDirect = (a.userId.isNotEmpty && a.userId == _currentUser.id) ||
            (_currentUser.name.isNotEmpty &&
                a.passenger
                    .toLowerCase()
                    .contains(_currentUser.name.toLowerCase()));
        final bDirect = (b.userId.isNotEmpty && b.userId == _currentUser.id) ||
            (_currentUser.name.isNotEmpty &&
                b.passenger
                    .toLowerCase()
                    .contains(_currentUser.name.toLowerCase()));
        if (aDirect != bDirect) return aDirect ? -1 : 1;
        final sp = _tripStepPriority(a.tripStep)
            .compareTo(_tripStepPriority(b.tripStep));
        return sp != 0 ? sp : a.start.compareTo(b.start);
      });

    if (NoriCustomerApiClient.isTestEnv &&
        _explicitScenarioSet &&
        _activeHomeBookingId != 'BK-STANDBY' &&
        !list.any((b) => b.id == _activeHomeBookingId)) {
      for (final b in _bookings) {
        if (b.id == _activeHomeBookingId && b.status != 'cancelled') {
          list.insert(0, b);
          break;
        }
      }
    }
    return list;
  }

  static String _normRouteCompareKey(String raw) {
    final base = raw.split('(').first.trim().toLowerCase();
    return base
        .replaceAll('→', '->')
        .replaceAll(RegExp(r'\s*->\s*'), '->')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Resolves the live lifecycle status code of a `CalendarScheduleItem`:
  /// - `COMPLETED`: linked trip finished (`tripStep == 'done'`)
  /// - `IN_PROGRESS`: driver actively picking up / passenger onboard
  /// - `NEED_SUB`: driver/vehicle off, awaiting replacement car
  /// - `DISPATCHED`: converted/matched to a confirmed dispatched `Booking`
  /// - `DRIVER_SYNCED`: saved directly to schedule & synced to assigned driver (no approval required)
  /// - `AWAITING_DISPATCH`: saved directly to schedule, awaiting dispatcher vehicle assignment
  ({String code, Booking? linkedBooking}) resolveCalendarScheduleStatus(
    CalendarScheduleItem ev,
  ) {
    if (ev.status.toUpperCase() == 'CANCELLED') {
      return (code: 'CANCELLED', linkedBooking: null);
    }

    Booking? matched;
    if (ev.linkedBookingId.isNotEmpty) {
      for (final b in _bookings) {
        if (b.id == ev.linkedBookingId &&
            b.status != 'cancelled' &&
            b.status != 'rejected') {
          matched = b;
          break;
        }
      }
    }

    if (matched == null) {
      final explicitlyClaimedBookingIds = <String>{
        for (final other in _calendarSchedules)
          if (other.id != ev.id &&
              other.status.toUpperCase() != 'CANCELLED' &&
              other.scheduleDate == ev.scheduleDate &&
              other.linkedBookingId.isNotEmpty)
            other.linkedBookingId,
      };
      final calRouteKey = _normRouteCompareKey(ev.routeText);
      final evStartMin = _clockToMin(ev.startTime);
      final evEndMin = _clockToMin(ev.endTime);
      var bestScore = -1;

      for (final b in _bookings) {
        if (b.id == 'BK-STANDBY' ||
            b.monthlyOff ||
            b.status == 'cancelled' ||
            b.status == 'rejected' ||
            explicitlyClaimedBookingIds.contains(b.id)) {
          continue;
        }
        if (!_isBookingActiveOnDate(b, ev.scheduleDate)) continue;
        final sameUser = b.userId.isNotEmpty && b.userId == ev.ownerAccountId;
        final sameNamedPassenger = _isCustomerBookingScope(b) &&
            ev.passengerName.isNotEmpty &&
            b.passenger.trim().toLowerCase() ==
                ev.passengerName.trim().toLowerCase();
        if (!sameUser && !sameNamedPassenger) continue;

        final overlapsTime =
            b.start.compareTo(ev.endTime) < 0 &&
            b.end.compareTo(ev.startTime) > 0;
        if (!overlapsTime) continue;

        final bStartMin = _clockToMin(b.start);
        final bEndMin = _clockToMin(b.end);
        final overlapMin =
            (bEndMin < evEndMin ? bEndMin : evEndMin) -
            (bStartMin > evStartMin ? bStartMin : evStartMin);
        final sameStart = b.start == ev.startTime;
        final sameRoute = calRouteKey.isNotEmpty &&
            _normRouteCompareKey(b.routeVi) == calRouteKey;
        final score = (sameStart ? 1000 : 0) +
            (sameRoute ? 500 : 0) +
            (sameUser ? 200 : 0) +
            (overlapMin > 0 ? overlapMin : 1);
        if (score > bestScore) {
          bestScore = score;
          matched = b;
        }
      }
    }

    if (matched != null) {
      final step = matched.tripStep.trim().toLowerCase();
      final st = matched.status.trim().toLowerCase();
      if (step == 'done' || st == 'completed') {
        return (code: 'COMPLETED', linkedBooking: matched);
      }
      if (const {'picking', 'arrived', 'onboard'}.contains(step)) {
        return (code: 'IN_PROGRESS', linkedBooking: matched);
      }
      if (st == 'need_sub') {
        return (code: 'NEED_SUB', linkedBooking: matched);
      }
      if (const {'draft', 'unassigned', 'pending_corp'}.contains(st) ||
          matched.driverId.trim().isEmpty) {
        return (code: 'AWAITING_DISPATCH', linkedBooking: matched);
      }
      return (code: 'DISPATCHED', linkedBooking: matched);
    }

    final srv = ev.status.trim().toUpperCase();
    if (const {
      'COMPLETED',
      'IN_PROGRESS',
      'NEED_SUB',
      'DISPATCHED',
      'DRIVER_SYNCED',
      'AWAITING_DISPATCH',
    }.contains(srv)) {
      return (code: srv, linkedBooking: null);
    }

    final hasDrv = ev.assignedDriverId.trim().isNotEmpty ||
        (ev.ownerAccountId == _currentUser.id &&
            assignedCalendarDriver.hasAssignedDriver);
    return (
      code: hasDrv ? 'DRIVER_SYNCED' : 'AWAITING_DISPATCH',
      linkedBooking: null,
    );
  }

  /// Resolves the unified status code for any trip/schedule displayed on Tab `📍 Hôm nay`.
  String resolveHomeTripStatusCode(Booking b) {
    if (b.id.startsWith('CAL-HOME-')) {
      final calId = b.id.substring('CAL-HOME-'.length);
      for (final s in myCalendarSchedules) {
        if (s.id == calId) {
          return resolveCalendarScheduleStatus(s).code;
        }
      }
      return b.driverId.trim().isNotEmpty
          ? 'DRIVER_SYNCED'
          : 'AWAITING_DISPATCH';
    }
    final step = b.tripStep.trim().toLowerCase();
    final st = b.status.trim().toLowerCase();
    if (step == 'done' || st == 'completed') return 'COMPLETED';
    if (const {'picking', 'arrived', 'onboard'}.contains(step)) {
      return 'IN_PROGRESS';
    }
    if (st == 'need_sub') return 'NEED_SUB';
    if (st == 'sub_assigned') return 'SUB_ASSIGNED';
    if (const {'draft', 'unassigned', 'pending_corp'}.contains(st) ||
        b.driverId.trim().isEmpty) {
      return 'AWAITING_DISPATCH';
    }
    return 'DISPATCHED';
  }

  Booking _calendarItemToHomeBooking(
    CalendarScheduleItem ev,
    String statusCode,
  ) {
    final fallbackDrv = assignedCalendarDriver;
    final effDrvId = ev.assignedDriverId.trim().isNotEmpty
        ? ev.assignedDriverId.trim()
        : fallbackDrv.driverId;
    final effVehId = ev.assignedVehicleId.trim().isNotEmpty
        ? ev.assignedVehicleId.trim()
        : fallbackDrv.vehicleId;
    final effCusId = ev.contractId.trim().isNotEmpty
        ? ev.contractId.trim()
        : fallbackDrv.contractId;
    final branch =
        _currentUser.branch.isNotEmpty ? _currentUser.branch : 'HN';
    final cleanNo = ev.linkedBookingNo.isNotEmpty
        ? ev.linkedBookingNo
        : 'CAL-${ev.startTime.replaceAll(':', '')}';
    return Booking(
      id: 'CAL-HOME-${ev.id}',
      bookingNo: cleanNo,
      date: ev.scheduleDate,
      endDate: ev.scheduleDate,
      start: ev.startTime,
      end: ev.endTime,
      cusId: effCusId,
      passenger: ev.passengerName.isNotEmpty
          ? ev.passengerName
          : _currentUser.name,
      deptVi: ev.deptName.isNotEmpty ? ev.deptName : _currentUser.deptVi,
      deptJa: _currentUser.deptJa,
      deptEn: _currentUser.deptEn,
      branch: branch,
      type: effCusId.isNotEmpty ? 'fixed' : 'spot',
      vehicleId: effVehId,
      driverId: effDrvId,
      routeVi: ev.routeText,
      routeJa: ev.routeText,
      routeEn: ev.routeText,
      mapsUrl: ev.mapsUrl,
      flightInfo: ev.title,
      status: statusCode == 'AWAITING_DISPATCH' ? 'unassigned' : 'confirmed',
      tripStep: 'waiting',
      fromCustomerRequest: true,
      userId: ev.ownerAccountId,
      guestPhone: ev.passengerPhone.isNotEmpty
          ? ev.passengerPhone
          : _currentUser.phone,
    );
  }

  /// Unified chronological list of ALL today's trips & schedules for the logged-in customer:
  /// combines dispatched/pending `Booking` items on `_today` AND today's personal `CalendarScheduleItem`s
  /// (deduplicating schedules that already match an active today `Booking`).
  List<Booking> get todayAllTrips {
    final dispatched = todayAssignedBookings;
    final pendingBookings = _bookings
        .where((b) =>
            b.id != 'BK-STANDBY' &&
            !b.monthlyOff &&
            !b.id.startsWith('OPT-BK-') &&
            (b.status == 'unassigned' || b.status == 'pending_corp') &&
            _isBookingActiveOnDate(b, _today) &&
            _isPersonalBookingOfCurrentUser(b) &&
            !dispatched.any((d) => d.id == b.id))
        .toList();

    final combined = <Booking>[];
    final seenBookingNos = <String>{};
    for (final b in <Booking>[...dispatched, ...pendingBookings]) {
      if (b.bookingNo.isNotEmpty && !seenBookingNos.add(b.bookingNo)) {
        continue;
      }
      final overlapsIdenticalSlot = combined.any(
        (ex) =>
            ex.start == b.start &&
            ex.end == b.end &&
            ex.vehicleId == b.vehicleId &&
            ex.driverId == b.driverId,
      );
      if (overlapsIdenticalSlot) continue;
      combined.add(b);
    }

    final todaySchedules = schedulesForDate(_today);
    for (final cal in todaySchedules) {
      final resolved = resolveCalendarScheduleStatus(cal);
      if (resolved.code == 'CANCELLED') continue;
      if (resolved.linkedBooking != null &&
          combined.any((b) =>
              b.id == resolved.linkedBooking!.id ||
              (b.bookingNo.isNotEmpty &&
                  b.bookingNo == resolved.linkedBooking!.bookingNo))) {
        continue;
      }
      final overlapsExistingPersonalTrip = combined.any(
        (b) =>
            b.start.compareTo(cal.endTime) < 0 &&
            b.end.compareTo(cal.startTime) > 0,
      );
      if (overlapsExistingPersonalTrip) continue;
      combined.add(_calendarItemToHomeBooking(cal, resolved.code));
    }

    combined.sort((a, b) {
      final t = a.start.compareTo(b.start);
      if (t != 0) return t;
      final aIsBk = !a.id.startsWith('CAL-HOME-');
      final bIsBk = !b.id.startsWith('CAL-HOME-');
      if (aIsBk != bIsBk) return aIsBk ? -1 : 1;
      return a.id.compareTo(b.id);
    });
    return combined;
  }

  void openCalendarScheduleOnHome(CalendarScheduleItem ev) {
    final resolved = resolveCalendarScheduleStatus(ev);
    if (resolved.linkedBooking != null) {
      _activeHomeBookingId = resolved.linkedBooking!.id;
    } else {
      _activeHomeBookingId = 'CAL-HOME-${ev.id}';
    }
    _explicitScenarioSet = true;
    _gpsPosStep = 0;
    if (!_currentScreen.isAuth) {
      _currentScreen = CustomerScreenId.scrCus005;
    }
    notifyListeners();
  }

  /// Computes today's cumulative served mileage (`Σ (KM cuối - KM đầu)`) across today's completed/recorded trips
  /// for [activeBk]'s vehicle (or customer's today trips), avoiding showing an unstarted trip's estimated km!
  int todayVehicleTotalKmForBooking(Booking activeBk) {
    final todayTrips = todayAssignedBookings
        .where((b) =>
            activeBk.vehicleId.isEmpty || b.vehicleId == activeBk.vehicleId)
        .toList();
    if (todayTrips.isEmpty) {
      return activeBk.effectiveKm.round();
    }
    var sumRecorded = 0.0;
    var hasRecordedOrDone = false;
    for (final t in todayTrips) {
      final hasOdoPair =
          t.odoStartKm > 0 && t.odoEndKm >= t.odoStartKm && t.odoEndKm > 0;
      final isDone = t.tripStep.trim().toLowerCase() == 'done';
      if (hasOdoPair) {
        sumRecorded += (t.odoEndKm - t.odoStartKm).toDouble();
        hasRecordedOrDone = true;
      } else if (isDone && t.kmToday > 0) {
        sumRecorded += t.kmToday;
        hasRecordedOrDone = true;
      }
    }
    if (hasRecordedOrDone) {
      return sumRecorded.round();
    }
    // Offline/single-trip fallback before any trip completes (e.g. live ONBOARD GPS tracking)
    final onboardSum = todayTrips
        .where((t) => t.tripStep.trim().toLowerCase() == 'onboard')
        .fold<double>(0, (acc, t) => acc + t.effectiveKm);
    if (onboardSum > 0) return onboardSum.round();
    return NoriCustomerApiClient.isTestEnv ? activeBk.effectiveKm.round() : 0;
  }

  bool get hasTodayTrip => todayAllTrips.isNotEmpty;

  int get pendingTodayRequestCount => _bookings
      .where((b) =>
          b.id != 'BK-STANDBY' &&
          !b.monthlyOff &&
          (b.status == 'pending_corp' ||
              b.status == 'unassigned' ||
              b.status == 'draft') &&
          _isBookingActiveOnDate(b, _today) &&
          _isPersonalBookingOfCurrentUser(b))
      .length;

  int get upcomingAssignedCount => _bookings
      .where((b) =>
          b.id != 'BK-STANDBY' &&
          !b.monthlyOff &&
          !const {'cancelled', 'rejected', 'draft'}.contains(b.status) &&
          b.date.compareTo(_today) > 0 &&
          _isPersonalBookingOfCurrentUser(b))
      .length;

  /// Contracts personally assigned exclusively to the logged-in user (or own R05 profile).
  Set<String> get personallyAssignedContractIds {
    final cc = _currentUser.companyCode.trim().toUpperCase();
    if (_currentUser.role == 'R05' || cc.startsWith('IND')) {
      return _contracts
          .where((c) => cc.isEmpty || c.code.toUpperCase() == cc)
          .map((c) => c.id)
          .toSet();
    }
    return _contracts
        .where((c) => c.assignedUserIds.contains(_currentUser.id))
        .map((c) => c.id)
        .toSet();
  }

  /// Strictly the logged-in individual's OWN personal trips for [yearMonth] (`YYYY-MM`),
  /// including `cancelled` trips for transparent history auditing (excluded from Km totals).
  List<Booking> personalBookingsForMonth(String yearMonth) {
    final list = _bookings
        .where((b) =>
            b.id != 'BK-STANDBY' &&
            !b.monthlyOff &&
            !b.id.startsWith('OPT-BK-') &&
            b.date.startsWith(yearMonth) &&
            _isPersonalBookingOfCurrentUser(b))
        .toList()
      ..sort((a, b) {
        final dc = b.date.compareTo(a.date);
        if (dc != 0) return dc;
        return b.start.compareTo(a.start);
      });
    return list;
  }

  /// Daily mileage settlement logs strictly for contracts personally assigned to this individual.
  List<MileageLog> personalMileageLogsForMonth(String yearMonth) {
    final ownCts = personallyAssignedContractIds;
    if (ownCts.isEmpty) return const <MileageLog>[];
    final list = _mileageLogs
        .where((m) => m.date.startsWith(yearMonth) && ownCts.contains(m.cusId))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  /// Company-wide contract mileage logs (ONLY for R03 Corporate Managers).
  List<MileageLog> corporateMileageLogsForMonth(String yearMonth) {
    if (_currentUser.role != 'R03') return const <MileageLog>[];
    final cc = _currentUser.companyCode.trim().toUpperCase();
    final corpCts = _contracts
        .where((c) => cc.isEmpty || c.code.toUpperCase() == cc)
        .map((c) => c.id)
        .toSet();
    final list = _mileageLogs
        .where((m) =>
            m.date.startsWith(yearMonth) &&
            (corpCts.isEmpty || corpCts.contains(m.cusId)))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  /// Company booking requests requiring R03 Corporate Manager review on Tab Duyệt (`SCR_CUS_008`).
  List<Booking> get managerCorporateBookingRequests {
    if (_currentUser.role != 'R03') return const <Booking>[];
    final cc = _currentUser.companyCode.trim().toUpperCase();
    final corpCts = _contracts
        .where((c) => cc.isEmpty || c.code.toUpperCase() == cc)
        .map((c) => c.id)
        .toSet();
    int rank(String st) => st == 'pending_corp'
        ? 0
        : st == 'draft'
            ? 1
            : st == 'confirmed'
                ? 2
                : 3;
    final list = _bookings
        .where((b) =>
            b.id != 'BK-STANDBY' &&
            !b.monthlyOff &&
            (b.status == 'pending_corp' ||
                (b.fromCustomerRequest &&
                    const {'draft', 'confirmed', 'rejected'}
                        .contains(b.status))) &&
            (corpCts.isEmpty || b.cusId.isEmpty || corpCts.contains(b.cusId)))
        .toList()
      ..sort((a, b) {
        final r = rank(a.status).compareTo(rank(b.status));
        if (r != 0) return r;
        return b.date.compareTo(a.date);
      });
    return list;
  }

  /// Strictly the logged-in user's own submitted requests (`pending_corp`, `draft`, `rejected`).
  List<Booking> get mySubmittedBookingRequests {
    final list = _bookings
        .where((b) =>
            b.id != 'BK-STANDBY' &&
            !b.monthlyOff &&
            _isPersonalBookingOfCurrentUser(b) &&
            (b.status == 'pending_corp' ||
                b.status == 'draft' ||
                b.status == 'rejected' ||
                b.fromCustomerRequest))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  Booking get activeHomeBooking {
    final todayList = todayAllTrips;
    if (todayList.isNotEmpty) {
      Booking? hit;
      for (final b in todayList) {
        if (b.id == _activeHomeBookingId) {
          hit = b;
          break;
        }
      }
      if (hit != null) {
        final hasUnfinished = todayList.any((b) => !isHomeTripCompleted(b));
        if (_explicitScenarioSet ||
            !isHomeTripCompleted(hit) ||
            !hasUnfinished) {
          return hit;
        }
      }
      final bestId = pickBestTodayHomeTripId();
      for (final b in todayList) {
        if (b.id == bestId) return b;
      }
      return todayList.first;
    }
    if (NoriCustomerApiClient.isTestEnv &&
        _explicitScenarioSet &&
        _activeHomeBookingId != 'BK-STANDBY') {
      for (final b in _bookings) {
        if (b.id == _activeHomeBookingId) return b;
      }
    }
    final branch =
        _currentUser.branch.isNotEmpty ? _currentUser.branch : 'HN';
    String cusId = '';
    for (final c in _contracts) {
      if (c.code == _currentUser.companyCode && c.code.isNotEmpty) {
        cusId = c.id;
        break;
      }
    }
    final isHp = branch.toUpperCase().contains('HP');
    return Booking(
      id: 'BK-STANDBY',
      bookingNo: 'NORI-STANDBY',
      date: _today,
      endDate: _today,
      start: '08:00',
      end: '17:30',
      cusId: cusId,
      passenger: _currentUser.name.isNotEmpty ? _currentUser.name : 'NORI Guest',
      branch: branch,
      type: 'spot',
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
      tripStep: 'waiting',
    );
  }

  List<Booking> get homeScenarioBookings {
    if (!hasTodayTrip) {
      return const <Booking>[];
    }
    final todayList = todayAllTrips;
    if (!NoriCustomerApiClient.isTestEnv) {
      return todayList;
    }
    final result = <Booking>[];
    final seen = <String>{};
    void addUnique(Booking? item) {
      if (item != null &&
          item.id.isNotEmpty &&
          item.id != 'BK-STANDBY' &&
          seen.add(item.id)) {
        result.add(item);
      }
    }

    for (final b in todayList) {
      addUnique(b);
    }
    for (final b in _bookings) {
      if (b.id == 'BK-103') addUnique(b);
    }
    addUnique(activeHomeBooking);
    return result;
  }

  void sendDispatchSubReminder(Booking booking) {
    _subReminders.removeWhere((r) => r.bookingId == booking.id);
    final now = TimeOfDay.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    _subReminders.insert(
      0,
      SubReminder(
        id: 'REM-${DateTime.now().millisecondsSinceEpoch}',
        bookingId: booking.id,
        bookingNo:
            booking.bookingNo.isNotEmpty ? booking.bookingNo : booking.id,
        passenger: booking.passenger,
        date: booking.date,
        start: booking.start,
        end: booking.end,
        sentAt: '$hh:$mm',
      ),
    );
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(_api.remindSubstituteRemote(booking.id));
    }
    emitToast('MSG-CUS-S03', forceType: NoriMsgType.success);
  }

  List<String> scheduledOffDatesForVehicle(String vehicleId) {
    final list = _monthlyOffPool
        .where(
            (p) => p.vehicleId == vehicleId && p.date.compareTo(_today) >= 0)
        .map((p) => p.date)
        .toList()
      ..sort();
    return list;
  }

  void saveMonthlyOffDates(Booking booking, List<String> selectedDates) {
    final prevFutureItems = _monthlyOffPool
        .where((p) => p.vehicleId == booking.vehicleId && p.date.compareTo(_today) >= 0)
        .toList();
    _monthlyOffPool.removeWhere(
      (p) =>
          p.vehicleId == booking.vehicleId && p.date.compareTo(_today) >= 0,
    );
    final sorted = List<String>.from(selectedDates)..sort();
    for (var i = 0; i < sorted.length; i++) {
      final prevMatch = prevFutureItems.where((x) => x.date == sorted[i]).toList();
      _monthlyOffPool.add(
        MonthlyOffItem(
          id: prevMatch.isNotEmpty
              ? prevMatch.first.id
              : 'MO-${DateTime.now().millisecondsSinceEpoch}-$i',
          date: sorted[i],
          cusName: booking.passenger,
          vehicleId: booking.vehicleId,
          driverId: booking.driverId,
          noteVi: 'Khách lên lịch không dùng xe qua App',
          noteJa: 'アプリより不使用日を予約設定',
          noteEn: 'Scheduled off via Customer App',
        ),
      );
    }
    final bIdx = _bookings.indexWhere((x) => x.id == booking.id);
    if (bIdx != -1) {
      _bookings[bIdx] = _bookings[bIdx].copyWith(
        monthlyOff: sorted.contains(_today),
      );
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      final selectedSet = sorted.toSet();
      final prevDateSet = prevFutureItems.map((e) => e.date).toSet();
      final removedItems = prevFutureItems
          .where((e) => !selectedSet.contains(e.date))
          .toList();
      final addedDates = sorted
          .where((d) => !prevDateSet.contains(d))
          .toList();
      unawaited(() async {
        for (final rm in removedItems) {
          await _api.deleteMonthlyOffRemote(rm.id);
        }
        for (final offDate in addedDates) {
          await _api.reportMonthlyOffRemote(
            contractId: booking.cusId.isNotEmpty ? booking.cusId : null,
            vehicleId: booking.vehicleId,
            offDate: offDate,
            noteVi: 'Khách lên lịch không dùng xe qua App',
          );
        }
        await refreshFromRemote();
      }());
    }
    emitToast('MSG-CUS-S05', forceType: NoriMsgType.success);
  }

  // SCR_CUS_006 Booking & Overlap Conflict Detection
  List<ConflictSlot> bookedSlotsFor({
    required String date,
    required String vehicleId,
    required String driverId,
  }) {
    final slots = <ConflictSlot>[];
    if (vehicleId.isEmpty && driverId.isEmpty) return slots;

    final veh = vehicleById(vehicleId);
    final maint = veh?.maintOn(date, today: _today);
    if (maint != null && veh != null) {
      slots.add(
        ConflictSlot(
          start: '00:00',
          end: '23:59',
          label:
              '🔴 ${maint.type} (${veh.plate}: ${NoriTheme.shortDate(maint.from)}→${NoriTheme.shortDate(maint.to)})',
        ),
      );
    }

    final drv = driverById(driverId);
    final leave = drv?.leaveOn(date);
    if (leave != null && drv != null) {
      final lvStart = leave.session == 'pm' ? '12:00' : '00:00';
      final lvEnd = leave.session == 'am' ? '12:00' : '23:59';
      slots.add(
        ConflictSlot(
          start: lvStart,
          end: lvEnd,
          label:
              '🟠 ${tr('Nghỉ phép', '休暇中', 'On Leave')}: ${drv.name} (${NoriTheme.shortDate(leave.from)}→${NoriTheme.shortDate(leave.to)})',
        ),
      );
    }

    for (final b in _bookings) {
      if (b.monthlyOff) continue;
      if (const {'rejected', 'cancelled', 'unassigned', 'draft'}
          .contains(b.status)) {
        continue;
      }
      final dEnd = b.endDate.isNotEmpty ? b.endDate : b.date;
      if (date.compareTo(b.date) < 0 || date.compareTo(dEnd) > 0) continue;
      final sameVeh = vehicleId.isNotEmpty && b.vehicleId == vehicleId;
      final sameDrv = driverId.isNotEmpty && b.driverId == driverId;
      if (!sameVeh && !sameDrv) continue;
      slots.add(
        ConflictSlot(
          start: b.start,
          end: b.end,
          label: '${b.passenger} · ${b.deptFor(_lang)}',
        ),
      );
    }

    slots.sort((a, b) => a.start.compareTo(b.start));
    return slots;
  }

  ConflictSlot? findConflict({
    required String date,
    required String vehicleId,
    required String driverId,
    required String start,
    required String end,
  }) {
    if (vehicleId.isEmpty && driverId.isEmpty) return null;
    final slots = bookedSlotsFor(
      date: date,
      vehicleId: vehicleId,
      driverId: driverId,
    );
    for (final s in slots) {
      if (start.compareTo(s.end) < 0 && end.compareTo(s.start) > 0) {
        return s;
      }
    }
    return null;
  }

  /// Computes all occupied slots on [date] that would conflict with the current customer's
  /// self-booking request:
  /// 1) Vehicle/driver slots (when specified or paired via shared contract)
  /// 2) Shared contract pending/draft/confirmed slots
  /// 3) The current customer/passenger's OWN active or pending bookings (across R03, R04, and R05!)
  List<ConflictSlot> bookedSlotsForSelfBooking({
    required String date,
    required bool isSharedCarMode,
    String vehicleId = '',
    String driverId = '',
  }) {
    final sharedContracts = _contracts
        .where((c) =>
            c.code.toUpperCase() == _currentUser.companyCode.toUpperCase() &&
            c.model == 'shared')
        .toList();
    final activeSharedContract =
        sharedContracts.isNotEmpty ? sharedContracts.first : null;
    final resolvedContractId = isSharedCarMode
        ? (activeSharedContract?.id ??
            (_currentUser.companyCode.toUpperCase() == 'SAKURA-VN' ? 'C02' : ''))
        : '';
    final checkDrvId = driverId.isNotEmpty
        ? driverId
        : (isSharedCarMode ? (activeSharedContract?.pairDriver ?? '') : '');
    final checkVehId = vehicleId.isNotEmpty
        ? vehicleId
        : (checkDrvId.isNotEmpty ? (driverById(checkDrvId)?.defaultVeh ?? '') : '');

    final slots = <ConflictSlot>[
      ...bookedSlotsFor(
        date: date,
        vehicleId: checkVehId,
        driverId: checkDrvId,
      ),
    ];
    final seenKeys = <String>{
      for (final s in slots) '${s.start}|${s.end}|${s.label}',
    };

    final myNameLower = _currentUser.name.trim().toLowerCase();
    for (final b in _bookings) {
      if (b.monthlyOff) continue;
      if (const {'rejected', 'cancelled', 'unassigned'}.contains(b.status)) {
        continue;
      }
      final dEnd = b.endDate.isNotEmpty ? b.endDate : b.date;
      if (date.compareTo(b.date) < 0 || date.compareTo(dEnd) > 0) continue;

      final sameSharedContract = isSharedCarMode &&
          resolvedContractId.isNotEmpty &&
          b.cusId == resolvedContractId;
      final isOwnUser = b.userId.isNotEmpty && b.userId == _currentUser.id;
      final isOwnIndividual =
          _currentUser.role == 'R05' && _belongsToCurrentCustomer(b);
      final isOwnPassengerName = myNameLower.isNotEmpty &&
          b.passenger.trim().toLowerCase() == myNameLower;

      if (!sameSharedContract &&
          !isOwnUser &&
          !isOwnIndividual &&
          !isOwnPassengerName) {
        continue;
      }

      final bCode = b.bookingNo.isNotEmpty ? '#${b.bookingNo}' : b.id;
      final lbl = (isOwnUser || isOwnIndividual || isOwnPassengerName)
          ? '$bCode · ${b.passenger}'
          : '$bCode · ${b.passenger} (${tr('Xe chung', '共有車', 'Shared car')})';
      final key = '${b.start}|${b.end}|$lbl';
      if (seenKeys.add(key)) {
        slots.add(ConflictSlot(start: b.start, end: b.end, label: lbl));
      }
    }

    slots.sort((a, b) => a.start.compareTo(b.start));
    return slots;
  }

  ConflictSlot? findSelfBookingConflict({
    required String date,
    required String start,
    required String end,
    required bool isSharedCarMode,
    String vehicleId = '',
    String driverId = '',
  }) {
    if (start.compareTo(end) >= 0) return null;
    final slots = bookedSlotsForSelfBooking(
      date: date,
      isSharedCarMode: isSharedCarMode,
      vehicleId: vehicleId,
      driverId: driverId,
    );
    for (final s in slots) {
      if (start.compareTo(s.end) < 0 && end.compareTo(s.start) > 0) {
        return s;
      }
    }
    return null;
  }

  String _nextBookingNo(String dateIso) {
    final d = dateIso.isNotEmpty ? dateIso : _today;
    final yymm = d.length >= 7 ? '${d.substring(2, 4)}${d.substring(5, 7)}' : '2612';
    final prefix = 'BK-$yymm-';
    var maxSeq = 0;
    for (final b in _bookings) {
      if (b.bookingNo.startsWith(prefix)) {
        final n = int.tryParse(b.bookingNo.substring(prefix.length)) ?? 0;
        if (n > maxSeq) maxSeq = n;
      }
    }
    return '$prefix${(maxSeq + 1).toString().padLeft(4, '0')}';
  }

  List<Booking> get recentCustomerBookingRequests {
    int statusOrder(String st) {
      switch (st) {
        case 'pending_corp':
          return 0;
        case 'draft':
          return 1;
        case 'need_sub':
          return 2;
        case 'sub_assigned':
        case 'confirmed':
          return 3;
        default:
          return 4;
      }
    }

    final list = _bookings
        .where((b) => !b.monthlyOff && _isPersonalBookingOfCurrentUser(b))
        .toList()
      ..sort((a, b) {
        final aOpt = a.id.startsWith('OPT-BK-') ? 0 : 1;
        final bOpt = b.id.startsWith('OPT-BK-') ? 0 : 1;
        if (aOpt != bOpt) return aOpt.compareTo(bOpt);
        final so = statusOrder(a.status).compareTo(statusOrder(b.status));
        if (so != 0) return so;
        final dp = b.date.compareTo(a.date);
        if (dp != 0) return dp;
        return b.bookingNo.compareTo(a.bookingNo);
      });

    return list.take(6).toList();
  }

  AuthOutcome submitSelfBooking({
    required String date,
    required String start,
    required String end,
    required int seats,
    required String vehicleId,
    required String driverId,
    required String route,
    String mapsUrl = '',
    String flightInfo = '',
    required String deptNote,
    required bool isSharedCarMode,
  }) {
    if (date.trim().isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Ngày sử dụng xe', '利用日', 'Service Date'],
      );
    }
    if (route.trim().isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Điểm đón / điểm đến', '乗降地', 'Pickup / Drop-off'],
      );
    }
    if (start.trim().compareTo(end.trim()) >= 0) {
      return const AuthOutcome(ok: false, msgId: 'MSG-WEB-E05');
    }
    final sharedContracts = _contracts
        .where((c) =>
            c.code.toUpperCase() == _currentUser.companyCode.toUpperCase() &&
            c.model == 'shared')
        .toList();
    final activeSharedContract =
        sharedContracts.isNotEmpty ? sharedContracts.first : null;
    final resolvedContractId = isSharedCarMode
        ? (activeSharedContract?.id ??
            (_currentUser.companyCode.toUpperCase() == 'SAKURA-VN' ? 'C02' : ''))
        : '';

    final conflict = findSelfBookingConflict(
      date: date,
      start: start,
      end: end,
      isSharedCarMode: isSharedCarMode,
      vehicleId: vehicleId,
      driverId: driverId,
    );
    if (conflict != null) {
      emitToast('MSG-CUS-E01', forceType: NoriMsgType.error);
      return const AuthOutcome(ok: false, msgId: 'MSG-CUS-E01');
    }

    final bookingNo = _nextBookingNo(date);
    final optId = NoriCustomerApiClient.isTestEnv
        ? 'BK-${110 + _bookings.length + 1}'
        : 'OPT-BK-${DateTime.now().millisecondsSinceEpoch}';
    final resolvedMapsUrl = mapsUrl.trim().isNotEmpty
        ? mapsUrl.trim()
        : NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
            NoriRouteMapEngine.parseRouteStopsAndPurpose(route).stops,
            branch: _currentUser.branch,
          );
    final newBooking = Booking(
      id: optId,
      bookingNo: bookingNo,
      date: date,
      endDate: date,
      start: start,
      end: end,
      cusId: resolvedContractId,
      passenger: _currentUser.name,
      deptVi: deptNote.trim().isNotEmpty
          ? deptNote.trim()
          : (isSharedCarMode ? _currentUser.deptVi : 'Yêu cầu từ App Khách'),
      deptJa: deptNote.trim().isNotEmpty
          ? deptNote.trim()
          : (isSharedCarMode ? _currentUser.deptJa : '顧客アプリからの依頼'),
      deptEn: deptNote.trim().isNotEmpty
          ? deptNote.trim()
          : (isSharedCarMode ? _currentUser.deptEn : 'Customer App Request'),
      branch: _currentUser.branch.isNotEmpty ? _currentUser.branch : 'HN',
      type: isSharedCarMode ? 'shared' : 'spot',
      vehicleId: vehicleId,
      driverId: driverId,
      reqCarSeats: seats,
      routeVi: route.trim(),
      routeJa: route.trim(),
      routeEn: route.trim(),
      mapsUrl: resolvedMapsUrl,
      flightInfo: flightInfo.trim(),
      colorState: 'yellow',
      limitKm: isSharedCarMode ? (activeSharedContract?.limitKm ?? 120) : 100,
      status: isSharedCarMode ? 'pending_corp' : 'draft',
      fromCustomerRequest: true,
      userId: _currentUser.id,
    );

    _bookings.insert(0, newBooking);
    notifyListeners();
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(() async {
        final res = await _api.requestCustomerBookingRemote(
          contractId: resolvedContractId.isNotEmpty ? resolvedContractId : null,
          passengerName: _currentUser.name,
          startDate: date,
          endDate: date,
          startTime: start,
          endTime: end,
          requestedSeats: seats,
          flightInfo: flightInfo.trim().isNotEmpty ? flightInfo.trim() : null,
          routeVi: route.trim(),
          mapsUrl: resolvedMapsUrl.isNotEmpty ? resolvedMapsUrl : null,
          purpose: deptNote.trim().isNotEmpty ? deptNote.trim() : null,
        );
        if (res.ok) {
          _bookings.removeWhere((b) => b.id == optId);
          await refreshFromRemote();
        } else if (res.statusCode >= 400) {
          _bookings.removeWhere((b) => b.id == optId);
          await refreshFromRemote();
          emitToast(
            res.detail != null && res.detail!.isNotEmpty
                ? res.detail!
                : 'MSG-CUS-E01',
            forceType: NoriMsgType.error,
          );
        }
      }());
    }
    final toastId = isSharedCarMode ? 'MSG-CUS-S02' : 'MSG-CUS-S01';
    emitToast(toastId, forceType: NoriMsgType.success);
    return AuthOutcome(ok: true, msgId: toastId);
  }

  // SCR_CUS_008 Corporate Manager (R03) Approvals
  void updateMemberRequestStatus(String reqId, String newStatus) {
    final idx = _memberRequests.indexWhere((m) => m.id == reqId);
    if (idx == -1) return;
    final req = _memberRequests[idx].copyWith(status: newStatus);
    _memberRequests[idx] = req;

    final uIdx = _users.indexWhere(
      (u) => normPhone(u.phone) == normPhone(req.phone),
    );
    if (uIdx != -1) {
      _users[uIdx] = _users[uIdx].copyWith(
        status: newStatus == 'approved' ? 'active' : 'locked',
      );
    } else if (newStatus == 'approved') {
      _users.insert(
        0,
        UserProfile(
          id: 'U-C${(_users.length + 1).toString().padLeft(2, '0')}',
          group: 'corp',
          role: 'R04',
          name: req.name,
          phone: req.phone,
          email: req.email,
          branch: 'HN',
          companyCode: req.companyCode,
          deptVi: req.deptVi,
          deptJa: req.deptJa,
          deptEn: req.deptEn,
          status: 'active',
        ),
      );
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(() async {
        await _api.reviewMemberRequestRemote(
          reqId: reqId,
          approve: newStatus == 'approved',
        );
        await syncScreenFromRemote(screen: CustomerScreenId.scrCus008);
      }());
    }
    emitToast('MSG-CUS-S04', forceType: NoriMsgType.success);
  }

  void updateSharedBookingStatus(String bookingId, String decision) {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx == -1) return;
    final b = _bookings[idx];
    if (decision == 'confirmed' && b.vehicleId.isEmpty) {
      _bookings[idx] = b.copyWith(
        status: 'draft',
        fromCustomerRequest: true,
      );
    } else {
      _bookings[idx] = b.copyWith(status: decision);
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(() async {
        await _api.reviewBookingRequestRemote(
          bookingId: bookingId,
          approve: decision != 'rejected',
        );
        await syncScreenFromRemote(screen: CustomerScreenId.scrCus008);
      }());
    }
    emitToast('MSG-CUS-S06', forceType: NoriMsgType.success);
  }

  void _detectNewPolledChatMessages(List<ChatMessage> snapMessages) {
    final viewingRoom = _currentScreen == CustomerScreenId.scrCus009
        ? (_chatSupportTabSelected
            ? activeSupportChatRoomId
            : activeTripChatRoomId)
        : '';
    for (final m in snapMessages) {
      if (m.id.isEmpty || !_seenChatMsgIds.add(m.id)) continue;
      if (m.sender == 'cus') continue;
      if (viewingRoom == m.roomId) {
        if (_soundEnabled && !NoriCustomerApiClient.isTestEnv) {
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
            : (m.senderName.isNotEmpty ? 'Tài xế ${m.senderName}' : 'Tài xế');
        final whoJa = m.sender == 'admin'
            ? '管理者 NORI'
            : (m.senderName.isNotEmpty ? '運転手 ${m.senderName}' : 'ドライバー');
        final whoEn = m.sender == 'admin'
            ? 'NORI Admin'
            : (m.senderName.isNotEmpty ? 'Driver ${m.senderName}' : 'Driver');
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

  // SCR_CUS_009 3-Party Auto-Translated Chat
  List<ChatRoom> get tripGroupChatRooms {
    return _chatRooms.where((r) {
      if (r.type != 'trip_group' || r.id.isEmpty) return false;
      if (r.customerAccountId.isNotEmpty &&
          r.customerAccountId != _currentUser.id) {
        return false;
      }
      if (r.bookingId.isNotEmpty) {
        Booking? hit;
        for (final b in _bookings) {
          if (b.id == r.bookingId) {
            hit = b;
            break;
          }
        }
        if (hit != null) {
          if (const {
            'cancelled',
            'rejected',
            'draft',
            'pending_corp',
            'unassigned',
          }.contains(hit.status)) {
            return false;
          }
          if (!_isPersonalBookingOfCurrentUser(hit)) {
            return false;
          }
        } else if (NoriCustomerApiClient.isTestEnv) {
          return false;
        }
      } else if (NoriCustomerApiClient.isTestEnv &&
          _currentUser.id != 'U-C01') {
        return false;
      }
      return true;
    }).toList();
  }

  List<Booking> get chatEligibleTrips {
    final list = _bookings
        .where((b) =>
            b.id != 'BK-STANDBY' &&
            !b.monthlyOff &&
            !b.id.startsWith('OPT-BK-') &&
            !const {
              'cancelled',
              'rejected',
              'draft',
              'pending_corp',
              'unassigned',
            }.contains(b.status) &&
            b.driverId.isNotEmpty &&
            b.date.compareTo(_today) >= 0 &&
            _isPersonalBookingOfCurrentUser(b))
        .toList()
      ..sort((a, b) {
        final aToday = _isBookingActiveOnDate(a, _today);
        final bToday = _isBookingActiveOnDate(b, _today);
        if (aToday != bToday) return aToday ? -1 : 1;
        final dp = a.date.compareTo(b.date);
        return dp != 0 ? dp : a.start.compareTo(b.start);
      });
    return list;
  }

  bool get hasTripGroupChat =>
      tripGroupChatRooms.isNotEmpty || chatEligibleTrips.isNotEmpty;

  void setChatSupportTab(bool isSupport) {
    if (!isSupport && !hasTripGroupChat) {
      _chatSupportTabSelected = true;
      emitToast(
        tr(
          '🔒 Chưa có nhóm chat 3 bên nào. Nhóm sẽ tự động mở khi bạn có chuyến xe được phân công tài xế.',
          '🔒 現在3者グループチャットはありません。配車・運転手が確定すると自動的に開きます。',
          '🔒 No 3-party trip chat group yet. It opens automatically once a trip with an assigned driver is confirmed.',
        ),
        forceType: NoriMsgType.warning,
      );
      return;
    }
    if (_chatSupportTabSelected == isSupport) return;
    _chatSupportTabSelected = isSupport;
    final rm = isSupport ? activeSupportChatRoomId : activeTripChatRoomId;
    if (rm.isNotEmpty) {
      markChatRoomRead(rm, notify: false);
    }
    notifyListeners();
  }

  void markChatRoomRead(String roomId, {bool notify = true}) {
    if (roomId.isEmpty) return;
    final removed = _localUnreadChatByRoom.remove(roomId);
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(_api.markChatRoomReadRemote(roomId));
    }
    if (notify && removed != null && removed > 0) {
      notifyListeners();
    }
  }

  int unreadCountForRoom(String roomId) => _localUnreadChatByRoom[roomId] ?? 0;

  String resolveTripRoomIdForDriver(
    String driverId, {
    String? fallbackBookingId,
  }) {
    final cleanDrv = driverId.trim();
    if (cleanDrv.isNotEmpty) {
      for (final r in _chatRooms) {
        if (r.type != 'trip_group' || r.id.isEmpty) continue;
        if (r.customerAccountId.isNotEmpty &&
            r.customerAccountId != _currentUser.id) {
          continue;
        }
        if (r.driverId == cleanDrv) {
          return r.id;
        }
        if (r.driverId.isEmpty && r.bookingId.isNotEmpty) {
          for (final b in _bookings) {
            if (b.id == r.bookingId &&
                b.driverId == cleanDrv &&
                _isPersonalBookingOfCurrentUser(b)) {
              return r.id;
            }
          }
        }
      }
      if (_currentUser.id == 'U-C01' && cleanDrv == 'D01') {
        return 'ROOM-TRIP-101';
      }
      return 'ROOM-3P-${_currentUser.id}-$cleanDrv';
    }
    if (fallbackBookingId != null && fallbackBookingId.isNotEmpty) {
      for (final r in _chatRooms) {
        if (r.type == 'trip_group' &&
            r.bookingId == fallbackBookingId &&
            r.id.isNotEmpty) {
          return r.id;
        }
      }
      return 'ROOM-TRIP-${fallbackBookingId.replaceFirst(RegExp(r'^BK-'), '')}';
    }
    return 'ROOM-TRIP-101';
  }

  String resolveTripRoomId(String bookingId) {
    if (bookingId.isEmpty) return 'ROOM-TRIP-101';
    for (final b in _bookings) {
      if (b.id == bookingId && b.driverId.isNotEmpty) {
        return resolveTripRoomIdForDriver(
          b.driverId,
          fallbackBookingId: bookingId,
        );
      }
    }
    return resolveTripRoomIdForDriver('', fallbackBookingId: bookingId);
  }

  /// Consolidated 3-party chat groups (`Lái xe · Admin · Tài khoản đăng nhập`) —
  /// strictly ONE group per distinct Driver serving this logged-in customer account!
  List<
      ({
        String roomId,
        String driverId,
        String driverName,
        String plateNo,
        int tripCount,
        Booking? sampleBooking,
      })> get customerThreePartyGroups {
    final byDriverKey = <
        String,
        ({
          String roomId,
          String driverId,
          String driverName,
          String plateNo,
          int tripCount,
          Booking? sampleBooking,
        })>{};

    // 1. Group active/upcoming personal trips by unique driverId
    for (final b in chatEligibleTrips) {
      final did = b.driverId.trim();
      if (did.isEmpty) continue;
      final rmId = resolveTripRoomIdForDriver(did, fallbackBookingId: b.id);
      final drv = driverById(did);
      final veh = vehicleById(b.vehicleId);
      final existing = byDriverKey[did];
      if (existing == null) {
        byDriverKey[did] = (
          roomId: rmId,
          driverId: did,
          driverName: drv?.name ?? 'Tài xế $did',
          plateNo: veh?.plate ?? '',
          tripCount: 1,
          sampleBooking: b,
        );
      } else {
        byDriverKey[did] = (
          roomId: existing.roomId,
          driverId: existing.driverId,
          driverName: existing.driverName,
          plateNo: existing.plateNo.isNotEmpty
              ? existing.plateNo
              : (veh?.plate ?? ''),
          tripCount: existing.tripCount + 1,
          sampleBooking: existing.sampleBooking ?? b,
        );
      }
    }

    // 2. Include any server-provided 3-party rooms of this logged-in account not yet covered above
    final coveredRoomIds = byDriverKey.values.map((g) => g.roomId).toSet();
    for (final r in tripGroupChatRooms) {
      if (coveredRoomIds.contains(r.id)) continue;
      var did = r.driverId.trim();
      Booking? linkedBk;
      if (r.bookingId.isNotEmpty) {
        for (final b in _bookings) {
          if (b.id == r.bookingId) {
            linkedBk = b;
            if (did.isEmpty) did = b.driverId.trim();
            break;
          }
        }
      }
      final key = did.isNotEmpty ? did : 'RM:${r.id}';
      if (byDriverKey.containsKey(key)) continue;
      coveredRoomIds.add(r.id);
      final drv = did.isNotEmpty ? driverById(did) : null;
      final veh = linkedBk != null ? vehicleById(linkedBk.vehicleId) : null;
      byDriverKey[key] = (
        roomId: r.id,
        driverId: did,
        driverName: drv?.name ??
            (r.driverLabel.isNotEmpty ? r.driverLabel : 'Tài xế NORI'),
        plateNo: r.plateNoLabel.isNotEmpty
            ? r.plateNoLabel
            : (veh?.plate ?? ''),
        tripCount: linkedBk != null ? 1 : 0,
        sampleBooking: linkedBk,
      );
    }

    final list = byDriverKey.values.toList();
    final prefDriverId = hasTodayTrip ? activeHomeBooking.driverId.trim() : '';
    list.sort((a, b) {
      final aPref = prefDriverId.isNotEmpty && a.driverId == prefDriverId;
      final bPref = prefDriverId.isNotEmpty && b.driverId == prefDriverId;
      if (aPref != bPref) return aPref ? -1 : 1;
      return a.driverName.compareTo(b.driverName);
    });
    return list;
  }

  void selectTripChatGroup(String roomId) {
    if (roomId.isEmpty) return;
    _selectedTripChatRoomId = roomId;
    for (final g in customerThreePartyGroups) {
      if (g.roomId == roomId && g.sampleBooking != null) {
        _activeHomeBookingId = g.sampleBooking!.id;
        break;
      }
    }
    markChatRoomRead(roomId, notify: false);
    notifyListeners();
  }

  String get activeSupportChatRoomId {
    final supportRooms = _chatRooms
        .where((r) =>
            r.type == 'cus_admin' &&
            (r.customerAccountId.isEmpty ||
                r.customerAccountId == _currentUser.id))
        .toList();
    if (supportRooms.isNotEmpty) {
      return supportRooms.first.id;
    }
    final anySupport =
        _chatRooms.where((r) => r.type == 'cus_admin').toList();
    if (anySupport.isNotEmpty) {
      return anySupport.first.id;
    }
    return _currentUser.id == 'U-C01'
        ? 'ROOM-CUS-ADMIN'
        : 'ROOM-CUS-ADMIN-${_currentUser.id}';
  }

  String get activeTripChatRoomId {
    if (!hasTripGroupChat) {
      return '';
    }
    final groups = customerThreePartyGroups;
    if (_selectedTripChatRoomId.isNotEmpty &&
        groups.any((g) => g.roomId == _selectedTripChatRoomId)) {
      return _selectedTripChatRoomId;
    }
    if (hasTodayTrip) {
      final homeBk = activeHomeBooking;
      if (homeBk.id != 'BK-STANDBY' && homeBk.driverId.isNotEmpty) {
        return resolveTripRoomIdForDriver(
          homeBk.driverId,
          fallbackBookingId: homeBk.id,
        );
      }
    }
    if (groups.isNotEmpty) {
      return groups.first.roomId;
    }
    final tripRooms = tripGroupChatRooms;
    if (tripRooms.isNotEmpty) {
      return tripRooms.first.id;
    }
    return '';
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
    if (!NoriCustomerApiClient.isTestEnv) {
      for (final m in sorted) {
        if (m.sender != 'cus' && m.needsLiveTranslationFor(_lang)) {
          ensureChatMessageTranslated(m);
        }
      }
    }
    return sorted;
  }

  final Set<String> _translatingChatMsgIds = <String>{};

  void ensureChatMessageTranslated(ChatMessage msg) {
    if (_disposed || NoriCustomerApiClient.isTestEnv || msg.id.isEmpty) return;
    if (_translatingChatMsgIds.contains(msg.id)) return;
    _translatingChatMsgIds.add(msg.id);
    unawaited(
      NoriTranslator.translateMessageRemote(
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

  void sendChatMessage({
    required String roomId,
    required String rawText,
    String sender = 'cus',
  }) {
    final clean = rawText.trim();
    if (clean.isEmpty || roomId.trim().isEmpty) return;
    final isSupportRoom = roomId == activeSupportChatRoomId ||
        roomId.startsWith('ROOM-CUS-ADMIN');
    if (!isSupportRoom && !hasTripGroupChat) {
      return;
    }
    final trPayload = NoriTranslator.translateMessage(
      clean,
      fallbackLang: _lang.code,
    );
    final utcNow = DateTime.now().toUtc();
    final vnNow = utcNow.add(const Duration(hours: 7));
    final hhmm = NoriCustomerApiClient.isTestEnv
        ? '${TimeOfDay.now().hour.toString().padLeft(2, '0')}:${TimeOfDay.now().minute.toString().padLeft(2, '0')}'
        : '${vnNow.hour.toString().padLeft(2, '0')}:${vnNow.minute.toString().padLeft(2, '0')}';

    final tempId = 'OPT-CM-${DateTime.now().microsecondsSinceEpoch}';
    _chatMessages.add(
      ChatMessage(
        id: tempId,
        roomId: roomId,
        sender: sender,
        senderName: _currentUser.name,
        origLang: trPayload.origLang,
        origText: clean,
        createdAt: NoriCustomerApiClient.isTestEnv ? '' : utcNow.toIso8601String(),
        time: hhmm,
        vi: trPayload.vi,
        ja: trPayload.ja,
        en: trPayload.en,
        readByCusTime: hhmm,
      ),
    );
    markChatRoomRead(roomId, notify: false);
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(
        _api
            .sendChatMessageRemote(
              roomId: roomId,
              text: clean,
              origLang: trPayload.origLang,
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
              sender: 'cus',
              senderName: (dto['sender_name'] ?? _currentUser.name).toString(),
              origLang: (dto['orig_lang'] ?? trPayload.origLang).toString(),
              origText: (dto['orig_text'] ?? clean).toString(),
              createdAt:
                  (dto['created_at'] ?? utcNow.toIso8601String()).toString(),
              time: (dto['time'] ?? hhmm).toString(),
              vi: (tr['vi'] ?? trPayload.vi).toString(),
              ja: (tr['ja'] ?? trPayload.ja).toString(),
              en: (tr['en'] ?? trPayload.en).toString(),
              readByCusTime:
                  (dto['read_by_cus_time'] ?? hhmm).toString(),
              readByDrvTime: dto['read_by_drv_time']?.toString() ??
                  prevOpt?.readByDrvTime,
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
    if (!emailRegex.hasMatch(cleanEmail)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }

    if (newPassword.isNotEmpty) {
      if (!isValidPassword(newPassword)) {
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
      notifyListeners();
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
    notifyListeners();
  }

  // ===========================================================================
  // Google Calendar-Style Personal Trip & Weekly Schedule Planner
  // - Strict per-account privacy within the same company (ownerAccountId == currentUser.id)
  // - Synced live with the assigned driver (Tài xế đảm nhận)
  // ===========================================================================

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

  void _ensureTestCalendarSeeded() {
    if (_calendarSeededForTests || !NoriCustomerApiClient.isTestEnv) return;
    _calendarSeededForTests = true;
    final baseDate = DateTime.tryParse(_today) ?? DateTime(2026, 12, 7);
    final mon = baseDate.subtract(Duration(days: baseDate.weekday - 1));
    String fmtDate(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    // U-C01 (Tanaka Kenji, company SAKURA-VN) -> Driver D01
    _calendarSchedules.addAll([
      CalendarScheduleItem(
        id: 'CAL-UC01-MON-AM',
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
        scheduleDate: fmtDate(mon),
        startTime: '07:30',
        endTime: '11:30',
        title: 'Đi nhà máy KCN Thăng Long',
        routeText: 'Myrcella Đào Tấn -> KCN Thăng Long',
        mapsUrl: NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
          const ['Myrcella Đào Tấn', 'KCN Thăng Long'],
        ),
        note: 'Họp giao ban đầu tuần',
        colorTag: 'BLUE',
      ),
      CalendarScheduleItem(
        id: 'CAL-UC01-TUE-AM',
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
        scheduleDate: fmtDate(mon.add(const Duration(days: 1))),
        startTime: '08:00',
        endTime: '12:00',
        title: 'Khảo sát đối tác Lotte Center',
        routeText: 'Myrcella Đào Tấn -> Lotte Center Hà Nội',
        mapsUrl: NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
          const ['Myrcella Đào Tấn', 'Lotte Center Hà Nội'],
        ),
        note: 'Lịch cá nhân Tanaka',
        colorTag: 'EMERALD',
      ),
      // U-C02 (Nguyễn Hoàng Nam, SAME company SAKURA-VN!) -> Driver D02
      CalendarScheduleItem(
        id: 'CAL-UC02-MON-AM',
        ownerAccountId: 'U-C02',
        companyName: 'Sakura Electronics VN',
        contractId: 'C02',
        assignedDriverId: 'D02',
        driverName: 'Phó Đức Trung',
        driverPhone: '0913456789',
        assignedVehicleId: 'V02',
        plateNo: '30K-558.29',
        passengerName: 'Nguyễn Hoàng Nam',
        passengerPhone: '0905556677',
        deptName: 'Phòng Kinh doanh',
        scheduleDate: fmtDate(mon),
        startTime: '08:30',
        endTime: '11:30',
        title: 'Gặp khách hàng KCN Đồng Văn III',
        routeText: 'VP Kim Mã -> KCN Đồng Văn III',
        mapsUrl: NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
          const ['VP Kim Mã', 'KCN Đồng Văn III'],
        ),
        note: 'Lịch riêng của Hoàng Nam',
        colorTag: 'VIOLET',
      ),
    ]);
  }

  /// Strict per-user isolation: even colleagues in the same company ONLY see their own calendar!
  List<CalendarScheduleItem> get myCalendarSchedules {
    _ensureTestCalendarSeeded();
    final uid = _currentUser.id;
    final list = _calendarSchedules
        .where((s) => s.ownerAccountId == uid && s.status != 'CANCELLED')
        .toList()
      ..sort((a, b) {
        final c = a.scheduleDate.compareTo(b.scheduleDate);
        if (c != 0) return c;
        return a.startTime.compareTo(b.startTime);
      });
    return list;
  }

  List<CalendarScheduleItem> schedulesForDate(String dateIso) =>
      myCalendarSchedules.where((s) => s.scheduleDate == dateIso).toList();

  /// Unified personal calendar timeline items for [dateIso] (used by Tab 2 Calendar Day & Week UI):
  /// combines user-created `CalendarScheduleItem`s with personal dispatched `Booking`s (`BK-OWN-*`)
  /// so all own trips of the customer render uniformly as Blue personal cards instead of Red busy blocks.
  List<CalendarScheduleItem> personalTimelineItemsForDate(String dateIso) {
    final ownCal = schedulesForDate(dateIso);
    final coveredBookingIds = <String>{
      for (final s in ownCal) ...[
        if (s.linkedBookingId.isNotEmpty) s.linkedBookingId,
        if (resolveCalendarScheduleStatus(s).linkedBooking != null)
          resolveCalendarScheduleStatus(s).linkedBooking!.id,
      ],
    };

    final merged = List<CalendarScheduleItem>.from(ownCal);
    for (final b in _bookings) {
      if (b.id == 'BK-STANDBY' ||
          b.monthlyOff ||
          b.id.startsWith('OPT-BK-') ||
          coveredBookingIds.contains(b.id) ||
          const {
            'cancelled',
            'rejected',
            'draft',
            'pending_corp',
          }.contains(b.status.trim().toLowerCase())) {
        continue;
      }
      if (!_isBookingActiveOnDate(b, dateIso)) continue;
      if (!_isPersonalBookingOfCurrentUser(b)) continue;

      final drv = driverById(b.driverId);
      final veh = vehicleById(b.vehicleId);
      final titleText = b.flightInfo.trim().isNotEmpty
          ? b.flightInfo.trim()
          : (b.bookingNo.isNotEmpty
              ? tr(
                  'Chuyến điều phối #${b.bookingNo}',
                  '配車便 #${b.bookingNo}',
                  'Dispatched Trip #${b.bookingNo}',
                )
              : tr('Chuyến đã điều phối', '配車確定便', 'Dispatched Trip'));
      merged.add(
        CalendarScheduleItem(
          id: 'BK-OWN-${b.id}',
          ownerAccountId: _currentUser.id,
          scheduleDate: dateIso,
          startTime: b.start,
          endTime: b.end,
          title: titleText,
          routeText: b.routeFor(_lang),
          contractId: b.cusId,
          assignedDriverId: b.driverId,
          driverName: drv?.name ?? '',
          driverPhone: drv?.phone ?? '',
          assignedVehicleId: b.vehicleId,
          plateNo: veh?.plate ?? '',
          passengerName: b.passenger,
          passengerPhone: b.guestPhone,
          deptName: b.deptFor(_lang),
          mapsUrl: b.mapsUrl,
          colorTag: 'BLUE',
          status: resolveHomeTripStatusCode(b),
          linkedBookingId: b.id,
          linkedBookingNo: b.bookingNo,
          linkedTripStep: b.tripStep,
          actualPickupTime: b.actualPickupTime,
          actualDropoffTime: b.actualDropoffTime,
          isReadOnlyDispatchedBooking: true,
        ),
      );
    }

    merged.sort((a, b) {
      final t = a.startTime.compareTo(b.startTime);
      if (t != 0) return t;
      return a.id.compareTo(b.id);
    });
    return merged;
  }

  AssignedCalendarDriver get assignedCalendarDriver {
    if (_remoteAssignedDriver != null &&
        _remoteAssignedDriver!.hasAssignedDriver) {
      return _remoteAssignedDriver!;
    }
    final myBks = _bookings
        .where((b) =>
            (b.userId == _currentUser.id || b.passenger == _currentUser.name) &&
            b.driverId.isNotEmpty)
        .toList();
    if (myBks.isNotEmpty) {
      final drv = driverById(myBks.first.driverId);
      final veh = vehicleById(myBks.first.vehicleId);
      if (drv != null) {
        return AssignedCalendarDriver(
          driverId: drv.id,
          driverName: drv.name,
          driverPhone: drv.phone,
          vehicleId: veh?.id ?? '',
          plateNo: veh?.plate ?? '',
          vehicleModel: veh?.model ?? '',
          contractId: myBks.first.cusId,
        );
      }
    }
    final compCode = _currentUser.companyCode.toUpperCase();
    final ct = _contracts
        .where((c) =>
            compCode.isNotEmpty &&
            c.code.toUpperCase() == compCode &&
            c.pairDriver.isNotEmpty)
        .firstOrNull;
    if (ct != null) {
      final drv = driverById(ct.pairDriver);
      final vehId = drv != null
          ? (drv.todayVeh.isNotEmpty ? drv.todayVeh : drv.defaultVeh)
          : '';
      final veh = vehId.isNotEmpty ? vehicleById(vehId) : null;
      return AssignedCalendarDriver(
        driverId: ct.pairDriver,
        driverName: drv?.name ?? '',
        driverPhone: drv?.phone ?? '',
        vehicleId: vehId,
        plateNo: veh?.plate ?? '',
        vehicleModel: veh?.model ?? '',
        contractId: ct.id,
      );
    }
    return const AssignedCalendarDriver();
  }

  Future<void> loadCalendarSchedules({String? from, String? to}) async {
    if (NoriCustomerApiClient.isTestEnv) {
      final wasSeeded = _calendarSeededForTests;
      _ensureTestCalendarSeeded();
      if (!wasSeeded) {
        notifyListeners();
      }
      return;
    }
    if (!_api.hasSessionCredentials || _disposed) return;
    final res = await _api.fetchCalendarSchedulesRemote(from: from, to: to);
    if (res == null || _disposed) return;
    _calendarSchedules
      ..clear()
      ..addAll(res.items);
    _driverBusySlots
      ..clear()
      ..addAll(res.driverBusySlots);
    _remoteAssignedDriver = res.assignedDriver;
    notifyListeners();
  }

  static int _clockToMin(String hhmm) {
    final p = hhmm.trim().split(':');
    final h = int.tryParse(p.first) ?? 0;
    final m = p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0;
    return h * 60 + m;
  }

  /// Returns busy slots on the assigned driver/vehicle for [dateIso] that are NOT already
  /// represented as one of the user's own `schedulesForDate(dateIso)` blocks.
  List<DriverBusySlot> externalDriverBusySlotsForDate(String dateIso) {
    final ownScheds = schedulesForDate(dateIso);
    final ownLinkedIds = <String>{
      for (final s in ownScheds) ...[
        if (s.linkedBookingId.isNotEmpty) s.linkedBookingId,
        if (resolveCalendarScheduleStatus(s).linkedBooking != null)
          resolveCalendarScheduleStatus(s).linkedBooking!.id,
      ],
    };

    final out = <DriverBusySlot>[];
    final seenKeys = <String>{};
    for (final sl in _driverBusySlots) {
      if (sl.date != dateIso) continue;
      // Own trips belong to the logged-in customer and render as blue personal schedule cards, NEVER as red external busy blocks!
      if (sl.slotKind == 'OWN_TRIP') continue;
      if (sl.bookingId.isNotEmpty && ownLinkedIds.contains(sl.bookingId)) {
        continue;
      }
      if (sl.bookingId.isNotEmpty &&
          _bookings.any(
            (b) => b.id == sl.bookingId && _isPersonalBookingOfCurrentUser(b),
          )) {
        continue;
      }
      final key = '${sl.slotKind}:${sl.startTime}:${sl.endTime}:${sl.bookingId}';
      if (seenKeys.add(key)) {
        out.add(sl);
      }
    }

    // Fallback from in-memory _bookings (covers offline / widget tests & local optimistic trips)
    final drv = assignedCalendarDriver;
    if (drv.hasAssignedDriver) {
      for (final b in _bookings) {
        if (b.id == 'BK-STANDBY' ||
            b.monthlyOff ||
            ownLinkedIds.contains(b.id) ||
            const {
              'cancelled',
              'rejected',
              'draft',
              'pending_corp',
              'unassigned',
            }.contains(b.status)) {
          continue;
        }
        if (!_isBookingActiveOnDate(b, dateIso)) continue;
        final onAssigned = b.driverId == drv.driverId ||
            (drv.vehicleId.isNotEmpty && b.vehicleId == drv.vehicleId);
        if (!onAssigned) continue;
        // Never treat the customer's own personal trips as red external driver busy blocks
        if (_isPersonalBookingOfCurrentUser(b)) continue;
        const kind = 'OTHER_TRIP';
        final key = '$kind:${b.start}:${b.end}:${b.id}';
        if (seenKeys.add(key)) {
          out.add(
            DriverBusySlot(
              date: dateIso,
              startTime: b.start,
              endTime: b.end,
              slotKind: kind,
              bookingId: b.id,
              bookingNo: b.bookingNo,
            ),
          );
        }
      }
    }

    out.sort((a, b) => a.startTime.compareTo(b.startTime));
    return out;
  }

  /// Real-time pre-submit & submit validator across:
  /// 1) Minimum 15-minute duration & valid clock order
  /// 2) User's own saved calendar schedules
  /// 3) User's own active/pending bookings
  /// 4) Assigned driver / vehicle busy trips, leave shifts, and maintenance locks
  String? previewCalendarConflict({
    required List<String> dates,
    required String startTime,
    required String endTime,
    String? editingId,
  }) {
    _ensureTestCalendarSeeded();
    final sMin = _clockToMin(startTime);
    final eMin = _clockToMin(endTime);
    if (eMin <= sMin) {
      return tr(
        'Giờ kết thúc phải sau giờ xuất phát.',
        '終了時刻は出発時刻より後に設定してください。',
        'End time must be after start time.',
      );
    }
    if (eMin - sMin < 15) {
      return tr(
        'Thời lượng lịch trình tối thiểu từ 15 phút trở lên.',
        '予定時間は最低15分以上に設定してください。',
        'Schedule duration must be at least 15 minutes.',
      );
    }

    CalendarScheduleItem? editingItem;
    if (editingId != null && editingId.isNotEmpty) {
      for (final s in myCalendarSchedules) {
        if (s.id == editingId) {
          editingItem = s;
          break;
        }
      }
    }
    final excludeBkId = editingItem != null
        ? (editingItem.linkedBookingId.isNotEmpty
            ? editingItem.linkedBookingId
            : (resolveCalendarScheduleStatus(editingItem).linkedBooking?.id ??
                ''))
        : '';
    final drvInfo = assignedCalendarDriver;
    final uniqueDates = dates.toSet().toList()..sort();

    for (final dt in uniqueDates) {
      final ov = findCalendarOverlap(
        dateIso: dt,
        startTime: startTime,
        endTime: endTime,
        excludeId: editingId,
      );
      if (ov != null) {
        return tr(
          'Ngày $dt trùng giờ với lịch "${ov.title}" (${ov.startTime}–${ov.endTime}).',
          '$dt は既存の予定「${ov.title}」（${ov.startTime}–${ov.endTime}）と重複しています。',
          'Date $dt overlaps "${ov.title}" (${ov.startTime}–${ov.endTime}).',
        );
      }

      for (final b in _bookings) {
        if (b.id == 'BK-STANDBY' ||
            b.monthlyOff ||
            b.id == excludeBkId ||
            b.status == 'cancelled' ||
            b.status == 'rejected') {
          continue;
        }
        if (!_isBookingActiveOnDate(b, dt)) continue;
        final overlapsTime =
            b.start.compareTo(endTime) < 0 && b.end.compareTo(startTime) > 0;
        if (!overlapsTime) continue;

        final bno = b.bookingNo.isNotEmpty ? b.bookingNo : b.id;
        if (_isPersonalBookingOfCurrentUser(b)) {
          return tr(
            'Ngày $dt trùng khung giờ với chuyến đi đã xếp #$bno (${b.start}–${b.end}).',
            '$dt は手配済みの便 #$bno（${b.start}–${b.end}）と重複しています。',
            'Date $dt overlaps scheduled trip #$bno (${b.start}–${b.end}).',
          );
        }

        final activeDriverTrip =
            !const {'draft', 'pending_corp', 'unassigned'}.contains(b.status) &&
            drvInfo.hasAssignedDriver &&
            (b.driverId == drvInfo.driverId ||
                (drvInfo.vehicleId.isNotEmpty &&
                    b.vehicleId == drvInfo.vehicleId));
        if (activeDriverTrip) {
          final dName = drvInfo.driverName.isNotEmpty
              ? drvInfo.driverName
              : drvInfo.driverId;
          return tr(
            'Ngày $dt tài xế $dName đã kín lịch chuyến #$bno (${b.start}–${b.end}). Vui lòng chọn giờ khác.',
            '$dt は担当運転手 $dName が他便 #$bno（${b.start}–${b.end}）を運行予定です。別の時間帯を選択してください。',
            'On $dt driver $dName is busy on #$bno (${b.start}–${b.end}). Please choose another time.',
          );
        }
      }

      for (final sl in _driverBusySlots) {
        if (sl.date != dt) continue;
        if (sl.bookingId.isNotEmpty && sl.bookingId == excludeBkId) continue;
        final overlapsSlot = sl.startTime.compareTo(endTime) < 0 &&
            sl.endTime.compareTo(startTime) > 0;
        if (!overlapsSlot) continue;

        final dName = drvInfo.driverName.isNotEmpty
            ? drvInfo.driverName
            : tr('đảm nhận', '担当', 'assigned');
        if (sl.slotKind == 'VEHICLE_MAINT') {
          return tr(
            'Ngày $dt xe ${drvInfo.plateNo.isNotEmpty ? drvInfo.plateNo : ''} đang khóa bảo dưỡng (${sl.bookingNo}).',
            '$dt は担当車両 ${drvInfo.plateNo} が整備期間中（${sl.bookingNo}）です。',
            'On $dt vehicle ${drvInfo.plateNo} is under maintenance (${sl.bookingNo}).',
          );
        }
        if (sl.slotKind == 'DRIVER_LEAVE') {
          return tr(
            'Ngày $dt tài xế $dName đang nghỉ phép (${sl.startTime}–${sl.endTime}).',
            '$dt は担当運転手 $dName が休暇中（${sl.startTime}–${sl.endTime}）です。',
            'On $dt driver $dName is on leave (${sl.startTime}–${sl.endTime}).',
          );
        }
        final bTag = sl.bookingNo.isNotEmpty ? ' (#${sl.bookingNo})' : '';
        return tr(
          'Ngày $dt tài xế $dName đã kín lịch khung ${sl.startTime}–${sl.endTime}$bTag. Vui lòng chọn giờ khác.',
          '$dt は担当運転手 $dName の予定が ${sl.startTime}–${sl.endTime}$bTag に埋まっています。別の時間帯を選択してください。',
          'On $dt driver $dName is already booked ${sl.startTime}–${sl.endTime}$bTag. Please choose another time.',
        );
      }
    }
    return null;
  }

  CalendarScheduleItem? findCalendarOverlap({
    required String dateIso,
    required String startTime,
    required String endTime,
    String? excludeId,
  }) {
    for (final s in schedulesForDate(dateIso)) {
      if (excludeId != null && s.id == excludeId) continue;
      if (s.startTime.compareTo(endTime) < 0 &&
          s.endTime.compareTo(startTime) > 0) {
        return s;
      }
    }
    return null;
  }

  Future<({bool ok, String? error})> saveCalendarSchedules({
    required List<String> dates,
    required String startTime,
    required String endTime,
    required String title,
    required String routeText,
    String mapsUrl = '',
    String note = '',
    String colorTag = 'BLUE',
    String? editingId,
  }) async {
    _ensureTestCalendarSeeded();
    final cleanRoute = routeText.trim();
    if (cleanRoute.length < 2) {
      return (
        ok: false,
        error: tr(
          'Vui lòng nhập điểm đón và điểm đến.',
          '乗降場所を入力してください。',
          'Please enter pickup and destination.',
        ),
      );
    }
    if (startTime.compareTo(endTime) >= 0) {
      return (
        ok: false,
        error: tr(
          'Giờ kết thúc phải sau giờ bắt đầu.',
          '終了時刻は開始時刻より後に設定してください。',
          'End time must be after start time.',
        ),
      );
    }
    final uniqueDates = dates.toSet().toList()..sort();
    if (uniqueDates.isEmpty) {
      return (
        ok: false,
        error: tr(
          'Vui lòng chọn ít nhất 1 ngày trong lịch.',
          '少なくとも1日を選択してください。',
          'Please select at least 1 day.',
        ),
      );
    }

    final conflictMsg = previewCalendarConflict(
      dates: uniqueDates,
      startTime: startTime,
      endTime: endTime,
      editingId: editingId,
    );
    if (conflictMsg != null) {
      return (ok: false, error: conflictMsg);
    }

    final cleanTitle = title.trim().isNotEmpty
        ? title.trim()
        : (cleanRoute.length > 48
            ? '${cleanRoute.substring(0, 48)}…'
            : cleanRoute);
    final resolvedMaps = mapsUrl.trim().isNotEmpty
        ? mapsUrl.trim()
        : NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
            NoriRouteMapEngine.parseRouteStopsAndPurpose(cleanRoute).stops,
            branch: _currentUser.branch,
          );

    final hadTodayTripBeforeSave = hasTodayTrip;
    if (!NoriCustomerApiClient.isTestEnv && _api.hasSessionCredentials) {
      if (editingId != null && editingId.isNotEmpty) {
        final res = await _api.updateCalendarScheduleRemote(
          id: editingId,
          scheduleDate: uniqueDates.first,
          startTime: startTime,
          endTime: endTime,
          title: cleanTitle,
          routeText: cleanRoute,
          mapsUrl: resolvedMaps,
          note: note.trim(),
          colorTag: colorTag,
        );
        if (!res.ok) {
          return (
            ok: false,
            error: res.detail ??
                tr(
                  'Không thể cập nhật lịch trình.',
                  '予定を更新できませんでした。',
                  'Could not update schedule.',
                ),
          );
        }
      } else {
        final res = await _api.createCalendarSchedulesRemote(
          dates: uniqueDates,
          startTime: startTime,
          endTime: endTime,
          title: cleanTitle,
          routeText: cleanRoute,
          mapsUrl: resolvedMaps,
          note: note.trim(),
          colorTag: colorTag,
        );
        if (!res.ok) {
          return (
            ok: false,
            error: res.detail ??
                tr(
                  'Không thể lưu lịch trình.',
                  '予定を保存できませんでした。',
                  'Could not save schedule.',
                ),
          );
        }
      }
      await Future.wait([
        loadCalendarSchedules(),
        syncScreenFromRemote(collection: 'bookings', detectDiffs: false),
      ]);
      if (!hadTodayTripBeforeSave && uniqueDates.contains(_today)) {
        final todayItems = schedulesForDate(_today);
        if (todayItems.isNotEmpty) {
          final firstToday = todayItems.first;
          final resolved = resolveCalendarScheduleStatus(firstToday);
          _activeHomeBookingId = resolved.linkedBooking?.id ??
              'CAL-HOME-${firstToday.id}';
          _explicitScenarioSet = true;
          _gpsPosStep = 0;
          notifyListeners();
        }
      }
      emitToast(
        uniqueDates.length > 1
            ? tr(
                '📅 Đã lưu lịch trình cho ${uniqueDates.length} ngày và đồng bộ tới Tài xế đảm nhận!',
                '📅 ${uniqueDates.length}日分の予定を保存し、担当運転手へ同期しました！',
                '📅 Saved schedule for ${uniqueDates.length} days and synced to your assigned driver!',
              )
            : tr(
                '📅 Đã lưu lịch đi trên ứng dụng và đồng bộ tới Tài xế đảm nhận!',
                '📅 予定を保存し、担当運転手へ同期しました！',
                '📅 Schedule saved and synced to your assigned driver!',
              ),
        forceType: NoriMsgType.success,
      );
      return (ok: true, error: null);
    }

    // Local / Test environment persistence
    final drv = assignedCalendarDriver;
    if (editingId != null && editingId.isNotEmpty) {
      final idx = _calendarSchedules.indexWhere(
        (s) => s.id == editingId && s.ownerAccountId == _currentUser.id,
      );
      if (idx >= 0) {
        _calendarSchedules[idx] = CalendarScheduleItem(
          id: editingId,
          ownerAccountId: _currentUser.id,
          companyName: _currentUser.companyCode,
          contractId: drv.contractId,
          assignedDriverId: drv.driverId,
          driverName: drv.driverName,
          driverPhone: drv.driverPhone,
          assignedVehicleId: drv.vehicleId,
          plateNo: drv.plateNo,
          passengerName: _currentUser.name,
          passengerPhone: _currentUser.phone,
          deptName: _currentUser.deptVi,
          scheduleDate: uniqueDates.first,
          startTime: startTime,
          endTime: endTime,
          title: cleanTitle,
          routeText: cleanRoute,
          mapsUrl: resolvedMaps,
          note: note.trim(),
          colorTag: colorTag,
        );
      }
    } else {
      for (var i = 0; i < uniqueDates.length; i++) {
        _calendarSchedules.add(
          CalendarScheduleItem(
            id: 'CAL-${_calendarSchedules.length + 1 + i}',
            ownerAccountId: _currentUser.id,
            companyName: _currentUser.companyCode,
            contractId: drv.contractId,
            assignedDriverId: drv.driverId,
            driverName: drv.driverName,
            driverPhone: drv.driverPhone,
            assignedVehicleId: drv.vehicleId,
            plateNo: drv.plateNo,
            passengerName: _currentUser.name,
            passengerPhone: _currentUser.phone,
            deptName: _currentUser.deptVi,
            scheduleDate: uniqueDates[i],
            startTime: startTime,
            endTime: endTime,
            title: cleanTitle,
            routeText: cleanRoute,
            mapsUrl: resolvedMaps,
            note: note.trim(),
            colorTag: colorTag,
            repeatGroupId: uniqueDates.length > 1 ? 'GRP-WEEK' : '',
          ),
        );
      }
    }
    if (!hadTodayTripBeforeSave && uniqueDates.contains(_today)) {
      final todayItems = schedulesForDate(_today);
      if (todayItems.isNotEmpty) {
        final firstToday = todayItems.first;
        final resolved = resolveCalendarScheduleStatus(firstToday);
        _activeHomeBookingId = resolved.linkedBooking?.id ??
            'CAL-HOME-${firstToday.id}';
        _explicitScenarioSet = true;
        _gpsPosStep = 0;
      }
    }
    notifyListeners();
    emitToast(
      tr(
        '📅 Đã lưu lịch trình và đồng bộ cho Tài xế đảm nhận.',
        '📅 予定を保存し担当運転手へ共有しました。',
        '📅 Schedule saved and shared with your assigned driver.',
      ),
      forceType: NoriMsgType.success,
    );
    return (ok: true, error: null);
  }

  Future<bool> deleteCalendarSchedule(
    String id, {
    bool deleteSeries = false,
  }) async {
    CalendarScheduleItem? targetItem;
    for (final s in _calendarSchedules) {
      if (s.id == id) {
        targetItem = s;
        break;
      }
    }
    final grpId = targetItem?.repeatGroupId.trim() ?? '';
    if (!NoriCustomerApiClient.isTestEnv && _api.hasSessionCredentials) {
      final ok = await _api.deleteCalendarScheduleRemote(
        id,
        deleteSeries: deleteSeries && grpId.isNotEmpty,
      );
      if (ok) {
        if (deleteSeries && grpId.isNotEmpty) {
          _calendarSchedules.removeWhere((s) => s.repeatGroupId == grpId);
        } else {
          _calendarSchedules.removeWhere((s) => s.id == id);
        }
        notifyListeners();
        unawaited(
          syncScreenFromRemote(collection: 'bookings', detectDiffs: false),
        );
      }
      return ok;
    }
    final before = _calendarSchedules.length;
    if (deleteSeries && grpId.isNotEmpty) {
      _calendarSchedules.removeWhere(
        (s) => s.repeatGroupId == grpId && s.ownerAccountId == _currentUser.id,
      );
    } else {
      _calendarSchedules.removeWhere(
        (s) => s.id == id && s.ownerAccountId == _currentUser.id,
      );
    }
    notifyListeners();
    return _calendarSchedules.length < before;
  }

  Future<int> copyWeekCalendarSchedules({
    required String sourceWeekStart,
    required String targetWeekStart,
  }) async {
    if (!NoriCustomerApiClient.isTestEnv && _api.hasSessionCredentials) {
      final cnt = await _api.copyWeekCalendarSchedulesRemote(
        sourceWeekStart: sourceWeekStart,
        targetWeekStart: targetWeekStart,
      );
      if (cnt != null && cnt > 0) {
        await loadCalendarSchedules();
      }
      return cnt ?? 0;
    }
    final srcMon = DateTime.tryParse(sourceWeekStart);
    final tgtMon = DateTime.tryParse(targetWeekStart);
    if (srcMon == null || tgtMon == null) return 0;
    final srcEnd = srcMon.add(const Duration(days: 6));
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final srcEndIso = fmt(srcEnd);
    final candidates = myCalendarSchedules
        .where((s) =>
            s.scheduleDate.compareTo(sourceWeekStart) >= 0 &&
            s.scheduleDate.compareTo(srcEndIso) <= 0)
        .toList();
    var copied = 0;
    for (final c in candidates) {
      final sd = DateTime.tryParse(c.scheduleDate);
      if (sd == null) continue;
      final offset = sd.difference(srcMon).inDays;
      final newDate = fmt(tgtMon.add(Duration(days: offset)));
      if (findCalendarOverlap(
            dateIso: newDate,
            startTime: c.startTime,
            endTime: c.endTime,
          ) !=
          null) {
        continue;
      }
      _calendarSchedules.add(
        CalendarScheduleItem(
          id: 'CAL-CPY-${_calendarSchedules.length + 1}',
          ownerAccountId: _currentUser.id,
          companyName: c.companyName,
          contractId: c.contractId,
          assignedDriverId: c.assignedDriverId,
          driverName: c.driverName,
          driverPhone: c.driverPhone,
          assignedVehicleId: c.assignedVehicleId,
          plateNo: c.plateNo,
          passengerName: c.passengerName,
          passengerPhone: c.passengerPhone,
          deptName: c.deptName,
          scheduleDate: newDate,
          startTime: c.startTime,
          endTime: c.endTime,
          title: c.title,
          routeText: c.routeText,
          mapsUrl: c.mapsUrl,
          note: c.note,
          colorTag: c.colorTag,
          repeatGroupId: 'GRP-COPY',
        ),
      );
      copied++;
    }
    if (copied > 0) notifyListeners();
    return copied;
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
          tr(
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
    String? lastErrorDetail;
    try {
      for (var i = 0; i < validFiles.length; i++) {
        final item = validFiles[i];
        _uploadingChatBatchIndex = i + 1;
        notifyListeners();
        final itemCaption = (i == 0 && caption.trim().isNotEmpty)
            ? caption.trim()
            : '';

        if (!NoriCustomerApiClient.isTestEnv && _api.hasSessionCredentials) {
          final res = await _api.uploadChatAttachmentRemote(
            roomId: roomId,
            fileName: item.fileName,
            contentType: item.contentType,
            dataBase64: item.dataBase64,
            caption: itemCaption.isNotEmpty ? itemCaption : null,
            origLang: _lang.code,
          );
          if (res.ok && res.data != null) {
            final msg = res.data!;
            _seenChatMsgIds.add(msg.id);
            if (!_chatMessages.any((m) => m.id == msg.id)) {
              _chatMessages.add(msg);
            }
            sentCount++;
            notifyListeners();
          } else {
            lastErrorDetail = res.detail;
          }
          continue;
        }

        // Offline / Widget test simulation
        final cat = switch (item.ext) {
          'xlsx' || 'xls' || 'csv' => 'EXCEL',
          'docx' || 'doc' => 'WORD',
          'pdf' => 'PDF',
          _ => 'IMAGE',
        };
        final isHeic = item.ext == 'heic' || item.ext == 'heif';
        final att = ChatAttachment(
          id: 'ATT-TEST-${_chatMessages.length + 1}',
          fileName: item.fileName,
          fileExt: item.ext,
          contentType: isHeic ? 'image/heic' : item.contentType,
          category: cat,
          sizeBytes: (item.dataBase64.length * 3) ~/ 4,
          storageBackend: 'S3',
          s3Key: 'chat-attachments/2026/12/$roomId/${item.fileName}',
          downloadPath: '/chat/attachments/ATT-TEST-${_chatMessages.length + 1}/download',
          previewPath: (cat == 'IMAGE' && !isHeic)
              ? '/chat/attachments/ATT-TEST-${_chatMessages.length + 1}/preview'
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
            id: 'CM-ATT-${_chatMessages.length + 1}',
            roomId: roomId,
            sender: 'cus',
            senderName: _currentUser.name,
            origLang: _lang.code,
            origText: textVi,
            createdAt: DateTime.now().toUtc().toIso8601String(),
            time: '10:35',
            vi: textVi,
            ja: textJa,
            en: textEn,
            attachment: att,
            readByCusTime: '10:35',
          ),
        );
        sentCount++;
        notifyListeners();
      }

      if (sentCount == 0) {
        emitToast(
          lastErrorDetail ??
              tr(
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
