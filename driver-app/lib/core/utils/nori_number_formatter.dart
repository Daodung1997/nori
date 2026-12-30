import 'package:flutter/services.dart';

/// Shared zero-bug numeric formatting, comma-grouping (`xxx,xxx,xxx`),
/// and safe parsing utilities for NORI Flutter forms.
class NoriNumberFormat {
  const NoriNumberFormat._();

  static String groupThousands(String digits) {
    if (digits.isEmpty) return '';
    return digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
  }

  static String _normalizeIntDigits(String rawDigits, int maxIntDigits) {
    if (rawDigits.isEmpty) return '';
    final cap = maxIntDigits < 1 ? 1 : maxIntDigits;
    final sliced =
        rawDigits.length > cap ? rawDigits.substring(0, cap) : rawDigits;
    final stripped = sliced.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    return stripped.isEmpty ? '0' : stripped;
  }

  static String sanitizeNumericText(
    String rawInput, {
    bool allowDecimal = false,
    int maxDecimals = 2,
    bool allowNegative = false,
    int maxIntegerDigits = 12,
    bool treatSingleCommaAsDecimal = false,
  }) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return '';

    final isNeg = allowNegative && trimmed.startsWith('-');
    var working = trimmed;

    if (allowDecimal &&
        treatSingleCommaAsDecimal &&
        !working.contains('.')) {
      final candidate = working.replaceAll(RegExp(r'[^\d,-]'), '');
      if (RegExp(r'^-?\d+,\d{1,2}$').hasMatch(candidate)) {
        working = working.replaceFirst(',', '.');
      }
    }

    if (!allowDecimal) {
      final onlyDigits = working.replaceAll(RegExp(r'\D+'), '');
      if (onlyDigits.isEmpty) return isNeg ? '-' : '';
      final normInt = _normalizeIntDigits(onlyDigits, maxIntegerDigits);
      return isNeg ? '-$normInt' : normInt;
    }

    final stripped =
        working.replaceAll(',', '').replaceAll(RegExp(r'[^\d.]'), '');
    if (stripped.isEmpty) return isNeg ? '-' : '';

    final dotIdx = stripped.indexOf('.');
    if (dotIdx == -1) {
      final normInt = _normalizeIntDigits(stripped, maxIntegerDigits);
      return isNeg ? '-$normInt' : normInt;
    }

    final rawInt = stripped.substring(0, dotIdx).replaceAll('.', '');
    final rawFrac = stripped.substring(dotIdx + 1).replaceAll('.', '');
    final normInt =
        rawInt.isEmpty ? '0' : _normalizeIntDigits(rawInt, maxIntegerDigits);
    if (maxDecimals <= 0) {
      return isNeg ? '-$normInt' : normInt;
    }
    final cappedFrac = rawFrac.length > maxDecimals
        ? rawFrac.substring(0, maxDecimals)
        : rawFrac;
    return '${isNeg ? '-' : ''}$normInt.$cappedFrac';
  }

  static String formatRawText(
    String rawInput, {
    bool allowDecimal = false,
    int maxDecimals = 2,
    bool allowNegative = false,
    bool thousandGrouping = true,
    int maxIntegerDigits = 12,
    bool treatSingleCommaAsDecimal = false,
  }) {
    final normalized = sanitizeNumericText(
      rawInput,
      allowDecimal: allowDecimal,
      maxDecimals: maxDecimals,
      allowNegative: allowNegative,
      maxIntegerDigits: maxIntegerDigits,
      treatSingleCommaAsDecimal: treatSingleCommaAsDecimal,
    );
    if (normalized.isEmpty || normalized == '-') return normalized;

    final isNeg = normalized.startsWith('-');
    final unsigned = isNeg ? normalized.substring(1) : normalized;
    final dotIdx = unsigned.indexOf('.');
    final intDigits = dotIdx == -1 ? unsigned : unsigned.substring(0, dotIdx);
    final fracSuffix = dotIdx == -1 ? '' : unsigned.substring(dotIdx);
    final grouped =
        thousandGrouping ? groupThousands(intDigits) : intDigits;
    return '${isNeg ? '-' : ''}$grouped$fracSuffix';
  }

  static String formatInt(int? value, {bool emptyWhenZero = false}) {
    if (value == null) return '';
    if (emptyWhenZero && value == 0) return '';
    final isNeg = value < 0;
    final grouped = groupThousands(value.abs().toString());
    return isNeg ? '-$grouped' : grouped;
  }

  static String formatDouble(
    num? value, {
    int maxDecimals = 2,
    bool emptyWhenZero = false,
  }) {
    if (value == null) return '';
    if (emptyWhenZero && value == 0) return '';
    if (value == value.roundToDouble()) {
      return formatInt(value.toInt(), emptyWhenZero: emptyWhenZero);
    }
    final fixed = value
        .toStringAsFixed(maxDecimals)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
    return formatRawText(fixed, allowDecimal: true, maxDecimals: maxDecimals);
  }

  static int parseInt(String? raw, [int fallback = 0]) {
    if (raw == null) return fallback;
    final cleaned = raw.replaceAll(',', '').trim();
    if (cleaned.isEmpty) return fallback;
    return int.tryParse(cleaned) ?? fallback;
  }

  static double parseDouble(String? raw, [double fallback = 0.0]) {
    if (raw == null) return fallback;
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return fallback;
    if (!cleaned.contains('.') && RegExp(r'^-?\d+,\d{1,2}$').hasMatch(cleaned)) {
      cleaned = cleaned.replaceFirst(',', '.');
    } else {
      cleaned = cleaned.replaceAll(',', '');
    }
    return double.tryParse(cleaned) ?? fallback;
  }
}

