part of 'customer_store.dart';

extension CustomerStoreCalendarPlansExt on CustomerStore {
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
      final calRouteKey = CustomerStore._normRouteCompareKey(ev.routeText);
      final evStartMin = CustomerStore._clockToMin(ev.startTime);
      final evEndMin = CustomerStore._clockToMin(ev.endTime);
      var bestScore = -1;

      for (final b in _bookings) {
        if (b.id == 'BK-STANDBY' ||
            b.monthlyOff ||
            b.status == 'cancelled' ||
            b.status == 'rejected' ||
            explicitlyClaimedBookingIds.contains(b.id)) {
          continue;
        }
        if (!CustomerStore._isBookingActiveOnDate(b, ev.scheduleDate)) continue;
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

        final bStartMin = CustomerStore._clockToMin(b.start);
        final bEndMin = CustomerStore._clockToMin(b.end);
        final overlapMin =
            (bEndMin < evEndMin ? bEndMin : evEndMin) -
            (bStartMin > evStartMin ? bStartMin : evStartMin);
        final sameStart = b.start == ev.startTime;
        final sameRoute = calRouteKey.isNotEmpty &&
            CustomerStore._normRouteCompareKey(b.routeVi) == calRouteKey;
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
    if (step == 'onboard') {
      return 'IN_PROGRESS';
    }
    if (const {'pickup', 'picking', 'arrived'}.contains(step)) {
      return 'PICKING_UP';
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
            CustomerStore._isBookingActiveOnDate(b, _today) &&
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
    _notifyStore();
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
      if (!CustomerStore._isBookingActiveOnDate(b, dateIso)) continue;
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
          driverAvatarUrl: drv.avatarUrl,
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
        driverAvatarUrl: drv?.avatarUrl ?? '',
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
        _notifyStore();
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
    _notifyStore();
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
        if (!CustomerStore._isBookingActiveOnDate(b, dateIso)) continue;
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
    final sMin = CustomerStore._clockToMin(startTime);
    final eMin = CustomerStore._clockToMin(endTime);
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
        if (!CustomerStore._isBookingActiveOnDate(b, dt)) continue;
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
          _notifyStore();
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
    _notifyStore();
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
        _notifyStore();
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
    _notifyStore();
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
    if (copied > 0) _notifyStore();
    return copied;
  }
}
