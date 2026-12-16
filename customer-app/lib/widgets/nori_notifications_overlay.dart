import 'package:flutter/material.dart';

import '../core/theme/nori_theme.dart';
import '../models/app_notification_item.dart';
import '../state/customer_store.dart';

Color _notifAccentColor(AppNotificationItem item) {
  switch (item.kind) {
    case 'TRIP_CANCELLED':
      return NoriTheme.danger;
    case 'DRIVER_APPROACHING':
    case 'CORP_APPROVAL_REQ':
    case 'NEED_SUB':
      return NoriTheme.warning;
    case 'NEW_TRIP':
    case 'SUB_ASSIGNED':
    case 'PASSENGER_ONBOARD':
    case 'TRIP_COMPLETED':
    case 'CORP_APPROVED':
      return NoriTheme.success;
    default:
      switch (item.severity) {
        case 'ERROR':
          return NoriTheme.danger;
        case 'WARNING':
          return NoriTheme.warning;
        case 'SUCCESS':
          return NoriTheme.success;
        default:
          return NoriTheme.primary;
      }
  }
}

IconData _notifIcon(AppNotificationItem item) {
  switch (item.kind) {
    case 'TRIP_CANCELLED':
      return Icons.cancel_rounded;
    case 'DRIVER_APPROACHING':
      return Icons.near_me_rounded;
    case 'CORP_APPROVAL_REQ':
      return Icons.fact_check_rounded;
    case 'CORP_APPROVED':
      return Icons.verified_rounded;
    case 'NEED_SUB':
      return Icons.published_with_changes_rounded;
    case 'NEW_TRIP':
    case 'SUB_ASSIGNED':
      return Icons.directions_car_filled_rounded;
    case 'PASSENGER_ONBOARD':
      return Icons.airline_seat_recline_normal_rounded;
    case 'TRIP_COMPLETED':
      return Icons.task_alt_rounded;
    default:
      return Icons.notifications_active_rounded;
  }
}

String _notifTitle(CustomerStore store, AppNotificationItem item) {
  return store.tr(item.titleVi, item.titleJa, item.titleEn);
}

String _notifBody(CustomerStore store, AppNotificationItem item) {
  return store.tr(item.bodyVi, item.bodyJa, item.bodyEn);
}

class NoriHeaderNotifBell extends StatelessWidget {
  const NoriHeaderNotifBell({super.key});

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final unread = store.unreadNotificationsCount;
    return Material(
      color: Colors.white.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const Key('btn_cus_header_notifications'),
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          store.syncNotificationsFromRemote();
          showCustomerNotificationsSheet(context, store);
        },
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              const Icon(
                Icons.notifications_none_rounded,
                color: Colors.white,
                size: 18,
              ),
              if (unread > 0)
                Positioned(
                  right: -4,
                  top: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4.5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.2),
                    ),
                    child: Text(
                      unread > 9 ? '9+' : '$unread',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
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
}

