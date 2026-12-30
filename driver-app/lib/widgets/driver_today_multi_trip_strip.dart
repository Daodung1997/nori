import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/theme/nori_driver_theme.dart';
import '../models/nori_models.dart';
import '../state/driver_store.dart';

/// Top quick-switcher strip for a driver's multiple trips on the same day:
/// - 2..3 trips: fits all tiles cleanly side-by-side in 1 row (zero clipping).
/// - 4+ trips (> 3): switches to a smooth horizontal scroll strip with a visible
///   thin scrollbar, ‹ / › arrow buttons, mouse-wheel/drag support, and auto-scroll
///   to keep the selected trip in view.
class DriverTodayMultiTripStrip extends StatefulWidget {
  const DriverTodayMultiTripStrip({
    super.key,
    required this.store,
    required this.todayTrips,
    required this.activeBookingId,
  });

  final DriverStore store;
  final List<Booking> todayTrips;
  final String activeBookingId;

  @override
  State<DriverTodayMultiTripStrip> createState() =>
      _DriverTodayMultiTripStripState();
}

class _DriverTodayMultiTripStripState extends State<DriverTodayMultiTripStrip> {
  final ScrollController _scrollCtrl = ScrollController();
  double _lastItemStride = 120.0;

  List<Booking> get _orderedTrips {
    final copy = List<Booking>.from(widget.todayTrips)
      ..sort((a, b) => a.start.compareTo(b.start));
    return copy;
  }

