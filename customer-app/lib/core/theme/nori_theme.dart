import 'package:flutter/material.dart';

/// Exact NORI v0.2 Design System colors, gradients, and formatting helpers
/// ported 1:1 from `assets/nr.css`.
class NoriTheme {
  NoriTheme._();

  // Brand & Semantic Palette
  static const Color primary = Color(0xFF1D4ED8);
  static const Color primaryDark = Color(0xFF1E3A8A);
  static const Color primaryBright = Color(0xFF2563EB);
  static const Color primaryLight = Color(0xFFEFF6FF);
  static const Color primaryBorder = Color(0xFFBFDBFE);

  static const Color accent = Color(0xFF0D9488);
  static const Color accentDark = Color(0xFF0F766E);
  static const Color accentLight = Color(0xFFF0FDFA);
  static const Color accentBadgeBg = Color(0xFFCCFBF1);

  static const Color success = Color(0xFF16A34A);
  static const Color successDark = Color(0xFF15803D);
  static const Color successLight = Color(0xFFDCFCE7);
  static const Color successBorder = Color(0xFF86EFAC);

  static const Color warning = Color(0xFFD97706);
  static const Color warningDark = Color(0xFFB45309);
  static const Color warningLight = Color(0xFFFEF3C7);
  static const Color warningAlertBg = Color(0xFFFFFBEB);
  static const Color warningBorder = Color(0xFFFCD34D);

  static const Color danger = Color(0xFFDC2626);
  static const Color dangerDark = Color(0xFFB91C1C);
  static const Color dangerLight = Color(0xFFFEE2E2);
  static const Color dangerBorder = Color(0xFFFCA5A5);

  static const Color bg = Color(0xFFF4F6F9);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF8FAFC);
  static const Color pillBg = Color(0xFFF1F5F9);
  static const Color border = Color(0xFFDCE3EC);
  static const Color inputBorder = Color(0xFFCBD5E1);
  static const Color text = Color(0xFF0F172A);
  static const Color textBody = Color(0xFF334155);
  static const Color textSub = Color(0xFF64748B);
  static const Color protoBarBg = Color(0xFF0F172A);

  // Admin bubble colors in 3-party chat
  static const Color adminBubbleBg = Color(0xFFEEF2FF);
  static const Color adminBubbleBorder = Color(0xFFC7D2FE);
  static const Color adminBubbleText = Color(0xFF1E1B4B);

  // Gradients
  static const LinearGradient appHeaderGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primaryDark, primaryBright],
  );

  static const LinearGradient authBackgroundGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0F172A), primaryDark, primary],
    stops: [0.0, 0.58, 1.0],
  );

  static const LinearGradient summaryCardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primaryDark, primary],
  );

  static const LinearGradient mapBoxGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFE0F2FE), Color(0xFFECFEFF), Color(0xFFDCFCE7)],
    stops: [0.0, 0.5, 1.0],
  );

  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.06),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
      ];

  static List<BoxShadow> get authCardShadow => [
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.30),
          blurRadius: 40,
          offset: const Offset(0, 18),
        ),
      ];

  static ThemeData buildTheme({bool seniorMode = false, int uiScaleLevel = 0}) {
    final level = uiScaleLevel > 0 ? uiScaleLevel : (seniorMode ? 1 : 0);
    final isSenior = level >= 1;
    final isExtraLarge = level >= 2;
    final base = ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        primary: primary,
        secondary: accent,
        surface: surface,
        error: danger,
      ),
    );

    return base.copyWith(
      materialTapTargetSize: isSenior
          ? MaterialTapTargetSize.padded
          : MaterialTapTargetSize.shrinkWrap,
      visualDensity: isExtraLarge
          ? const VisualDensity(horizontal: 0.6, vertical: 1.1)
          : isSenior
              ? const VisualDensity(horizontal: 0.4, vertical: 0.8)
              : VisualDensity.standard,
      textTheme: base.textTheme.apply(
        bodyColor: text,
        displayColor: text,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: isExtraLarge ? 17 : (isSenior ? 14 : 11),
        ),
        hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: danger, width: 1.6),
        ),
        errorStyle: const TextStyle(
          color: danger,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          height: 1.25,
        ),
        errorMaxLines: 2,
      ),
      dividerTheme: const DividerThemeData(
        color: border,
        thickness: 1,
        space: 1,
      ),
    );
  }

  /// Format integer VND currency like `420.000 ₫` or `420,000 ₫`.
  static String formatVnd(num value) {
    final rounded = value.round();
    final isNeg = rounded < 0;
    final digits = rounded.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buf.write('.');
      }
      buf.write(digits[i]);
    }
    return '${isNeg ? '-' : ''}${buf.toString()} ₫';
  }

  /// Short `MM/DD` representation of `YYYY-MM-DD`.
  static String shortDate(String iso) {
    if (iso.length >= 10) {
      return '${iso.substring(5, 7)}/${iso.substring(8, 10)}';
    }
    return iso;
  }
}
