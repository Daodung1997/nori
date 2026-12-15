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
  });

  final String id;
  final String roomId;
  final String sender; // 'drv' | 'cus' | 'admin'
  final String origLang; // 'vi' | 'ja' | 'en'
  final String time;
  final String vi;
  final String ja;
  final String en;

  bool get isDriver => sender == 'drv';
  bool get isAdmin => sender == 'admin';
  bool get isCustomer => sender == 'cus';

  String textFor(AppLang lang) => switch (lang) {
        AppLang.vi => vi,
        AppLang.ja => ja,
        AppLang.en => en,
      };

  String get originalText => switch (origLang) {
        'ja' => ja,
        'en' => en,
        _ => vi,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] as String? ?? '',
      roomId: json['roomId'] as String? ?? '',
      sender: json['sender'] as String? ?? 'drv',
      origLang: json['origLang'] as String? ?? 'vi',
      time: json['time'] as String? ?? '',
      vi: json['vi'] as String? ?? '',
      ja: json['ja'] as String? ?? '',
      en: json['en'] as String? ?? '',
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
