import '../core/i18n/nori_i18n.dart';

class CustomerContract {
  const CustomerContract({
    required this.id,
    required this.code,
    required this.name,
    required this.model,
    this.contractStart = '',
    this.contractEnd = '',
    this.autoRenew = false,
    this.weekdays = const [],
    this.fixedStart = '',
    this.fixedEnd = '',
    this.modelVi = '',
    this.modelJa = '',
    this.modelEn = '',
    this.fixedScheduleVi = '',
    this.fixedScheduleJa = '',
    this.fixedScheduleEn = '',
    this.pairDriver = '',
    this.limitKm = 100,
    this.overRate = 15000,
    this.contractNote = '',
    this.notesVi = '',
    this.notesJa = '',
    this.notesEn = '',
  });

  final String id;
  final String code;
  final String name;
  final String model;
  final String contractStart;
  final String contractEnd;
  final bool autoRenew;
  final List<String> weekdays;
  final String fixedStart;
  final String fixedEnd;
  final String modelVi;
  final String modelJa;
  final String modelEn;
  final String fixedScheduleVi;
  final String fixedScheduleJa;
  final String fixedScheduleEn;
  final String pairDriver;
  final int limitKm;
  final int overRate;
  final String contractNote;
  final String notesVi;
  final String notesJa;
  final String notesEn;

  String modelLabel(AppLang lang) =>
      NoriI18n.tr(lang, modelVi, modelJa, modelEn);

  String specialNotes(AppLang lang) =>
      NoriI18n.tr(lang, notesVi, notesJa, notesEn);

  factory CustomerContract.fromJson(Map<String, dynamic> json) {
    return CustomerContract(
      id: json['id'] as String? ?? '',
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
      model: json['model'] as String? ?? 'fixed',
      contractStart: json['contractStart'] as String? ?? '',
      contractEnd: json['contractEnd'] as String? ?? '',
      autoRenew: json['autoRenew'] as bool? ?? false,
      weekdays: (json['weekdays'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      fixedStart: json['fixedStart'] as String? ?? '',
      fixedEnd: json['fixedEnd'] as String? ?? '',
      modelVi: json['model_vi'] as String? ?? '',
      modelJa: json['model_ja'] as String? ?? '',
      modelEn: json['model_en'] as String? ?? '',
      fixedScheduleVi: json['fixedSchedule_vi'] as String? ?? '',
      fixedScheduleJa: json['fixedSchedule_ja'] as String? ?? '',
      fixedScheduleEn: json['fixedSchedule_en'] as String? ?? '',
      pairDriver: json['pairDriver'] as String? ?? '',
      limitKm: (json['limitKm'] as num?)?.toInt() ?? 100,
      overRate: (json['overRate'] as num?)?.toInt() ?? 15000,
      contractNote: json['contractNote'] as String? ?? '',
      notesVi: json['notes_vi'] as String? ?? '',
      notesJa: json['notes_ja'] as String? ?? '',
      notesEn: json['notes_en'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'model': model,
        'contractStart': contractStart,
        'contractEnd': contractEnd,
        'autoRenew': autoRenew,
        'weekdays': weekdays,
        'fixedStart': fixedStart,
        'fixedEnd': fixedEnd,
        'model_vi': modelVi,
        'model_ja': modelJa,
        'model_en': modelEn,
        'fixedSchedule_vi': fixedScheduleVi,
        'fixedSchedule_ja': fixedScheduleJa,
        'fixedSchedule_en': fixedScheduleEn,
        'pairDriver': pairDriver,
        'limitKm': limitKm,
        'overRate': overRate,
        'contractNote': contractNote,
        'notes_vi': notesVi,
        'notes_ja': notesJa,
        'notes_en': notesEn,
      };
}
