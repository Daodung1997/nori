import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../core/utils/nori_number_formatter.dart';
import '../services/nori_transport.dart';
import '../state/driver_store.dart';
import 'daily_report_paper_scanner_banner.dart';
import 'daily_report_spacious_widgets.dart';
import 'daily_report_voice_assistant.dart';

class _EditableLegItem {
  _EditableLegItem({
    required String from,
    required String to,
    required String startTime,
    required String endTime,
    required int odoStart,
    required int odoEnd,
    int parkingFee = 0,
    int acvFee = 0,
    int vetcFee = 0,
  })  : fromCtrl = TextEditingController(text: from),
        toCtrl = TextEditingController(text: to),
        startCtrl = TextEditingController(text: startTime),
        endCtrl = TextEditingController(text: endTime),
        odoStartCtrl = TextEditingController(
          text: NoriNumberFormat.formatInt(odoStart),
        ),
        odoEndCtrl = TextEditingController(
          text: NoriNumberFormat.formatInt(odoEnd),
        ),
        parkingCtrl = TextEditingController(
          text: NoriNumberFormat.formatInt(parkingFee, emptyWhenZero: true),
        ),
        acvCtrl = TextEditingController(
          text: NoriNumberFormat.formatInt(acvFee, emptyWhenZero: true),
        ),
        vetcCtrl = TextEditingController(
          text: NoriNumberFormat.formatInt(vetcFee, emptyWhenZero: true),
        );

  final TextEditingController fromCtrl;
  final TextEditingController toCtrl;
  final TextEditingController startCtrl;
  final TextEditingController endCtrl;
  final TextEditingController odoStartCtrl;
  final TextEditingController odoEndCtrl;
  final TextEditingController parkingCtrl;
  final TextEditingController acvCtrl;
  final TextEditingController vetcCtrl;

  void dispose() {
    fromCtrl.dispose();
    toCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    odoStartCtrl.dispose();
    odoEndCtrl.dispose();
    parkingCtrl.dispose();
    acvCtrl.dispose();
    vetcCtrl.dispose();
  }
}

class DailyWorkingReportSheet extends StatefulWidget {
  const DailyWorkingReportSheet({
    super.key,
    required this.store,
    required this.vehicleId,
    required this.plateNo,
    this.targetDateIso,
    this.forceReadOnly = false,
    this.initialPickedPhoto,
  });

  final DriverStore store;
  final String vehicleId;
  final String plateNo;
  final String? targetDateIso;
  final bool forceReadOnly;
  final PickedPaperPhotoRecord? initialPickedPhoto;

  static const List<({String key, String vi, String ja, String en})>
      checklist16Items = [
    (key: 'engine_oil', vi: 'Dầu máy', ja: 'エンジンオイル', en: 'Engine Oil'),
    (key: 'brakes', vi: 'Phanh', ja: 'ブレーキ', en: 'Brakes'),
    (key: 'brake_fluid', vi: 'Dầu phanh', ja: 'ブレーキオイル', en: 'Brake Fluid'),
    (key: 'lights_system', vi: 'Hệ thống đèn xe', ja: 'ライト類', en: 'Lights'),
    (key: 'ac_system', vi: 'Điều hòa', ja: 'エアコン', en: 'Air Conditioning'),
    (key: 'battery', vi: 'Ắc quy', ja: 'バッテリー', en: 'Battery'),
    (
      key: 'power_steering_oil',
      vi: 'Dầu trợ lực tay lái',
      ja: 'パワステオイル',
      en: 'Power Steering',
    ),
    (
      key: 'engine_coolant',
      vi: 'Nước làm mát động cơ',
      ja: '冷却水',
      en: 'Engine Coolant',
    ),
    (
      key: 'transport_contract',
      vi: 'Hợp đồng vận chuyển',
      ja: '運送契約書',
      en: 'Transport Contract',
    ),
    (
      key: 'rental_contract',
      vi: 'Hợp đồng thuê xe',
      ja: '車両賃貸契約書',
      en: 'Rental Contract',
    ),
    (
      key: 'vehicle_papers',
      vi: 'Giấy tờ xe',
      ja: '車検証・書類',
      en: 'Vehicle Papers',
    ),
    (
      key: 'tires_and_tools',
      vi: 'Lốp và dụng cụ lốp',
      ja: 'タイヤ・工具',
      en: 'Tires & Tools',
    ),
    (
      key: 'clean_and_neat',
      vi: 'Xe sạch và gọn gàng',
      ja: '車内清掃・整頓',
      en: 'Clean & Neat',
    ),
    (key: 'seatbelts', vi: 'Dây an toàn', ja: 'シートベルト', en: 'Seatbelts'),
    (key: 'wipers', vi: 'Gạt mưa', ja: 'ワイパー', en: 'Wipers'),
    (
      key: 'washer_fluid',
      vi: 'Nước rửa kính',
      ja: 'ウォッシャー液',
      en: 'Washer Fluid',
    ),
  ];

  static Future<void> show(
    BuildContext context, {
    required DriverStore store,
    required String vehicleId,
    required String plateNo,
    String? targetDateIso,
    bool forceReadOnly = false,
    PickedPaperPhotoRecord? initialPickedPhoto,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.94,
        child: DailyWorkingReportSheet(
          store: store,
          vehicleId: vehicleId,
          plateNo: plateNo,
          targetDateIso: targetDateIso,
          forceReadOnly: forceReadOnly,
          initialPickedPhoto: initialPickedPhoto,
        ),
      ),
    );
  }

  @override
  State<DailyWorkingReportSheet> createState() =>
      _DailyWorkingReportSheetState();
}

class _DailyWorkingReportSheetState extends State<DailyWorkingReportSheet> {
  final List<_EditableLegItem> _legs = [];
  final Map<String, bool> _checklist = {
    for (final item in DailyWorkingReportSheet.checklist16Items) item.key: true,
  };

  String _rentalPayMode = 'MONTHLY';
  String _selectedFuelType = 'GASOLINE';
  bool _remoteReadOnly = false;
  final TextEditingController _refuelOdoCtrl = TextEditingController();
  final TextEditingController _refuelStationCtrl = TextEditingController();
  final TextEditingController _fuelLitersCtrl = TextEditingController();
  final TextEditingController _passengerSignCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  bool _loadingRemote = false;
  bool _submitting = false;
  bool _scanningPaper = false;
  Uint8List? _scannedPreviewBytes;
  String _scannedFileName = '';
  String _scanSummaryText = '';
  String _scanEngineLabel = '';
  List<String> _scanWarnings = const [];

  bool _voiceListening = false;
  String _activeVoiceSlot = '';
  String _activeVoiceLabel = '';
  String _liveVoiceTranscript = '';
  String _voiceAppliedSummary = '';

  DriverStore get store => widget.store;
  String get _effectiveDateIso =>
      (widget.targetDateIso != null && widget.targetDateIso!.trim().isNotEmpty)
          ? widget.targetDateIso!.trim()
          : NoriI18n.todayIso;
  bool get _isReadOnly =>
      widget.forceReadOnly ||
      _remoteReadOnly ||
      (_effectiveDateIso.compareTo(NoriI18n.todayIso) < 0);
  String get _voiceLangCode => switch (store.lang) {
        AppLang.ja => 'ja',
        AppLang.en => 'en',
        AppLang.vi => 'vi',
      };

