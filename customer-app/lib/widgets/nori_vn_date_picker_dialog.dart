import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../core/utils/vn_holidays.dart';

Future<String?> showNoriVnDatePickerDialog({
  required BuildContext context,
  required AppLang lang,
  required String initialDateIso,
  String? todayIso,
  String? minDateIso,
  String? maxDateIso,
  bool Function(String iso)? selectableDayPredicate,
  String? title,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => NoriVnDatePickerDialog(
      lang: lang,
      initialDateIso: initialDateIso,
      todayIso: todayIso,
      minDateIso: minDateIso,
      maxDateIso: maxDateIso,
      selectableDayPredicate: selectableDayPredicate,
      title: title,
    ),
  );
}

class NoriVnDatePickerDialog extends StatefulWidget {
  const NoriVnDatePickerDialog({
    super.key,
    required this.lang,
    required this.initialDateIso,
    this.todayIso,
    this.minDateIso,
    this.maxDateIso,
    this.selectableDayPredicate,
    this.title,
  });

  final AppLang lang;
  final String initialDateIso;
  final String? todayIso;
  final String? minDateIso;
  final String? maxDateIso;
  final bool Function(String iso)? selectableDayPredicate;
  final String? title;

  @override
  State<NoriVnDatePickerDialog> createState() => _NoriVnDatePickerDialogState();
}

class _NoriVnDatePickerDialogState extends State<NoriVnDatePickerDialog> {
  late int _viewYear;
  late int _viewMonth;
  late String _selectedIso;

  @override
  void initState() {
    super.initState();
    final initDt = DateTime.tryParse(widget.initialDateIso) ?? DateTime.now();
    _viewYear = initDt.year;
    _viewMonth = initDt.month;
    _selectedIso = VnHolidays.fmtIso(initDt);
  }

  String get _effectiveTodayIso {
    if (widget.todayIso != null && widget.todayIso!.trim().length == 10) {
      return widget.todayIso!.trim();
    }
    final vnNow = DateTime.now().toUtc().add(const Duration(hours: 7));
    return VnHolidays.fmtIso(vnNow);
  }

  bool _isAllowed(String iso) {
    if (widget.minDateIso != null &&
        widget.minDateIso!.isNotEmpty &&
        iso.compareTo(widget.minDateIso!) < 0) {
      return false;
    }
    if (widget.maxDateIso != null &&
        widget.maxDateIso!.isNotEmpty &&
        iso.compareTo(widget.maxDateIso!) > 0) {
      return false;
    }
    if (widget.selectableDayPredicate != null &&
        !widget.selectableDayPredicate!(iso)) {
      return false;
    }
    return true;
  }

  void _shiftMonth(int delta) {
    var m = _viewMonth + delta;
    var y = _viewYear;
    if (m < 1) {
      m = 12;
      y -= 1;
    } else if (m > 12) {
      m = 1;
      y += 1;
    }
    setState(() {
      _viewYear = y;
      _viewMonth = m;
    });
  }

