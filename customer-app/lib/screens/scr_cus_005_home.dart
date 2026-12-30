import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/models.dart';
import '../services/nori_api_client.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';
import '../widgets/driver_id_avatar.dart';
import '../widgets/live_gps_map_widget.dart';
import '../widgets/monthly_off_dialog.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';
import '../widgets/trip_time_overtime_strip.dart';

class ScrCus005Home extends StatelessWidget {
  const ScrCus005Home({super.key});

  static String _langFlag(String code) {
    switch (code.toUpperCase()) {
      case 'VI':
        return '🇻🇳 VI';
      case 'JA':
        return '🇯🇵 JA';
      case 'EN':
        return '🇬🇧 EN';
      default:
        return '🌐 $code';
    }
  }

  static String _scenarioBookingLabel(AppLang lang, Booking b) {
    if (b.id == 'BK-101') {
      return bi(
        lang,
        'Tanaka Kenji — Xe đang tới đón',
        '田中健二様 — 車両が迎車中',
        'Tanaka Kenji — Car en route',
      );
    }
    if (b.id == 'BK-103') {
      return bi(
        lang,
        'Sato Hiroshi — Đang sắp xếp xe thay thế',
        '佐藤浩様 — 代替車両を手配中',
        'Sato Hiroshi — Arranging replacement car',
      );
    }
    if (b.id == 'BK-STANDBY') {
      return bi(
        lang,
        '${b.passenger} — Lộ trình mẫu (chưa có chuyến gán)',
        '${b.passenger} — 標準ルート（本日の配車なし）',
        '${b.passenger} — Default route (no trip assigned)',
      );
    }
    final code = b.bookingNo.isNotEmpty ? b.bookingNo : b.id;
    return '$code · ${b.passenger} (${b.start}–${b.end})';
  }

