import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../state/customer_store.dart';
import 'nori_notifications_overlay.dart';

class NoriAppHeader extends StatelessWidget {
  const NoriAppHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.showLogoMark = true,
    this.showLangDropdown = true,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final bool showLogoMark;
  final bool showLangDropdown;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final isNarrow = MediaQuery.sizeOf(context).width < 390;
    final logoSize = isNarrow ? 26.0 : 32.0;
    final gap = isNarrow ? 4.0 : 6.0;
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: NoriTheme.appHeaderGradient,
        boxShadow: [
          BoxShadow(
            color: Color(0x260F172A),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isNarrow ? 11 : 16,
            vertical: 11,
          ),
          child: Row(
            children: [
              if (showLogoMark) ...[
                Container(
                  width: logoSize,
                  height: logoSize,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(isNarrow ? 7 : 9),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.55),
                      width: 1.2,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/logo/app_logo.png',
                    width: logoSize,
                    height: logoSize,
                    fit: BoxFit.cover,
                  ),
                ),
                SizedBox(width: isNarrow ? 6 : 9),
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
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.88),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: isNarrow ? 14 : 15.5,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              if (!store.currentScreen.isAuth) ...[
                SizedBox(width: gap),
                const NoriHeaderNotifBell(),
              ],
              if (showLangDropdown) ...[
                SizedBox(width: gap),
                NoriLangPillDropdown(
                  key: const Key('sel_cus_header_lang'),
                  currentLang: store.lang,
                  onSelected: store.setLang,
                  compact: true,
                ),
              ],
              if (trailing != null) ...[
                SizedBox(width: isNarrow ? 4 : 8),
                Flexible(flex: 0, child: trailing!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class NoriHeaderActionBtn extends StatelessWidget {
  const NoriHeaderActionBtn({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < 390;
    return Material(
      color: Colors.white.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isNarrow ? 7 : 10,
            vertical: 6,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontSize: isNarrow ? 11.5 : 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class NoriLangPillDropdown extends StatelessWidget {
  const NoriLangPillDropdown({
    super.key,
    required this.currentLang,
    required this.onSelected,
    this.compact = false,
    this.lightSurface = false,
  });

  final AppLang currentLang;
  final ValueChanged<AppLang> onSelected;
  final bool compact;
  final bool lightSurface;

  @override
  Widget build(BuildContext context) {
    final fgColor = lightSurface ? NoriTheme.text : Colors.white;
    return PopupMenuButton<AppLang>(
      tooltip: 'Language',
      onSelected: onSelected,
      itemBuilder: (context) => AppLang.values
          .map(
            (l) => PopupMenuItem<AppLang>(
              value: l,
              child: Row(
                children: [
                  Text(l.flag, style: const TextStyle(fontSize: 15)),
                  const SizedBox(width: 8),
                  Text(
                    l.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: l == currentLang
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: l == currentLang
                          ? NoriTheme.primary
                          : NoriTheme.text,
                    ),
                  ),
                  if (l == currentLang) ...[
                    const Spacer(),
                    const Icon(Icons.check, size: 16, color: NoriTheme.primary),
                  ],
                ],
              ),
            ),
          )
          .toList(),
      child: Container(
        height: compact ? 26 : 30,
        padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
        decoration: BoxDecoration(
          color: lightSurface
              ? NoriTheme.surfaceMuted
              : const Color(0xFF0F172A).withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: lightSurface
                ? NoriTheme.inputBorder
                : Colors.white.withValues(alpha: 0.34),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              compact
                  ? '${currentLang.flag} ${currentLang.shortCode}'
                  : currentLang.fullLabel,
              style: TextStyle(
                color: fgColor,
                fontSize: compact ? 11.5 : 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 15,
              color: fgColor,
            ),
          ],
        ),
      ),
    );
  }
}
