import 'package:flutter/material.dart';

import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';

enum DailyReportVoiceFieldKind {
  place,
  timeHm,
  odometerKm,
  currencyVnd,
  litersDecimal,
  freeText,
}

class ParsedVoiceDailyReportCommand {
  const ParsedVoiceDailyReportCommand({
    this.fromPlace,
    this.toPlace,
    this.startTime,
    this.endTime,
    this.odoStartKm,
    this.odoEndKm,
    this.parkingFeeVnd,
    this.acvFeeVnd,
    this.vetcFeeVnd,
    this.fuelType,
    this.fuelLiters,
    this.refuelOdoKm,
    this.refuelStation,
    this.passengerName,
    this.note,
  });

  final String? fromPlace;
  final String? toPlace;
  final String? startTime;
  final String? endTime;
  final int? odoStartKm;
  final int? odoEndKm;
  final int? parkingFeeVnd;
  final int? acvFeeVnd;
  final int? vetcFeeVnd;
  final String? fuelType;
  final double? fuelLiters;
  final int? refuelOdoKm;
  final String? refuelStation;
  final String? passengerName;
  final String? note;

  bool get hasAnyField =>
      (fromPlace != null && fromPlace!.isNotEmpty) ||
      (toPlace != null && toPlace!.isNotEmpty) ||
      startTime != null ||
      endTime != null ||
      odoStartKm != null ||
      odoEndKm != null ||
      parkingFeeVnd != null ||
      acvFeeVnd != null ||
      vetcFeeVnd != null ||
      fuelType != null ||
      fuelLiters != null ||
      refuelOdoKm != null ||
      (refuelStation != null && refuelStation!.isNotEmpty) ||
      (passengerName != null && passengerName!.isNotEmpty) ||
      (note != null && note!.isNotEmpty);
}

const Map<String, int> _kViDigitWords = <String, int>{
  'không': 0,
  'khong': 0,
  'linh': 0,
  'lẻ': 0,
  'le': 0,
  'một': 1,
  'mot': 1,
  'mốt': 1,
  'hai': 2,
  'ba': 3,
  'bốn': 4,
  'bon': 4,
  'tư': 4,
  'tu': 4,
  'năm': 5,
  'nam': 5,
  'lăm': 5,
  'lam': 5,
  'nhăm': 5,
  'sáu': 6,
  'sau': 6,
  'bảy': 7,
  'bay': 7,
  'bẩy': 7,
  'tám': 8,
  'tam': 8,
  'chín': 9,
  'chin': 9,
};

int? parseVietnameseSpokenInt(String rawInput) {
  final raw = rawInput.trim().toLowerCase();
  if (raw.isEmpty) return null;

  // 1. Check shorthand with k / nghìn / ngàn / tr / triệu attached to digits
  final unitMatch = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(triệu|trieu|tr\b|nghìn|nghin|ngàn|ngan|k\b)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (unitMatch != null) {
    final base =
        double.tryParse(unitMatch.group(1)!.replaceAll(',', '.')) ?? 0.0;
    final unit = unitMatch.group(2)!.toLowerCase();
    final mult = (unit.startsWith('tr')) ? 1000000 : 1000;
    final computed = (base * mult).round();
    if (computed > 0) return computed;
  }

  // 2. Direct digits (strip thousand separators like 45.262 or 45,262 or 45 262)
  final digitsOnly = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digitsOnly.isNotEmpty) {
    return int.tryParse(digitsOnly);
  }

  // 3. Pure Vietnamese number words (e.g. "bốn mươi lăm nghìn hai trăm sáu mươi hai")
  final tokens = raw
      .replaceAll(RegExp(r'[,.;:!?()-]'), ' ')
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  var total = 0;
  var currentGroup = 0;
  var currentDigit = 0;
  var sawNumber = false;

  for (final tok in tokens) {
    if (_kViDigitWords.containsKey(tok)) {
      currentDigit = _kViDigitWords[tok]!;
      sawNumber = true;
    } else if (tok == 'mười' || tok == 'muoi') {
      currentGroup += (currentDigit == 0 ? 1 : currentDigit) * 10;
      currentDigit = 0;
      sawNumber = true;
    } else if (tok == 'mươi') {
      currentGroup += (currentDigit == 0 ? 1 : currentDigit) * 10;
      currentDigit = 0;
      sawNumber = true;
    } else if (tok == 'trăm' || tok == 'tram') {
      currentGroup += (currentDigit == 0 ? 1 : currentDigit) * 100;
      currentDigit = 0;
      sawNumber = true;
    } else if (tok == 'nghìn' ||
        tok == 'nghin' ||
        tok == 'ngàn' ||
        tok == 'ngan') {
      currentGroup += currentDigit;
      total += (currentGroup == 0 ? 1 : currentGroup) * 1000;
      currentGroup = 0;
      currentDigit = 0;
      sawNumber = true;
    } else if (tok == 'triệu' || tok == 'trieu') {
      currentGroup += currentDigit;
      total += (currentGroup == 0 ? 1 : currentGroup) * 1000000;
      currentGroup = 0;
      currentDigit = 0;
      sawNumber = true;
    } else if (tok == 'rưỡi' || tok == 'ruoi') {
      if (total >= 1000 && currentGroup == 0 && currentDigit == 0) {
        total += 500;
      } else {
        currentGroup += currentDigit * 1000 + 500;
        currentDigit = 0;
      }
      sawNumber = true;
    }
  }
  total += currentGroup + currentDigit;
  return sawNumber ? total : null;
}

