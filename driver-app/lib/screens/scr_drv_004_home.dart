import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/nori_driver_theme.dart';
import '../models/nori_models.dart';
import '../state/driver_store.dart';
import '../widgets/driver_route_map_widget.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_004 — Driver Home: Personal Identity Strip, Active Trip 3-Step Progress,
/// Payment Instructions, Google Maps, Customer Notes, and Personal Schedule & History Tabs.
class ScrDrv004Home extends StatefulWidget {
  const ScrDrv004Home({super.key, required this.store});

  final DriverStore store;

  @override
  State<ScrDrv004Home> createState() => _ScrDrv004HomeState();
}

class _ScrDrv004HomeState extends State<ScrDrv004Home> {
  String _scheduleTab = 'today'; // 'today' | 'upcoming' | 'history'

  DriverStore get store => widget.store;

  NoriBadge _buildTripStepBadge(TripStep step) {
    final label = step.badgeLabel(store.lang);
    return switch (step) {
      TripStep.done => NoriBadge(label: label, tone: NoriBadgeTone.ok),
      TripStep.onboard => NoriBadge(label: label, tone: NoriBadgeTone.info),
      TripStep.pickup => NoriBadge(label: label, tone: NoriBadgeTone.warn),
      TripStep.waiting => NoriBadge(label: label, tone: NoriBadgeTone.neutral),
    };
  }

