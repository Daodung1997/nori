import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';
import 'daily_working_report_sheet.dart';

class ReadOnlyLegView {
  const ReadOnlyLegView({
    required this.seq,
    required this.fromPlace,
    required this.toPlace,
    required this.startTime,
    required this.endTime,
    required this.odoStartKm,
    required this.odoEndKm,
    required this.distanceKm,
    required this.parkingFeeVnd,
    required this.acvFeeVnd,
    required this.vetcFeeVnd,
  });

  final int seq;
  final String fromPlace;
  final String toPlace;
  final String startTime;
  final String endTime;
  final int odoStartKm;
  final int odoEndKm;
  final int distanceKm;
  final int parkingFeeVnd;
  final int acvFeeVnd;
  final int vetcFeeVnd;

  bool get hasAnyFee =>
      parkingFeeVnd > 0 || acvFeeVnd > 0 || vetcFeeVnd > 0;
}

class DailyReportHistoryBody extends StatelessWidget {
  const DailyReportHistoryBody({
    super.key,
    required this.store,
    required this.selectedDateIso,
    required this.plate,
    required this.isDieselVehicle,
    required this.loadingDetail,
    required this.statusStr,
    required this.odoStart,
    required this.odoEnd,
    required this.distKm,
    required this.workStart,
    required this.workEnd,
    required this.legCount,
    required this.gasL,
    required this.dieL,
    required this.refuelOdo,
    required this.refuelStation,
    required this.parkingVnd,
    required this.acvVnd,
    required this.vetcVnd,
    required this.legs,
    required this.checklistMap,
    required this.passedCount,
    required this.passengerName,
    required this.noteStr,
  });

