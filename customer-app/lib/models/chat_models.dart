import '../core/i18n/nori_i18n.dart';

class ChatRoom {
  const ChatRoom({
    required this.id,
    required this.type,
    required this.bookingNo,
    required this.titleVi,
    required this.titleJa,
    required this.titleEn,
    required this.subVi,
    required this.subJa,
    required this.subEn,
  });

  final String id;
  final String type; // 'trip_group' | 'cus_admin' | 'drv_admin'
  final String bookingNo;
  final String titleVi;
  final String titleJa;
  final String titleEn;
  final String subVi;
  final String subJa;
  final String subEn;

  String titleFor(AppLang lang) => bi(lang, titleVi, titleJa, titleEn);
  String subFor(AppLang lang) => bi(lang, subVi, subJa, subEn);

  factory ChatRoom.fromJson(Map<String, dynamic> json) {
    return ChatRoom(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'trip_group').toString(),
      bookingNo: (json['bookingNo'] ?? '').toString(),
      titleVi: (json['title_vi'] ?? '').toString(),
      titleJa: (json['title_ja'] ?? '').toString(),
      titleEn: (json['title_en'] ?? '').toString(),
      subVi: (json['sub_vi'] ?? '').toString(),
      subJa: (json['sub_ja'] ?? '').toString(),
      subEn: (json['sub_en'] ?? '').toString(),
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
  final String sender; // 'cus' | 'drv' | 'admin'
  final String origLang; // 'vi' | 'ja' | 'en'
  final String time;
  final String vi;
  final String ja;
  final String en;

  String textFor(AppLang lang) => bi(lang, vi, ja, en);

  String get originalText {
    switch (origLang) {
      case 'ja':
        return ja;
      case 'en':
        return en;
      default:
        return vi;
    }
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: (json['id'] ?? '').toString(),
      roomId: (json['roomId'] ?? 'ROOM-TRIP-101').toString(),
      sender: (json['sender'] ?? 'cus').toString(),
      origLang: (json['origLang'] ?? 'vi').toString(),
      time: (json['time'] ?? '').toString(),
      vi: (json['vi'] ?? '').toString(),
      ja: (json['ja'] ?? '').toString(),
      en: (json['en'] ?? json['vi'] ?? '').toString(),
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
