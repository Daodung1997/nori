import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';

class AuthStepper extends StatelessWidget {
  const AuthStepper({
    super.key,
    required this.lang,
    required this.currentStep,
    this.allDone = false,
  });

  final AppLang lang;
  final int currentStep; // 1 or 2
  final bool allDone;

  @override
  Widget build(BuildContext context) {
    final step1Done = currentStep > 1 || allDone;
    final step2Done = allDone;
    final step2Active = currentStep == 2 && !allDone;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: NoriTheme.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: NoriTheme.border),
      ),
      child: Row(
        children: [
          Flexible(
            child: _StepDotLabel(
              number: '1',
              label: bi(lang, 'Xác thực Email', 'メール認証', 'Verify Email'),
              isActive: currentStep == 1 && !allDone,
              isDone: step1Done,
            ),
          ),
          Container(
            width: 24,
            height: 2,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: step1Done ? NoriTheme.success : NoriTheme.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Flexible(
            child: _StepDotLabel(
              number: '2',
              label: bi(lang, 'Đặt lại mật khẩu', '新パスワード', 'Reset Password'),
              isActive: step2Active,
              isDone: step2Done,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepDotLabel extends StatelessWidget {
  const _StepDotLabel({
    required this.number,
    required this.label,
    required this.isActive,
    required this.isDone,
  });

  final String number;
  final String label;
  final bool isActive;
  final bool isDone;

  @override
  Widget build(BuildContext context) {
    final dotBg = isDone
        ? NoriTheme.success
        : (isActive ? NoriTheme.primary : const Color(0xFFE2E8F0));
    final dotFg =
        (isDone || isActive) ? Colors.white : const Color(0xFF475569);
    final labelColor = isDone
        ? NoriTheme.successDark
        : (isActive ? NoriTheme.primary : NoriTheme.textSub);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: dotBg,
            shape: BoxShape.circle,
          ),
          child: Text(
            isDone ? '✓' : number,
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
              color: labelColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