  @override
  void initState() {
    super.initState();
    final veh = store.vehicleById(widget.vehicleId);
    if (veh != null && veh.isDiesel) {
      _selectedFuelType = 'DIESEL';
    }
    _seedInitialLegsFromStore();
    if (widget.initialPickedPhoto != null) {
      final initialPhoto = widget.initialPickedPhoto!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_processPickedPaperPhoto(initialPhoto));
        }
      });
    } else if (store.isLiveMode && store.apiClient.hasSessionCredentials) {
      unawaited(_hydrateExistingReport());
    }
  }

  Future<void> _startVoiceForSingleField({
    required String slotId,
    required String fieldLabel,
    required TextEditingController ctrl,
    required DailyReportVoiceFieldKind kind,
    ValueChanged<String>? afterApplied,
  }) async {
    if (_isReadOnly) return;
    if (_voiceListening) {
      stopPlatformVoiceRecognition();
      if (_activeVoiceSlot == slotId) {
        setState(() {
          _voiceListening = false;
          _activeVoiceSlot = '';
          _activeVoiceLabel = '';
        });
        return;
      }
    }

    setState(() {
      _voiceListening = true;
      _activeVoiceSlot = slotId;
      _activeVoiceLabel = fieldLabel;
      _liveVoiceTranscript = '';
    });

    final spoken = await requestPlatformVoiceRecognition(
      langCode: _voiceLangCode,
      prompt: fieldLabel,
      onPartialTranscript: (partial) {
        if (mounted) {
          setState(() => _liveVoiceTranscript = partial);
        }
      },
    );
    if (!mounted) return;
    setState(() {
      _voiceListening = false;
      _activeVoiceSlot = '';
      _activeVoiceLabel = '';
    });

    if (spoken == '__DENIED__') {
      store.emitToast(
        store.bi(
          '⚠️ Chưa cấp quyền Micro. Vui lòng bật quyền Micro cho trình duyệt / ứng dụng.',
          '⚠️ マイク権限が許可されていません。設定からマイクを許可してください。',
          '⚠️ Microphone permission denied. Enable microphone access in settings.',
        ),
        forceType: NoriMsgType.error,
      );
      return;
    }
    if (spoken == '__UNSUPPORTED__') {
      await _openVoicePhraseDialogAndApply(targetLegIndex: 0);
      return;
    }
    if (spoken == null || spoken.trim().isEmpty) return;

    final normalized = normalizeVoiceForSingleField(spoken, kind);
    if (normalized.isEmpty) return;
    final formattedVal = switch (kind) {
      DailyReportVoiceFieldKind.odometerKm ||
      DailyReportVoiceFieldKind.currencyVnd =>
        NoriNumberFormat.formatRawText(normalized),
      DailyReportVoiceFieldKind.litersDecimal =>
        NoriNumberFormat.formatRawText(
          normalized,
          allowDecimal: true,
          treatSingleCommaAsDecimal: true,
        ),
      _ => normalized,
    };
    setState(() {
      ctrl.text = formattedVal;
      _liveVoiceTranscript = spoken.trim();
      _voiceAppliedSummary = store.bi(
        '✅ Đã điền bằng giọng nói vào [$fieldLabel]: $formattedVal',
        '✅ [$fieldLabel] に音声入力しました: $formattedVal',
        '✅ Voice filled [$fieldLabel]: $formattedVal',
      );
    });
    afterApplied?.call(formattedVal);
  }

  Future<void> _toggleSmartVoiceForLeg({int? targetLegIndex}) async {
    if (_isReadOnly) return;
    final slotKey = targetLegIndex != null ? 'full_leg_$targetLegIndex' : 'full_smart';
    if (_voiceListening) {
      stopPlatformVoiceRecognition();
      setState(() {
        _voiceListening = false;
        _activeVoiceSlot = '';
        _activeVoiceLabel = '';
      });
      return;
    }

    final label = targetLegIndex != null
        ? store.bi('Chặng #${targetLegIndex + 1}', '区間 #${targetLegIndex + 1}', 'Leg #${targetLegIndex + 1}')
        : store.bi('Đọc cả chặng & chi phí', '区間・費用一括', 'Full Leg & Fees');

    setState(() {
      _voiceListening = true;
      _activeVoiceSlot = slotKey;
      _activeVoiceLabel = label;
      _liveVoiceTranscript = '';
    });

    final spoken = await requestPlatformVoiceRecognition(
      langCode: _voiceLangCode,
      prompt: label,
      onPartialTranscript: (partial) {
        if (mounted) {
          setState(() => _liveVoiceTranscript = partial);
        }
      },
    );
    if (!mounted) return;
    setState(() {
      _voiceListening = false;
      _activeVoiceSlot = '';
      _activeVoiceLabel = '';
    });

    if (spoken == '__DENIED__') {
      store.emitToast(
        store.bi(
          '⚠️ Chưa cấp quyền Micro. Vui lòng cho phép Micro hoặc bấm «Nhập câu đọc».',
          '⚠️ マイク権限が拒否されました。マイクを許可するか「文で一括入力」をご利用ください。',
          '⚠️ Microphone permission denied. Grant mic access or use Dictate Box.',
        ),
        forceType: NoriMsgType.error,
      );
      return;
    }
    if (spoken == '__UNSUPPORTED__') {
      await _openVoicePhraseDialogAndApply(targetLegIndex: targetLegIndex);
      return;
    }
    if (spoken == null || spoken.trim().isEmpty) return;

    _applyParsedSpokenPhrase(spoken.trim(), targetLegIndex: targetLegIndex);
  }

  Future<void> _openVoicePhraseDialogAndApply({int? targetLegIndex}) async {
    if (_isReadOnly) return;
    final phrase = await showVoicePhraseInputDialog(context, store: store);
    if (!mounted || phrase == null || phrase.trim().isEmpty) return;
    _applyParsedSpokenPhrase(phrase.trim(), targetLegIndex: targetLegIndex);
  }

  int get _defaultVoiceTargetLegIndex {
    for (var i = 0; i < _legs.length; i++) {
      if (_legs[i].fromCtrl.text.trim().isEmpty ||
          _legs[i].toCtrl.text.trim().isEmpty) {
        return i;
      }
    }
    return 0;
  }

  void _applyParsedSpokenPhrase(String phrase, {int? targetLegIndex}) {
    final parsed = parseSpokenDailyReportCommand(phrase);
    if (!parsed.hasAnyField) {
      setState(() {
        _noteCtrl.text = _noteCtrl.text.trim().isEmpty
            ? phrase
            : '${_noteCtrl.text.trim()}; $phrase';
        _liveVoiceTranscript = phrase;
        _voiceAppliedSummary = store.bi(
          '📝 Chưa nhận diện rõ cấu trúc Từ/Đến/KM — đã lưu nguyên văn vào ô Ghi chú thêm.',
          '📝 区間/ODO形式が検出されなかったため備考欄へ反映しました。',
          '📝 Saved spoken sentence into Additional Notes.',
        );
      });
      return;
    }

    if (_legs.isEmpty || targetLegIndex == -1) {
      _addNextChainedLeg();
    }
    final resolvedIdx = targetLegIndex == -1
        ? (_legs.length - 1)
        : (targetLegIndex != null &&
                targetLegIndex >= 0 &&
                targetLegIndex < _legs.length)
            ? targetLegIndex
            : _defaultVoiceTargetLegIndex;
    final leg = _legs[resolvedIdx.clamp(0, _legs.length - 1)];
    final idx = resolvedIdx.clamp(0, _legs.length - 1);
    final appliedParts = <String>[];

    setState(() {
      if (parsed.fromPlace != null && parsed.fromPlace!.isNotEmpty) {
        leg.fromCtrl.text = parsed.fromPlace!;
        appliedParts.add('Từ: ${parsed.fromPlace}');
      }
      if (parsed.toPlace != null && parsed.toPlace!.isNotEmpty) {
        leg.toCtrl.text = parsed.toPlace!;
        appliedParts.add('Đến: ${parsed.toPlace}');
      }
      if (parsed.startTime != null) {
        leg.startCtrl.text = parsed.startTime!;
        appliedParts.add('Giờ đi: ${parsed.startTime}');
      }
      if (parsed.endTime != null) {
        leg.endCtrl.text = parsed.endTime!;
        appliedParts.add('Giờ đến: ${parsed.endTime}');
      }
      if (parsed.odoStartKm != null && parsed.odoStartKm! > 0) {
        leg.odoStartCtrl.text = NoriNumberFormat.formatInt(parsed.odoStartKm);
        appliedParts.add('KM đầu: ${leg.odoStartCtrl.text}');
      }
      if (parsed.odoEndKm != null && parsed.odoEndKm! > 0) {
        leg.odoEndCtrl.text = NoriNumberFormat.formatInt(parsed.odoEndKm);
        appliedParts.add('KM cuối: ${leg.odoEndCtrl.text}');
      }
      if (parsed.parkingFeeVnd != null && parsed.parkingFeeVnd! > 0) {
        leg.parkingCtrl.text = NoriNumberFormat.formatInt(parsed.parkingFeeVnd);
        appliedParts.add('Cầu phà/Đỗ xe: ${leg.parkingCtrl.text} đ');
      }
      if (parsed.acvFeeVnd != null && parsed.acvFeeVnd! > 0) {
        leg.acvCtrl.text = NoriNumberFormat.formatInt(parsed.acvFeeVnd);
        appliedParts.add('ACV: ${leg.acvCtrl.text} đ');
      }
      if (parsed.vetcFeeVnd != null && parsed.vetcFeeVnd! > 0) {
        leg.vetcCtrl.text = NoriNumberFormat.formatInt(parsed.vetcFeeVnd);
        appliedParts.add('VETC: ${leg.vetcCtrl.text} đ');
      }
      if (parsed.fuelType != null) {
        _selectedFuelType = parsed.fuelType!;
      }
      if (parsed.fuelLiters != null && parsed.fuelLiters! > 0) {
        _fuelLitersCtrl.text =
            NoriNumberFormat.formatDouble(parsed.fuelLiters, maxDecimals: 1);
        appliedParts.add('Nhiên liệu: ${_fuelLitersCtrl.text} L');
      }
      if (parsed.refuelOdoKm != null && parsed.refuelOdoKm! > 0) {
        _refuelOdoCtrl.text = NoriNumberFormat.formatInt(parsed.refuelOdoKm);
      }
      if (parsed.refuelStation != null && parsed.refuelStation!.isNotEmpty) {
        _refuelStationCtrl.text = parsed.refuelStation!;
        appliedParts.add('Trạm: ${parsed.refuelStation}');
      }

      _liveVoiceTranscript = phrase;
      _voiceAppliedSummary =
          '✅ Chặng #${idx + 1}: ${appliedParts.join(' · ')}';
    });

    store.emitToast(
      store.bi(
        '🎤 Đã tự động điền thông tin giọng nói vào Chặng #${idx + 1}!',
        '🎤 音声認識結果を区間 #${idx + 1} に自動入力しました！',
        '🎤 Voice input applied to Leg #${idx + 1}!',
      ),
      forceType: NoriMsgType.success,
    );
  }

  Future<void> _pickAndScanPaperPhoto({required bool preferCamera}) async {
    if (_isReadOnly || _scanningPaper) return;
    final picked = await pickPlatformReportPhoto(preferCamera: preferCamera);
    if (picked == null || !mounted) return;
    await _processPickedPaperPhoto(picked);
  }

  Future<void> _processPickedPaperPhoto(PickedPaperPhotoRecord picked) async {
    if (!mounted) return;
    setState(() {
      _scanningPaper = true;
      _scannedFileName = picked.fileName;
      _scannedPreviewBytes =
          DailyReportPaperScannerBanner.decodePreviewBytes(picked.dataBase64);
      _scanWarnings = const [];
    });
    try {
      final veh = store.vehicleById(widget.vehicleId);
      final fallbackOdo = veh?.odo ?? _computedDayOdoStart;
      Map<String, dynamic>? ocrData;
      if (store.isLiveMode && store.apiClient.hasSessionCredentials) {
        ocrData = await store.apiClient.scanDailyWorkingReportImageRemote(
          fileName: picked.fileName,
          contentType: picked.contentType,
          dataBase64: picked.dataBase64,
          nativeOcrText: picked.nativeOcrText,
          vehicleId: widget.vehicleId,
          fallbackOdoKm: fallbackOdo > 0 ? fallbackOdo : 20000,
        );
      }
      ocrData ??= parsePaperReportFallbackLocal(
        photo: picked,
        fallbackOdoKm: fallbackOdo > 0 ? fallbackOdo : 20000,
      );
      if (!mounted) return;
      _applyScannedOcrData(ocrData);
    } finally {
      if (mounted) setState(() => _scanningPaper = false);
    }
  }

  void _applyScannedOcrData(Map<String, dynamic> data) {
    final rawLegs = data['legs'] is List
        ? (data['legs'] as List).whereType<Map>().toList()
        : const <Map>[];
    final warnings = data['warnings_vi'] is List
        ? (data['warnings_vi'] as List).map((e) => e.toString()).toList()
        : const <String>[];

    setState(() {
      final payMode = (data['rental_pay_mode'] ?? '').toString().toUpperCase();
      if (payMode == 'MONTHLY' ||
          payMode == 'SPOT' ||
          payMode == 'PAY_NOW' ||
          payMode == 'PAY_LATER') {
        _rentalPayMode = payMode;
      }

      final fType = (data['fuel_type'] ?? '').toString().toUpperCase();
      if (fType == 'DIESEL' || fType == 'GASOLINE') {
        _selectedFuelType = fType;
      }
      final rOdo = (data['refuel_odo_km'] as num?)?.toInt() ?? 0;
      if (rOdo > 0) _refuelOdoCtrl.text = NoriNumberFormat.formatInt(rOdo);
      final fLiters = (data['fuel_liters'] as num?)?.toDouble() ?? 0.0;
      if (fLiters > 0) {
        _fuelLitersCtrl.text =
            NoriNumberFormat.formatDouble(fLiters, maxDecimals: 1);
      }
      final st = (data['refuel_station'] ?? '').toString().trim();
      if (st.isNotEmpty) _refuelStationCtrl.text = st;

      final paxSign = (data['passenger_signed_name'] ?? '').toString().trim();
      final compName = (data['company_name'] ?? '').toString().trim();
      if (paxSign.isNotEmpty) {
        _passengerSignCtrl.text = paxSign;
      } else if (compName.isNotEmpty && _passengerSignCtrl.text.trim().isEmpty) {
        _passengerSignCtrl.text = compName;
      }

      final noteStr = (data['note'] ?? '').toString().trim();
      if (noteStr.isNotEmpty) _noteCtrl.text = noteStr;

      if (data['checklist'] is Map) {
        final rawChk = data['checklist'] as Map;
        for (final e in rawChk.entries) {
          final k = e.key.toString();
          if (_checklist.containsKey(k)) _checklist[k] = e.value == true;
        }
      }

      if (rawLegs.isNotEmpty) {
        for (final l in _legs) {
          l.dispose();
        }
        _legs.clear();
        for (final rl in rawLegs) {
          _legs.add(
            _EditableLegItem(
              from: (rl['from_place'] ?? '').toString(),
              to: (rl['to_place'] ?? '').toString(),
              startTime: (rl['start_time'] ?? '08:00').toString(),
              endTime: (rl['end_time'] ?? '17:00').toString(),
              odoStart: (rl['odo_start_km'] as num?)?.toInt() ?? 0,
              odoEnd: (rl['odo_end_km'] as num?)?.toInt() ?? 0,
              parkingFee: (rl['parking_toll_fee_vnd'] as num?)?.toInt() ?? 0,
              acvFee: (rl['acv_airport_fee_vnd'] as num?)?.toInt() ?? 0,
              vetcFee: (rl['vetc_ex_vat_vnd'] as num?)?.toInt() ?? 0,
            ),
          );
        }
      }

      _scanEngineLabel = (data['engine_label_vi'] ?? '').toString();
      _scanWarnings = warnings;
      _scanSummaryText = rawLegs.isNotEmpty
          ? store.bi(
              '✅ Đã điền tự động ${_legs.length} chặng từ ảnh phiếu giấy ($_computedTotalKm km · ODO $_computedDayOdoStart → $_computedDayOdoEnd). Hãy kiểm tra lại trước khi bấm Ký & Gửi!',
              '✅ 用紙画像から ${_legs.length} 区間（$_computedTotalKm km · ODO $_computedDayOdoStart → $_computedDayOdoEnd）を自動入力しました。確認して提出してください！',
              '✅ Auto-filled ${_legs.length} legs from paper photo ($_computedTotalKm km · ODO $_computedDayOdoStart → $_computedDayOdoEnd). Review before submitting!',
            )
          : store.bi(
              '⚠️ Đã tải ảnh nhưng chưa bóc tách rõ dòng chặng đi. Bạn có thể chụp lại thẳng mặt giấy hoặc chỉnh tay bên dưới.',
              '⚠️ 画像を読み込みましたが区間行が不鮮明です。正面から再撮影するか手入力してください。',
              '⚠️ Image loaded, but table rows were unclear. Retake upright or edit manually below.',
            );
    });

    if (rawLegs.isNotEmpty) {
      store.emitToast(
        store.bi(
          '📷 Đã đọc ảnh phiếu giấy & tự điền ${_legs.length} chặng ($_computedTotalKm km) vào form!',
          '📷 日報画像を読み取り、${_legs.length}区間（$_computedTotalKm km）を自動入力しました！',
          '📷 Scanned paper report & auto-filled ${_legs.length} legs ($_computedTotalKm km)!',
        ),
        forceType: NoriMsgType.success,
      );
    }
  }

  void _seedInitialLegsFromStore() {
    final veh = store.vehicleById(widget.vehicleId);
    var cursorOdo = veh?.odo ?? 20000;
    final targetDate = _effectiveDateIso;
    final dateTrips = targetDate == NoriI18n.todayIso
        ? store.sameDayLegsForVehicle(widget.vehicleId)
        : store.historyTripsForCurrentDriver
            .where((b) => b.date == targetDate && b.vehicleId == widget.vehicleId)
            .toList();
    final recordedOrStarted = dateTrips
        .where((t) =>
            t.hasRecordedOdoPair ||
            t.odoStartKm > 0 ||
            t.tripStep.code == 'onboard' ||
            t.tripStep.code == 'done')
        .toList();
    final seedTrips =
        recordedOrStarted.isNotEmpty ? recordedOrStarted : dateTrips;

    if (seedTrips.isNotEmpty) {
      _passengerSignCtrl.text = seedTrips.first.passenger;
      for (final t in seedTrips) {
        final int legStart;
        final int legEnd;
        if (t.hasRecordedOdoPair) {
          legStart = t.odoStartKm;
          legEnd = t.odoEndKm;
        } else if (t.odoStartKm > 0) {
          legStart = t.odoStartKm;
          legEnd = t.odoStartKm;
        } else if (!store.isLiveMode && recordedOrStarted.isEmpty) {
          final stepKm = t.effectiveKm.round().clamp(5, 300);
          legStart = cursorOdo;
          legEnd = cursorOdo + stepKm;
        } else {
          legStart = cursorOdo;
          legEnd = cursorOdo;
        }
        _legs.add(
          _EditableLegItem(
            from: t.pickupStopGuess,
            to: t.dropoffStopGuess,
            startTime:
                t.actualPickupTime.isNotEmpty ? t.actualPickupTime : t.start,
            endTime:
                t.actualDropoffTime.isNotEmpty ? t.actualDropoffTime : t.end,
            odoStart: legStart,
            odoEnd: legEnd,
            parkingFee: t.parkingTollFeeVnd,
            acvFee: t.acvAirportFeeVnd,
            vetcFee: t.vetcExVatVnd,
          ),
        );
        if (legEnd > 0) cursorOdo = legEnd;
      }
    } else {
      _legs.add(
        _EditableLegItem(
          from: 'Điểm đón khách',
          to: 'Điểm trả khách',
          startTime: '08:00',
          endTime: '17:30',
          odoStart: cursorOdo,
          odoEnd: store.isLiveMode ? cursorOdo : cursorOdo + 35,
        ),
      );
    }
  }

  Future<void> _hydrateExistingReport() async {
    setState(() => _loadingRemote = true);
    try {
      final data = await store.apiClient.fetchDailyWorkingReportRemote(
        dateIso: _effectiveDateIso,
        vehicleId: widget.vehicleId,
      );
      if (!mounted || data == null) return;
      setState(() {
        if (data['read_only'] == true) _remoteReadOnly = true;
        final vehFuel =
            (data['vehicle_fuel_type'] ?? '').toString().toUpperCase();
        final activeFuel =
            (data['active_fuel_type'] ?? '').toString().toUpperCase();
        if (activeFuel == 'DIESEL' ||
            (activeFuel.isEmpty && vehFuel == 'DIESEL')) {
          _selectedFuelType = 'DIESEL';
        } else if (activeFuel == 'GASOLINE' || vehFuel == 'GASOLINE') {
          _selectedFuelType = 'GASOLINE';
        }

        final pFee = (data['parking_bridge_fee_vnd'] as num?)?.toInt() ?? 0;
        final aFee = (data['acv_airport_fee_vnd'] as num?)?.toInt() ?? 0;
        final vFee = (data['vetc_ex_vat_vnd'] as num?)?.toInt() ?? 0;
        final rOdo = (data['refuel_odo_km'] as num?)?.toInt() ?? 0;
        final gasL = (data['fuel_gasoline_liters'] as num?)?.toDouble() ?? 0;
        final dieL = (data['fuel_diesel_liters'] as num?)?.toDouble() ?? 0;

        if (dieL > 0 && gasL <= 0) {
          _selectedFuelType = 'DIESEL';
          _fuelLitersCtrl.text =
              NoriNumberFormat.formatDouble(dieL, maxDecimals: 1);
        } else if (gasL > 0) {
          _selectedFuelType = 'GASOLINE';
          _fuelLitersCtrl.text =
              NoriNumberFormat.formatDouble(gasL, maxDecimals: 1);
        }

        if (rOdo > 0) _refuelOdoCtrl.text = NoriNumberFormat.formatInt(rOdo);
        if (data['refuel_station'] != null) {
          _refuelStationCtrl.text = (data['refuel_station'] ?? '').toString();
        }
        if ((data['passenger_signed_name'] ?? '').toString().isNotEmpty) {
          _passengerSignCtrl.text = data['passenger_signed_name'].toString();
        }
        if (data['note'] != null) {
          _noteCtrl.text = (data['note'] ?? '').toString();
        }
        if (data['checklist'] is Map) {
          for (final e in (data['checklist'] as Map).entries) {
            final k = e.key.toString();
            if (_checklist.containsKey(k)) _checklist[k] = e.value == true;
          }
        }

        if (data['legs'] is List && (data['legs'] as List).isNotEmpty) {
          for (final l in _legs) {
            l.dispose();
          }
          _legs.clear();
          var sumP = 0;
          var sumA = 0;
          var sumV = 0;
          for (final rawLeg in data['legs'] as List) {
            if (rawLeg is! Map) continue;
            final lp = (rawLeg['parking_toll_fee_vnd'] as num?)?.toInt() ?? 0;
            final la = (rawLeg['acv_airport_fee_vnd'] as num?)?.toInt() ?? 0;
            final lv = (rawLeg['vetc_ex_vat_vnd'] as num?)?.toInt() ?? 0;
            sumP += lp;
            sumA += la;
            sumV += lv;
            _legs.add(
              _EditableLegItem(
                from: (rawLeg['from_place'] ?? '').toString(),
                to: (rawLeg['to_place'] ?? '').toString(),
                startTime: (rawLeg['start_time'] ?? '08:00').toString(),
                endTime: (rawLeg['end_time'] ?? '17:00').toString(),
                odoStart: (rawLeg['odo_start_km'] as num?)?.toInt() ?? 0,
                odoEnd: (rawLeg['odo_end_km'] as num?)?.toInt() ?? 0,
                parkingFee: lp,
                acvFee: la,
                vetcFee: lv,
              ),
            );
          }
          if (_legs.isNotEmpty) {
            if (sumP == 0 && pFee > 0) {
              _legs.first.parkingCtrl.text = NoriNumberFormat.formatInt(pFee);
            }
            if (sumA == 0 && aFee > 0) {
              _legs.first.acvCtrl.text = NoriNumberFormat.formatInt(aFee);
            }
            if (sumV == 0 && vFee > 0) {
              _legs.first.vetcCtrl.text = NoriNumberFormat.formatInt(vFee);
            }
          }
        } else if (_legs.isNotEmpty) {
          if (pFee > 0) {
            _legs.first.parkingCtrl.text = NoriNumberFormat.formatInt(pFee);
          }
          if (aFee > 0) {
            _legs.first.acvCtrl.text = NoriNumberFormat.formatInt(aFee);
          }
          if (vFee > 0) {
            _legs.first.vetcCtrl.text = NoriNumberFormat.formatInt(vFee);
          }
        }
      });
    } finally {
      if (mounted) setState(() => _loadingRemote = false);
    }
  }

  @override
  void dispose() {
    stopPlatformVoiceRecognition();
    for (final l in _legs) {
      l.dispose();
    }
    _refuelOdoCtrl.dispose();
    _refuelStationCtrl.dispose();
    _fuelLitersCtrl.dispose();
    _passengerSignCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _addNextChainedLeg() {
    final prevEndOdo = _legs.isNotEmpty
        ? NoriNumberFormat.parseInt(_legs.last.odoEndCtrl.text, 20000)
        : 20000;
    final prevTo = _legs.isNotEmpty ? _legs.last.toCtrl.text.trim() : '';
    final prevEndTime =
        _legs.isNotEmpty ? _legs.last.endCtrl.text.trim() : '13:00';
    setState(() {
      _legs.add(
        _EditableLegItem(
          from: prevTo,
          to: '',
          startTime: prevEndTime.isNotEmpty ? prevEndTime : '13:30',
          endTime: '17:30',
          odoStart: prevEndOdo,
          odoEnd: prevEndOdo + 12,
        ),
      );
    });
  }

  int _legDeltaKm(_EditableLegItem leg) {
    final os = NoriNumberFormat.parseInt(leg.odoStartCtrl.text);
    final oe = NoriNumberFormat.parseInt(leg.odoEndCtrl.text);
    return (os > 0 && oe >= os) ? (oe - os) : 0;
  }

  int get _computedDayOdoStart {
    var minOs = 0;
    for (final l in _legs) {
      final os = NoriNumberFormat.parseInt(l.odoStartCtrl.text);
      if (os > 0 && (minOs == 0 || os < minOs)) minOs = os;
    }
    return minOs;
  }

  int get _computedDayOdoEnd {
    var maxOe = 0;
    for (final l in _legs) {
      final oe = NoriNumberFormat.parseInt(l.odoEndCtrl.text);
      if (oe > maxOe) maxOe = oe;
    }
    return maxOe;
  }

  int get _computedTotalKm =>
      _legs.fold<int>(0, (sum, l) => sum + _legDeltaKm(l)).clamp(0, 999999);

  int get _computedTotalParking => _legs.fold<int>(
        0,
        (sum, l) =>
            sum + NoriNumberFormat.parseInt(l.parkingCtrl.text).clamp(0, 999999999),
      );

  int get _computedTotalAcv => _legs.fold<int>(
        0,
        (sum, l) =>
            sum + NoriNumberFormat.parseInt(l.acvCtrl.text).clamp(0, 999999999),
      );

  int get _computedTotalVetc => _legs.fold<int>(
        0,
        (sum, l) =>
            sum + NoriNumberFormat.parseInt(l.vetcCtrl.text).clamp(0, 999999999),
      );

  int get _passedChecklistCount =>
      _checklist.values.where((passed) => passed).length;

  Future<void> _submitReport() async {
    if (_submitting) return;
    for (var i = 0; i < _legs.length; i++) {
      final os = NoriNumberFormat.parseInt(_legs[i].odoStartCtrl.text);
      final oe = NoriNumberFormat.parseInt(_legs[i].odoEndCtrl.text);
      if (oe < os) {
        store.emitToast(
          store.bi(
            '⚠️ Chặng #${i + 1}: Chỉ số KM kết thúc ($oe) không được nhỏ hơn KM bắt đầu ($os)!',
            '⚠️ 区間 #${i + 1}: 終了メーター ($oe) は開始メーター ($os) 以上で入力してください。',
            '⚠️ Leg #${i + 1}: End ODO ($oe) cannot be less than Start ODO ($os)!',
          ),
          forceType: NoriMsgType.error,
        );
        return;
      }
    }

    setState(() => _submitting = true);
    try {
      final enteredLiters =
          NoriNumberFormat.parseDouble(_fuelLitersCtrl.text);
      final isDiesel = _selectedFuelType == 'DIESEL';
      final payload = <String, dynamic>{
        'vehicle_id': widget.vehicleId,
        'driver_id': store.currentDriver.id,
        'driver_name': store.currentDriver.name,
        'report_date': _effectiveDateIso,
        'rental_pay_mode': _rentalPayMode,
        'day_kind': 'WEEKDAY',
        'work_start_time':
            _legs.isNotEmpty ? _legs.first.startCtrl.text.trim() : '08:00',
        'work_end_time':
            _legs.isNotEmpty ? _legs.last.endCtrl.text.trim() : '17:30',
        'odo_start_km': _computedDayOdoStart,
        'odo_end_km': _computedDayOdoEnd,
        'parking_bridge_fee_vnd': _computedTotalParking,
        'acv_airport_fee_vnd': _computedTotalAcv,
        'vetc_ex_vat_vnd': _computedTotalVetc,
        'refuel_odo_km': NoriNumberFormat.parseInt(_refuelOdoCtrl.text),
        'refuel_station': _refuelStationCtrl.text.trim(),
        'fuel_gasoline_liters': isDiesel ? 0.0 : enteredLiters,
        'fuel_diesel_liters': isDiesel ? enteredLiters : 0.0,
        'checklist': _checklist,
        'driver_signed': true,
        'passenger_signed_name': _passengerSignCtrl.text.trim(),
        'status': 'SUBMITTED',
        'note': _noteCtrl.text.trim(),
        'legs': [
          for (var i = 0; i < _legs.length; i++)
            <String, dynamic>{
              'leg_seq': i + 1,
              'from_place': _legs[i].fromCtrl.text.trim(),
              'to_place': _legs[i].toCtrl.text.trim(),
              'start_time': _legs[i].startCtrl.text.trim(),
              'end_time': _legs[i].endCtrl.text.trim(),
              'odo_start_km':
                  NoriNumberFormat.parseInt(_legs[i].odoStartCtrl.text),
              'odo_end_km':
                  NoriNumberFormat.parseInt(_legs[i].odoEndCtrl.text),
              'parking_toll_fee_vnd':
                  NoriNumberFormat.parseInt(_legs[i].parkingCtrl.text),
              'acv_airport_fee_vnd':
                  NoriNumberFormat.parseInt(_legs[i].acvCtrl.text),
              'vetc_ex_vat_vnd':
                  NoriNumberFormat.parseInt(_legs[i].vetcCtrl.text),
              'passenger_signature': _passengerSignCtrl.text.trim(),
            },
        ],
      };

      store.applySubmittedDailyWorkingReportLocal(payload);
      if (store.isLiveMode && store.apiClient.hasSessionCredentials) {
        await store.apiClient.submitDailyWorkingReportRemote(payload);
        unawaited(store.loadDailyWorkingReportsHistory());
      }

      if (!mounted) return;
      Navigator.of(context).pop();
      store.emitToast(
        store.bi(
          '✅ Đã gửi Phiếu Báo cáo Công việc Hàng ngày (${_legs.length} chặng · $_computedTotalKm km · KT xe $_passedChecklistCount/16) về Điều hành!',
          '✅ 日報（${_legs.length}区間・$_computedTotalKm km・車両点検 $_passedChecklistCount/16）を送信しました！',
          '✅ Submitted Daily Working Report (${_legs.length} legs · $_computedTotalKm km · Inspection $_passedChecklistCount/16)!',
        ),
        forceType: NoriMsgType.success,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _buildSpaciousLegCard(int idx) {
    final leg = _legs[idx];
    final fromLabel = store.bi('Từ (Điểm xuất phát / Đón khách)', '出発地 (From)', 'From (Origin)');
    final toLabel = store.bi('Đến (Điểm đến / Trả khách)', '到着地 (To)', 'To (Destination)');
    final startLabel = store.bi('Giờ đi (HH:mm)', '開始時刻', 'Start Time');
    final endLabel = store.bi('Giờ đến (HH:mm)', '終了時刻', 'End Time');
    final odoStartLabel = store.bi('KM đầu (ODO)', '開始メーター', 'Start ODO');
    final odoEndLabel = store.bi('KM cuối (ODO)', '終了メーター', 'End ODO');
    final parkingLabel = store.bi('Đỗ xe / Cầu phà', '駐車・橋代', 'Parking / Toll');
    final acvLabel = store.bi('Vé sân bay ACV', '空港ACV', 'ACV Airport');
    final vetcLabel = store.bi('Phí cao tốc VETC (chưa VAT)', '高速VETC (税抜)', 'VETC Toll (ex-VAT)');
    final isLegVoiceActive = _voiceListening && _activeVoiceSlot == 'full_leg_$idx';

    return Container(
      key: ValueKey('crd_drv_report_leg_$idx'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.25),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Leg Header Bar (Wrap guarantees zero horizontal overflow on narrow phones & Ahem test font)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: NoriColors.tealDark,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '#${idx + 1}',
                      style: const TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    key: ValueKey('lbl_drv_leg_delta_km_$idx'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: NoriColors.tealLight,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: NoriColors.tealBorder),
                    ),
                    child: Text(
                      '${_legDeltaKm(leg)} km',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: NoriColors.tealDark,
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_isReadOnly)
                    SizedBox(
                      height: 32,
                      child: OutlinedButton.icon(
                        key: ValueKey('btn_drv_voice_leg_$idx'),
                        onPressed: () =>
                            _toggleSmartVoiceForLeg(targetLegIndex: idx),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: isLegVoiceActive
                              ? const Color(0xFFFEF2F2)
                              : const Color(0xFFF0F9FF),
                          foregroundColor: isLegVoiceActive
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF0369A1),
                          side: BorderSide(
                            color: isLegVoiceActive
                                ? const Color(0xFFEF4444)
                                : const Color(0xFF7DD3FC),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        icon: Icon(
                          isLegVoiceActive
                              ? Icons.stop_circle_outlined
                              : Icons.mic_rounded,
                          size: 15,
                        ),
                        label: Text(
                          isLegVoiceActive
                              ? store.bi('Dừng', '停止', 'Stop')
                              : store.bi('Đọc chặng', '音声', 'Voice'),
                          style: const TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  if (_legs.length > 1 && !_isReadOnly) ...[
                    const SizedBox(width: 2),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: store.bi('Xóa chặng', '削除', 'Delete leg'),
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 19,
                        color: NoriColors.danger,
                      ),
                      onPressed: () {
                        setState(() {
                          final removed = _legs.removeAt(idx);
                          removed.dispose();
                        });
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Full-width Origin & Destination (52px tall each so long addresses never truncate!)
          NoriSpaciousReportField(
            fieldKey: ValueKey('inp_drv_leg_from_$idx'),
            voiceButtonKey: ValueKey('btn_voice_leg_from_$idx'),
            controller: leg.fromCtrl,
            label: fromLabel,
            readOnly: _isReadOnly,
            isVoiceListening: _activeVoiceSlot == 'leg_from_$idx',
            onVoiceTap: () => _startVoiceForSingleField(
              slotId: 'leg_from_$idx',
              fieldLabel: fromLabel,
              ctrl: leg.fromCtrl,
              kind: DailyReportVoiceFieldKind.place,
            ),
          ),
          const SizedBox(height: 9),
          NoriSpaciousReportField(
            fieldKey: ValueKey('inp_drv_leg_to_$idx'),
            voiceButtonKey: ValueKey('btn_voice_leg_to_$idx'),
            controller: leg.toCtrl,
            label: toLabel,
            readOnly: _isReadOnly,
            isVoiceListening: _activeVoiceSlot == 'leg_to_$idx',
            onVoiceTap: () => _startVoiceForSingleField(
              slotId: 'leg_to_$idx',
              fieldLabel: toLabel,
              ctrl: leg.toCtrl,
              kind: DailyReportVoiceFieldKind.place,
            ),
          ),
          const SizedBox(height: 9),

          // 2x2 Spacious Grid for Start/End Time & Start/End ODO (2x wider than old 4-in-1 row!)
          Row(
            children: [
              Expanded(
                child: NoriSpaciousReportField(
                  fieldKey: ValueKey('inp_drv_leg_start_$idx'),
                  voiceButtonKey: ValueKey('btn_voice_leg_start_$idx'),
                  controller: leg.startCtrl,
                  label: startLabel,
                  readOnly: _isReadOnly,
                  isVoiceListening: _activeVoiceSlot == 'leg_start_$idx',
                  onVoiceTap: () => _startVoiceForSingleField(
                    slotId: 'leg_start_$idx',
                    fieldLabel: startLabel,
                    ctrl: leg.startCtrl,
                    kind: DailyReportVoiceFieldKind.timeHm,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NoriSpaciousReportField(
                  fieldKey: ValueKey('inp_drv_leg_end_$idx'),
                  voiceButtonKey: ValueKey('btn_voice_leg_end_$idx'),
                  controller: leg.endCtrl,
                  label: endLabel,
                  readOnly: _isReadOnly,
                  isVoiceListening: _activeVoiceSlot == 'leg_end_$idx',
                  onVoiceTap: () => _startVoiceForSingleField(
                    slotId: 'leg_end_$idx',
                    fieldLabel: endLabel,
                    ctrl: leg.endCtrl,
                    kind: DailyReportVoiceFieldKind.timeHm,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: NoriSpaciousReportField(
                  fieldKey: ValueKey('inp_drv_leg_odo_start_$idx'),
                  voiceButtonKey: ValueKey('btn_voice_leg_odo_start_$idx'),
                  controller: leg.odoStartCtrl,
                  label: odoStartLabel,
                  readOnly: _isReadOnly,
                  numeric: true,
                  isVoiceListening: _activeVoiceSlot == 'leg_odo_start_$idx',
                  onChanged: (_) => setState(() {}),
                  onVoiceTap: () => _startVoiceForSingleField(
                    slotId: 'leg_odo_start_$idx',
                    fieldLabel: odoStartLabel,
                    ctrl: leg.odoStartCtrl,
                    kind: DailyReportVoiceFieldKind.odometerKm,
                    afterApplied: (_) => setState(() {}),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NoriSpaciousReportField(
                  fieldKey: ValueKey('inp_drv_leg_odo_end_$idx'),
                  voiceButtonKey: ValueKey('btn_voice_leg_odo_end_$idx'),
                  controller: leg.odoEndCtrl,
                  label: odoEndLabel,
                  readOnly: _isReadOnly,
                  numeric: true,
                  isVoiceListening: _activeVoiceSlot == 'leg_odo_end_$idx',
                  onChanged: (val) => _chainNextLegStartOdo(idx, val),
                  onVoiceTap: () => _startVoiceForSingleField(
                    slotId: 'leg_odo_end_$idx',
                    fieldLabel: odoEndLabel,
                    ctrl: leg.odoEndCtrl,
                    kind: DailyReportVoiceFieldKind.odometerKm,
                    afterApplied: (val) => _chainNextLegStartOdo(idx, val),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Separated Per-Leg Toll / ACV / VETC Fee Box (2 + 1 Wide Layout)
          Container(
            key: ValueKey('div_drv_leg_fee_section_$idx'),
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.receipt_long_rounded,
                      size: 15,
                      color: NoriColors.tealDark,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        store.bi(
                          'Phí cầu đường · sân bay · đỗ xe chặng #${idx + 1} (VND)',
                          '区間 #${idx + 1} 通行料・空港ACV・駐車代 (VND)',
                          'Leg #${idx + 1} Toll · ACV · Parking Fees (VND)',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.tealDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: Color(0xFFCBD5E1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      child: NoriSpaciousReportField(
                        fieldKey: ValueKey('inp_drv_leg_parking_$idx'),
                        voiceButtonKey: ValueKey('btn_voice_leg_parking_$idx'),
                        controller: leg.parkingCtrl,
                        label: parkingLabel,
                        readOnly: _isReadOnly,
                        numeric: true,
                        isVoiceListening: _activeVoiceSlot == 'leg_parking_$idx',
                        onChanged: (_) => setState(() {}),
                        onVoiceTap: () => _startVoiceForSingleField(
                          slotId: 'leg_parking_$idx',
                          fieldLabel: parkingLabel,
                          ctrl: leg.parkingCtrl,
                          kind: DailyReportVoiceFieldKind.currencyVnd,
                          afterApplied: (_) => setState(() {}),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: NoriSpaciousReportField(
                        fieldKey: ValueKey('inp_drv_leg_acv_$idx'),
                        voiceButtonKey: ValueKey('btn_voice_leg_acv_$idx'),
                        controller: leg.acvCtrl,
                        label: acvLabel,
                        readOnly: _isReadOnly,
                        numeric: true,
                        isVoiceListening: _activeVoiceSlot == 'leg_acv_$idx',
                        onChanged: (_) => setState(() {}),
                        onVoiceTap: () => _startVoiceForSingleField(
                          slotId: 'leg_acv_$idx',
                          fieldLabel: acvLabel,
                          ctrl: leg.acvCtrl,
                          kind: DailyReportVoiceFieldKind.currencyVnd,
                          afterApplied: (_) => setState(() {}),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                NoriSpaciousReportField(
                  fieldKey: ValueKey('inp_drv_leg_vetc_$idx'),
                  voiceButtonKey: ValueKey('btn_voice_leg_vetc_$idx'),
                  controller: leg.vetcCtrl,
                  label: vetcLabel,
                  readOnly: _isReadOnly,
                  numeric: true,
                  isVoiceListening: _activeVoiceSlot == 'leg_vetc_$idx',
                  onChanged: (_) => setState(() {}),
                  onVoiceTap: () => _startVoiceForSingleField(
                    slotId: 'leg_vetc_$idx',
                    fieldLabel: vetcLabel,
                    ctrl: leg.vetcCtrl,
                    kind: DailyReportVoiceFieldKind.currencyVnd,
                    afterApplied: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _chainNextLegStartOdo(int idx, String val) {
    if (idx + 1 < _legs.length && val.trim().isNotEmpty) {
      final nextStart = _legs[idx + 1].odoStartCtrl.text.trim();
      if (nextStart.isEmpty || nextStart == '0') {
        _legs[idx + 1].odoStartCtrl.text = val.trim();
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Column(
          key: const ValueKey('sheet_drv_daily_working_report'),
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(14, 11, 8, 10),
              decoration: const BoxDecoration(
                color: NoriColors.tealLight,
                borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                border: Border(bottom: BorderSide(color: NoriColors.tealBorder)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          store.bi(
                            '📝 BÁO CÁO CÔNG VIỆC HÀNG NGÀY',
                            '📝 運転日報・車両日常点検表',
                            '📝 DAILY WORKING REPORT',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: NoriColors.tealDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '📅 $_effectiveDateIso · 🚘 ${widget.plateNo} · 👤 ${store.currentDriver.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w700,
                            color: NoriColors.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!_isReadOnly) ...[
                    const SizedBox(width: 6),
                    Tooltip(
                      message: store.bi(
                        'Hỗ trợ nhập nhanh (Quét ảnh phiếu giấy / Giọng nói)',
                        '入力サポート（用紙読取・音声入力）',
                        'Quick Input Assist (Scan Paper / Voice)',
                      ),
                      child: SizedBox(
                        height: 34,
                        child: OutlinedButton(
                          key: const ValueKey(
                            'btn_drv_open_input_assist_popup',
                          ),
                          onPressed: () => showDailyReportInputAssistPopup(
                            context,
                            store: store,
                            scanningPaper: _scanningPaper,
                            legCount: _legs.length,
                            initialLegIndex: _defaultVoiceTargetLegIndex,
                            onCaptureCamera: () =>
                                _pickAndScanPaperPhoto(preferCamera: true),
                            onPickGallery: () =>
                                _pickAndScanPaperPhoto(preferCamera: false),
                            onStartSmartVoice: (legIdx) =>
                                _toggleSmartVoiceForLeg(targetLegIndex: legIdx),
                            onOpenPhraseDialog: (legIdx) =>
                                _openVoicePhraseDialogAndApply(
                              targetLegIndex: legIdx,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: NoriColors.tealDark,
                            side: const BorderSide(
                              color: NoriColors.teal,
                              width: 1.3,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.document_scanner_outlined,
                                size: 15,
                                color: NoriColors.tealDark,
                              ),
                              const SizedBox(width: 2),
                              const Icon(
                                Icons.mic_none_rounded,
                                size: 15.5,
                                color: Color(0xFF0284C7),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                store.bi('Hỗ trợ', '補助', 'Assist'),
                                style: const TextStyle(
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 22),
                  ),
                ],
              ),
            ),

            if (_loadingRemote) const LinearProgressIndicator(minHeight: 2),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isReadOnly)
                      Container(
                        key: const ValueKey('lbl_drv_report_readonly_banner'),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: const Color(0xFFF59E0B)),
                        ),
                        child: Text(
                          store.bi(
                            '🔒 Chế độ Xem lại (Ngày đã qua $_effectiveDateIso) — Dữ liệu đã khóa, không chỉnh sửa.',
                            '🔒 過去日（$_effectiveDateIso）閲覧専用モード — 編集はできません。',
                            '🔒 Read-Only History ($_effectiveDateIso) — Past date reports cannot be modified.',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    if (!_isReadOnly)
                      DailyReportAssistActivityBar(
                        store: store,
                        scanningPaper: _scanningPaper,
                        scannedPreviewBytes: _scannedPreviewBytes,
                        scannedFileName: _scannedFileName,
                        scanSummaryText: _scanSummaryText,
                        scanEngineLabel: _scanEngineLabel,
                        scanWarnings: _scanWarnings,
                        onDismissScanSummary: () => setState(() {
                          _scanSummaryText = '';
                          _scanEngineLabel = '';
                          _scanWarnings = const [];
                        }),
                        voiceListening: _voiceListening,
                        activeVoiceLabel: _activeVoiceLabel,
                        liveVoiceTranscript: _liveVoiceTranscript,
                        voiceAppliedSummary: _voiceAppliedSummary,
                        onStopVoice: () {
                          stopPlatformVoiceRecognition();
                          setState(() {
                            _voiceListening = false;
                            _activeVoiceSlot = '';
                            _activeVoiceLabel = '';
                          });
                        },
                        onDismissVoiceSummary: () => setState(() {
                          _voiceAppliedSummary = '';
                          _liveVoiceTranscript = '';
                        }),
                      ),

                    // 1. Rental Mode + Live ODO Summary Strip
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NoriColors.border),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _rentalPayMode,
                              isDense: true,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: NoriColors.text,
                              ),
                              items: [
                                DropdownMenuItem(
                                  value: 'MONTHLY',
                                  child: Text(
                                    store.bi('☑ Thuê tháng', '☑ 月極契約', '☑ Monthly'),
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'SPOT',
                                  child: Text(
                                    store.bi('☑ Thuê lẻ', '☑ スポット', '☑ Spot'),
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'PAY_NOW',
                                  child: Text(
                                    store.bi('☑ TT ngay', '☑ 即時精算', '☑ Pay Now'),
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'PAY_LATER',
                                  child: Text(
                                    store.bi('☑ TT sau', '☑ 後日請求', '☑ Invoice'),
                                  ),
                                ),
                              ],
                              onChanged: _isReadOnly
                                  ? null
                                  : (v) {
                                      if (v != null) {
                                        setState(() => _rentalPayMode = v);
                                      }
                                    },
                            ),
                          ),
                          Text(
                            store.bi(
                              'Tổng KM (Σ Đón→Trả): $_computedTotalKm km${_computedDayOdoStart > 0 && _computedDayOdoEnd > 0 ? ' · ODO $_computedDayOdoStart→$_computedDayOdoEnd' : ''}',
                              '合計走行距離（Σ乗車→降車）: $_computedTotalKm km${_computedDayOdoStart > 0 && _computedDayOdoEnd > 0 ? ' · ODO $_computedDayOdoStart→$_computedDayOdoEnd' : ''}',
                              'Total Km (Σ Pickup→Dropoff): $_computedTotalKm km${_computedDayOdoStart > 0 && _computedDayOdoEnd > 0 ? ' · ODO $_computedDayOdoStart→$_computedDayOdoEnd' : ''}',
                            ),
                            key: const ValueKey('lbl_drv_report_total_km'),
                            style: const TextStyle(
                              fontSize: 12.6,
                              fontWeight: FontWeight.w900,
                              color: NoriColors.tealDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 2. Multi-Leg Odometer Cards
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            store.bi(
                              '🛣️ 1. Nhật ký Chặng đi & Công-tơ-mét (${_legs.length} chặng)',
                              '🛣️ 1. 運行区間・メーター記録（${_legs.length}区間）',
                              '🛣️ 1. Trip Legs & Odometer (${_legs.length})',
                            ),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                        ),
                        if (!_isReadOnly)
                          TextButton.icon(
                            key: const ValueKey('btn_drv_add_report_leg'),
                            onPressed: _addNextChainedLeg,
                            icon: const Icon(Icons.add_circle_outline, size: 18),
                            label: Text(
                              store.bi('Thêm chặng', '区間追加', 'Add Leg'),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (var idx = 0; idx < _legs.length; idx++)
                      _buildSpaciousLegCard(idx),

                    Container(
                      key: const ValueKey('lbl_drv_legs_fee_summary'),
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: NoriColors.tealBorder),
                      ),
                      child: Text(
                        store.bi(
                          '💳 Tổng phí ${_legs.length} chặng — Đỗ xe/Cầu phà: $_computedTotalParking đ · ACV: $_computedTotalAcv đ · VETC: $_computedTotalVetc đ',
                          '💳 ${_legs.length}区間合計 — 駐車・橋代: $_computedTotalParking đ · ACV: $_computedTotalAcv đ · VETC: $_computedTotalVetc đ',
                          '💳 ${_legs.length}-Leg Fee Total — Parking: $_computedTotalParking · ACV: $_computedTotalAcv · VETC: $_computedTotalVetc',
                        ),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.tealDark,
                        ),
                      ),
                    ),

                    // 3. Fuel Refueling + 16-Item Checklist + Signature & Notes
                    DailyReportFuelAndChecklistSection(
                      store: store,
                      isReadOnly: _isReadOnly,
                      selectedFuelType: _selectedFuelType,
                      onSelectFuelType: (ft) =>
                          setState(() => _selectedFuelType = ft),
                      refuelOdoCtrl: _refuelOdoCtrl,
                      fuelLitersCtrl: _fuelLitersCtrl,
                      refuelStationCtrl: _refuelStationCtrl,
                      passengerSignCtrl: _passengerSignCtrl,
                      noteCtrl: _noteCtrl,
                      checklistItems: DailyWorkingReportSheet.checklist16Items,
                      checklistValues: _checklist,
                      passedChecklistCount: _passedChecklistCount,
                      onToggleChecklistKey: (k) {
                        setState(() {
                          _checklist[k] = !(_checklist[k] ?? true);
                        });
                      },
                      onCheckAll16: () {
                        setState(() {
                          for (final k in _checklist.keys.toList()) {
                            _checklist[k] = true;
                          }
                        });
                      },
                      activeVoiceSlot: _activeVoiceSlot,
                      onVoiceForField: ({
                        required slotId,
                        required fieldLabel,
                        required ctrl,
                        required kind,
                      }) =>
                          _startVoiceForSingleField(
                        slotId: slotId,
                        fieldLabel: fieldLabel,
                        ctrl: ctrl,
                        kind: kind,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Submit Footer (48px tall primary CTA)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: NoriColors.border)),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  key: const ValueKey('btn_drv_submit_daily_working_report'),
                  onPressed: _isReadOnly
                      ? () => Navigator.of(context).pop()
                      : (_submitting ? null : _submitReport),
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        _isReadOnly ? NoriColors.textSecondary : NoriColors.teal,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  icon: Icon(
                    _isReadOnly
                        ? Icons.lock_clock_rounded
                        : Icons.assignment_turned_in_rounded,
                    size: 19,
                  ),
                  label: Text(
                    _isReadOnly
                        ? store.bi(
                            '🔒 Đóng Phiếu Xem lại ($_effectiveDateIso)',
                            '🔒 閲覧を閉じる ($_effectiveDateIso)',
                            '🔒 Close Read-Only Sheet ($_effectiveDateIso)',
                          )
                        : _submitting
                            ? store.bi('Đang gửi...', '送信中...', 'Submitting...')
                            : store.bi(
                                '📤 Ký & Gửi Báo cáo Công việc Hàng ngày',
                                '📤 署名して運転日報を提出',
                                '📤 Sign & Submit Daily Working Report',
                              ),
                    style: const TextStyle(
                      fontSize: 13.8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
