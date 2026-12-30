part of 'driver_store.dart';

extension DriverStoreReportsChatExt on DriverStore {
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
    if (!NoriDriverApiClient.isTestEnv && id.startsWith('AN-')) {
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
    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(_api.markAllAppNotificationsReadRemote());
    }
    if (changed) _notifyStore();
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
      _notifyStore();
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
    _notifyStore();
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
          _notifyStore();
        }
      });
    }
    _notifyStore();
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
      _notifyStore();
    }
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
    _notifyStore();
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
    _notifyStore();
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

  void markChatRoomRead(String roomId, {bool notify = true}) {
    if (roomId.isEmpty) return;
    final removed = _localUnreadChatByRoom.remove(roomId);
    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(_api.markChatRoomReadRemote(roomId));
    }
    if (notify && removed != null && removed > 0) {
      _notifyStore();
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
    return DriverStore.roomIdForBooking(bookingId);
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
    _notifyStore();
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
        _notifyStore();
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
    _notifyStore();
    var sentCount = 0;
    try {
      for (var i = 0; i < validFiles.length; i++) {
        final item = validFiles[i];
        _uploadingChatBatchIndex = i + 1;
        _notifyStore();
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
            _notifyStore();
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
        _notifyStore();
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
      _notifyStore();
    }
  }
}
