import 'dart:async';

import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/booking.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';
import '../widgets/nori_map_picker_dialog.dart';

class ScrCus006Booking extends StatefulWidget {
  const ScrCus006Booking({super.key});

  @override
  State<ScrCus006Booking> createState() => _ScrCus006BookingState();
}

class _ScrCus006BookingState extends State<ScrCus006Booking> {
  String _dateIso = CustomerStore.resolveLiveTodayIso();
  bool _initializedDateFromStore = false;
  String _startTime = '09:30';
  String _endTime = '11:30';
  int _seats = 7;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedDateFromStore) {
      _initializedDateFromStore = true;
      final storeToday = CustomerStoreScope.of(context).today;
      if (storeToday.isNotEmpty) {
        _dateIso = storeToday;
      }
    }
  }

  final TextEditingController _routeCtrl = TextEditingController(
    text: 'Lotte Center -> KCN Thăng Long (Họp đối tác)',
  );
  late final TextEditingController _mapsUrlCtrl = TextEditingController(
    text: NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
      NoriRouteMapEngine.parseRouteStopsAndPurpose(
        'Lotte Center -> KCN Thăng Long (Họp đối tác)',
      ).stops,
    ),
  );

  bool _manualMapsPinned = false;
  bool _geocodingMaps = false;
  Timer? _mapsGeocodeDebounce;
  int _mapsGeocodeSeq = 0;

  bool _routeTouched = false;
  String? _validationError;

  static bool _isAutoMapsUrl(String url) {
    final clean = url.trim();
    return clean.isEmpty ||
        clean.startsWith('https://www.google.com/maps/dir/?api=1&') ||
        clean.startsWith('https://www.google.com/maps/search/?api=1&');
  }

  void _syncMapsUrlFromRoute(
    String rawRoute,
    String branch, {
    bool force = false,
  }) {
    if (!force && _manualMapsPinned && !_isAutoMapsUrl(_mapsUrlCtrl.text)) {
      return;
    }
    final stops = NoriRouteMapEngine.parseRouteStopsAndPurpose(rawRoute).stops;
    final instantUrl = stops.isNotEmpty
        ? NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(stops, branch: branch)
        : '';
    _mapsUrlCtrl.text = instantUrl;

    _mapsGeocodeDebounce?.cancel();
    if (stops.isEmpty) {
      setState(() => _geocodingMaps = false);
      return;
    }

    final seq = ++_mapsGeocodeSeq;
    setState(() => _geocodingMaps = true);
    _mapsGeocodeDebounce = Timer(const Duration(milliseconds: 420), () async {
      final refined = await NoriRouteMapEngine.buildMultiStopGoogleMapsUrlAsync(
        rawRoute,
        branch: branch,
      );
      if (!mounted || seq != _mapsGeocodeSeq) return;
      setState(() {
        _geocodingMaps = false;
        if (force || !_manualMapsPinned || _isAutoMapsUrl(_mapsUrlCtrl.text)) {
          _mapsUrlCtrl.text = refined;
        }
      });
    });
  }

  String? _timeRangeError(CustomerStore store) {
    if (_startTime.compareTo(_endTime) >= 0) {
      return store.tr(
        'Giờ kết thúc phải sau giờ đón.',
        '終了時刻は開始時刻より後に設定してください。',
        'End time must be after pickup time.',
      );
    }
    return null;
  }

  ConflictSlot? _realtimeOverlap(CustomerStore store) {
    if (_timeRangeError(store) != null) return null;
    final isR04Staff = store.currentUser.role == 'R04';
    return store.findSelfBookingConflict(
      date: _dateIso,
      start: _startTime,
      end: _endTime,
      isSharedCarMode: isR04Staff,
    );
  }

  String? _overlapInlineError(CustomerStore store) {
    final hit = _realtimeOverlap(store);
    if (hit == null) return null;
    return store.tr(
      'Trùng giờ với lịch đã có (${hit.start}–${hit.end} · ${hit.label}). Vui lòng chọn khung giờ khác.',
      '既存スケジュールと重複しています（${hit.start}–${hit.end} · ${hit.label}）。別の時間帯を選択してください。',
      'Overlaps an existing schedule (${hit.start}–${hit.end} · ${hit.label}). Please choose another time slot.',
    );
  }

  String? _routeInlineError(CustomerStore store) {
    if (!_routeTouched) return null;
    final clean = _routeCtrl.text.trim();
    if (clean.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const [
          'Điểm đón / điểm đến',
          '乗降地',
          'Pickup / Drop-off',
        ],
      );
    }
    if (clean.length < 4) {
      return store.tr(
        'Vui lòng nhập cụ thể điểm đón và điểm đến (tối thiểu 4 ký tự).',
        '乗降場所を4文字以上で具体的に入力してください。',
        'Please specify pickup and drop-off (at least 4 characters).',
      );
    }
    return null;
  }

  String? _mapsInlineError(CustomerStore store) {
    final clean = _mapsUrlCtrl.text.trim();
    if (clean.isEmpty) return null;
    final ok = RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(clean);
    if (!ok) {
      return store.tr(
        'Link Google Maps phải bắt đầu bằng http:// hoặc https://',
        'GoogleマップURLは http:// または https:// で始まる必要があります',
        'Google Maps link must start with http:// or https://',
      );
    }
    return null;
  }

  @override
  void dispose() {
    _mapsGeocodeDebounce?.cancel();
    _routeCtrl.dispose();
    _mapsUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_dateIso) ?? DateTime(2026, 12, 7);
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2026, 1, 1),
      lastDate: DateTime(2028, 12, 31),
    );
    if (picked != null && mounted) {
      final y = picked.year.toString().padLeft(4, '0');
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      setState(() {
        _dateIso = '$y-$m-$d';
        _validationError = null;
      });
    }
  }

  Future<void> _pickTime({required bool isStart}) async {
    final raw = isStart ? _startTime : _endTime;
    final parts = raw.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 9,
      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 30) : 30,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (picked != null && mounted) {
      final formatted =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      setState(() {
        if (isStart) {
          _startTime = formatted;
        } else {
          _endTime = formatted;
        }
        _validationError = null;
      });
    }
  }

  void _handleSubmit(CustomerStore store) {
    setState(() {
      _routeTouched = true;
    });
    final overlapErr = _overlapInlineError(store);
    if (_timeRangeError(store) != null ||
        _routeInlineError(store) != null ||
        _mapsInlineError(store) != null ||
        overlapErr != null) {
      if (overlapErr != null) {
        setState(() {
          _validationError = overlapErr;
        });
      }
      return;
    }

    final enteredMaps = _mapsUrlCtrl.text.trim();
    final effectiveMapsUrl = enteredMaps.isNotEmpty
        ? enteredMaps
        : NoriRouteMapEngine.buildMultiStopGoogleMapsUrl(
            NoriRouteMapEngine.parseRouteStopsAndPurpose(_routeCtrl.text).stops,
            branch: store.currentUser.branch,
          );

    final normalizedRoute = _routeCtrl.text
        .trim()
        .replaceAll(RegExp(r'\s*(?:->|→)\s*\r?\n\s*'), ' -> ')
        .replaceAll(RegExp(r'\s*\r?\n\s*(?:->|→)\s*'), ' -> ')
        .replaceAll(RegExp(r'\s*\r?\n+\s*'), ' -> ');

    // Per SPEC SCR_CUS_006 Sheet 38: auto-route by role (R04 -> R03 approval; R03/R05 -> Dispatch Drafts)
    final isR04Staff = store.currentUser.role == 'R04';
    final res = store.submitSelfBooking(
      date: _dateIso,
      start: _startTime,
      end: _endTime,
      seats: _seats,
      vehicleId: '',
      driverId: '',
      route: normalizedRoute,
      mapsUrl: effectiveMapsUrl,
      deptNote: store.currentUser.deptFor(store.lang),
      isSharedCarMode: isR04Staff,
    );

    if (!res.ok) {
      setState(() {
        _validationError = store.msgText(
          res.msgId ?? 'MSG-COM-E02',
          fieldTri: res.fieldTri,
        );
      });
      return;
    }

    setState(() {
      _validationError = null;
    });
  }

  Future<void> _openMapPicker(
    CustomerStore store, {
    String? slotKind,
    int slotIndex = 0,
  }) async {
    await NoriMapPickerDialog.show(
      context,
      lang: store.lang,
      branch: store.currentUser.branch,
      initialRoute: _routeCtrl.text,
      initialSlotKind: slotKind,
      initialSlotIndex: slotIndex,
      onRouteChanged: (nextRoute) {
        if (!mounted) return;
        setState(() {
          _routeCtrl.text = nextRoute;
          _routeTouched = true;
          _manualMapsPinned = false;
          _validationError = null;
        });
        _syncMapsUrlFromRoute(
          nextRoute,
          store.currentUser.branch,
          force: true,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final isR04Staff = store.currentUser.role == 'R04';
    final dayOccupiedSlots = store.bookedSlotsForSelfBooking(
      date: _dateIso,
      isSharedCarMode: isR04Staff,
    );
    final liveOverlapErr = _overlapInlineError(store);

    return Column(
      children: [
        NoriAppHeader(
          title: bi(
            lang,
            '📅 Đặt lịch xe',
            '📅 配車予約',
            '📅 Book a Vehicle',
          ),
          trailing: NoriHeaderActionBtn(
            label: '⚙️',
            onTap: () => store.navigate(CustomerScreenId.scrCus010),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NoriCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Role-aware routing info banner per SPEC SCR_CUS_006 Sheet 38
                      NoriAlert(
                        tone: NoriAlertTone.info,
                        text: isR04Staff
                            ? bi(
                                lang,
                                '🏢 Tài khoản R04 (${store.currentUser.companyCode}): Yêu cầu sẽ chuyển Quản lý R03 phê duyệt trước khi gửi Bộ phận Điều phối xếp xe.',
                                '🏢 法人社員 R04 (${store.currentUser.companyCode}): 法人管理者（R03）の承認後に配車デスクへ連携されます。',
                                '🏢 Corporate Staff R04 (${store.currentUser.companyCode}): Request routes to R03 Manager approval before Dispatch.',
                              )
                            : bi(
                                lang,
                                '⚡ Tài khoản ${store.currentUser.role}: Yêu cầu chuyển thẳng tới Bộ phận Điều phối (Đơn nháp & Chuông thông báo) để xếp xe & tài xế.',
                                '⚡ ${store.currentUser.role}: リクエストは配車デスク（下書き・通知ベル）へ直接送信されます。',
                                '⚡ ${store.currentUser.role}: Request routes directly to NORI Dispatch Drafts & Notification Bell.',
                              ),
                      ),
                      const SizedBox(height: 12),

                      // Service Date
                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Ngày sử dụng xe',
                          '利用日',
                          'Service Date',
                        ),
                        requiredField: true,
                      ),
                      InkWell(
                        key: const Key('inp_book_date'),
                        onTap: _pickDate,
                        borderRadius: BorderRadius.circular(8),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            suffixIcon: Icon(
                              Icons.calendar_today_outlined,
                              size: 17,
                            ),
                          ),
                          child: Text(
                            _dateIso,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Start & End Time
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                NoriFieldLabel(
                                  label: bi(
                                    lang,
                                    'Giờ đón',
                                    '開始時刻',
                                    'Pickup Time',
                                  ),
                                  requiredField: true,
                                ),
                                InkWell(
                                  key: const Key('inp_start_time'),
                                  onTap: () => _pickTime(isStart: true),
                                  borderRadius: BorderRadius.circular(8),
                                  child: InputDecorator(
                                    decoration: const InputDecoration(
                                      suffixIcon:
                                          Icon(Icons.access_time, size: 17),
                                    ),
                                    child: Text(
                                      _startTime,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                NoriFieldLabel(
                                  label: bi(
                                    lang,
                                    'Giờ kết thúc',
                                    '終了時刻',
                                    'End Time',
                                  ),
                                  requiredField: true,
                                ),
                                InkWell(
                                  key: const Key('inp_end_time'),
                                  onTap: () => _pickTime(isStart: false),
                                  borderRadius: BorderRadius.circular(8),
                                  child: InputDecorator(
                                    decoration: InputDecoration(
                                      errorText: _timeRangeError(store),
                                      suffixIcon: const Icon(
                                        Icons.access_time,
                                        size: 17,
                                      ),
                                    ),
                                    child: Text(
                                      _endTime,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (liveOverlapErr != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          liveOverlapErr,
                          key: const Key('lbl_inline_overlap_error'),
                          style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (dayOccupiedSlots.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                bi(
                                  lang,
                                  '📌 Khung giờ đã có lịch trong ngày $_dateIso:',
                                  '📌 $_dateIso の既存予約時間帯:',
                                  '📌 Occupied slots on $_dateIso:',
                                ),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF475569),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 6,
                                runSpacing: 5,
                                children: [
                                  for (final slot in dayOccupiedSlots)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEF2F2),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: const Color(0xFFFECACA),
                                        ),
                                      ),
                                      child: Text(
                                        '⏰ ${slot.start}–${slot.end} (${slot.label})',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFFB91C1C),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),

                      // Quick Time Preset Chips to easily test overlap vs available slots
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _TimePresetChip(
                            label: '09:00–10:30 (Overlap)',
                            onTap: () => setState(() {
                              _startTime = '09:00';
                              _endTime = '10:30';
                              _validationError = null;
                            }),
                          ),
                          _TimePresetChip(
                            label: '11:30–13:15 (Free)',
                            onTap: () => setState(() {
                              _startTime = '11:30';
                              _endTime = '13:15';
                              _validationError = null;
                            }),
                          ),
                          _TimePresetChip(
                            label: '17:00–19:00 (Free)',
                            onTap: () => setState(() {
                              _startTime = '17:00';
                              _endTime = '19:00';
                              _validationError = null;
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Requested Vehicle Size
                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Loại xe / Số chỗ yêu cầu',
                          '希望車種・定員',
                          'Requested Vehicle Size',
                        ),
                        requiredField: true,
                      ),
                      DropdownButtonFormField<int>(
                        key: const Key('sel_book_seats'),
                        initialValue: _seats,
                        isExpanded: true,
                        items: [
                          DropdownMenuItem(
                            value: 4,
                            child: Text(
                              bi(
                                lang,
                                'Xe 4–5 chỗ (Sedan)',
                                '4〜5人乗り（セダン）',
                                '4–5 Seats (Sedan)',
                              ),
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 7,
                            child: Text(
                              bi(
                                lang,
                                'Xe 7 chỗ (MPV / SUV)',
                                '7人乗り（MPV・SUV）',
                                '7 Seats (MPV / SUV)',
                              ),
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 16,
                            child: Text(
                              bi(
                                lang,
                                'Xe 10–16 chỗ (Transit / Van)',
                                '10〜16人乗り（バン）',
                                '10–16 Seats (Van)',
                              ),
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 29,
                            child: Text(
                              bi(
                                lang,
                                'Xe 29–34 chỗ (Bus)',
                                '29〜34人乗り（バス）',
                                '29–34 Seats (Bus)',
                              ),
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _seats = v);
                        },
                      ),
                      const SizedBox(height: 12),

                      // Ô 1: Lộ trình đón -> trả (Dạng Textarea rộng 100% chiều ngang, nút Chọn trên Maps cố định góc phải tiêu đề)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: RichText(
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              text: TextSpan(
                                text: bi(
                                  lang,
                                  'Điểm đón → Điểm đến & Ghi chú mục đích',
                                  '乗降場所・利用目的',
                                  'Pickup → Drop-off & Purpose',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: NoriTheme.textBody,
                                ),
                                children: const [
                                  TextSpan(
                                    text: ' *',
                                    style: TextStyle(
                                      color: NoriTheme.danger,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            key: const Key('btn_cus_pick_map'),
                            onTap: () => _openMapPicker(store),
                            borderRadius: BorderRadius.circular(7),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(
                                  color: const Color(0xFFBFDBFE),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.location_on_outlined,
                                    size: 14,
                                    color: Color(0xFF1D4ED8),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    bi(
                                      lang,
                                      'Chọn trên Maps',
                                      'マップ選択',
                                      'Pick on Map',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const Key('inp_pickup_drop'),
                        controller: _routeCtrl,
                        minLines: 3,
                        maxLines: 5,
                        maxLength: 255,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.4,
                        ),
                        onChanged: (val) {
                          setState(() {
                            _routeTouched = true;
                            _validationError = null;
                          });
                          _syncMapsUrlFromRoute(
                            val,
                            store.currentUser.branch,
                          );
                        },
                        decoration: InputDecoration(
                          counterText: '',
                          alignLabelWithHint: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          errorText: _routeInlineError(store),
                          hintMaxLines: 3,
                          hintText: bi(
                            lang,
                            'VD: Lotte Center -> KCN Yên Phong - KCN Thăng Long (Họp đối tác)',
                            '例: ロッテセンター -> イエンフォン - タンロン工業団地（打合せ）',
                            'e.g. Lotte Center -> Yen Phong IP - Thang Long IP (Meeting)',
                          ),
                        ),
                      ),
                      Builder(
                        builder: (_) {
                          final previewStops = NoriRouteMapEngine
                              .parseRouteStopsAndPurpose(_routeCtrl.text)
                              .stops;
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                for (var i = 0; i < previewStops.length; i++) ...[
                                  if (i > 0)
                                    const Text(
                                      '→',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF94A3B8),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  InkWell(
                                    onTap: () => _openMapPicker(
                                      store,
                                      slotKind: 'index',
                                      slotIndex: i,
                                    ),
                                    borderRadius: BorderRadius.circular(5),
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        maxWidth: 168,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: i == 0
                                            ? const Color(0xFFECFDF5)
                                            : (i == previewStops.length - 1 &&
                                                    previewStops.length > 1
                                                ? const Color(0xFFFFF1F2)
                                                : const Color(0xFFFFFBEB)),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: i == 0
                                              ? const Color(0xFFA7F3D0)
                                              : (i == previewStops.length - 1 &&
                                                      previewStops.length > 1
                                                  ? const Color(0xFFFECDD3)
                                                  : const Color(0xFFFDE68A)),
                                        ),
                                      ),
                                      child: Text(
                                        '${i == 0 ? '🟢' : (i == previewStops.length - 1 && previewStops.length > 1 ? '🏁' : '🟠 $i.')} ${previewStops[i]}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.8,
                                          fontWeight: FontWeight.w700,
                                          color: i == 0
                                              ? const Color(0xFF065F46)
                                              : (i == previewStops.length - 1 &&
                                                      previewStops.length > 1
                                                  ? const Color(0xFF9F1239)
                                                  : const Color(0xFF92400E)),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                                InkWell(
                                  key: const Key('btn_cus_add_stop_map'),
                                  onTap: () => _openMapPicker(
                                    store,
                                    slotKind: previewStops.isEmpty
                                        ? 'pickup'
                                        : (previewStops.length == 1
                                            ? 'dropoff'
                                            : 'add'),
                                  ),
                                  borderRadius: BorderRadius.circular(5),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: const Color(0xFFBFDBFE),
                                      ),
                                    ),
                                    child: Text(
                                      previewStops.length <= 1
                                          ? bi(
                                              lang,
                                              '🏁 + Điểm trả',
                                              '🏁 + 降車地',
                                              '🏁 + Drop-off',
                                            )
                                          : bi(
                                              lang,
                                              '＋ Thêm điểm',
                                              '＋ 経由地',
                                              '＋ Add Stop',
                                            ),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1D4ED8),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),

                      // Ô 2: Link Google Maps lộ trình (Tiêu đề + nhóm nút nằm gọn trên 1 hàng ngang)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    bi(
                                      lang,
                                      '🗺️ Link Google Maps',
                                      '🗺️ マップ経路URL',
                                      '🗺️ Google Maps Link',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: NoriTheme.textBody,
                                    ),
                                  ),
                                ),
                                if (_geocodingMaps) ...[
                                  const SizedBox(width: 5),
                                  const SizedBox(
                                    width: 11,
                                    height: 11,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            key: const Key('btn_cus_regen_maps'),
                            onTap: () {
                              setState(() => _manualMapsPinned = false);
                              _syncMapsUrlFromRoute(
                                _routeCtrl.text,
                                store.currentUser.branch,
                                force: true,
                              );
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFBFDBFE),
                                ),
                              ),
                              child: Text(
                                bi(
                                  lang,
                                  '🔄 Tự tạo',
                                  '🔄 自動生成',
                                  '🔄 Sync',
                                ),
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1D4ED8),
                                ),
                              ),
                            ),
                          ),
                          if (_mapsUrlCtrl.text
                              .trim()
                              .startsWith('http')) ...[
                            const SizedBox(width: 5),
                            InkWell(
                              key: const Key('btn_cus_preview_maps'),
                              onTap: () {
                                openExternalUrl(_mapsUrlCtrl.text.trim());
                              },
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFA7F3D0),
                                  ),
                                ),
                                child: Text(
                                  bi(
                                    lang,
                                    '↗ Xem',
                                    '↗ 開く',
                                    '↗ Open',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF047857),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const Key('inp_cus_maps_url'),
                        controller: _mapsUrlCtrl,
                        maxLength: 500,
                        onChanged: (val) => setState(() {
                          _manualMapsPinned = !_isAutoMapsUrl(val);
                        }),
                        style: const TextStyle(fontSize: 12.5),
                        decoration: InputDecoration(
                          counterText: '',
                          errorText: _mapsInlineError(store),
                          hintText: bi(
                            lang,
                            'Tự động tạo từ lộ trình trên hoặc dán link Google Maps...',
                            '上のルートから自動生成、またはURLを貼付...',
                            'Auto-generated from route above or paste Google Maps URL...',
                          ),
                        ),
                      ),

                      if (_validationError != null) ...[
                        const SizedBox(height: 12),
                        NoriAlert(
                          key: const Key('lbl_conflict_alert'),
                          tone: NoriAlertTone.error,
                          text: _validationError!,
                        ),
                      ],

                      const SizedBox(height: 14),
                      SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          key: const Key('btn_submit_booking'),
                          onPressed: () => _handleSubmit(store),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: NoriTheme.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            bi(
                              lang,
                              '📨 Gửi yêu cầu đặt xe',
                              '📨 配車リクエストを送信',
                              '📨 Submit Booking Request',
                            ),
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (store.recentCustomerBookingRequests.isNotEmpty)
                  NoriCard(
                    key: const Key('card_cus_recent_requests'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                bi(
                                  lang,
                                  '📋 Trạng thái yêu cầu đặt xe (Trực tiếp)',
                                  '📋 配車リクエスト状況（リアルタイム）',
                                  '📋 Live Booking Request Status',
                                ),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: NoriTheme.text,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: NoriTheme.primaryLight,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${store.recentCustomerBookingRequests.length}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: NoriTheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (final reqBk
                            in store.recentCustomerBookingRequests) ...[
                          _LiveBookingRequestTile(
                            booking: reqBk,
                            store: store,
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LiveBookingRequestTile extends StatelessWidget {
  const _LiveBookingRequestTile({
    required this.booking,
    required this.store,
  });

  final Booking booking;
  final CustomerStore store;

  @override
  Widget build(BuildContext context) {
    final lang = store.lang;
    final st = booking.status.toLowerCase();
    final veh = store.vehicleById(booking.vehicleId);
    final drv = store.driverById(booking.driverId);

    late final Color badgeBg;
    late final Color badgeFg;
    late final String statusText;
    if (st == 'pending_corp') {
      badgeBg = const Color(0xFFFEF3C7);
      badgeFg = const Color(0xFFB45309);
      statusText = bi(
        lang,
        '🟡 Chờ Quản lý DN duyệt',
        '🟡 企業管理者承認待ち',
        '🟡 Awaiting Corp Approval',
      );
    } else if (st == 'draft') {
      badgeBg = const Color(0xFFEDE9FE);
      badgeFg = const Color(0xFF6D28D9);
      statusText = bi(
        lang,
        '🟣 Đang chờ Điều phối xếp xe',
        '🟣 配車手配待ち',
        '🟣 Awaiting Dispatch Assignment',
      );
    } else if (st == 'need_sub') {
      badgeBg = const Color(0xFFFFEDD5);
      badgeFg = const Color(0xFFC2410C);
      statusText = bi(
        lang,
        '🟠 Đang đổi xe thay thế (BU)',
        '🟠 代替車（BU）手配中',
        '🟠 Arranging BU Substitute',
      );
    } else if (st == 'rejected' || st == 'cancelled') {
      badgeBg = const Color(0xFFFEE2E2);
      badgeFg = const Color(0xFFB91C1C);
      statusText = st == 'rejected'
          ? bi(lang, '🔴 Từ chối phê duyệt', '🔴 却下', '🔴 Rejected')
          : bi(lang, '🔴 Đã hủy', '🔴 キャンセル', '🔴 Cancelled');
    } else if (st == 'sub_assigned') {
      badgeBg = const Color(0xFFDCFCE7);
      badgeFg = const Color(0xFF15803D);
      statusText = bi(
        lang,
        '🟢 Đã xếp xe thay thế (BU)',
        '🟢 代替車（BU）確定',
        '🟢 BU Vehicle Assigned',
      );
    } else {
      badgeBg = const Color(0xFFDCFCE7);
      badgeFg = const Color(0xFF15803D);
      statusText = bi(
        lang,
        '🟢 Đã phân công xe',
        '🟢 配車確定',
        '🟢 Vehicle Assigned',
      );
    }

    final isDispatched = st == 'confirmed' || st == 'sub_assigned';
    final bno = booking.bookingNo.isNotEmpty ? booking.bookingNo : booking.id;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: NoriTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '#$bno · ${booking.date} (${booking.start}–${booking.end})',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: NoriTheme.text,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: badgeFg,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '📍 ${booking.routeFor(lang)}',
            style: const TextStyle(
              fontSize: 12,
              color: NoriTheme.textBody,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (isDispatched) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '🚘 ${veh?.plate ?? '—'} · ${drv?.name ?? '—'}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: NoriTheme.primary,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => store.focusDispatchedBookingOnHome(booking.id),
                  borderRadius: BorderRadius.circular(7),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: NoriTheme.primary,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      bi(
                        lang,
                        '📍 Xem GPS',
                        '📍 GPS確認',
                        '📍 Track GPS',
                      ),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TimePresetChip extends StatelessWidget {
  const _TimePresetChip({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: NoriTheme.pillBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: NoriTheme.border),
        ),
        child: Text(
          '🕒 $label',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: NoriTheme.textBody,
          ),
        ),
      ),
    );
  }
}
