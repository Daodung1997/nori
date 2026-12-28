import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/booking.dart';

/// Displays Scheduled Pickup/Drop-off Time alongside Recorded Actual Pickup/Drop-off Time & ODO
/// on Customer App (Home card and Trip History).
/// Overtime calculation is deferred to contract-level settlement in Web Admin.
class TripTimeOvertimeStrip extends StatelessWidget {
  const TripTimeOvertimeStrip({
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
    if (booking.id == 'BK-STANDBY') return const SizedBox.shrink();

    final hasPickup = booking.hasActualPickup;
    final hasDropoff = booking.hasActualDropoff;
    final hasOdo = booking.odoStartKm > 0 || booking.odoEndKm > 0;
    final hasRecordedData = hasPickup || hasDropoff || hasOdo;

    if (compact && !hasRecordedData) {
      return const SizedBox.shrink();
    }

    final stepLow = booking.tripStep.trim().toLowerCase();
    final isDone =
        stepLow == 'done' || booking.status.trim().toLowerCase() == 'completed';
    final isInProgress = const {'pickup', 'picking', 'arrived', 'onboard'}
        .contains(stepLow);

    final pickupText = hasPickup
        ? Booking.shortHhMm(booking.actualPickupTime)
        : (isDone ? Booking.shortHhMm(booking.start) : '—');
    final dropoffText = hasDropoff
        ? Booking.shortHhMm(booking.actualDropoffTime)
        : (isInProgress
            ? bi(lang, 'Đang đi...', '運行中...', 'In transit...')
            : '—');

    final odoText = booking.odoStartKm > 0 &&
            booking.odoEndKm >= booking.odoStartKm &&
            booking.odoEndKm > 0
        ? ' · ODO ${booking.odoStartKm}→${booking.odoEndKm} (${booking.effectiveKm.toStringAsFixed(0)} km)'
        : (booking.odoStartKm > 0 ? ' · ODO ${booking.odoStartKm}' : '');

    return Container(
      key: Key('box_cus_trip_time_ot_${booking.id}'),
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
          color: hasRecordedData ? const Color(0xFFA7F3D0) : NoriTheme.border,
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '🕒 ${bi(lang, 'Dự kiến:', '予定:', 'Sched:')} ${booking.start}–${booking.end}',
            style: const TextStyle(
              fontSize: 11.3,
              fontWeight: FontWeight.w700,
              color: NoriTheme.textBody,
            ),
          ),
          Text(
            hasRecordedData
                ? '🟢 ${bi(lang, 'Thực tế:', '実績:', 'Actual:')} $pickupText → $dropoffText$odoText'
                : '⏳ ${bi(lang, 'Thực tế: Ghi tự động khi đón & trả', '実績: 乗降時に自動記録', 'Actual: Recorded at pickup & drop-off')}',
            style: TextStyle(
              fontSize: 11.3,
              fontWeight: FontWeight.w800,
              color: hasRecordedData
                  ? const Color(0xFF065F46)
                  : NoriTheme.textSub,
            ),
          ),
        ],
      ),
    );
  }
}
