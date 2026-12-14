import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../state/customer_store.dart';

Future<void> showCustomerHubSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NoriTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => const ScrCusHubSheet(),
  );
}

class ScrCusHubSheet extends StatelessWidget {
  const ScrCusHubSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final current = store.currentScreen;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (context, scrollController) {
        return Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: NoriTheme.primaryLight,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: NoriTheme.primaryBorder),
                    ),
                    child: const Text(
                      'N',
                      style: TextStyle(
                        color: NoriTheme.primaryDark,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bi(
                            lang,
                            'NORI · Danh mục 10 Màn hình Khách hàng',
                            'NORI · 顧客アプリ全10画面一覧 (Hub)',
                            'NORI · Customer App 10-Screen Hub',
                          ),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${store.currentUser.name} (${store.currentUser.role})',
                          style: const TextStyle(
                            fontSize: 12,
                            color: NoriTheme.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      store.resetDemoData();
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.refresh, size: 16),
                    label: Text(
                      bi(lang, 'Reset', '初期化', 'Reset'),
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                padding: const EdgeInsets.all(14),
                itemCount: CustomerScreenId.values.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final scr = CustomerScreenId.values[index];
                  final isSelected = scr == current;
                  return Material(
                    color: isSelected
                        ? NoriTheme.primaryLight
                        : NoriTheme.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      onTap: () {
                        store.navigate(scr);
                        Navigator.of(context).pop();
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? NoriTheme.primary
                                : NoriTheme.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? NoriTheme.primary
                                    : (scr.isAuth
                                        ? NoriTheme.primaryDark
                                        : NoriTheme.accent),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                scr.code,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    scr.title(lang),
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: isSelected
                                          ? NoriTheme.primaryDark
                                          : NoriTheme.text,
                                    ),
                                  ),
                                  Text(
                                    scr.isAuth
                                        ? bi(
                                            lang,
                                            'Luồng Xác thực & Bảo mật',
                                            '認証・セキュリティフロー',
                                            'Auth & Security Flow',
                                          )
                                        : bi(
                                            lang,
                                            'Nghiệp vụ Khách hàng',
                                            '顧客アプリ本編',
                                            'Customer App Main Flow',
                                          ),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: NoriTheme.textSub,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              isSelected
                                  ? Icons.check_circle
                                  : Icons.chevron_right_rounded,
                              color: isSelected
                                  ? NoriTheme.primary
                                  : NoriTheme.textSub,
                              size: 20,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