  static ({String label, NoriBadgeTone tone}) _homeTripStatusBadge(
    AppLang lang,
    String statusCode,
  ) {
    switch (statusCode.toUpperCase()) {
      case 'COMPLETED':
        return (
          label: bi(lang, '✅ Hoàn thành', '✅ 運行完了', '✅ Completed'),
          tone: NoriBadgeTone.ok,
        );
      case 'IN_PROGRESS':
        return (
          label: bi(lang, '🧑‍💼 Khách trên xe', '🧑‍💼 乗車中', '🧑‍💼 On Board'),
          tone: NoriBadgeTone.info,
        );
      case 'PICKING_UP':
        return (
          label: bi(
            lang,
            '🚗 Đang đi đón',
            '🚗 迎車中',
            '🚗 En Route',
          ),
          tone: NoriBadgeTone.warn,
        );
      case 'NEED_SUB':
        return (
          label: bi(lang, '⚠️ Chờ đổi xe', '⚠️ 代車手配中', '⚠️ Arranging Sub'),
          tone: NoriBadgeTone.warn,
        );
      case 'SUB_ASSIGNED':
        return (
          label: bi(lang, '🔄 Đã gán xe thay thế', '🔄 代車確定', '🔄 Sub Assigned'),
          tone: NoriBadgeTone.teal,
        );
      case 'AWAITING_DISPATCH':
        return (
          label: bi(lang, '⏳ Chờ xếp xe', '⏳ 配車手配待ち', '⏳ Awaiting Dispatch'),
          tone: NoriBadgeTone.warn,
        );
      case 'DRIVER_SYNCED':
        return (
          label: bi(lang, '📲 Đã đồng bộ TX', '📲 運転手連携済', '📲 Synced to Driver'),
          tone: NoriBadgeTone.teal,
        );
      case 'DISPATCHED':
      default:
        return (
          label: bi(
            lang,
            '⏳ Chưa đón · Đã xếp xe',
            '⏳ 未迎車 · 配車確定',
            '⏳ Not Picked Up',
          ),
          tone: NoriBadgeTone.ok,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final hasTripToday = store.hasTodayTrip;
    final booking = store.activeHomeBooking;
    final otherTodayTrips = store.todayUpcomingOtherTrips;
    final scenarioBookings = store.homeScenarioBookings;
    final contract = store.contractById(booking.cusId);
    final driver = store.driverById(booking.driverId);
    final vehicle = store.vehicleById(booking.vehicleId);
    final companyBadge = contract?.code ??
        (store.currentUser.companyCode.isNotEmpty
            ? store.currentUser.companyCode
            : 'NORI');
    final headerTitle = hasTripToday
        ? '${booking.passenger} ($companyBadge)'
        : '${store.currentUser.name} ($companyBadge)';

    if (!hasTripToday) {
      final pendingToday = store.pendingTodayRequestCount;
      final upcomingCount = store.upcomingAssignedCount;
      return Column(
        children: [
          NoriAppHeader(
            subtitle: bi(
              lang,
              'NORI · App Khách hàng',
              'NORI · 顧客アプリ',
              'NORI · Customer App',
            ),
            title: headerTitle,
            trailing: NoriHeaderActionBtn(
              label: '⚙️',
              onTap: () => store.navigate(CustomerScreenId.scrCus010),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 18, 14, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NoriCard(
                    key: const Key('crd_cus_no_trip_today'),
                    padding: const EdgeInsets.fromLTRB(18, 26, 18, 22),
                    child: Column(
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: NoriTheme.primaryLight,
                            shape: BoxShape.circle,
                            border: Border.all(color: NoriTheme.primaryBorder),
                          ),
                          child: const Icon(
                            Icons.directions_car_filled_outlined,
                            size: 30,
                            color: NoriTheme.primary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          bi(
                            lang,
                            'Hôm nay bạn chưa có chuyến xe nào',
                            '本日は配車予定の便がありません',
                            'You have no trips scheduled for today',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: NoriTheme.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          bi(
                            lang,
                            'Ngày hôm nay (${store.today}) tài khoản của bạn chưa có chuyến điều phối nào. Khi Bộ phận Điều phối phân xe hoặc bạn đặt chuyến mới cho hôm nay, thông tin tài xế và bản đồ GPS sẽ hiển thị ngay tại đây.',
                            '本日（${store.today}）の配車割当はありません。配車が確定すると、担当運転手とリアルタイムGPSマップがここに表示されます。',
                            'There are no dispatched trips for your account today (${store.today}). Once a trip is assigned, your driver info and live GPS route will appear here automatically.',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.48,
                            color: NoriTheme.textSub,
                          ),
                        ),
                        if (pendingToday > 0 || upcomingCount > 0) ...[
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              if (pendingToday > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFFBEB),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: const Color(0xFFFDE68A),
                                    ),
                                  ),
                                  child: Text(
                                    bi(
                                      lang,
                                      '⏳ $pendingToday yêu cầu hôm nay đang chờ xếp xe',
                                      '⏳ 本日 $pendingToday 件の予約リクエスト手配待ち',
                                      '⏳ $pendingToday request(s) today awaiting dispatch',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFB45309),
                                    ),
                                  ),
                                ),
                              if (upcomingCount > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NoriTheme.primaryLight,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: NoriTheme.primaryBorder,
                                    ),
                                  ),
                                  child: Text(
                                    bi(
                                      lang,
                                      '📅 $upcomingCount chuyến sắp tới đã lên lịch',
                                      '📅 今後の予定便 $upcomingCount 件',
                                      '📅 $upcomingCount upcoming trip(s) scheduled',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: NoriTheme.primary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: ElevatedButton.icon(
                            key: const Key('btn_goto_book'),
                            onPressed: () =>
                                store.navigate(CustomerScreenId.scrCus006),
                            icon: const Icon(
                              Icons.calendar_month_rounded,
                              size: 18,
                            ),
                            label: Text(
                              bi(
                                lang,
                                'Tự đặt lịch xe mới',
                                '新規配車を予約する',
                                'Book a New Trip',
                              ),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: NoriTheme.accent,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          height: 42,
                          child: OutlinedButton.icon(
                            key: const Key('btn_empty_contact_support'),
                            onPressed: () {
                              store.setChatSupportTab(true);
                              store.navigate(CustomerScreenId.scrCus009);
                            },
                            icon: const Icon(
                              Icons.support_agent_rounded,
                              size: 18,
                            ),
                            label: Text(
                              bi(
                                lang,
                                'Liên hệ Hỗ trợ Điều phối',
                                '配車サポート窓口へ連絡',
                                'Contact Dispatch Support',
                              ),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: NoriTheme.primary,
                              side: const BorderSide(
                                color: NoriTheme.primaryBorder,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: TextButton(
                      onPressed: () =>
                          store.navigate(CustomerScreenId.scrCus007),
                      child: Text(
                        bi(
                          lang,
                          '📋 Xem lịch sử chuyến & các lịch đặt ➔',
                          '📋 乗車履歴・予約一覧を確認 ➔',
                          '📋 View Trip History & Bookings ➔',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: NoriTheme.primary,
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

    final activeLeave = driver?.leaveOn(store.today);
    final activeMaint = vehicle?.maintOn(store.today, today: store.today);
    final needSub = booking.status == 'need_sub' ||
        ((activeLeave != null || activeMaint != null) &&
            booking.status != 'sub_assigned');
    final isSubAssigned = booking.status == 'sub_assigned';

    final offDates = store.scheduledOffDatesForVehicle(booking.vehicleId);
    String offButtonLabel;
    if (offDates.isNotEmpty) {
      final preview = offDates
              .take(3)
              .map(NoriTheme.shortDate)
              .join(', ') +
          (offDates.length > 3 ? ' +${offDates.length - 3}' : '');
      offButtonLabel = bi(
        lang,
        '🏖️ Lịch nghỉ dùng xe (${offDates.length} ngày: $preview)',
        '🏖️ 運休日設定済（${offDates.length}日: $preview）',
        '🏖️ Scheduled Off (${offDates.length}d: $preview)',
      );
    } else {
      offButtonLabel = bi(
        lang,
        '🏖️ Báo lịch nghỉ dùng xe',
        '🏖️ 運休日を設定',
        '🏖️ Schedule Off Days',
      );
    }

    final km = store.todayVehicleTotalKmForBooking(booking);
    final lim = booking.limitKm > 0 ? booking.limitKm : 100;
    final overKm = math.max(0, km - lim);
    final pct = (km / lim).clamp(0.0, 1.0);
    final overRate = contract?.overRate ?? 15000;

    return Column(
      children: [
        NoriAppHeader(
          subtitle: bi(
            lang,
            'NORI · App Khách hàng',
            'NORI · 顧客アプリ',
            'NORI · Customer App',
          ),
          title: headerTitle,
          trailing: NoriHeaderActionBtn(
            label: '⚙️',
            onTap: () => store.navigate(CustomerScreenId.scrCus010),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Test-only scenario switcher (kept hidden in live app so Driver & Map sit right at the top)
                if (NoriCustomerApiClient.isTestEnv &&
                    scenarioBookings.length >= 2)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: NoriTheme.primaryLight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: NoriTheme.primaryBorder),
                    ),
                    child: Row(
                      children: [
                        Text(
                          bi(
                            lang,
                            'Chuyến đi:',
                            '運行表示:',
                            'Active Trip:',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E40AF),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              key: const Key('sel_demo_cus_case'),
                              value: scenarioBookings
                                      .any((b) => b.id == booking.id)
                                  ? booking.id
                                  : scenarioBookings.first.id,
                              isDense: true,
                              isExpanded: true,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: NoriTheme.text,
                              ),
                              items: scenarioBookings
                                  .map(
                                    (item) => DropdownMenuItem<String>(
                                      value: item.id,
                                      child: Text(
                                        _scenarioBookingLabel(lang, item),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) store.setHomeScenario(val);
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Replacement Car Warning / Info Banner
                if (needSub || isSubAssigned) ...[
                  const SizedBox(height: 12),
                  NoriAlert(
                    tone: needSub ? NoriAlertTone.warn : NoriAlertTone.info,
                    title: needSub
                        ? bi(
                            lang,
                            '⚠️ Xe cố định tạm nghỉ hôm nay — Đang sắp xếp xe thay thế',
                            '⚠️ 本日、担当車両・運転手が休止中 — 代替車両を手配中です',
                            '⚠️ Regular driver/vehicle off today — Arranging a replacement',
                          )
                        : bi(
                            lang,
                            '🔄 Đã cập nhật Tài xế & Xe thay thế cho chuyến hôm nay',
                            '🔄 本日の代替運転手・車両へ変更されました',
                            '🔄 Replacement Driver & Vehicle Assigned for Today',
                          ),
                    text: needSub
                        ? bi(
                            lang,
                            'Bộ phận Điều phối sẽ sắp xếp tài xế và xe thay thế, thông tin mới sẽ hiển thị ngay tại đây.',
                            '配車担当が代替車両・運転手を割り当て次第、自動的にこちらへ反映されます。',
                            'Dispatch will assign a replacement driver & vehicle and update this screen automatically.',
                          )
                        : bi(
                            lang,
                            'Bộ phận Điều phối đã sắp xếp tài xế thay thế phục vụ bạn hôm nay. Xem chi tiết bên dưới.',
                            '配車デスクにより本日の代替担当が手配されました。下記をご確認ください。',
                            'Dispatch has arranged a replacement driver for your trip today.',
                          ),
                    action: needSub
                        ? SizedBox(
                            width: double.infinity,
                            height: 34,
                            child: ElevatedButton(
                              key: const Key('btn_contact_dispatch'),
                              onPressed: () =>
                                  store.sendDispatchSubReminder(booking),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: NoriTheme.warning,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: Text(
                                bi(
                                  lang,
                                  '📞 Nhắc Bộ phận Điều phối',
                                  '📞 配車デスクへ連絡',
                                  '📞 Contact Dispatch',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          )
                        : null,
                  ),
                ],

                const SizedBox(height: 12),

                // Today's Assigned Driver Card
                _TodayDriverCard(
                  lang: lang,
                  booking: booking,
                  driver: driver,
                  vehicle: vehicle,
                  needSub: needSub,
                  isSubAssigned: isSubAssigned,
                  activeLeave: activeLeave,
                  onCallDriver: () {
                    final rawDrvPhone = (driver?.phone ?? '').trim();
                    final phone = (rawDrvPhone.isNotEmpty && rawDrvPhone != '—')
                        ? rawDrvPhone
                        : '024-3888-1111';
                    final name = driver?.name ??
                        bi(
                          lang,
                          'Tổng đài Điều phối',
                          '配車デスク',
                          'Dispatch Desk',
                        );
                    final opened = launchPhoneDialer(phone);
                    if (!opened) {
                      Clipboard.setData(ClipboardData(text: phone));
                    }
                    if (!kIsWeb) {
                      store.emitToast(
                        bi(
                          lang,
                          '📞 Đang mở ứng dụng Gọi điện tới $name ($phone)...',
                          '📞 $name ($phone) へ電話アプリを起動中...',
                          '📞 Opening Phone app to call $name ($phone)...',
                        ),
                        forceType: NoriMsgType.info,
                      );
                    }
                  },
                ),

                const SizedBox(height: 12),

                // Interactive Live Vehicle GPS & Real Street Route Map
                LiveGpsMapWidget(
                  lang: lang,
                  plate: vehicle?.plate ?? '',
                  posStep: store.gpsPosStep,
                  needSubstitute: needSub,
                  onRefreshGps: store.cycleGpsPosition,
                  routeText: booking.routeFor(lang),
                  fallbackRouteVi: booking.routeVi,
                  mapsUrl: booking.mapsUrl,
                  branch: booking.branch,
                  tripStep: booking.tripStep,
                  onOpenExternalMapToast: (msg) =>
                      store.emitToast(msg, forceType: NoriMsgType.info),
                ),

                const SizedBox(height: 12),

                // Today's Km Progress Bar Card
                NoriCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              bi(
                                lang,
                                '📏 Quãng đường xe đi hôm nay',
                                '📏 本日の走行距離メーター',
                                '📏 Today Vehicle Mileage',
                              ),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$km / $lim km${overKm > 0 ? ' (+$overKm km ${bi(lang, 'vượt', '超過', 'over')})' : ''}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: overKm > 0
                                  ? NoriTheme.danger
                                  : NoriTheme.successDark,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: pct,
                          minHeight: 8,
                          backgroundColor: const Color(0xFFE2E8F0),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            overKm > 0 ? NoriTheme.danger : NoriTheme.success,
                          ),
                        ),
                      ),
                      if (overKm > 0) ...[
                        const SizedBox(height: 6),
                        Text(
                          '${bi(lang, 'Phí vượt định mức dự kiến hôm nay:', '本日の超過追加料金（見込）:', 'Est. excess Km surcharge today:')} +${NoriTheme.formatVnd(overKm * overRate)}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: NoriTheme.danger,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                if (booking.type == 'fixed') ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      key: const Key('btn_report_monthly_off'),
                      onPressed: () => showMonthlyOffDialog(
                        context: context,
                        booking: booking,
                        contract: contract,
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: NoriTheme.accentLight,
                        foregroundColor: NoriTheme.accentDark,
                        side: const BorderSide(color: NoriTheme.accent),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        offButtonLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 12),

                // Primary Quick Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          key: const Key('btn_open_chat_cus'),
                          onPressed: () {
                            if (store.hasTripGroupChat) {
                              store.setChatSupportTab(false);
                            } else {
                              store.setChatSupportTab(true);
                            }
                            store.navigate(CustomerScreenId.scrCus009);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: NoriTheme.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            bi(
                              lang,
                              '💬 Chat với Tài xế',
                              '💬 運転手とチャット',
                              '💬 Chat with Driver',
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
                        child: ElevatedButton(
                          key: const Key('btn_goto_book'),
                          onPressed: () =>
                              store.navigate(CustomerScreenId.scrCus006),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: NoriTheme.accent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            bi(
                              lang,
                              '📅 Tự đặt lịch xe',
                              '📅 配車を予約',
                              '📅 Book a Trip',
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

                const SizedBox(height: 10),
                Center(
                  child: TextButton(
                    key: const Key('lnk_cus_view_trip_history'),
                    onPressed: () =>
                        store.navigate(CustomerScreenId.scrCus007),
                    child: Text(
                      bi(
                        lang,
                        '📏 Xem chi tiết lịch sử chuyến & Km vượt định mức ➔',
                        '📏 乗車履歴・超過距離明細を確認 ➔',
                        '📏 View Trip History & Excess Km Details ➔',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: NoriTheme.primary,
                      ),
                    ),
                  ),
                ),

                // Subsequent / Other Trips Today (displayed BELOW the Trip History link, keeping Driver & Map at the top)
                if (otherTodayTrips.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  NoriCard(
                    key: const Key('crd_cus_today_schedules'),
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                bi(
                                  lang,
                                  '📅 Các chuyến tiếp theo trong ngày (${otherTodayTrips.length} chuyến)',
                                  '📅 本日のその他の移動予定（${otherTodayTrips.length}件）',
                                  '📅 Next & Other Trips Today (${otherTodayTrips.length})',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w800,
                                  color: NoriTheme.text,
                                ),
                              ),
                            ),
                            InkWell(
                              key: const Key('btn_today_add_more_cal'),
                              onTap: () =>
                                  store.navigate(CustomerScreenId.scrCus006),
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  bi(
                                    lang,
                                    '＋ Thêm lịch',
                                    '＋ 予定追加',
                                    '＋ Add Trip',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: NoriTheme.primary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          bi(
                            lang,
                            'Chạm vào chuyến bất kỳ để chuyển xem thông tin tài xế & lộ trình trên bản đồ phía trên',
                            'タップすると上部の運転手情報・ルートマップが切り替わります',
                            'Tap any trip below to preview its driver & route on the map above',
                          ),
                          style: const TextStyle(
                            fontSize: 11,
                            color: NoriTheme.textSub,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (var idx = 0;
                            idx < otherTodayTrips.length;
                            idx++) ...[
                          if (idx > 0) const SizedBox(height: 6),
                          Builder(
                            builder: (_) {
                              final item = otherTodayTrips[idx];
                              final stCode =
                                  store.resolveHomeTripStatusCode(item);
                              final badgeMeta =
                                  _homeTripStatusBadge(lang, stCode);
                              final itemVeh = store.vehicleById(item.vehicleId);
                              final titlePart = item.flightInfo.trim().isNotEmpty
                                  ? '${item.flightInfo.trim()} · '
                                  : '';
                              final isAfterCurrent =
                                  item.start.compareTo(booking.start) >= 0;
                              return InkWell(
                                key: Key('item_today_trip_${item.id}'),
                                onTap: () => store.setHomeScenario(item.id),
                                borderRadius: BorderRadius.circular(9),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(color: NoriTheme.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        alignment: WrapAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            '${isAfterCurrent ? '⏭️ ' : '🕒 '}${item.start}–${item.end}${itemVeh != null ? ' · 🚘 ${itemVeh.plate}' : ''}',
                                            style: const TextStyle(
                                              fontSize: 12.2,
                                              fontWeight: FontWeight.w800,
                                              color: NoriTheme.text,
                                            ),
                                          ),
                                          NoriBadge(
                                            label: badgeMeta.label,
                                            tone: badgeMeta.tone,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '📍 $titlePart${item.routeFor(lang)}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: NoriTheme.textBody,
                                        ),
                                      ),
                                      if (item.hasAnyActualTime || item.odoStartKm > 0) ...[
                                        const SizedBox(height: 5),
                                        TripTimeOvertimeStrip(
                                          lang: lang,
                                          booking: item,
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
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TodayDriverCard extends StatelessWidget {
  const _TodayDriverCard({
    required this.lang,
    required this.booking,
    required this.driver,
    required this.vehicle,
    required this.needSub,
    required this.isSubAssigned,
    required this.activeLeave,
    required this.onCallDriver,
  });

  final AppLang lang;
  final Booking booking;
  final Driver? driver;
  final Vehicle? vehicle;
  final bool needSub;
  final bool isSubAssigned;
  final DriverLeave? activeLeave;
  final VoidCallback onCallDriver;

  @override
  Widget build(BuildContext context) {
    final isStandby = booking.id == 'BK-STANDBY';
    final isAwaitingDispatch =
        !isStandby && (driver == null && vehicle == null || booking.status == 'unassigned');
    final isCalendarSyncedTrip =
        !isStandby && !isAwaitingDispatch && booking.id.startsWith('CAL-HOME-');
    Widget statusBadge;
    if (isStandby) {
      statusBadge = NoriBadge(
        label: bi(
          lang,
          'Chưa có chuyến gán hôm nay',
          '本日の配車予定なし',
          'No Assigned Trip Today',
        ),
        tone: NoriBadgeTone.neutral,
      );
    } else if (isAwaitingDispatch) {
      statusBadge = NoriBadge(
        label: bi(
          lang,
          '⏳ Đã lên lịch · Chờ xếp xe',
          '⏳ 登録済・配車手配待ち',
          '⏳ Saved · Awaiting Dispatch',
        ),
        tone: NoriBadgeTone.warn,
      );
    } else if (needSub) {
      final lbl = activeLeave != null
          ? '${bi(lang, 'Đang nghỉ phép', '休暇中', 'On Leave')} (${NoriTheme.shortDate(activeLeave!.from)}→${NoriTheme.shortDate(activeLeave!.to)})'
          : bi(lang, 'Xe đang bảo dưỡng', '整備中', 'Under Maint.');
      statusBadge = NoriBadge(label: lbl, tone: NoriBadgeTone.warn);
    } else if (isSubAssigned) {
      statusBadge = NoriBadge(
        label: bi(
          lang,
          'Tài xế thay thế hôm nay',
          '本日の代替運転手',
          'Substitute Driver Today',
        ),
        tone: NoriBadgeTone.teal,
      );
    } else if (isCalendarSyncedTrip) {
      statusBadge = NoriBadge(
        label: bi(
          lang,
          '📲 Lịch hôm nay · Đã đồng bộ TX',
          '📲 本日予定・運転手連携済',
          '📲 Today Schedule · Synced to Driver',
        ),
        tone: NoriBadgeTone.teal,
      );
    } else {
      statusBadge = NoriBadge(
        label: bi(
          lang,
          'Tài xế cố định hôm nay',
          '本日の担当運転手',
          'Fixed Driver Today',
        ),
        tone: NoriBadgeTone.ok,
      );
    }

    final driverTitle = driver?.name ??
        bi(
          lang,
          'Tổng đài Điều phối NORI',
          'NORI配車デスク',
          'NORI Dispatch Desk',
        );
    final vehicleLine = vehicle != null
        ? '${vehicle!.plate} · ${vehicle!.model} (${vehicle!.colorFor(lang)})'
        : (isAwaitingDispatch
            ? bi(
                lang,
                'Bộ phận Điều phối đã nhận lịch hôm nay và đang sắp xếp xe & tài xế',
                '本日の予定を受付済です。配車デスクが車両と運転手を手配しています',
                'Today\'s schedule is saved; Dispatch is assigning your vehicle & driver',
              )
            : bi(
                lang,
                'Xe & tài xế sẽ hiển thị sau khi đặt lịch chuyến',
                '配車予約後に担当車両・運転手が表示されます',
                'Vehicle & driver appear once a trip is booked',
              ));
    final phoneText = driver?.phone ?? '1900-6868';

    return NoriCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (driver != null)
            DriverIdAvatar(
              key: const Key('img_cus_today_driver_avatar'),
              avatarUrl: driver!.avatarUrl,
              driverName: driver!.name,
              width: 54,
              height: 72,
              borderRadius: 9,
              onTap: () => showDriverIdCardDialog(
                context: context,
                lang: lang,
                driverName: driver!.name,
                driver: driver,
                vehicleLabel: vehicle != null
                    ? '${vehicle!.plate} · ${vehicle!.model} (${vehicle!.colorFor(lang)})'
                    : '',
                onCallDriver: onCallDriver,
              ),
            )
          else
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Color(0xFFDBEAFE),
                shape: BoxShape.circle,
              ),
              child: const Text('🚘', style: TextStyle(fontSize: 20)),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      driverTitle,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (!isStandby)
                      Text(
                        '★${driver?.rating ?? '4.9'}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: NoriTheme.warning,
                        ),
                      ),
                    if (driver != null)
                      NoriBadge(
                        label:
                            '${bi(lang, 'Bằng', '免許', 'Lic')} ${driver!.license}',
                        tone: NoriBadgeTone.neutral,
                      ),
                    statusBadge,
                  ],
                ),
                if (driver != null && driver!.langs.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: driver!.langs
                        .map(
                          (code) => NoriBadge(
                            label: ScrCus005Home._langFlag(code),
                            tone: NoriBadgeTone.teal,
                          ),
                        )
                        .toList(),
                  ),
                ],
                const SizedBox(height: 5),
                Text(
                  vehicleLine,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: NoriTheme.textBody,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '📍 ${bi(lang, 'Lộ trình:', '区間:', 'Route:')} ${booking.routeFor(lang)} (${booking.start}–${booking.end})',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: NoriTheme.textSub,
                  ),
                ),
                if (!isStandby) ...[
                  const SizedBox(height: 6),
                  TripTimeOvertimeStrip(
                    lang: lang,
                    booking: booking,
                  ),
                ],
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: onCallDriver,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '📞 $phoneText',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: NoriTheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const Key('btn_cus_call_driver'),
                      onPressed: onCallDriver,
                      icon: const Icon(Icons.phone_in_talk_outlined, size: 14),
                      label: Text(
                        bi(lang, 'Gọi tài xế', '運転手へ電話', 'Call Driver'),
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3),
                        minimumSize: const Size(0, 28),
                        foregroundColor: NoriTheme.primary,
                        side: const BorderSide(color: NoriTheme.primaryBorder),
                        backgroundColor: NoriTheme.primaryLight,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
