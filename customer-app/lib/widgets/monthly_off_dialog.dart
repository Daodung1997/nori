import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../core/utils/vn_holidays.dart';
import '../models/models.dart';
import '../state/customer_store.dart';
import 'nori_badge.dart';
import 'nori_vn_date_picker_dialog.dart';

Future<void> showMonthlyOffDialog({
  required BuildContext context,
  required Booking booking,
  required CustomerContract? contract,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => MonthlyOffDialog(
      booking: booking,
      contract: contract,
    ),
  );
}

class MonthlyOffDialog extends StatefulWidget {
  const MonthlyOffDialog({
    super.key,
    required this.booking,
    required this.contract,
  });

  final Booking booking;
  final CustomerContract? contract;

  @override
  State<MonthlyOffDialog> createState() => _MonthlyOffDialogState();
}

class _MonthlyOffDialogState extends State<MonthlyOffDialog> {
  static const List<String> _wdOrder = [
    'mon',
    'tue',
    'wed',
    'thu',
    'fri',
    'sat',
    'sun',
  ];

  static const Map<String, List<String>> _wdLabels = {
    'mon': ['T2', '月', 'Mon'],
    'tue': ['T3', '火', 'Tue'],
    'wed': ['T4', '水', 'Wed'],
    'thu': ['T5', '木', 'Thu'],
    'fri': ['T6', '金', 'Fri'],
    'sat': ['T7', '土', 'Sat'],
    'sun': ['CN', '日', 'Sun'],
  };

