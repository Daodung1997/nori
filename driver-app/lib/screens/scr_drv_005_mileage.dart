import 'dart:async';

import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../services/nori_transport.dart';
import '../state/driver_store.dart';
import '../widgets/daily_report_history_viewer_sheet.dart';
import '../widgets/daily_working_report_sheet.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_005 — Driver Daily GPS/ODO Service Mileage Summary & Historical Daily Working Reports
class ScrDrv005Mileage extends StatefulWidget {
  const ScrDrv005Mileage({super.key, required this.store});

  final DriverStore store;

  @override
  State<ScrDrv005Mileage> createState() => _ScrDrv005MileageState();
}

class _ScrDrv005MileageState extends State<ScrDrv005Mileage> {
  DriverStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    if (_store.isLiveMode && _store.apiClient.hasSessionCredentials) {
      unawaited(_store.loadDailyWorkingReportsHistory());
    }
  }

  Future<void> _quickScanPaperReportAndOpenForm({
    required bool preferCamera,
    required String vehicleId,
    required String plateNo,
  }) async {
    final picked = await pickPlatformReportPhoto(preferCamera: preferCamera);
    if (picked == null || !mounted) return;
    await DailyWorkingReportSheet.show(
      context,
      store: _store,
      vehicleId: vehicleId,
      plateNo: plateNo,
      initialPickedPhoto: picked,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bk = _store.activeBooking;
    final veh = _store.vehicleById(bk.vehicleId);
    final sameDayLegs = _store.sameDayLegsForVehicle(bk.vehicleId);
    final todayReport = _store.todayDailyWorkingReportForVehicle(bk.vehicleId);
    final totalKm = _store.totalGpsKmTodayForVehicle(bk.vehicleId);
    final contract = _store.contractById(bk.cusId);
    final limitKm = contract?.limitKm ?? bk.limitKm;
    final overRate = contract?.overRate ?? 15000;
    final overKm = totalKm > limitKm ? totalKm - limitKm : 0.0;
    final overFee = overKm * overRate;
    final isOverLimit = overKm > 0;

    return Column(
      children: [
        NoriDriverHeader(
          store: _store,
          title: _store.bi(
            '🛣️ Quãng đường GPS hôm nay',
            '🛣️ 本日のGPS走行距離',
            "🛣️ Today's GPS Mileage",
          ),
          showSettingsButton: true,
        ),

        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. TOP PRIORITY: Driver Daily Working Report + Paper Photo Scan Auto-Fill
                    NoriCard(
                      key: const ValueKey('crd_drv_top_daily_report_priority'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text('📝 ', style: TextStyle(fontSize: 16)),
                              Expanded(
                                child: Text(
                                  _store.bi(
                                    'Phiếu Báo cáo Ngày · Đổ Xăng/Dầu & Kiểm tra Xe',
                                    '運転日報・給油（ガソリン/軽油）・日常点検',
                                    'Daily Report · Fuel (Gas/Diesel) & 16-Item Check',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 13.8,
                                    fontWeight: FontWeight.w900,
                                    color: NoriColors.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (todayReport != null) ...[
                            Builder(
                              builder: (_) {
                                final gasL =
                                    (todayReport['fuel_gasoline_liters']
                                                as num?)
                                            ?.toDouble() ??
                                        0.0;
                                final dieL =
                                    (todayReport['fuel_diesel_liters'] as num?)
                                            ?.toDouble() ??
                                        0.0;
                                final rOdo =
                                    (todayReport['refuel_odo_km'] as num?)
                                            ?.toInt() ??
                                        0;
                                final stName =
                                    (todayReport['refuel_station'] ?? '')
                                        .toString();
                                final legCnt =
                                    (todayReport['leg_count'] as num?)
                                            ?.toInt() ??
                                        1;
                                final chkCnt =
                                    (todayReport['checklist_passed_count']
                                                as num?)
                                            ?.toInt() ??
                                        16;
                                final fuelBadge = dieL > 0
                                    ? '🛢️ Đã đổ Dầu DO: ${dieL.toStringAsFixed(1)} L${rOdo > 0 ? ' (ODO $rOdo)' : ''}${stName.isNotEmpty ? ' · $stName' : ''}'
                                    : gasL > 0
                                        ? '⛽ Đã đổ Xăng: ${gasL.toStringAsFixed(1)} L${rOdo > 0 ? ' (ODO $rOdo)' : ''}${stName.isNotEmpty ? ' · $stName' : ''}'
                                        : (veh?.isDiesel == true
                                            ? '🛢️ Xe máy Dầu DO — Chưa đổ nhiên liệu hôm nay'
                                            : '⛽ Xe máy Xăng — Chưa đổ nhiên liệu hôm nay');
                                return Container(
                                  key: const ValueKey(
                                    'box_drv_today_report_status',
                                  ),
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(9),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF0FDF4),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: NoriColors.tealBorder,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '✅ Hôm nay: $legCnt chặng · Tổng ${totalKm.toStringAsFixed(0)} km (ODO ${todayReport['odo_start_km'] ?? 0} → ${todayReport['odo_end_km'] ?? 0}) · KT xe $chkCnt/16 đạt',
                                        style: const TextStyle(
                                          fontSize: 11.6,
                                          fontWeight: FontWeight.w800,
                                          color: NoriColors.tealDark,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        fuelBadge,
                                        style: TextStyle(
                                          fontSize: 11.4,
                                          fontWeight: FontWeight.w800,
                                          color: dieL > 0
                                              ? const Color(0xFF92400E)
                                              : const Color(0xFF065F46),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ] else
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                _store.bi(
                                  'Nhập trực tiếp trên ứng dụng hoặc chụp ảnh phiếu giấy viết tay để hệ thống tự động đọc các chặng đi, giờ & chỉ số KM vào form.',
                                  'アプリで直接入力するか、手書きの「運転日報」用紙を撮影して区間・時刻・ODOを自動入力できます。',
                                  'Enter directly in-app or snap a photo of your handwritten paper report to auto-fill legs, times & ODO.',
                                ),
                                style: const TextStyle(
                                  fontSize: 11.8,
                                  color: NoriColors.textSub,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          SizedBox(
                            width: double.infinity,
                            height: 39,
                            child: FilledButton.icon(
                              key: const ValueKey(
                                'btn_open_daily_working_report',
                              ),
                              onPressed: () {
                                DailyWorkingReportSheet.show(
                                  context,
                                  store: _store,
                                  vehicleId: veh?.id ?? bk.vehicleId,
                                  plateNo: veh?.plate ?? bk.vehicleId,
                                );
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: NoriColors.teal,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                              icon: const Icon(
                                Icons.fact_check_outlined,
                                size: 17,
                              ),
                              label: Text(
                                _store.bi(
                                  '📝 Mở Phiếu Báo cáo Ngày & Kiểm tra Xe (16 mục)',
                                  '📝 運転日報・16項目点検シートを開く',
                                  '📝 Open Daily Working Report & 16-Item Check',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: SizedBox(
                                  height: 35,
                                  child: OutlinedButton.icon(
                                    key: const ValueKey(
                                      'btn_tab2_capture_paper_report',
                                    ),
                                    onPressed: () =>
                                        _quickScanPaperReportAndOpenForm(
                                      preferCamera: true,
                                      vehicleId: veh?.id ?? bk.vehicleId,
                                      plateNo: veh?.plate ?? bk.vehicleId,
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: const Color(0xFFECFDF5),
                                      foregroundColor: NoriColors.tealDark,
                                      side: const BorderSide(
                                        color: NoriColors.teal,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.camera_alt_outlined,
                                      size: 15.5,
                                    ),
                                    label: Text(
                                      _store.bi(
                                        'Chụp phiếu giấy',
                                        '日報を撮影',
                                        'Snap Paper',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SizedBox(
                                  height: 35,
                                  child: OutlinedButton.icon(
                                    key: const ValueKey(
                                      'btn_tab2_pick_paper_report',
                                    ),
                                    onPressed: () =>
                                        _quickScanPaperReportAndOpenForm(
                                      preferCamera: false,
                                      vehicleId: veh?.id ?? bk.vehicleId,
                                      plateNo: veh?.plate ?? bk.vehicleId,
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: const Color(0xFFF0F9FF),
                                      foregroundColor: const Color(0xFF0369A1),
                                      side: const BorderSide(
                                        color: Color(0xFF7DD3FC),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.document_scanner_outlined,
                                      size: 15.5,
                                    ),
                                    label: Text(
                                      _store.bi(
                                        'Chọn ảnh tự điền',
                                        '画像から自動入力',
                                        'Pick & Auto-Fill',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 2. Live Auto-Measured GPS/ODO Distance Card + "+ Chạy thêm 15 km" Button
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        gradient: NoriColors.driverHeaderGradient,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x220F172A),
                            blurRadius: 8,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _store.bi(
                                        '📟 Tổng chiều dài chuyến hôm nay (Σ KM cuối − KM đầu)',
                                        '📟 本日総運行距離（Σ降車ODO − 乗車ODO）',
                                        '📟 Total Trip Length Today (Σ End ODO − Start ODO)',
                                      ),
                                      style: const TextStyle(
                                        color: Color(0xEBFFFFFF),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${totalKm.toStringAsFixed(1)} km',
                                      key: const ValueKey('lbl_gps_distance'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 26,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0x33FFFFFF),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  _store.bi(
                                    '● Tự động đo GPS',
                                    '● GPS自動計測中',
                                    '● Auto GPS Tracking',
                                  ),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '🚘 ${veh?.plate ?? ''} · ${veh?.model ?? ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xE0FFFFFF),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                height: 30,
                                child: OutlinedButton(
                                  key: const ValueKey('btn_sim_add_15km'),
                                  onPressed: _store.simulateAdd15Km,
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: const Color(0x26FFFFFF),
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(
                                      color: Color(0x75FFFFFF),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  child: Text(
                                    _store.bi(
                                      '＋ Chạy thêm 15 km',
                                      '＋ 15 km 走行シミュレート',
                                      '+ Add 15 km',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 2b. Today's ODO Trips Breakdown (No Route Map on Tab 2 per user specification)
                    NoriAlertBanner(
                      key: const ValueKey('lbl_multi_leg_summary'),
                      tone: NoriAlertTone.info,
                      text: '',
                      child: Builder(
                        builder: (_) {
                          final repLegs = (todayReport != null &&
                                  todayReport['legs'] is List &&
                                  (todayReport['legs'] as List).isNotEmpty)
                              ? (todayReport['legs'] as List)
                                  .whereType<Map>()
                                  .toList()
                              : const <Map>[];
                          if (repLegs.isNotEmpty) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '📋 ${_store.bi('Chi tiết các chặng ODO hôm nay (${repLegs.length} chuyến — ${totalKm.toStringAsFixed(0)} km):', '本日の区間別ODO内訳（${repLegs.length}便 — ${totalKm.toStringAsFixed(0)} km）:', "Today's Recorded ODO Trips (${repLegs.length} — ${totalKm.toStringAsFixed(0)} km):")}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF1E40AF),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                for (var i = 0; i < repLegs.length; i++)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 3.5),
                                    child: Text(
                                      '• #${i + 1} (${repLegs[i]['start_time'] ?? ''}–${repLegs[i]['end_time'] ?? ''}): ${repLegs[i]['from_place'] ?? ''} → ${repLegs[i]['to_place'] ?? ''} — ODO ${repLegs[i]['odo_start_km'] ?? 0} → ${repLegs[i]['odo_end_km'] ?? 0} (${((repLegs[i]['odo_end_km'] as num? ?? 0) - (repLegs[i]['odo_start_km'] as num? ?? 0)).clamp(0, 99999)} km)',
                                      style: const TextStyle(
                                        fontSize: 11.8,
                                        color: Color(0xFF1E3A8A),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '📋 ${_store.bi('Chi tiết chuyến trong ngày (${sameDayLegs.length} chuyến):', '本日の運行内訳（${sameDayLegs.length}便）:', "Today's Trips (${sameDayLegs.length}):")}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF1E40AF),
                                ),
                              ),
                              const SizedBox(height: 5),
                              for (final leg in sameDayLegs)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Text(
                                    '• ${leg.hasAnyActualTime ? '${_store.bi('Đặt', '予定', 'Sch')} ${leg.start}–${leg.end} | ${_store.bi('TT', '実', 'Act')} ${leg.actualPickupTime.isNotEmpty ? leg.actualPickupTime : leg.start}–${leg.actualDropoffTime.isNotEmpty ? leg.actualDropoffTime : '…'}' : '${leg.start}–${leg.end}'}: ${leg.bookingNo} ${leg.passenger} — ${leg.hasRecordedOdoPair ? 'ODO ${leg.odoStartKm}→${leg.odoEndKm} (= ${leg.recordedOdoDeltaKm} km)' : leg.odoStartKm > 0 ? 'ODO đón ${leg.odoStartKm} (đang chạy)' : _store.bi('Chưa nhập ODO đón/trả', 'ODO未記録', 'Pending ODO')}',
                                    style: const TextStyle(
                                      fontSize: 11.8,
                                      color: Color(0xFF1E3A8A),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3. Daily GPS Limit & Excess Km Calculation Card
                    NoriCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _store.bi(
                              '📊 Tổng hợp Km GPS & Định mức hôm nay',
                              '📊 本日のGPS距離・上限集計',
                              "📊 Today's GPS Mileage & Limit Summary",
                            ),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            key: const ValueKey('crd_km_calc'),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isOverLimit
                                  ? NoriColors.amberNoteBg
                                  : const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isOverLimit
                                    ? NoriColors.warning
                                    : NoriColors.success,
                                width: 1.5,
                              ),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _store.bi(
                                          'Tổng Km phục vụ hôm nay (Σ Đón → Trả):',
                                          '本日の運行距離合計（Σ乗車→降車）:',
                                          'Total Served Km Today (Σ Pickup → Dropoff):',
                                        ),
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${totalKm.toStringAsFixed(1)} km',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _store.bi(
                                          'Định mức hợp đồng:',
                                          '契約基本上限:',
                                          'Contract Limit:',
                                        ),
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: NoriColors.textMuted,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '$limitKm km / ${_store.bi('ngày', '日', 'day')}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: NoriColors.textMuted,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                const Divider(
                                  color: NoriColors.inputBorder,
                                  height: 1,
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      _store.bi(
                                        'Vượt định mức & Phụ phí:',
                                        '超過距離・追加料金:',
                                        'Excess Km & Surcharge:',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      isOverLimit
                                          ? '+${overKm.toStringAsFixed(1)} km → +${NoriI18n.formatVnd(overFee, lang: _store.lang)}'
                                          : '0 km',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: isOverLimit
                                            ? NoriColors.danger
                                            : NoriColors.successDark,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _store.bi(
                              'ℹ️ Quãng đường phục vụ (Đón → Trả) được GPS tự động đồng bộ về Admin ngay khi bạn bấm «3. Hoàn thành» trên màn Lịch trình.',
                              'ℹ️ サービス距離（乗車→降車）は予定画面で「3. 運行完了」を押すと自動的に管理者へ同期されます。',
                              "ℹ️ Service distance (Pickup → Drop-off) is automatically synced to Admin when you tap '3. Completed' on the Schedule screen.",
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              color: NoriColors.textSub,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 4. Personal Mileage & Historical Daily Working Reports (Tap to Open Display-Only History Popup!)
                    NoriCard(
                      key: const ValueKey('crd_drv_mileage_history'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _store.bi(
                                    '📜 Lịch sử chuyến chạy & Km của tôi',
                                    '📜 マイ運行・運転日報履歴',
                                    '📜 My Trip & Daily Report History',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 13.2,
                                    fontWeight: FontWeight.w800,
                                    color: NoriColors.text,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                height: 29,
                                child: OutlinedButton.icon(
                                  key: const ValueKey(
                                    'btn_drv_open_report_history_popup',
                                  ),
                                  onPressed: () {
                                    DailyReportHistoryViewerSheet.show(
                                      context,
                                      store: _store,
                                      defaultVehicleId: veh?.id ?? bk.vehicleId,
                                      defaultPlateNo:
                                          veh?.plate ?? bk.vehicleId,
                                    );
                                  },
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: NoriColors.tealDark,
                                    side: const BorderSide(
                                      color: NoriColors.tealBorder,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.history_edu_outlined,
                                    size: 14.5,
                                  ),
                                  label: Text(
                                    _store.bi(
                                      'DS Phiếu cũ',
                                      '過去日報一覧',
                                      'Past Reports',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Builder(
                            builder: (_) {
                              final mergedDates = <String>{
                                for (final r in _store.dailyWorkingReportsHistory)
                                  (r['report_date'] ?? '').toString(),
                                for (final m in _store.driverMileageHistory)
                                  m.date,
                              }..removeWhere((s) => s.isEmpty);
                              final sortedDates = mergedDates.toList()
                                ..sort((a, b) => b.compareTo(a));

                              if (sortedDates.isEmpty &&
                                  _store.historyTripsForCurrentDriver.isEmpty) {
                                return Text(
                                  _store.bi(
                                    'Chưa có dữ liệu lịch sử Km cho tài khoản của bạn.',
                                    'あなたのアカウントの走行距離履歴はまだありません。',
                                    'No mileage history recorded for your account yet.',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: NoriColors.textSub,
                                  ),
                                );
                              }

                              return Column(
                                children: [
                                  for (final dt in sortedDates.take(10))
                                    Builder(
                                      builder: (_) {
                                        final rep =
                                            _store.dailyWorkingReportForDate(dt);
                                        final mLog = _store.driverMileageHistory
                                            .where((m) => m.date == dt)
                                            .firstOrNull;
                                        final rowVehId =
                                            (rep?['vehicle_id'] ??
                                                    mLog?.vehicleId ??
                                                    veh?.id ??
                                                    bk.vehicleId)
                                                .toString();
                                        final rowPlate =
                                            (rep?['plate_no'] ??
                                                    _store
                                                        .vehicleById(rowVehId)
                                                        ?.plate ??
                                                    rowVehId)
                                                .toString();
                                        final kmVal = rep != null &&
                                                ((rep['distance_km'] as num?) ??
                                                        0) >
                                                    0
                                            ? (rep['distance_km'] as num)
                                                .toDouble()
                                            : (mLog?.gpsKm ?? 0.0);
                                        final rowLimit = mLog?.limitKm ?? limitKm;
                                        final isPast = dt.compareTo(
                                              NoriI18n.todayIso,
                                            ) <
                                            0;
                                        final gasL = (rep?['fuel_gasoline_liters']
                                                    as num?)
                                                ?.toDouble() ??
                                            0.0;
                                        final dieL = (rep?['fuel_diesel_liters']
                                                    as num?)
                                                ?.toDouble() ??
                                            0.0;
                                        final legCnt =
                                            (rep?['leg_count'] as num?)
                                                    ?.toInt() ??
                                                0;
                                        final os =
                                            (rep?['odo_start_km'] as num?)
                                                    ?.toInt() ??
                                                0;
                                        final oe =
                                            (rep?['odo_end_km'] as num?)
                                                    ?.toInt() ??
                                                0;

                                        return Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 7),
                                          child: InkWell(
                                            key: ValueKey(
                                              'row_drv_history_report_$dt',
                                            ),
                                            onTap: () {
                                              DailyReportHistoryViewerSheet
                                                  .show(
                                                context,
                                                store: _store,
                                                defaultVehicleId: rowVehId,
                                                defaultPlateNo: rowPlate,
                                                initialDateIso: dt,
                                              );
                                            },
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 8.5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isPast
                                                    ? NoriColors.phoneBg
                                                    : const Color(0xFFF0FDF4),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: isPast
                                                      ? NoriColors.border
                                                      : NoriColors.tealBorder,
                                                ),
                                              ),
                                              child: Row(
                                                children: [
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          '📅 $dt · 🚘 $rowPlate${legCnt > 0 ? ' · $legCnt chuyến' : ''}',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 12,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color:
                                                                NoriColors.text,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Text(
                                                          '${os > 0 && oe > 0 ? 'ODO $os → $oe · ' : ''}${_store.bi('Định mức', '上限', 'Limit')}: $rowLimit km'
                                                          '${dieL > 0 ? ' · 🛢️ Dầu ${dieL.toStringAsFixed(1)}L' : gasL > 0 ? ' · ⛽ Xăng ${gasL.toStringAsFixed(1)}L' : ''}',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 11.1,
                                                            color: NoriColors
                                                                .textSub,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment.end,
                                                    children: [
                                                      Text(
                                                        '${kmVal.toStringAsFixed(1)} km',
                                                        style: const TextStyle(
                                                          fontSize: 12.8,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          color: NoriColors
                                                              .tealDark,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        _store.bi(
                                                          '👁️ Xem phiếu',
                                                          '👁️ 日報を見る',
                                                          '👁️ View report',
                                                        ),
                                                        style: const TextStyle(
                                                          fontSize: 10.6,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: NoriColors
                                                              .primary,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  if (sortedDates.isEmpty)
                                    for (final hTrip in _store
                                        .historyTripsForCurrentDriver
                                        .take(8))
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 7),
                                        child: InkWell(
                                          onTap: () {
                                            DailyReportHistoryViewerSheet.show(
                                              context,
                                              store: _store,
                                              defaultVehicleId: hTrip.vehicleId,
                                              defaultPlateNo: _store
                                                      .vehicleById(
                                                        hTrip.vehicleId,
                                                      )
                                                      ?.plate ??
                                                  hTrip.vehicleId,
                                              initialDateIso: hTrip.date,
                                            );
                                          },
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: NoriColors.phoneBg,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: NoriColors.border,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '${hTrip.date} · ${hTrip.bookingNo} · ${hTrip.passenger}',
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: NoriColors.text,
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  '${hTrip.effectiveKm.toStringAsFixed(1)} km',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w800,
                                                    color: NoriColors.tealDark,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        NoriDriverBottomNav(store: _store),
      ],
    );
  }
}