String? parseSpokenTimeHm(String rawSpeech) {
  final s = rawSpeech.trim().toLowerCase();
  if (s.isEmpty) return null;
  final isPm = s.contains('chiều') ||
      s.contains('chieu') ||
      s.contains('tối') ||
      s.contains('toi') ||
      s.contains('pm');

  // 1. Numeric time: 7:30, 07h30, 7 giờ 30, 8 giờ rưỡi, 8 giờ kém 15, 17h
  final kemMatch = RegExp(
    r'(\d{1,2})\s*(?:giờ|gio|h|:)\s*kém\s*(\d{1,2})',
  ).firstMatch(s);
  if (kemMatch != null) {
    var hh = int.tryParse(kemMatch.group(1)!) ?? 0;
    final minusMm = int.tryParse(kemMatch.group(2)!) ?? 0;
    if (isPm && hh < 12) hh += 12;
    final totalMin = ((hh * 60) - minusMm).clamp(0, 23 * 60 + 59);
    final outH = (totalMin ~/ 60).toString().padLeft(2, '0');
    final outM = (totalMin % 60).toString().padLeft(2, '0');
    return '$outH:$outM';
  }

  final ruoiMatch = RegExp(
    r'(\d{1,2})\s*(?:giờ|gio|h)\s*(?:rưỡi|ruoi)',
  ).firstMatch(s);
  if (ruoiMatch != null) {
    var hh = int.tryParse(ruoiMatch.group(1)!) ?? 0;
    if (isPm && hh < 12) hh += 12;
    hh = hh.clamp(0, 23);
    return '${hh.toString().padLeft(2, '0')}:30';
  }

  final hmMatch = RegExp(
    r'\b([01]?\d|2[0-3])\s*(?::|h|giờ|gio)\s*([0-5]?\d)?\b',
  ).firstMatch(s);
  if (hmMatch != null) {
    var hh = int.tryParse(hmMatch.group(1)!) ?? 0;
    final mm = int.tryParse(hmMatch.group(2) ?? '0') ?? 0;
    if (isPm && hh < 12) hh += 12;
    hh = hh.clamp(0, 23);
    return '${hh.toString().padLeft(2, '0')}:${mm.clamp(0, 59).toString().padLeft(2, '0')}';
  }

  // 2. Word-based Vietnamese hour ("bảy giờ rưỡi", "tám giờ mười lăm")
  final gioIdx = s.indexOf('giờ');
  if (gioIdx > 0) {
    final before = s.substring(0, gioIdx).trim();
    final after = s.substring(gioIdx + 3).trim();
    var hh = parseVietnameseSpokenInt(before);
    if (hh != null && hh >= 0 && hh <= 23) {
      if (isPm && hh < 12) hh += 12;
      final mm = (after.contains('rưỡi') || after.contains('ruoi'))
          ? 30
          : (parseVietnameseSpokenInt(after) ?? 0).clamp(0, 59);
      return '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
    }
  }

  // 3. Compact 3-4 digit spoken clock like "730" -> "07:30", "1730" -> "17:30"
  final rawDigits = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (rawDigits.length == 3) {
    final hh = int.tryParse(rawDigits.substring(0, 1)) ?? 0;
    final mm = int.tryParse(rawDigits.substring(1)) ?? 0;
    if (mm < 60) return '0$hh:${mm.toString().padLeft(2, '0')}';
  } else if (rawDigits.length == 4) {
    final hh = int.tryParse(rawDigits.substring(0, 2)) ?? 0;
    final mm = int.tryParse(rawDigits.substring(2)) ?? 0;
    if (hh < 24 && mm < 60) {
      return '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
    }
  }
  return null;
}

