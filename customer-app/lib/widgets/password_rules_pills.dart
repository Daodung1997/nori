import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';

class PasswordRulesPills extends StatelessWidget {
  const PasswordRulesPills({
    super.key,
    required this.lang,
    required this.password,
  });

  final AppLang lang;
  final String password;

  @override
  Widget build(BuildContext context) {
    final okLen = password.length >= 8 && password.length <= 64;
    final okAlpha = RegExp(r'[A-Za-z]').hasMatch(password);
    final okNum = RegExp(r'\d').hasMatch(password);
    final okNoSp = password.isNotEmpty && !RegExp(r'\s').hasMatch(password);

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _RulePill(
          label: bi(lang, '8–64 ký tự', '8〜64文字', '8–64 chars'),
          passed: okLen,
        ),
        _RulePill(
          label: bi(lang, 'Chữ cái', '英字', 'Letter'),
          passed: okAlpha,
        ),
        _RulePill(
          label: bi(lang, 'Chữ số', '数字', 'Number'),
          passed: okNum,
        ),
        _RulePill(
          label: bi(lang, 'Không khoảng trắng', '空白不可', 'No spaces'),
          passed: okNoSp,
        ),
      ],
    );
  }
}

class _RulePill extends StatelessWidget {
  const _RulePill({
    required this.label,
    required this.passed,
  });

  final String label;
  final bool passed;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: passed ? NoriTheme.successLight : NoriTheme.pillBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: passed ? NoriTheme.successBorder : const Color(0xFFE2E8F0),
        ),
      ),
      child: Text(
        '${passed ? '✓ ' : ''}$label',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: passed ? NoriTheme.successDark : NoriTheme.textSub,
        ),
      ),
    );
  }
}
