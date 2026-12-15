class AppNotificationItem {
  const AppNotificationItem({
    required this.id,
    required this.kind,
    this.severity = 'INFO',
    this.bookingId = '',
    this.bookingNo = '',
    required this.titleVi,
    required this.titleJa,
    required this.titleEn,
    required this.bodyVi,
    required this.bodyJa,
    required this.bodyEn,
    this.isRead = false,
    this.readTimeVn,
    required this.createdAt,
  });

  final String id;
  final String kind; // NEW_TRIP | SUB_ASSIGNED | TRIP_UPDATED | DRIVER_APPROACHING | PASSENGER_ONBOARD | TRIP_COMPLETED | TRIP_CANCELLED
  final String severity; // INFO | SUCCESS | WARNING | ERROR
  final String bookingId;
  final String bookingNo;
  final String titleVi;
  final String titleJa;
  final String titleEn;
  final String bodyVi;
  final String bodyJa;
  final String bodyEn;
  final bool isRead;
  final String? readTimeVn;
  final String createdAt;

  AppNotificationItem copyWith({bool? isRead, String? readTimeVn}) {
    return AppNotificationItem(
      id: id,
      kind: kind,
      severity: severity,
      bookingId: bookingId,
      bookingNo: bookingNo,
      titleVi: titleVi,
      titleJa: titleJa,
      titleEn: titleEn,
      bodyVi: bodyVi,
      bodyJa: bodyJa,
      bodyEn: bodyEn,
      isRead: isRead ?? this.isRead,
      readTimeVn: readTimeVn ?? this.readTimeVn,
      createdAt: createdAt,
    );
  }

  factory AppNotificationItem.fromJson(Map<String, dynamic> json) {
    final tVi = (json['title_vi'] ?? json['titleVi'] ?? '').toString();
    final bVi = (json['body_vi'] ?? json['bodyVi'] ?? '').toString();
    final readVal = json['isRead'] ?? json['is_read'];
    final rawReadTime = (json['readTimeVn'] ?? json['read_time_vn'] ?? '').toString().trim();
    return AppNotificationItem(
      id: (json['id'] ?? '').toString(),
      kind: (json['kind'] ?? json['notif_kind'] ?? 'INFO')
          .toString()
          .toUpperCase(),
      severity: (json['severity'] ?? 'INFO').toString().toUpperCase(),
      bookingId: (json['bookingId'] ?? json['booking_id'] ?? '').toString(),
      bookingNo: (json['bookingNo'] ?? json['booking_no'] ?? '').toString(),
      titleVi: tVi,
      titleJa: (json['title_ja'] ?? json['titleJa'] ?? tVi).toString(),
      titleEn: (json['title_en'] ?? json['titleEn'] ?? tVi).toString(),
      bodyVi: bVi,
      bodyJa: (json['body_ja'] ?? json['bodyJa'] ?? bVi).toString(),
      bodyEn: (json['body_en'] ?? json['bodyEn'] ?? bVi).toString(),
      isRead: readVal == true || readVal == 1 || readVal == '1',
      readTimeVn: rawReadTime.isEmpty ? null : rawReadTime,
      createdAt: (json['createdAt'] ??
              json['created_at'] ??
              DateTime.now().toUtc().toIso8601String())
          .toString(),
    );
  }

  String get shortTimeLabel {
    if (createdAt.length >= 16 && createdAt.contains('T')) {
      final dt = DateTime.tryParse(createdAt);
      if (dt != null) {
        final vn = dt.toUtc().add(const Duration(hours: 7));
        final hh = vn.hour.toString().padLeft(2, '0');
        final mm = vn.minute.toString().padLeft(2, '0');
        final dd = vn.day.toString().padLeft(2, '0');
        final mo = vn.month.toString().padLeft(2, '0');
        return '$hh:$mm · $dd/$mo';
      }
      return createdAt.substring(11, 16);
    }
    return createdAt;
  }
}
