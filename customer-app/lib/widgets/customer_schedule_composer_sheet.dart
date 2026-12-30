import 'dart:async';

import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../core/utils/vn_holidays.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';
import 'nori_badge.dart';
import 'nori_map_picker_dialog.dart';
import 'nori_vn_date_picker_dialog.dart';

/// Draft state passed into and returned from [CustomerScheduleComposerSheet]
/// so form state resets cleanly after saving while preserving full edit/prefill support.
class CustomerScheduleDraft {
  const CustomerScheduleDraft({
    required this.selectedDateIso,
    required this.selectedBatchDates,
    this.editingId,
    this.startTime = '08:00',
    this.endTime = '11:30',
    this.colorTag = 'BLUE',
    this.title = '',
    this.routeText = '',
    this.mapsUrl = '',
    this.note = '',
  });

  final String selectedDateIso;
  final Set<String> selectedBatchDates;
  final String? editingId;
  final String startTime;
  final String endTime;
  final String colorTag;
  final String title;
  final String routeText;
  final String mapsUrl;
  final String note;
}

/// Modal Bottom Sheet for `+ Lên lịch đi mới` / `✏️ Chỉnh sửa lịch đi` on Customer App (`SCR_CUS_006`),
/// styled after Driver App's `DailyWorkingReportSheet` (rounded 92%-height sheet, tinted header bar,
/// summary strip, numbered white section cards with outlined floating-label inputs, and sticky submit footer).
class CustomerScheduleComposerSheet extends StatefulWidget {
  const CustomerScheduleComposerSheet({
    super.key,
    required this.store,
    required this.initialDraft,
    required this.onSaved,
  });

  final CustomerStore store;
  final CustomerScheduleDraft initialDraft;
  final ValueChanged<String> onSaved;

  static Future<bool?> show(
    BuildContext context, {
    required CustomerStore store,
    required CustomerScheduleDraft initialDraft,
    required ValueChanged<String> onSaved,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.92,
        child: CustomerScheduleComposerSheet(
          store: store,
          initialDraft: initialDraft,
          onSaved: onSaved,
        ),
      ),
    );
  }

  @override
  State<CustomerScheduleComposerSheet> createState() =>
      _CustomerScheduleComposerSheetState();
}

