import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../services/nori_transport.dart';
import '../state/driver_store.dart';
import 'daily_report_paper_scanner_banner.dart';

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
        odoStartCtrl = TextEditingController(text: '$odoStart'),
        odoEndCtrl = TextEditingController(text: '$odoEnd'),
        parkingCtrl =
            TextEditingController(text: parkingFee > 0 ? '$parkingFee' : ''),
        acvCtrl = TextEditingController(text: acvFee > 0 ? '$acvFee' : ''),
        vetcCtrl = TextEditingController(text: vetcFee > 0 ? '$vetcFee' : '');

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
        heightFactor: 0.92,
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
  String _selectedFuelType = 'GASOLINE'; // 'GASOLINE' (Xăng) | 'DIESEL' (Dầu DO)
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

  DriverStore get store => widget.store;
  String get _effectiveDateIso =>
      (widget.targetDateIso != null && widget.targetDateIso!.trim().isNotEmpty)
          ? widget.targetDateIso!.trim()
          : NoriI18n.todayIso;
  bool get _isReadOnly =>
      widget.forceReadOnly ||
      _remoteReadOnly ||
      (_effectiveDateIso.compareTo(NoriI18n.todayIso) < 0);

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
    final rawLegs =
        data['legs'] is List ? (data['legs'] as List).whereType<Map>().toList() : const <Map>[];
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
      if (rOdo > 0) _refuelOdoCtrl.text = '$rOdo';
      final fLiters = (data['fuel_liters'] as num?)?.toDouble() ?? 0.0;
      if (fLiters > 0) _fuelLitersCtrl.text = fLiters.toStringAsFixed(1);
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
      if (noteStr.isNotEmpty) {
        _noteCtrl.text = noteStr;
      }

      if (data['checklist'] is Map) {
        final rawChk = data['checklist'] as Map;
        for (final e in rawChk.entries) {
          final k = e.key.toString();
          if (_checklist.containsKey(k)) {
            _checklist[k] = e.value == true;
          }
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
      if (rawLegs.isNotEmpty) {
        _scanSummaryText = store.bi(
          '✅ Đã điền tự động ${_legs.length} chặng từ ảnh phiếu giấy ($_computedTotalKm km · ODO $_computedDayOdoStart → $_computedDayOdoEnd). Hãy kiểm tra lại trước khi bấm Ký & Gửi!',
          '✅ 用紙画像から ${_legs.length} 区間（$_computedTotalKm km · ODO $_computedDayOdoStart → $_computedDayOdoEnd）を自動入力しました。確認して提出してください！',
          '✅ Auto-filled ${_legs.length} legs from paper photo ($_computedTotalKm km · ODO $_computedDayOdoStart → $_computedDayOdoEnd). Review before submitting!',
        );
      } else {
        _scanSummaryText = store.bi(
          '⚠️ Đã tải ảnh nhưng chưa bóc tách rõ dòng chặng đi. Bạn có thể chụp lại thẳng mặt giấy hoặc chỉnh tay bên dưới.',
          '⚠️ 画像を読み込みましたが区間行が不鮮明です。正面から再撮影するか手入力してください。',
          '⚠️ Image loaded, but table rows were unclear. Retake upright or edit manually below.',
        );
      }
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
        if (data['read_only'] == true) {
          _remoteReadOnly = true;
        }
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
          _fuelLitersCtrl.text = dieL.toStringAsFixed(1);
        } else if (gasL > 0) {
          _selectedFuelType = 'GASOLINE';
          _fuelLitersCtrl.text = gasL.toStringAsFixed(1);
        }

        if (rOdo > 0) _refuelOdoCtrl.text = '$rOdo';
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
          final rawChk = data['checklist'] as Map;
          for (final e in rawChk.entries) {
            final k = e.key.toString();
            if (_checklist.containsKey(k)) {
              _checklist[k] = e.value == true;
            }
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
              _legs.first.parkingCtrl.text = '$pFee';
            }
            if (sumA == 0 && aFee > 0) {
              _legs.first.acvCtrl.text = '$aFee';
            }
            if (sumV == 0 && vFee > 0) {
              _legs.first.vetcCtrl.text = '$vFee';
            }
          }
        } else if (_legs.isNotEmpty) {
          if (pFee > 0) _legs.first.parkingCtrl.text = '$pFee';
          if (aFee > 0) _legs.first.acvCtrl.text = '$aFee';
          if (vFee > 0) _legs.first.vetcCtrl.text = '$vFee';
        }
      });
    } finally {
      if (mounted) setState(() => _loadingRemote = false);
    }
  }

  @override
  void dispose() {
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
        ? (int.tryParse(_legs.last.odoEndCtrl.text.trim()) ?? 20000)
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
    final os = int.tryParse(leg.odoStartCtrl.text.trim()) ?? 0;
    final oe = int.tryParse(leg.odoEndCtrl.text.trim()) ?? 0;
    return (os > 0 && oe >= os) ? (oe - os) : 0;
  }

  int get _computedDayOdoStart {
    var minOs = 0;
    for (final l in _legs) {
      final os = int.tryParse(l.odoStartCtrl.text.trim()) ?? 0;
      if (os > 0 && (minOs == 0 || os < minOs)) minOs = os;
    }
    return minOs;
  }

  int get _computedDayOdoEnd {
    var maxOe = 0;
    for (final l in _legs) {
      final oe = int.tryParse(l.odoEndCtrl.text.trim()) ?? 0;
      if (oe > maxOe) maxOe = oe;
    }
    return maxOe;
  }

  /// Strictly sums `(KM cuối - KM đầu)` across every served leg (pickup → dropoff),
  /// NEVER `last.odoEnd - first.odoStart` (which wrongly includes empty deadhead km between trips)!
  int get _computedTotalKm =>
      _legs.fold<int>(0, (sum, l) => sum + _legDeltaKm(l)).clamp(0, 999999);

  int get _computedTotalParking => _legs.fold<int>(
        0,
        (sum, l) => sum + (int.tryParse(l.parkingCtrl.text.trim()) ?? 0).clamp(0, 999999999),
      );

  int get _computedTotalAcv => _legs.fold<int>(
        0,
        (sum, l) => sum + (int.tryParse(l.acvCtrl.text.trim()) ?? 0).clamp(0, 999999999),
      );

  int get _computedTotalVetc => _legs.fold<int>(
        0,
        (sum, l) => sum + (int.tryParse(l.vetcCtrl.text.trim()) ?? 0).clamp(0, 999999999),
      );

  int get _passedChecklistCount =>
      _checklist.values.where((passed) => passed).length;

  Future<void> _submitReport() async {
    if (_submitting) return;
    for (var i = 0; i < _legs.length; i++) {
      final os = int.tryParse(_legs[i].odoStartCtrl.text.trim()) ?? 0;
      final oe = int.tryParse(_legs[i].odoEndCtrl.text.trim()) ?? 0;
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
          double.tryParse(_fuelLitersCtrl.text.trim().replaceAll(',', '.')) ??
              0.0;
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
        'refuel_odo_km': int.tryParse(_refuelOdoCtrl.text.trim()) ?? 0,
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
                  int.tryParse(_legs[i].odoStartCtrl.text.trim()) ?? 0,
              'odo_end_km': int.tryParse(_legs[i].odoEndCtrl.text.trim()) ?? 0,
              'parking_toll_fee_vnd':
                  int.tryParse(_legs[i].parkingCtrl.text.trim()) ?? 0,
              'acv_airport_fee_vnd':
                  int.tryParse(_legs[i].acvCtrl.text.trim()) ?? 0,
              'vetc_ex_vat_vnd':
                  int.tryParse(_legs[i].vetcCtrl.text.trim()) ?? 0,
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

  String _itemLabel(({String key, String vi, String ja, String en}) item) {
    return switch (store.lang) {
      AppLang.ja => item.ja,
      AppLang.en => item.en,
      AppLang.vi => item.vi,
    };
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
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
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
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: NoriColors.tealDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '📅 $_effectiveDateIso · 🚘 ${widget.plateNo} · 👤 ${store.currentDriver.name}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: NoriColors.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),

            if (_loadingRemote) const LinearProgressIndicator(minHeight: 2),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isReadOnly)
                      Container(
                        key: const ValueKey('lbl_drv_report_readonly_banner'),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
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
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    if (!_isReadOnly)
                      DailyReportPaperScannerBanner(
                        store: store,
                        scanning: _scanningPaper,
                        scannedPreviewBytes: _scannedPreviewBytes,
                        scannedFileName: _scannedFileName,
                        scanSummaryText: _scanSummaryText,
                        scanEngineLabel: _scanEngineLabel,
                        scanWarnings: _scanWarnings,
                        onCaptureCamera: () =>
                            _pickAndScanPaperPhoto(preferCamera: true),
                        onPickGallery: () =>
                            _pickAndScanPaperPhoto(preferCamera: false),
                      ),
                    // 1. Rental Mode + Live ODO Summary Strip
                    Container(
                      padding: const EdgeInsets.all(10),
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
                                fontSize: 12,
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
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: NoriColors.tealDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 2. Multi-Leg Odometer Table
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
                              fontSize: 12.8,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                        ),
                        if (!_isReadOnly)
                          TextButton.icon(
                            key: const ValueKey('btn_drv_add_report_leg'),
                            onPressed: _addNextChainedLeg,
                            icon: const Icon(Icons.add_circle_outline, size: 16),
                            label: Text(
                              store.bi('Thêm chặng', '区間追加', 'Add Leg'),
                              style: const TextStyle(
                                fontSize: 11.8,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    for (var idx = 0; idx < _legs.length; idx++)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: NoriColors.border),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Text(
                                  '#${idx + 1}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: NoriColors.tealDark,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _miniField(
                                    _legs[idx].fromCtrl,
                                    store.bi('Từ (From)', '出発地', 'From'),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _miniField(
                                    _legs[idx].toCtrl,
                                    store.bi('Đến (To)', '到着地', 'To'),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  key: ValueKey('lbl_drv_leg_delta_km_$idx'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NoriColors.tealLight,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: NoriColors.tealBorder,
                                    ),
                                  ),
                                  child: Text(
                                    '${_legDeltaKm(_legs[idx])} km',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                      color: NoriColors.tealDark,
                                    ),
                                  ),
                                ),
                                if (_legs.length > 1 && !_isReadOnly)
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 17,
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
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: _miniField(
                                    _legs[idx].startCtrl,
                                    store.bi('Giờ đi', '開始', 'Start'),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _miniField(
                                    _legs[idx].endCtrl,
                                    store.bi('Giờ đến', '終了', 'End'),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _miniField(
                                    _legs[idx].odoStartCtrl,
                                    'KM đầu',
                                    numeric: true,
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _miniField(
                                    _legs[idx].odoEndCtrl,
                                    'KM cuối',
                                    numeric: true,
                                    onChanged: (val) {
                                      if (idx + 1 < _legs.length &&
                                          val.trim().isNotEmpty) {
                                        final nextStart = _legs[idx + 1]
                                            .odoStartCtrl
                                            .text
                                            .trim();
                                        if (nextStart.isEmpty ||
                                            nextStart == '0') {
                                          _legs[idx + 1].odoStartCtrl.text =
                                              val.trim();
                                        }
                                      }
                                      setState(() {});
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 9),
                            Container(
                              key: ValueKey('div_drv_leg_fee_section_$idx'),
                              padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFCBD5E1),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.receipt_long_rounded,
                                        size: 13.5,
                                        color: NoriColors.tealDark,
                                      ),
                                      const SizedBox(width: 4),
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
                                            fontSize: 10.8,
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
                                  const SizedBox(height: 7),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _miniField(
                                          _legs[idx].parkingCtrl,
                                          store.bi(
                                            'Đỗ xe/Cầu phà',
                                            '駐車・橋代',
                                            'Parking/Toll',
                                          ),
                                          fieldKey: ValueKey(
                                            'inp_drv_leg_parking_$idx',
                                          ),
                                          numeric: true,
                                          filledWhite: true,
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: _miniField(
                                          _legs[idx].acvCtrl,
                                          store.bi(
                                            'Vé sân bay ACV',
                                            '空港ACV',
                                            'ACV Airport',
                                          ),
                                          fieldKey: ValueKey(
                                            'inp_drv_leg_acv_$idx',
                                          ),
                                          numeric: true,
                                          filledWhite: true,
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: _miniField(
                                          _legs[idx].vetcCtrl,
                                          'VETC (ex-VAT)',
                                          fieldKey: ValueKey(
                                            'inp_drv_leg_vetc_$idx',
                                          ),
                                          numeric: true,
                                          filledWhite: true,
                                          onChanged: (_) => setState(() {}),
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

                    Container(
                      key: const ValueKey('lbl_drv_legs_fee_summary'),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: NoriColors.tealBorder),
                      ),
                      child: Text(
                        store.bi(
                          '💳 Tổng phí ${_legs.length} chặng — Đỗ xe/Cầu phà: $_computedTotalParking đ · ACV: $_computedTotalAcv đ · VETC: $_computedTotalVetc đ',
                          '💳 ${_legs.length}区間合計 — 駐車・橋代: $_computedTotalParking đ · ACV: $_computedTotalAcv đ · VETC: $_computedTotalVetc đ',
                          '💳 ${_legs.length}-Leg Fee Total — Parking: $_computedTotalParking · ACV: $_computedTotalAcv · VETC: $_computedTotalVetc',
                        ),
                        style: const TextStyle(
                          fontSize: 11.3,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.tealDark,
                        ),
                      ),
                    ),

                    // 3. Fuel Refueling Log (Explicit Gasoline vs Diesel Toggle!)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            store.bi(
                              '⛽ 2. Nhật ký Đổ Nhiên liệu (Phân biệt Xăng / Dầu)',
                              '⛽ 2. 本日の給油記録（ガソリン / 軽油）',
                              '⛽ 2. Fuel Refueling Log (Gasoline / Diesel)',
                            ),
                            style: const TextStyle(
                              fontSize: 12.8,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            key: const ValueKey('btn_drv_fuel_gasoline'),
                            onTap: _isReadOnly
                                ? null
                                : () => setState(
                                      () => _selectedFuelType = 'GASOLINE',
                                    ),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 7.5,
                                horizontal: 8,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _selectedFuelType == 'GASOLINE'
                                    ? const Color(0xFFECFDF5)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _selectedFuelType == 'GASOLINE'
                                      ? NoriColors.teal
                                      : NoriColors.border,
                                  width:
                                      _selectedFuelType == 'GASOLINE' ? 1.6 : 1,
                                ),
                              ),
                              child: Text(
                                store.bi(
                                  '${_selectedFuelType == 'GASOLINE' ? '✓ ' : ''}⛽ Đổ Xăng (RON 95)',
                                  '${_selectedFuelType == 'GASOLINE' ? '✓ ' : ''}⛽ ガソリン',
                                  '${_selectedFuelType == 'GASOLINE' ? '✓ ' : ''}⛽ Gasoline',
                                ),
                                style: TextStyle(
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w800,
                                  color: _selectedFuelType == 'GASOLINE'
                                      ? NoriColors.tealDark
                                      : NoriColors.textSub,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            key: const ValueKey('btn_drv_fuel_diesel'),
                            onTap: _isReadOnly
                                ? null
                                : () => setState(
                                      () => _selectedFuelType = 'DIESEL',
                                    ),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 7.5,
                                horizontal: 8,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _selectedFuelType == 'DIESEL'
                                    ? const Color(0xFFFFFBEB)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _selectedFuelType == 'DIESEL'
                                      ? const Color(0xFFD97706)
                                      : NoriColors.border,
                                  width:
                                      _selectedFuelType == 'DIESEL' ? 1.6 : 1,
                                ),
                              ),
                              child: Text(
                                store.bi(
                                  '${_selectedFuelType == 'DIESEL' ? '✓ ' : ''}🛢️ Đổ Dầu DO (Diesel)',
                                  '${_selectedFuelType == 'DIESEL' ? '✓ ' : ''}🛢️ 軽油 (ディーゼル)',
                                  '${_selectedFuelType == 'DIESEL' ? '✓ ' : ''}🛢️ Diesel (DO)',
                                ),
                                style: TextStyle(
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w800,
                                  color: _selectedFuelType == 'DIESEL'
                                      ? const Color(0xFF92400E)
                                      : NoriColors.textSub,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _miniField(
                            _refuelOdoCtrl,
                            store.bi('KM lúc đổ', '給油時ODO', 'Refuel ODO'),
                            numeric: true,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _miniField(
                            _fuelLitersCtrl,
                            _selectedFuelType == 'DIESEL'
                                ? store.bi(
                                    'Số lít Dầu DO',
                                    '軽油給油量(L)',
                                    'Diesel (L)',
                                  )
                                : store.bi(
                                    'Số lít Xăng',
                                    'ガソリン量(L)',
                                    'Gasoline (L)',
                                  ),
                            fieldKey: const ValueKey('inp_drv_fuel_liters'),
                            numeric: true,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _miniField(
                            _refuelStationCtrl,
                            store.bi('Cây xăng / Nơi mua', '給油所', 'Station'),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    // 4. 16-Item Daily Vehicle Inspection Checklist (2 columns x 8 rows)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            store.bi(
                              '🔧 3. Kiểm tra xe hàng ngày ($_passedChecklistCount/16 đạt)',
                              '🔧 3. 日常車両点検（$_passedChecklistCount/16 合格）',
                              '🔧 3. Daily Vehicle Check ($_passedChecklistCount/16 OK)',
                            ),
                            style: const TextStyle(
                              fontSize: 12.8,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                        ),
                        if (!_isReadOnly)
                          TextButton(
                            onPressed: () {
                              setState(() {
                                for (final k in _checklist.keys.toList()) {
                                  _checklist[k] = true;
                                }
                              });
                            },
                            child: Text(
                              store.bi('Chọn đủ 16/16', '全て合格', 'Check All 16'),
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NoriColors.border),
                      ),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final item
                              in DailyWorkingReportSheet.checklist16Items)
                            SizedBox(
                              width: 158,
                              child: InkWell(
                                onTap: _isReadOnly
                                    ? null
                                    : () {
                                        setState(() {
                                          _checklist[item.key] =
                                              !(_checklist[item.key] ?? true);
                                        });
                                      },
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                    horizontal: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        (_checklist[item.key] ?? true)
                                            ? Icons.check_box_rounded
                                            : Icons.warning_amber_rounded,
                                        size: 17,
                                        color: (_checklist[item.key] ?? true)
                                            ? NoriColors.teal
                                            : NoriColors.warning,
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          _itemLabel(item),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11.2,
                                            fontWeight: FontWeight.w700,
                                            color: NoriColors.text,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _miniField(
                            _passengerSignCtrl,
                            store.bi(
                              'Chữ ký / Tên khách xác nhận',
                              '乗客確認サイン・氏名',
                              'Passenger Confirmation Name',
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _miniField(
                            _noteCtrl,
                            store.bi('Ghi chú thêm', '備考', 'Notes'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Submit Footer
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: NoriColors.border)),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 42,
                child: FilledButton.icon(
                  key: const ValueKey('btn_drv_submit_daily_working_report'),
                  onPressed: _isReadOnly
                      ? () => Navigator.of(context).pop()
                      : (_submitting ? null : _submitReport),
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        _isReadOnly ? NoriColors.textSecondary : NoriColors.teal,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: Icon(
                    _isReadOnly
                        ? Icons.lock_clock_rounded
                        : Icons.assignment_turned_in_rounded,
                    size: 18,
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
                      fontSize: 13,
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

  Widget _miniField(
    TextEditingController ctrl,
    String label, {
    Key? fieldKey,
    bool numeric = false,
    bool filledWhite = false,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      key: fieldKey,
      controller: ctrl,
      readOnly: _isReadOnly,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      onChanged: onChanged,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 10.5),
        isDense: true,
        filled: filledWhite,
        fillColor: filledWhite ? Colors.white : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(7)),
      ),
    );
  }
}
