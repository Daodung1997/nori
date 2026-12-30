part of 'driver_store.dart';

extension DriverStoreTripExecutionExt on DriverStore {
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
            autoSelectBooking: DriverStore._isBookingActiveOnDate(b, today),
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
          autoSelectBooking: DriverStore._isBookingActiveOnDate(b, today),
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
      if (DriverStore._isBookingActiveOnDate(b, today) &&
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
        .where((b) => _isOwnAssignedShift(b) && DriverStore._isBookingActiveOnDate(b, today))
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
    _notifyStore();
  }

  List<Booking> sameDayLegsForVehicle(String vehicleId) {
    if (vehicleId.isEmpty) return [activeBooking];
    final today = NoriI18n.todayIso;
    final legs = _bookings
        .where(
          (b) =>
              b.driverId == _loggedDriverId &&
              DriverStore._isBookingActiveOnDate(b, today) &&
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

  /// Returns the most recently completed earlier trip today on the same vehicle/driver,
  /// so when the next trip is in `TripStep.waiting` ("Nghỉ chờ"), the UI can clearly show
  /// that the vehicle finished the prior leg and is resting before departing for pickup.
  Booking? latestCompletedTripBefore(Booking current) {
    final legs = sameDayLegsForVehicle(current.vehicleId)
        .where((b) => b.id != current.id && b.tripStep == TripStep.done)
        .toList();
    if (legs.isEmpty) return null;
    legs.sort((a, b) {
      final aEnd =
          a.actualDropoffTime.trim().isNotEmpty ? a.actualDropoffTime : a.end;
      final bEnd =
          b.actualDropoffTime.trim().isNotEmpty ? b.actualDropoffTime : b.end;
      return aEnd.compareTo(bEnd);
    });
    return legs.last;
  }

  /// Explicitly reverts a trip from `TripStep.pickup` ("Đang đi đón") back to
  /// `TripStep.waiting` ("Chưa đón") before the passenger boards (`odoStartKm <= 0`).
  bool pausePickupToStandby(String bookingId) {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx < 0) return false;
    final current = _bookings[idx];
    if (current.tripStep != TripStep.pickup || current.odoStartKm > 0) {
      return false;
    }

    final updated = current.copyWith(tripStep: TripStep.waiting);
    _bookings[idx] = updated;
    emitToast(
      bi(
        '⏳ Đã chuyển chuyến về trạng thái «Chưa đón». Khi xuất phát hãy bấm «Đang đi đón».',
        '⏳ ステータスを「未迎車」に戻しました。出発時に「迎車中」を押してください。',
        '⏳ Trip status returned to "Not Picked Up". Tap "En Route" when departing.',
      ),
      forceType: NoriMsgType.info,
    );
    _notifyStore();

    if (!NoriDriverApiClient.isTestEnv) {
      unawaited(() async {
        final ok = await _api.advanceTripStepRemote(
          bookingId: bookingId,
          nextStepUpper: 'WAITING',
          gpsServiceKm: updated.kmToday,
        );
        if (ok) {
          await refreshFromRemote();
        }
      }());
    }
    return true;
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
    } else if (targetStep == TripStep.pickup) {
      emitToast(
        bi(
          '🚗 Đã chuyển sang trạng thái «Đang đi đón» (${updated.pickupStopGuess})!',
          '🚗 ステータスを「迎車中」（${updated.pickupStopGuess}）へ切り替えました！',
          '🚗 Status switched to "En Route" (${updated.pickupStopGuess})!',
        ),
        forceType: NoriMsgType.success,
      );
    } else {
      emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    }
    _notifyStore();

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
      _notifyStore();
      return;
    }
    if (!_api.hasSessionCredentials || _disposed) return;
    final items =
        await _api.fetchAssignedCustomerCalendar(from: from, to: to);
    if (items == null || _disposed) return;
    _customerCalendarItems
      ..clear()
      ..addAll(items);
    _notifyStore();
  }
}
