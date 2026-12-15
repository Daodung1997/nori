import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';

class ScrCus007History extends StatefulWidget {
  const ScrCus007History({super.key});

  @override
  State<ScrCus007History> createState() => _ScrCus007HistoryState();
}

class _ScrCus007HistoryState extends State<ScrCus007History> {
  String _selectedMonth = '2026-12';

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final myContractIds = store.contracts
        .where((c) => c.code.toUpperCase() == store.currentUser.companyCode.toUpperCase())
        .map((c) => c.id)
        .toSet();
    final logs = store.mileageLogs
        .where((m) =>
            m.date.startsWith(_selectedMonth) &&
            (store.currentUser.companyCode.isEmpty ||
                myContractIds.contains(m.cusId)))
        .toList();

    var totalKm = 0.0;
    var totalOverKm = 0.0;
    var totalOverFee = 0;
    for (final m in logs) {
      totalKm += m.roundedKm;
      totalOverKm += m.overKm;
      totalOverFee += m.overFee;
    }

    String fmtNum(double v) =>
        v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

    return Column(
      children: [
        NoriAppHeader(
          title: bi(
            lang,
            '📏 Lịch sử Chuyến & Km vượt định mức',
            '📏 乗車履歴・日次走行距離＆超過料金',
            '📏 Trip History & Excess Mileage',
          ),
          trailing: NoriHeaderActionBtn(
            label: bi(lang, '← Hôm nay', '← 戻る', '← Today'),
            onTap: () => store.navigate(CustomerScreenId.scrCus005),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Billing Month Filter Row
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        bi(
                          lang,
                          'Tháng đối soát:',
                          '対象月:',
                          'Billing Month:',
                        ),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 156,
                      child: DropdownButtonFormField<String>(
                        key: const Key('sel_hist_month'),
                        initialValue: _selectedMonth,
                        isDense: true,
                        isExpanded: true,
                        items: const [
                          DropdownMenuItem(
                            value: '2026-12',
                            child: Text(
                              '2026 / 12',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                          DropdownMenuItem(
                            value: '2026-11',
                            child: Text(
                              '2026 / 11',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedMonth = val);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Monthly KPI Summary Gradient Card
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                  decoration: BoxDecoration(
                    gradient: NoriTheme.summaryCardGradient,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: NoriTheme.cardShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${bi(lang, 'Tổng hợp quãng đường tháng', '月間走行距離・超過サマリ', 'Monthly Mileage Summary')} ($_selectedMonth)',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.90),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${fmtNum(totalKm)} km',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '(${logs.length} ${bi(lang, 'ngày chạy', '運行日', 'trip days')})',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.85),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  bi(
                                    lang,
                                    'Phụ phí vượt Km:',
                                    '超過料金合計:',
                                    'Total Excess Fee:',
                                  ),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.90),
                                    fontSize: 11.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '+${NoriTheme.formatVnd(totalOverFee)} (+${fmtNum(totalOverKm)} km)',
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    color: Color(0xFFFDE047),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Daily Trip & Mileage Log Cards
                if (logs.isEmpty)
                  NoriCard(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          store.msgText('MSG-COM-I01'),
                          style: const TextStyle(color: NoriTheme.textSub),
                        ),
                      ),
                    ),
                  )
                else
                  ...logs.map((m) {
                    final veh = store.vehicleById(m.vehicleId);
                    final drv = store.driverById(m.driverId);
                    final over = m.overKm;
                    final fee = m.overFee;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NoriCard(
                        leftAccentColor:
                            over > 0 ? NoriTheme.danger : NoriTheme.success,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '📅 ${m.date}',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                NoriBadge(
                                  label: over > 0
                                      ? '+${fmtNum(over)} km ${bi(lang, 'vượt định mức', '上限超過', 'over limit')}'
                                      : bi(
                                          lang,
                                          'Trong định mức',
                                          '上限以内',
                                          'Within limit',
                                        ),
                                  tone: over > 0
                                      ? NoriBadgeTone.danger
                                      : NoriBadgeTone.ok,
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '🚘 ${veh?.plate ?? m.vehicleId} · 👤 ${drv?.name ?? m.driverId}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '📡 ${bi(lang, 'GPS phục vụ (Đón → Trả):', 'GPSサービス距離（乗車→降車）:', 'Service GPS (Pickup → Drop-off):')} ${fmtNum(m.roundedKm)} km · ${bi(lang, 'Định mức:', '上限:', 'Limit:')} ${m.limitKm} km',
                              style: const TextStyle(
                                fontSize: 12,
                                color: NoriTheme.textSub,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Divider(height: 1, color: Color(0xFFE2E8F0)),
                            const SizedBox(height: 7),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${bi(lang, 'Đi hôm đó:', '当日走行:', 'Driven:')} ${fmtNum(m.roundedKm)} km',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  over > 0
                                      ? '+${NoriTheme.formatVnd(fee)}'
                                      : '0 ₫',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: over > 0
                                        ? NoriTheme.danger
                                        : NoriTheme.successDark,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
