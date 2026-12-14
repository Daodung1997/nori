import '../core/i18n/nori_i18n.dart';

class MonthlyOffItem {
  const MonthlyOffItem({
    required this.id,
    required this.date,
    required this.cusName,
    required this.vehicleId,
    required this.driverId,
    this.noteVi = '',
    this.noteJa = '',
    this.noteEn = '',
  });

  final String id;
  final String date;
  final String cusName;
  final String vehicleId;
  final String driverId;
  final String noteVi;
  final String noteJa;
  final String noteEn;

  String noteFor(AppLang lang) => bi(lang, noteVi, noteJa, noteEn);

  factory MonthlyOffItem.fromJson(Map<String, dynamic> json) {
    return MonthlyOffItem(
      id: (json['id'] ?? '').toString(),
      date: (json['date'] ?? '').toString(),
      cusName: (json['cusName'] ?? '').toString(),
      vehicleId: (json['vehicleId'] ?? '').toString(),
      driverId: (json['driverId'] ?? '').toString(),
      noteVi: (json['note_vi'] ?? '').toString(),
      noteJa: (json['note_ja'] ?? '').toString(),
      noteEn: (json['note_en'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'cusName': cusName,
        'vehicleId': vehicleId,
        'driverId': driverId,
        'note_vi': noteVi,
        'note_ja': noteJa,
        'note_en': noteEn,
      };
}
