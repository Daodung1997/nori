import 'dart:async';

import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../core/utils/vn_holidays.dart';
import '../state/driver_store.dart';
import 'daily_report_history_cards.dart';
import 'nori_vn_date_picker_dialog.dart';
import 'daily_working_report_sheet.dart';

/// Pure Display-Only Historical Daily Working Reports Popup (ZERO editable inputs).
class DailyReportHistoryViewerSheet extends StatefulWidget {
  const DailyReportHistoryViewerSheet({
    super.key,
    required this.store,
    required this.defaultVehicleId,
    required this.defaultPlateNo,
    this.initialDateIso,
  });

  final DriverStore store;
  final String defaultVehicleId;
  final String defaultPlateNo;
  final String? initialDateIso;

  static Future<void> show(
    BuildContext context, {
    required DriverStore store,
    required String defaultVehicleId,
    required String defaultPlateNo,
    String? initialDateIso,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.92,
        child: DailyReportHistoryViewerSheet(
          store: store,
          defaultVehicleId: defaultVehicleId,
          defaultPlateNo: defaultPlateNo,
          initialDateIso: initialDateIso,
        ),
      ),
    );
  }

  @override
  State<DailyReportHistoryViewerSheet> createState() =>
      _DailyReportHistoryViewerSheetState();
}

