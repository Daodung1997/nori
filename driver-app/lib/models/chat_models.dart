import '../core/i18n/nori_i18n.dart';

class ChatRoom {
  const ChatRoom({
    required this.id,
    required this.type,
    required this.bookingNo,
    required this.titleVi,
    required this.titleJa,
    required this.titleEn,
    this.subVi = '',
    this.subJa = '',
    this.subEn = '',
    this.bookingId = '',
    this.customerLabel = '',
    this.unreadDrv = 0,
  });

  final String id;
  final String type; // 'trip_group' | 'drv_admin' | 'cus_admin'
  final String bookingNo;
  final String titleVi;
  final String titleJa;
  final String titleEn;
  final String subVi;
  final String subJa;
  final String subEn;
  final String bookingId;
  final String customerLabel;
  final int unreadDrv;

  String title(AppLang lang) => NoriI18n.tr(lang, titleVi, titleJa, titleEn);
  String subtitle(AppLang lang) => NoriI18n.tr(lang, subVi, subJa, subEn);

  factory ChatRoom.fromJson(Map<String, dynamic> json) {
    return ChatRoom(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? 'trip_group',
      bookingNo: json['bookingNo'] as String? ?? '',
      titleVi: json['title_vi'] as String? ?? '',
      titleJa: json['title_ja'] as String? ?? '',
      titleEn: json['title_en'] as String? ?? '',
      subVi: json['sub_vi'] as String? ?? '',
      subJa: json['sub_ja'] as String? ?? '',
      subEn: json['sub_en'] as String? ?? '',
      bookingId: (json['bookingId'] ?? json['booking_id'] ?? '').toString(),
      customerLabel: (json['customerLabel'] ?? json['customer_label'] ?? '').toString(),
      unreadDrv: (json['unreadDrv'] as num?)?.toInt() ??
          (json['unread_count'] as num?)?.toInt() ??
          0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'bookingNo': bookingNo,
        'title_vi': titleVi,
        'title_ja': titleJa,
        'title_en': titleEn,
        'sub_vi': subVi,
        'sub_ja': subJa,
        'sub_en': subEn,
      };
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.roomId,
    required this.sender,
    required this.origLang,
    required this.time,
    required this.vi,
    required this.ja,
    required this.en,
    this.origText = '',
    this.createdAt = '',
    this.senderName = '',
    this.readByAdminTime,
    this.readByCusTime,
    this.readByDrvTime,
  });

  final String id;
  final String roomId;
  final String sender; // 'drv' | 'cus' | 'admin'
  final String origLang; // 'vi' | 'ja' | 'en'
  final String time;
  final String vi;
  final String ja;
  final String en;
  final String origText;
  final String createdAt;
  final String senderName;
  final String? readByAdminTime;
  final String? readByCusTime;
  final String? readByDrvTime;

  ChatMessage copyWith({
    String? origLang,
    String? vi,
    String? ja,
    String? en,
    String? readByAdminTime,
    String? readByCusTime,
    String? readByDrvTime,
  }) {
    return ChatMessage(
      id: id,
      roomId: roomId,
      sender: sender,
      origLang: origLang ?? this.origLang,
      time: time,
      vi: vi ?? this.vi,
      ja: ja ?? this.ja,
      en: en ?? this.en,
      origText: origText,
      createdAt: createdAt,
      senderName: senderName,
      readByAdminTime: readByAdminTime ?? this.readByAdminTime,
      readByCusTime: readByCusTime ?? this.readByCusTime,
      readByDrvTime: readByDrvTime ?? this.readByDrvTime,
    );
  }

  bool get isDriver => sender == 'drv';
  bool get isAdmin => sender == 'admin';
  bool get isCustomer => sender == 'cus';

  String get effectiveOrigLang =>
      NoriI18n.detectSourceLang(originalText, fallbackLang: origLang);

  String rawTextFor(AppLang lang) => switch (lang) {
        AppLang.vi => vi,
        AppLang.ja => ja,
        AppLang.en => en,
      };

  String textFor(AppLang lang) {
    final raw = rawTextFor(lang);
    final stripped = NoriI18n.stripPlaceholderPrefix(raw);
    return stripped.isNotEmpty
        ? stripped
        : NoriI18n.stripPlaceholderPrefix(originalText);
  }

  bool needsLiveTranslationFor(AppLang lang) {
    final src = effectiveOrigLang;
    if (src == lang.code) return false;
    final raw = rawTextFor(lang).trim();
    if (raw.isEmpty || NoriI18n.isPlaceholderTranslation(raw)) {
      return true;
    }
    return raw == originalText.trim();
  }

  String get originalText {
    if (origText.isNotEmpty) return origText;
    return switch (origLang) {
      'ja' => ja,
      'en' => en,
      _ => vi,
    };
  }

  int? get createdAtEpochMs {
    final s = createdAt.trim();
    if (s.isEmpty) return null;
    final normalized = s.length == 19 && s[10] == ' ' ? '${s.replaceFirst(' ', 'T')}Z' : s;
    return DateTime.tryParse(normalized)?.millisecondsSinceEpoch;
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    String? nonEmptyStr(dynamic v) {
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    return ChatMessage(
      id: (json['id'] ?? '').toString(),
      roomId: (json['roomId'] ?? json['room_id'] ?? '').toString(),
      sender: (json['sender'] ?? json['sender_role'] ?? 'drv')
          .toString()
          .toLowerCase(),
      senderName: (json['senderName'] ?? json['sender_name'] ?? '').toString(),
      origLang: (json['origLang'] ?? json['orig_lang'] ?? 'vi').toString(),
      origText: (json['origText'] ?? json['orig_text'] ?? '').toString(),
      createdAt: (json['createdAt'] ?? json['created_at'] ?? '').toString(),
      time: (json['time'] ?? '').toString(),
      vi: (json['vi'] ?? '').toString(),
      ja: (json['ja'] ?? '').toString(),
      en: (json['en'] ?? '').toString(),
      readByAdminTime: nonEmptyStr(
        json['readByAdminTime'] ?? json['read_by_admin_time'],
      ),
      readByCusTime: nonEmptyStr(
        json['readByCusTime'] ?? json['read_by_cus_time'],
      ),
      readByDrvTime: nonEmptyStr(
        json['readByDrvTime'] ?? json['read_by_drv_time'],
      ),
    );
  }

  factory ChatMessage.fromWsPayload(Map<String, dynamic> payload) {
    final tr = payload['translations'] is Map
        ? Map<String, dynamic>.from(payload['translations'] as Map)
        : <String, dynamic>{};
    final origText = (payload['orig_text'] ?? '').toString();
    final origLang = (payload['orig_lang'] ?? 'vi').toString().toLowerCase();
    final rawCreated = (payload['created_at'] ?? '').toString();
    var hhmm = (payload['time'] ?? '').toString();
    if (hhmm.isEmpty && rawCreated.isNotEmpty) {
      final dt = DateTime.tryParse(rawCreated);
      if (dt != null) {
        final vn = dt.toUtc().add(const Duration(hours: 7));
        hhmm =
            '${vn.hour.toString().padLeft(2, '0')}:${vn.minute.toString().padLeft(2, '0')}';
      } else if (rawCreated.length >= 16 && rawCreated.contains('T')) {
        hhmm = rawCreated.substring(11, 16);
      }
    }
    final sRole = (payload['sender_role'] ?? 'drv').toString().toLowerCase();
    return ChatMessage(
      id: (payload['message_id'] ?? payload['id'] ?? '').toString(),
      roomId: (payload['room_id'] ?? '').toString(),
      sender: sRole,
      senderName: (payload['sender_name'] ?? '').toString(),
      origLang: origLang,
      origText: origText,
      createdAt: rawCreated,
      time: hhmm,
      vi: (tr['vi'] ?? origText).toString(),
      ja: (tr['ja'] ?? origText).toString(),
      en: (tr['en'] ?? origText).toString(),
      readByAdminTime: sRole == 'admin' && hhmm.isNotEmpty ? hhmm : null,
      readByCusTime: sRole == 'cus' && hhmm.isNotEmpty ? hhmm : null,
      readByDrvTime: sRole == 'drv' && hhmm.isNotEmpty ? hhmm : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'roomId': roomId,
        'sender': sender,
        'origLang': origLang,
        'time': time,
        'vi': vi,
        'ja': ja,
        'en': en,
      };
}
