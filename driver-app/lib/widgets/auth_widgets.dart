import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';

/// 2-Step Auth Stepper (`1. Xác thực Email` -> `2. Đặt lại mật khẩu`)
/// matching `.nr-auth-stepper` in SCR_DRV_002 & SCR_DRV_003.
class AuthStepper extends StatelessWidget {
  const AuthStepper({
    super.key,
    required this.lang,
    required this.currentStep,
    this.allCompleted = false,
  });

  final AppLang lang;
  final int currentStep; // 1 or 2
  final bool allCompleted;

  @override
  Widget build(BuildContext context) {
    final step1Done = currentStep > 1 || allCompleted;
    final step1Active = currentStep == 1 && !allCompleted;
    final step2Done = allCompleted;
    final step2Active = currentStep == 2 && !allCompleted;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: NoriColors.phoneBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: NoriColors.border),
      ),
      child: Row(
        children: [
          Flexible(
            flex: 5,
            child: _StepNode(
              indexText: step1Done ? '✓' : '1',
              label: NoriI18n.tr(
                lang,
                'Xác thực Email',
                'メール認証',
                'Verify Email',
              ),
              isActive: step1Active,
              isDone: step1Done,
            ),
          ),
          Expanded(
            flex: 2,
            child: Container(
              height: 2,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: step1Done ? NoriColors.success : NoriColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Flexible(
            flex: 5,
            child: _StepNode(
              indexText: step2Done ? '✓' : '2',
              label: NoriI18n.tr(
                lang,
                'Đặt lại mật khẩu',
                '新パスワード',
                'Reset Password',
              ),
              isActive: step2Active,
              isDone: step2Done,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepNode extends StatelessWidget {
  const _StepNode({
    required this.indexText,
    required this.label,
    required this.isActive,
    required this.isDone,
  });

  final String indexText;
  final String label;
  final bool isActive;
  final bool isDone;

  @override
  Widget build(BuildContext context) {
    final dotBg = isDone
        ? NoriColors.success
        : (isActive ? NoriColors.teal : const Color(0xFFE2E8F0));
    final dotFg = (isDone || isActive) ? Colors.white : NoriColors.textMuted;
    final textColor = isDone
        ? NoriColors.successDark
        : (isActive ? NoriColors.tealDark : NoriColors.textSub);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: dotBg, shape: BoxShape.circle),
          child: Text(
            indexText,
            style: TextStyle(
              color: dotFg,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: textColor,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// Live password validation rule pills matching `.nr-pw-rules` / `.nr-pw-pill`.
class PasswordRulesPills extends StatelessWidget {
  const PasswordRulesPills({
    super.key,
    required this.password,
    required this.lang,
  });

  final String password;
  final AppLang lang;

  @override
  Widget build(BuildContext context) {
    final lenOk = password.length >= 8 && password.length <= 64;
    final alphaOk = RegExp(r'[A-Za-z]').hasMatch(password);
    final numOk = RegExp(r'\d').hasMatch(password);
    final noSpaceOk = password.isNotEmpty && !RegExp(r'\s').hasMatch(password);

    final rules = [
      (
        NoriI18n.tr(lang, '8–64 ký tự', '8〜64文字', '8–64 chars'),
        lenOk,
      ),
      (
        NoriI18n.tr(lang, 'Chữ cái', '英字', 'Letter'),
        alphaOk,
      ),
      (
        NoriI18n.tr(lang, 'Chữ số', '数字', 'Number'),
        numOk,
      ),
      (
        NoriI18n.tr(lang, 'Không khoảng trắng', '空白不可', 'No spaces'),
        noSpaceOk,
      ),
    ];

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: rules.map((r) {
        final ok = r.$2;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: ok ? NoriColors.successLight : NoriColors.surfaceMuted,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: ok ? NoriColors.successBorder : const Color(0xFFE2E8F0),
            ),
          ),
          child: Text(
            '${ok ? '✓ ' : ''}${r.$1}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ok ? NoriColors.successDark : NoriColors.textSub,
            ),
          ),
        );
      }).toList(),
    );
  }
}
