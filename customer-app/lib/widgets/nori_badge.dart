import 'package:flutter/material.dart';
import '../core/theme/nori_theme.dart';

enum NoriBadgeTone { neutral, ok, info, teal, warn, danger }

class NoriBadge extends StatelessWidget {
  const NoriBadge({
    super.key,
    required this.label,
    this.tone = NoriBadgeTone.neutral,
    this.trailing,
  });

  final String label;
  final NoriBadgeTone tone;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    switch (tone) {
      case NoriBadgeTone.ok:
        bg = NoriTheme.successLight;
        fg = NoriTheme.successDark;
      case NoriBadgeTone.info:
        bg = NoriTheme.primaryLight;
        fg = NoriTheme.primary;
      case NoriBadgeTone.teal:
        bg = NoriTheme.accentBadgeBg;
        fg = NoriTheme.accentDark;
      case NoriBadgeTone.warn:
        bg = NoriTheme.warningLight;
        fg = NoriTheme.warningDark;
      case NoriBadgeTone.danger:
        bg = NoriTheme.dangerLight;
        fg = NoriTheme.dangerDark;
      case NoriBadgeTone.neutral:
        bg = NoriTheme.pillBg;
        fg = const Color(0xFF475569);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 4),
            trailing!,
          ],
        ],
      ),
    );
  }
}

enum NoriAlertTone { error, warn, info, ok }

class NoriAlert extends StatelessWidget {
  const NoriAlert({
    super.key,
    required this.text,
    this.title,
    this.tone = NoriAlertTone.info,
    this.action,
  });

  final String text;
  final String? title;
  final NoriAlertTone tone;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    Color borderColor;
    switch (tone) {
      case NoriAlertTone.error:
        bg = NoriTheme.dangerLight;
        fg = const Color(0xFF991B1B);
        borderColor = NoriTheme.dangerBorder;
      case NoriAlertTone.warn:
        bg = NoriTheme.warningAlertBg;
        fg = const Color(0xFF92400E);
        borderColor = NoriTheme.warningBorder;
      case NoriAlertTone.info:
        bg = NoriTheme.primaryLight;
        fg = const Color(0xFF1E40AF);
        borderColor = NoriTheme.primaryBorder;
      case NoriAlertTone.ok:
        bg = NoriTheme.successLight;
        fg = const Color(0xFF166534);
        borderColor = NoriTheme.successBorder;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null && title!.isNotEmpty) ...[
            Text(
              title!,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: fg,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 8),
            action!,
          ],
        ],
      ),
    );
  }
}
