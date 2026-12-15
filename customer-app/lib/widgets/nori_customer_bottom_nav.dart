import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../state/customer_store.dart';

class NoriCustomerBottomNav extends StatelessWidget {
  const NoriCustomerBottomNav({
    super.key,
    required this.activeScreen,
  });

  final CustomerScreenId activeScreen;

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final badgeCount = store.pendingApprovalsBadgeCount;
    final normalizedActive = activeScreen == CustomerScreenId.scrCus007
        ? CustomerScreenId.scrCus008
        : activeScreen;

    final items = <_BottomTabSpec>[
      _BottomTabSpec(
        id: CustomerScreenId.scrCus005,
        emoji: '📍',
        label: bi(lang, 'Hôm nay', '本日・現在地', 'Today'),
      ),
      _BottomTabSpec(
        id: CustomerScreenId.scrCus006,
        emoji: '📅',
        label: bi(lang, 'Đặt xe', '配車予約', 'Book'),
      ),
      _BottomTabSpec(
        id: CustomerScreenId.scrCus009,
        emoji: '💬',
        label: bi(lang, 'Chat dịch', '翻訳チャット', 'Chat'),
        badgeCount: store.unreadChatMessagesCount,
      ),
      _BottomTabSpec(
        id: CustomerScreenId.scrCus008,
        emoji: '✅',
        label: bi(lang, 'Duyệt / Km', '承認・履歴', 'Approve / Km'),
        badgeCount: badgeCount,
      ),
    ];

    return Container(
      decoration: const BoxDecoration(
        color: NoriTheme.surface,
        border: Border(top: BorderSide(color: NoriTheme.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: items.map((item) {
              final isSelected = item.id == normalizedActive;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Material(
                    color: isSelected
                        ? NoriTheme.primaryLight
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      onTap: () => store.navigate(item.id),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 5, horizontal: 2),
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  item.emoji,
                                  style: const TextStyle(
                                      fontSize: 18, height: 1.1),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? NoriTheme.primary
                                        : NoriTheme.textSub,
                                  ),
                                ),
                              ],
                            ),
                            if (item.badgeCount > 0)
                              Positioned(
                                top: -2,
                                right: 12,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minWidth: 17,
                                    minHeight: 16,
                                  ),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: NoriTheme.danger,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${item.badgeCount}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _BottomTabSpec {
  const _BottomTabSpec({
    required this.id,
    required this.emoji,
    required this.label,
    this.badgeCount = 0,
  });

  final CustomerScreenId id;
  final String emoji;
  final String label;
  final int badgeCount;
}