  List<({String iso, int day, bool inMonth, bool isSun, bool isSat, VnHolidayInfo? holiday})>
      _buildCells() {
    final first = DateTime(_viewYear, _viewMonth, 1);
    final startOffset = first.weekday - 1; // Mon=0..Sun=6
    final gridStart = DateTime(_viewYear, _viewMonth, 1 - startOffset);
    return List.generate(42, (i) {
      final cur = DateTime(gridStart.year, gridStart.month, gridStart.day + i);
      final iso = VnHolidays.fmtIso(cur);
      return (
        iso: iso,
        day: cur.day,
        inMonth: cur.year == _viewYear && cur.month == _viewMonth,
        isSun: cur.weekday == DateTime.sunday,
        isSat: cur.weekday == DateTime.saturday,
        holiday: VnHolidays.getHoliday(iso),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang;
    final cells = _buildCells();
    final todayIso = _effectiveTodayIso;
    final monthHolidays =
        VnHolidays.groupedHolidaySummariesInMonth(_viewYear, _viewMonth, lang);
    final wdHeaders = switch (lang) {
      AppLang.ja => const ['月', '火', '水', '木', '金', '土', '日'],
      AppLang.en => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
      AppLang.vi => const ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'],
    };
    final monthTitle = switch (lang) {
      AppLang.ja => '$_viewYear年 $_viewMonth月',
      AppLang.en =>
        '$_viewYear-${_viewMonth.toString().padLeft(2, '0')}',
      AppLang.vi => 'Tháng $_viewMonth / $_viewYear',
    };

    return Dialog(
      key: const Key('dlg_nori_vn_date_picker'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Title & Close
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title ??
                          bi(
                            lang,
                            '📅 Chọn ngày (Lịch nghỉ lễ VN)',
                            '📅 日付選択（ベトナム祝日表示）',
                            '📅 Select Date (VN Holidays)',
                          ),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.text,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.of(context).pop(),
                    borderRadius: BorderRadius.circular(6),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close, size: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Month Navigator
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: NoriTheme.border),
                ),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => _shiftMonth(-1),
                      icon: const Icon(Icons.chevron_left, size: 20),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        monthTitle,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.text,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _shiftMonth(1),
                      icon: const Icon(Icons.chevron_right, size: 20),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Weekday Headers (T2..CN)
              Row(
                children: List.generate(7, (idx) {
                  final isSun = idx == 6;
                  final isSat = idx == 5;
                  return Expanded(
                    child: Container(
                      height: 24,
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isSun
                            ? const Color(0xFFFEF2F2)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        wdHeaders[idx],
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: isSun
                              ? const Color(0xFFDC2626)
                              : isSat
                                  ? const Color(0xFF2563EB)
                                  : NoriTheme.textSub,
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 4),

              // 42-Day Calendar Grid
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 42,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  crossAxisSpacing: 3,
                  mainAxisSpacing: 3,
                  childAspectRatio: 1.08,
                ),
                itemBuilder: (context, idx) {
                  final c = cells[idx];
                  final allowed = _isAllowed(c.iso);
                  final isSelected = c.iso == _selectedIso;
                  final isToday = c.iso == todayIso;
                  final isHoliday = c.holiday != null;

                  Color bg = Colors.transparent;
                  Color fg = NoriTheme.text;
                  Color? borderCol;

                  if (isSelected) {
                    bg = isHoliday
                        ? const Color(0xFFBE123C)
                        : c.isSun
                            ? const Color(0xFFDC2626)
                            : NoriTheme.primary;
                    fg = Colors.white;
                  } else if (isHoliday && c.inMonth) {
                    bg = const Color(0xFFFFE4E6);
                    fg = const Color(0xFFBE123C);
                    borderCol = const Color(0xFFFDA4AF);
                  } else if (isHoliday && !c.inMonth) {
                    bg = const Color(0xFFFFF1F2);
                    fg = const Color(0xFFE11D48).withValues(alpha: 0.65);
                  } else if (c.isSun && c.inMonth) {
                    bg = const Color(0xFFFEF2F2);
                    fg = const Color(0xFFDC2626);
                    borderCol = const Color(0xFFFECACA);
                  } else if (c.isSun && !c.inMonth) {
                    fg = const Color(0xFFEF4444).withValues(alpha: 0.55);
                  } else if (!c.inMonth) {
                    fg = const Color(0xFF94A3B8);
                  } else if (c.isSat) {
                    fg = const Color(0xFF2563EB);
                  }

                  if (isToday && !isSelected) {
                    borderCol = NoriTheme.primary;
                  }

                  return Opacity(
                    opacity: allowed ? 1.0 : 0.32,
                    child: Material(
                      color: bg,
                      borderRadius: BorderRadius.circular(7),
                      child: InkWell(
                        key: Key('nori_dp_day_${c.iso}'),
                        onTap: allowed
                            ? () => Navigator.of(context).pop(c.iso)
                            : null,
                        borderRadius: BorderRadius.circular(7),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(7),
                            border: borderCol != null
                                ? Border.all(
                                    color: borderCol,
                                    width: isToday ? 1.4 : 1,
                                  )
                                : null,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '${c.day}',
                                style: TextStyle(
                                  fontSize: 12.2,
                                  fontWeight:
                                      (isSelected || isHoliday || c.isSun || isToday)
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                  color: fg,
                                  height: 1.05,
                                ),
                              ),
                              if (isHoliday)
                                Container(
                                  width: 4,
                                  height: 4,
                                  margin: const EdgeInsets.only(top: 2),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isSelected
                                        ? Colors.white
                                        : const Color(0xFFBE123C),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),

              // Legend + Month Holidays Callout
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFE4E6),
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: const Color(0xFFFDA4AF)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        bi(lang, '🇻🇳 Nghỉ lễ VN', '🇻🇳 ベトナム祝日', '🇻🇳 VN Holiday'),
                        style: const TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF9F1239),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        bi(lang, 'Chủ nhật (CN)', '日曜日', 'Sunday'),
                        style: const TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (monthHolidays.isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1F2),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: const Color(0xFFFECDD3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in monthHolidays)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1.5),
                          child: Row(
                            children: [
                              Text(
                                '🇻🇳 ${item.dateLabel}',
                                style: const TextStyle(
                                  fontSize: 10.8,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF9F1239),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  item.title,
                                  textAlign: TextAlign.right,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10.8,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF9F1239),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),

              // Footer Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _isAllowed(todayIso)
                        ? () => Navigator.of(context).pop(todayIso)
                        : null,
                    style: TextButton.styleFrom(
                      backgroundColor: NoriTheme.primaryLight,
                      foregroundColor: NoriTheme.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(
                      bi(lang, 'Hôm nay', '今日', 'Today'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: NoriTheme.textSub,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(
                      bi(lang, 'Đóng', '閉じる', 'Close'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