class _CustomerScheduleComposerSheetState
    extends State<CustomerScheduleComposerSheet> {
  late String _selectedDateIso;
  late final Set<String> _selectedBatchDates;
  String? _editingId;

  late String _startTime;
  late String _endTime;
  late String _colorTag;

  late final TextEditingController _titleCtrl;
  late final TextEditingController _routeCtrl;
  late final TextEditingController _mapsUrlCtrl;
  late final TextEditingController _noteCtrl;

  bool _manualMapsPinned = false;
  bool _geocodingMaps = false;
  bool _saving = false;
  bool _routeTouched = false;
  String? _validationError;
  Timer? _mapsGeocodeDebounce;
  int _mapsGeocodeSeq = 0;

  CustomerStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    final d = widget.initialDraft;
    _selectedDateIso = d.selectedDateIso;
    _selectedBatchDates = Set<String>.from(
      d.selectedBatchDates.isNotEmpty
          ? d.selectedBatchDates
          : <String>{d.selectedDateIso},
    );
    _editingId = d.editingId;
    _startTime = d.startTime;
    _endTime = d.endTime;
    _colorTag = d.colorTag;
    _titleCtrl = TextEditingController(text: d.title);
    _routeCtrl = TextEditingController(text: d.routeText);
    final initMaps = d.mapsUrl.trim().isNotEmpty
        ? d.mapsUrl.trim()
        : (d.routeText.trim().isNotEmpty
            ? NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
                NoriRouteMapEngine.parseRouteStopsAndPurpose(d.routeText).stops,
                branch: store.currentUser.branch,
              )
            : '');
    _mapsUrlCtrl = TextEditingController(text: initMaps);
    _noteCtrl = TextEditingController(text: d.note);
  }

  @override
  void dispose() {
    _mapsGeocodeDebounce?.cancel();
    _titleCtrl.dispose();
    _routeCtrl.dispose();
    _mapsUrlCtrl.dispose();
    _noteCtrl.dispose();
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

  Color _accentFor(String tag) {
    switch (tag.toUpperCase()) {
      case 'EMERALD':
        return const Color(0xFF059669);
      case 'AMBER':
        return const Color(0xFFD97706);
      case 'VIOLET':
        return const Color(0xFF7C3AED);
      case 'ROSE':
        return const Color(0xFFE11D48);
      default:
        return const Color(0xFF2563EB);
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

  Future<void> _pickScheduleDateFromCalendar() async {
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
        _selectedBatchDates
          ..clear()
          ..add(pickedIso);
        _validationError = null;
      });
    }
  }

  static final List<String> _halfHourBaseSlots = List<String>.generate(
    48,
    (idx) {
      final hh = (idx ~/ 2).toString().padLeft(2, '0');
      final mm = (idx.isEven ? 0 : 30).toString().padLeft(2, '0');
      return '$hh:$mm';
    },
  );

  List<String> _timeSelectOptions(String currentVal) {
    final trimmed = currentVal.trim();
    if (trimmed.isEmpty || _halfHourBaseSlots.contains(trimmed)) {
      return _halfHourBaseSlots;
    }
    final merged = <String>[..._halfHourBaseSlots, trimmed]..sort();
    return merged;
  }

  String? _routeInlineError() {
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

  Future<void> _openMapPicker({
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
      return bi(
        lang,
        '⏱️ ${hrs}h ${mins}p',
        '⏱️ $hrs時間$mins分',
        '⏱️ ${hrs}h ${mins}m',
      );
    }
    if (hrs > 0) {
      return bi(lang, '⏱️ $hrs giờ', '⏱️ $hrs時間', '⏱️ ${hrs}h');
    }
    return bi(lang, '⏱️ $mins phút', '⏱️ $mins分', '⏱️ ${mins}m');
  }

  Future<void> _handleSave() async {
    setState(() => _routeTouched = true);
    if (!_isTimeOrderValid) {
      setState(() {
        _validationError = _durationSummaryLabel(store.lang);
      });
      return;
    }
    if (_routeInlineError() != null || _saving) return;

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
    if (!outcome.ok) {
      setState(() {
        _saving = false;
        _validationError = outcome.error;
      });
      return;
    }
    widget.onSaved(targetDates.first);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final lang = store.lang;
    final weekDays = _activeWeekDays;
    final assignedDrv = store.assignedCalendarDriver;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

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
    final isComposerPristineBlank = !_routeTouched &&
        _editingId == null &&
        _titleCtrl.text.trim().isEmpty &&
        _routeCtrl.text.trim().isEmpty;
    final effectiveConflictError =
        _validationError ?? (isComposerPristineBlank ? null : liveConflictError);

    final headerDateText = _editingId != null || _selectedBatchDates.length <= 1
        ? _selectedDateIso
        : bi(
            lang,
            '${_selectedBatchDates.length} ngày đã chọn',
            '${_selectedBatchDates.length}日選択中',
            '${_selectedBatchDates.length} days selected',
          );
    final headerSubParts = <String>[
      '📅 $headerDateText',
      if (assignedDrv.plateNo.isNotEmpty) '🚘 ${assignedDrv.plateNo}',
      if (assignedDrv.hasAssignedDriver)
        '👤 ${assignedDrv.driverName}'
      else
        '👤 ${store.currentUser.name}',
    ];

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Column(
          key: const Key('sheet_cus_schedule_composer'),
          children: [
            // 1. Tinted Rounded Header Bar (Driver DailyWorkingReportSheet Style)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
              decoration: const BoxDecoration(
                color: Color(0xFFEFF6FF),
                borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                border: Border(
                  bottom: BorderSide(color: Color(0xFFBFDBFE)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _editingId != null
                              ? bi(
                                  lang,
                                  '✏️ CHỈNH SỬA LỊCH TRÌNH ĐI LẠI',
                                  '✏️ 移動予定の編集シート',
                                  '✏️ EDIT TRIP SCHEDULE',
                                )
                              : bi(
                                  lang,
                                  '📅 PHIẾU LÊN LỊCH ĐI MỚI',
                                  '📅 新しい移動予定の登録シート',
                                  '📅 NEW TRIP SCHEDULE SHEET',
                                ),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF1E40AF),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          headerSubParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: NoriTheme.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('btn_close_schedule_composer'),
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),

            // 2. Scrollable Structured Form Body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Summary Strip (Color Tag + Live Time Window Summary)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NoriTheme.border),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                bi(lang, '🎨 Nhãn màu:', '🎨 色:', '🎨 Tag:'),
                                style: const TextStyle(
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w800,
                                  color: NoriTheme.textBody,
                                ),
                              ),
                              const SizedBox(width: 6),
                              for (final cTag in const [
                                'BLUE',
                                'EMERALD',
                                'AMBER',
                                'VIOLET',
                                'ROSE',
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 5),
                                  child: InkWell(
                                    onTap: () =>
                                        setState(() => _colorTag = cTag),
                                    customBorder: const CircleBorder(),
                                    child: Container(
                                      width: 21,
                                      height: 21,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: _accentFor(cTag),
                                        border: Border.all(
                                          color: _colorTag == cTag
                                              ? NoriTheme.text
                                              : Colors.transparent,
                                          width: 2,
                                        ),
                                      ),
                                      child: _colorTag == cTag
                                          ? const Icon(
                                              Icons.check,
                                              size: 12.5,
                                              color: Colors.white,
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          Text(
                            _isTimeOrderValid
                                ? '🕒 $_startTime ➔ $_endTime (${_durationSummaryLabel(lang)})'
                                : _durationSummaryLabel(lang),
                            style: TextStyle(
                              fontSize: 11.8,
                              fontWeight: FontWeight.w900,
                              color: _isTimeOrderValid
                                  ? const Color(0xFF1E40AF)
                                  : NoriTheme.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // SECTION 1: Dates & Time Window
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            bi(
                              lang,
                              '📅 1. Ngày đi & Khung giờ phục vụ',
                              '📅 1. 移動日・時間帯の選択',
                              '📅 1. Date(s) & Time Window',
                            ),
                            style: const TextStyle(
                              fontSize: 12.8,
                              fontWeight: FontWeight.w800,
                              color: NoriTheme.text,
                            ),
                          ),
                        ),
                        if (_editingId == null)
                          TextButton.icon(
                            key: const Key('btn_cal_select_mon_fri'),
                            onPressed: _selectWorkWeekMonToFri,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            icon: const Icon(
                              Icons.bolt_rounded,
                              size: 16,
                              color: NoriTheme.primary,
                            ),
                            label: Text(
                              bi(
                                lang,
                                'Chọn cả tuần (T2–T6)',
                                '平日(月〜金)一括選択',
                                'Select Mon–Fri',
                              ),
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: NoriTheme.primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NoriTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Calendar Date Picker Box (with VN Holiday & Sunday Highlight)
                          Builder(
                            builder: (_) {
                              final selHoliday =
                                  VnHolidays.getHoliday(_selectedDateIso);
                              final selSunday =
                                  VnHolidays.isSundayIso(_selectedDateIso);
                              final selWd = VnHolidays.weekdayShortByIso(
                                _selectedDateIso,
                                lang,
                              );
                              return InkWell(
                                key: const Key('inp_composer_pick_date'),
                                onTap: _pickScheduleDateFromCalendar,
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selHoliday != null
                                        ? const Color(0xFFFFF1F2)
                                        : selSunday
                                            ? const Color(0xFFFEF2F2)
                                            : const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: selHoliday != null
                                          ? const Color(0xFFFDA4AF)
                                          : selSunday
                                              ? const Color(0xFFFECACA)
                                              : NoriTheme.inputBorder,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.calendar_month_rounded,
                                        size: 17,
                                        color: selHoliday != null
                                            ? const Color(0xFFBE123C)
                                            : selSunday
                                                ? const Color(0xFFDC2626)
                                                : NoriTheme.primary,
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          '$_selectedDateIso ($selWd)',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: selHoliday != null
                                                ? const Color(0xFF9F1239)
                                                : selSunday
                                                    ? const Color(0xFFDC2626)
                                                    : NoriTheme.text,
                                          ),
                                        ),
                                      ),
                                      if (selHoliday != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFFE4E6),
                                            borderRadius:
                                                BorderRadius.circular(5),
                                            border: Border.all(
                                              color: const Color(0xFFFDA4AF),
                                            ),
                                          ),
                                          child: Text(
                                            '🇻🇳 ${selHoliday.shortByLang(lang)}',
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF9F1239),
                                            ),
                                          ),
                                        )
                                      else if (selSunday)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFFE4E6),
                                            borderRadius:
                                                BorderRadius.circular(5),
                                          ),
                                          child: Text(
                                            selWd,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFFDC2626),
                                            ),
                                          ),
                                        )
                                      else
                                        Text(
                                          bi(
                                            lang,
                                            'Chọn lịch tháng ▾',
                                            'カレンダー ▾',
                                            'Pick date ▾',
                                          ),
                                          style: const TextStyle(
                                            fontSize: 11.2,
                                            fontWeight: FontWeight.w700,
                                            color: NoriTheme.primary,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 9),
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
                                      final holiday =
                                          VnHolidays.getHoliday(iso);
                                      final isHoliday = holiday != null;
                                      final isSun =
                                          dt.weekday == DateTime.sunday;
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
                                                _selectedBatchDates.length >
                                                    1) {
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
                                                    : isHoliday
                                                        ? const Color(
                                                            0xFFBE123C)
                                                        : NoriTheme.primary)
                                                : (dayHasConflict
                                                    ? const Color(0xFFFFF1F2)
                                                    : isHoliday
                                                        ? const Color(
                                                            0xFFFFE4E6)
                                                        : isSun
                                                            ? const Color(
                                                                0xFFFEF2F2)
                                                            : const Color(
                                                                0xFFF8FAFC)),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: checked
                                                  ? (dayHasConflict
                                                      ? NoriTheme.danger
                                                      : isHoliday
                                                          ? const Color(
                                                              0xFFBE123C)
                                                          : NoriTheme.primary)
                                                  : (dayHasConflict || isHoliday
                                                      ? const Color(0xFFFDA4AF)
                                                      : isSun
                                                          ? const Color(
                                                              0xFFFECACA)
                                                          : NoriTheme.border),
                                            ),
                                          ),
                                          child: Text(
                                            '${dayHasConflict ? '⛔ ' : (checked ? '✓ ' : (isHoliday ? '🇻🇳 ' : ''))}${_weekdayShort(lang, dt.weekday)} ${dt.day}/${dt.month}',
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w700,
                                              color: checked
                                                  ? Colors.white
                                                  : (dayHasConflict
                                                      ? NoriTheme.danger
                                                      : isHoliday
                                                          ? const Color(
                                                              0xFF9F1239)
                                                          : isSun
                                                              ? const Color(
                                                                  0xFFDC2626)
                                                              : NoriTheme
                                                                  .textBody),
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

                          // Side-by-side 30-Minute Select Dropdown Time Pickers (00:00 -> 00:30 -> ... -> 23:30)
                          Row(
                            children: [
                              Expanded(
                                child: InputDecorator(
                                  key: const Key('inp_start_time'),
                                  decoration: InputDecoration(
                                    labelText:
                                        '${bi(lang, 'Giờ xuất phát', '出発時刻', 'Start Time')} *',
                                    labelStyle: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      value: _startTime,
                                      isExpanded: true,
                                      isDense: true,
                                      menuMaxHeight: 320,
                                      icon: const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 19,
                                      ),
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: Theme.of(context).colorScheme.onSurface,
                                      ),
                                      items: [
                                        for (final t in _timeSelectOptions(_startTime))
                                          DropdownMenuItem<String>(
                                            value: t,
                                            child: Text(t),
                                          ),
                                      ],
                                      onChanged: (next) {
                                        if (next == null) return;
                                        setState(() {
                                          _startTime = next;
                                          _validationError = null;
                                        });
                                      },
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: InputDecorator(
                                  key: const Key('inp_end_time'),
                                  decoration: InputDecoration(
                                    labelText:
                                        '${bi(lang, 'Giờ kết thúc', '終了時刻', 'End Time')} *',
                                    labelStyle: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      value: _endTime,
                                      isExpanded: true,
                                      isDense: true,
                                      menuMaxHeight: 320,
                                      icon: const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 19,
                                      ),
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: Theme.of(context).colorScheme.onSurface,
                                      ),
                                      items: [
                                        for (final t in _timeSelectOptions(_endTime))
                                          DropdownMenuItem<String>(
                                            value: t,
                                            child: Text(t),
                                          ),
                                      ],
                                      onChanged: (next) {
                                        if (next == null) return;
                                        setState(() {
                                          _endTime = next;
                                          _validationError = null;
                                        });
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),

                          // Quick Time Preset Chips
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final slot in const [
                                ('07:30', '11:30', '07:30–11:30'),
                                ('11:30', '13:15', '11:30–13:15'),
                                ('13:30', '17:30', '13:30–17:30'),
                                ('08:00', '17:00', '08:00–17:00'),
                              ])
                                Builder(
                                  builder: (_) {
                                    final slotBusy =
                                        store.previewCalendarConflict(
                                              dates: previewDates,
                                              startTime: slot.$1,
                                              endTime: slot.$2,
                                              editingId: _editingId,
                                            ) !=
                                            null;
                                    final isSelectedSlot =
                                        _startTime == slot.$1 &&
                                            _endTime == slot.$2;
                                    return InkWell(
                                      onTap: () => setState(() {
                                        _startTime = slot.$1;
                                        _endTime = slot.$2;
                                        _validationError = null;
                                      }),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7.5,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: slotBusy
                                              ? const Color(0xFFFFF1F2)
                                              : (isSelectedSlot
                                                  ? const Color(0xFFEFF6FF)
                                                  : const Color(0xFFF8FAFC)),
                                          borderRadius:
                                              BorderRadius.circular(8),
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
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // SECTION 2: Title, Multi-Stop Route & Auto Google Maps Sub-Box
                    Text(
                      bi(
                        lang,
                        '🛣️ 2. Tiêu đề & Lộ trình chuyến đi',
                        '🛣️ 2. 予定タイトル・移動ルート',
                        '🛣️ 2. Schedule Title & Route',
                      ),
                      style: const TextStyle(
                        fontSize: 12.8,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NoriTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            key: const Key('inp_cal_title'),
                            controller: _titleCtrl,
                            maxLength: 100,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                            decoration: InputDecoration(
                              counterText: '',
                              labelText: bi(
                                lang,
                                'Tiêu đề lịch đi',
                                '予定タイトル',
                                'Schedule Title',
                              ),
                              labelStyle: const TextStyle(fontSize: 11.5),
                              hintText: bi(
                                lang,
                                'VD: Đi nhà máy KCN Thăng Long / Họp khách hàng...',
                                '例: タンロン工場訪問・取引先打合せ...',
                                'e.g. Thang Long Factory Visit / Client Meeting...',
                              ),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),

                          // Route Header Row + "Chọn trên Maps" Button pinned directly above textarea
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${bi(lang, 'Đi những đâu (Điểm đón → Điểm đến)', '移動ルート（出発地 → 目的地）', 'Where to go (Pickup → Stops → Drop-off)')} *',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: NoriTheme.textBody,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              InkWell(
                                key: const Key('btn_cus_pick_map'),
                                onTap: _openMapPicker,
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
                                          fontWeight: FontWeight.w800,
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
                            style: const TextStyle(fontSize: 13.2, height: 1.4),
                            onChanged: (val) {
                              setState(() {
                                _routeTouched = true;
                                _validationError = null;
                              });
                              _syncMapsUrlFromRoute(
                                val,
                                store.currentUser.branch,
                              );
                            },
                            decoration: InputDecoration(
                              counterText: '',
                              errorText: _routeInlineError(),
                              hintText: bi(
                                lang,
                                'VD: Đào Tấn -> KCN Yên Phong -> KCN Thăng Long',
                                '例: ダオタン -> イエンフォン -> タンロン工業団地',
                                'e.g. Dao Tan -> Yen Phong IP -> Thang Long IP',
                              ),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                          const SizedBox(height: 9),

                          // Sub-box with horizontal divider for Google Maps Link (Driver leg-fee sub-box style)
                          Container(
                            padding: const EdgeInsets.fromLTRB(9, 7, 9, 9),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.map_outlined,
                                      size: 14,
                                      color: Color(0xFF1E40AF),
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        bi(
                                          lang,
                                          'Link Google Maps lộ trình',
                                          'Googleマップ経路URL',
                                          'Google Maps Route URL',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF1E40AF),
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
                                    const SizedBox(width: 6),
                                    const Expanded(
                                      child: Divider(
                                        height: 1,
                                        thickness: 1,
                                        color: Color(0xFFCBD5E1),
                                      ),
                                    ),
                                    if (_mapsUrlCtrl.text
                                        .trim()
                                        .startsWith('http')) ...[
                                      const SizedBox(width: 6),
                                      InkWell(
                                        key: const Key('btn_cus_preview_maps'),
                                        onTap: () => openExternalUrl(
                                          _mapsUrlCtrl.text.trim(),
                                        ),
                                        child: Text(
                                          bi(
                                            lang,
                                            '↗ Xem Maps',
                                            '↗ 開く',
                                            '↗ Open',
                                          ),
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF047857),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 7),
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
                                    filled: true,
                                    fillColor: Colors.white,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 9,
                                    ),
                                    hintText: bi(
                                      lang,
                                      'Tự động tạo từ lộ trình trên...',
                                      '上のルートから自動生成...',
                                      'Auto-generated from route above...',
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // SECTION 3: Driver Notes
                    Text(
                      bi(
                        lang,
                        '📝 3. Ghi chú dặn Tài xế (Tùy chọn)',
                        '📝 3. 担当運転手へのメモ（任意）',
                        '📝 3. Note for Assigned Driver (Optional)',
                      ),
                      style: const TextStyle(
                        fontSize: 12.8,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NoriTheme.border),
                      ),
                      child: TextField(
                        key: const Key('inp_cal_note'),
                        controller: _noteCtrl,
                        maxLength: 200,
                        style: const TextStyle(fontSize: 12.8),
                        decoration: InputDecoration(
                          counterText: '',
                          labelText: bi(
                            lang,
                            'Lời nhắn / điểm hẹn đón cụ thể',
                            '待ち合わせ場所・連絡メモ',
                            'Pickup instructions / notes',
                          ),
                          labelStyle: const TextStyle(fontSize: 11.5),
                          hintText: bi(
                            lang,
                            'VD: Đón tại sảnh B lúc 07:55, có 2 vali mẫu...',
                            '例: Bロビー前で7:55待機をお願いします...',
                            'e.g. Wait at Lobby B at 07:55...',
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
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
                  ],
                ),
              ),
            ),

            // 3. Sticky Submit Footer (Driver DailyWorkingReportSheet Style)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: NoriTheme.border)),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton.icon(
                  key: const Key('btn_submit_booking'),
                  onPressed: (_saving ||
                          !_isTimeOrderValid ||
                          liveConflictError != null)
                      ? null
                      : _handleSave,
                  style: FilledButton.styleFrom(
                    backgroundColor: NoriTheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: Icon(
                    _editingId != null
                        ? Icons.edit_calendar_rounded
                        : Icons.event_available_rounded,
                    size: 19,
                  ),
                  label: Text(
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
                      fontSize: 13.8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