double? parseSpokenDecimalLiters(String rawSpeech) {
  final s = rawSpeech.trim().toLowerCase();
  if (s.isEmpty) return null;
  final decMatch = RegExp(
    r'(\d+)\s*(?:[.,]|phẩy|phay|chấm|cham)\s*(\d+)',
  ).firstMatch(s);
  if (decMatch != null) {
    return double.tryParse('${decMatch.group(1)}.${decMatch.group(2)}');
  }
  final ruoiMatch = RegExp(r'(\d+)\s*(?:lít\s*)?(?:rưỡi|ruoi)').firstMatch(s);
  if (ruoiMatch != null) {
    final whole = int.tryParse(ruoiMatch.group(1)!) ?? 0;
    return whole + 0.5;
  }
  if (s.contains('phẩy') || s.contains('phay')) {
    final parts = s.split(RegExp(r'phẩy|phay'));
    final w = parseVietnameseSpokenInt(parts.first);
    final f = parts.length > 1 ? parseVietnameseSpokenInt(parts[1]) : 0;
    if (w != null) {
      return double.tryParse('$w.${f ?? 0}');
    }
  }
  final intVal = parseVietnameseSpokenInt(s);
  return intVal?.toDouble();
}

String _cleanSpokenPlaceText(String raw) {
  var out = raw
      .trim()
      .replaceFirst(
        RegExp(
          r'^(?:đi\s+từ|xuất\s+phát\s+từ|đón\s+(?:khách\s+)?(?:ở|tại)|từ|đến|tới|về|trả\s+(?:khách\s+)?(?:ở|tại))\s+',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  out = out.replaceAll(RegExp(r'^[,.;:\-\s]+|[,.;:\-\s]+$'), '').trim();
  if (out.isEmpty) return '';
  return out[0].toUpperCase() + out.substring(1);
}

String normalizeVoiceForSingleField(
  String rawSpeech,
  DailyReportVoiceFieldKind kind,
) {
  final trimmed = rawSpeech.trim();
  if (trimmed.isEmpty) return '';
  return switch (kind) {
    DailyReportVoiceFieldKind.place => _cleanSpokenPlaceText(trimmed),
    DailyReportVoiceFieldKind.timeHm => parseSpokenTimeHm(trimmed) ?? trimmed,
    DailyReportVoiceFieldKind.odometerKm => () {
        final v = parseVietnameseSpokenInt(trimmed);
        return (v != null && v > 0) ? '$v' : trimmed;
      }(),
    DailyReportVoiceFieldKind.currencyVnd => () {
        var v = parseVietnameseSpokenInt(trimmed);
        if (v != null && v > 0 && v < 1000) {
          // Drivers often say "35" meaning 35,000 VND for toll/parking
          v = v * 1000;
        }
        return (v != null && v >= 0) ? '$v' : trimmed;
      }(),
    DailyReportVoiceFieldKind.litersDecimal => () {
        final d = parseSpokenDecimalLiters(trimmed);
        if (d == null || d <= 0) return trimmed;
        return (d == d.roundToDouble())
            ? d.toInt().toString()
            : d.toStringAsFixed(1);
      }(),
    DailyReportVoiceFieldKind.freeText =>
      trimmed[0].toUpperCase() + trimmed.substring(1),
  };
}

/// Parses a full spoken driver sentence into route, times, ODO, fees, and fuel!
/// Example:
/// "Từ Myrcella Đào Tấn đến KCN Thăng Long, 7 giờ 30 đến 11 giờ 30, km đầu 45200 km cuối 45262, cầu phà 30 nghìn, sân bay 9 nghìn, vetc 32 nghìn, đổ 38,5 lít xăng tại Petrolimex"
ParsedVoiceDailyReportCommand parseSpokenDailyReportCommand(String rawSpeech) {
  final text = rawSpeech.trim();
  if (text.isEmpty) return const ParsedVoiceDailyReportCommand();

  String? fromPlace;
  String? toPlace;

  // 1. Route: "từ <A> đến/tới/đi/về <B>" before time/km/fee clauses
  final routeMatch = RegExp(
    r'(?:đi\s+từ|đón\s+(?:ở|tại)|từ)\s+([^,.;]+?)\s+(?:đến|tới|về|sang|qua)\s+([^,.;]+?)(?=(?:\s+(?:lúc|đi\s+lúc|giờ|từ\s+\d|\d{1,2}\s*(?:giờ|h|:)|km|công\s*tơ|odo|cầu|phí|đỗ|vé|sân\s*bay|vetc|đổ\s+\d))|[,.;]|$)',
    caseSensitive: false,
  ).firstMatch(text);
  if (routeMatch != null) {
    final f = _cleanSpokenPlaceText(routeMatch.group(1) ?? '');
    final t = _cleanSpokenPlaceText(routeMatch.group(2) ?? '');
    if (f.isNotEmpty) fromPlace = f;
    if (t.isNotEmpty) toPlace = t;
  }

  // 2. Times (extract all spoken HH:mm occurrences in order)
  final timeTokens = <String>[];
  final timeMatches = RegExp(
    r'\b([01]?\d|2[0-3])\s*(?::|h|giờ|gio)\s*(?:(rưỡi|ruoi)|([0-5]?\d))?(?:\s*(chiều|chieu|tối|toi|pm))?',
    caseSensitive: false,
  ).allMatches(text);
  for (final m in timeMatches) {
    final parsed = parseSpokenTimeHm(m.group(0)!);
    if (parsed != null) timeTokens.add(parsed);
  }
  final startTime = timeTokens.isNotEmpty ? timeTokens[0] : null;
  final endTime = timeTokens.length >= 2 ? timeTokens[1] : null;

  // 3. Odometer Start / End & Refuel ODO
  int? extractTaggedOdo(RegExp pat) {
    final m = pat.firstMatch(text);
    if (m == null) return null;
    final rawNum = m.group(1)!.replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(rawNum);
  }

  var odoStart = extractTaggedOdo(
    RegExp(
      r'(?:km\s*(?:đầu|bắt\s*đầu)|odo\s*(?:đầu|start)|công\s*tơ\s*mét\s*đầu|đầu)\s*[:=]?\s*(\d[\d.,\s]{2,7})',
      caseSensitive: false,
    ),
  );
  var odoEnd = extractTaggedOdo(
    RegExp(
      r'(?:km\s*(?:cuối|kết\s*thúc)|odo\s*(?:cuối|end)|công\s*tơ\s*mét\s*cuối|cuối)\s*[:=]?\s*(\d[\d.,\s]{2,7})',
      caseSensitive: false,
    ),
  );
  final refuelOdo = extractTaggedOdo(
    RegExp(
      r'(?:km\s*(?:lúc\s*)?(?:đổ|mua)|lúc\s*km)\s*[:=]?\s*(\d[\d.,\s]{2,7})',
      caseSensitive: false,
    ),
  );

  if (odoStart == null || odoEnd == null) {
    final generic4to6 = RegExp(r'\b(\d{4,6})\b')
        .allMatches(text)
        .map((m) => int.tryParse(m.group(1)!) ?? 0)
        .where((n) => n >= 1000 && n != refuelOdo)
        .toList();
    if (generic4to6.length >= 2 && generic4to6[1] >= generic4to6[0]) {
      odoStart ??= generic4to6[0];
      odoEnd ??= generic4to6[1];
    }
  }

  // 4. Fees (Parking/Bridge, ACV Airport, VETC)
  int? extractFee(RegExp pat) {
    final m = pat.firstMatch(text);
    if (m == null) return null;
    final valStr = normalizeVoiceForSingleField(
      m.group(1) ?? '',
      DailyReportVoiceFieldKind.currencyVnd,
    );
    return int.tryParse(valStr);
  }

  final parkingFee = extractFee(
    RegExp(
      r'(?:đỗ\s*xe|gửi\s*xe|cầu\s*phà|cầu\s*đường|bến\s*bãi)\s*[:=]?\s*(\d+(?:[.,]\d+)?\s*(?:nghìn|nghin|ngàn|ngan|k|đồng|đ)?)',
      caseSensitive: false,
    ),
  );
  final acvFee = extractFee(
    RegExp(
      r'(?:vé\s*sân\s*bay|sân\s*bay|acv)\s*[:=]?\s*(\d+(?:[.,]\d+)?\s*(?:nghìn|nghin|ngàn|ngan|k|đồng|đ)?)',
      caseSensitive: false,
    ),
  );
  final vetcFee = extractFee(
    RegExp(
      r'(?:vetc|cao\s*tốc|thu\s*phí\s*tự\s*động)\s*[:=]?\s*(\d+(?:[.,]\d+)?\s*(?:nghìn|nghin|ngàn|ngan|k|đồng|đ)?)',
      caseSensitive: false,
    ),
  );

  // 5. Fuel Type, Liters & Refuel Station
  String? fuelType;
  double? fuelLiters;
  String? refuelStation;

  final fuelMatch = RegExp(
    r'(?:đổ|mua|bơm)\s+(\d+(?:[.,]\d+|\s*phẩy\s*\d+|\s*rưỡi)?)\s*(?:lít|lit|l)\s*(xăng|dầu(?:\s*do)?|diesel)?',
    caseSensitive: false,
  ).firstMatch(text);
  if (fuelMatch != null) {
    fuelLiters = parseSpokenDecimalLiters(fuelMatch.group(1) ?? '');
    final kindRaw = (fuelMatch.group(2) ?? '').toLowerCase();
    if (kindRaw.contains('dầu') || kindRaw.contains('diesel')) {
      fuelType = 'DIESEL';
    } else if (kindRaw.contains('xăng')) {
      fuelType = 'GASOLINE';
    }
  }
  final stationMatch = RegExp(
    r'(?:cây\s*xăng|trạm\s*xăng|(?:xăng|dầu)\s+(?:ở|tại))\s+([^,.;]+)',
    caseSensitive: false,
  ).firstMatch(text);
  if (stationMatch != null) {
    final st = stationMatch.group(1)!.trim();
    if (st.isNotEmpty) {
      refuelStation = st[0].toUpperCase() + st.substring(1);
    }
  }

  return ParsedVoiceDailyReportCommand(
    fromPlace: fromPlace,
    toPlace: toPlace,
    startTime: startTime,
    endTime: endTime,
    odoStartKm: odoStart,
    odoEndKm: odoEnd,
    parkingFeeVnd: parkingFee,
    acvFeeVnd: acvFee,
    vetcFeeVnd: vetcFee,
    fuelType: fuelType,
    fuelLiters: fuelLiters,
    refuelOdoKm: refuelOdo,
    refuelStation: refuelStation,
  );
}

Future<String?> showVoicePhraseInputDialog(
  BuildContext context, {
  required DriverStore store,
  String initialHint = '',
}) {
  final ctrl = TextEditingController(text: initialHint);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('dlg_drv_voice_phrase_input'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      titlePadding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      contentPadding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      title: Text(
        store.bi(
          '🎤 Đọc / Nhập nhanh cả chặng đi',
          '🎤 音声テキストから一括自動入力',
          '🎤 Quick Voice Phrase Auto-Fill',
        ),
        style: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w900,
          color: NoriColors.tealDark,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            store.bi(
              'Bấm phím 🎤 trên bàn phím điện thoại để đọc tự nhiên cả câu (hoặc gõ/chọn mẫu thử nhanh), hệ thống sẽ tự tách Từ/Đến, Giờ, KM và Phí:',
              'スマホキーボードの🎤で読み上げるか入力すると、区間・時刻・ODO・料金を自動振り分けします：',
              'Use your keyboard 🎤 mic or type a sentence to auto-fill route, times, ODO, and fees:',
            ),
            style: const TextStyle(fontSize: 12, color: NoriColors.textSub),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('inp_drv_voice_phrase_text'),
            controller: ctrl,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              hintText:
                  'Từ Myrcella Đào Tấn đến KCN Thăng Long, 7 giờ 30 đến 11 giờ 30, km đầu 45200 km cuối 45262, cầu phà 30 nghìn',
              hintStyle: const TextStyle(fontSize: 12.2),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              contentPadding: const EdgeInsets.all(12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('btn_drv_voice_sample_phrase'),
              onPressed: () {
                ctrl.text =
                    'Từ Myrcella Đào Tấn đến KCN Thăng Long, 7 giờ 30 đến 11 giờ 30, km đầu 45200 km cuối 45262, cầu phà 35 nghìn, đổ 38,5 lít xăng tại Petrolimex';
              },
              icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
              label: Text(
                store.bi('Điền câu mẫu thử nhanh', 'サンプル文を挿入', 'Try Sample'),
                style: const TextStyle(
                  fontSize: 11.8,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(store.bi('Hủy', 'キャンセル', 'Cancel')),
        ),
        FilledButton.icon(
          key: const ValueKey('btn_drv_apply_voice_phrase'),
          style: FilledButton.styleFrom(backgroundColor: NoriColors.teal),
          onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
          icon: const Icon(Icons.check_circle_outline, size: 17),
          label: Text(
            store.bi('Tách & Điền vào Form', 'フォームへ反映', 'Parse & Fill'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}