class NoriLivePushBanner extends StatelessWidget {
  const NoriLivePushBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final banner = store.activePushBanner;
    if (banner == null || store.currentScreen.isAuth) {
      return const SizedBox.shrink();
    }
    final accent = _notifAccentColor(banner);
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
        child: Material(
          elevation: 10,
          shadowColor: const Color(0x550F172A),
          borderRadius: BorderRadius.circular(14),
          color: const Color(0xFF0F172A),
          child: InkWell(
            key: const Key('banner_cus_live_push'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => store.openNotificationBooking(banner),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent, width: 1.5),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(_notifIcon(banner), color: accent, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _notifTitle(store, banner),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _notifBody(store, banner),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 11.5,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: store.dismissPushBanner,
                    borderRadius: BorderRadius.circular(12),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void showCustomerNotificationsSheet(
  BuildContext context,
  CustomerStore store,
) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) {
      return AnimatedBuilder(
        animation: store,
        builder: (ctx, _) {
          final items = store.appNotifications;
          final unread = store.unreadNotificationsCount;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetCtx).size.height * 0.76,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.notifications_active_rounded,
                        color: NoriTheme.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          store.tr(
                            'Thông báo chuyến đi ($unread mới)',
                            '配車通知（未読 $unread 件）',
                            'Trip Notifications ($unread new)',
                          ),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: NoriTheme.text,
                          ),
                        ),
                      ),
                      if (unread > 0)
                        TextButton(
                          onPressed: store.markAllNotificationsRead,
                          child: Text(
                            store.tr(
                              'Đọc tất cả',
                              'すべて既読',
                              'Mark all read',
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      IconButton(
                        tooltip: store.tr(
                          'Bật/Tắt âm báo',
                          '通知音 オン/オフ',
                          'Toggle alert sound',
                        ),
                        icon: Icon(
                          store.soundEnabled
                              ? Icons.volume_up_rounded
                              : Icons.volume_off_rounded,
                          size: 19,
                          color: store.soundEnabled
                              ? NoriTheme.primary
                              : const Color(0xFF94A3B8),
                        ),
                        onPressed: store.toggleAlertSound,
                      ),
                      IconButton(
                        tooltip: store.tr('Làm mới', '更新', 'Refresh'),
                        icon: const Icon(Icons.sync_rounded, size: 19),
                        onPressed: () => store.refreshFromRemote(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 40,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.notifications_paused_rounded,
                          size: 40,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          store.tr(
                            'Chưa có thông báo mới. Khi Điều phối tạo chuyến mới, thay đổi xe, tài xế sắp đến đón hoặc hủy chuyến, thông báo sẽ hiển thị tức thì tại đây.',
                            '新しい通知はありません。新規配車・迎車接近・キャンセル時にリアルタイムで通知されます。',
                            'No notifications yet. New trips, approaching driver alerts, and cancellations will appear here in real time.',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final n = items[i];
                        final accent = _notifAccentColor(n);
                        return InkWell(
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            store.openNotificationBooking(n);
                          },
                          child: Container(
                            color: n.isRead
                                ? Colors.white
                                : const Color(0xFFF0F9FF),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    _notifIcon(n),
                                    color: accent,
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              _notifTitle(store, n),
                                              style: TextStyle(
                                                fontSize: 12.8,
                                                fontWeight: n.isRead
                                                    ? FontWeight.w600
                                                    : FontWeight.w800,
                                                color: NoriTheme.text,
                                              ),
                                            ),
                                          ),
                                          if (!n.isRead)
                                            Container(
                                              width: 8,
                                              height: 8,
                                              margin: const EdgeInsets.only(
                                                left: 6,
                                              ),
                                              decoration: BoxDecoration(
                                                color: accent,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        _notifBody(store, n),
                                        style: const TextStyle(
                                          fontSize: 11.8,
                                          color: Color(0xFF475569),
                                          height: 1.35,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Text(
                                            n.shortTimeLabel,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              color: Color(0xFF94A3B8),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Icon(
                                            n.isRead
                                                ? Icons.done_all_rounded
                                                : Icons.mark_email_unread_rounded,
                                            size: 13,
                                            color: n.isRead
                                                ? const Color(0xFF059669)
                                                : NoriTheme.primary,
                                          ),
                                          const SizedBox(width: 3),
                                          Flexible(
                                            child: Text(
                                              n.isRead
                                                  ? (n.readTimeVn != null &&
                                                          n.readTimeVn!
                                                              .isNotEmpty
                                                      ? store.tr(
                                                          'Đã đọc lúc ${n.readTimeVn}',
                                                          '${n.readTimeVn} 既読',
                                                          'Read at ${n.readTimeVn}',
                                                        )
                                                      : store.tr(
                                                          'Đã đọc',
                                                          '既読',
                                                          'Read',
                                                        ))
                                                  : store.tr(
                                                      'Chưa đọc',
                                                      '未読',
                                                      'Unread',
                                                    ),
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: n.isRead
                                                    ? const Color(0xFF059669)
                                                    : NoriTheme.primary,
                                              ),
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
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ),
          );
        },
      );
    },
  );
}
