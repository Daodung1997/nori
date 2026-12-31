import 'dart:async';

import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../models/nori_models.dart';
import '../state/driver_store.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_008 — Dedicated 3rd Bottom Menu Tab (after Chuyến & Km):
/// Driver Shift Check-In (recording Employee, YYYY-MM-DD, HH:MM:SS, App GPS, Vehicle GPS) & History.
class ScrDrv008CheckIn extends StatefulWidget {
  const ScrDrv008CheckIn({super.key, required this.store});

  final DriverStore store;

  @override
  State<ScrDrv008CheckIn> createState() => _ScrDrv008CheckInState();
}

class _ScrDrv008CheckInState extends State<ScrDrv008CheckIn> {
  final TextEditingController _noteCtrl = TextEditingController();

  DriverStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    if (store.isLiveMode && store.apiClient.hasSessionCredentials) {
      unawaited(store.loadDriverCheckIns());
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitCheckIn({bool isUpdate = false}) async {
    final customNote = _noteCtrl.text.trim();
    final fallbackNote = isUpdate
        ? 'Cập nhật lại vị trí Check-in trên App Tài xế'
        : 'Check-in nhận ca trên App Tài xế';
    final rec = await store.performDailyCheckIn(
      note: customNote.isNotEmpty ? customNote : fallbackNote,
    );
    if (mounted && rec != null) {
      _noteCtrl.clear();
      FocusScope.of(context).unfocus();
    }
  }

  Widget _buildReceiptRow({
    required String icon,
    required String label,
    required String value,
    String? subValue,
    Color valueColor = const Color(0xFF064E3B),
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(icon, style: const TextStyle(fontSize: 14)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: NoriColors.textSub,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 12.8,
                    fontWeight: FontWeight.w800,
                    color: valueColor,
                  ),
                ),
                if (subValue != null && subValue.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    subValue,
                    style: const TextStyle(
                      fontSize: 11,
                      color: NoriColors.textSub,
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

  @override
  Widget build(BuildContext context) {
    final drv = store.currentDriver;
    final hasTripToday = store.hasTodayAssignedTrip;
    final cur = store.activeBooking;
    final vehId = hasTripToday && cur.vehicleId.isNotEmpty
        ? cur.vehicleId
        : (drv.todayVeh.isNotEmpty ? drv.todayVeh : drv.defaultVeh);
    final veh = store.vehicleById(vehId);
    final ci = store.todayCheckIn;
    final checkedIn = store.hasCheckedInToday && ci != null;
    final isSenior = store.seniorUiMode;
    final isXl = store.extraLargeUiMode;
    final history = store.checkInHistory;

    return Column(
      children: [
        NoriDriverHeader(
          store: store,
          subtitle: '${drv.name} (${drv.license})${veh != null ? ' · ${veh.plate}' : ''}',
          title: store.bi(
            '📍 Check-in Nhận ca',
            '📍 出勤チェックイン',
            '📍 Shift Check-In',
          ),
          showSettingsButton: true,
        ),

        // Driver & Vehicle Identity Strip
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: const BoxDecoration(
            color: NoriColors.tealLight,
            border: Border(bottom: BorderSide(color: NoriColors.tealBorder)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '🪪 ${drv.name} (${drv.id}) · ${drv.branch}',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: NoriColors.tealDark,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: NoriColors.tealBorder),
                ),
                child: Text(
                  veh != null
                      ? '🚘 ${veh.plate} (${veh.seats}c)'
                      : store.bi('🚘 Chưa gán xe', '🚘 車両未割当', '🚘 Unassigned'),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: NoriColors.tealDark,
                  ),
                ),
              ),
            ],
          ),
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
                    // 1. Primary Check-In Operation Card
                    if (!checkedIn)
                      Container(
                        key: const ValueKey('crd_drv_daily_checkin'),
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF1F2),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFFDA4AF),
                            width: 1.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x16E11D48),
                              blurRadius: 10,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE11D48),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    store.bi(
                                      '🚨 CHƯA CHECK-IN HÔM NAY',
                                      '🚨 本日未チェックイン',
                                      '🚨 NOT CHECKED IN TODAY',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                Text(
                                  '📅 ${NoriI18n.todayIso}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF881337),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              store.bi(
                                'Xác nhận nhận ca & điểm danh vị trí xe',
                                '乗務開始チェックイン・車両位置の記録',
                                'Confirm Shift Start & Vehicle GPS Check-In',
                              ),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF881337),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              store.bi(
                                'Khi bấm Check-in, hệ thống sẽ tự động ghi nhận Nhân viên (${drv.name}), Ngày tháng năm, Giờ phút giây chính xác, Vị trí GPS của App và Vị trí GPS của xe${veh != null ? ' (${veh.plate})' : ''} lên Lịch xếp xe Web Admin.',
                                'チェックインを押すと、社員名 (${drv.name})・年月日・時分秒・アプリのGPS位置・車両${veh != null ? ' (${veh.plate})' : ''}のGPS位置がWeb管理画面の配車表へ即座に同期されます。',
                                'Tapping Check-In records your employee profile (${drv.name}), date, exact HH:MM:SS, App GPS location, and Vehicle GPS location onto the Web Admin Dispatch schedule.',
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                height: 1.42,
                                color: Color(0xFF9F1239),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              key: const ValueKey('inp_drv_checkin_note'),
                              controller: _noteCtrl,
                              maxLines: 2,
                              minLines: 1,
                              decoration: InputDecoration(
                                fillColor: Colors.white,
                                hintText: store.bi(
                                  'Ghi chú nhận ca (tùy chọn: đã kiểm tra xe, sẵn sàng đón khách...)',
                                  '出勤メモ（任意：車両点検完了、出発準備OKなど）',
                                  'Optional shift note (vehicle inspected, ready for pickup...)',
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: isXl ? 64 : (isSenior ? 54 : 46),
                              child: ElevatedButton.icon(
                                key: const ValueKey('btn_drv_checkin_now'),
                                onPressed: store.isCheckingIn
                                    ? null
                                    : () => unawaited(_submitCheckIn()),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFE11D48),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                ),
                                icon: store.isCheckingIn
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.where_to_vote_rounded,
                                        size: 20,
                                      ),
                                label: Text(
                                  store.isCheckingIn
                                      ? store.bi(
                                          'Đang lấy GPS App & Xe...',
                                          'アプリ・車両のGPSを取得中...',
                                          'Capturing App & Vehicle GPS...',
                                        )
                                      : store.bi(
                                          '📍 CHECK-IN NHẬN CA NGAY',
                                          '📍 今すぐ出勤チェックイン',
                                          '📍 CHECK IN FOR SHIFT NOW',
                                        ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: isXl ? 16.5 : (isSenior ? 15 : 13.8),
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        key: const ValueKey('crd_drv_daily_checkin'),
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFF6EE7B7),
                            width: 1.4,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF059669),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    store.bi(
                                      '✅ ĐÃ CHECK-IN NHẬN CA',
                                      '✅ 本日出勤チェックイン済',
                                      '✅ SHIFT CHECKED IN',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                Text(
                                  ci.id,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF047857),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: const Color(0xFFA7F3D0),
                                ),
                              ),
                              child: Column(
                                children: [
                                  _buildReceiptRow(
                                    icon: '👤',
                                    label: store.bi(
                                      'Nhân viên đã Check-in',
                                      'チェックイン社員',
                                      'Checked-In Employee',
                                    ),
                                    value: '${ci.driverName} (${ci.driverId})',
                                    subValue: ci.driverPhone.isNotEmpty
                                        ? '📞 ${ci.driverPhone} · ${ci.branch}'
                                        : ci.branch,
                                  ),
                                  const Divider(height: 8),
                                  _buildReceiptRow(
                                    icon: '📅',
                                    label: store.bi(
                                      'Ngày tháng năm & Giờ phút giây Check-in',
                                      'チェックイン年月日・時分秒',
                                      'Check-In Date & Exact Time',
                                    ),
                                    value:
                                        '${ci.checkinDate}  ·  ⏰ ${ci.checkinTime}',
                                  ),
                                  const Divider(height: 8),
                                  _buildReceiptRow(
                                    icon: '📱',
                                    label: store.bi(
                                      'Vị trí của App đã Check-in',
                                      'チェックイン時のアプリ位置',
                                      'App GPS Location at Check-In',
                                    ),
                                    value: ci.appAddress,
                                    subValue:
                                        'GPS: ${ci.appLat.toStringAsFixed(5)}, ${ci.appLng.toStringAsFixed(5)}',
                                  ),
                                  const Divider(height: 8),
                                  _buildReceiptRow(
                                    icon: '🚘',
                                    label: store.bi(
                                      'Vị trí của Xe khi Check-in',
                                      'チェックイン時の車両位置',
                                      'Vehicle GPS Location at Check-In',
                                    ),
                                    value:
                                        '${ci.plateNo} · ${ci.vehicleAddress}',
                                    subValue:
                                        'GPS: ${ci.vehicleLat.toStringAsFixed(5)}, ${ci.vehicleLng.toStringAsFixed(5)} (${store.bi('cách App', 'アプリとの距離', 'distance')} ${ci.distanceAppToVehicleM}m)',
                                  ),
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: ci.distanceAppToVehicleM <= 300
                                            ? const Color(0xFFECFDF5)
                                            : (ci.distanceAppToVehicleM <= 500
                                                ? const Color(0xFFFFFBEB)
                                                : const Color(0xFFFFF1F2)),
                                        borderRadius: BorderRadius.circular(7),
                                        border: Border.all(
                                          color: ci.distanceAppToVehicleM <= 300
                                              ? const Color(0xFF6EE7B7)
                                              : (ci.distanceAppToVehicleM <= 500
                                                  ? const Color(0xFFFCD34D)
                                                  : const Color(0xFFFECDD3)),
                                        ),
                                      ),
                                      child: Text(
                                        ci.distanceAppToVehicleM <= 300
                                            ? store.bi(
                                                '✅ Xác thực đứng cạnh xe (${ci.distanceAppToVehicleM}m)',
                                                '✅ 車両付近で確認済 (${ci.distanceAppToVehicleM}m)',
                                                '✅ Verified near vehicle (${ci.distanceAppToVehicleM}m)',
                                              )
                                            : (ci.distanceAppToVehicleM <= 500
                                                ? store.bi(
                                                    '🟡 Trong khu vực bãi xe (${ci.distanceAppToVehicleM}m)',
                                                    '🟡 車庫エリア内 (${ci.distanceAppToVehicleM}m)',
                                                    '🟡 Within depot area (${ci.distanceAppToVehicleM}m)',
                                                  )
                                                : store.bi(
                                                    '⚠️ App đang cách xa xe ${ci.distanceAppToVehicleM >= 1000 ? '${(ci.distanceAppToVehicleM / 1000).toStringAsFixed(1)} km' : '${ci.distanceAppToVehicleM}m'}',
                                                    '⚠️ 車両から ${ci.distanceAppToVehicleM >= 1000 ? '${(ci.distanceAppToVehicleM / 1000).toStringAsFixed(1)} km' : '${ci.distanceAppToVehicleM}m'} 離れています',
                                                    '⚠️ App is ${ci.distanceAppToVehicleM >= 1000 ? '${(ci.distanceAppToVehicleM / 1000).toStringAsFixed(1)} km' : '${ci.distanceAppToVehicleM}m'} from vehicle',
                                                  )),
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: ci.distanceAppToVehicleM <= 300
                                              ? const Color(0xFF065F46)
                                              : (ci.distanceAppToVehicleM <= 500
                                                  ? const Color(0xFF92400E)
                                                  : const Color(0xFFBE123C)),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 11),
                            SizedBox(
                              height: isXl ? 54 : (isSenior ? 46 : 38),
                              child: OutlinedButton.icon(
                                key: const ValueKey('btn_drv_recheckin'),
                                onPressed: store.isCheckingIn
                                    ? null
                                    : () => unawaited(
                                          _submitCheckIn(isUpdate: true),
                                        ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF065F46),
                                  backgroundColor: Colors.white,
                                  side: const BorderSide(
                                    color: Color(0xFF34D399),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.my_location_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  store.bi(
                                    '🔄 Cập nhật Check-in vị trí mới',
                                    '🔄 現在地で再チェックイン',
                                    '🔄 Update Check-In Location',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    const SizedBox(height: 14),

                    // 2. Saved Check-In Audit History List
                    NoriCard(
                      key: const ValueKey('crd_drv_checkin_history'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.history_rounded,
                                size: 18,
                                color: NoriColors.tealDark,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  store.bi(
                                    'Lịch sử Check-in đã lưu (${history.length})',
                                    '保存済みチェックイン履歴 (${history.length})',
                                    'Saved Check-In History (${history.length})',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 13.8,
                                    fontWeight: FontWeight.w800,
                                    color: NoriColors.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (history.isEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 18,
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: NoriColors.phoneBg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: NoriColors.divider),
                              ),
                              child: Text(
                                store.bi(
                                  'Chưa có bản ghi Check-in nào. Khi bạn bấm Check-in, toàn bộ lịch sử ngày giờ và vị trí GPS sẽ được lưu lại tại đây và đồng bộ lên Web Admin.',
                                  'チェックイン履歴はまだありません。チェックインを実行すると日時・GPS履歴がここに保存されます。',
                                  'No check-in records yet. Once you check in, timestamps and GPS coordinates are saved here and synced to Web Admin.',
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: NoriColors.textSub,
                                ),
                              ),
                            )
                          else
                            ...history.map(
                              (DriverCheckInRecord item) => Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: NoriColors.phoneBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: NoriColors.border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '📅 ${item.checkinDate}  ·  ⏰ ${item.checkinTime}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: NoriColors.tealDark,
                                            ),
                                          ),
                                        ),
                                        NoriBadge(
                                          label: '🚘 ${item.plateNo}',
                                          tone: NoriBadgeTone.teal,
                                          fontSize: 10.5,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      '👤 ${item.driverName} (${item.driverId})',
                                      style: const TextStyle(
                                        fontSize: 11.8,
                                        fontWeight: FontWeight.w700,
                                        color: NoriColors.text,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '📱 App: ${item.appAddress}',
                                      style: const TextStyle(
                                        fontSize: 11.2,
                                        color: NoriColors.textSub,
                                      ),
                                    ),
                                    Text(
                                      '🚘 Xe: ${item.vehicleAddress}',
                                      style: const TextStyle(
                                        fontSize: 11.2,
                                        color: NoriColors.textSub,
                                      ),
                                    ),
                                    if (item.note.isNotEmpty) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        '📝 ${item.note}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontStyle: FontStyle.italic,
                                          color: NoriColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ],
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
          ),
        ),

        NoriDriverBottomNav(store: store),
      ],
    );
  }
}
