import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../core/utils/vn_holidays.dart';
import '../models/booking.dart';
import '../models/calendar_schedule_item.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';
import '../widgets/customer_schedule_composer_sheet.dart';
import '../widgets/driver_id_avatar.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_card.dart';
import '../widgets/nori_mobile_web_overlays.dart';
import '../widgets/nori_vn_date_picker_dialog.dart';

part 'scr_cus_006_booking_timeline.dart';

/// SCR_CUS_006 — Google Calendar-Style Personal Trip & Weekly Schedule Planner
/// - Replaces shared-car booking with personal weekly/daily itinerary planning
/// - Supports planning an entire week in advance (multi-day selection & copy previous week)
/// - Strict per-user privacy within the same company (`ownerAccountId == currentUser.id`)
/// - Syncs automatically to the assigned driver (`Tài xế đảm nhận`)
class ScrCus006Booking extends StatefulWidget {
  const ScrCus006Booking({super.key});

  @override
  State<ScrCus006Booking> createState() => _ScrCus006BookingState();
}

class _ScrCus006BookingState extends State<ScrCus006Booking> {
  String _selectedDateIso = CustomerStore.resolveLiveTodayIso();
  bool _initializedFromStore = false;
  String _viewMode = 'day'; // Default to current day hourly timeline ('day' | 'week')
  bool _hasSavedOnce = false;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedFromStore) {
      _initializedFromStore = true;
      final store = CustomerStoreScope.of(context);
      if (store.today.isNotEmpty) {
        _selectedDateIso = store.today;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(store.loadCalendarSchedules());
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _fmtIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  DateTime _parseIso(String iso) =>
      DateTime.tryParse(iso) ?? DateTime(2026, 12, 7);

  DateTime _mondayOf(DateTime d) =>
      DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));

  List<DateTime> get _activeWeekDays {
    final mon = _mondayOf(_parseIso(_selectedDateIso));
    return List<DateTime>.generate(7, (i) => mon.add(Duration(days: i)));
  }

  String _weekdayShort(AppLang lang, int weekday) {
    const vi = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
    const ja = ['月', '火', '水', '木', '金', '土', '日'];
    const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final idx = (weekday - 1).clamp(0, 6);
    return bi(lang, vi[idx], ja[idx], en[idx]);
  }

  String _weekdayFull(AppLang lang, DateTime dt) {
    const vi = [
      'Thứ 2',
      'Thứ 3',
      'Thứ 4',
      'Thứ 5',
      'Thứ 6',
      'Thứ 7',
      'Chủ nhật',
    ];
    const ja = ['月曜日', '火曜日', '水曜日', '木曜日', '金曜日', '土曜日', '日曜日'];
    const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final idx = (dt.weekday - 1).clamp(0, 6);
    final ddmm =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
    return '${bi(lang, vi[idx], ja[idx], en[idx])} · $ddmm';
  }

  ({Color bg, Color border, Color accent, Color text}) _paletteFor(String tag) {
    switch (tag.toUpperCase()) {
      case 'EMERALD':
        return (
          bg: const Color(0xFFECFDF5),
          border: const Color(0xFF6EE7B7),
          accent: const Color(0xFF059669),
          text: const Color(0xFF064E3B),
        );
      case 'AMBER':
        return (
          bg: const Color(0xFFFFFBEB),
          border: const Color(0xFFFCD34D),
          accent: const Color(0xFFD97706),
          text: const Color(0xFF78350F),
        );
      case 'VIOLET':
        return (
          bg: const Color(0xFFF5F3FF),
          border: const Color(0xFFC4B5FD),
          accent: const Color(0xFF7C3AED),
          text: const Color(0xFF4C1D95),
        );
      case 'ROSE':
        return (
          bg: const Color(0xFFFFF1F2),
          border: const Color(0xFFFDA4AF),
          accent: const Color(0xFFE11D48),
          text: const Color(0xFF881337),
        );
      default:
        return (
          bg: const Color(0xFFEFF6FF),
          border: const Color(0xFF93C5FD),
          accent: const Color(0xFF2563EB),
          text: const Color(0xFF1E3A8A),
        );
    }
  }

  void _shiftWeek(int deltaWeeks) {
    final next = _parseIso(_selectedDateIso).add(Duration(days: deltaWeeks * 7));
    final iso = _fmtIso(next);
    setState(() {
      _selectedDateIso = iso;
    });
  }

  void _selectDay(String dateIso) {
    setState(() {
      _selectedDateIso = dateIso;
    });
  }

  Future<void> _pickCalendarDateDialog(CustomerStore store) async {
    final pickedIso = await showNoriVnDatePickerDialog(
      context: context,
      lang: store.lang,
      initialDateIso: _selectedDateIso,
      todayIso: store.today.isNotEmpty
          ? store.today
          : CustomerStore.resolveLiveTodayIso(),
    );
    if (pickedIso != null && mounted) {
      setState(() {
        _selectedDateIso = pickedIso;
      });
    }
  }

  (String, String) _pickNextFreeWindow(CustomerStore store, String dateIso) {
    const candidateWindows = <(String, String)>[
      ('08:00', '10:00'),
      ('09:00', '11:00'),
      ('10:00', '12:00'),
      ('11:30', '13:15'),
      ('13:30', '15:30'),
      ('14:00', '16:00'),
      ('15:30', '17:30'),
      ('16:00', '18:00'),
      ('18:00', '20:00'),
    ];
    for (final win in candidateWindows) {
      if (store.previewCalendarConflict(
            dates: <String>[dateIso],
            startTime: win.$1,
            endTime: win.$2,
          ) ==
          null) {
        return win;
      }
    }
    return const ('08:00', '10:00');
  }

  Future<void> _openNewScheduleSheet(
    CustomerStore store, {
    String? dateIso,
    String? startTime,
    String? endTime,
  }) async {
    final targetDate = dateIso ?? _selectedDateIso;
    setState(() {
      _selectedDateIso = targetDate;
    });
    final defaultWin = _hasSavedOnce
        ? _pickNextFreeWindow(store, targetDate)
        : const ('08:00', '11:30');
    await CustomerScheduleComposerSheet.show(
      context,
      store: store,
      initialDraft: CustomerScheduleDraft(
        selectedDateIso: targetDate,
        selectedBatchDates: <String>{targetDate},
        startTime: startTime ?? defaultWin.$1,
        endTime: endTime ?? defaultWin.$2,
        title: _hasSavedOnce ? '' : 'Đi làm việc tại KCN Thăng Long',
        routeText: _hasSavedOnce
            ? ''
            : 'Lotte Center -> KCN Thăng Long (Họp đối tác)',
      ),
      onSaved: (savedFirstDate) {
        if (!mounted) return;
        setState(() {
          _hasSavedOnce = true;
          _selectedDateIso = savedFirstDate;
        });
      },
    );
  }

  Future<void> _startEditItem(
    CustomerStore store,
    CalendarScheduleItem item,
  ) async {
    setState(() {
      _selectedDateIso = item.scheduleDate;
    });
    await CustomerScheduleComposerSheet.show(
      context,
      store: store,
      initialDraft: CustomerScheduleDraft(
        selectedDateIso: item.scheduleDate,
        selectedBatchDates: <String>{item.scheduleDate},
        editingId: item.id,
        startTime: item.startTime,
        endTime: item.endTime,
        colorTag: item.colorTag,
        title: item.title,
        routeText: item.routeText,
        mapsUrl: item.mapsUrl,
        note: item.note,
      ),
      onSaved: (savedFirstDate) {
        if (!mounted) return;
        setState(() {
          _hasSavedOnce = true;
          _selectedDateIso = savedFirstDate;
        });
      },
    );
  }

  void _prefillHourSlot(CustomerStore store, String dateIso, int hour) {
    final st = '${hour.toString().padLeft(2, '0')}:00';
    final endHour = (hour + 2).clamp(0, 23);
    final et = '${endHour.toString().padLeft(2, '0')}:00';
    unawaited(
      _openNewScheduleSheet(
        store,
        dateIso: dateIso,
        startTime: st,
        endTime: et,
      ),
    );
  }

  int _hhmmToMinutes(String hhmm) {
    final parts = hhmm.trim().split(':');
    final h = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final m = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
    return h * 60 + m;
  }

  Future<void> _handleDeleteCalendarEvent(
    CustomerStore store,
    CalendarScheduleItem ev,
  ) async {
    final grp = ev.repeatGroupId.trim();
    final seriesPeers = grp.isEmpty
        ? 0
        : store.myCalendarSchedules
            .where((s) => s.repeatGroupId.trim() == grp)
            .length;
    if (seriesPeers <= 1) {
      await store.deleteCalendarSchedule(ev.id);
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        final lang = store.lang;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  bi(
                    lang,
                    'Xóa lịch trình lặp theo tuần',
                    '週間スケジュール予定の削除',
                    'Delete Weekly Schedule Item',
                  ),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: NoriTheme.text,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${ev.scheduleDate} · ${ev.startTime}–${ev.endTime} · ${ev.title}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: NoriTheme.textSub,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const Key('btn_del_cal_single'),
                  onPressed: () => Navigator.of(ctx).pop('single'),
                  icon: const Icon(Icons.event_busy_outlined, size: 18),
                  label: Text(
                    bi(
                      lang,
                      'Chỉ xóa ngày ${ev.scheduleDate}',
                      'この日 (${ev.scheduleDate}) のみ削除',
                      'Delete only ${ev.scheduleDate}',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  key: const Key('btn_del_cal_series'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: NoriTheme.danger,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.of(ctx).pop('series'),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  label: Text(
                    bi(
                      lang,
                      'Xóa cả chuỗi tuần này ($seriesPeers buổi)',
                      'この週間シリーズ全体を削除 ($seriesPeers 件)',
                      'Delete entire weekly series ($seriesPeers items)',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || choice == null) return;
    await store.deleteCalendarSchedule(
      ev.id,
      deleteSeries: choice == 'series',
    );
  }

  Future<void> _handleCopyPrevWeek(CustomerStore store) async {
    final curMon = _mondayOf(_parseIso(_selectedDateIso));
    final prevMon = curMon.subtract(const Duration(days: 7));
    final copied = await store.copyWeekCalendarSchedules(
      sourceWeekStart: _fmtIso(prevMon),
      targetWeekStart: _fmtIso(curMon),
    );
    if (!mounted) return;
    store.emitToast(
      copied > 0
          ? store.tr(
              '📋 Đã sao chép $copied lịch từ tuần trước sang tuần này!',
              '📋 前週から $copied 件の予定を今週へコピーしました！',
              '📋 Copied $copied schedule item(s) from last week!',
            )
          : store.tr(
              'Tuần trước chưa có lịch mẫu hoặc các khung giờ tuần này đã kín.',
              '前週にコピー可能な予定がないか、今週の時間帯が埋まっています。',
              'No schedules from last week to copy or slots already occupied.',
            ),
      forceType: copied > 0 ? NoriMsgType.success : NoriMsgType.info,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final weekDays = _activeWeekDays;
    final firstDay = weekDays.first;
    final lastDay = weekDays.last;
    final assignedDrv = store.assignedCalendarDriver;
    final fullAssignedDrv = assignedDrv.hasAssignedDriver
        ? store.driverById(assignedDrv.driverId)
        : null;
    final effAssignedAvatarUrl = assignedDrv.driverAvatarUrl.trim().isNotEmpty
        ? assignedDrv.driverAvatarUrl.trim()
        : (fullAssignedDrv?.avatarUrl ?? '');
    final todayIso = store.today.isNotEmpty
        ? store.today
        : CustomerStore.resolveLiveTodayIso();

    final monthHeader = bi(
      lang,
      'Tháng ${firstDay.month}/${firstDay.year} (${firstDay.day}/${firstDay.month} – ${lastDay.day}/${lastDay.month})',
      '${firstDay.year}年${firstDay.month}月 (${firstDay.month}/${firstDay.day}〜${lastDay.month}/${lastDay.day})',
      '${firstDay.year}-${firstDay.month.toString().padLeft(2, '0')} (${firstDay.month}/${firstDay.day}–${lastDay.month}/${lastDay.day})',
    );

    return Column(
      children: [
        NoriAppHeader(
          title: bi(
            lang,
            '📅 Lịch trình đi lại (Calendar)',
            '📅 マイ移動カレンダー',
            '📅 My Trip Calendar',
          ),
          trailing: NoriHeaderActionBtn(
            label: '⚙️',
            onTap: () => store.navigate(CustomerScreenId.scrCus010),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scrollCtrl,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Assigned Driver & Same-Company Privacy Strip
                Container(
                  key: const Key('bar_cal_assigned_driver'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (assignedDrv.hasAssignedDriver) ...[
                        DriverIdAvatar(
                          key: const Key('img_cus_cal_driver_avatar'),
                          avatarUrl: effAssignedAvatarUrl,
                          driverName: assignedDrv.driverName,
                          width: 39,
                          height: 52,
                          borderRadius: 7,
                          onTap: () => showDriverIdCardDialog(
                            context: context,
                            lang: lang,
                            driverName: assignedDrv.driverName,
                            driverId: assignedDrv.driverId,
                            avatarUrl: effAssignedAvatarUrl,
                            phone: assignedDrv.driverPhone,
                            driver: fullAssignedDrv,
                            vehicleLabel: [
                              if (assignedDrv.plateNo.isNotEmpty)
                                assignedDrv.plateNo,
                              if (assignedDrv.vehicleModel.isNotEmpty)
                                assignedDrv.vehicleModel,
                            ].join(' · '),
                            onCallDriver: assignedDrv.driverPhone.isNotEmpty
                                ? () =>
                                    launchPhoneDialer(assignedDrv.driverPhone)
                                : null,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                Text(
                                  assignedDrv.hasAssignedDriver
                                      ? '🧑‍✈️ ${bi(lang, 'Tài xế đảm nhận:', '担当運転手:', 'Assigned Driver:')} ${assignedDrv.driverName}${assignedDrv.plateNo.isNotEmpty ? ' · 🚘 ${assignedDrv.plateNo}' : ''}'
                                      : bi(
                                          lang,
                                          '🧑‍✈️ Lịch của bạn sẽ tự động đồng bộ cho Tài xế đảm nhận',
                                          '🧑‍✈️ 登録した予定は担当運転手のアプリへ自動共有されます',
                                          '🧑‍✈️ Your schedule syncs automatically to your assigned driver',
                                        ),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF1E3A8A),
                                  ),
                                ),
                                if (assignedDrv.driverPhone.isNotEmpty)
                                  InkWell(
                                    onTap: () => launchPhoneDialer(
                                      assignedDrv.driverPhone,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: const Color(0xFF93C5FD),
                                        ),
                                      ),
                                      child: Text(
                                        '📞 ${assignedDrv.driverPhone}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF1D4ED8),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              bi(
                                lang,
                                '⚡ Lưu trực tiếp không cần chờ phê duyệt: Lịch vừa tạo sẽ nhảy thẳng vào Lịch trình (và sang Tab Hôm nay nếu là lịch hôm nay), đồng thời tự báo cho Tài xế đảm nhận. Người cùng công ty chỉ thấy lịch riêng của mình.',
                                '⚡ 承認待ち不要で即時反映: 保存した予定はそのまま予定表（本日分は「本日」タブにも）へ反映され、担当運転手へ自動共有されます。同一企業内でも他社員には非公開です。',
                                '⚡ Instant save (no approval required): Saved schedules appear immediately in your Calendar (and Today tab for today\'s trips) and sync live to your assigned driver.',
                              ),
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF334155),
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 2. Google Calendar Week Strip + View Switcher Card
                NoriCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                key: const Key('btn_cal_prev_week'),
                                onTap: () => _shiftWeek(-1),
                                borderRadius: BorderRadius.circular(6),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(Icons.chevron_left, size: 20),
                                ),
                              ),
                              Flexible(
                                child: InkWell(
                                  key: const Key('btn_cal_pick_month_date'),
                                  onTap: () => _pickCalendarDateDialog(store),
                                  borderRadius: BorderRadius.circular(7),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                        color: NoriTheme.border,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.calendar_month_rounded,
                                          size: 15,
                                          color: NoriTheme.primary,
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            monthHeader,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: NoriTheme.text,
                                            ),
                                          ),
                                        ),
                                        const Icon(
                                          Icons.arrow_drop_down,
                                          size: 17,
                                          color: NoriTheme.textSub,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              InkWell(
                                key: const Key('btn_cal_next_week'),
                                onTap: () => _shiftWeek(1),
                                borderRadius: BorderRadius.circular(6),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(Icons.chevron_right, size: 20),
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 5,
                            runSpacing: 5,
                            children: [
                              _MiniActionChip(
                                key: const Key('btn_cal_today'),
                                label: bi(lang, 'Hôm nay', '今日', 'Today'),
                                active: _selectedDateIso == todayIso,
                                onTap: () => _selectDay(todayIso),
                              ),
                              _MiniActionChip(
                                key: const Key('btn_cal_mode_week'),
                                label: bi(lang, '📅 Tuần', '📅 週表示', '📅 Week'),
                                active: _viewMode == 'week',
                                onTap: () =>
                                    setState(() => _viewMode = 'week'),
                              ),
                              _MiniActionChip(
                                key: const Key('btn_cal_mode_day'),
                                label: bi(lang, '🕒 Ngày', '🕒 日表示', '🕒 Day'),
                                active: _viewMode == 'day',
                                onTap: () => setState(() => _viewMode = 'day'),
                              ),
                              _MiniActionChip(
                                key: const Key('btn_cal_copy_prev_week'),
                                label: bi(
                                  lang,
                                  '📋 Chép tuần trước',
                                  '📋 前週コピー',
                                  '📋 Copy Prev Wk',
                                ),
                                active: false,
                                onTap: () => _handleCopyPrevWeek(store),
                              ),
                              _MiniActionChip(
                                key: const Key('btn_cal_quick_add_top'),
                                label: bi(
                                  lang,
                                  '＋ Lên lịch mới',
                                  '＋ 新規登録',
                                  '＋ Add Trip',
                                ),
                                active: true,
                                onTap: () => _openNewScheduleSheet(store),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // 7-Day Google Calendar Week Strip (Mon -> Sun, with VN Holiday & Sunday Highlight)
                      Row(
                        children: [
                          for (final dt in weekDays)
                            Expanded(
                              child: Builder(
                                builder: (_) {
                                  final iso = _fmtIso(dt);
                                  final isSelected = iso == _selectedDateIso;
                                  final isToday = iso == todayIso;
                                  final holiday = VnHolidays.getHoliday(iso);
                                  final isHoliday = holiday != null;
                                  final isSun = dt.weekday == DateTime.sunday;
                                  final isSat = dt.weekday == DateTime.saturday;
                                  final dayItems =
                                      store.personalTimelineItemsForDate(iso);

                                  final chipBg = isSelected
                                      ? (isHoliday
                                          ? const Color(0xFFBE123C)
                                          : isSun
                                              ? const Color(0xFFDC2626)
                                              : NoriTheme.primary)
                                      : isHoliday
                                          ? const Color(0xFFFFE4E6)
                                          : isSun
                                              ? const Color(0xFFFEF2F2)
                                              : (isToday
                                                  ? NoriTheme.primaryLight
                                                  : const Color(0xFFF8FAFC));
                                  final chipBorder = isSelected
                                      ? (isHoliday
                                          ? const Color(0xFF9F1239)
                                          : isSun
                                              ? const Color(0xFFB91C1C)
                                              : NoriTheme.primary)
                                      : isHoliday
                                          ? const Color(0xFFFDA4AF)
                                          : isSun
                                              ? const Color(0xFFFECACA)
                                              : (isToday
                                                  ? NoriTheme.primaryBorder
                                                  : NoriTheme.border);
                                  final wdColor = isSelected
                                      ? Colors.white
                                      : isHoliday
                                          ? const Color(0xFFBE123C)
                                          : isSun
                                              ? const Color(0xFFDC2626)
                                              : isSat
                                                  ? const Color(0xFF2563EB)
                                                  : NoriTheme.textSub;
                                  final dayNumColor = isSelected
                                      ? Colors.white
                                      : isHoliday
                                          ? const Color(0xFF9F1239)
                                          : isSun
                                              ? const Color(0xFFDC2626)
                                              : NoriTheme.text;

                                  return InkWell(
                                    key: Key('cal_day_chip_$iso'),
                                    onTap: () => _selectDay(iso),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 1.5,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 5.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: chipBg,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: chipBorder),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            '${isHoliday ? '🇻🇳' : ''}${_weekdayShort(lang, dt.weekday)}',
                                            style: TextStyle(
                                              fontSize: 10.2,
                                              fontWeight: FontWeight.w800,
                                              color: wdColor,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${dt.day}',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                              color: dayNumColor,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              for (final ev
                                                  in dayItems.take(3))
                                                Container(
                                                  width: 5,
                                                  height: 5,
                                                  margin: const EdgeInsets
                                                      .symmetric(horizontal: 1),
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: isSelected
                                                        ? Colors.white
                                                        : _paletteFor(
                                                            ev.colorTag,
                                                          ).accent,
                                                  ),
                                                ),
                                              if (dayItems.isEmpty && isHoliday)
                                                Container(
                                                  width: 5,
                                                  height: 5,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: isSelected
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFFBE123C),
                                                  ),
                                                )
                                              else if (dayItems.isEmpty)
                                                const SizedBox(height: 5),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // 3. Google Calendar Body: Whole-Week View vs Day 24h Timeline View
                      if (_viewMode == 'week')
                        Column(
                          key: const Key('cal_week_agenda_view'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final dt in weekDays) ...[
                              _buildWeekDaySection(
                                store,
                                lang,
                                dt,
                                _fmtIso(dt) == todayIso,
                              ),
                              const SizedBox(height: 8),
                            ],
                          ],
                        )
                      else
                        _buildDayHourlyTimeline(
                          store,
                          lang,
                          _selectedDateIso,
                        ),
                    ],
                  ),
                ),

                // 4. Driver-Report-Style Trigger Card for "+ Lên lịch đi mới" Popup Sheet
                NoriCard(
                  key: const Key('card_cal_event_composer'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Text('📅 ', style: TextStyle(fontSize: 16)),
                          Expanded(
                            child: Text(
                              bi(
                                lang,
                                '➕ Lên lịch đi mới (Chọn 1 ngày hoặc Cả tuần)',
                                '➕ 新しい予定を登録（1日または1週間まとめて登録）',
                                '➕ Add New Trip Schedule (Single Day or Whole Week)',
                              ),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: NoriTheme.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        bi(
                          lang,
                          'Chọn 1 ngày lẻ hoặc cả tuần (T2–T6), khung giờ phục vụ và lộ trình nhiều điểm đến để lưu trực tiếp vào Lịch cá nhân & đồng bộ sang Tài xế đảm nhận.',
                          '1日または平日（月〜金）まとめて、時間帯と複数経由地ルートを入力してマイカレンダーへ即時登録・担当運転手へ連携します。',
                          'Select a single day or Mon–Fri work week, time window, and multi-stop route to save directly to your Calendar and sync with your driver.',
                        ),
                        style: const TextStyle(
                          fontSize: 11.8,
                          color: NoriTheme.textSub,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 40,
                        child: FilledButton.icon(
                          key: const Key('btn_open_schedule_composer'),
                          onPressed: () => _openNewScheduleSheet(store),
                          style: FilledButton.styleFrom(
                            backgroundColor: NoriTheme.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          icon: const Icon(
                            Icons.add_circle_outline_rounded,
                            size: 18,
                          ),
                          label: Text(
                            bi(
                              lang,
                              '📝 Mở Phiếu Lên lịch đi mới (1 ngày / Cả tuần)',
                              '📝 新規移動予定登録シートを開く',
                              '📝 Open New Trip Schedule Sheet',
                            ),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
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
      ],
    );
  }

  Widget _buildWeekDaySection(
    CustomerStore store,
    AppLang lang,
    DateTime dt,
    bool isToday,
  ) {
    final iso = _fmtIso(dt);
    final items = store.personalTimelineItemsForDate(iso);
    final holiday = VnHolidays.getHoliday(iso);
    final isHoliday = holiday != null;
    final isSun = dt.weekday == DateTime.sunday;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isHoliday
            ? const Color(0xFFFFF1F2)
            : isSun
                ? const Color(0xFFFEF2F2)
                : (isToday ? const Color(0xFFF8FAFF) : Colors.white),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isHoliday
              ? const Color(0xFFFDA4AF)
              : isSun
                  ? const Color(0xFFFECACA)
                  : (isToday ? const Color(0xFF93C5FD) : NoriTheme.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_weekdayFull(lang, dt)}${isToday ? ' · ${bi(lang, 'HÔM NAY', '今日', 'TODAY')}' : ''}${isHoliday ? ' · 🇻🇳 ${holiday.nameByLang(lang)}' : ''}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: isHoliday
                        ? const Color(0xFF9F1239)
                        : isSun
                            ? const Color(0xFFDC2626)
                            : (isToday ? NoriTheme.primary : NoriTheme.text),
                  ),
                ),
              ),
              InkWell(
                onTap: () => _prefillHourSlot(store, iso, 8),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    bi(lang, '＋ Thêm lịch', '＋ 追加', '＋ Add'),
                    style: const TextStyle(
                      fontSize: 11.2,
                      fontWeight: FontWeight.w800,
                      color: NoriTheme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                bi(
                  lang,
                  'Chưa có lịch đi trong ngày này',
                  'この日の移動予定はありません',
                  'No trips planned on this day',
                ),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: NoriTheme.textSub,
                ),
              ),
            )
          else ...[
            const SizedBox(height: 6),
            for (final ev in items) ...[
              _buildCalendarEventBlock(store, lang, ev),
              const SizedBox(height: 6),
            ],
          ],
        ],
      ),
    );
  }

  String _formatSpanDuration(AppLang lang, int startMin, int endMin) {
    final diff = math.max(0, endMin - startMin);
    final hrs = diff ~/ 60;
    final mins = diff % 60;
    if (hrs > 0 && mins > 0) {
      return bi(lang, '${hrs}h ${mins}p', '$hrs時間$mins分', '${hrs}h ${mins}m');
    }
    if (hrs > 0) {
      return bi(lang, '$hrs giờ', '$hrs時間', '${hrs}h');
    }
    return bi(lang, '$mins phút', '$mins分', '${mins}m');
  }

}
