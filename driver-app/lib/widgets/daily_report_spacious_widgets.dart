import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../core/utils/nori_number_formatter.dart';
import '../state/driver_store.dart';
import 'daily_report_voice_assistant.dart';

/// Spacious, thumb-friendly input field (`>= 52px` tall, `14.8px` bold text,
/// `12.5px` clear label, optional inline `🎤` voice dictation button).
class NoriSpaciousReportField extends StatelessWidget {
  const NoriSpaciousReportField({
    super.key,
    required this.controller,
    required this.label,
    required this.readOnly,
    this.fieldKey,
    this.voiceButtonKey,
    this.numeric = false,
    this.decimal = false,
    this.minLines = 1,
    this.maxLines = 1,
    this.hintText,
    this.isVoiceListening = false,
    this.enableHalfHourSelect = false,
    this.onVoiceTap,
    this.onChanged,
  });

  static final List<String> halfHourSlots24 = List<String>.generate(
    48,
    (idx) {
      final hh = (idx ~/ 2).toString().padLeft(2, '0');
      final mm = (idx.isEven ? 0 : 30).toString().padLeft(2, '0');
      return '$hh:$mm';
    },
  );

  final TextEditingController controller;
  final String label;
  final bool readOnly;
  final Key? fieldKey;
  final Key? voiceButtonKey;
  final bool numeric;
  final bool decimal;
  final int minLines;
  final int maxLines;
  final String? hintText;
  final bool isVoiceListening;
  final bool enableHalfHourSelect;
  final VoidCallback? onVoiceTap;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final keyboard = numeric
        ? TextInputType.numberWithOptions(decimal: decimal)
        : (maxLines > 1 ? TextInputType.multiline : TextInputType.text);

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: maxLines > 1 ? 68 : 52),
      child: TextField(
        key: fieldKey,
        controller: controller,
        readOnly: readOnly,
        minLines: minLines,
        maxLines: maxLines,
        keyboardType: keyboard,
        inputFormatters: (!readOnly && numeric)
            ? [NoriThousandsNumberFormatter(allowDecimal: decimal)]
            : null,
        onChanged: onChanged,
        style: const TextStyle(
          fontSize: 14.8,
          fontWeight: FontWeight.w800,
          color: NoriColors.text,
          height: 1.28,
        ),
        decoration: InputDecoration(
          labelText: label,
          hintText: hintText,
          labelStyle: TextStyle(
            fontSize: 12.6,
            fontWeight: FontWeight.w700,
            color: isVoiceListening
                ? const Color(0xFFDC2626)
                : NoriColors.textSub,
          ),
          hintStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: Color(0xFF94A3B8),
          ),
          isDense: false,
          filled: true,
          fillColor: isVoiceListening
              ? const Color(0xFFFEF2F2)
              : (readOnly ? const Color(0xFFF8FAFC) : Colors.white),
          contentPadding: EdgeInsets.fromLTRB(
            13,
            15,
            (!readOnly && (onVoiceTap != null || enableHalfHourSelect)) ? 4 : 13,
            15,
          ),
          suffixIcon: (!readOnly && (onVoiceTap != null || enableHalfHourSelect))
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (enableHalfHourSelect)
                      PopupMenuButton<String>(
                        tooltip: 'Chọn giờ nhanh (30p)',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          maxHeight: 300,
                          minWidth: 112,
                        ),
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: NoriColors.tealDark,
                        ),
                        onSelected: (picked) {
                          controller.text = picked;
                          onChanged?.call(picked);
                        },
                        itemBuilder: (_) => [
                          for (final slot in halfHourSlots24)
                            PopupMenuItem<String>(
                              value: slot,
                              height: 36,
                              child: Text(
                                slot,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: controller.text.trim() == slot
                                      ? FontWeight.w900
                                      : FontWeight.w600,
                                  color: controller.text.trim() == slot
                                      ? NoriColors.tealDark
                                      : NoriColors.text,
                                ),
                              ),
                            ),
                        ],
                      ),
                    if (onVoiceTap != null)
                      IconButton(
                        key: voiceButtonKey,
                        onPressed: onVoiceTap,
                        tooltip: 'Nhập bằng giọng nói',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 34,
                        ),
                        icon: Icon(
                          isVoiceListening
                              ? Icons.graphic_eq_rounded
                              : Icons.mic_none_rounded,
                          size: 18,
                          color: isVoiceListening
                              ? const Color(0xFFDC2626)
                              : NoriColors.teal,
                        ),
                      ),
                  ],
                )
              : null,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: isVoiceListening
                  ? const Color(0xFFEF4444)
                  : const Color(0xFFCBD5E1),
              width: isVoiceListening ? 1.8 : 1.2,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: isVoiceListening
                  ? const Color(0xFFDC2626)
                  : NoriColors.teal,
              width: 1.8,
            ),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }
}

