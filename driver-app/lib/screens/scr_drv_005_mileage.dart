import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';
import '../widgets/driver_route_map_widget.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_005 — Driver Daily GPS Service Mileage Summary (View-Only per SPEC Sheet 47 & BR-KM-01)
class ScrDrv005Mileage extends StatelessWidget {
  const ScrDrv005Mileage({super.key, required this.store});

  final DriverStore store;

  DriverStore get _store => store;

  @override
  Widget build(BuildContext context) {
    final bk = _store.activeBooking;
    final veh = _store.vehicleById(bk.vehicleId);
    final sameDayLegs = _store.sameDayLegsForVehicle(bk.vehicleId);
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
                    // 1. Live Auto-Measured GPS Distance Card + "+ Chạy thêm 15 km" Button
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
                                        '📡 Quãng đường GPS tự động đo hôm nay',
                                        '📡 GPS自動計測 本日走行距離',
                                        '📡 GPS Auto-Tracked Distance Today',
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

                    // 1b. Live GPS Street Route Track Map
                    DriverRouteMapWidget(
                      lang: _store.lang,
                      booking: bk,
                      plate: veh?.plate ?? '',
                      mapHeight: 190,
                      showDirectionsButton: false,
                      onToast: _store.emitToast,
                    ),
                    const SizedBox(height: 12),
                    NoriAlertBanner(
                      key: const ValueKey('lbl_multi_leg_summary'),
                      tone: NoriAlertTone.info,
                      text: '',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '📋 ${_store.bi('Chi tiết chuyến GPS trong ngày (${sameDayLegs.length} chuyến):', '本日のGPS運行内訳（${sameDayLegs.length}便）:', "Today's GPS Trips (${sameDayLegs.length}):")}',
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
                                '• ${leg.start}–${leg.end}: ${leg.bookingNo} ${leg.passenger} — ${leg.kmToday.toStringAsFixed(0)} km',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF1E3A8A),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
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
                                          'Tổng Km GPS hôm nay:',
                                          '本日のGPS走行距離:',
                                          'Total GPS Km Today:',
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

                    // 4. Personal Mileage & Completed Trip History (Strictly Logged-In Driver Only)
                    NoriCard(
                      key: const ValueKey('crd_drv_mileage_history'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _store.bi(
                              '📜 Lịch sử chuyến chạy & Km của tôi',
                              '📜 マイ運行・GPS走行距離履歴',
                              '📜 My Trip & GPS Mileage History',
                            ),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (_store.driverMileageHistory.isEmpty &&
                              _store.historyTripsForCurrentDriver.isEmpty)
                            Text(
                              _store.bi(
                                'Chưa có dữ liệu lịch sử Km cho tài khoản của bạn.',
                                'あなたのアカウントの走行距離履歴はまだありません。',
                                'No mileage history recorded for your account yet.',
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                color: NoriColors.textSub,
                              ),
                            )
                          else ...[
                            for (final log
                                in _store.driverMileageHistory.take(8))
                              Container(
                                margin: const EdgeInsets.only(bottom: 7),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: NoriColors.phoneBg,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: NoriColors.border),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '📅 ${log.date} · 🚘 ${_store.vehicleById(log.vehicleId)?.plate ?? log.vehicleId}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: NoriColors.text,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${_store.bi('Định mức', '上限', 'Limit')}: ${log.limitKm} km/ngày',
                                            style: const TextStyle(
                                              fontSize: 11.2,
                                              color: NoriColors.textSub,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          '${log.gpsKm.toStringAsFixed(1)} km',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            color: NoriColors.tealDark,
                                          ),
                                        ),
                                        if (log.gpsKm > log.limitKm)
                                          Text(
                                            '+${(log.gpsKm - log.limitKm).toStringAsFixed(1)} km',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: NoriColors.danger,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            if (_store.driverMileageHistory.isEmpty)
                              for (final hTrip
                                  in _store.historyTripsForCurrentDriver
                                      .take(8))
                                Container(
                                  margin: const EdgeInsets.only(bottom: 7),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NoriColors.phoneBg,
                                    borderRadius: BorderRadius.circular(8),
                                    border:
                                        Border.all(color: NoriColors.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${hTrip.date} · ${hTrip.bookingNo} · ${hTrip.passenger}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: NoriColors.text,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${hTrip.kmToday.toStringAsFixed(1)} km',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: NoriColors.tealDark,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                          ],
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
