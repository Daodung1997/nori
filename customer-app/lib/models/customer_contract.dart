import '../core/i18n/nori_i18n.dart';

class CustomerCompanyProfile {
  const CustomerCompanyProfile({
    required this.id,
    required this.type,
    required this.code,
    required this.name,
    this.contact = '',
    this.address = '',
    this.primaryUserId = '',
    this.status = 'active',
  });

  final String id;
  final String type; // 'corp' | 'individual'
  final String code;
  final String name;
  final String contact;
  final String address;
  final String primaryUserId;
  final String status;

  factory CustomerCompanyProfile.fromJson(Map<String, dynamic> json) {
    return CustomerCompanyProfile(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'corp').toString(),
      code: (json['code'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      contact: (json['contact'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      primaryUserId: (json['primaryUserId'] ?? '').toString(),
      status: (json['status'] ?? 'active').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'code': code,
        'name': name,
        'contact': contact,
        'address': address,
        'primaryUserId': primaryUserId,
        'status': status,
      };
}

class CustomerContract {
  const CustomerContract({
    required this.id,
    required this.code,
    required this.name,
    required this.model,
    this.contractStart = '',
    this.contractEnd = '',
    this.autoRenew = false,
    this.weekdays = const ['mon', 'tue', 'wed', 'thu', 'fri'],
    this.fixedStart = '07:30',
    this.fixedEnd = '17:30',
    this.modelVi = '',
    this.modelJa = '',
    this.modelEn = '',
    this.fixedScheduleVi = '',
    this.fixedScheduleJa = '',
    this.fixedScheduleEn = '',
    this.pairDriver = '',
    this.assignedUserIds = const [],
    this.approverId = '',
    this.approver = '',
    this.limitKm = 100,
    this.overRate = 15000,
    this.notesVi = '',
    this.notesJa = '',
    this.notesEn = '',
  });

  final String id;
  final String code;
  final String name;
  final String model; // 'fixed' | 'shared' | 'spot'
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
  final List<String> assignedUserIds;
  final String approverId;
  final String approver;
  final int limitKm;
  final int overRate;
  final String notesVi;
  final String notesJa;
  final String notesEn;

  String modelFor(AppLang lang) => bi(lang, modelVi, modelJa, modelEn);
  String scheduleFor(AppLang lang) =>
      bi(lang, fixedScheduleVi, fixedScheduleJa, fixedScheduleEn);
  String notesFor(AppLang lang) => bi(lang, notesVi, notesJa, notesEn);

  static const List<String> _isoWeekdayMap = [
    'mon',
    'tue',
    'wed',
    'thu',
    'fri',
    'sat',
    'sun',
  ];

  bool isValidContractDay(String isoDate, {String today = '2026-12-07'}) {
    if (isoDate.isEmpty || isoDate.compareTo(today) < 0) return false;
    if (contractStart.isNotEmpty && isoDate.compareTo(contractStart) < 0) {
      return false;
    }
    if (!autoRenew &&
        contractEnd.isNotEmpty &&
        isoDate.compareTo(contractEnd) > 0) {
      return false;
    }
    final dt = DateTime.tryParse(isoDate);
    if (dt == null) return false;
    final wdKey = _isoWeekdayMap[dt.weekday - 1];
    final activeWds = weekdays.isNotEmpty
        ? weekdays
        : const ['mon', 'tue', 'wed', 'thu', 'fri'];
    return activeWds.contains(wdKey);
  }

  factory CustomerContract.fromJson(Map<String, dynamic> json) {
    final rawWds = (json['weekdays'] as List<dynamic>?) ?? const [];
    final rawUsers = (json['assignedUserIds'] as List<dynamic>?) ?? const [];
    return CustomerContract(
      id: (json['id'] ?? '').toString(),
      code: (json['code'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      model: (json['model'] ?? 'fixed').toString(),
      contractStart: (json['contractStart'] ?? '').toString(),
      contractEnd: (json['contractEnd'] ?? '').toString(),
      autoRenew: json['autoRenew'] == true,
      weekdays: rawWds.map((e) => e.toString()).toList(),
      fixedStart: (json['fixedStart'] ?? '').toString(),
      fixedEnd: (json['fixedEnd'] ?? '').toString(),
      modelVi: (json['model_vi'] ?? '').toString(),
      modelJa: (json['model_ja'] ?? '').toString(),
      modelEn: (json['model_en'] ?? '').toString(),
      fixedScheduleVi: (json['fixedSchedule_vi'] ?? '').toString(),
      fixedScheduleJa: (json['fixedSchedule_ja'] ?? '').toString(),
      fixedScheduleEn: (json['fixedSchedule_en'] ?? '').toString(),
      pairDriver: (json['pairDriver'] ?? '').toString(),
      assignedUserIds: rawUsers.map((e) => e.toString()).toList(),
      approverId: (json['approverId'] ?? '').toString(),
      approver: (json['approver'] ?? '').toString(),
      limitKm: (json['limitKm'] as num?)?.toInt() ?? 100,
      overRate: (json['overRate'] as num?)?.toInt() ?? 15000,
      notesVi: (json['notes_vi'] ?? '').toString(),
      notesJa: (json['notes_ja'] ?? '').toString(),
      notesEn: (json['notes_en'] ?? '').toString(),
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
        'assignedUserIds': assignedUserIds,
        'approverId': approverId,
        'approver': approver,
        'limitKm': limitKm,
        'overRate': overRate,
        'notes_vi': notesVi,
        'notes_ja': notesJa,
        'notes_en': notesEn,
      };
}