  bool get _useHorizontalScroll => widget.todayTrips.length > 3;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureSelectedVisible(animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant DriverTodayMultiTripStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeBookingId != widget.activeBookingId ||
        oldWidget.todayTrips.length != widget.todayTrips.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _ensureSelectedVisible(animate: true);
      });
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _ensureSelectedVisible({required bool animate}) {
    if (!_useHorizontalScroll || !_scrollCtrl.hasClients) return;
    final ordered = _orderedTrips;
    final idx = ordered.indexWhere((t) => t.id == widget.activeBookingId);
    if (idx < 0) return;

    final pos = _scrollCtrl.position;
    final itemLeft = idx * _lastItemStride;
    final itemRight = itemLeft + _lastItemStride;
    final viewLeft = pos.pixels;
    final viewRight = viewLeft + pos.viewportDimension;

    double? target;
    if (itemLeft < viewLeft) {
      target = (itemLeft - 8).clamp(0.0, pos.maxScrollExtent);
    } else if (itemRight > viewRight) {
      target = (itemRight - pos.viewportDimension + 12)
          .clamp(0.0, pos.maxScrollExtent);
    }
    if (target == null) return;

    if (animate) {
      _scrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollCtrl.jumpTo(target);
    }
  }

  void _scrollByStep(int direction) {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final next = (pos.pixels + direction * (_lastItemStride * 1.6))
        .clamp(0.0, pos.maxScrollExtent);
    _scrollCtrl.animateTo(
      next,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildTripTile({
    required Booking item,
    required int index,
    required double width,
  }) {
    final store = widget.store;
    final isSelected = item.id == widget.activeBookingId;
    final isDone = item.tripStep == TripStep.done;
    final isOnboard = item.tripStep == TripStep.onboard;
    final isPickup = item.tripStep == TripStep.pickup;
    final statusTag = item.hasRecordedOdoPair
        ? '${item.recordedOdoDeltaKm}km'
        : isDone
            ? '${item.effectiveKm.toStringAsFixed(0)}km'
            : isOnboard
                ? store.bi('Khách trên xe', '乗車中', 'On Board')
                : isPickup
                    ? store.bi('Đang đi đón', '迎車中', 'En Route')
                    : store.bi('Chưa đón', '未迎車', 'Not Picked');

    return SizedBox(
      width: width,
      child: InkWell(
        key: ValueKey('pill_drv_trip_${item.id}'),
        onTap: () => store.selectBooking(item.id),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? NoriColors.teal
                : isDone
                    ? const Color(0xFFF0FDF4)
                    : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected
                  ? NoriColors.tealDark
                  : isDone
                      ? NoriColors.tealBorder
                      : NoriColors.border,
              width: isSelected ? 1.4 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    '${isDone ? '✓' : '●'} #${index + 1}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: isSelected
                          ? Colors.white
                          : isDone
                              ? NoriColors.tealDark
                              : NoriColors.primary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      statusTag,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.3,
                        fontWeight: FontWeight.w800,
                        color: isSelected
                            ? const Color(0xFFE2E8F0)
                            : isDone
                                ? NoriColors.tealDark
                                : NoriColors.textSub,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2.5),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${item.start} – ${item.end}',
                  style: TextStyle(
                    fontSize: 11.6,
                    fontWeight: FontWeight.w800,
                    color: isSelected ? Colors.white : NoriColors.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScrollArrowButton({
    required Key key,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: NoriColors.tealBorder),
        ),
        child: Icon(icon, size: 15, color: NoriColors.tealDark),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final orderedTrips = _orderedTrips;
    final isScrollable = orderedTrips.length > 3;
    final doneCnt =
        orderedTrips.where((t) => t.tripStep == TripStep.done).length;
    final sumDoneKm = orderedTrips.fold<double>(
      0,
      (acc, t) =>
          acc +
          (t.hasRecordedOdoPair
              ? t.recordedOdoDeltaKm.toDouble()
              : (t.tripStep == TripStep.done ? t.effectiveKm : 0)),
    );

    return Container(
      key: const ValueKey('strip_drv_today_multi_trips'),
      margin: const EdgeInsets.only(bottom: 9),
      padding: EdgeInsets.fromLTRB(10, 8.5, 10, isScrollable ? 6 : 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: NoriColors.tealBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isScrollable
                      ? store.bi(
                          '🗂️ Hôm nay (${orderedTrips.length} chuyến — vuốt ngang chọn):',
                          '🗂️ 本日（${orderedTrips.length}便 — 横スクロールで切替）:',
                          "🗂️ Today (${orderedTrips.length} trips — swipe horizontally):",
                        )
                      : store.bi(
                          '🗂️ Chuyến chạy hôm nay (${orderedTrips.length} chuyến — chạm chọn):',
                          '🗂️ 本日の運行便（${orderedTrips.length}便 — タップで切替）:',
                          "🗂️ Today's Trips (${orderedTrips.length} — tap to switch):",
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.3,
                    fontWeight: FontWeight.w800,
                    color: NoriColors.tealDark,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: NoriColors.tealLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '✓ $doneCnt/${orderedTrips.length}${sumDoneKm > 0 ? ' · ${sumDoneKm.toStringAsFixed(0)}km' : ''}',
                  style: const TextStyle(
                    fontSize: 10.4,
                    fontWeight: FontWeight.w800,
                    color: NoriColors.tealDark,
                  ),
                ),
              ),
              if (isScrollable) ...[
                const SizedBox(width: 5),
                _buildScrollArrowButton(
                  key: const ValueKey('btn_drv_trips_scroll_prev'),
                  icon: Icons.chevron_left_rounded,
                  onTap: () => _scrollByStep(-1),
                ),
                const SizedBox(width: 3),
                _buildScrollArrowButton(
                  key: const ValueKey('btn_drv_trips_scroll_next'),
                  icon: Icons.chevron_right_rounded,
                  onTap: () => _scrollByStep(1),
                ),
              ],
            ],
          ),
          const SizedBox(height: 7),
          LayoutBuilder(
            builder: (ctx, constraints) {
              final maxW = constraints.maxWidth;
              const gap = 6.0;

              // Case 1: 2 or 3 trips -> fit all tiles 100% cleanly on 1 single row
              if (!isScrollable) {
                final cols = orderedTrips.length.clamp(2, 3);
                final itemW =
                    ((maxW - gap * (cols - 1)) / cols).clamp(86.0, maxW);
                return Row(
                  children: [
                    for (var i = 0; i < orderedTrips.length; i++) ...[
                      if (i > 0) const SizedBox(width: gap),
                      _buildTripTile(
                        item: orderedTrips[i],
                        index: i,
                        width: itemW,
                      ),
                    ],
                  ],
                );
              }

              // Case 2: > 3 trips (4, 5, 6+ trips) -> horizontal scroll with 3.22 visible slots + scrollbar
              final itemW = ((maxW - gap * 2) / 3.22).clamp(104.0, 148.0);
              _lastItemStride = itemW + gap;

              return Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent && _scrollCtrl.hasClients) {
                    final delta = event.scrollDelta.dx.abs() >
                            event.scrollDelta.dy.abs()
                        ? event.scrollDelta.dx
                        : event.scrollDelta.dy;
                    final next = (_scrollCtrl.offset + delta).clamp(
                      0.0,
                      _scrollCtrl.position.maxScrollExtent,
                    );
                    _scrollCtrl.jumpTo(next);
                  }
                },
                child: RawScrollbar(
                  controller: _scrollCtrl,
                  thumbVisibility: true,
                  thickness: 3.2,
                  radius: const Radius.circular(4),
                  thumbColor: const Color(0x7A0D9488),
                  padding: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6.5),
                    child: SingleChildScrollView(
                      key: const ValueKey('scroll_drv_today_multi_trips'),
                      controller: _scrollCtrl,
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      child: Row(
                        children: [
                          for (var i = 0; i < orderedTrips.length; i++) ...[
                            if (i > 0) const SizedBox(width: gap),
                            _buildTripTile(
                              item: orderedTrips[i],
                              index: i,
                              width: itemW,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