  final DriverStore store;
  final String selectedDateIso;
  final String plate;
  final bool isDieselVehicle;
  final bool loadingDetail;
  final String statusStr;
  final int odoStart;
  final int odoEnd;
  final int distKm;
  final String workStart;
  final String workEnd;
  final int legCount;
  final double gasL;
  final double dieL;
  final int refuelOdo;
  final String refuelStation;
  final int parkingVnd;
  final int acvVnd;
  final int vetcVnd;
  final List<ReadOnlyLegView> legs;
  final Map<String, bool> checklistMap;
  final int passedCount;
  final String passengerName;
  final String noteStr;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (loadingDetail)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: LinearProgressIndicator(minHeight: 2.5),
            ),

          // 1. Summary Overview Box (ODO + Time + Fuel + Status)
          Container(
            key: const ValueKey('box_drv_history_summary_card'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: NoriColors.tealBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '📅 $selectedDateIso · 🚘 $plate',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: NoriColors.tealDark,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NoriColors.tealBorder),
                      ),
                      child: Text(
                        statusStr == 'APPROVED'
                            ? store.bi('✅ Đã chốt', '✅ 承認済', '✅ Approved')
                            : store.bi('📤 Đã gửi', '📤 提出済', '📤 Submitted'),
                        style: const TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.tealDark,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildKpiTile(
                      label: store.bi(
                        '📟 Tổng chiều dài (Σ KM cuối − KM đầu)',
                        '📟 総運行距離（Σ降車ODO−乗車ODO）',
                        '📟 Total Length (Σ End − Start ODO)',
                      ),
                      value: odoStart > 0 && odoEnd > 0
                          ? '$distKm km (ODO $odoStart → $odoEnd)'
                          : '$distKm km',
                    ),
                    _buildKpiTile(
                      label: store.bi(
                        '🕒 Khung giờ & Số chuyến',
                        '🕒 稼働時間・運行便数',
                        '🕒 Hours & Trips',
                      ),
                      value:
                          '$workStart – $workEnd${legCount > 0 ? ' · $legCount chuyến' : ''}',
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7.5,
                  ),
                  decoration: BoxDecoration(
                    color: dieL > 0 ? const Color(0xFFFFFBEB) : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: dieL > 0
                          ? const Color(0xFFFCD34D)
                          : NoriColors.border,
                    ),
                  ),
                  child: Text(
                    dieL > 0
                        ? '🛢️ Đã đổ Dầu DO (Diesel): ${dieL.toStringAsFixed(1)} L${refuelOdo > 0 ? ' · ODO $refuelOdo km' : ''}${refuelStation.isNotEmpty ? ' · $refuelStation' : ''}'
                        : gasL > 0
                            ? '⛽ Đã đổ Xăng (RON 95): ${gasL.toStringAsFixed(1)} L${refuelOdo > 0 ? ' · ODO $refuelOdo km' : ''}${refuelStation.isNotEmpty ? ' · $refuelStation' : ''}'
                            : (isDieselVehicle
                                ? '🛢️ Nhiên liệu (Xe máy Dầu DO): Không đổ nhiên liệu trong ngày'
                                : '⛽ Nhiên liệu (Xe máy Xăng): Không đổ nhiên liệu trong ngày'),
                    style: TextStyle(
                      fontSize: 11.6,
                      fontWeight: FontWeight.w800,
                      color:
                          dieL > 0 ? const Color(0xFF92400E) : NoriColors.text,
                    ),
                  ),
                ),
                if (parkingVnd > 0 || acvVnd > 0 || vetcVnd > 0) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: NoriColors.border),
                    ),
                    child: Text(
                      '💳 Tổng phí ngày: Đỗ xe/Cầu phà ${NoriI18n.formatVnd(parkingVnd, lang: store.lang)} · ACV ${NoriI18n.formatVnd(acvVnd, lang: store.lang)} · VETC ${NoriI18n.formatVnd(vetcVnd, lang: store.lang)}',
                      style: const TextStyle(
                        fontSize: 11.3,
                        fontWeight: FontWeight.w700,
                        color: NoriColors.text,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 2. Trip Legs Display-Only Cards
          Text(
            store.bi(
              '🛣️ 1. Chi tiết Chuyến đi & Công-tơ-mét (${legs.length} chuyến)',
              '🛣️ 1. 区間別運行・ODO記録（${legs.length}便）',
              '🛣️ 1. Recorded Trips & Odometer (${legs.length} trips)',
            ),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: NoriColors.text,
            ),
          ),
          const SizedBox(height: 7),
          if (legs.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: NoriColors.phoneBg,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: NoriColors.border),
              ),
              child: Text(
                store.bi(
                  'Ngày này ghi nhận tổng cự ly $distKm km (không có tách chặng chi tiết).',
                  'この日は総走行距離 $distKm km のみ記録されています。',
                  'Total distance $distKm km recorded on this date.',
                ),
                style: const TextStyle(
                  fontSize: 11.8,
                  color: NoriColors.textSub,
                ),
              ),
            )
          else
            for (final leg in legs)
              Container(
                key: ValueKey('card_drv_history_leg_${leg.seq}'),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: NoriColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFCCFBF1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '#${leg.seq}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: NoriColors.tealDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '🕒 ${leg.startTime} → ${leg.endTime}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '+${leg.distanceKm} km',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      '🟢 Đón: ${leg.fromPlace}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: NoriColors.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '🏁 Kết thúc: ${leg.toPlace}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: NoriColors.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5.5,
                      ),
                      decoration: BoxDecoration(
                        color: NoriColors.phoneBg,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        leg.odoStartKm > 0 && leg.odoEndKm >= leg.odoStartKm && leg.odoEndKm > 0
                            ? '📟 ODO lúc đón: ${leg.odoStartKm}  →  ODO trả khách: ${leg.odoEndKm}  (= ${leg.odoEndKm - leg.odoStartKm} km)'
                            : '📟 Quãng đường chuyến: ${leg.distanceKm} km',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.tealDark,
                        ),
                      ),
                    ),
                    if (leg.hasAnyFee) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Divider(height: 1, color: NoriColors.border),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (leg.parkingFeeVnd > 0)
                            _buildFeeChip(
                              '🅿️ Đỗ xe/Cầu phà: ${NoriI18n.formatVnd(leg.parkingFeeVnd, lang: store.lang)}',
                            ),
                          if (leg.acvFeeVnd > 0)
                            _buildFeeChip(
                              '✈️ Vé ACV: ${NoriI18n.formatVnd(leg.acvFeeVnd, lang: store.lang)}',
                            ),
                          if (leg.vetcFeeVnd > 0)
                            _buildFeeChip(
                              '🛣️ VETC (ex-VAT): ${NoriI18n.formatVnd(leg.vetcFeeVnd, lang: store.lang)}',
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

          const SizedBox(height: 8),

          // 3. 16-Item Vehicle Inspection Read-Only Summary Grid
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: NoriColors.phoneBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: NoriColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  store.bi(
                    '🔧 2. Kiểm tra kỹ thuật xe hàng ngày ($passedCount/16 hạng mục Đạt)',
                    '🔧 2. 日常点検結果（$passedCount/16 項目合格）',
                    '🔧 2. Daily Vehicle Inspection ($passedCount/16 Passed)',
                  ),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                    color: NoriColors.text,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final item
                        in DailyWorkingReportSheet.checklist16Items)
                      Builder(
                        builder: (_) {
                          final ok = checklistMap[item.key] != false;
                          final label = store.bi(item.vi, item.ja, item.en);
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  ok ? Colors.white : const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: ok
                                    ? NoriColors.border
                                    : const Color(0xFFFECACA),
                              ),
                            ),
                            child: Text(
                              '${ok ? '✓' : '⚠'} $label',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: ok
                                    ? NoriColors.tealDark
                                    : NoriColors.danger,
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
                if (passengerName.isNotEmpty || noteStr.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: NoriColors.border),
                  const SizedBox(height: 6),
                  if (passengerName.isNotEmpty)
                    Text(
                      '✍️ ${store.bi('Khách hàng xác nhận', '乗客確認署名', 'Passenger Sign-off')}: $passengerName',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: NoriColors.text,
                      ),
                    ),
                  if (noteStr.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '📝 ${store.bi('Ghi chú', '備考', 'Note')}: $noteStr',
                        style: const TextStyle(
                          fontSize: 11.3,
                          color: NoriColors.textSub,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiTile({required String label, required String value}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: NoriColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.6,
              fontWeight: FontWeight.w700,
              color: NoriColors.textSub,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: NoriColors.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeeChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: Color(0xFF92400E),
        ),
      ),
    );
  }
}