class DailyReportFuelAndChecklistSection extends StatelessWidget {
  const DailyReportFuelAndChecklistSection({
    super.key,
    required this.store,
    required this.isReadOnly,
    required this.selectedFuelType,
    required this.onSelectFuelType,
    required this.refuelOdoCtrl,
    required this.fuelLitersCtrl,
    required this.refuelStationCtrl,
    required this.passengerSignCtrl,
    required this.noteCtrl,
    required this.checklistItems,
    required this.checklistValues,
    required this.passedChecklistCount,
    required this.onToggleChecklistKey,
    required this.onCheckAll16,
    required this.activeVoiceSlot,
    required this.onVoiceForField,
  });

  final DriverStore store;
  final bool isReadOnly;
  final String selectedFuelType;
  final ValueChanged<String> onSelectFuelType;
  final TextEditingController refuelOdoCtrl;
  final TextEditingController fuelLitersCtrl;
  final TextEditingController refuelStationCtrl;
  final TextEditingController passengerSignCtrl;
  final TextEditingController noteCtrl;
  final List<({String key, String vi, String ja, String en})> checklistItems;
  final Map<String, bool> checklistValues;
  final int passedChecklistCount;
  final ValueChanged<String> onToggleChecklistKey;
  final VoidCallback onCheckAll16;
  final String activeVoiceSlot;
  final void Function({
    required String slotId,
    required String fieldLabel,
    required TextEditingController ctrl,
    required DailyReportVoiceFieldKind kind,
  }) onVoiceForField;

  String _itemLabel(({String key, String vi, String ja, String en}) item) {
    return switch (store.lang) {
      AppLang.ja => item.ja,
      AppLang.en => item.en,
      AppLang.vi => item.vi,
    };
  }

