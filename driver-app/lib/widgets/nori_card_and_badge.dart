import 'package:flutter/material.dart';

import '../core/theme/nori_driver_theme.dart';

enum NoriBadgeTone { neutral, ok, info, teal, warn, danger }

class NoriBadge extends StatelessWidget {
  const NoriBadge({
    super.key,
    required this.label,
    this.tone = NoriBadgeTone.neutral,
    this.fontSize = 11.5,
  });

  final String label;
  final NoriBadgeTone tone;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      NoriBadgeTone.ok => (NoriColors.successLight, NoriColors.successDark),
      NoriBadgeTone.info => (NoriColors.primaryLight, NoriColors.primary),
      NoriBadgeTone.teal => (NoriColors.tealBadgeBg, NoriColors.tealDark),
      NoriBadgeTone.warn => (NoriColors.warningLight, NoriColors.warningDark),
      NoriBadgeTone.danger => (NoriColors.dangerLight, NoriColors.dangerDark),
      NoriBadgeTone.neutral => (NoriColors.surfaceMuted, NoriColors.textMuted),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          height: 1.2,
        ),
      ),
    );
  }
}

class NoriCard extends StatelessWidget {
  const NoriCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
    this.backgroundColor,
    this.gradient,
    this.borderColor,
    this.borderWidth = 1.0,
    this.borderRadius = 10.0,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Gradient? gradient;
  final Color? borderColor;
  final double borderWidth;
  final double borderRadius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      color: gradient == null ? (backgroundColor ?? NoriColors.surface) : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(borderRadius),
      border: Border.all(
        color: borderColor ?? NoriColors.border,
        width: borderWidth,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x120F172A),
          blurRadius: 3,
          offset: Offset(0, 1),
        ),
      ],
    );

    if (onTap == null) {
      return Container(
        padding: padding,
        decoration: decoration,
        child: child,
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: Ink(
          padding: padding,
          decoration: decoration,
          child: child,
        ),
      ),
    );
  }
}

enum NoriAlertTone { info, ok, warn, error }

class NoriAlertBanner extends StatelessWidget {
  const NoriAlertBanner({
    super.key,
    required this.text,
    this.tone = NoriAlertTone.info,
    this.child,
  });

  final String text;
  final NoriAlertTone tone;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg) = switch (tone) {
      NoriAlertTone.info => (
          NoriColors.primaryLight,
          const Color(0xFFBFDBFE),
          const Color(0xFF1E40AF),
        ),
      NoriAlertTone.ok => (
          NoriColors.successLight,
          NoriColors.successBorder,
          const Color(0xFF166534),
        ),
      NoriAlertTone.warn => (
          NoriColors.amberNoteBg,
          const Color(0xFFFCD34D),
          const Color(0xFF92400E),
        ),
      NoriAlertTone.error => (
          NoriColors.dangerLight,
          NoriColors.dangerBorder,
          const Color(0xFF991B1B),
        ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: child ??
          Text(
            text,
            style: TextStyle(
              color: fg,
              fontSize: 12.5,
              height: 1.45,
              fontWeight: FontWeight.w500,
            ),
          ),
    );
  }
}
