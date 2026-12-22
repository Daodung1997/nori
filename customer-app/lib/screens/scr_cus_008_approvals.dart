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

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final isManagerR03 = store.currentUser.role == 'R03';
    final isIndR05 = store.currentUser.role == 'R05';
    final userComp = store.currentUser.companyCode.trim().toUpperCase();
    final memberReqs = isIndR05
        ? const <MemberRequest>[]
        : store.memberRequests
            .where(
              (m) => userComp.isEmpty || m.companyCode.toUpperCase() == userComp,
            )
            .toList();
    final pendMem = store.pendingMemberRequestsCount;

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
                      'Nhân viên doanh nghiệp (${store.currentUser.role})',
                      '法人社員 (${store.currentUser.role})',
                      'Corporate Staff (${store.currentUser.role})',
                    ),
          title: bi(
            lang,
            '✅ Duyệt Thành viên & Đối soát Km',
            '✅ 社員アカウント承認・距離履歴',
            '✅ Member Approvals & Mileage',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NoriHeaderActionBtn(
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
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: const BoxDecoration(
            color: NoriTheme.surface,
            border: Border(bottom: BorderSide(color: NoriTheme.border)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                bi(
                  lang,
                  '👤 Duyệt đăng ký tài khoản nhân viên cùng công ty',
                  '👤 同一企業の社員アカウント登録承認',
                  '👤 Company Member Account Registrations',
                ),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: NoriTheme.primary,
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
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: memberReqs.isEmpty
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
                                        height: 36,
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
                                        height: 36,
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
                    }).toList(),
            ),
          ),
        ),
      ],
    );
  }
}