class _DailyReportHistoryViewerSheetState
    extends State<DailyReportHistoryViewerSheet> {
  late String _selectedDateIso;
  bool _loadingDetail = false;
  final Map<String, Map<String, dynamic>> _detailCacheByDate = {};

  DriverStore get _store => widget.store;

  List<String> _availableDates() {
    final merged = <String>{
      for (final r in _store.dailyWorkingReportsHistory)
        (r['report_date'] ?? '').toString().trim(),
      for (final m in _store.driverMileageHistory) m.date.trim(),
      for (final b in _store.historyTripsForCurrentDriver) b.date.trim(),
    }..removeWhere((d) => d.isEmpty);

    final sorted = merged.toList()..sort((a, b) => b.compareTo(a));
    if (sorted.isEmpty) {
      return [widget.initialDateIso ?? NoriI18n.todayIso];
    }
    return sorted;
  }

  @override
  void initState() {
    super.initState();
    final dates = _availableDates();
    final pastDates =
        dates.where((d) => d.compareTo(NoriI18n.todayIso) < 0).toList();
    if (widget.initialDateIso != null &&
        widget.initialDateIso!.trim().isNotEmpty) {
      _selectedDateIso = widget.initialDateIso!.trim();
    } else if (pastDates.isNotEmpty) {
      _selectedDateIso = pastDates.first;
    } else {
      _selectedDateIso = dates.first;
    }

    if (_store.isLiveMode && _store.apiClient.hasSessionCredentials) {
      unawaited(_initRemoteHistoryAndSelected());
    }
  }

  Future<void> _initRemoteHistoryAndSelected() async {
    await _store.loadDailyWorkingReportsHistory();
    if (!mounted) return;
    final dates = _availableDates();
    final pastDates =
        dates.where((d) => d.compareTo(NoriI18n.todayIso) < 0).toList();
    if (widget.initialDateIso == null &&
        _selectedDateIso == NoriI18n.todayIso &&
        pastDates.isNotEmpty) {
      setState(() {
        _selectedDateIso = pastDates.first;
      });
    }
    await _fetchDetailForDate(_selectedDateIso);
  }

  String _vehicleIdForDate(String dt) {
    final cached = _detailCacheByDate[dt];
    if (cached != null &&
        (cached['vehicle_id'] ?? '').toString().trim().isNotEmpty) {
      return cached['vehicle_id'].toString().trim();
    }
    final summary = _store.dailyWorkingReportForDate(dt);
    if (summary != null &&
        (summary['vehicle_id'] ?? '').toString().trim().isNotEmpty) {
      return summary['vehicle_id'].toString().trim();
    }
    final mLog =
        _store.driverMileageHistory.where((m) => m.date == dt).firstOrNull;
    if (mLog != null && mLog.vehicleId.trim().isNotEmpty) {
      return mLog.vehicleId.trim();
    }
    return widget.defaultVehicleId;
  }

  String _plateForDate(String dt) {
    final summary = _store.dailyWorkingReportForDate(dt);
    if (summary != null &&
        (summary['plate_no'] ?? '').toString().trim().isNotEmpty) {
      return summary['plate_no'].toString().trim();
    }
    final vid = _vehicleIdForDate(dt);
    return _store.vehicleById(vid)?.plate ?? widget.defaultPlateNo;
  }

  Future<void> _fetchDetailForDate(String dt) async {
    if (!_store.isLiveMode || !_store.apiClient.hasSessionCredentials) return;
    if (_detailCacheByDate.containsKey(dt)) return;
    setState(() => _loadingDetail = true);
    try {
      final vid = _vehicleIdForDate(dt);
      final remote = await _store.apiClient.fetchDailyWorkingReportRemote(
        dateIso: dt,
        vehicleId: vid,
      );
      if (!mounted) return;
      if (remote != null) {
        setState(() {
          _detailCacheByDate[dt] = remote;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loadingDetail = false);
      }
    }
  }

  void _selectDate(String dt) {
    if (_selectedDateIso == dt) return;
    setState(() {
      _selectedDateIso = dt;
    });
    unawaited(_fetchDetailForDate(dt));
  }

  Map<String, dynamic> _resolvedReportData(String dt) {
    final detail = _detailCacheByDate[dt];
    final summary = _store.dailyWorkingReportForDate(dt);
    if (detail != null && summary != null) {
      return <String, dynamic>{...summary, ...detail};
    }
    if (detail != null) return detail;
    if (summary != null) return summary;

    final mLog =
        _store.driverMileageHistory.where((m) => m.date == dt).firstOrNull;
    final trips = (dt == NoriI18n.todayIso
            ? _store.sameDayLegsForVehicle(_vehicleIdForDate(dt))
            : _store.historyTripsForCurrentDriver
                .where((b) => b.date == dt)
                .toList())
        .toList();

    var sumKm = 0;
    var minOdo = 0;
    var maxOdo = 0;
    final builtLegs = <Map<String, dynamic>>[];
    for (var i = 0; i < trips.length; i++) {
      final t = trips[i];
      final rawRoute = t.routeVi.isNotEmpty
          ? t.routeVi
          : (t.routeEn.isNotEmpty ? t.routeEn : t.routeJa);
      final parts = rawRoute
          .split(RegExp(r'→|->'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final os = t.odoStartKm;
      final oe = t.odoEndKm;
      final dist = (oe >= os && oe > 0)
          ? (oe - os)
          : t.effectiveKm.round().clamp(0, 9999);
      sumKm += dist;
      if (os > 0 && (minOdo == 0 || os < minOdo)) minOdo = os;
      if (oe > maxOdo) maxOdo = oe;
      builtLegs.add({
        'leg_seq': i + 1,
        'from_place': t.actualPickupLocation.isNotEmpty
            ? t.actualPickupLocation
            : (parts.isNotEmpty ? parts.first : 'Điểm đón'),
        'to_place': t.actualDropoffLocation.isNotEmpty
            ? t.actualDropoffLocation
            : (parts.length > 1 ? parts.last : 'Điểm trả'),
        'start_time':
            t.actualPickupTime.isNotEmpty ? t.actualPickupTime : t.start,
        'end_time':
            t.actualDropoffTime.isNotEmpty ? t.actualDropoffTime : t.end,
        'odo_start_km': os,
        'odo_end_km': oe,
        'distance_km': dist,
        'parking_toll_fee_vnd': t.parkingTollFeeVnd,
        'acv_airport_fee_vnd': t.acvAirportFeeVnd,
        'vetc_ex_vat_vnd': t.vetcExVatVnd,
      });
    }

    return <String, dynamic>{
      'report_date': dt,
      'vehicle_id': _vehicleIdForDate(dt),
      'odo_start_km': minOdo,
      'odo_end_km': maxOdo,
      'distance_km': sumKm > 0 ? sumKm : (mLog?.gpsKm.round() ?? 0),
      'work_start_time': builtLegs.isNotEmpty
          ? (builtLegs.first['start_time'] ?? '08:00')
          : '08:00',
      'work_end_time': builtLegs.isNotEmpty
          ? (builtLegs.last['end_time'] ?? '17:00')
          : '17:00',
      'status': 'APPROVED',
      'passenger_signed_name': trips.isNotEmpty ? trips.first.passenger : '',
      'legs': builtLegs,
    };
  }

  List<ReadOnlyLegView> _extractLegs(Map<String, dynamic> data) {
    final raw = data['legs'];
    if (raw is! List || raw.isEmpty) return const [];
    final out = <ReadOnlyLegView>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final os = (m['odo_start_km'] as num?)?.toInt() ?? 0;
      final oe = (m['odo_end_km'] as num?)?.toInt() ?? 0;
      final rawDist = (m['distance_km'] as num?)?.toInt() ?? 0;
      final dist = (os > 0 && oe >= os)
          ? (oe - os)
          : (rawDist > 0 ? rawDist : 0);
      out.add(
        ReadOnlyLegView(
          seq: (m['leg_seq'] as num?)?.toInt() ?? (i + 1),
          fromPlace: (m['from_place'] ?? '').toString(),
          toPlace: (m['to_place'] ?? '').toString(),
          startTime: (m['start_time'] ?? '').toString(),
          endTime: (m['end_time'] ?? '').toString(),
          odoStartKm: os,
          odoEndKm: oe,
          distanceKm: dist,
          parkingFeeVnd: (m['parking_toll_fee_vnd'] as num?)?.toInt() ?? 0,
          acvFeeVnd: (m['acv_airport_fee_vnd'] as num?)?.toInt() ?? 0,
          vetcFeeVnd: (m['vetc_ex_vat_vnd'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final allDates = _availableDates();
    final data = _resolvedReportData(_selectedDateIso);
    final legs = _extractLegs(data);
    final plate = _plateForDate(_selectedDateIso);
    final veh = _store.vehicleById(_vehicleIdForDate(_selectedDateIso));

    final odoStart = (data['odo_start_km'] as num?)?.toInt() ?? 0;
    final odoEnd = (data['odo_end_km'] as num?)?.toInt() ?? 0;
    final legsSumKm = legs.fold<int>(0, (acc, l) => acc + l.distanceKm);
    final distKm = legs.isNotEmpty
        ? legsSumKm
        : ((data['distance_km'] as num?)?.toInt() ??
            ((odoStart > 0 && odoEnd >= odoStart) ? (odoEnd - odoStart) : 0));
    final workStart = (data['work_start_time'] ?? '08:00').toString();
    final workEnd = (data['work_end_time'] ?? '17:00').toString();
    final legCount = legs.isNotEmpty
        ? legs.length
        : ((data['leg_count'] as num?)?.toInt() ?? 0);

    final gasL = (data['fuel_gasoline_liters'] as num?)?.toDouble() ?? 0.0;
    final dieL = (data['fuel_diesel_liters'] as num?)?.toDouble() ?? 0.0;
    final refuelOdo = (data['refuel_odo_km'] as num?)?.toInt() ?? 0;
    final refuelStation = (data['refuel_station'] ?? '').toString().trim();

    final sumLegParking = legs.fold<int>(0, (acc, e) => acc + e.parkingFeeVnd);
    final sumLegAcv = legs.fold<int>(0, (acc, e) => acc + e.acvFeeVnd);
    final sumLegVetc = legs.fold<int>(0, (acc, e) => acc + e.vetcFeeVnd);
    final parkingVnd =
        ((data['parking_bridge_fee_vnd'] as num?)?.toInt() ?? 0) > 0
            ? (data['parking_bridge_fee_vnd'] as num).toInt()
            : sumLegParking;
    final acvVnd = ((data['acv_airport_fee_vnd'] as num?)?.toInt() ?? 0) > 0
        ? (data['acv_airport_fee_vnd'] as num).toInt()
        : sumLegAcv;
    final vetcVnd = ((data['vetc_ex_vat_vnd'] as num?)?.toInt() ?? 0) > 0
        ? (data['vetc_ex_vat_vnd'] as num).toInt()
        : sumLegVetc;

    final rawChecklist = data['checklist'];
    final checklistMap = <String, bool>{
      for (final item in DailyWorkingReportSheet.checklist16Items)
        item.key:
            rawChecklist is Map ? (rawChecklist[item.key] != false) : true,
    };
    final passedCount = checklistMap.values.where((v) => v).length;
    final passengerName =
        (data['passenger_signed_name'] ?? '').toString().trim();
    final statusStr = (data['status'] ?? 'APPROVED').toString().toUpperCase();
    final noteStr = (data['note'] ?? '').toString().trim();

    return SafeArea(
      key: const ValueKey('sheet_drv_report_history_viewer'),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
              border: Border(bottom: BorderSide(color: NoriColors.border)),
            ),
            child: Column(
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _store.bi(
                              '📜 LỊCH SỬ PHIẾU BÁO CÁO NGÀY',
                              '📜 運転日報履歴（閲覧専用）',
                              '📜 DAILY REPORT HISTORY',
                            ),
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w900,
                              color: NoriColors.tealDark,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '👤 ${_store.currentDriver.name} · 🚘 $plate',
                            style: const TextStyle(
                              fontSize: 11.8,
                              fontWeight: FontWeight.w700,
                              color: NoriColors.textSub,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('btn_drv_close_report_history_top'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, size: 20),
                      tooltip: _store.bi('Đóng', '閉じる', 'Close'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Read-Only Notice Banner + Horizontal Selectable Date Strip
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
            decoration: const BoxDecoration(
              color: Color(0xFFF1F5F9),
              border: Border(bottom: BorderSide(color: NoriColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  key: const ValueKey('lbl_drv_report_readonly_banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.visibility_outlined,
                        size: 15,
                        color: Color(0xFF1D4ED8),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _store.bi(
                            'Chế độ hiển thị lịch sử (Chỉ xem — Không chỉnh sửa)',
                            '履歴表示モード（閲覧専用・編集不可）',
                            'Historical display mode (Read-only — Not editable)',
                          ),
                          style: const TextStyle(
                            fontSize: 11.3,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E40AF),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _store.bi(
                          '📅 Chọn ngày báo cáo (${allDates.length} ngày):',
                          '📅 日付を選択（${allDates.length}日分）:',
                          '📅 Select report date (${allDates.length} days):',
                        ),
                        style: const TextStyle(
                          fontSize: 11.4,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.text,
                        ),
                      ),
                    ),
                    InkWell(
                      key: const ValueKey('btn_drv_history_pick_calendar'),
                      onTap: () async {
                        final picked = await showNoriVnDatePickerDialog(
                          context: context,
                          lang: _store.lang,
                          initialDateIso: _selectedDateIso,
                          todayIso: NoriI18n.todayIso,
                          maxDateIso: NoriI18n.todayIso,
                        );
                        if (picked != null && mounted) {
                          _selectDate(picked);
                        }
                      },
                      borderRadius: BorderRadius.circular(7),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: NoriColors.tealBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.calendar_month_rounded,
                              size: 14,
                              color: NoriColors.tealDark,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _store.bi('Lịch tháng', 'カレンダー', 'Calendar'),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: NoriColors.tealDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  key: const ValueKey('list_drv_history_report_dates'),
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final dt in allDates)
                        Builder(
                          builder: (_) {
                            final isSelected = dt == _selectedDateIso;
                            final holiday = VnHolidays.getHoliday(dt);
                            final isHoliday = holiday != null;
                            final isSun = VnHolidays.isSundayIso(dt);
                            final sumRow = _store.dailyWorkingReportForDate(dt);
                            final mRow = _store.driverMileageHistory
                                .where((m) => m.date == dt)
                                .firstOrNull;
                            final chipKm = sumRow != null &&
                                    ((sumRow['distance_km'] as num?) ?? 0) > 0
                                ? (sumRow['distance_km'] as num).toInt()
                                : (mRow?.gpsKm.round() ?? 0);
                            final chipLegs =
                                (sumRow?['leg_count'] as num?)?.toInt() ?? 0;
                            final hasGas =
                                ((sumRow?['fuel_gasoline_liters'] as num?) ??
                                        0) >
                                    0;
                            final hasDiesel =
                                ((sumRow?['fuel_diesel_liters'] as num?) ?? 0) >
                                    0;
                            final isToday = dt == NoriI18n.todayIso;

                            return Padding(
                              padding: const EdgeInsets.only(right: 7),
                              child: InkWell(
                                key: ValueKey('chip_drv_history_date_$dt'),
                                onTap: () => _selectDate(dt),
                                borderRadius: BorderRadius.circular(9),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? (isHoliday
                                            ? const Color(0xFFBE123C)
                                            : NoriColors.tealDark)
                                        : isHoliday
                                            ? const Color(0xFFFFE4E6)
                                            : isSun
                                                ? const Color(0xFFFEF2F2)
                                                : Colors.white,
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      color: isSelected
                                          ? (isHoliday
                                              ? const Color(0xFFBE123C)
                                              : NoriColors.tealDark)
                                          : isHoliday
                                              ? const Color(0xFFFDA4AF)
                                              : isSun
                                                  ? const Color(0xFFFECACA)
                                                  : NoriColors.inputBorder,
                                      width: isSelected ? 1.5 : 1,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${isToday ? '🟢 ' : isHoliday ? '🇻🇳 ' : ''}$dt${isSun && !isHoliday ? ' (${VnHolidays.weekdayShortByIso(dt, _store.lang)})' : ''}${hasDiesel ? ' 🛢️' : hasGas ? ' ⛽' : ''}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: isSelected
                                              ? Colors.white
                                              : isHoliday
                                                  ? const Color(0xFF9F1239)
                                                  : isSun
                                                      ? const Color(0xFFDC2626)
                                                      : NoriColors.text,
                                        ),
                                      ),
                                      const SizedBox(height: 1.5),
                                      Text(
                                        '${isHoliday ? '${holiday.shortByLang(_store.lang)} · ' : ''}$chipKm km${chipLegs > 0 ? ' · $chipLegs chuyến' : ''}',
                                        style: TextStyle(
                                          fontSize: 10.6,
                                          fontWeight: FontWeight.w700,
                                          color: isSelected
                                              ? const Color(0xFFE2E8F0)
                                              : isHoliday
                                                  ? const Color(0xFFBE123C)
                                                  : NoriColors.tealDark,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: DailyReportHistoryBody(
              store: _store,
              selectedDateIso: _selectedDateIso,
              plate: plate,
              isDieselVehicle: veh?.isDiesel == true,
              loadingDetail: _loadingDetail,
              statusStr: statusStr,
              odoStart: odoStart,
              odoEnd: odoEnd,
              distKm: distKm,
              workStart: workStart,
              workEnd: workEnd,
              legCount: legCount,
              gasL: gasL,
              dieL: dieL,
              refuelOdo: refuelOdo,
              refuelStation: refuelStation,
              parkingVnd: parkingVnd,
              acvVnd: acvVnd,
              vetcVnd: vetcVnd,
              legs: legs,
              checklistMap: checklistMap,
              passedCount: passedCount,
              passengerName: passengerName,
              noteStr: noteStr,
            ),
          ),

          // Bottom Close Bar (Display-Only — No Save/Edit Controls)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: NoriColors.border)),
            ),
            child: SizedBox(
              width: double.infinity,
              height: 40,
              child: OutlinedButton.icon(
                key: const ValueKey('btn_drv_close_report_history_bottom'),
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: NoriColors.tealDark,
                  side: const BorderSide(color: NoriColors.tealBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.check_circle_outline, size: 17),
                label: Text(
                  _store.bi(
                    'Đóng cửa sổ xem lịch sử phiếu',
                    '履歴ビューアを閉じる',
                    'Close Report History Viewer',
                  ),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
