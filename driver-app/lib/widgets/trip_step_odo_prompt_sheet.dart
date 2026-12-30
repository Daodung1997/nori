import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../core/utils/nori_number_formatter.dart';
import '../models/nori_models.dart';
import '../state/driver_store.dart';

/// Fast 1-Thumb Pickup (`ONBOARD`) & Drop-off (`DONE`) ODO + Location + Timestamp Capture Sheet.
/// Pre-fills current `HH:mm`, stop location, and chained vehicle ODO so the driver
/// completes each trip step in 1–2 taps without retyping routes at the end of the day.
class TripStepOdoPromptSheet extends StatefulWidget {
  const TripStepOdoPromptSheet({
    super.key,
    required this.store,
    required this.booking,
    required this.targetStep,
  });

  final DriverStore store;
  final Booking booking;
  final TripStep targetStep; // TripStep.onboard or TripStep.done

  static Future<void> show(
    BuildContext context, {
    required DriverStore store,
    required Booking booking,
    required TripStep targetStep,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => TripStepOdoPromptSheet(
        store: store,
        booking: booking,
        targetStep: targetStep,
      ),
    );
  }

  @override
  State<TripStepOdoPromptSheet> createState() => _TripStepOdoPromptSheetState();
}

class _TripStepOdoPromptSheetState extends State<TripStepOdoPromptSheet> {
  late final TextEditingController _odoCtrl;
  late final TextEditingController _timeCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _parkingCtrl;
  late final TextEditingController _acvCtrl;
  late final TextEditingController _vetcCtrl;

  bool _showFeeInputs = false;

  DriverStore get store => widget.store;
  Booking get bk => widget.booking;
  bool get isPickupStep => widget.targetStep == TripStep.onboard;

  int get _basePickupOdo => bk.odoStartKm > 0
      ? bk.odoStartKm
      : store.suggestedNextOdoForVehicle(bk.vehicleId);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final hhmm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    _timeCtrl = TextEditingController(text: hhmm);

    if (isPickupStep) {
      final suggestedStart = store.suggestedNextOdoForVehicle(bk.vehicleId);
      _odoCtrl = TextEditingController(
        text: NoriNumberFormat.formatInt(suggestedStart),
      );
      _locationCtrl = TextEditingController(text: bk.pickupStopGuess);
    } else {
      final startOdo = _basePickupOdo;
      final estDelta = bk.kmToday > 0 ? bk.kmToday.round().clamp(2, 400) : 20;
      final suggestedEnd =
          bk.odoEndKm >= startOdo && bk.odoEndKm > 0 ? bk.odoEndKm : (startOdo + estDelta);
      _odoCtrl = TextEditingController(
        text: NoriNumberFormat.formatInt(suggestedEnd),
      );
      _locationCtrl = TextEditingController(text: bk.dropoffStopGuess);
    }