  void _openWalkInCallDialog(BuildContext context, Booking cur) {
    final phone = cur.guestPhone.isNotEmpty ? cur.guestPhone : '—';
    showDialog<void>(
      context: context,
      builder: (dlgCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: Text(
            '📞 ${store.bi('Liên hệ khách vãng lai', 'ビジター顧客へ電話連絡', 'Call Walk-in Passenger')}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '👤 ${cur.passenger}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              SelectableText(
                'tel:$phone',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: NoriColors.primary,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: phone));
                if (dlgCtx.mounted) Navigator.of(dlgCtx).pop();
                store.emitToast(
                  store.bi(
                    '📋 Đã sao chép số điện thoại $phone.',
                    '📋 電話番号 $phone をコピーしました。',
                    '📋 Copied phone number $phone.',
                  ),
                );
              },
              child: Text(store.bi('Sao chép SĐT', '番号コピー', 'Copy Phone')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              style: FilledButton.styleFrom(backgroundColor: NoriColors.teal),
              child: Text(store.bi('Đóng', '閉じる', 'Close')),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final drv = store.currentDriver;
    final cur = store.activeBooking;
    final todayOnly = store.todayOnlyTripsForCurrentDriver;
    final todayFallback = store.todayTripsForCurrentDriver;
    final todayTabTrips = todayOnly.isNotEmpty ? todayOnly : todayFallback;
    final upcomingTrips = store.upcomingTripsForCurrentDriver;
    final historyTrips = store.historyTripsForCurrentDriver;
    final visibleScheduleTrips = switch (_scheduleTab) {
      'upcoming' => upcomingTrips,
      'history' => historyTrips,
      _ => todayTabTrips,
    };
    final vehId = cur.vehicleId.isNotEmpty
        ? cur.vehicleId
        : (drv.todayVeh.isNotEmpty ? drv.todayVeh : drv.defaultVeh);
    final veh = store.vehicleById(vehId);
    final contract = store.contractById(cur.cusId);
    final sameVehLegs = store.sameDayLegsForVehicle(cur.vehicleId);
    final headerTitle =
        '${drv.name} (${drv.license})${veh != null ? ' · ${veh.plate}' : ''}';

    final rawContractNotes = contract?.specialNotes(store.lang).trim() ?? '';
    final notesText = rawContractNotes.isNotEmpty
        ? rawContractNotes
        : (cur.isWalkIn
            ? store.bi(
                '1. Khách vãng lai không cài App — liên hệ trực tiếp qua SĐT ${cur.guestPhone}.\n2. Xác nhận đúng tên đoàn & kiểm tra chỉ thị thu tiền trước khi trả khách.',
                '1. アプリ未登録のビジター顧客のため、電話番号 ${cur.guestPhone} へ直接ご連絡ください。\n2. 降車前に精算区分を必ずご確認ください。',
                '1. Walk-in guest (no app) — contact directly via phone ${cur.guestPhone}.\n2. Verify passenger name & payment collection instructions before drop-off.',
              )
            : '');

    return Column(
      children: [
        NoriDriverHeader(
          store: store,
          subtitle: store.bi(
            'NORI · App Tài xế',
            'NORI · 運転手アプリ',
            'NORI · Driver App',
          ),
          title: headerTitle,
          showSettingsButton: true,
        ),

        // Personal Logged-In Driver Identity & Assigned Vehicle Strip (Strictly Own Account Only)
        Container(
          key: const ValueKey('bar_drv_identity'),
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
                '🪪 ${drv.name} (${drv.id}) · ${store.bi('Hạng', '免許', 'Class')} ${drv.license} · ${drv.branch}',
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
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Active Customer & Trip Card
                    NoriCard(
                      key: const ValueKey('crd_active_customer'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              NoriBadge(
                                label:
                                    '⏰ ${cur.start} – ${cur.end} · ${cur.bookingNo}',
                                tone: NoriBadgeTone.teal,
                              ),
                              if (sameVehLegs.length > 1)
                                NoriBadge(
                                  label:
                                      '+ ${sameVehLegs.length} ${store.bi('chuyến trong ngày', '便（本日）', 'trips today')}',
                                  tone: NoriBadgeTone.info,
                                ),
                              _buildTripStepBadge(cur.tripStep),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '👤 ${cur.passenger}',
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                          const SizedBox(height: 3),
                          if (cur.isWalkIn)
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 4,
                              children: [
                                InkWell(
                                  key: const ValueKey('lnk_walkin_phone'),
                                  onTap: () =>
                                      _openWalkInCallDialog(context, cur),
                                  child: Text(
                                    '📞 ${cur.guestPhone}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: NoriColors.primary,
                                      fontWeight: FontWeight.w800,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                                Text(
                                  '· ${store.bi('Khách vãng lai (Không dùng App)', 'ビジター顧客（アプリ未登録）', 'Walk-in Guest (No App)')}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: NoriColors.textMuted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            )
                          else
                            Text(
                              '🏢 ${contract?.name ?? ''} · ${cur.dept(store.lang)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: NoriColors.textMuted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          const SizedBox(height: 8),
                          const Divider(color: NoriColors.divider, height: 1),
                          const SizedBox(height: 8),
                          RichText(
                            text: TextSpan(
                              style: const TextStyle(
                                fontSize: 13,
                                color: NoriColors.text,
                                height: 1.4,
                              ),
                              children: [
                                TextSpan(
                                  text:
                                      '📍 ${store.bi('Lộ trình:', '運行ルート:', 'Route:')} ',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                TextSpan(text: cur.route(store.lang)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 11),

                    // 2. 3-Step Sequential Trip Progress Confirmation Bar
                    NoriCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 9, 12, 5),
                            child: Text(
                              store.bi(
                                '🚦 Xác nhận tiến trình chuyến đang chọn',
                                '🚦 選択中便の運行ステータス確認',
                                '🚦 Confirm Active Trip Progress',
                              ),
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: NoriColors.textMuted,
                              ),
                            ),
                          ),
                          const Divider(color: NoriColors.border, height: 1),
                          Row(
                            key: const ValueKey('stp_drv_trip_status'),
                            children: [
                              _TripProgressStepButton(
                                step: TripStep.pickup,
                                currentStep: cur.tripStep,
                                label: store.bi(
                                  '1. Đang đón',
                                  '1. 迎車中',
                                  '1. En Route',
                                ),
                                onTap: () => store.advanceTripStep(
                                  cur.id,
                                  TripStep.pickup,
                                ),
                              ),
                              _TripProgressStepButton(
                                step: TripStep.onboard,
                                currentStep: cur.tripStep,
                                label: store.bi(
                                  '2. Khách trên xe',
                                  '2. 乗車中',
                                  '2. On Board',
                                ),
                                onTap: () => store.advanceTripStep(
                                  cur.id,
                                  TripStep.onboard,
                                ),
                              ),
                              _TripProgressStepButton(
                                step: TripStep.done,
                                currentStep: cur.tripStep,
                                label: store.bi(
                                  '3. Hoàn thành',
                                  '3. 運行完了',
                                  '3. Completed',
                                ),
                                onTap: () => store.advanceTripStep(
                                  cur.id,
                                  TripStep.done,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 11),

                    // 3. Payment Instruction Box (#EFF6FF, border #93C5FD)
                    NoriCard(
                      key: const ValueKey('box_flight_payment'),
                      backgroundColor: NoriColors.primaryLight,
                      borderColor: NoriColors.primaryBorder,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            store.bi(
                              'Thanh toán:',
                              '精算区分:',
                              'Payment:',
                            ),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: NoriColors.text,
                            ),
                          ),
                          NoriBadge(
                            label:
                                '${cur.isCashPayment ? '💰 ' : '✅ '}${cur.paymentNote(store.lang)}',
                            tone: cur.isCashPayment
                                ? NoriBadgeTone.danger
                                : NoriBadgeTone.ok,
                            fontSize: 12,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 11),

                    // 4. Interactive Real Street Map & Turn-by-Turn GPS Route Card
                    DriverRouteMapWidget(
                      lang: store.lang,
                      booking: cur,
                      plate: veh?.plate ?? '',
                      mapHeight: 224,
                      showDirectionsButton: true,
                      onToast: store.emitToast,
                    ),
                    const SizedBox(height: 11),

                    // 5. Amber Customer Special Notes Box (#FFFBEB, 2px border #F59E0B)
                    Container(
                      key: const ValueKey('box_customer_notes'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: NoriColors.amberNoteBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: NoriColors.amberNoteBorder,
                          width: 2,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '📌 ${store.bi('Lưu ý phục vụ khách hàng', 'お客様対応メモ', 'Passenger Service Notes')}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.warningDark,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            notesText.isNotEmpty
                                ? notesText
                                : store.bi(
                                    'Không có lưu ý đặc biệt.',
                                    '特記事項なし',
                                    'No special notes.',
                                  ),
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.52,
                              color: NoriColors.warningText,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 11),

                    // 6. Quick Action Buttons (Chat & Mileage)
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: FilledButton(
                              key: const ValueKey('btn_drv_open_chat'),
                              onPressed: () {
                                if (cur.isWalkIn) {
                                  store.navigateTo(
                                    'SCR_DRV_006',
                                    chatRoomId: 'ROOM-DRV-ADMIN',
                                  );
                                } else {
                                  store.navigateTo(
                                    'SCR_DRV_006',
                                    bookingId: cur.id,
                                  );
                                }
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: NoriColors.primary,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                cur.isWalkIn
                                    ? store.bi(
                                        '💬 Nhắn Điều hành',
                                        '💬 配車デスク連絡',
                                        '💬 Message Dispatch',
                                      )
                                    : store.bi(
                                        '💬 Chat với Khách',
                                        '💬 顧客チャット',
                                        '💬 Chat with Passenger',
                                      ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: FilledButton(
                              key: const ValueKey('btn_drv_start_trip'),
                              onPressed: () => store.navigateTo(
                                'SCR_DRV_005',
                                bookingId: cur.id,
                              ),
                              style: FilledButton.styleFrom(
                                backgroundColor: NoriColors.teal,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                store.bi(
                                  '🛣️ Chuyến & Đo Km',
                                  '🛣️ 運行・距離記録',
                                  '🛣️ Trip & Mileage',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // 7. Personal Dispatch Schedule & Trip History (Strictly Logged-In Driver Only)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            store.bi(
                              '📋 Lịch điều phối & Lịch sử của tôi',
                              '📋 マイ配車予定・運行履歴',
                              '📋 My Dispatch Schedule & History',
                            ),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.textSecondary,
                            ),
                          ),
                        ),
                        if (todayTabTrips.length > 1 && _scheduleTab == 'today')
                          NoriBadge(
                            label:
                                '+ ${todayTabTrips.length} ${store.bi('chặng nối chuyến', '連続運行便', 'multi-leg trips')}',
                            tone: NoriBadgeTone.teal,
                            fontSize: 10.5,
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: NoriColors.phoneBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NoriColors.border),
                      ),
                      child: Row(
                        children: [
                          for (final tab in [
                            (
                              'today',
                              '${store.bi('Hôm nay', '本日', 'Today')} (${todayTabTrips.length})',
                            ),
                            (
                              'upcoming',
                              '${store.bi('Sắp tới', '今後の予定', 'Upcoming')} (${upcomingTrips.length})',
                            ),
                            (
                              'history',
                              '${store.bi('Lịch sử', '運行履歴', 'History')} (${historyTrips.length})',
                            ),
                          ])
                            Expanded(
                              child: InkWell(
                                key: ValueKey('tab_drv_sched_${tab.$1}'),
                                onTap: () {
                                  setState(() => _scheduleTab = tab.$1);
                                  store.syncScreenFromRemote(
                                    screenId: 'SCR_DRV_004',
                                  );
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 7,
                                    horizontal: 4,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _scheduleTab == tab.$1
                                        ? NoriColors.teal
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    tab.$2,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: _scheduleTab == tab.$1
                                          ? Colors.white
                                          : NoriColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),

                    if (visibleScheduleTrips.isEmpty)
                      NoriCard(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          _scheduleTab == 'upcoming'
                              ? store.bi(
                                  'Chưa có lịch điều phối sắp tới cho tài khoản của bạn.',
                                  '今後の割当予定はありません。',
                                  'No upcoming dispatch schedule assigned to your account.',
                                )
                              : _scheduleTab == 'history'
                                  ? store.bi(
                                      'Chưa có lịch sử chuyến chạy hoàn thành.',
                                      '完了済みの運行履歴はありません。',
                                      'No completed trip history yet.',
                                    )
                                  : store.bi(
                                      'Hôm nay chưa có chuyến điều phối được gán cho bạn.',
                                      '本日の配車割当はありません。',
                                      'No trips dispatched to you today.',
                                    ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: NoriColors.textSub,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      )
                    else
                      Column(
                        key: const ValueKey('lst_drv_today_trips'),
                        children: List.generate(visibleScheduleTrips.length, (idx) {
                          final b = visibleScheduleTrips[idx];
                          final isSelected = b.id == cur.id;
                          final legPrefix =
                              (_scheduleTab == 'today' && idx > 0) ? '+ ' : '';
                          final bVeh = store.vehicleById(b.vehicleId);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: NoriCard(
                              key: ValueKey('trip_item_${b.id}'),
                              onTap: () => store.selectBooking(b.id),
                              backgroundColor: isSelected
                                  ? NoriColors.tealLight
                                  : NoriColors.surface,
                              borderColor: isSelected
                                  ? NoriColors.teal
                                  : NoriColors.border,
                              borderWidth: isSelected ? 1.6 : 1.0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '$legPrefix${b.bookingNo} · ${b.date} (${b.start}–${b.end}) · ${b.passenger}',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            color: NoriColors.text,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Wrap(
                                        spacing: 4,
                                        runSpacing: 4,
                                        children: [
                                          _buildTripStepBadge(b.tripStep),
                                        ],
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '📍 ${b.route(store.lang)} · ${b.kmToday.toStringAsFixed(1)} km${bVeh != null ? ' · 🚘 ${bVeh.plate}' : ''}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: NoriColors.textSub,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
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

class _TripProgressStepButton extends StatelessWidget {
  const _TripProgressStepButton({
    required this.step,
    required this.currentStep,
    required this.label,
    required this.onTap,
  });

  final TripStep step;
  final TripStep currentStep;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isCurrent = step.order == currentStep.order;
    final isPassed = step.order < currentStep.order;
    final isNext = step.order == currentStep.order + 1;

    final fgColor = isCurrent
        ? NoriColors.tealDark
        : (isNext
            ? NoriColors.primary
            : (isPassed ? NoriColors.successDark : NoriColors.textSub));

    final opacity = (isCurrent || isNext) ? 1.0 : (isPassed ? 0.75 : 0.42);

    return Expanded(
      child: InkWell(
        key: ValueKey('btn_step_${step.code}'),
        onTap: isNext ? onTap : null,
        child: Opacity(
          opacity: opacity,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
            decoration: BoxDecoration(
              color: isNext ? const Color(0xFFF0F9FF) : Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: isCurrent
                      ? NoriColors.teal
                      : (isNext ? NoriColors.primary : Colors.transparent),
                  width: 3,
                ),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              isPassed ? '✓ $label' : label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: (isCurrent || isNext)
                    ? FontWeight.w800
                    : FontWeight.w600,
                color: fgColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
