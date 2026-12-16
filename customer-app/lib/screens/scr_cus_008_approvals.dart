import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/models.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';

class ScrCus008Approvals extends StatefulWidget {
  const ScrCus008Approvals({super.key});

  @override
  State<ScrCus008Approvals> createState() => _ScrCus008ApprovalsState();
}

class _ScrCus008ApprovalsState extends State<ScrCus008Approvals> {
  String _activeTab = 'mem'; // 'mem' | 'bk'

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final isManagerR03 = store.currentUser.role == 'R03';
    final isIndR05 = store.currentUser.role == 'R05';
    final userComp = store.currentUser.companyCode.trim().toUpperCase();
    final myContractIds = store.contracts
        .where((c) => userComp.isEmpty || c.code.toUpperCase() == userComp)
        .map((c) => c.id)
        .toSet();
    final memberReqs = isIndR05
        ? const <MemberRequest>[]
        : store.memberRequests
            .where(
              (m) => userComp.isEmpty || m.companyCode.toUpperCase() == userComp,
            )
            .toList();
    final sharedBookings = isIndR05
        ? const <Booking>[]
        : store.bookings
            .where((b) =>
                b.type == 'shared' &&
                (myContractIds.isEmpty ||
                    b.cusId.isEmpty ||
                    myContractIds.contains(b.cusId)) &&
                (isManagerR03 ||
                    (b.userId.isNotEmpty && b.userId == store.currentUser.id) ||
                    b.passenger == store.currentUser.name))
            .toList();

