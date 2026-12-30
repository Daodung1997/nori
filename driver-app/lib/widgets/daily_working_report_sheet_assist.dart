part of 'daily_working_report_sheet.dart';

extension _DailyWorkingReportAssistExt on _DailyWorkingReportSheetState {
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
        _rebuildReportState(() {
          _voiceListening = false;
          _activeVoiceSlot = '';
          _activeVoiceLabel = '';
        });
        return;
      }
    }

    _rebuildReportState(() {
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
          _rebuildReportState(() => _liveVoiceTranscript = partial);
        }
      },
    );
    if (!mounted) return;
    _rebuildReportState(() {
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
    _rebuildReportState(() {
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
      _rebuildReportState(() {
        _voiceListening = false;
        _activeVoiceSlot = '';
        _activeVoiceLabel = '';
      });
      return;
    }

    final label = targetLegIndex != null
        ? store.bi('Chặng #${targetLegIndex + 1}', '区間 #${targetLegIndex + 1}', 'Leg #${targetLegIndex + 1}')
        : store.bi('Đọc cả chặng & chi phí', '区間・費用一括', 'Full Leg & Fees');

    _rebuildReportState(() {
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
          _rebuildReportState(() => _liveVoiceTranscript = partial);
        }
      },
    );
    if (!mounted) return;
    _rebuildReportState(() {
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
      _rebuildReportState(() {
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

    _rebuildReportState(() {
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
    _rebuildReportState(() {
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
      if (mounted) _rebuildReportState(() => _scanningPaper = false);
    }
  }

  void _applyScannedOcrData(Map<String, dynamic> data) {
    final rawLegs = data['legs'] is List
        ? (data['legs'] as List).whereType<Map>().toList()
        : const <Map>[];
    final warnings = data['warnings_vi'] is List
        ? (data['warnings_vi'] as List).map((e) => e.toString()).toList()
        : const <String>[];

    _rebuildReportState(() {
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
}
