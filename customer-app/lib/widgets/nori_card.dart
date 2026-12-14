import 'package:flutter/material.dart';
import '../core/theme/nori_theme.dart';

class NoriCard extends StatelessWidget {
  const NoriCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
    this.gradient,
    this.backgroundColor,
    this.borderColor,
    this.leftAccentColor,
    this.radius = 10,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Gradient? gradient;
  final Color? backgroundColor;
  final Color? borderColor;
  final Color? leftAccentColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: gradient == null ? (backgroundColor ?? NoriTheme.surface) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? NoriTheme.border),
        boxShadow: NoriTheme.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: leftAccentColor != null
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 4, color: leftAccentColor),
                  Expanded(
                    child: Padding(padding: padding, child: child),
                  ),
                ],
              ),
            )
          : Padding(padding: padding, child: child),
    );
  }
}

class NoriFieldLabel extends StatelessWidget {
  const NoriFieldLabel({
    super.key,
    required this.label,
    this.requiredField = false,
  });

  final String label;
  final bool requiredField;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: RichText(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: NoriTheme.textBody,
          ),
          children: requiredField
              ? const [
                  TextSpan(
                    text: ' *',
                    style: TextStyle(
                      color: NoriTheme.danger,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ]
              : const [],
        ),
      ),
    );
  }
}
