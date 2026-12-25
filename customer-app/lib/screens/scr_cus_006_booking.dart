import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/calendar_schedule_item.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';
import '../widgets/nori_map_picker_dialog.dart';
import '../widgets/nori_mobile_web_overlays.dart';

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
  String _viewMode = 'week'; // 'week' | 'day'

  // Multi-day selection for batch weekly planning (Google Calendar recurring week style)
  final Set<String> _selectedBatchDates = <String>{};
  String? _editingId;

  String _startTime = '08:00';
  String _endTime = '11:30';
  String _colorTag = 'BLUE';

  final TextEditingController _titleCtrl = TextEditingController(
    text: 'Đi làm việc tại KCN Thăng Long',
  );
  final TextEditingController _routeCtrl = TextEditingController(
    text: 'Lotte Center -> KCN Thăng Long (Họp đối tác)',
  );
  late final TextEditingController _mapsUrlCtrl = TextEditingController(
    text: NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
      NoriRouteMapEngine.parseRouteStopsAndPurpose(
        'Lotte Center -> KCN Thăng Long (Họp đối tác)',
      ).stops,
    ),
  );
  final TextEditingController _noteCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  bool _manualMapsPinned = false;
  bool _geocodingMaps = false;
  bool _saving = false;
  Timer? _mapsGeocodeDebounce;
  int _mapsGeocodeSeq = 0;

  bool _routeTouched = false;
  String? _validationError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedFromStore) {
      _initializedFromStore = true;
      final store = CustomerStoreScope.of(context);
      if (store.today.isNotEmpty) {
        _selectedDateIso = store.today;
      }
      _selectedBatchDates
        ..clear()
        ..add(_selectedDateIso);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(store.loadCalendarSchedules());
        }
      });
    }
  }

  @override
  void dispose() {
    _mapsGeocodeDebounce?.cancel();
    _titleCtrl.dispose();
    _routeCtrl.dispose();
    _mapsUrlCtrl.dispose();
    _noteCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  static String _fmtIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime _parseIso(String iso) =>
      DateTime.tryParse(iso) ?? DateTime(2026, 12, 7);

  static DateTime _mondayOf(DateTime d) =>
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

  static bool _isAutoMapsUrl(String url) {
    final clean = url.trim();
    return clean.isEmpty ||
        clean.startsWith('https://www.google.com/maps/dir/?api=1&') ||
        clean.startsWith('https://www.google.com/maps/search/?api=1&');
  }

  void _syncMapsUrlFromRoute(
    String rawRoute,
    String branch, {
    bool force = false,
  }) {
    if (!force && _manualMapsPinned && !_isAutoMapsUrl(_mapsUrlCtrl.text)) {
      return;
    }
    final stops = NoriRouteMapEngine.parseRouteStopsAndPurpose(rawRoute).stops;
    final instantUrl = stops.isNotEmpty
        ? NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(stops, branch: branch)
        : '';
    _mapsUrlCtrl.text = instantUrl;

    _mapsGeocodeDebounce?.cancel();
    if (stops.isEmpty) {
      setState(() => _geocodingMaps = false);
      return;
    }

    final seq = ++_mapsGeocodeSeq;
    setState(() => _geocodingMaps = true);
    _mapsGeocodeDebounce = Timer(const Duration(milliseconds: 420), () async {
      final refined = await NoriRouteMapEngine.buildMultiStopGoogleMapsUrlAsync(
        rawRoute,
        branch: branch,
      );
      if (!mounted || seq != _mapsGeocodeSeq) return;
      setState(() {
        _geocodingMaps = false;
        if (force || !_manualMapsPinned || _isAutoMapsUrl(_mapsUrlCtrl.text)) {
          _mapsUrlCtrl.text = refined;
        }
      });
    });
  }

  void _shiftWeek(int deltaWeeks) {
    final next = _parseIso(_selectedDateIso).add(Duration(days: deltaWeeks * 7));
    final iso = _fmtIso(next);
    setState(() {
      _selectedDateIso = iso;
      if (_editingId == null) {
        _selectedBatchDates
          ..clear()
          ..add(iso);
      }
      _validationError = null;
    });
  }

  void _selectDay(String dateIso) {
    setState(() {
      _selectedDateIso = dateIso;
      if (_editingId == null) {
        _selectedBatchDates
          ..clear()
          ..add(dateIso);
      }
      _validationError = null;
    });
  }

  void _selectWorkWeekMonToFri() {
    final week = _activeWeekDays;
    setState(() {
      _editingId = null;
      _selectedBatchDates
        ..clear()
        ..addAll(week.take(5).map(_fmtIso));
      _validationError = null;
    });
  }

  void _startEditItem(CalendarScheduleItem item) {
    setState(() {
      _editingId = item.id;
      _selectedDateIso = item.scheduleDate;
      _selectedBatchDates
        ..clear()
        ..add(item.scheduleDate);
      _startTime = item.startTime;
      _endTime = item.endTime;
      _titleCtrl.text = item.title;
      _routeCtrl.text = item.routeText;
      _mapsUrlCtrl.text = item.mapsUrl;
      _noteCtrl.text = item.note;
      _colorTag = item.colorTag;
      _validationError = null;
    });
    _scrollToComposer();
  }

  void _prefillHourSlot(String dateIso, int hour) {
    final st = '${hour.toString().padLeft(2, '0')}:00';
    final endHour = (hour + 2).clamp(0, 23);
    final et = '${endHour.toString().padLeft(2, '0')}:00';
    setState(() {
      _editingId = null;
      _selectedDateIso = dateIso;
      _selectedBatchDates
        ..clear()
        ..add(dateIso);
      _startTime = st;
      _endTime = et;
      _validationError = null;
    });
    _scrollToComposer();
  }

  void _scrollToComposer() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _pickTime({required bool isStart}) async {
    final raw = isStart ? _startTime : _endTime;
    final parts = raw.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 8,
      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null && mounted) {
      final formatted =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      setState(() {
        if (isStart) {
          _startTime = formatted;
        } else {
          _endTime = formatted;
        }
        _validationError = null;
      });
    }
  }

  String? _routeInlineError(CustomerStore store) {
    if (!_routeTouched) return null;
    final clean = _routeCtrl.text.trim();
    if (clean.length < 3) {
      return store.tr(
        'Vui lòng nhập cụ thể điểm đón và điểm đến.',
        '乗降場所を具体的に入力してください。',
        'Please specify pickup and destination.',
      );
    }
    return null;
  }

  Future<void> _openMapPicker(
    CustomerStore store, {
    String? slotKind,
    int slotIndex = 0,
  }) async {
    await NoriMapPickerDialog.show(
      context,
      lang: store.lang,
      branch: store.currentUser.branch,
      initialRoute: _routeCtrl.text,
      initialSlotKind: slotKind,
      initialSlotIndex: slotIndex,
      onRouteChanged: (nextRoute) {
        if (!mounted) return;
        setState(() {
          _routeCtrl.text = nextRoute;
          _routeTouched = true;
          _manualMapsPinned = false;
          _validationError = null;
        });
        _syncMapsUrlFromRoute(
          nextRoute,
          store.currentUser.branch,
          force: true,
        );
      },
    );
  }

  static int _hhmmToMinutes(String hhmm) {
    final parts = hhmm.trim().split(':');
    final h = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final m = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
    return h * 60 + m;
  }

  bool get _isTimeOrderValid =>
      _hhmmToMinutes(_endTime) > _hhmmToMinutes(_startTime);

  String _durationSummaryLabel(AppLang lang) {
    final diff = _hhmmToMinutes(_endTime) - _hhmmToMinutes(_startTime);
    if (diff <= 0) {
      return bi(
        lang,
        '⚠️ Giờ kết thúc phải lớn hơn giờ bắt đầu',
        '⚠️ 終了時刻は開始時刻より後に設定してください',
        '⚠️ End time must be after start time',
      );
    }
    final hrs = diff ~/ 60;
    final mins = diff % 60;
    if (hrs > 0 && mins > 0) {
      return bi(lang, '⏱️ ${hrs}h ${mins}p', '⏱️ $hrs時間$mins分', '⏱️ ${hrs}h ${mins}m');
    }
    if (hrs > 0) {
      return bi(lang, '⏱️ $hrs giờ', '⏱️ $hrs時間', '⏱️ ${hrs}h');
    }
    return bi(lang, '⏱️ $mins phút', '⏱️ $mins分', '⏱️ ${mins}m');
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

  Future<void> _handleSaveSchedule(CustomerStore store) async {
    setState(() => _routeTouched = true);
    if (!_isTimeOrderValid) {
      setState(() {
        _validationError = _durationSummaryLabel(store.lang);
      });
      return;
    }
    if (_routeInlineError(store) != null || _saving) return;

    final normalizedRoute = _routeCtrl.text
        .trim()
        .replaceAll(RegExp(r'\s*(?:->|→)\s*\r?\n\s*'), ' -> ')
        .replaceAll(RegExp(r'\s*\r?\n\s*(?:->|→)\s*'), ' -> ')
        .replaceAll(RegExp(r'\s*\r?\n+\s*'), ' -> ');

    final enteredMaps = _mapsUrlCtrl.text.trim();
    final effectiveMapsUrl = enteredMaps.isNotEmpty
        ? enteredMaps
        : NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
            NoriRouteMapEngine.parseRouteStopsAndPurpose(normalizedRoute).stops,
            branch: store.currentUser.branch,
          );

    final targetDates = _editingId != null
        ? <String>[_selectedDateIso]
        : (_selectedBatchDates.isNotEmpty
            ? (_selectedBatchDates.toList()..sort())
            : <String>[_selectedDateIso]);

    setState(() => _saving = true);
    final outcome = await store.saveCalendarSchedules(
      dates: targetDates,
      startTime: _startTime,
      endTime: _endTime,
      title: _titleCtrl.text.trim(),
      routeText: normalizedRoute,
      mapsUrl: effectiveMapsUrl,
      note: _noteCtrl.text.trim(),
      colorTag: _colorTag,
      editingId: _editingId,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (!outcome.ok) {
        _validationError = outcome.error;
      } else {
        _validationError = null;
        _editingId = null;
      }
    });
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
    final todayIso = store.today.isNotEmpty
        ? store.today
        : CustomerStore.resolveLiveTodayIso();
    final previewDates = _editingId != null
        ? <String>[_selectedDateIso]
        : (_selectedBatchDates.isNotEmpty
            ? (_selectedBatchDates.toList()..sort())
            : <String>[_selectedDateIso]);
    final liveConflictError = store.previewCalendarConflict(
      dates: previewDates,
      startTime: _startTime,
      endTime: _endTime,
      editingId: _editingId,
    );
    final effectiveConflictError = _validationError ?? liveConflictError;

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
                              onTap: () =>
                                  launchPhoneDialer(assignedDrv.driverPhone),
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
                                child: Text(
                                  monthHeader,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: NoriTheme.text,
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
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // 7-Day Google Calendar Week Strip (Mon -> Sun)
                      Row(
                        children: [
                          for (final dt in weekDays)
                            Expanded(
                              child: Builder(
                                builder: (_) {
                                  final iso = _fmtIso(dt);
                                  final isSelected = iso == _selectedDateIso;
                                  final isToday = iso == todayIso;
                                  final dayItems = store.schedulesForDate(iso);
                                  return InkWell(
                                    key: Key('cal_day_chip_$iso'),
                                    onTap: () => _selectDay(iso),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 1.5,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? NoriTheme.primary
                                            : (isToday
                                                ? NoriTheme.primaryLight
                                                : const Color(0xFFF8FAFC)),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: isSelected
                                              ? NoriTheme.primary
                                              : (isToday
                                                  ? NoriTheme.primaryBorder
                                                  : NoriTheme.border),
                                        ),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            _weekdayShort(lang, dt.weekday),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: isSelected
                                                  ? Colors.white
                                                  : NoriTheme.textSub,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${dt.day}',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                              color: isSelected
                                                  ? Colors.white
                                                  : NoriTheme.text,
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
                                              if (dayItems.isEmpty)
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

                // 4. Google Calendar Quick Multi-Day / Weekly Event Composer Card
                NoriCard(
                  key: const Key('card_cal_event_composer'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Text(
                            _editingId != null
                                ? bi(
                                    lang,
                                    '✏️ Chỉnh sửa lịch đi ($_selectedDateIso)',
                                    '✏️ 移動予定の編集 ($_selectedDateIso)',
                                    '✏️ Edit Trip Schedule ($_selectedDateIso)',
                                  )
                                : bi(
                                    lang,
                                    '➕ Lên lịch đi mới (Chọn 1 ngày hoặc Cả tuần)',
                                    '➕ 新しい予定を登録（1日または1週間まとめて登録）',
                                    '➕ Add Trip Schedule (Single Day or Whole Week)',
                                  ),
                            style: const TextStyle(
                              fontSize: 13.8,
                              fontWeight: FontWeight.w800,
                              color: NoriTheme.text,
                            ),
                          ),
                          if (_editingId != null)
                            InkWell(
                              onTap: () => setState(() => _editingId = null),
                              child: Text(
                                bi(
                                  lang,
                                  '✕ Hủy sửa',
                                  '✕ 編集解除',
                                  '✕ Cancel Edit',
                                ),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: NoriTheme.danger,
                                ),
                              ),
                            )
                          else
                            InkWell(
                              key: const Key('btn_cal_select_mon_fri'),
                              onTap: _selectWorkWeekMonToFri,
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFBFDBFE),
                                  ),
                                ),
                                child: Text(
                                  bi(
                                    lang,
                                    '⚡ Chọn cả tuần (T2–T6)',
                                    '⚡ 平日(月〜金)を一括選択',
                                    '⚡ Select Mon–Fri',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF1D4ED8),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Multi-day Weekday Chips (Google Calendar recurring days in active week)
                      if (_editingId == null) ...[
                        Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          children: [
                            for (final dt in weekDays)
                              Builder(
                                builder: (_) {
                                  final iso = _fmtIso(dt);
                                  final checked =
                                      _selectedBatchDates.contains(iso);
                                  final dayHasConflict = _isTimeOrderValid &&
                                      store.previewCalendarConflict(
                                            dates: <String>[iso],
                                            startTime: _startTime,
                                            endTime: _endTime,
                                            editingId: _editingId,
                                          ) !=
                                          null;
                                  return InkWell(
                                    key: Key('chk_batch_day_$iso'),
                                    onTap: () {
                                      setState(() {
                                        if (checked &&
                                            _selectedBatchDates.length > 1) {
                                          _selectedBatchDates.remove(iso);
                                        } else {
                                          _selectedBatchDates.add(iso);
                                          _selectedDateIso = iso;
                                        }
                                        _validationError = null;
                                      });
                                    },
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: checked
                                            ? (dayHasConflict
                                                ? NoriTheme.danger
                                                : NoriTheme.primary)
                                            : (dayHasConflict
                                                ? const Color(0xFFFFF1F2)
                                                : const Color(0xFFF8FAFC)),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: checked
                                              ? (dayHasConflict
                                                  ? NoriTheme.danger
                                                  : NoriTheme.primary)
                                              : (dayHasConflict
                                                  ? const Color(0xFFFDA4AF)
                                                  : NoriTheme.border),
                                        ),
                                      ),
                                      child: Text(
                                        '${dayHasConflict ? '⛔ ' : (checked ? '✓ ' : '')}${_weekdayShort(lang, dt.weekday)} ${dt.day}/${dt.month}',
                                        style: TextStyle(
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w700,
                                          color: checked
                                              ? Colors.white
                                              : (dayHasConflict
                                                  ? NoriTheme.danger
                                                  : NoriTheme.textBody),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],

                      // Title & Google Calendar Color Dots
                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Tiêu đề lịch đi',
                          '予定タイトル',
                          'Schedule Title',
                        ),
                      ),
                      TextField(
                        key: const Key('inp_cal_title'),
                        controller: _titleCtrl,
                        maxLength: 100,
                        style: const TextStyle(fontSize: 13.5),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: bi(
                            lang,
                            'VD: Đi nhà máy KCN Thăng Long / Họp khách hàng...',
                            '例: タンロン工場訪問・取引先打合せ...',
                            'e.g. Thang Long Factory Visit / Client Meeting...',
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Start & End Time
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                NoriFieldLabel(
                                  label: bi(
                                    lang,
                                    'Giờ xuất phát',
                                    '出発時刻',
                                    'Start Time',
                                  ),
                                  requiredField: true,
                                ),
                                InkWell(
                                  key: const Key('inp_start_time'),
                                  onTap: () => _pickTime(isStart: true),
                                  borderRadius: BorderRadius.circular(8),
                                  child: InputDecorator(
                                    decoration: const InputDecoration(
                                      suffixIcon:
                                          Icon(Icons.access_time, size: 17),
                                    ),
                                    child: Text(
                                      _startTime,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                NoriFieldLabel(
                                  label: bi(
                                    lang,
                                    'Giờ kết thúc',
                                    '終了時刻',
                                    'End Time',
                                  ),
                                  requiredField: true,
                                ),
                                InkWell(
                                  key: const Key('inp_end_time'),
                                  onTap: () => _pickTime(isStart: false),
                                  borderRadius: BorderRadius.circular(8),
                                  child: InputDecorator(
                                    decoration: const InputDecoration(
                                      suffixIcon:
                                          Icon(Icons.access_time, size: 17),
                                    ),
                                    child: Text(
                                      _endTime,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Quick Time Presets + Color Tag Selector
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final slot in [
                            ('07:30', '11:30', '07:30–11:30'),
                            ('11:30', '13:15', '11:30–13:15'),
                            ('13:30', '17:30', '13:30–17:30'),
                            ('08:00', '17:00', '08:00–17:00'),
                          ])
                            Builder(
                              builder: (_) {
                                final slotBusy = store.previewCalendarConflict(
                                      dates: previewDates,
                                      startTime: slot.$1,
                                      endTime: slot.$2,
                                      editingId: _editingId,
                                    ) !=
                                    null;
                                final isSelectedSlot = _startTime == slot.$1 &&
                                    _endTime == slot.$2;
                                return InkWell(
                                  onTap: () => setState(() {
                                    _startTime = slot.$1;
                                    _endTime = slot.$2;
                                    _validationError = null;
                                  }),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: slotBusy
                                          ? const Color(0xFFFFF1F2)
                                          : (isSelectedSlot
                                              ? const Color(0xFFEFF6FF)
                                              : NoriTheme.pillBg),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: slotBusy
                                            ? const Color(0xFFFDA4AF)
                                            : (isSelectedSlot
                                                ? NoriTheme.primary
                                                : NoriTheme.border),
                                      ),
                                    ),
                                    child: Text(
                                      '${slotBusy ? '⛔' : '🕒'} ${slot.$3}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: slotBusy
                                            ? NoriTheme.danger
                                            : (isSelectedSlot
                                                ? NoriTheme.primary
                                                : NoriTheme.textBody),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: _isTimeOrderValid
                                  ? const Color(0xFFECFDF5)
                                  : const Color(0xFFFFF1F2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _isTimeOrderValid
                                    ? const Color(0xFFA7F3D0)
                                    : const Color(0xFFFECDD3),
                              ),
                            ),
                            child: Text(
                              _durationSummaryLabel(lang),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _isTimeOrderValid
                                    ? const Color(0xFF065F46)
                                    : NoriTheme.danger,
                              ),
                            ),
                          ),
                          for (final cTag in [
                            'BLUE',
                            'EMERALD',
                            'AMBER',
                            'VIOLET',
                            'ROSE',
                          ])
                            InkWell(
                              onTap: () => setState(() => _colorTag = cTag),
                              customBorder: const CircleBorder(),
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _paletteFor(cTag).accent,
                                  border: Border.all(
                                    color: _colorTag == cTag
                                        ? NoriTheme.text
                                        : Colors.transparent,
                                    width: 2.2,
                                  ),
                                ),
                                child: _colorTag == cTag
                                    ? const Icon(
                                        Icons.check,
                                        size: 13,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Field 1: Route Pickup -> Stops -> Destination + Pick on Maps
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${bi(lang, 'Đi những đâu (Điểm đón → Điểm đến)', '移動ルート（出発地 → 目的地）', 'Where to go (Pickup → Stops → Drop-off)')} *',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: NoriTheme.textBody,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            key: const Key('btn_cus_pick_map'),
                            onTap: () => _openMapPicker(store),
                            borderRadius: BorderRadius.circular(7),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(
                                  color: const Color(0xFFBFDBFE),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.location_on_outlined,
                                    size: 14,
                                    color: Color(0xFF1D4ED8),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    bi(
                                      lang,
                                      'Chọn trên Maps',
                                      'マップ選択',
                                      'Pick on Map',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const Key('inp_pickup_drop'),
                        controller: _routeCtrl,
                        minLines: 3,
                        maxLines: 5,
                        maxLength: 255,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(fontSize: 13.5, height: 1.4),
                        onChanged: (val) {
                          setState(() {
                            _routeTouched = true;
                            _validationError = null;
                          });
                          _syncMapsUrlFromRoute(val, store.currentUser.branch);
                        },
                        decoration: InputDecoration(
                          counterText: '',
                          errorText: _routeInlineError(store),
                          hintText: bi(
                            lang,
                            'VD: Đào Tấn -> KCN Yên Phong -> KCN Thăng Long',
                            '例: ダオタン -> イエンフォン -> タンロン工業団地',
                            'e.g. Dao Tan -> Yen Phong IP -> Thang Long IP',
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Field 2: Auto-synced Google Maps URL
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    bi(
                                      lang,
                                      '🗺️ Link Google Maps lộ trình',
                                      '🗺️ Googleマップ経路URL',
                                      '🗺️ Google Maps Route URL',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: NoriTheme.textBody,
                                    ),
                                  ),
                                ),
                                if (_geocodingMaps) ...[
                                  const SizedBox(width: 6),
                                  const SizedBox(
                                    width: 11,
                                    height: 11,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (_mapsUrlCtrl.text.trim().startsWith('http'))
                            InkWell(
                              key: const Key('btn_cus_preview_maps'),
                              onTap: () =>
                                  openExternalUrl(_mapsUrlCtrl.text.trim()),
                              child: Text(
                                bi(lang, '↗ Xem Maps', '↗ 開く', '↗ Open'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF047857),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      TextField(
                        key: const Key('inp_cus_maps_url'),
                        controller: _mapsUrlCtrl,
                        maxLength: 500,
                        onChanged: (val) => setState(() {
                          _manualMapsPinned = !_isAutoMapsUrl(val);
                        }),
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: bi(
                            lang,
                            'Tự động tạo từ lộ trình trên...',
                            '上のルートから自動生成...',
                            'Auto-generated from route above...',
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Driver Note
                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Ghi chú dặn Tài xế (Tùy chọn)',
                          '担当運転手へのメモ（任意）',
                          'Note for Assigned Driver (Optional)',
                        ),
                      ),
                      TextField(
                        key: const Key('inp_cal_note'),
                        controller: _noteCtrl,
                        maxLength: 200,
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: bi(
                            lang,
                            'VD: Đón tại sảnh B lúc 07:55, có 2 vali mẫu...',
                            '例: Bロビー前で7:55待機をお願いします...',
                            'e.g. Wait at Lobby B at 07:55...',
                          ),
                        ),
                      ),

                      if (effectiveConflictError != null) ...[
                        const SizedBox(height: 10),
                        NoriAlert(
                          key: const Key('lbl_conflict_alert'),
                          tone: NoriAlertTone.error,
                          text: effectiveConflictError,
                        ),
                      ],

                      const SizedBox(height: 12),
                      SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          key: const Key('btn_submit_booking'),
                          onPressed: (_saving ||
                                  !_isTimeOrderValid ||
                                  liveConflictError != null)
                              ? null
                              : () => _handleSaveSchedule(store),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: NoriTheme.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            _editingId != null
                                ? bi(
                                    lang,
                                    '💾 Cập nhật lịch đi',
                                    '💾 予定を更新',
                                    '💾 Update Schedule',
                                  )
                                : (_selectedBatchDates.length > 1
                                    ? bi(
                                        lang,
                                        '📅 Lưu lịch cả ${_selectedBatchDates.length} ngày đã chọn',
                                        '📅 選択した${_selectedBatchDates.length}日分の予定を保存',
                                        '📅 Save Schedule for ${_selectedBatchDates.length} Days',
                                      )
                                    : bi(
                                        lang,
                                        '📅 Lưu vào Lịch của tôi',
                                        '📅 マイカレンダーに保存',
                                        '📅 Save to My Calendar',
                                      )),
                            style: const TextStyle(
                              fontSize: 14,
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
    final items = store.schedulesForDate(iso);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isToday ? const Color(0xFFF8FAFF) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isToday ? const Color(0xFF93C5FD) : NoriTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_weekdayFull(lang, dt)}${isToday ? ' · ${bi(lang, 'HÔM NAY', '今日', 'TODAY')}' : ''}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: isToday ? NoriTheme.primary : NoriTheme.text,
                  ),
                ),
              ),
              InkWell(
                onTap: () => _prefillHourSlot(iso, 8),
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

  Widget _buildDayHourlyTimeline(
    CustomerStore store,
    AppLang lang,
    String dateIso,
  ) {
    final items = store.schedulesForDate(dateIso);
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

    return Column(
      key: const Key('cal_day_hourly_timeline'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '🕒 ${_weekdayFull(lang, dt)} — ${bi(lang, 'Chạm vào khung giờ trống để thêm lịch nhanh', '空き時間をタップして予定を追加', 'Tap any empty hour slot to add a trip')}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: NoriTheme.textBody,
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
                                  : () => _prefillHourSlot(dateIso, hour),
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
                          InkWell(
                            key: Key('btn_edit_cal_${ev.id}'),
                            onTap: () => _startEditItem(ev),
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
                  InkWell(
                    key: Key('btn_edit_cal_${ev.id}'),
                    onTap: () => _startEditItem(ev),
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
            ],
          ),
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