  @override
  Widget build(BuildContext context) {
    final litersLabel = selectedFuelType == 'DIESEL'
        ? store.bi('Số lít Dầu DO', '軽油給油量(L)', 'Diesel (L)')
        : store.bi('Số lít Xăng', 'ガソリン量(L)', 'Gasoline (L)');
    final stationLabel =
        store.bi('Cây xăng / Nơi mua nhiên liệu', '給油所名', 'Fuel Station');
    final refuelOdoLabel =
        store.bi('KM lúc đổ NL', '給油時ODO', 'Refuel ODO');
    final paxLabel = store.bi(
      'Chữ ký / Tên khách xác nhận',
      '乗客確認サイン・氏名',
      'Passenger Confirmation Name',
    );
    final noteLabel = store.bi('Ghi chú thêm', '備考', 'Additional Notes');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Section 2: Fuel Refueling Log (Larger 44px Toggle + 2-Row Spacious Inputs)
        Text(
          store.bi(
            '⛽ 2. Nhật ký Đổ Nhiên liệu (Phân biệt Xăng / Dầu)',
            '⛽ 2. 本日の給油記録（ガソリン / 軽油）',
            '⛽ 2. Fuel Refueling Log (Gasoline / Diesel)',
          ),
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: NoriColors.text,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('btn_drv_fuel_gasoline'),
                onTap: isReadOnly ? null : () => onSelectFuelType('GASOLINE'),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selectedFuelType == 'GASOLINE'
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selectedFuelType == 'GASOLINE'
                          ? NoriColors.teal
                          : NoriColors.border,
                      width: selectedFuelType == 'GASOLINE' ? 1.8 : 1.1,
                    ),
                  ),
                  child: Text(
                    store.bi(
                      '${selectedFuelType == 'GASOLINE' ? '✓ ' : ''}⛽ Đổ Xăng (RON 95)',
                      '${selectedFuelType == 'GASOLINE' ? '✓ ' : ''}⛽ ガソリン',
                      '${selectedFuelType == 'GASOLINE' ? '✓ ' : ''}⛽ Gasoline',
                    ),
                    style: TextStyle(
                      fontSize: 12.6,
                      fontWeight: FontWeight.w800,
                      color: selectedFuelType == 'GASOLINE'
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
                onTap: isReadOnly ? null : () => onSelectFuelType('DIESEL'),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selectedFuelType == 'DIESEL'
                        ? const Color(0xFFFFFBEB)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selectedFuelType == 'DIESEL'
                          ? const Color(0xFFD97706)
                          : NoriColors.border,
                      width: selectedFuelType == 'DIESEL' ? 1.8 : 1.1,
                    ),
                  ),
                  child: Text(
                    store.bi(
                      '${selectedFuelType == 'DIESEL' ? '✓ ' : ''}🛢️ Đổ Dầu DO (Diesel)',
                      '${selectedFuelType == 'DIESEL' ? '✓ ' : ''}🛢️ 軽油 (ディーゼル)',
                      '${selectedFuelType == 'DIESEL' ? '✓ ' : ''}🛢️ Diesel (DO)',
                    ),
                    style: TextStyle(
                      fontSize: 12.6,
                      fontWeight: FontWeight.w800,
                      color: selectedFuelType == 'DIESEL'
                          ? const Color(0xFF92400E)
                          : NoriColors.textSub,
                    ),
                  ),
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
                fieldKey: const ValueKey('inp_drv_refuel_odo'),
                voiceButtonKey: const ValueKey('btn_voice_refuel_odo'),
                controller: refuelOdoCtrl,
                label: refuelOdoLabel,
                readOnly: isReadOnly,
                numeric: true,
                isVoiceListening: activeVoiceSlot == 'refuel_odo',
                onVoiceTap: () => onVoiceForField(
                  slotId: 'refuel_odo',
                  fieldLabel: refuelOdoLabel,
                  ctrl: refuelOdoCtrl,
                  kind: DailyReportVoiceFieldKind.odometerKm,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: NoriSpaciousReportField(
                fieldKey: const ValueKey('inp_drv_fuel_liters'),
                voiceButtonKey: const ValueKey('btn_voice_fuel_liters'),
                controller: fuelLitersCtrl,
                label: litersLabel,
                readOnly: isReadOnly,
                numeric: true,
                decimal: true,
                isVoiceListening: activeVoiceSlot == 'fuel_liters',
                onVoiceTap: () => onVoiceForField(
                  slotId: 'fuel_liters',
                  fieldLabel: litersLabel,
                  ctrl: fuelLitersCtrl,
                  kind: DailyReportVoiceFieldKind.litersDecimal,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        NoriSpaciousReportField(
          fieldKey: const ValueKey('inp_drv_refuel_station'),
          voiceButtonKey: const ValueKey('btn_voice_refuel_station'),
          controller: refuelStationCtrl,
          label: stationLabel,
          hintText: 'VD: Petrolimex Trần Hưng Đạo',
          readOnly: isReadOnly,
          isVoiceListening: activeVoiceSlot == 'refuel_station',
          onVoiceTap: () => onVoiceForField(
            slotId: 'refuel_station',
            fieldLabel: stationLabel,
            ctrl: refuelStationCtrl,
            kind: DailyReportVoiceFieldKind.place,
          ),
        ),

        const SizedBox(height: 14),

        // Section 3: 16-Item Daily Vehicle Inspection Checklist
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                store.bi(
                  '🔧 3. Kiểm tra xe hàng ngày ($passedChecklistCount/16 đạt)',
                  '🔧 3. 日常車両点検（$passedChecklistCount/16 合格）',
                  '🔧 3. Daily Vehicle Check ($passedChecklistCount/16 OK)',
                ),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: NoriColors.text,
                ),
              ),
            ),
            if (!isReadOnly)
              TextButton(
                onPressed: onCheckAll16,
                child: Text(
                  store.bi('Chọn đủ 16/16', '全て合格', 'Check All 16'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: NoriColors.border),
          ),
          child: LayoutBuilder(
            builder: (ctx, constraints) {
              final colW = ((constraints.maxWidth - 8) / 2).clamp(138.0, 420.0);
              return Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final item in checklistItems)
                    SizedBox(
                      width: colW,
                      child: InkWell(
                        onTap: isReadOnly
                            ? null
                            : () => onToggleChecklistKey(item.key),
                        borderRadius: BorderRadius.circular(7),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 5,
                            horizontal: 4,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                (checklistValues[item.key] ?? true)
                                    ? Icons.check_box_rounded
                                    : Icons.warning_amber_rounded,
                                size: 19,
                                color: (checklistValues[item.key] ?? true)
                                    ? NoriColors.teal
                                    : NoriColors.warning,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _itemLabel(item),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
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
              );
            },
          ),
        ),

        const SizedBox(height: 12),

        // Section 4: Full-Width Passenger Confirmation & Multi-Line Notes
        NoriSpaciousReportField(
          fieldKey: const ValueKey('inp_drv_passenger_sign'),
          voiceButtonKey: const ValueKey('btn_voice_passenger_sign'),
          controller: passengerSignCtrl,
          label: paxLabel,
          readOnly: isReadOnly,
          isVoiceListening: activeVoiceSlot == 'passenger_sign',
          onVoiceTap: () => onVoiceForField(
            slotId: 'passenger_sign',
            fieldLabel: paxLabel,
            ctrl: passengerSignCtrl,
            kind: DailyReportVoiceFieldKind.freeText,
          ),
        ),
        const SizedBox(height: 9),
        NoriSpaciousReportField(
          fieldKey: const ValueKey('inp_drv_report_note'),
          voiceButtonKey: const ValueKey('btn_voice_report_note'),
          controller: noteCtrl,
          label: noteLabel,
          readOnly: isReadOnly,
          minLines: 2,
          maxLines: 3,
          isVoiceListening: activeVoiceSlot == 'report_note',
          onVoiceTap: () => onVoiceForField(
            slotId: 'report_note',
            fieldLabel: noteLabel,
            ctrl: noteCtrl,
            kind: DailyReportVoiceFieldKind.freeText,
          ),
        ),
      ],
    );
  }
}