    final pendMem = store.pendingMemberRequestsCount;
    final pendBk = store.pendingSharedBookingsCount;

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
                      'Nhân viên doanh nghiệp (${store.currentUser.role} · Chỉ xem)',
                      '法人社員 (${store.currentUser.role} · 閲覧のみ)',
                      'Corporate Staff (${store.currentUser.role} · View Only)',
                    ),
          title: bi(
            lang,
            '✅ Duyệt Xe chung Phòng ban',
            '✅ 部署メンバー＆共有車両承認',
            '✅ Shared Vehicle & Member Approval',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NoriHeaderActionBtn(
                label: bi(lang, '📏 Xem Km', '📏 距離履歴', '📏 Mileage'),
                onTap: () => store.navigate(CustomerScreenId.scrCus007),
              ),
              const SizedBox(width: 6),
              NoriHeaderActionBtn(
                label: '⚙️',
                onTap: () => store.navigate(CustomerScreenId.scrCus010),
              ),
            ],
          ),
        ),

        // Top 2-Tab Bar
        Container(
          color: NoriTheme.surface,
          child: Row(
            children: [
              Expanded(
                child: _ApprovalTabButton(
                  label: bi(
                    lang,
                    '👤 Duyệt ĐK Tài khoản',
                    '👤 メンバー登録承認',
                    '👤 Member Approvals',
                  ),
                  badgeCount: pendMem,
                  isActive: _activeTab == 'mem',
                  onTap: () => setState(() => _activeTab = 'mem'),
                ),
              ),
              Expanded(
                child: _ApprovalTabButton(
                  label: bi(
                    lang,
                    '📅 Duyệt Lịch xe chung',
                    '📅 共有車両の予約承認',
                    '📅 Shared Car Bookings',
                  ),
                  badgeCount: pendBk,
                  isActive: _activeTab == 'bk',
                  onTap: () => setState(() => _activeTab = 'bk'),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),

        // Tab Body
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _activeTab == 'mem'
                  ? (memberReqs.isEmpty
                      ? [
                          NoriCard(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 18,
                                horizontal: 8,
                              ),
                              child: Column(
                                children: [
                                  const Text(
                                    '👤',
                                    style: TextStyle(fontSize: 28),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    isIndR05
                                        ? bi(
                                            lang,
                                            'Tài khoản Khách lẻ (R05) không có danh sách duyệt thành viên doanh nghiệp.',
                                            '個人顧客（R05）には法人メンバー承認リストはありません。',
                                            'Individual accounts (R05) do not have corporate member approvals.',
                                          )
                                        : bi(
                                            lang,
                                            'Chưa có yêu cầu đăng ký tài khoản nhân viên nào.',
                                            '社員アカウント登録申請はまだありません。',
                                            'No corporate member registration requests yet.',
                                          ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: NoriTheme.textSub,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ]
                      : memberReqs.map((m) {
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
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  NoriBadge(
                                    label: isPending
                                        ? bi(
                                            lang,
                                            'Chờ duyệt',
                                            '承認待ち',
                                            'Pending',
                                          )
                                        : (isApproved
                                            ? bi(
                                                lang,
                                                'Đã phê duyệt',
                                                '承認済',
                                                'Approved',
                                              )
                                            : bi(
                                                lang,
                                                'Đã từ chối',
                                                '却下',
                                                'Rejected',
                                              )),
                                    tone: isPending
                                        ? NoriBadgeTone.warn
                                        : (isApproved
                                            ? NoriBadgeTone.ok
                                            : NoriBadgeTone.danger),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                '🏢 ${m.companyCode} · ${m.deptFor(lang)}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: NoriTheme.textBody,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '📱 ${m.phone} · ✉️ ${m.email}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: NoriTheme.textSub,
                                ),
                              ),
                              if (isPending && isManagerR03) ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 34,
                                        child: ElevatedButton(
                                          onPressed: () => store
                                              .updateMemberRequestStatus(
                                            m.id,
                                            'approved',
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: NoriTheme.primary,
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          child: Text(
                                            '✔ ${bi(lang, 'Phê duyệt', '承認する', 'Approve')}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: SizedBox(
                                        height: 34,
                                        child: OutlinedButton(
                                          onPressed: () => store
                                              .updateMemberRequestStatus(
                                            m.id,
                                            'rejected',
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: NoriTheme.danger,
                                            side: const BorderSide(
                                                color: NoriTheme.danger),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          child: Text(
                                            '✕ ${bi(lang, 'Từ chối', '却下', 'Reject')}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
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
                      );
                    }).toList())
                  : (sharedBookings.isEmpty
                      ? [
                          NoriCard(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 18,
                                horizontal: 8,
                              ),
                              child: Column(
                                children: [
                                  const Text(
                                    '📅',
                                    style: TextStyle(fontSize: 28),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    isIndR05
                                        ? bi(
                                            lang,
                                            'Tài khoản Khách lẻ (R05) không sử dụng hợp đồng Xe chung phòng ban.',
                                            '個人顧客（R05）には部署共有車両の承認対象はありません。',
                                            'Individual accounts (R05) do not use corporate shared-car approvals.',
                                          )
                                        : bi(
                                            lang,
                                            'Chưa có yêu cầu đặt xe chung phòng ban nào.',
                                            '共有車両の利用予約申請はまだありません。',
                                            'No shared-car booking requests yet.',
                                          ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: NoriTheme.textSub,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ]
                      : sharedBookings.map((b) {
                      final isPending = b.status == 'pending_corp';
                      final isConfirmed =
                          b.status == 'confirmed' || b.status == 'draft';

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
                                      '📅 ${b.date} (${b.start}–${b.end})',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  NoriBadge(
                                    label: isPending
                                        ? bi(
                                            lang,
                                            'Chờ duyệt lịch',
                                            '承認待ち',
                                            'Pending Approval',
                                          )
                                        : (isConfirmed
                                            ? bi(
                                                lang,
                                                'Đã duyệt chạy',
                                                '配車確定',
                                                'Approved',
                                              )
                                            : bi(
                                                lang,
                                                'Từ chối',
                                                '却下',
                                                'Rejected',
                                              )),
                                    tone: isPending
                                        ? NoriBadgeTone.warn
                                        : (isConfirmed
                                            ? NoriBadgeTone.ok
                                            : NoriBadgeTone.danger),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                '👤 ${b.passenger} · ${b.deptFor(lang)}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '📍 ${b.routeFor(lang)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: NoriTheme.textSub,
                                ),
                              ),
                              if (isPending && isManagerR03) ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 34,
                                        child: ElevatedButton(
                                          onPressed: () => store
                                              .updateSharedBookingStatus(
                                            b.id,
                                            'confirmed',
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: NoriTheme.primary,
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          child: Text(
                                            '✔ ${bi(lang, 'Duyệt cho mượn xe', '利用を承認', 'Approve Car')}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: SizedBox(
                                        height: 34,
                                        child: OutlinedButton(
                                          onPressed: () => store
                                              .updateSharedBookingStatus(
                                            b.id,
                                            'rejected',
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: NoriTheme.danger,
                                            side: const BorderSide(
                                                color: NoriTheme.danger),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          child: Text(
                                            '✕ ${bi(lang, 'Từ chối', '却下', 'Reject')}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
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
                      );
                    }).toList()),
            ),
          ),
        ),
      ],
    );
  }
}

class _ApprovalTabButton extends StatelessWidget {
  const _ApprovalTabButton({
    required this.label,
    required this.badgeCount,
    required this.isActive,
    required this.onTap,
  });

  final String label;
  final int badgeCount;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isActive ? NoriTheme.primary : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                  color: isActive ? NoriTheme.primary : NoriTheme.textSub,
                ),
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: NoriTheme.danger,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$badgeCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
