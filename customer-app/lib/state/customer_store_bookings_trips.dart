part of 'customer_store.dart';

extension CustomerStoreBookingsTripsExt on CustomerStore {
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
            CustomerStore._isBookingActiveOnDate(b, _today) &&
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

  // SCR_CUS_005 Home: Scenario, GPS, Sub Reminder & Monthly Off
  void setHomeScenario(String bookingId) {
    _activeHomeBookingId = bookingId;
    _explicitScenarioSet = bookingId != 'BK-STANDBY';
    _gpsPosStep = 0;
    _notifyStore();
  }

  void cycleGpsPosition() {
    _gpsPosStep = (_gpsPosStep + 1) % 5;
    _notifyStore();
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
    final myPhone = CustomerStore.normPhone(_currentUser.phone);
    final bkPhone = CustomerStore.normPhone(b.guestPhone);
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
            CustomerStore._isBookingActiveOnDate(b, _today) &&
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
          CustomerStore._isBookingActiveOnDate(b, _today) &&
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

  /// Active pending company booking requests requiring R03 Corporate Manager review on Tab Duyệt (`SCR_CUS_008`).
  /// Approved (`draft`/`confirmed`) and `rejected` items are removed immediately from the pending queue.
  List<Booking> get managerCorporateBookingRequests {
    if (_currentUser.role != 'R03') return const <Booking>[];
    final cc = _currentUser.companyCode.trim().toUpperCase();
    final corpCts = _contracts
        .where((c) => cc.isEmpty || c.code.toUpperCase() == cc)
        .map((c) => c.id)
        .toSet();
    final list = _bookings
        .where((b) =>
            b.id != 'BK-STANDBY' &&
            !b.monthlyOff &&
            b.status == 'pending_corp' &&
            (corpCts.isEmpty ||
                b.cusId.isEmpty ||
                corpCts.contains(b.cusId) ||
                !NoriCustomerApiClient.isTestEnv))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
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
    _notifyStore();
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
  void _applyMemberDecisionLocal(String reqId, String newStatus) {
    final idx = _memberRequests.indexWhere((m) => m.id == reqId);
    if (idx == -1) return;
    final req = _memberRequests[idx].copyWith(status: newStatus);
    _memberRequests[idx] = req;

    final uIdx = _users.indexWhere(
      (u) => CustomerStore.normPhone(u.phone) == CustomerStore.normPhone(req.phone),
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
  }

  void updateMemberRequestStatus(String reqId, String newStatus) {
    if (_submittingApprovalIds.contains(reqId)) return;
    final idx = _memberRequests.indexWhere((m) => m.id == reqId);
    if (idx == -1) return;

    if (NoriCustomerApiClient.isTestEnv || !_api.useLiveTransport) {
      _applyMemberDecisionLocal(reqId, newStatus);
      emitToast(
        newStatus == 'approved' ? 'MSG-CUS-S04' : 'MSG-CUS-S07',
        forceType: NoriMsgType.success,
      );
      return;
    }

    _remoteSyncEpoch++;
    _submittingApprovalIds.add(reqId);
    _notifyStore();

    unawaited(() async {
      try {
        final approve = newStatus == 'approved';
        final res = await _api.reviewMemberRequestRemote(
          reqId: reqId,
          approve: approve,
        );
        if (_disposed) return;
        if (!res.ok) {
          emitToast(
            (res.detail != null && res.detail!.isNotEmpty)
                ? res.detail!
                : (res.code ?? 'MSG-COM-E01'),
            forceType: NoriMsgType.error,
          );
          await syncScreenFromRemote(
            screen: CustomerScreenId.scrCus008,
            force: true,
          );
          return;
        }
        _remoteSyncEpoch++;
        _applyMemberDecisionLocal(reqId, newStatus);
        emitToast(
          approve ? 'MSG-CUS-S04' : 'MSG-CUS-S07',
          forceType: NoriMsgType.success,
        );
        await syncScreenFromRemote(
          screen: CustomerScreenId.scrCus008,
          force: true,
        );
      } finally {
        _submittingApprovalIds.remove(reqId);
        if (!_disposed) _notifyStore();
      }
    }());
  }

  void _applyBookingDecisionLocal(String bookingId, String decision) {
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
  }

  void updateSharedBookingStatus(String bookingId, String decision) {
    if (_submittingApprovalIds.contains(bookingId)) return;
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx == -1) return;

    if (NoriCustomerApiClient.isTestEnv || !_api.useLiveTransport) {
      _applyBookingDecisionLocal(bookingId, decision);
      emitToast(
        decision == 'rejected' ? 'MSG-CUS-S07' : 'MSG-CUS-S06',
        forceType: NoriMsgType.success,
      );
      return;
    }

    _remoteSyncEpoch++;
    _submittingApprovalIds.add(bookingId);
    _notifyStore();

    unawaited(() async {
      try {
        final approve = decision != 'rejected';
        final res = await _api.reviewBookingRequestRemote(
          bookingId: bookingId,
          approve: approve,
        );
        if (_disposed) return;
        if (!res.ok) {
          emitToast(
            (res.detail != null && res.detail!.isNotEmpty)
                ? res.detail!
                : (res.code ?? 'MSG-CUS-E01'),
            forceType: NoriMsgType.error,
          );
          await syncScreenFromRemote(
            screen: CustomerScreenId.scrCus008,
            force: true,
          );
          return;
        }
        _remoteSyncEpoch++;
        _applyBookingDecisionLocal(bookingId, decision);
        emitToast(
          approve ? 'MSG-CUS-S06' : 'MSG-CUS-S07',
          forceType: NoriMsgType.success,
        );
        await syncScreenFromRemote(
          screen: CustomerScreenId.scrCus008,
          force: true,
        );
      } finally {
        _submittingApprovalIds.remove(bookingId);
        if (!_disposed) _notifyStore();
      }
    }());
  }
}
