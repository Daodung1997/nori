part of 'scr_drv_004_home.dart';

class _PassengerServiceNotesBox extends StatefulWidget {
  const _PassengerServiceNotesBox({
    super.key,
    required this.bookingId,
    required this.title,
    required this.notesText,
    required this.emptyText,
    required this.showMoreLabel,
    required this.showLessLabel,
  });

  final String bookingId;
  final String title;
  final String notesText;
  final String emptyText;
  final String showMoreLabel;
  final String showLessLabel;

  @override
  State<_PassengerServiceNotesBox> createState() =>
      _PassengerServiceNotesBoxState();
}

class _PassengerServiceNotesBoxState extends State<_PassengerServiceNotesBox> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _PassengerServiceNotesBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingId != widget.bookingId) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasNotes = widget.notesText.trim().isNotEmpty;
    final displayNotes = hasNotes ? widget.notesText.trim() : widget.emptyText;
    const bodyStyle = TextStyle(
      fontSize: 12.0,
      height: 1.35,
      color: NoriColors.warningText,
      fontWeight: FontWeight.w500,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
      decoration: BoxDecoration(
        color: NoriColors.amberNoteBg,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: const Color(0xFFFCD34D),
          width: 1.2,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          var isOverflowing = false;
          if (hasNotes) {
            final maxW =
                constraints.maxWidth.isFinite && constraints.maxWidth > 0
                    ? constraints.maxWidth
                    : 300.0;
            final painter = TextPainter(
              text: TextSpan(text: displayNotes, style: bodyStyle),
              maxLines: 3,
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout(maxWidth: maxW);
            isOverflowing = painter.didExceedMaxLines;
            painter.dispose();
          }

          return AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('📌 ', style: TextStyle(fontSize: 11.5)),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: const TextStyle(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w800,
                          color: NoriColors.warningDark,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2.5),
                Text(
                  key: const ValueKey('txt_drv_customer_notes_body'),
                  displayNotes,
                  maxLines: (!hasNotes || _expanded) ? null : 3,
                  overflow: (!hasNotes || _expanded)
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  style: hasNotes
                      ? bodyStyle
                      : bodyStyle.copyWith(
                          fontSize: 11.8,
                          color: NoriColors.warningDark.withValues(alpha: 0.8),
                        ),
                ),
                if (isOverflowing)
                  Align(
                    alignment: Alignment.centerRight,
                    child: InkWell(
                      key: const ValueKey('btn_drv_notes_toggle'),
                      onTap: () => setState(() => _expanded = !_expanded),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: 3.5,
                          left: 6,
                          right: 2,
                          bottom: 1,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _expanded
                                  ? widget.showLessLabel
                                  : widget.showMoreLabel,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: NoriColors.warningDark,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              _expanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              size: 15,
                              color: NoriColors.warningDark,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _VehicleLiveStatusBanner extends StatelessWidget {
  const _VehicleLiveStatusBanner({
    super.key,
    required this.store,
    required this.booking,
  });

  final DriverStore store;
  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final step = booking.tripStep;

    final (
      Color bgColor,
      Color accentColor,
      String titleText,
      String detailText,
    ) = switch (step) {
      TripStep.waiting => (
          const Color(0xFFF8FAFC),
          const Color(0xFF475569),
          store.bi(
            '⏳ Trạng thái chuyến: Chưa đón',
            '⏳ 運行ステータス: 未迎車',
            '⏳ Trip Status: Not Picked Up',
          ),
          store.bi(
            'Giờ đón dự kiến ${booking.start} · Khi xe bắt đầu xuất phát đi đón khách mới bấm «1. Đang đi đón» bên dưới.',
            '予定時刻 ${booking.start} · 迎車へ出発する時点で下の「1. 迎車中」を押してください。',
            'Scheduled pickup ${booking.start} · Tap "1. En Route" below only when departing to pick up.',
          ),
        ),
      TripStep.pickup => (
          const Color(0xFFF0F9FF),
          const Color(0xFF0369A1),
          store.bi(
            '🚗 Trạng thái chuyến: Đang đi đón',
            '🚗 運行ステータス: 迎車中',
            '🚗 Trip Status: En Route to Pickup',
          ),
          store.bi(
            'Đang di chuyển tới ${booking.pickupStopGuess} (đón ${booking.start}) · Khi khách lên xe bấm «2. Khách trên xe» để nhập ODO đầu.',
            '${booking.pickupStopGuess} へ移動中（予定 ${booking.start}）· 乗車時に「2. 乗車中」で開始ODOを入力してください。',
            'Heading to ${booking.pickupStopGuess} (${booking.start}) · Tap "2. On Board" when passenger boards.',
          ),
        ),
      TripStep.onboard => (
          const Color(0xFFF0FDFA),
          NoriColors.tealDark,
          store.bi(
            '🧑‍💼 Trạng thái chuyến: Khách trên xe',
            '🧑‍💼 運行ステータス: 乗車中',
            '🧑‍💼 Trip Status: Passenger On Board',
          ),
          store.bi(
            'Đã đón lúc ${booking.actualPickupTime.isNotEmpty ? Booking.shortHhMm(booking.actualPickupTime) : booking.start}${booking.odoStartKm > 0 ? ' · ODO đầu ${booking.odoStartKm} km' : ''} · Khi trả khách bấm «3. Hoàn thành».',
            '${booking.actualPickupTime.isNotEmpty ? Booking.shortHhMm(booking.actualPickupTime) : booking.start} 乗車済${booking.odoStartKm > 0 ? ' · 開始ODO ${booking.odoStartKm} km' : ''} · 降車時に「3. 運行完了」を押してください。',
            'Picked up at ${booking.actualPickupTime.isNotEmpty ? Booking.shortHhMm(booking.actualPickupTime) : booking.start}${booking.odoStartKm > 0 ? ' · Start ODO ${booking.odoStartKm} km' : ''} · Tap "3. Completed" at drop-off.',
          ),
        ),
      TripStep.done => (
          const Color(0xFFECFDF5),
          NoriColors.tealDark,
          store.bi(
            '✅ Trạng thái chuyến: Hoàn thành',
            '✅ 運行ステータス: 完了',
            '✅ Trip Status: Completed',
          ),
          store.bi(
            'Đã trả khách lúc ${booking.actualDropoffTime.isNotEmpty ? Booking.shortHhMm(booking.actualDropoffTime) : booking.end} · Quãng đường ${booking.effectiveKm.toStringAsFixed(0)} km.',
            '${booking.actualDropoffTime.isNotEmpty ? Booking.shortHhMm(booking.actualDropoffTime) : booking.end} 降車完了 · 走行距離 ${booking.effectiveKm.toStringAsFixed(0)} km。',
            'Dropped off at ${booking.actualDropoffTime.isNotEmpty ? Booking.shortHhMm(booking.actualDropoffTime) : booking.end} · Distance ${booking.effectiveKm.toStringAsFixed(0)} km.',
          ),
        ),
    };

    final canRevertToWaiting =
        step == TripStep.pickup && booking.odoStartKm <= 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(11, 8, 11, 7.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  titleText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.0,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                  ),
                ),
              ),
              if (canRevertToWaiting) ...[
                const SizedBox(width: 6),
                InkWell(
                  key: const ValueKey('btn_drv_pause_to_waiting'),
                  onTap: () => store.pausePickupToStandby(booking.id),
                  borderRadius: BorderRadius.circular(7),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: const Color(0xFFCBD5E1),
                        width: 1.0,
                      ),
                    ),
                    child: Text(
                      store.bi(
                        '↩ Về Chưa đón',
                        '↩ 未迎車へ戻す',
                        '↩ Back to Pending',
                      ),
                      style: const TextStyle(
                        fontSize: 10.7,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 3),
          Text(
            detailText,
            style: const TextStyle(
              fontSize: 11.1,
              height: 1.35,
              fontWeight: FontWeight.w500,
              color: NoriColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _TripProgressStepButton extends StatelessWidget {
  const _TripProgressStepButton({
    required this.step,
    required this.currentStep,
    required this.label,
    required this.onTap,
  });

  final TripStep step;
  final TripStep currentStep;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isCurrent = step.order == currentStep.order;
    final isPassed = step.order < currentStep.order;
    final isNext = step.order == currentStep.order + 1;

    final fgColor = isCurrent
        ? NoriColors.tealDark
        : (isNext
            ? NoriColors.primary
            : (isPassed ? NoriColors.successDark : NoriColors.textSub));

    final opacity = (isCurrent || isNext) ? 1.0 : (isPassed ? 0.75 : 0.42);

    return Expanded(
      child: InkWell(
        key: ValueKey('btn_step_${step.code}'),
        onTap: isNext ? onTap : null,
        child: Opacity(
          opacity: opacity,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            decoration: BoxDecoration(
              color: isNext ? const Color(0xFFF0F9FF) : Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: isCurrent
                      ? NoriColors.teal
                      : (isNext ? NoriColors.primary : Colors.transparent),
                  width: 2.5,
                ),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              isPassed ? '✓ $label' : label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: (isCurrent || isNext)
                    ? FontWeight.w800
                    : FontWeight.w600,
                color: fgColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