/// Standard Flutter `TextInputFormatter` that blocks letters/symbols, formats
/// integer digits as `xxx,xxx,xxx`, handles Backspace/Delete over `,` separators,
/// supports Vietnamese keypad decimal `,` -> `.`, and preserves mid-string caret position.
class NoriThousandsNumberFormatter extends TextInputFormatter {
  const NoriThousandsNumberFormatter({
    this.allowDecimal = false,
    this.maxDecimals = 2,
    this.allowNegative = false,
    this.thousandGrouping = true,
    this.maxIntegerDigits = 12,
  });

  final bool allowDecimal;
  final int maxDecimals;
  final bool allowNegative;
  final bool thousandGrouping;
  final int maxIntegerDigits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    var rawText = newValue.text;
    var rawCursor = newValue.selection.baseOffset < 0
        ? rawText.length
        : newValue.selection.baseOffset.clamp(0, rawText.length);

    // 1. Virtual decimal keypad ',' press (e.g. Vietnamese iOS keypad):
    //    convert a newly typed single ',' into '.' when decimal mode is active and no '.' exists yet.
    if (allowDecimal &&
        !oldValue.text.contains('.') &&
        !rawText.contains('.') &&
        rawText.length == oldValue.text.length + 1 &&
        rawCursor > 0 &&
        rawText[rawCursor - 1] == ',') {
      rawText =
          '${rawText.substring(0, rawCursor - 1)}.${rawText.substring(rawCursor)}';
    }
    // 2. Smooth Backspace / Delete across an existing thousand-separator ','
    else if (thousandGrouping &&
        oldValue.text.length - rawText.length == 1 &&
        oldValue.text.replaceAll(',', '') == rawText.replaceAll(',', '')) {
      var diffIdx = -1;
      for (var i = 0; i < rawText.length; i++) {
        if (oldValue.text[i] != rawText[i]) {
          diffIdx = i;
          break;
        }
      }
      diffIdx = diffIdx == -1 ? oldValue.text.length - 1 : diffIdx;
      if (diffIdx >= 0 && oldValue.text[diffIdx] == ',') {
        final wasBackspace = oldValue.selection.isCollapsed &&
            oldValue.selection.baseOffset == diffIdx + 1;
        if (wasBackspace && diffIdx >= 1) {
          // Delete the digit immediately to the left of the deleted comma
          rawText =
              '${rawText.substring(0, diffIdx - 1)}${rawText.substring(diffIdx)}';
          rawCursor = (diffIdx - 1).clamp(0, rawText.length);
        } else if (!wasBackspace && diffIdx < rawText.length) {
          // Forward Delete: remove the digit immediately to the right of the deleted comma
          rawText =
              '${rawText.substring(0, diffIdx)}${rawText.substring(diffIdx + 1)}';
          rawCursor = diffIdx.clamp(0, rawText.length);
        }
      }
    }

    final formatted = NoriNumberFormat.formatRawText(
      rawText,
      allowDecimal: allowDecimal,
      maxDecimals: maxDecimals,
      allowNegative: allowNegative,
      thousandGrouping: thousandGrouping,
      maxIntegerDigits: maxIntegerDigits,
    );

    if (formatted.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    // 3. Map non-comma token count before cursor onto the formatted result
    final leftRaw = rawText.substring(0, rawCursor.clamp(0, rawText.length));
    final leftSanitized = NoriNumberFormat.sanitizeNumericText(
      leftRaw,
      allowDecimal: allowDecimal,
      maxDecimals: maxDecimals,
      allowNegative: allowNegative,
      maxIntegerDigits: maxIntegerDigits,
    );
    final targetTokens = leftSanitized.length;

    var targetOffset = 0;
    if (targetTokens > 0) {
      var seen = 0;
      targetOffset = formatted.length;
      for (var i = 0; i < formatted.length; i++) {
        if (formatted[i] != ',') {
          seen += 1;
          if (seen == targetTokens) {
            targetOffset = i + 1;
            break;
          }
        }
      }
    }

    return TextEditingValue(
      text: formatted,
      selection:
          TextSelection.collapsed(offset: targetOffset.clamp(0, formatted.length)),
    );
  }
}
