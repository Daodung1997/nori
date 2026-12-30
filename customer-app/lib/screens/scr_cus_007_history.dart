import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/models.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';
import '../widgets/driver_id_avatar.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';
import '../widgets/trip_time_overtime_strip.dart';

class ScrCus007History extends StatefulWidget {
  const ScrCus007History({super.key});

  @override
  State<ScrCus007History> createState() => _ScrCus007HistoryState();
}

class _ScrCus007HistoryState extends State<ScrCus007History> {
  String? _selectedMonth;
  bool _managerCorpView = false; // Only available for R03 Corporate Manager

  List<String> _availableMonths(CustomerStore store) {
    final curYm = store.today.length >= 7
        ? store.today.substring(0, 7)
        : '2026-12';
    final set = <String>{curYm, '2026-12', '2026-11'};
    for (final b in store.bookings) {
      if (b.date.length >= 7 && store.isPersonalBooking(b)) {
        set.add(b.date.substring(0, 7));
      }
    }
    for (final m in store.mileageLogs) {
      if (m.date.length >= 7) {
        set.add(m.date.substring(0, 7));
      }
    }
    final list = set.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  static ({String label, NoriBadgeTone tone}) _bookingBadge(
    AppLang lang,
    Booking b,
  ) {
    final st = b.status.toLowerCase();
    final step = b.tripStep.toLowerCase();
    if (step == 'done' || st == 'completed') {
      return (
        label: bi(lang, 'Đã hoàn thành', '運行完了', 'Completed'),
        tone: NoriBadgeTone.ok,
      );
    }
    if (st == 'pending_corp') {
      return (
        label: bi(lang, 'Chờ quản lý duyệt', '承認待ち', 'Pending Approval'),
        tone: NoriBadgeTone.warn,
      );
    }
    if (st == 'cancelled') {
      return (
        label: bi(lang, '❌ Đã hủy', '❌ キャンセル済', '❌ Cancelled'),
        tone: NoriBadgeTone.danger,
      );
    }
    if (st == 'rejected') {
      return (
        label: bi(lang, 'Đã từ chối', '却下', 'Rejected'),
        tone: NoriBadgeTone.danger,
      );
    }
    if (st == 'draft' || st == 'unassigned') {
      return (
        label: bi(lang, 'Chờ điều phối', '配車待ち', 'Awaiting Dispatch'),
        tone: NoriBadgeTone.warn,
      );
    }
    return (
      label: bi(lang, 'Đã điều phối', '配車確定', 'Dispatched'),
      tone: NoriBadgeTone.info,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final isManagerR03 = store.currentUser.role == 'R03';
    final months = _availableMonths(store);
    final activeMonth = (_selectedMonth != null && months.contains(_selectedMonth))
        ? _selectedMonth!
        : months.first;

    final showCorpView = isManagerR03 && _managerCorpView;
    final personalTrips = store.personalBookingsForMonth(activeMonth);
    final servedPersonalTrips = personalTrips
        .where((b) => !const {
              'pending_corp',
              'draft',
              'unassigned',
              'rejected',
              'cancelled',
            }.contains(b.status.toLowerCase()))
        .toList();

    final logs = showCorpView
        ? store.corporateMileageLogsForMonth(activeMonth)
        : store.personalMileageLogsForMonth(activeMonth);

    var totalKm = 0.0;
    var totalOverKm = 0.0;
    var totalOverFee = 0;
    if (logs.isNotEmpty) {
      for (final m in logs) {
        totalKm += m.roundedKm;
        totalOverKm += m.overKm;
        totalOverFee += m.overFee;
      }
    } else if (!showCorpView) {
      for (final b in servedPersonalTrips) {
        totalKm += b.effectiveKm;
      }
    }

    String fmtNum(double v) =>
        v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

    return Column(
      children: [
        NoriAppHeader(
          title: bi(
            lang,
            '📏 Lịch sử Chuyến & Thống kê Km',
            '📏 マイ乗車履歴・走行距離統計',
            '📏 Personal Trips & Mileage Stats',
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
                // Strict Personal Scope Identity Banner (+ Optional R03 Corporate Toggle)
                Container(
                  key: const Key('box_cus_hist_scope_banner'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: NoriTheme.primaryLight,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: NoriTheme.primaryBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        showCorpView
                            ? '🏢 ${bi(lang, 'Chế độ Quản lý (R03): Đối soát Km Hợp đồng toàn công ty', '法人管理者（R03）: 会社全体の契約走行距離', 'Manager (R03): Company-Wide Contract Mileage')} (${store.currentUser.companyCode})'
                            : '👤 ${bi(lang, 'Thống kê cá nhân của riêng bạn:', 'あなた個人の利用実績:', 'Your Personal Usage Only:')} ${store.currentUser.name}',
                        style: const TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.primary,
                        ),
                      ),
                      if (isManagerR03) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 32,
                                child: OutlinedButton(
                                  key: const Key('btn_hist_scope_personal'),
                                  onPressed: () =>
                                      setState(() => _managerCorpView = false),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: !_managerCorpView
                                        ? NoriTheme.primary
                                        : Colors.white,
                                    foregroundColor: !_managerCorpView
                                        ? Colors.white
                                        : NoriTheme.primary,
                                    side: const BorderSide(
                                        color: NoriTheme.primary),
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 8),
                                  ),
                                  child: Text(
                                    bi(lang, '👤 Cá nhân tôi', '👤 マイ履歴',
                                        '👤 My Trips'),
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
                                height: 32,
                                child: OutlinedButton(
                                  key: const Key('btn_hist_scope_corp'),
                                  onPressed: () =>
                                      setState(() => _managerCorpView = true),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: _managerCorpView
                                        ? NoriTheme.primary
                                        : Colors.white,
                                    foregroundColor: _managerCorpView
                                        ? Colors.white
                                        : NoriTheme.primary,
                                    side: const BorderSide(
                                        color: NoriTheme.primary),
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 8),
                                  ),
                                  child: Text(
                                    bi(lang, '🏢 HĐ Công ty (R03)', '🏢 会社契約集計',
                                        '🏢 Company (R03)'),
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
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Billing Month Filter Row
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        bi(
                          lang,
                          'Tháng thống kê:',
                          '対象月:',
                          'Month:',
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
                        initialValue: activeMonth,
                        isDense: true,
                        isExpanded: true,
                        items: [
                          for (final ym in months)
                            DropdownMenuItem(
                              value: ym,
                              child: Text(
                                ym.replaceAll('-', ' / '),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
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

                // Monthly KPI Summary Gradient Card (Strictly Individual by Default!)
                Container(
                  key: const Key('crd_cus_hist_kpi'),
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
                        showCorpView
                            ? '${bi(lang, 'Tổng hợp Hợp đồng Công ty', '会社契約走行サマリ', 'Company Contract Summary')} ($activeMonth)'
                            : '${bi(lang, 'Tổng hợp Chuyến & Km của bạn', 'マイ乗車・走行サマリ', 'Your Personal Trip & Km Summary')} ($activeMonth)',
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
                                  key: const Key('lbl_cus_hist_total_km'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  showCorpView
                                      ? '(${logs.length} ${bi(lang, 'ngày đối soát HĐ', '契約運行日', 'contract days')})'
                                      : '(${servedPersonalTrips.length} ${bi(lang, 'chuyến đi của bạn', '件のマイ乗車', 'personal trips')}${logs.isNotEmpty ? ' · ${logs.length} ${bi(lang, 'ngày chốt xe riêng', '専属運行日', 'dedicated days')}' : ''})',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.88),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (logs.isNotEmpty) ...[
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
                                      'Excess Fee:',
                                    ),
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.90),
                                      fontSize: 11.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '+${NoriTheme.formatVnd(totalOverFee)} (+${fmtNum(totalOverKm)} km)',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      color: Color(0xFFFDE047),
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 1. Personal Individual Trips List (Always shown in Personal Mode)
                if (!showCorpView && personalTrips.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '🚘 ${bi(lang, 'Danh sách chuyến đi cá nhân của bạn', 'あなたの乗車履歴一覧', 'Your Personal Trips')} (${personalTrips.length})',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.text,
                      ),
                    ),
                  ),
                  for (final b in personalTrips)
                    Builder(
                      builder: (_) {
                        final veh = store.vehicleById(b.vehicleId);
                        final drv = store.driverById(b.driverId);
                        final bBadge = _bookingBadge(lang, b);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 9),
                          child: NoriCard(
                            key: Key('crd_personal_hist_trip_${b.id}'),
                            leftAccentColor: NoriTheme.primary,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '📅 ${b.date} · 🕒 ${b.start}–${b.end}',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    NoriBadge(
                                      label: bBadge.label,
                                      tone: bBadge.tone,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '📍 ${b.routeFor(lang)}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    if (drv != null) ...[
                                      DriverIdAvatar(
                                        avatarUrl: drv.avatarUrl,
                                        driverName: drv.name,
                                        width: 24,
                                        height: 32,
                                        borderRadius: 5,
                                        showZoomBadge: false,
                                        onTap: () => showDriverIdCardDialog(
                                          context: context,
                                          lang: lang,
                                          driverName: drv.name,
                                          driver: drv,
                                          vehicleLabel: veh != null
                                              ? '${veh.plate} · ${veh.model}'
                                              : '',
                                          onCallDriver: drv.phone.isNotEmpty
                                              ? () =>
                                                  launchPhoneDialer(drv.phone)
                                              : null,
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                    ],
                                    Expanded(
                                      child: Text(
                                        drv != null || veh != null
                                            ? '🚘 ${veh?.plate ?? '—'} · 👤 ${drv?.name ?? '—'}'
                                            : '#${b.bookingNo.isNotEmpty ? b.bookingNo : b.id}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: NoriTheme.textSub,
                                        ),
                                      ),
                                    ),
                                    if (b.effectiveKm > 0)
                                      Text(
                                        '${fmtNum(b.effectiveKm)} km',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: NoriTheme.primary,
                                        ),
                                      ),
                                  ],
                                ),
                                if (b.hasAnyActualTime || b.odoStartKm > 0) ...[
                                  const SizedBox(height: 6),
                                  TripTimeOvertimeStrip(
                                    lang: lang,
                                    booking: b,
                                    compact: true,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                ],

                // 2. Contract Daily Mileage Settlement Logs (Only for dedicated-car owner, R05, or R03 Corp Mode)
                if (logs.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: Text(
                      showCorpView
                          ? '📋 ${bi(lang, 'Nhật ký Km đối soát theo Hợp đồng công ty', '会社契約別 日次走行距離ログ', 'Company Contract Daily Mileage Logs')} (${logs.length})'
                          : '📋 ${bi(lang, 'Nhật ký chốt Km xe chuyên trách của bạn', '専属車両 日次走行距離ログ', 'Your Dedicated Car Daily Mileage Logs')} (${logs.length})',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.text,
                      ),
                    ),
                  ),
                  for (final m in logs)
                    Builder(
                      builder: (_) {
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
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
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
                                  '📡 ${bi(lang, 'Quãng đường phục vụ:', 'サービス走行距離:', 'Service Distance:')} ${fmtNum(m.roundedKm)} km · ${bi(lang, 'Định mức:', '上限:', 'Limit:')} ${m.limitKm} km',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: NoriTheme.textSub,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Divider(
                                    height: 1, color: Color(0xFFE2E8F0)),
                                const SizedBox(height: 7),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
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
                      },
                    ),
                ],

                if (personalTrips.isEmpty && logs.isEmpty)
                  NoriCard(
                    key: const Key('crd_cus_hist_empty'),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Text(
                          bi(
                            lang,
                            'Tháng $activeMonth tài khoản của bạn chưa phát sinh chuyến đi nào.',
                            '$activeMonth はあなたの乗車履歴がありません。',
                            'No personal trips recorded for your account in $activeMonth.',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: NoriTheme.textSub),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
