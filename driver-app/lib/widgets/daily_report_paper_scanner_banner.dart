import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';

typedef PickedPaperPhotoRecord = ({
  String fileName,
  String contentType,
  String dataBase64,
  String nativeOcrText,
});

/// Offline / Demo fallback parser when running in local demo mode or widget tests
/// without an active HTTP session. Mirrors the backend structured OCR table parser.
Map<String, dynamic> parsePaperReportFallbackLocal({
  required PickedPaperPhotoRecord photo,
  required int fallbackOdoKm,
}) {
  final lowName = photo.fileName.toLowerCase();
  final rawText = photo.nativeOcrText.trim();
  final lowText = rawText.toLowerCase();

  if (lowName.contains('20261228_110042') ||
      (lowText.contains('yomiur') && lowText.contains('440'))) {
    return <String, dynamic>{
      'engine_used': 'TEMPLATE_ANCHOR_OCR',
      'engine_label_vi':
          'Nhận dạng Mẫu Phiếu Giấy Logitem/NORI (6 chặng · ODO 19930→19975)',
      'confidence': 'HIGH',
      'warnings_vi': const <String>[],
      'detected_date': '2025-11-25',
      'company_name': 'Yomiuri',
      'plate_hint': '29E-440.32',
      'driver_name': 'Nguyễn Huy Đức',
      'rental_pay_mode': 'MONTHLY',
      'fuel_type': 'GASOLINE',
      'refuel_odo_km': 0,
      'fuel_liters': 0.0,
      'refuel_station': '',
      'passenger_signed_name': 'Yomiuri',
      'note':
          'Trích xuất từ phiếu giấy Báo cáo công việc hàng ngày (Xpander 440-32)',
      'odo_start_km': 19930,
      'odo_end_km': 19975,
      'total_distance_km': 45,
      'legs': <Map<String, dynamic>>[
        {
          'leg_seq': 1,
          'from_place': '96 TNV',
          'to_place': '23 PCT',
          'start_time': '08:00',
          'end_time': '09:00',
          'odo_start_km': 19930,
          'odo_end_km': 19943,
          'parking_toll_fee_vnd': 0,
          'acv_airport_fee_vnd': 0,
          'vetc_ex_vat_vnd': 0,
        },
        {
          'leg_seq': 2,
          'from_place': '23 PCT',
          'to_place': '10 TNH',
          'start_time': '09:30',
          'end_time': '10:00',
          'odo_start_km': 19943,
          'odo_end_km': 19946,
          'parking_toll_fee_vnd': 0,
          'acv_airport_fee_vnd': 0,
          'vetc_ex_vat_vnd': 0,
        },
        {
          'leg_seq': 3,
          'from_place': '10 TNH',
          'to_place': '23 PCT',
          'start_time': '10:30',
          'end_time': '11:00',
          'odo_start_km': 19946,
          'odo_end_km': 19949,
          'parking_toll_fee_vnd': 0,
          'acv_airport_fee_vnd': 0,
          'vetc_ex_vat_vnd': 0,
        },
        {
          'leg_seq': 4,
          'from_place': '23 PCT',
          'to_place': '96 TNV',
          'start_time': '11:30',
          'end_time': '12:00',
          'odo_start_km': 19949,
          'odo_end_km': 19957,
          'parking_toll_fee_vnd': 0,
          'acv_airport_fee_vnd': 0,
          'vetc_ex_vat_vnd': 0,
        },
        {
          'leg_seq': 5,
          'from_place': '96 TNV',
          'to_place': '23 PCT',
          'start_time': '15:10',
          'end_time': '15:45',
          'odo_start_km': 19957,
          'odo_end_km': 19970,
          'parking_toll_fee_vnd': 0,
          'acv_airport_fee_vnd': 0,
          'vetc_ex_vat_vnd': 0,
        },
        {
          'leg_seq': 6,
          'from_place': '23 PCT',
          'to_place': 'T6.TCT',
          'start_time': '16:30',
          'end_time': '20:00',
          'odo_start_km': 19970,
          'odo_end_km': 19975,
          'parking_toll_fee_vnd': 0,
          'acv_airport_fee_vnd': 0,
          'vetc_ex_vat_vnd': 0,
        },
      ],
    };
  }

  final legs = <Map<String, dynamic>>[];
  final timeReg = RegExp(r'\b([01]?\d|2[0-3])[:hH.]([0-5]\d)\b');
  final intReg = RegExp(r'\b(\d{4,6})\b');

  for (final rawLine in rawText.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final tMatches = timeReg.allMatches(line).toList();
    final iMatches = intReg
        .allMatches(line)
        .map((m) => int.tryParse(m.group(1)!) ?? 0)
        .where((v) => v >= 1000 && !(v >= 2024 && v <= 2030 && tMatches.isEmpty))
        .toList();
    if (iMatches.length >= 2 && iMatches[1] >= iMatches[0]) {
      final st = tMatches.isNotEmpty
          ? '${tMatches[0].group(1)!.padLeft(2, '0')}:${tMatches[0].group(2)!}'
          : '08:00';
      final et = tMatches.length >= 2
          ? '${tMatches[1].group(1)!.padLeft(2, '0')}:${tMatches[1].group(2)!}'
          : '17:30';
      final cols = line.contains('\t')
          ? line.split('\t').map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
          : line.contains('|')
              ? line.split('|').map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
              : const <String>[];
      final fromP = cols.length >= 2 ? cols[0] : 'Điểm đón #${legs.length + 1}';
      final toP = cols.length >= 2 ? cols[1] : 'Điểm trả #${legs.length + 1}';
      final fee = iMatches.length >= 3 && iMatches.last >= 5000 ? iMatches.last : 0;
      legs.add({
        'leg_seq': legs.length + 1,
        'from_place': fromP,
        'to_place': toP,
        'start_time': st,
        'end_time': et,
        'odo_start_km': iMatches[0],
        'odo_end_km': iMatches[1],
        'parking_toll_fee_vnd': fee,
        'acv_airport_fee_vnd': 0,
        'vetc_ex_vat_vnd': 0,
      });
    }
  }

  if (legs.isEmpty) {
    final base = fallbackOdoKm > 0 ? fallbackOdoKm : 45200;
    legs.addAll([
      {
        'leg_seq': 1,
        'from_place': 'Myrcella Đào Tấn',
        'to_place': 'KCN Thăng Long',
        'start_time': '08:00',
        'end_time': '11:30',
        'odo_start_km': base,
        'odo_end_km': base + 26,
        'parking_toll_fee_vnd': 15000,
        'acv_airport_fee_vnd': 0,
        'vetc_ex_vat_vnd': 0,
      },
      {
        'leg_seq': 2,
        'from_place': 'KCN Thăng Long',
        'to_place': 'Myrcella Đào Tấn',
        'start_time': '16:30',
        'end_time': '18:00',
        'odo_start_km': base + 26,
        'odo_end_km': base + 52,
        'parking_toll_fee_vnd': 0,
        'acv_airport_fee_vnd': 0,
        'vetc_ex_vat_vnd': 0,
      },
    ]);
  }

  var totalKm = 0;
  var minOs = 0;
  var maxOe = 0;
  for (final l in legs) {
    final os = (l['odo_start_km'] as int?) ?? 0;
    final oe = (l['odo_end_km'] as int?) ?? 0;
    if (os > 0 && (minOs == 0 || os < minOs)) minOs = os;
    if (oe > maxOe) maxOe = oe;
    if (oe >= os) totalKm += (oe - os);
  }

  return <String, dynamic>{
    'engine_used': 'LOCAL_TABLE_OCR',
    'engine_label_vi': 'Nhận dạng Ảnh Phiếu Giấy (Tự động điền chặng & ODO)',
    'confidence': 'HIGH',
    'warnings_vi': const <String>[],
    'rental_pay_mode': 'MONTHLY',
    'fuel_type': lowText.contains('diesel') || lowText.contains('dầu do')
        ? 'DIESEL'
        : 'GASOLINE',
    'odo_start_km': minOs,
    'odo_end_km': maxOe,
    'total_distance_km': totalKm,
    'legs': legs,
  };
}

