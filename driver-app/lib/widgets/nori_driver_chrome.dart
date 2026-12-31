import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';
import 'nori_driver_notifications_overlay.dart';

/// Driver App Teal Gradient Header (`#0F766E` → `#0D9488`) matching `.nr-app-header.drv`.
class NoriDriverHeader extends StatelessWidget {
  const NoriDriverHeader({
    super.key,
    required this.store,
    required this.title,
    this.subtitle,
    this.showLogoMark = true,
    this.showLangDropdown = true,
    this.showSettingsButton = false,
    this.trailing,
  });

  final DriverStore store;
  final String title;
  final String? subtitle;
  final bool showLogoMark;
  final bool showLangDropdown;
  final bool showSettingsButton;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: NoriColors.driverHeaderGradient,
        boxShadow: [
          BoxShadow(
            color: Color(0x1F0F172A),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10.5),
          child: Row(
            children: [
              if (showLogoMark) ...[
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: const Color(0x88FFFFFF),
                      width: 1.2,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/logo/app_logo.png',
                    width: 32,
                    height: 32,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xE6FFFFFF),
                          fontSize: 10.8,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 5),
                trailing!,
              ],
              if (!store.isAuthScreen) ...[
                const SizedBox(width: 5),
                NoriDriverNotifBell(store: store),
              ],
              if (showLangDropdown) ...[
                const SizedBox(width: 5),
                NoriLangDropdownPill(store: store, compact: true),
              ],
              if (showSettingsButton) ...[
                const SizedBox(width: 6),
                InkWell(
                  key: const ValueKey('btn_drv_header_settings'),
                  onTap: () => store.navigateTo('SCR_DRV_007'),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    height: store.extraLargeUiMode
                        ? 44
                        : (store.seniorUiMode ? 38 : 32),
                    width: store.extraLargeUiMode
                        ? 44
                        : (store.seniorUiMode ? 38 : 32),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0x2EFFFFFF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0x40FFFFFF),
                      ),
                    ),
                    child: Icon(
                      Icons.settings_rounded,
                      color: Colors.white,
                      size: store.extraLargeUiMode
                          ? 24
                          : (store.seniorUiMode ? 20 : 17.5),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact language dropdown selector matching `.nr-lang-select`.
class NoriLangDropdownPill extends StatelessWidget {
  const NoriLangDropdownPill({
    super.key,
    required this.store,
    this.lightSurface = false,
    this.compact = false,
  });

  final DriverStore store;
  final bool lightSurface;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fgColor = lightSurface ? NoriColors.text : Colors.white;
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: lightSurface ? NoriColors.phoneBg : const Color(0x660F172A),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color:
              lightSurface ? NoriColors.inputBorder : const Color(0x52FFFFFF),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<AppLang>(
          key: const ValueKey('sel_lang_switch'),
          value: store.lang,
          dropdownColor: lightSurface ? Colors.white : const Color(0xFF1E293B),
          iconEnabledColor: fgColor,
          iconSize: 16,
          isDense: true,
          style: TextStyle(
            color: fgColor,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
          items: AppLang.values
              .map(
                (l) => DropdownMenuItem<AppLang>(
                  value: l,
                  child: Text(
                    compact ? '${l.flag} ${l.shortLabel}' : '${l.flag} ${l.label}',
                  ),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) {
              store.setLang(val);
            }
          },
        ),
      ),
    );
  }
}

/// 4-column Driver Bottom Navigation Bar:
/// 1. `SCR_DRV_004`: `📋 Lịch & Khách` / `予定・メモ` / `Trips`
/// 2. `SCR_DRV_005`: `🛣️ Chuyến & Km` / `運行・距離` / `Run & Km`
/// 3. `SCR_DRV_008`: `📍 Check-in` / `出勤確認` / `Check-in` (Menu #3 right after Chuyến & Km)
/// 4. `SCR_DRV_006`: `💬 Chat dịch` / `翻訳チャット` / `Chat`
/// Active state uses `#0D9488` on `#F0FDFA` (`NoriColors.teal` on `NoriColors.tealLight`).
class NoriDriverBottomNav extends StatelessWidget {
  const NoriDriverBottomNav({
    super.key,
    required this.store,
  });

  final DriverStore store;

  @override
  Widget build(BuildContext context) {
    final activeId = store.currentScreenId;
    final isSenior = store.seniorUiMode;
    final isXl = store.extraLargeUiMode;
    final items = [
      (
        'SCR_DRV_004',
        '📋',
        store.bi('Lịch & Khách', '予定・メモ', 'Trips'),
      ),
      (
        'SCR_DRV_005',
        '🛣️',
        store.bi('Chuyến & Km', '運行・距離', 'Run & Km'),
      ),
      (
        'SCR_DRV_008',
        '📍',
        store.bi('Check-in', '出勤確認', 'Check-in'),
      ),
      (
        'SCR_DRV_006',
        '💬',
        store.bi('Chat dịch', '翻訳チャット', 'Chat'),
      ),
    ];

    return Container(
      decoration: const BoxDecoration(
        color: NoriColors.surface,
        border: Border(top: BorderSide(color: NoriColors.border)),
      ),
      padding: EdgeInsets.fromLTRB(
        6,
        isXl ? 10 : (isSenior ? 8 : 6),
        6,
        isXl ? 12 : (isSenior ? 10 : 8),
      ),
      child: Row(
        children: items.map((item) {
          final id = item.$1;
          final ico = item.$2;
          final label = item.$3;
          final isActive = activeId == id;
          final badgeCount =
              id == 'SCR_DRV_006' ? store.unreadChatMessagesCount : 0;
          final showMissingCheckInDot =
              id == 'SCR_DRV_008' && !store.hasCheckedInToday;

          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: InkWell(
                key: ValueKey('drv_tab_$id'),
                onTap: () => store.navigateTo(id),
                borderRadius: BorderRadius.circular(
                  isXl ? 12 : (isSenior ? 10 : 8),
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: EdgeInsets.symmetric(
                    vertical: isXl ? 11 : (isSenior ? 9 : 5),
                    horizontal: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isActive ? NoriColors.tealLight : Colors.transparent,
                    borderRadius: BorderRadius.circular(
                      isXl ? 12 : (isSenior ? 10 : 8),
                    ),
                    border: isSenior && isActive
                        ? Border.all(
                            color: NoriColors.teal,
                            width: isXl ? 1.8 : 1.4,
                          )
                        : null,
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ico,
                            style: TextStyle(
                              fontSize: isXl ? 24 : (isSenior ? 20 : 17),
                              height: 1.15,
                            ),
                          ),
                          SizedBox(height: isXl ? 4 : (isSenior ? 3 : 2)),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isXl ? 12.2 : (isSenior ? 11.8 : 10.8),
                              fontWeight: isSenior || isActive
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: isActive
                                  ? NoriColors.teal
                                  : NoriColors.textSub,
                            ),
                          ),
                        ],
                      ),
                      if (showMissingCheckInDot)
                        Positioned(
                          top: -2,
                          right: 8,
                          child: Container(
                            constraints: const BoxConstraints(
                              minWidth: 16,
                              minHeight: 15,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 3.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: NoriColors.danger,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              '!',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      if (badgeCount > 0)
                        Positioned(
                          top: -2,
                          right: 8,
                          child: Container(
                            constraints: const BoxConstraints(
                              minWidth: 17,
                              minHeight: 16,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: NoriColors.danger,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              badgeCount > 99 ? '99+' : '$badgeCount',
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
          );
        }).toList(),
      ),
    );
  }
}
