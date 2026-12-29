import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../core/utils/vn_holidays.dart';
import '../models/nori_models.dart';
import '../services/nori_transport.dart';
import '../state/driver_store.dart';
import '../widgets/driver_route_map_widget.dart';
import '../widgets/driver_trip_time_overtime_strip.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';
import '../widgets/nori_driver_mobile_web_overlays.dart';
import '../widgets/trip_step_odo_prompt_sheet.dart';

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

  @override
  void initState() {
    super.initState();
    if (store.isLiveMode && store.apiClient.hasSessionCredentials) {
      unawaited(store.loadDriverCheckIns());
      unawaited(store.loadAssignedCustomerCalendar());
      unawaited(store.loadDailyWorkingReportsHistory());
      if (!store.hasCompletedInitialRemoteSync || store.drivers.isEmpty) {
        unawaited(
          store.syncScreenFromRemote(
            screenId: 'SCR_DRV_004',
            detectDiffs: false,
            force: true,
          ),
        );
      }
    }
  }

  NoriBadge _buildTripStepBadge(TripStep step, {String status = 'confirmed'}) {
    final stLow = status.trim().toLowerCase();
    if (stLow == 'cancelled') {
      return NoriBadge(
        label: store.bi('❌ Đã hủy', '❌ キャンセル済', '❌ Cancelled'),
        tone: NoriBadgeTone.danger,
      );
    }
    if (stLow == 'rejected') {
      return NoriBadge(
        label: store.bi('❌ Từ chối', '❌ 却下', '❌ Rejected'),
        tone: NoriBadgeTone.danger,
      );
    }
    final label = step.badgeLabel(store.lang);
    return switch (step) {
      TripStep.done => NoriBadge(label: label, tone: NoriBadgeTone.ok),
      TripStep.onboard => NoriBadge(label: label, tone: NoriBadgeTone.info),
      TripStep.pickup => NoriBadge(label: label, tone: NoriBadgeTone.warn),
      TripStep.waiting => NoriBadge(label: label, tone: NoriBadgeTone.neutral),
    };
  }

  void _callPassengerDirectly(Booking cur) {
    final raw = cur.guestPhone.trim();
    final phone = (raw.isNotEmpty && raw != '—') ? raw : '024-3888-1111';
    final pax = cur.passenger.isNotEmpty
        ? cur.passenger
        : store.bi('Khách hàng', 'お客様', 'Passenger');
    final opened = launchPhoneDialer(phone);
    if (!opened) {
      Clipboard.setData(ClipboardData(text: phone));
    }
    if (!kIsWeb) {
      store.emitToast(
        store.bi(
          '📞 Đang mở cuộc gọi tới khách hàng $pax ($phone)...',
          '📞 お客様 $pax ($phone) へ電話アプリを起動中...',
          '📞 Opening Phone app to call passenger $pax ($phone)...',
        ),
        forceType: NoriMsgType.info,
      );
    }
  }

  Color _calendarAccentColor(String tag) {
    return switch (tag.trim().toUpperCase()) {
      'EMERALD' => const Color(0xFF059669),
      'AMBER' => const Color(0xFFD97706),
      'VIOLET' => const Color(0xFF7C3AED),
      'ROSE' => const Color(0xFFE11D48),
      _ => const Color(0xFF2563EB),
    };
  }

  String _formatDriverCalendarDayHeader(DriverStore store, String dateIso) {
    final todayIso = NoriI18n.todayIso;
    final parsed = DateTime.tryParse(dateIso);
    final tomorrowIso = () {
      final td = DateTime.tryParse(todayIso);
      if (td == null) return '';
      final tm = td.add(const Duration(days: 1));
      return '${tm.year.toString().padLeft(4, '0')}-${tm.month.toString().padLeft(2, '0')}-${tm.day.toString().padLeft(2, '0')}';
    }();
    final wkLabel = parsed == null
        ? ''
        : switch (parsed.weekday) {
            DateTime.monday => store.bi('Thứ 2', '月曜', 'Mon'),
            DateTime.tuesday => store.bi('Thứ 3', '火曜', 'Tue'),
            DateTime.wednesday => store.bi('Thứ 4', '水曜', 'Wed'),
            DateTime.thursday => store.bi('Thứ 5', '木曜', 'Thu'),
            DateTime.friday => store.bi('Thứ 6', '金曜', 'Fri'),
            DateTime.saturday => store.bi('Thứ 7', '土曜', 'Sat'),
            _ => store.bi('Chủ nhật', '日曜', 'Sun'),
          };
    final holiday = VnHolidays.getHoliday(dateIso);
    final holidaySuffix =
        holiday != null ? ' · 🇻🇳 ${holiday.nameByLang(store.lang)}' : '';
    if (dateIso == todayIso) {
      return '📌 ${store.bi('HÔM NAY', '本日', 'TODAY')} · $wkLabel ($dateIso)$holidaySuffix';
    }
    if (dateIso == tomorrowIso) {
      return '⏭️ ${store.bi('NGÀY MAI', '明日', 'TOMORROW')} · $wkLabel ($dateIso)$holidaySuffix';
    }
    return '📅 ${wkLabel.isNotEmpty ? '$wkLabel · ' : ''}$dateIso$holidaySuffix';
  }

  List<Widget> _buildGroupedDriverCalendarWidgets(
    DriverStore store,
    List<CalendarScheduleItem> items,
  ) {
    final sorted = List<CalendarScheduleItem>.from(items)
      ..sort((a, b) {
        final dCmp = a.scheduleDate.compareTo(b.scheduleDate);
        if (dCmp != 0) return dCmp;
        return a.startTime.compareTo(b.startTime);
      });
    final out = <Widget>[];
    String lastDate = '';
    for (final ev in sorted) {
      if (ev.scheduleDate != lastDate) {
        lastDate = ev.scheduleDate;
        out.add(
          Padding(
            padding: EdgeInsets.only(
              top: out.isEmpty ? 2 : 8,
              bottom: 6,
              left: 2,
            ),
            child: Text(
              _formatDriverCalendarDayHeader(store, ev.scheduleDate),
              style: TextStyle(
                fontSize: 11.8,
                fontWeight: FontWeight.w900,
                color: VnHolidays.isHolidayIso(ev.scheduleDate)
                    ? const Color(0xFFBE123C)
                    : VnHolidays.isSundayIso(ev.scheduleDate)
                        ? const Color(0xFFDC2626)
                        : NoriColors.tealDark,
                letterSpacing: 0.2,
              ),
            ),
          ),
        );
      }
      final accent = _calendarAccentColor(ev.colorTag);
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            key: ValueKey('drv_cal_item_${ev.id}'),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: NoriColors.border),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0A0F172A),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 11, 10),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: accent, width: 4.5),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.11),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '🕐 ${ev.startTime}–${ev.endTime}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            ev.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.8,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                        ),
                        if (ev.passengerPhone.isNotEmpty)
                          InkWell(
                            onTap: () => launchPhoneDialer(ev.passengerPhone),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: NoriColors.tealLight,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: NoriColors.tealBorder,
                                ),
                              ),
                              child: Text(
                                '📞 ${ev.passengerPhone}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: NoriColors.tealDark,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '👤 ${ev.passengerName}${ev.companyName.isNotEmpty ? ' · 🏢 ${ev.companyName}' : ''}${ev.deptName.isNotEmpty ? ' (${ev.deptName})' : ''}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: NoriColors.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '📍 ${ev.routeText}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: NoriColors.textSecondary,
                      ),
                    ),
                    if (ev.note.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        '📝 ${ev.note}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: NoriColors.textSub,
                        ),
                      ),
                    ],
                    if (ev.linkedBookingNo.isNotEmpty ||
                        ev.linkedBookingId.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          InkWell(
                            onTap: ev.linkedBookingId.isNotEmpty
                                ? () {
                                    store.selectBooking(ev.linkedBookingId);
                                    setState(() {
                                      _scheduleTab = ev.scheduleDate ==
                                              NoriI18n.todayIso
                                          ? 'today'
                                          : 'upcoming';
                                    });
                                  }
                                : null,
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFA7F3D0),
                                ),
                              ),
                              child: Text(
                                ev.scheduleDate == NoriI18n.todayIso
                                    ? store.bi(
                                        '✅ Đã vào Tab Hôm nay · #${ev.linkedBookingNo.isNotEmpty ? ev.linkedBookingNo : ev.linkedBookingId} ↗',
                                        '✅ 本日タブへ反映済 · #${ev.linkedBookingNo.isNotEmpty ? ev.linkedBookingNo : ev.linkedBookingId} ↗',
                                        '✅ Synced to Today Tab · #${ev.linkedBookingNo.isNotEmpty ? ev.linkedBookingNo : ev.linkedBookingId} ↗',
                                      )
                                    : store.bi(
                                        '✅ Đã xếp chuyến #${ev.linkedBookingNo.isNotEmpty ? ev.linkedBookingNo : ev.linkedBookingId} ↗',
                                        '✅ 配車確定済 #${ev.linkedBookingNo.isNotEmpty ? ev.linkedBookingNo : ev.linkedBookingId} ↗',
                                        '✅ Dispatched #${ev.linkedBookingNo.isNotEmpty ? ev.linkedBookingNo : ev.linkedBookingId} ↗',
                                      ),
                                style: const TextStyle(
                                  fontSize: 10.8,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF047857),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (ev.mapsUrl.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: () {
                          NoriDriverWebMapContext.setNext(
                            NoriDriverWebMapHint(routeText: ev.routeText),
                          );
                          openExternalUrl(ev.mapsUrl);
                        },
                        child: Text(
                          store.bi(
                            '🗺️ Mở chỉ đường Google Maps ↗',
                            '🗺️ Googleマップ経路を開く ↗',
                            '🗺️ Open Google Maps Directions ↗',
                          ),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: NoriColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final drv = store.currentDriver;
    final hasTripToday = store.hasTodayAssignedTrip;
    final cur = store.activeBooking;
    final todayTabTrips = store.todayTripsForCurrentDriver;
    final upcomingTrips = store.upcomingTripsForCurrentDriver;
    final historyTrips = store.historyTripsForCurrentDriver;
    final customerCalendar = store.assignedCustomerCalendar;
    final visibleScheduleTrips = switch (_scheduleTab) {
      'upcoming' => upcomingTrips,
      'history' => historyTrips,
      _ => todayTabTrips,
    };
    final vehId = hasTripToday && cur.vehicleId.isNotEmpty
        ? cur.vehicleId
        : (drv.todayVeh.isNotEmpty ? drv.todayVeh : drv.defaultVeh);
    final veh = store.vehicleById(vehId);
    final contract = store.contractById(cur.cusId);
    final sameVehLegs = store.sameDayLegsForVehicle(cur.vehicleId);
    final headerTitle = drv.name;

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
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6.5),
          decoration: const BoxDecoration(
            color: NoriColors.tealLight,
            border: Border(bottom: BorderSide(color: NoriColors.tealBorder)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '🪪 ${store.bi('Mã', 'ID', 'ID')} ${drv.id} · ${store.bi('Hạng', '免許', 'Class')} ${drv.license} · ${store.bi('Chi nhánh', '拠点', 'Branch')} ${drv.branch}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.4,
                    fontWeight: FontWeight.w800,
                    color: NoriColors.tealDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8.5, vertical: 2.5),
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
                    fontWeight: FontWeight.w800,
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
                    if (!hasTripToday && store.isInitialSyncLoading) ...[
                      NoriCard(
                        key: const ValueKey('crd_drv_sync_loading'),
                        padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
                        child: Column(
                          children: [
                            const SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.6,
                                color: NoriColors.teal,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              store.bi(
                                'Đang đồng bộ thông tin ca chạy & phương tiện...',
                                '乗務シフトと車両情報を同期しています...',
                                'Syncing shift schedule & assigned vehicle...',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: NoriColors.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (!hasTripToday) ...[
                      NoriCard(
                        key: const ValueKey('crd_drv_no_trip_today'),
                        padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
                        child: Column(
                          children: [
                            Container(
                              width: 62,
                              height: 62,
                              decoration: BoxDecoration(
                                color: NoriColors.tealLight,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: NoriColors.tealBorder),
                              ),
                              child: const Icon(
                                Icons.directions_car_filled_outlined,
                                size: 30,
                                color: NoriColors.tealDark,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              store.bi(
                                'Hôm nay bạn chưa có chuyến chạy nào',
                                '本日は配車割当の便がありません',
                                'You have no assigned trips for today',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: NoriColors.text,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              store.bi(
                                'Ngày hôm nay (${NoriI18n.todayIso}) tài khoản của bạn chưa được phân công ca chạy nào. Khi Bộ phận Điều phối giao chuyến mới, thông tin hành khách và lộ trình GPS sẽ tự động hiển thị ngay tại đây.',
                                '本日（${NoriI18n.todayIso}）の配車割当はありません。配車デスクから新規便が割り当てられると、乗客情報とGPSルートが即座に表示されます。',
                                'No shift is assigned to your account today (${NoriI18n.todayIso}). As soon as Dispatch assigns a trip, passenger details and live GPS routing will appear here automatically.',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.48,
                                color: NoriColors.textSub,
                              ),
                            ),
                            if (upcomingTrips.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              InkWell(
                                onTap: () =>
                                    setState(() => _scheduleTab = 'upcoming'),
                                borderRadius: BorderRadius.circular(20),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NoriColors.tealLight,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: NoriColors.tealBorder,
                                    ),
                                  ),
                                  child: Text(
                                    store.bi(
                                      '📅 Bạn có ${upcomingTrips.length} lịch điều phối sắp tới (chạm để xem)',
                                      '📅 今後の配車予定が ${upcomingTrips.length} 件あります（タップで確認）',
                                      '📅 ${upcomingTrips.length} upcoming shift(s) scheduled (tap to view)',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: NoriColors.tealDark,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 42,
                                    child: FilledButton.icon(
                                      key: const ValueKey(
                                        'btn_drv_empty_contact_admin',
                                      ),
                                      onPressed: () => store.navigateTo(
                                        'SCR_DRV_006',
                                        chatRoomId:
                                            store.activeDriverAdminRoomId,
                                      ),
                                      icon: const Icon(
                                        Icons.support_agent_rounded,
                                        size: 17,
                                      ),
                                      label: Text(
                                        store.bi(
                                          'Nhắn Điều phối',
                                          '配車デスク連絡',
                                          'Message Dispatch',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: NoriColors.primary,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: SizedBox(
                                    height: 42,
                                    child: OutlinedButton.icon(
                                      key: const ValueKey(
                                        'btn_drv_empty_goto_odo',
                                      ),
                                      onPressed: () =>
                                          store.navigateTo('SCR_DRV_005'),
                                      icon: const Icon(
                                        Icons.speed_rounded,
                                        size: 17,
                                      ),
                                      label: Text(
                                        store.bi(
                                          'Sổ Km & ODO',
                                          '走行距離・ODO',
                                          'Mileage & ODO',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: NoriColors.tealDark,
                                        side: const BorderSide(
                                          color: NoriColors.tealBorder,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10),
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
                    ] else ...[
                    // 1. Active Customer & Trip Card
                    NoriCard(
                      key: const ValueKey('crd_active_customer'),
                      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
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
                              _buildTripStepBadge(
                                cur.tripStep,
                                status: cur.status,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '👤 ${cur.passenger}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            cur.isWalkIn
                                ? '🏷️ ${store.bi('Khách vãng lai (Không dùng App)', 'ビジター顧客（アプリ未登録）', 'Walk-in Guest (No App)')} · ${cur.dept(store.lang)}'
                                : '🏢 ${contract?.name ?? store.bi('Khách hàng đặt xe', '予約顧客', 'Booked Customer')} · ${cur.dept(store.lang)}',
                            style: const TextStyle(
                              fontSize: 12.2,
                              color: NoriColors.textMuted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Builder(
                            builder: (_) {
                              final rawPaxPhone = cur.guestPhone.trim();
                              final paxPhoneDisplay =
                                  (rawPaxPhone.isNotEmpty && rawPaxPhone != '—')
                                      ? rawPaxPhone
                                      : '024-3888-1111';
                              return Row(
                                children: [
                                  Expanded(
                                    child: InkWell(
                                      key: cur.isWalkIn
                                          ? const ValueKey('lnk_walkin_phone')
                                          : const ValueKey('lnk_drv_passenger_phone'),
                                      onTap: () => _callPassengerDirectly(cur),
                                      borderRadius: BorderRadius.circular(6),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 2.5,
                                        ),
                                        child: Text(
                                          '📞 $paxPhoneDisplay',
                                          style: const TextStyle(
                                            fontSize: 12.8,
                                            color: NoriColors.primary,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton.icon(
                                    key: const ValueKey('btn_drv_call_passenger'),
                                    onPressed: () => _callPassengerDirectly(cur),
                                    icon: const Icon(
                                      Icons.phone_in_talk_rounded,
                                      size: 14,
                                    ),
                                    label: Text(
                                      store.bi(
                                        'Gọi khách hàng',
                                        '乗客へ電話',
                                        'Call Passenger',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      minimumSize: const Size(0, 29),
                                      foregroundColor: NoriColors.tealDark,
                                      backgroundColor: NoriColors.tealLight,
                                      side: const BorderSide(
                                        color: NoriColors.teal,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 6),
                          _PassengerServiceNotesBox(
                            key: const ValueKey('box_customer_notes'),
                            bookingId: cur.id,
                            title: store.bi(
                              'Lưu ý phục vụ khách hàng',
                              'お客様対応メモ',
                              'Passenger Service Notes',
                            ),
                            notesText: notesText,
                            emptyText: store.bi(
                              'Không có lưu ý đặc biệt.',
                              '特記事項なし',
                              'No special notes.',
                            ),
                            showMoreLabel: store.bi(
                              'Xem thêm',
                              'もっと見る',
                              'Show more',
                            ),
                            showLessLabel: store.bi(
                              'Thu gọn',
                              '折りたたむ',
                              'Show less',
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Divider(color: NoriColors.divider, height: 1),
                          const SizedBox(height: 6),
                          RichText(
                            key: const ValueKey('txt_drv_active_route'),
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
                          const SizedBox(height: 6),
                          DriverTripTimeOvertimeStrip(
                            key: const ValueKey('box_drv_recorded_trip_odo'),
                            lang: store.lang,
                            booking: cur,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),

                    // 2. 3-Step Sequential Trip Progress Confirmation Bar
                    NoriCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding:
                                const EdgeInsets.fromLTRB(11, 5.5, 11, 3.5),
                            child: Text(
                              store.bi(
                                '🚦 Xác nhận tiến trình chuyến đang chọn',
                                '🚦 選択中便の運行ステータス確認',
                                '🚦 Confirm Active Trip Progress',
                              ),
                              style: const TextStyle(
                                fontSize: 11,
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
                                onTap: () => TripStepOdoPromptSheet.show(
                                  context,
                                  store: store,
                                  booking: cur,
                                  targetStep: TripStep.onboard,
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
                                onTap: () => TripStepOdoPromptSheet.show(
                                  context,
                                  store: store,
                                  booking: cur,
                                  targetStep: TripStep.done,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 7.5),

                    // 3. Payment Instruction Box (#EFF6FF, border #93C5FD)
                    NoriCard(
                      key: const ValueKey('box_flight_payment'),
                      backgroundColor: NoriColors.primaryLight,
                      borderColor: NoriColors.primaryBorder,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6.5,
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
                              fontSize: 11.8,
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
                            fontSize: 11.3,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),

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

                    // 5. Quick Action Buttons (Chat & Mileage)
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
                    ],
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
                              '${store.bi('Sắp tới', '今後', 'Upcoming')} (${upcomingTrips.length})',
                            ),
                            (
                              'calendar',
                              '📅 ${store.bi('Lịch KH', '顧客予定', 'Calendar')} (${customerCalendar.length})',
                            ),
                            (
                              'history',
                              '${store.bi('Lịch sử', '履歴', 'History')} (${historyTrips.length})',
                            ),
                          ])
                            Expanded(
                              child: InkWell(
                                key: ValueKey('tab_drv_sched_${tab.$1}'),
                                onTap: () {
                                  setState(() => _scheduleTab = tab.$1);
                                  if (tab.$1 == 'calendar') {
                                    unawaited(
                                      store.loadAssignedCustomerCalendar(),
                                    );
                                  }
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

                    if (_scheduleTab == 'calendar')
                      customerCalendar.isEmpty
                          ? NoriCard(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                store.bi(
                                  'Khách hàng do bạn đảm nhận chưa lên lịch đi trước trên ứng dụng.',
                                  '担当するお客様がアプリに登録した事前カレンダー予定はまだありません。',
                                  'Your assigned passengers have not saved advance calendar trips yet.',
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: NoriColors.textSub,
                                ),
                              ),
                            )
                          : Column(
                              key: const ValueKey('lst_drv_customer_calendar'),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: _buildGroupedDriverCalendarWidgets(
                                store,
                                customerCalendar,
                              ),
                            )
                    else if (visibleScheduleTrips.isEmpty)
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
                          final isSelected = hasTripToday && b.id == cur.id;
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
                                          _buildTripStepBadge(
                                            b.tripStep,
                                            status: b.status,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '📍 ${b.route(store.lang)} · ${b.effectiveKm.toStringAsFixed(1)} km${bVeh != null ? ' · 🚘 ${bVeh.plate}' : ''}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: NoriColors.textSub,
                                    ),
                                  ),
                                  if (b.odoStartKm > 0 || b.hasAnyActualTime) ...[
                                    const SizedBox(height: 5),
                                    DriverTripTimeOvertimeStrip(
                                      lang: store.lang,
                                      booking: b,
                                      compact: true,
                                    ),
                                  ],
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

class _PassengerServiceNotesBox extends StatefulWidget {
  const _PassengerServiceNotesBox({
    super.key,
    required this.bookingId,
    required this.title,
    required this.notesText,
    required this.emptyText,
    required this.showMoreLabel,
    required this.showLessLabel,
  });

  final String bookingId;
  final String title;
  final String notesText;
  final String emptyText;
  final String showMoreLabel;
  final String showLessLabel;

  @override
  State<_PassengerServiceNotesBox> createState() =>
      _PassengerServiceNotesBoxState();
}

class _PassengerServiceNotesBoxState extends State<_PassengerServiceNotesBox> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _PassengerServiceNotesBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingId != widget.bookingId) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasNotes = widget.notesText.trim().isNotEmpty;
    final displayNotes = hasNotes ? widget.notesText.trim() : widget.emptyText;
    const bodyStyle = TextStyle(
      fontSize: 12.0,
      height: 1.35,
      color: NoriColors.warningText,
      fontWeight: FontWeight.w500,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
      decoration: BoxDecoration(
        color: NoriColors.amberNoteBg,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: const Color(0xFFFCD34D),
          width: 1.2,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          var isOverflowing = false;
          if (hasNotes) {
            final maxW =
                constraints.maxWidth.isFinite && constraints.maxWidth > 0
                    ? constraints.maxWidth
                    : 300.0;
            final painter = TextPainter(
              text: TextSpan(text: displayNotes, style: bodyStyle),
              maxLines: 3,
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout(maxWidth: maxW);
            isOverflowing = painter.didExceedMaxLines;
            painter.dispose();
          }

          return AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('📌 ', style: TextStyle(fontSize: 11.5)),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: const TextStyle(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.warningDark,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2.5),
                Text(
                  key: const ValueKey('txt_drv_customer_notes_body'),
                  displayNotes,
                  maxLines: (!hasNotes || _expanded) ? null : 3,
                  overflow: (!hasNotes || _expanded)
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  style: hasNotes
                      ? bodyStyle
                      : bodyStyle.copyWith(
                          fontSize: 11.8,
                          color: NoriColors.warningDark.withValues(alpha: 0.8),
                        ),
                ),
                if (isOverflowing)
                  Align(
                    alignment: Alignment.centerRight,
                    child: InkWell(
                      key: const ValueKey('btn_drv_notes_toggle'),
                      onTap: () => setState(() => _expanded = !_expanded),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: 3.5,
                          left: 6,
                          right: 2,
                          bottom: 1,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _expanded
                                  ? widget.showLessLabel
                                  : widget.showMoreLabel,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: NoriColors.warningDark,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              _expanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              size: 15,
                              color: NoriColors.warningDark,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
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
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
            decoration: BoxDecoration(
              color: isNext ? const Color(0xFFF0F9FF) : Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: isCurrent
                      ? NoriColors.teal
                      : (isNext ? NoriColors.primary : Colors.transparent),
                  width: 2.5,
                ),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              isPassed ? '✓ $label' : label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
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