  late List<String> _draftDates;
  String _futureDateIso = '';
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final store = CustomerStoreScope.of(context);
      _draftDates =
          List<String>.from(store.scheduledOffDatesForVehicle(widget.booking.vehicleId));
      _initialized = true;
    }
  }

  String _fmtIso(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  bool _isValidDay(String iso, String today) {
    final c = widget.contract;
    if (c != null) {
      return c.isValidContractDay(iso, today: today);
    }
    if (iso.isEmpty || iso.compareTo(today) < 0) return false;
    final dt = DateTime.tryParse(iso);
    if (dt == null) return false;
    return dt.weekday <= 5;
  }

  void _toggleDate(String iso) {
    setState(() {
      if (_draftDates.contains(iso)) {
        _draftDates.remove(iso);
      } else {
        _draftDates = [..._draftDates, iso]..sort();
      }
    });
  }

  Future<void> _pickFutureDate(CustomerStore store) async {
    final base = DateTime.tryParse(store.today) ?? DateTime(2026, 12, 7);
    final maxDt = (widget.contract != null &&
            !widget.contract!.autoRenew &&
            widget.contract!.contractEnd.isNotEmpty)
        ? (DateTime.tryParse(widget.contract!.contractEnd) ??
            DateTime(2027, 12, 31))
        : DateTime(2027, 12, 31);
    final safeMax =
        maxDt.isBefore(base) ? base.add(const Duration(days: 365)) : maxDt;
    final initialIso = _futureDateIso.isNotEmpty
        ? _futureDateIso
        : _fmtIso(base.add(const Duration(days: 1)));

    final pickedIso = await showNoriVnDatePickerDialog(
      context: context,
      lang: store.lang,
      initialDateIso: initialIso,
      todayIso: store.today,
      minDateIso: _fmtIso(base),
      maxDateIso: _fmtIso(safeMax),
    );
    if (pickedIso != null && mounted) {
      setState(() {
        _futureDateIso = pickedIso;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final today = store.today;
    final c = widget.contract;

    final activeWds = (c != null && c.weekdays.isNotEmpty)
        ? c.weekdays
        : const ['mon', 'tue', 'wed', 'thu', 'fri'];
    final wdText = _wdOrder
        .where(activeWds.contains)
        .map((k) => bi(lang, _wdLabels[k]![0], _wdLabels[k]![1], _wdLabels[k]![2]))
        .join(', ');
    final rangeText = (c != null && c.contractStart.isNotEmpty)
        ? '${c.contractStart} → ${c.autoRenew ? bi(lang, 'Tự gia hạn', '自動更新', 'Auto-renew') : (c.contractEnd.isNotEmpty ? c.contractEnd : '—')}'
        : '';

    final todayDt = DateTime.tryParse(today) ?? DateTime(2026, 12, 7);
    final monOffset = todayDt.weekday - 1;
    final startDt =
        DateTime(todayDt.year, todayDt.month, todayDt.day - monOffset);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: NoriTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Modal Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      bi(
                        lang,
                        '🏖️ Báo lịch nghỉ dùng xe',
                        '🏖️ 運休日設定',
                        '🏖️ Schedule Off Days',
                      ),
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 19),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // Modal Body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NoriBadge(
                      label:
                          '📅 $wdText${rangeText.isNotEmpty ? ' · $rangeText' : ''}',
                      tone: NoriBadgeTone.info,
                    ),
                    const SizedBox(height: 12),
                    // 7-Column Weekday Header
                    Row(
                      children: _wdOrder.map((k) {
                        final lbl = bi(
                          lang,
                          _wdLabels[k]![0],
                          _wdLabels[k]![1],
                          _wdLabels[k]![2],
                        );
                        final isSun = k == 'sun';
                        final isSat = k == 'sat';
                        return Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            decoration: BoxDecoration(
                              color: isSun
                                  ? const Color(0xFFFEF2F2)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              lbl,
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
                      }).toList(),
                    ),
                    const SizedBox(height: 6),
                    // 21-Day 7-Column Calendar Grid
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 21,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        crossAxisSpacing: 5,
                        mainAxisSpacing: 5,
                        childAspectRatio: 1.05,
                      ),
                      itemBuilder: (context, i) {
                        final dt = DateTime(
                            startDt.year, startDt.month, startDt.day + i);
                        final iso = _fmtIso(dt);
                        final valid = _isValidDay(iso, today);
                        final selected = _draftDates.contains(iso);
                        final isToday = iso == today;
                        final holiday = VnHolidays.getHoliday(iso);
                        final isHoliday = holiday != null;
                        final isSun = dt.weekday == DateTime.sunday;
                        final label = dt.day == 1
                            ? '${dt.day}/${dt.month}'
                            : '${dt.day}';

                        final bg = selected
                            ? (isHoliday
                                ? const Color(0xFFBE123C)
                                : NoriTheme.accent)
                            : isHoliday
                                ? const Color(0xFFFFE4E6)
                                : isSun
                                    ? const Color(0xFFFEF2F2)
                                    : (valid ? Colors.white : NoriTheme.pillBg);
                        final fg = selected
                            ? Colors.white
                            : isHoliday
                                ? const Color(0xFFBE123C)
                                : isSun
                                    ? const Color(0xFFDC2626)
                                    : (valid
                                        ? NoriTheme.text
                                        : const Color(0xFF94A3B8));
                        final borderCol = selected
                            ? (isHoliday
                                ? const Color(0xFF9F1239)
                                : NoriTheme.accentDark)
                            : (isToday
                                ? NoriTheme.primary
                                : isHoliday
                                    ? const Color(0xFFFDA4AF)
                                    : isSun
                                        ? const Color(0xFFFECACA)
                                        : (valid
                                            ? NoriTheme.inputBorder
                                            : const Color(0xFFE2E8F0)));

                        return Material(
                          color: bg,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            onTap: valid ? () => _toggleDate(iso) : null,
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: borderCol,
                                  width: (selected || isToday || isHoliday)
                                      ? 1.5
                                      : 1,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    label,
                                    style: TextStyle(
                                      color: fg,
                                      fontSize: 12,
                                      fontWeight:
                                          (selected || isToday || isHoliday || isSun)
                                              ? FontWeight.w800
                                              : FontWeight.w600,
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
                                        color: selected
                                            ? Colors.white
                                            : const Color(0xFFBE123C),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    // Date Picker + "+ Thêm ngày"
                    Row(
                      children: [
                        Expanded(
                          child: Builder(
                            builder: (_) {
                              final futHoliday = _futureDateIso.isNotEmpty
                                  ? VnHolidays.getHoliday(_futureDateIso)
                                  : null;
                              final futSun = _futureDateIso.isNotEmpty &&
                                  VnHolidays.isSundayIso(_futureDateIso);
                              return InkWell(
                                onTap: () => _pickFutureDate(store),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  height: 36,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  alignment: Alignment.centerLeft,
                                  decoration: BoxDecoration(
                                    color: futHoliday != null
                                        ? const Color(0xFFFFF1F2)
                                        : futSun
                                            ? const Color(0xFFFEF2F2)
                                            : Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: futHoliday != null
                                          ? const Color(0xFFFDA4AF)
                                          : futSun
                                              ? const Color(0xFFFECACA)
                                              : NoriTheme.inputBorder,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.calendar_today_outlined,
                                        size: 15,
                                        color: futHoliday != null
                                            ? const Color(0xFFBE123C)
                                            : futSun
                                                ? const Color(0xFFDC2626)
                                                : NoriTheme.textSub,
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          _futureDateIso.isNotEmpty
                                              ? '$_futureDateIso${futHoliday != null ? ' · 🇻🇳 ${futHoliday.shortByLang(lang)}' : futSun ? ' (${VnHolidays.weekdayShortByIso(_futureDateIso, lang)})' : ''}'
                                              : bi(
                                                  lang,
                                                  'Chọn ngày nghỉ tương lai...',
                                                  '将来の運休日を選択...',
                                                  'Pick future date...',
                                                ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.2,
                                            fontWeight: (futHoliday != null ||
                                                    futSun)
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                            color: futHoliday != null
                                                ? const Color(0xFF9F1239)
                                                : futSun
                                                    ? const Color(0xFFDC2626)
                                                    : (_futureDateIso.isNotEmpty
                                                        ? NoriTheme.text
                                                        : NoriTheme.textSub),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          onPressed: () {
                            if (!_isValidDay(_futureDateIso, today)) {
                              store.emitToast(
                                'MSG-CUS-E02',
                                forceType: NoriMsgType.error,
                              );
                              return;
                            }
                            if (!_draftDates.contains(_futureDateIso)) {
                              setState(() {
                                _draftDates = [..._draftDates, _futureDateIso]
                                  ..sort();
                                _futureDateIso = '';
                              });
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: NoriTheme.accent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(
                            bi(lang, '＋ Thêm ngày', '＋ 日付追加', '＋ Add Date'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    // Selected Date Chips
                    Text(
                      bi(
                        lang,
                        'Đã chọn (${_draftDates.length} ngày):',
                        '選択済（${_draftDates.length}日）:',
                        'Selected (${_draftDates.length} days):',
                      ),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: NoriTheme.textBody,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_draftDates.isEmpty)
                      Text(
                        bi(lang, 'Chưa chọn ngày nào', '未選択', 'None selected'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: NoriTheme.textSub,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _draftDates.map((iso) {
                          return NoriBadge(
                            label: '🏖️ ${NoriTheme.shortDate(iso)}',
                            tone: NoriBadgeTone.teal,
                            trailing: GestureDetector(
                              onTap: () {
                                setState(() => _draftDates.remove(iso));
                              },
                              child: const Icon(
                                Icons.close,
                                size: 13,
                                color: NoriTheme.accentDark,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                  ],
                ),
              ),
            ),
            // Modal Footer
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: const BoxDecoration(
                color: NoriTheme.surfaceMuted,
                border: Border(top: BorderSide(color: NoriTheme.border)),
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(12),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: NoriTheme.border),
                      foregroundColor: NoriTheme.text,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(bi(lang, 'Hủy', 'キャンセル', 'Cancel')),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () {
                      store.saveMonthlyOffDates(widget.booking, _draftDates);
                      Navigator.of(context).pop();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: NoriTheme.accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      bi(
                        lang,
                        '✅ Lưu lịch nghỉ',
                        '✅ 運休日を保存',
                        '✅ Save Schedule',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
