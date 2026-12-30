part of 'customer_store.dart';

extension CustomerStoreChatNotifsExt on CustomerStore {
  void dismissPushBanner() {
    _pushBannerTimer?.cancel();
    if (_activePushBanner != null) {
      _activePushBanner = null;
      _notifyStore();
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
    if (changed) _notifyStore();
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
    if (changed) _notifyStore();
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
      _notifyStore();
      return;
    }
    if (item.kind == 'CORP_APPROVAL_REQ') {
      if (!_currentScreen.isAuth) {
        _currentScreen = CustomerScreenId.scrCus008;
      }
      _notifyStore();
      return;
    }
    if (item.kind == 'CORP_APPROVED') {
      if (!_currentScreen.isAuth) {
        _currentScreen = CustomerScreenId.scrCus006;
      }
      _notifyStore();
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
          _notifyStore();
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
    _notifyStore();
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
    _notifyStore();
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
          _notifyStore();
        }
      });
    }
    _notifyStore();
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
      _notifyStore();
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
    _notifyStore();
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
      _notifyStore();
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
            autoSelectBooking: CustomerStore._isBookingActiveOnDate(b, _today),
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
          autoSelectBooking: CustomerStore._isBookingActiveOnDate(b, _today),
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
      if (CustomerStore._isBookingActiveOnDate(b, _today) &&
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
        final aToday = CustomerStore._isBookingActiveOnDate(a, _today);
        final bToday = CustomerStore._isBookingActiveOnDate(b, _today);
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
    _notifyStore();
  }

  void markChatRoomRead(String roomId, {bool notify = true}) {
    if (roomId.isEmpty) return;
    final removed = _localUnreadChatByRoom.remove(roomId);
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(_api.markChatRoomReadRemote(roomId));
    }
    if (notify && removed != null && removed > 0) {
      _notifyStore();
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
    _notifyStore();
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
        _notifyStore();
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
            _notifyStore();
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
            _notifyStore();
          }
        }),
      );
    }
    _notifyStore();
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
    _notifyStore();
    var sentCount = 0;
    String? lastErrorDetail;
    try {
      for (var i = 0; i < validFiles.length; i++) {
        final item = validFiles[i];
        _uploadingChatBatchIndex = i + 1;
        _notifyStore();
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
            _notifyStore();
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
        _notifyStore();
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
      _notifyStore();
    }
  }
}
