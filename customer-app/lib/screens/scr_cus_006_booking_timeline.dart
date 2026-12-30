part of 'scr_cus_006_booking.dart';

extension _ScrCus006BookingTimelineExt on _ScrCus006BookingState {
  Widget _buildDayHourlyTimeline(
    CustomerStore store,
    AppLang lang,
    String dateIso,
  ) {
    final items = store.personalTimelineItemsForDate(dateIso);
    final busyBlocks = store.externalDriverBusySlotsForDate(dateIso);
    final dt = _parseIso(dateIso);
    final todayIso = store.today.isNotEmpty
        ? store.today
        : CustomerStore.resolveLiveTodayIso();

    var gridStartHour = 6;
    var gridEndHour = 21; // 21:00 closing line so 20:00 has a full 1h row
    for (final ev in items) {
      final sMin = _hhmmToMinutes(ev.startTime);
      final eMin = _hhmmToMinutes(ev.endTime);
      gridStartHour = math.min(gridStartHour, (sMin ~/ 60).clamp(0, 23));
      gridEndHour = math.max(gridEndHour, ((eMin + 59) ~/ 60).clamp(1, 24));
    }
    for (final sl in busyBlocks) {
      if (sl.slotKind == 'VEHICLE_MAINT' ||
          (sl.startTime == '00:00' && sl.endTime == '23:59')) {
        continue;
      }
      final sMin = _hhmmToMinutes(sl.startTime);
      final eMin = _hhmmToMinutes(sl.endTime);
      gridStartHour = math.min(gridStartHour, (sMin ~/ 60).clamp(0, 23));
      gridEndHour = math.max(gridEndHour, ((eMin + 59) ~/ 60).clamp(1, 24));
    }

    const hourHeight = 56.0;
    const timeAxisWidth = 48.0;
    const gridTopPad = 8.0;
    const gridBottomPad = 14.0;
    final totalHours = math.max(1, gridEndHour - gridStartHour);
    final stackHeight = gridTopPad + totalHours * hourHeight + gridBottomPad;

    // Optional current-time red line when viewing today
    double? nowLineTop;
    if (dateIso == todayIso && !store.apiClient.isOnline) {
      nowLineTop = null;
    } else if (dateIso == todayIso) {
      final vnNow = DateTime.now().toUtc().add(const Duration(hours: 7));
      final nowMin = vnNow.hour * 60 + vnNow.minute;
      if (nowMin >= gridStartHour * 60 && nowMin <= gridEndHour * 60) {
        nowLineTop =
            gridTopPad + ((nowMin - gridStartHour * 60) / 60.0) * hourHeight;
      }
    }

    final dayHoliday = VnHolidays.getHoliday(dateIso);
    final dayIsSunday = dt.weekday == DateTime.sunday;

    return Column(
      key: const Key('cal_day_hourly_timeline'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dayHoliday != null || dayIsSunday)
          Container(
            margin: const EdgeInsets.only(bottom: 7),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5.5),
            decoration: BoxDecoration(
              color: dayHoliday != null
                  ? const Color(0xFFFFE4E6)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: dayHoliday != null
                    ? const Color(0xFFFDA4AF)
                    : const Color(0xFFFECACA),
              ),
            ),
            child: Text(
              dayHoliday != null
                  ? '🇻🇳 ${dayHoliday.nameByLang(lang)}'
                  : '🔴 ${bi(lang, 'Chủ nhật — Ngày nghỉ cuối tuần', '日曜日 — 週末休日', 'Sunday — Weekend Day Off')}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: dayHoliday != null
                    ? const Color(0xFF9F1239)
                    : const Color(0xFFDC2626),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '🕒 ${_weekdayFull(lang, dt)} — ${bi(lang, 'Chạm vào khung giờ trống để thêm lịch nhanh', '空き時間をタップして予定を追加', 'Tap any empty hour slot to add a trip')}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: dayHoliday != null
                  ? const Color(0xFF9F1239)
                  : dayIsSunday
                      ? const Color(0xFFDC2626)
                      : NoriTheme.textBody,
            ),
          ),
        ),
        SizedBox(
          height: stackHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // 1. Background proportional hour rows + free-slot tap targets
              for (var hour = gridStartHour; hour < gridEndHour; hour++)
                Builder(
                  builder: (_) {
                    final slotTop =
                        gridTopPad + (hour - gridStartHour) * hourHeight;
                    final slotStartMin = hour * 60;
                    final slotEndMin = (hour + 1) * 60;
                    final isOccupied = items.any(
                          (ev) =>
                              _hhmmToMinutes(ev.startTime) < slotEndMin &&
                              _hhmmToMinutes(ev.endTime) > slotStartMin,
                        ) ||
                        busyBlocks.any(
                          (sl) =>
                              _hhmmToMinutes(sl.startTime) < slotEndMin &&
                              _hhmmToMinutes(sl.endTime) > slotStartMin,
                        );
                    final hourLbl = '${hour.toString().padLeft(2, '0')}:00';
                    return Positioned(
                      top: slotTop,
                      left: 0,
                      right: 0,
                      height: hourHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: timeAxisWidth,
                            child: Transform.translate(
                              offset: const Offset(0, -6),
                              child: Text(
                                hourLbl,
                                key: Key('day_grid_hour_$hour'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: NoriTheme.textSub,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: InkWell(
                              key: Key('day_slot_tap_$hour'),
                              onTap: isOccupied
                                  ? null
                                  : () => _prefillHourSlot(store, dateIso, hour),
                              child: Container(
                                decoration: const BoxDecoration(
                                  border: Border(
                                    top: BorderSide(color: Color(0xFFE2E8F0)),
                                  ),
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    height: 1,
                                    color: const Color(0xFFF8FAFC),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),

              // Closing bottom hour tick (e.g. 21:00)
              Positioned(
                top: gridTopPad + totalHours * hourHeight,
                left: 0,
                right: 0,
                height: 16,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: timeAxisWidth,
                      child: Transform.translate(
                        offset: const Offset(0, -6),
                        child: Text(
                          '${gridEndHour.toString().padLeft(2, '0')}:00',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: NoriTheme.textSub,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        height: 1,
                        color: const Color(0xFFE2E8F0),
                      ),
                    ),
                  ],
                ),
              ),

              // 2. Current-time red indicator line (when viewing Today)
              if (nowLineTop != null)
                Positioned(
                  top: nowLineTop,
                  left: timeAxisWidth - 4,
                  right: 0,
                  child: IgnorePointer(
                    child: Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: Color(0xFFEF4444),
                            shape: BoxShape.circle,
                          ),
                        ),
                        Expanded(
                          child: Container(
                            height: 1.5,
                            color: const Color(0xFFEF4444),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // 2b. Assigned Driver / Vehicle Busy Blocks (other trips, leave, maintenance)
              for (var i = 0; i < busyBlocks.length; i++)
                Builder(
                  builder: (_) {
                    final sl = busyBlocks[i];
                    final rawS = math.max(
                      gridStartHour * 60,
                      _hhmmToMinutes(sl.startTime),
                    );
                    final rawE = math.min(
                      gridEndHour * 60,
                      math.max(rawS + 30, _hhmmToMinutes(sl.endTime)),
                    );
                    if (rawE <= rawS) return const SizedBox.shrink();
                    final topOffset = gridTopPad +
                        ((rawS - gridStartHour * 60) / 60.0) * hourHeight +
                        1.0;
                    final blockHeight = math.max(
                      32.0,
                      ((rawE - rawS) / 60.0) * hourHeight - 2.0,
                    );
                    final busyLabel = sl.slotKind == 'VEHICLE_MAINT'
                        ? bi(
                            lang,
                            '🔧 Xe bảo dưỡng (${sl.startTime}–${sl.endTime})',
                            '🔧 車両整備中 (${sl.startTime}–${sl.endTime})',
                            '🔧 Vehicle Maintenance (${sl.startTime}–${sl.endTime})',
                          )
                        : sl.slotKind == 'DRIVER_LEAVE'
                            ? bi(
                                lang,
                                '🏖️ Tài xế nghỉ phép (${sl.startTime}–${sl.endTime})',
                                '🏖️ 運転手休暇中 (${sl.startTime}–${sl.endTime})',
                                '🏖️ Driver on Leave (${sl.startTime}–${sl.endTime})',
                              )
                            : bi(
                                lang,
                                '⛔ Tài xế/Xe đã kín lịch (${sl.startTime}–${sl.endTime}${sl.bookingNo.isNotEmpty ? ' · #${sl.bookingNo}' : ''})',
                                '⛔ 担当運転手・車両予約済 (${sl.startTime}–${sl.endTime}${sl.bookingNo.isNotEmpty ? ' · #${sl.bookingNo}' : ''})',
                                '⛔ Driver/Vehicle Busy (${sl.startTime}–${sl.endTime}${sl.bookingNo.isNotEmpty ? ' · #${sl.bookingNo}' : ''})',
                              );
                    return Positioned(
                      key: Key('cal_day_busy_$i'),
                      top: topOffset,
                      left: timeAxisWidth + 2,
                      right: 2,
                      height: blockHeight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF1F2).withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFDA4AF)),
                        ),
                        alignment: Alignment.topLeft,
                        child: Text(
                          busyLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.2,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF9F1239),
                          ),
                        ),
                      ),
                    );
                  },
                ),

              // 3. Foreground Google Calendar Proportional Spanned Event Blocks
              for (final ev in items)
                Builder(
                  builder: (_) {
                    final sMin = _hhmmToMinutes(ev.startTime);
                    final eMin = math.max(
                      sMin + 30,
                      _hhmmToMinutes(ev.endTime),
                    );
                    final topOffset = gridTopPad +
                        ((sMin - gridStartHour * 60) / 60.0) * hourHeight +
                        1.0;
                    final rawSpanHeight =
                        ((eMin - sMin) / 60.0) * hourHeight - 2.0;
                    final blockHeight = math.max(46.0, rawSpanHeight);
                    return Positioned(
                      key: Key('cal_day_span_${ev.id}'),
                      top: topOffset,
                      left: timeAxisWidth + 2,
                      right: 2,
                      height: blockHeight,
                      child: _buildDaySpannedEventCard(
                        store,
                        lang,
                        ev,
                        blockHeight: blockHeight,
                        startMin: sMin,
                        endMin: eMin,
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDaySpannedEventCard(
    CustomerStore store,
    AppLang lang,
    CalendarScheduleItem ev, {
    required double blockHeight,
    required int startMin,
    required int endMin,
  }) {
    final pal = _paletteFor(ev.colorTag);
    final resolved = store.resolveCalendarScheduleStatus(ev);
    final linkedNo = resolved.linkedBooking?.bookingNo.isNotEmpty == true
        ? resolved.linkedBooking!.bookingNo
        : ev.linkedBookingNo;
    final stMeta = _calendarStatusMeta(lang, resolved.code, linkedNo);
    final todayIso = store.today.isNotEmpty
        ? store.today
        : CustomerStore.resolveLiveTodayIso();
    final isEventToday = ev.scheduleDate == todayIso;
    final isCompact = blockHeight < 78.0;
    final showSpanFooter = blockHeight >= 165.0;

    return Container(
      key: Key('cal_event_${ev.id}'),
      decoration: BoxDecoration(
        color: pal.bg.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: pal.border, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D0F172A),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            10,
            isCompact ? 4 : 8,
            8,
            isCompact ? 4 : 8,
          ),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: pal.accent, width: 4.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${ev.startTime}–${ev.endTime} · ${ev.title}',
                              maxLines: isCompact ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: isCompact ? 11.8 : 12.8,
                                fontWeight: FontWeight.w800,
                                color: pal.text,
                              ),
                            ),
                          ),
                          if (ev.mapsUrl.isNotEmpty)
                            InkWell(
                              onTap: () {
                                NoriCustomerWebMapContext.setNext(
                                  NoriCustomerWebMapHint(
                                    routeText: ev.routeText,
                                    fallbackRouteVi: ev.routeText,
                                  ),
                                );
                                openExternalUrl(ev.mapsUrl);
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: Icon(
                                  Icons.map_outlined,
                                  size: 15.5,
                                  color: pal.accent,
                                ),
                              ),
                            ),
                          if (!ev.isReadOnlyDispatchedBooking) ...[
                            InkWell(
                              key: Key('btn_edit_cal_${ev.id}'),
                              onTap: () => unawaited(_startEditItem(store, ev)),
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: Icon(
                                  Icons.edit_outlined,
                                  size: 15.5,
                                  color: pal.text,
                                ),
                              ),
                            ),
                            InkWell(
                              key: Key('btn_del_cal_${ev.id}'),
                              onTap: () =>
                                  unawaited(_handleDeleteCalendarEvent(store, ev)),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 3),
                                child: Icon(
                                  Icons.delete_outline,
                                  size: 15.5,
                                  color: NoriTheme.danger,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (!isCompact) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              key: Key('badge_cal_status_${ev.id}'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: stMeta.bg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: stMeta.border),
                              ),
                              child: Text(
                                stMeta.label,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: stMeta.fg,
                                ),
                              ),
                            ),
                            if (isEventToday)
                              InkWell(
                                key: Key('btn_cal_open_today_${ev.id}'),
                                onTap: () => store.openCalendarScheduleOnHome(ev),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: NoriTheme.primaryBorder,
                                    ),
                                  ),
                                  child: Text(
                                    bi(
                                      lang,
                                      '📍 Xem ở Tab Hôm nay ➔',
                                      '📍 本日タブで表示 ➔',
                                      '📍 View in Today Tab ➔',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: NoriTheme.primary,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '📍 ${ev.routeText}',
                          style: TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w600,
                            color: pal.text,
                          ),
                        ),
                        if (ev.note.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            '📝 ${ev.note}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: NoriTheme.textSub,
                            ),
                          ),
                        ],
                        if (ev.driverName.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            '🧑‍✈️ ${ev.driverName}${ev.plateNo.isNotEmpty ? ' · 🚘 ${ev.plateNo}' : ''}',
                            style: TextStyle(
                              fontSize: 10.8,
                              fontWeight: FontWeight.w700,
                              color: pal.accent,
                            ),
                          ),
                        ],
                        _buildCalendarActualOvertimeLine(
                          lang,
                          ev,
                          resolved.linkedBooking,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (showSpanFooter)
                Container(
                  padding: const EdgeInsets.only(top: 5),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: pal.border.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: 13,
                        color: pal.accent,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          bi(
                            lang,
                            'Phủ khung giờ ${ev.startTime} → ${ev.endTime} (${_formatSpanDuration(lang, startMin, endMin)})',
                            '時間帯 ${ev.startTime} → ${ev.endTime}（${_formatSpanDuration(lang, startMin, endMin)}）',
                            'Spans ${ev.startTime} → ${ev.endTime} (${_formatSpanDuration(lang, startMin, endMin)})',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.6,
                            fontWeight: FontWeight.w800,
                            color: pal.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  ({String label, Color bg, Color border, Color fg}) _calendarStatusMeta(
    AppLang lang,
    String statusCode,
    String linkedBookingNo,
  ) {
    final bkSuffix =
        linkedBookingNo.isNotEmpty ? ' · #$linkedBookingNo' : '';
    switch (statusCode.toUpperCase()) {
      case 'COMPLETED':
        return (
          label: bi(
            lang,
            '✅ Đã hoàn thành$bkSuffix',
            '✅ 運行完了$bkSuffix',
            '✅ Completed$bkSuffix',
          ),
          bg: const Color(0xFFECFDF5),
          border: const Color(0xFF6EE7B7),
          fg: const Color(0xFF047857),
        );
      case 'IN_PROGRESS':
        return (
          label: bi(
            lang,
            '🚘 Đang phục vụ$bkSuffix',
            '🚘 運行中$bkSuffix',
            '🚘 In Progress$bkSuffix',
          ),
          bg: const Color(0xFFEFF6FF),
          border: const Color(0xFF93C5FD),
          fg: const Color(0xFF1D4ED8),
        );
      case 'NEED_SUB':
        return (
          label: bi(
            lang,
            '⚠️ Đang đổi xe thay thế$bkSuffix',
            '⚠️ 代車手配中$bkSuffix',
            '⚠️ Arranging Sub$bkSuffix',
          ),
          bg: const Color(0xFFFFFBEB),
          border: const Color(0xFFFCD34D),
          fg: const Color(0xFFB45309),
        );
      case 'DISPATCHED':
        return (
          label: bi(
            lang,
            '✅ Đã điều phối xe$bkSuffix',
            '✅ 配車確定$bkSuffix',
            '✅ Dispatched$bkSuffix',
          ),
          bg: const Color(0xFFECFDF5),
          border: const Color(0xFF6EE7B7),
          fg: const Color(0xFF047857),
        );
      case 'AWAITING_DISPATCH':
        return (
          label: bi(
            lang,
            '⏳ Đã lên lịch · Chờ xếp xe',
            '⏳ 登録済・配車手配待ち',
            '⏳ Saved · Awaiting Dispatch',
          ),
          bg: const Color(0xFFFFFBEB),
          border: const Color(0xFFFCD34D),
          fg: const Color(0xFFB45309),
        );
      case 'DRIVER_SYNCED':
      default:
        return (
          label: bi(
            lang,
            '📲 Đã lên lịch · Đã đồng bộ TX',
            '📲 登録済・運転手連携済',
            '📲 Saved · Synced to Driver',
          ),
          bg: const Color(0xFFF0FDFA),
          border: const Color(0xFF5EEAD4),
          fg: const Color(0xFF0F766E),
        );
    }
  }

  Widget _buildCalendarEventBlock(
    CustomerStore store,
    AppLang lang,
    CalendarScheduleItem ev,
  ) {
    final pal = _paletteFor(ev.colorTag);
    final resolved = store.resolveCalendarScheduleStatus(ev);
    final linkedNo = resolved.linkedBooking?.bookingNo.isNotEmpty == true
        ? resolved.linkedBooking!.bookingNo
        : ev.linkedBookingNo;
    final stMeta = _calendarStatusMeta(lang, resolved.code, linkedNo);
    final todayIso = store.today.isNotEmpty
        ? store.today
        : CustomerStore.resolveLiveTodayIso();
    final isEventToday = ev.scheduleDate == todayIso;

    return Container(
      key: Key('cal_event_${ev.id}'),
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: pal.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: pal.accent, width: 4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${ev.startTime}–${ev.endTime} · ${ev.title}',
                      style: TextStyle(
                        fontSize: 12.8,
                        fontWeight: FontWeight.w800,
                        color: pal.text,
                      ),
                    ),
                  ),
                  if (ev.mapsUrl.isNotEmpty)
                    InkWell(
                      onTap: () {
                        NoriCustomerWebMapContext.setNext(
                          NoriCustomerWebMapHint(
                            routeText: ev.routeText,
                            fallbackRouteVi: ev.routeText,
                          ),
                        );
                        openExternalUrl(ev.mapsUrl);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Icon(
                          Icons.map_outlined,
                          size: 16,
                          color: pal.accent,
                        ),
                      ),
                    ),
                  if (!ev.isReadOnlyDispatchedBooking) ...[
                    InkWell(
                      key: Key('btn_edit_cal_${ev.id}'),
                      onTap: () => unawaited(_startEditItem(store, ev)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: pal.text,
                        ),
                      ),
                    ),
                    InkWell(
                      key: Key('btn_del_cal_${ev.id}'),
                      onTap: () => unawaited(_handleDeleteCalendarEvent(store, ev)),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          Icons.delete_outline,
                          size: 16,
                          color: NoriTheme.danger,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    key: Key('badge_cal_status_${ev.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: stMeta.bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: stMeta.border),
                    ),
                    child: Text(
                      stMeta.label,
                      style: TextStyle(
                        fontSize: 10.6,
                        fontWeight: FontWeight.w800,
                        color: stMeta.fg,
                      ),
                    ),
                  ),
                  if (isEventToday)
                    InkWell(
                      key: Key('btn_cal_open_today_${ev.id}'),
                      onTap: () => store.openCalendarScheduleOnHome(ev),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: NoriTheme.primaryBorder),
                        ),
                        child: Text(
                          bi(
                            lang,
                            '📍 Xem ở Tab Hôm nay ➔',
                            '📍 本日タブで表示 ➔',
                            '📍 View in Today Tab ➔',
                          ),
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: NoriTheme.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '📍 ${ev.routeText}',
                style: TextStyle(
                  fontSize: 11.8,
                  fontWeight: FontWeight.w600,
                  color: pal.text,
                ),
              ),
              if (ev.note.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  '📝 ${ev.note}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: NoriTheme.textSub,
                  ),
                ),
              ],
              if (ev.driverName.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  '🧑‍✈️ ${ev.driverName}${ev.plateNo.isNotEmpty ? ' · 🚘 ${ev.plateNo}' : ''}',
                  style: TextStyle(
                    fontSize: 10.8,
                    fontWeight: FontWeight.w700,
                    color: pal.accent,
                  ),
                ),
              ],
              _buildCalendarActualOvertimeLine(
                lang,
                ev,
                resolved.linkedBooking,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCalendarActualOvertimeLine(
    AppLang lang,
    CalendarScheduleItem ev,
    Booking? linkedBk,
  ) {
    final pTime = (linkedBk?.actualPickupTime.trim().isNotEmpty == true)
        ? linkedBk!.actualPickupTime.trim()
        : ev.actualPickupTime.trim();
    final dTime = (linkedBk?.actualDropoffTime.trim().isNotEmpty == true)
        ? linkedBk!.actualDropoffTime.trim()
        : ev.actualDropoffTime.trim();
    if (pTime.isEmpty && dTime.isEmpty) {
      return const SizedBox.shrink();
    }
    final pLbl = pTime.isNotEmpty ? Booking.shortHhMm(pTime) : '—';
    final dLbl = dTime.isNotEmpty
        ? Booking.shortHhMm(dTime)
        : bi(lang, 'Đang đi…', '運行中…', 'In transit…');

    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(
        '🟢 ${bi(lang, 'Thực tế:', '実績:', 'Actual:')} $pLbl → $dLbl',
        style: const TextStyle(
          fontSize: 10.6,
          fontWeight: FontWeight.w800,
          color: Color(0xFF065F46),
        ),
      ),
    );
  }
}

class _MiniActionChip extends StatelessWidget {
  const _MiniActionChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
        decoration: BoxDecoration(
          color: active ? NoriTheme.primary : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: active ? NoriTheme.primary : NoriTheme.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : NoriTheme.textBody,
          ),
        ),
      ),
    );
  }
}
