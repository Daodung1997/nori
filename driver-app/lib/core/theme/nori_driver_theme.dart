import 'package:flutter/material.dart';

/// Exact NORI v0.2 Design System tokens tailored for the NORI Driver App.
class NoriColors {
  NoriColors._();

  // Brand & Primary
  static const Color primary = Color(0xFF1D4ED8);
  static const Color primaryDark = Color(0xFF1E3A8A);
  static const Color primaryLight = Color(0xFFEFF6FF);
  static const Color primaryBorder = Color(0xFF93C5FD);

  // Driver App Signature Teal Accent (.nr-app-header.drv / .nr-app-tabbar.drv)
  static const Color teal = Color(0xFF0D9488);
  static const Color tealDark = Color(0xFF0F766E);
  static const Color tealLight = Color(0xFFF0FDFA);
  static const Color tealBorder = Color(0xFF99F6E4);
  static const Color tealBadgeBg = Color(0xFFCCFBF1);

  // Semantic Status Colors
  static const Color success = Color(0xFF16A34A);
  static const Color successDark = Color(0xFF15803D);
  static const Color successLight = Color(0xFFDCFCE7);
  static const Color successBorder = Color(0xFF86EFAC);

  static const Color warning = Color(0xFFD97706);
  static const Color warningDark = Color(0xFFB45309);
  static const Color warningText = Color(0xFF78350F);
  static const Color warningLight = Color(0xFFFEF3C7);
  static const Color amberNoteBg = Color(0xFFFFFBEB);
  static const Color amberNoteBorder = Color(0xFFF59E0B);

  static const Color danger = Color(0xFFDC2626);
  static const Color dangerDark = Color(0xFFB91C1C);
  static const Color dangerLight = Color(0xFFFEE2E2);
  static const Color dangerBorder = Color(0xFFFCA5A5);

  // Admin Chat Tint
  static const Color indigoBg = Color(0xFFEEF2FF);
  static const Color indigoBorder = Color(0xFFC7D2FE);
  static const Color indigoText = Color(0xFF1E1B4B);

  // Neutrals & Surfaces
  static const Color protoBar = Color(0xFF0F172A);
  static const Color bg = Color(0xFFF4F6F9);
  static const Color phoneBg = Color(0xFFF8FAFC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF1F5F9);
  static const Color border = Color(0xFFDCE3EC);
  static const Color inputBorder = Color(0xFFCBD5E1);
  static const Color divider = Color(0xFFEEF2F6);
  static const Color text = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF334155);
  static const Color textMuted = Color(0xFF475569);
  static const Color textSub = Color(0xFF64748B);

  static const LinearGradient driverHeaderGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [tealDark, teal],
  );

  static const LinearGradient authBackgroundGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0F172A), Color(0xFF0F766E), Color(0xFF1E3A8A)],
    stops: [0.0, 0.55, 1.0],
  );

  static const LinearGradient faceIdCardGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [tealLight, surface],
  );
}

class NoriDriverTheme {
  NoriDriverTheme._();

  static ThemeData light({bool seniorMode = false, int uiScaleLevel = 0}) {
    final level = uiScaleLevel > 0 ? uiScaleLevel : (seniorMode ? 1 : 0);
    final isSenior = level >= 1;
    final isExtraLarge = level >= 2;
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: NoriColors.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: NoriColors.teal,
        primary: NoriColors.teal,
        secondary: NoriColors.primary,
        surface: NoriColors.surface,
        error: NoriColors.danger,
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
        bodyColor: NoriColors.text,
        displayColor: NoriColors.text,
      ),
      dividerColor: NoriColors.border,
      cardTheme: CardThemeData(
        color: NoriColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: NoriColors.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: NoriColors.surface,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: isExtraLarge ? 17 : (isSenior ? 14 : 11),
        ),
        hintStyle: const TextStyle(
          color: Color(0xFF94A3B8),
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: NoriColors.inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: NoriColors.inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: NoriColors.teal, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: NoriColors.danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: NoriColors.danger, width: 1.6),
        ),
        errorStyle: const TextStyle(
          color: NoriColors.danger,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          height: 1.25,
        ),
        errorMaxLines: 2,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
