import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/models.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';

class ScrCus008Approvals extends StatelessWidget {
  const ScrCus008Approvals({super.key});

  static ({String label, NoriBadgeTone tone}) _reqStatusBadge(
    AppLang lang,
    String status,
  ) {
    switch (status.toLowerCase()) {
      case 'pending_corp':
        return (
          label: bi(lang, 'Chờ quản lý duyệt', '承認待ち', 'Pending Approval'),
          tone: NoriBadgeTone.warn,
        );
      case 'rejected':
        return (
          label: bi(lang, 'Đã từ chối', '却下', 'Rejected'),
          tone: NoriBadgeTone.danger,
        );
      case 'draft':
      case 'unassigned':
        return (
          label: bi(lang, 'Đã duyệt · Chờ xếp xe', '承認済・配車待ち', 'Approved · Queued'),
          tone: NoriBadgeTone.info,
        );
      default:
        return (
          label: bi(lang, 'Đã điều phối', '配車確定', 'Confirmed'),
          tone: NoriBadgeTone.ok,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final isManagerR03 = store.currentUser.role == 'R03';
    final isIndR05 = store.currentUser.role == 'R05';
    final userComp = store.currentUser.companyCode.trim().toUpperCase();

    // R03 Corporate Manager sees strictly PENDING company member & booking approval queues
    // so approved/rejected items disappear immediately after decision instead of lingering in the list.
    final corpBookingReqs =
        isManagerR03 ? store.managerCorporateBookingRequests : const <Booking>[];
    final ownBookingReqs =
        !isManagerR03 ? store.mySubmittedBookingRequests : const <Booking>[];
    final memberReqs = isManagerR03
        ? store.memberRequests
            .where(
              (m) =>
                  m.status == 'pending' &&
                  (userComp.isEmpty ||
                      m.companyCode.toUpperCase() == userComp),
            )
            .toList()
        : const <MemberRequest>[];

    final pendCorpTrips = corpBookingReqs.length;
    final pendMem = memberReqs.length;

    final curYm = store.today.length >= 7
        ? store.today.substring(0, 7)
        : '2026-12';
    final myMonthTrips = store.personalBookingsForMonth(curYm);
    final myMonthLogs = store.personalMileageLogsForMonth(curYm);
    final myMonthKm = myMonthLogs.isNotEmpty
        ? myMonthLogs.fold<double>(0, (s, m) => s + m.roundedKm)
        : myMonthTrips
            .where((b) => !const {
                  'pending_corp',
                  'draft',
                  'unassigned',
                  'rejected',
                }.contains(b.status))
            .fold<double>(0, (s, b) => s + b.kmToday);

    return Column(
      children: [
        NoriAppHeader(
          subtitle: isManagerR03
              ? bi(
                  lang,
                  'Quản lý doanh nghiệp (R03)',
                  '法人管理者 (R03)',
                  'Corporate Manager (R03)',
                )
              : isIndR05
                  ? bi(
                      lang,
                      'Khách hàng cá nhân (R05)',
                      '個人顧客 (R05)',
                      'Individual Customer (R05)',
                    )
                  : bi(
                      lang,
                      'Nhân viên doanh nghiệp (${store.currentUser.name})',
                      '法人社員 (${store.currentUser.name})',
                      'Corporate Staff (${store.currentUser.name})',
                    ),
          title: isManagerR03
              ? bi(
                  lang,
                  '✅ Duyệt Chuyến · Thành viên & Km',
                  '✅ 乗車申請・社員承認・距離',
                  '✅ Trip & Member Approvals',
                )
              : bi(
                  lang,
                  '📏 Thống kê Chuyến & Yêu cầu của tôi',
                  '📏 マイ乗車統計・申請状況',
                  '📏 My Trips & Request Status',
                ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NoriHeaderActionBtn(
                key: const Key('btn_cus_open_personal_km'),
                label: MediaQuery.sizeOf(context).width < 390
                    ? bi(lang, '📏 Km', '📏 距離', '📏 Km')
                    : bi(lang, '📏 Xem Km', '📏 距離履歴', '📏 Mileage'),
                onTap: () => store.navigate(CustomerScreenId.scrCus007),
              ),
              const SizedBox(width: 4),
              NoriHeaderActionBtn(
                label: '⚙️',
                onTap: () => store.navigate(CustomerScreenId.scrCus010),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 0. Personal Trip & Km Quick Summary Card (Always strictly individual!)
                NoriCard(
                  key: const Key('crd_cus_personal_km_summary'),
                  leftAccentColor: NoriTheme.primary,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '👤 ${bi(lang, 'Thống kê cá nhân tháng $curYm', '$curYm のマイ利用実績', 'My $curYm Personal Summary')} · ${store.currentUser.name}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: NoriTheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '🚘 ${myMonthTrips.length} ${bi(lang, 'chuyến cá nhân', '件のマイ乗車', 'personal trips')} · 📏 ${myMonthKm.toStringAsFixed(0)} km',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.text,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        height: 36,
                        child: OutlinedButton.icon(
                          key: const Key('btn_cus_goto_scr007'),
                          onPressed: () =>
                              store.navigate(CustomerScreenId.scrCus007),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: NoriTheme.primary,
                            side: const BorderSide(
                                color: NoriTheme.primaryBorder),
                          ),
                          icon: const Icon(Icons.insights_rounded, size: 17),
                          label: Text(
                            bi(
                              lang,
                              'Xem chi tiết Lịch sử Chuyến & Km của tôi',
                              'マイ乗車履歴・走行距離の詳細を見る',
                              'View My Detailed Trip & Mileage History',
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // ==========================================================
                // MODE A: R03 CORPORATE MANAGER APPROVAL QUEUES
                // ==========================================================
                if (isManagerR03) ...[
                  // A1. Corporate Employee Trip Approval Queue (`PENDING_CORP`)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '🚘 ${bi(lang, 'Duyệt yêu cầu chuyến xe nhân viên', '社員の配車リクエスト承認', 'Employee Trip Requests')}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: NoriTheme.text,
                          ),
                        ),
                      ),
                      if (pendCorpTrips > 0)
                        NoriBadge(
                          label: bi(
                            lang,
                            '$pendCorpTrips chờ duyệt',
                            '$pendCorpTrips 件承認待ち',
                            '$pendCorpTrips pending',
                          ),
                          tone: NoriBadgeTone.warn,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (corpBookingReqs.isEmpty)
                    NoriCard(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          bi(
                            lang,
                            'Hiện không có yêu cầu đặt chuyến nào từ nhân viên cần phê duyệt.',
                            '現在承認待ちの社員配車リクエストはありません。',
                            'No employee trip requests awaiting approval.',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: NoriTheme.textSub,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final b in corpBookingReqs)
                      Builder(
                        builder: (_) {
                          final isPending = b.status == 'pending_corp';
                          final badge = _reqStatusBadge(lang, b.status);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: NoriCard(
                              key: Key('crd_corp_trip_approval_${b.id}'),
                              leftAccentColor: isPending
                                  ? NoriTheme.warning
                                  : NoriTheme.success,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '👤 ${b.passenger} · #${b.bookingNo.isNotEmpty ? b.bookingNo : b.id}',
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      NoriBadge(
                                        label: badge.label,
                                        tone: badge.tone,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '📅 ${b.date} (${b.start}–${b.end}) · ${b.deptFor(lang)}',
                                    style: const TextStyle(
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w600,
                                      color: NoriTheme.textBody,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '📍 ${b.routeFor(lang)}',
                                    style: const TextStyle(
                                      fontSize: 12.2,
                                      color: NoriTheme.textSub,
                                    ),
                                  ),
                                  if (isPending) ...[
                                    const SizedBox(height: 10),
                                    Builder(
                                      builder: (_) {
                                        final isBusy =
                                            store.isApprovalSubmitting(b.id);
                                        return Row(
                                          children: [
                                            Expanded(
                                              child: SizedBox(
                                                height: 36,
                                                child: ElevatedButton(
                                                  key: Key(
                                                      'btn_approve_corp_trip_${b.id}'),
                                                  onPressed: isBusy
                                                      ? null
                                                      : () => store
                                                          .updateSharedBookingStatus(
                                                            b.id,
                                                            'confirmed',
                                                          ),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        NoriTheme.primary,
                                                    foregroundColor:
                                                        Colors.white,
                                                    elevation: 0,
                                                    shape:
                                                        RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    isBusy
                                                        ? '⏳ ${bi(lang, 'Đang xử lý...', '処理中...', 'Processing...')}'
                                                        : '✔ ${bi(lang, 'Phê duyệt chuyến', '承認する', 'Approve Trip')}',
                                                    style: const TextStyle(
                                                      fontSize: 12.2,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: SizedBox(
                                                height: 36,
                                                child: OutlinedButton(
                                                  key: Key(
                                                      'btn_reject_corp_trip_${b.id}'),
                                                  onPressed: isBusy
                                                      ? null
                                                      : () => store
                                                          .updateSharedBookingStatus(
                                                            b.id,
                                                            'rejected',
                                                          ),
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    foregroundColor:
                                                        NoriTheme.danger,
                                                    side: const BorderSide(
                                                        color:
                                                            NoriTheme.danger),
                                                    shape:
                                                        RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    '✕ ${bi(lang, 'Từ chối', '却下', 'Reject')}',
                                                    style: const TextStyle(
                                                      fontSize: 12.2,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),

                  const SizedBox(height: 8),

                  // A2. Corporate Member Account Registration Approvals
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '👤 ${bi(lang, 'Duyệt đăng ký tài khoản nhân viên mới', '新規社員アカウント登録承認', 'New Member Account Registrations')}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: NoriTheme.text,
                          ),
                        ),
                      ),
                      if (pendMem > 0)
                        NoriBadge(
                          label: bi(
                            lang,
                            '$pendMem chờ duyệt',
                            '$pendMem 件承認待ち',
                            '$pendMem pending',
                          ),
                          tone: NoriBadgeTone.warn,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (memberReqs.isEmpty)
                    NoriCard(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          bi(
                            lang,
                            'Chưa có yêu cầu đăng ký tài khoản nhân viên nào.',
                            '社員アカウント登録申請はまだありません。',
                            'No corporate member registration requests yet.',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: NoriTheme.textSub,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final m in memberReqs)
                      Builder(
                        builder: (_) {
                          final isPending = m.status == 'pending';
                          final isApproved = m.status == 'approved';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: NoriCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '👤 ${m.name}',
                                          style: const TextStyle(
                                            fontSize: 13.8,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      NoriBadge(
                                        label: isPending
                                            ? bi(lang, 'Chờ duyệt', '承認待ち',
                                                'Pending')
                                            : (isApproved
                                                ? bi(lang, 'Đã phê duyệt',
                                                    '承認済', 'Approved')
                                                : bi(lang, 'Đã từ chối', '却下',
                                                    'Rejected')),
                                        tone: isPending
                                            ? NoriBadgeTone.warn
                                            : (isApproved
                                                ? NoriBadgeTone.ok
                                                : NoriBadgeTone.danger),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '🏢 ${m.companyCode} · ${m.deptFor(lang)}',
                                    style: const TextStyle(
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w600,
                                      color: NoriTheme.textBody,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '📱 ${m.phone} · ✉️ ${m.email}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: NoriTheme.textSub,
                                    ),
                                  ),
                                  if (isPending) ...[
                                    const SizedBox(height: 10),
                                    Builder(
                                      builder: (_) {
                                        final isBusy =
                                            store.isApprovalSubmitting(m.id);
                                        return Row(
                                          children: [
                                            Expanded(
                                              child: SizedBox(
                                                height: 36,
                                                child: ElevatedButton(
                                                  key: Key(
                                                      'btn_approve_member_${m.id}'),
                                                  onPressed: isBusy
                                                      ? null
                                                      : () => store
                                                          .updateMemberRequestStatus(
                                                            m.id,
                                                            'approved',
                                                          ),
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        NoriTheme.primary,
                                                    foregroundColor:
                                                        Colors.white,
                                                    elevation: 0,
                                                    shape:
                                                        RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    isBusy
                                                        ? '⏳ ${bi(lang, 'Đang xử lý...', '処理中...', 'Processing...')}'
                                                        : '✔ ${bi(lang, 'Phê duyệt', '承認する', 'Approve')}',
                                                    style: const TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: SizedBox(
                                                height: 36,
                                                child: OutlinedButton(
                                                  key: Key(
                                                      'btn_reject_member_${m.id}'),
                                                  onPressed: isBusy
                                                      ? null
                                                      : () => store
                                                          .updateMemberRequestStatus(
                                                            m.id,
                                                            'rejected',
                                                          ),
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    foregroundColor:
                                                        NoriTheme.danger,
                                                    side: const BorderSide(
                                                        color:
                                                            NoriTheme.danger),
                                                    shape:
                                                        RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    '✕ ${bi(lang, 'Từ chối', '却下', 'Reject')}',
                                                    style: const TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                ]
                // ==========================================================
                // MODE B: R04 / R05 PERSONAL REQUESTS ONLY (NO COLLEAGUE DATA)
                // ==========================================================
                else ...[
                  Text(
                    '📋 ${bi(lang, 'Yêu cầu đặt chuyến cá nhân của tôi', 'マイ配車申請ステータス', 'My Personal Trip Requests')}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: NoriTheme.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (ownBookingReqs.isEmpty)
                    NoriCard(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 16,
                          horizontal: 8,
                        ),
                        child: Text(
                          bi(
                            lang,
                            'Tài khoản của bạn hiện không có yêu cầu đặt chuyến nào đang chờ phê duyệt. Danh sách duyệt của công ty chỉ hiển thị trên tài khoản Quản lý (R03).',
                            '現在承認待ちのマイ申請はありません。社内の承認一覧は法人管理者（R03）アカウントにのみ表示されます。',
                            'You have no pending personal trip requests. Company approval queues are strictly visible to Corporate Managers (R03) only.',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: NoriTheme.textSub,
                            height: 1.45,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final b in ownBookingReqs)
                      Builder(
                        builder: (_) {
                          final badge = _reqStatusBadge(lang, b.status);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: NoriCard(
                              key: Key('crd_own_trip_req_${b.id}'),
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
                                            fontSize: 13.2,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      NoriBadge(
                                        label: badge.label,
                                        tone: badge.tone,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '📍 ${b.routeFor(lang)}',
                                    style: const TextStyle(
                                      fontSize: 12.3,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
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
        ),
      ],
    );
  }
}