    _parkingCtrl = TextEditingController(
      text: NoriNumberFormat.formatInt(bk.parkingTollFeeVnd, emptyWhenZero: true),
    );
    _acvCtrl = TextEditingController(
      text: NoriNumberFormat.formatInt(bk.acvAirportFeeVnd, emptyWhenZero: true),
    );
    _vetcCtrl = TextEditingController(
      text: NoriNumberFormat.formatInt(bk.vetcExVatVnd, emptyWhenZero: true),
    );
    _showFeeInputs = bk.parkingTollFeeVnd > 0 ||
        bk.acvAirportFeeVnd > 0 ||
        bk.vetcExVatVnd > 0 ||
        bk.routeVi.toLowerCase().contains('nội bài') ||
        bk.routeVi.toLowerCase().contains('sân bay');
  }

  @override
  void dispose() {
    _odoCtrl.dispose();
    _timeCtrl.dispose();
    _locationCtrl.dispose();
    _parkingCtrl.dispose();
    _acvCtrl.dispose();
    _vetcCtrl.dispose();
    super.dispose();
  }

  void _nudgeOdo(int delta) {
    final cur = NoriNumberFormat.parseInt(_odoCtrl.text, _basePickupOdo);
    final minVal = isPickupStep ? 0 : _basePickupOdo;
    final next = (cur + delta).clamp(minVal, 9999999);
    setState(() {
      _odoCtrl.text = NoriNumberFormat.formatInt(next);
    });
  }

  void _setClockText(String hhmm) {
    setState(() {
      _timeCtrl.text = hhmm;
    });
  }

  void _nudgeTimeMinutes(int deltaMin) {
    final curMin = Booking.parseHhMmToMinutes(_timeCtrl.text) ??
        Booking.parseHhMmToMinutes(isPickupStep ? bk.start : bk.end) ??
        480;
    final next = (curMin + deltaMin).clamp(0, 23 * 60 + 59);
    final h = (next ~/ 60).toString().padLeft(2, '0');
    final m = (next % 60).toString().padLeft(2, '0');
    _setClockText('$h:$m');
  }

  static final List<String> _halfHourSlots = List<String>.generate(
    48,
    (idx) {
      final hh = (idx ~/ 2).toString().padLeft(2, '0');
      final mm = (idx.isEven ? 0 : 30).toString().padLeft(2, '0');
      return '$hh:$mm';
    },
  );

  void _confirmAndSave() {
    final enteredOdo = NoriNumberFormat.parseInt(_odoCtrl.text);
    if (enteredOdo <= 0) {
      store.emitToast(
        store.bi(
          '⚠️ Vui lòng nhập chỉ số công-tơ-mét (ODO > 0 km)!',
          '⚠️ 正しいODOメーター値を入力してください！',
          '⚠️ Please enter a valid odometer reading (> 0 km)!',
        ),
        forceType: NoriMsgType.error,
      );
      return;
    }
    if (!isPickupStep && enteredOdo < _basePickupOdo) {
      store.emitToast(
        store.bi(
          '⚠️ ODO kết thúc ($enteredOdo km) không được nhỏ hơn ODO lúc đón ($_basePickupOdo km)!',
          '⚠️ 降車時ODO ($enteredOdo) は乗車時ODO ($_basePickupOdo) 以上で入力してください！',
          '⚠️ Drop-off ODO ($enteredOdo) cannot be less than Pickup ODO ($_basePickupOdo)!',
        ),
        forceType: NoriMsgType.error,
      );
      return;
    }

    store.advanceTripStep(
      bk.id,
      widget.targetStep,
      odoKm: enteredOdo,
      actualTime: _timeCtrl.text.trim(),
      locationText: _locationCtrl.text.trim(),
      parkingTollFeeVnd:
          isPickupStep ? null : NoriNumberFormat.parseInt(_parkingCtrl.text),
      acvAirportFeeVnd:
          isPickupStep ? null : NoriNumberFormat.parseInt(_acvCtrl.text),
      vetcExVatVnd:
          isPickupStep ? null : NoriNumberFormat.parseInt(_vetcCtrl.text),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final currentOdo = NoriNumberFormat.parseInt(_odoCtrl.text);
    final computedTripKm =
        !isPickupStep ? (currentOdo - _basePickupOdo).clamp(0, 999999) : 0;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SingleChildScrollView(
          key: const ValueKey('sheet_drv_trip_step_odo'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isPickupStep
                          ? const Color(0xFFDBEAFE)
                          : const Color(0xFFD1FAE5),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isPickupStep
                          ? Icons.person_pin_circle_rounded
                          : Icons.flag_circle_rounded,
                      size: 22,
                      color: isPickupStep
                          ? NoriColors.primary
                          : NoriColors.tealDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isPickupStep
                              ? store.bi(
                                  '2. Xác nhận Đón khách & Ghi ODO',
                                  '2. 乗車確認・開始ODO記録',
                                  '2. Confirm Pickup & Start ODO',
                                )
                              : store.bi(
                                  '3. Kết thúc Chuyến & Chốt ODO',
                                  '3. 降車完了・終了ODO記録',
                                  '3. Complete Trip & End ODO',
                                ),
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                            color: NoriColors.text,
                          ),
                        ),
                        Text(
                          '${bk.bookingNo} · 👤 ${bk.passenger} (${bk.start}–${bk.end})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),

              if (!isPickupStep) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: NoriColors.tealBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '🟢 ${store.bi('Lúc đón', '乗車', 'Picked up')}: ${bk.actualPickupTime.isNotEmpty ? bk.actualPickupTime : bk.start} · ${bk.pickupStopGuess} · ODO: $_basePickupOdo km',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: NoriColors.tealDark,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: NoriColors.teal,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '+$computedTripKm km',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // Big ODO Field + 1-Tap Quick Nudge Chips
              Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: TextField(
                      key: const ValueKey('inp_drv_step_odo'),
                      controller: _odoCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [NoriThousandsNumberFormatter()],
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: NoriColors.text,
                      ),
                      decoration: InputDecoration(
                        labelText: isPickupStep
                            ? store.bi(
                                '🔢 Chỉ số ODO lúc đón (km)',
                                '🔢 乗車時ODOメーター (km)',
                                '🔢 Pickup Odometer (km)',
                              )
                            : store.bi(
                                '🔢 Chỉ số ODO kết thúc (km)',
                                '🔢 降車時ODOメーター (km)',
                                '🔢 Drop-off Odometer (km)',
                              ),
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: TextField(
                      key: const ValueKey('inp_drv_step_time'),
                      controller: _timeCtrl,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                      decoration: InputDecoration(
                        labelText: isPickupStep
                            ? store.bi('⏰ Giờ đón TT', '⏰ 実乗車時刻', '⏰ Actual Pickup')
                            : store.bi('⏰ Giờ trả TT', '⏰ 実降車時刻', '⏰ Actual End'),
                        suffixIcon: PopupMenuButton<String>(
                          tooltip: store.bi('Chọn giờ nhanh (30p)', '30分単位で選択', 'Quick 30m time select'),
                          constraints: const BoxConstraints(
                            maxHeight: 300,
                            minWidth: 118,
                          ),
                          icon: const Icon(
                            Icons.arrow_drop_down_circle_outlined,
                            size: 19,
                          ),
                          onSelected: _setClockText,
                          itemBuilder: (_) => [
                            for (final slot in _halfHourSlots)
                              PopupMenuItem<String>(
                                value: slot,
                                height: 36,
                                child: Text(
                                  slot,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: _timeCtrl.text.trim() == slot
                                        ? FontWeight.w900
                                        : FontWeight.w600,
                                    color: _timeCtrl.text.trim() == slot
                                        ? NoriColors.primary
                                        : NoriColors.text,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 6),
              // Quick time adjustment chips + Live Scheduled vs Actual Overtime Preview
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: const Color(0xFFEFF6FF),
                    label: Text(
                      '🕒 ${store.bi('Giờ đặt', '予定', 'Sched')} (${isPickupStep ? bk.start : bk.end})',
                      style: const TextStyle(
                        fontSize: 10.8,
                        fontWeight: FontWeight.w800,
                        color: NoriColors.primary,
                      ),
                    ),
                    onPressed: () =>
                        _setClockText(isPickupStep ? bk.start : bk.end),
                  ),
                  for (final dtMin in [-15, 15, 30])
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: const Color(0xFFF8FAFC),
                      label: Text(
                        dtMin > 0 ? '+${dtMin}p' : '${dtMin}p',
                        style: const TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.text,
                        ),
                      ),
                      onPressed: () => _nudgeTimeMinutes(dtMin),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              // Quick +/- km adjustment chips for 1-thumb comfort
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final delta in [-5, -1, 1, 2, 5, 10])
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      backgroundColor: const Color(0xFFF1F5F9),
                      label: Text(
                        delta > 0 ? '+$delta km' : '$delta km',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.text,
                        ),
                      ),
                      onPressed: () => _nudgeOdo(delta),
                    ),
                ],
              ),

              const SizedBox(height: 10),

              // Location input (pre-filled from route)
              TextField(
                key: const ValueKey('inp_drv_step_location'),
                controller: _locationCtrl,
                style:
                    const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w700),
                decoration: InputDecoration(
                  labelText: isPickupStep
                      ? store.bi(
                          '📍 Vị trí đón khách thực tế',
                          '📍 実際の乗車場所',
                          '📍 Actual Pickup Location',
                        )
                      : store.bi(
                          '🏁 Vị trí khách kết thúc chuyến',
                          '🏁 実際の降車場所',
                          '🏁 Actual Drop-off Location',
                        ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),

              // Optional quick per-trip tolls at Drop-off (`DONE`)
              if (!isPickupStep) ...[
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => setState(() => _showFeeInputs = !_showFeeInputs),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          _showFeeInputs
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.add_card_rounded,
                          size: 16,
                          color: NoriColors.tealDark,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            store.bi(
                              'Phí đỗ xe · sân bay ACV · VETC chuyến này (nếu có)',
                              'この便の駐車・空港ACV・VETC通行料（任意）',
                              'Parking · ACV Airport · VETC fees on this trip (optional)',
                            ),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.tealDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showFeeInputs) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: _smallFeeField(
                          _parkingCtrl,
                          store.bi('Đỗ xe/Cầu phà', '駐車・橋代', 'Parking/Toll'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _smallFeeField(
                          _acvCtrl,
                          store.bi('Vé sân bay ACV', '空港ACV', 'ACV Airport'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _smallFeeField(_vetcCtrl, 'VETC (ex-VAT)'),
                      ),
                    ],
                  ),
                ],
              ],

              const SizedBox(height: 14),
              SizedBox(
                height: 44,
                child: FilledButton.icon(
                  key: const ValueKey('btn_drv_confirm_step_odo'),
                  onPressed: _confirmAndSave,
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        isPickupStep ? NoriColors.primary : NoriColors.teal,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: Icon(
                    isPickupStep
                        ? Icons.how_to_reg_rounded
                        : Icons.task_alt_rounded,
                    size: 19,
                  ),
                  label: Text(
                    isPickupStep
                        ? store.bi(
                            '✓ Xác nhận Đón khách & Lưu ODO',
                            '✓ 乗車確認・開始ODOを保存',
                            '✓ Confirm Pickup & Save ODO',
                          )
                        : store.bi(
                            '✓ Hoàn thành Chuyến ($computedTripKm km) & Chốt ODO',
                            '✓ 運行完了 ($computedTripKm km)・ODO確定',
                            '✓ Complete Trip ($computedTripKm km) & Save ODO',
                          ),
                    style: const TextStyle(
                      fontSize: 13.2,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _smallFeeField(TextEditingController ctrl, String label) {
    return TextField(
      controller: ctrl,
      keyboardType: TextInputType.number,
      inputFormatters: const [NoriThousandsNumberFormatter()],
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 10.2),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(7)),
      ),
    );
  }
}