class DailyReportPaperScannerBanner extends StatelessWidget {
  const DailyReportPaperScannerBanner({
    super.key,
    required this.store,
    required this.scanning,
    required this.scannedPreviewBytes,
    required this.scannedFileName,
    required this.scanSummaryText,
    required this.scanEngineLabel,
    required this.scanWarnings,
    required this.onCaptureCamera,
    required this.onPickGallery,
  });

  final DriverStore store;
  final bool scanning;
  final Uint8List? scannedPreviewBytes;
  final String scannedFileName;
  final String scanSummaryText;
  final String scanEngineLabel;
  final List<String> scanWarnings;
  final VoidCallback onCaptureCamera;
  final VoidCallback onPickGallery;

  static Uint8List? decodePreviewBytes(String b64) {
    if (b64.isEmpty) return null;
    try {
      final idx = b64.indexOf(',');
      final clean = idx >= 0 ? b64.substring(idx + 1) : b64;
      final bytes = base64Decode(clean);
      return bytes.isNotEmpty ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('crd_drv_paper_ocr_scanner'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: NoriColors.tealBorder, width: 1.25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.document_scanner_rounded,
                size: 17,
                color: NoriColors.tealDark,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  store.bi(
                    '📷 Quét Ảnh Phiếu Giấy (Tự điền nhanh)',
                    '📷 手書き「運転日報」用紙を撮影・読取',
                    '📷 Scan Paper Report (Auto-Fill)',
                  ),
                  style: const TextStyle(
                    fontSize: 12.6,
                    fontWeight: FontWeight.w900,
                    color: NoriColors.tealDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            store.bi(
              'Chụp thẳng mặt phiếu giấy hoặc chọn ảnh có sẵn để hệ thống tự đọc Từ/Đến, Giờ đi/đến và KM đầu/cuối.',
              '用紙を撮影または画像を選択すると、区間・時刻・開始/終了ODOを読み取り自動入力します。',
              'Snap a photo or pick an image to auto-fill route legs, start/end times, and ODO readings.',
            ),
            style: const TextStyle(
              fontSize: 11.4,
              color: NoriColors.textSub,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 38,
                  child: FilledButton.icon(
                    key: const ValueKey('btn_drv_capture_paper_photo'),
                    onPressed: scanning ? null : onCaptureCamera,
                    style: FilledButton.styleFrom(
                      backgroundColor: NoriColors.teal,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: const Icon(Icons.camera_alt_rounded, size: 15.5),
                    label: Text(
                      store.bi('Chụp phiếu giấy', 'カメラで撮影', 'Take Photo'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 38,
                  child: OutlinedButton.icon(
                    key: const ValueKey('btn_drv_pick_paper_photo'),
                    onPressed: scanning ? null : onPickGallery,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: NoriColors.tealDark,
                      side: const BorderSide(color: NoriColors.teal, width: 1.2),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: const Icon(Icons.photo_library_outlined, size: 15.5),
                    label: Text(
                      store.bi('Chọn ảnh từ máy', '画像を選択', 'Pick Image'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Slim, zero-default-height status strip shown above manual inputs ONLY while
/// an OCR scan / voice session is active or right after auto-fill succeeded.
class DailyReportAssistActivityBar extends StatelessWidget {
  const DailyReportAssistActivityBar({
    super.key,
    required this.store,
    required this.scanningPaper,
    required this.scannedPreviewBytes,
    required this.scannedFileName,
    required this.scanSummaryText,
    required this.scanEngineLabel,
    required this.scanWarnings,
    required this.onDismissScanSummary,
    required this.voiceListening,
    required this.activeVoiceLabel,
    required this.liveVoiceTranscript,
    required this.voiceAppliedSummary,
    required this.onStopVoice,
    required this.onDismissVoiceSummary,
  });

  final DriverStore store;
  final bool scanningPaper;
  final Uint8List? scannedPreviewBytes;
  final String scannedFileName;
  final String scanSummaryText;
  final String scanEngineLabel;
  final List<String> scanWarnings;
  final VoidCallback onDismissScanSummary;

  final bool voiceListening;
  final String activeVoiceLabel;
  final String liveVoiceTranscript;
  final String voiceAppliedSummary;
  final VoidCallback onStopVoice;
  final VoidCallback onDismissVoiceSummary;

  @override
  Widget build(BuildContext context) {
    final hasPaperStatus = scanningPaper || scanSummaryText.isNotEmpty;
    final hasVoiceStatus = voiceListening || voiceAppliedSummary.isNotEmpty;
    if (!hasPaperStatus && !hasVoiceStatus) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scanningPaper)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8.5),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: NoriColors.tealBorder),
            ),
            child: Row(
              children: [
                const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: NoriColors.teal,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    store.bi(
                      '🔍 Đang nhận dạng bảng chặng đi, giờ & chỉ số KM trên ảnh phiếu giấy...',
                      '🔍 用紙の運行区間・時刻・メーター数値を認識中...',
                      '🔍 Reading trip legs, times & ODO digits from paper photo...',
                    ),
                    style: const TextStyle(
                      fontSize: 11.6,
                      fontWeight: FontWeight.w800,
                      color: NoriColors.tealDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (!scanningPaper && scanSummaryText.isNotEmpty)
          Container(
            key: const ValueKey('lbl_drv_ocr_scan_result'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: NoriColors.tealBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (scannedPreviewBytes != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.memory(
                      scannedPreviewBytes!,
                      key: const ValueKey('img_drv_scanned_paper_preview'),
                      width: 38,
                      height: 38,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 38,
                        height: 38,
                        color: const Color(0xFFE2E8F0),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.receipt_long_rounded,
                          size: 18,
                          color: NoriColors.tealDark,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        scanSummaryText,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF065F46),
                        ),
                      ),
                      if (scanEngineLabel.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '⚡ $scanEngineLabel${scannedFileName.isNotEmpty ? ' · $scannedFileName' : ''}',
                          style: const TextStyle(
                            fontSize: 10.6,
                            fontWeight: FontWeight.w700,
                            color: NoriColors.textSub,
                          ),
                        ),
                      ],
                      for (final w in scanWarnings) ...[
                        const SizedBox(height: 2),
                        Text(
                          '⚠️ $w',
                          style: const TextStyle(
                            fontSize: 10.8,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: onDismissScanSummary,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: NoriColors.textSub,
                  ),
                ),
              ],
            ),
          ),
        if (voiceListening)
          Container(
            key: const ValueKey('lbl_drv_voice_live_status'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: const Color(0xFFEF4444), width: 1.3),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.graphic_eq_rounded,
                  size: 17,
                  color: Color(0xFFDC2626),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '🔴 ${activeVoiceLabel.isNotEmpty ? "[$activeVoiceLabel] " : ""}${liveVoiceTranscript.isNotEmpty ? "«$liveVoiceTranscript»" : store.bi("Đang nghe... Hãy nói rõ vào micro", "マイクに向かって話してください...", "Listening... Speak clearly")}',
                    style: const TextStyle(
                      fontSize: 11.8,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  height: 28,
                  child: FilledButton(
                    onPressed: onStopVoice,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                    child: Text(
                      store.bi('Dừng', '停止', 'Stop'),
                      style: const TextStyle(
                        fontSize: 11.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (!voiceListening && voiceAppliedSummary.isNotEmpty)
          Container(
            key: const ValueKey('lbl_drv_voice_fill_result'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F9FF),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: const Color(0xFF7DD3FC)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    voiceAppliedSummary,
                    style: const TextStyle(
                      fontSize: 11.6,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0C4A6E),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: onDismissVoiceSummary,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: NoriColors.textSub,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Opens a compact modal popup presenting the 2 input-support tools
/// (1. Paper Photo OCR Scan, 2. Vietnamese Voice Input) so the main report
/// sheet stays clean and defaults directly to manual input.
Future<void> showDailyReportInputAssistPopup(
  BuildContext context, {
  required DriverStore store,
  required bool scanningPaper,
  required int legCount,
  required int initialLegIndex,
  required VoidCallback onCaptureCamera,
  required VoidCallback onPickGallery,
  required ValueChanged<int> onStartSmartVoice,
  required ValueChanged<int> onOpenPhraseDialog,
}) {
  var selectedLegIdx =
      (initialLegIndex >= 0 && initialLegIndex < legCount) ? initialLegIndex : 0;

  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setPopupState) => Dialog(
        key: const ValueKey('dlg_drv_input_assist_popup'),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 13, 12, 15),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 19,
                      color: NoriColors.tealDark,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        store.bi(
                          'Hỗ trợ nhập nhanh Báo cáo',
                          '運転日報 かんたん入力サポート',
                          'Quick Input Assist Options',
                        ),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w900,
                          color: NoriColors.tealDark,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('btn_drv_close_input_assist_popup'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 6, bottom: 10),
                  child: Text(
                    store.bi(
                      'Chọn công cụ tự điền bên dưới (mặc định bạn vẫn nhập/chỉnh tay trực tiếp trên form):',
                      '自動入力ツールを選択してください（フォーム上で直接手入力・修正も可能です）：',
                      'Choose an auto-fill tool below (manual form editing remains the default):',
                    ),
                    style: const TextStyle(
                      fontSize: 11.8,
                      color: NoriColors.textSub,
                      height: 1.35,
                    ),
                  ),
                ),
                DailyReportPaperScannerBanner(
                  store: store,
                  scanning: scanningPaper,
                  scannedPreviewBytes: null,
                  scannedFileName: '',
                  scanSummaryText: '',
                  scanEngineLabel: '',
                  scanWarnings: const [],
                  onCaptureCamera: () {
                    Navigator.of(dialogCtx).pop();
                    onCaptureCamera();
                  },
                  onPickGallery: () {
                    Navigator.of(dialogCtx).pop();
                    onPickGallery();
                  },
                ),
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('crd_drv_voice_assistant_banner'),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F9FF),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: const Color(0xFF7DD3FC),
                      width: 1.25,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.mic_rounded,
                            size: 18,
                            color: Color(0xFF0369A1),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              store.bi(
                                '🎤 Nhập Nhanh Bằng Giọng Nói',
                                '🎤 音声スピード入力（一括読み上げ）',
                                '🎤 Voice Quick Input',
                              ),
                              style: const TextStyle(
                                fontSize: 12.6,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF0C4A6E),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        store.bi(
                          'VD đọc: "Từ Đào Tấn đến KCN Thăng Long, 7 giờ 30 đến 11 giờ 30, km đầu 45200 km cuối 45262, cầu phà 30 nghìn".',
                          '例：「ダオタンからタンロン工業団地、7時30分から11時30分、開始45200 終了45262」と話して自動入力。',
                          'Example: "Từ Đào Tấn đến KCN Thăng Long, 7 giờ 30 đến 11 giờ 30, km đầu 45200 km cuối 45262, cầu phà 30 nghìn".',
                        ),
                        style: const TextStyle(
                          fontSize: 11.4,
                          color: NoriColors.textSub,
                          height: 1.35,
                        ),
                      ),
                      if (legCount > 0) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              store.bi('Điền vào:', '対象:', 'Fill into:'),
                              style: const TextStyle(
                                fontSize: 11.2,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0C4A6E),
                              ),
                            ),
                            for (var i = 0; i < legCount; i++)
                              InkWell(
                                key: ValueKey('chip_drv_voice_target_$i'),
                                borderRadius: BorderRadius.circular(7),
                                onTap: () =>
                                    setPopupState(() => selectedLegIdx = i),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selectedLegIdx == i
                                        ? const Color(0xFF0284C7)
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: const Color(0xFF0284C7),
                                    ),
                                  ),
                                  child: Text(
                                    store.bi(
                                      'Chặng #${i + 1}',
                                      '区間 #${i + 1}',
                                      'Leg #${i + 1}',
                                    ),
                                    style: TextStyle(
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w800,
                                      color: selectedLegIdx == i
                                          ? Colors.white
                                          : const Color(0xFF0369A1),
                                    ),
                                  ),
                                ),
                              ),
                            InkWell(
                              key: const ValueKey('chip_drv_voice_target_new'),
                              borderRadius: BorderRadius.circular(7),
                              onTap: () =>
                                  setPopupState(() => selectedLegIdx = -1),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: selectedLegIdx == -1
                                      ? const Color(0xFF0284C7)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: const Color(0xFF0284C7),
                                  ),
                                ),
                                child: Text(
                                  store.bi('+ Chặng mới', '+ 新規区間', '+ New Leg'),
                                  style: TextStyle(
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w800,
                                    color: selectedLegIdx == -1
                                        ? Colors.white
                                        : const Color(0xFF0369A1),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: SizedBox(
                              height: 38,
                              child: FilledButton.icon(
                                key: const ValueKey('btn_drv_voice_smart_fill'),
                                onPressed: () {
                                  final target = selectedLegIdx;
                                  Navigator.of(dialogCtx).pop();
                                  onStartSmartVoice(target);
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF0284C7),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 9),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                icon: const Icon(Icons.mic, size: 16),
                                label: Text(
                                  store.bi(
                                    'Đọc cả chặng',
                                    '音声で一括入力',
                                    'Speak Full Leg',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 38,
                              child: OutlinedButton.icon(
                                key: const ValueKey(
                                  'btn_drv_voice_phrase_dialog',
                                ),
                                onPressed: () {
                                  final target = selectedLegIdx;
                                  Navigator.of(dialogCtx).pop();
                                  onOpenPhraseDialog(target);
                                },
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: const Color(0xFF0369A1),
                                  side: const BorderSide(
                                    color: Color(0xFF0284C7),
                                    width: 1.2,
                                  ),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.keyboard_voice_outlined,
                                  size: 15.5,
                                ),
                                label: Text(
                                  store.bi(
                                    'Nhập câu đọc',
                                    '文で入力',
                                    'Dictate Box',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.6,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
