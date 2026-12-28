import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../models/nori_models.dart';

/// Displays Scheduled Pickup/Drop-off Time alongside Recorded Actual Pickup/Drop-off Time & ODO
/// on Driver App (Active Trip Card & Today/History List).
/// Overtime calculation is deferred to contract-level settlement in Web Admin.
class DriverTripTimeOvertimeStrip extends StatelessWidget {
  const DriverTripTimeOvertimeStrip({
    super.key,
    required this.lang,
    required this.booking,
    this.compact = false,
  });

  final AppLang lang;
  final Booking booking;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final hasPickup = booking.hasActualPickup;
    final hasDropoff = booking.hasActualDropoff;
    final hasRecordedData =
        hasPickup || hasDropoff || booking.odoStartKm > 0 || booking.odoEndKm > 0;

    if (compact && !hasRecordedData) {
      return const SizedBox.shrink();
    }

    final isDone = booking.tripStep == TripStep.done;
    final isInProgress =
        booking.tripStep == TripStep.onboard || booking.tripStep == TripStep.pickup;

    final pickupText = hasPickup
        ? Booking.shortHhMm(booking.actualPickupTime)
        : (isDone ? Booking.shortHhMm(booking.start) : '—');
    final dropoffText = hasDropoff
        ? Booking.shortHhMm(booking.actualDropoffTime)
        : (isInProgress
            ? NoriI18n.tr(lang, 'Đang phục vụ...', '運行中...', 'In progress...')
            : '—');

    final odoPart = booking.odoStartKm > 0 &&
            booking.odoEndKm >= booking.odoStartKm &&
            booking.odoEndKm > 0
        ? ' · ODO ${booking.odoStartKm}→${booking.odoEndKm} (${booking.effectiveKm.toStringAsFixed(0)} km)'
        : (booking.odoStartKm > 0 ? ' · ODO ${booking.odoStartKm}' : '');

    return Container(
      key: ValueKey('box_drv_trip_time_ot_${booking.id}'),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 9.5,
        vertical: compact ? 5.5 : 7,
      ),
      decoration: BoxDecoration(
        color: hasRecordedData
            ? const Color(0xFFF0FDF4)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasRecordedData ? NoriColors.tealBorder : NoriColors.border,
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '🕒 ${NoriI18n.tr(lang, 'Dự kiến:', '予定:', 'Sched:')} ${booking.start}–${booking.end}',
            style: const TextStyle(
              fontSize: 11.3,
              fontWeight: FontWeight.w700,
              color: NoriColors.textSecondary,
            ),
          ),
          Text(
            hasRecordedData
                ? '🟢 ${NoriI18n.tr(lang, 'Thực tế:', '実績:', 'Actual:')} $pickupText → $dropoffText$odoPart'
                : '⏳ ${NoriI18n.tr(lang, 'Thực tế: Ghi khi đón & trả khách', '実績: 乗降確認時に記録', 'Actual: Recorded on pickup & drop-off')}',
            style: TextStyle(
              fontSize: 11.3,
              fontWeight: FontWeight.w800,
              color: hasRecordedData ? NoriColors.tealDark : NoriColors.textSub,
            ),
          ),
        ],
      ),
    );
  }
}
