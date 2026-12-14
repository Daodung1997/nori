import '../core/i18n/nori_i18n.dart';

class DriverLeave {
  const DriverLeave({
    required this.id,
    required this.from,
    required this.to,
    this.session = 'all',
    this.type = 'annual',
    this.note = '',
  });

  final String id;
  final String from;
  final String to;
  final String session;
  final String type;
  final String note;

  factory DriverLeave.fromJson(Map<String, dynamic> json) {
    return DriverLeave(
      id: json['id'] as String? ?? '',
      from: json['from'] as String? ?? '',
      to: json['to'] as String? ?? '',
      session: json['session'] as String? ?? 'all',
      type: json['type'] as String? ?? 'annual',
      note: json['note'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'from': from,
        'to': to,
        'session': session,
        'type': type,
        'note': note,
      };
}

class Driver {
  const Driver({
    required this.id,
    required this.name,
    required this.license,
    required this.langs,
    required this.branch,
    required this.phone,
    required this.email,
    this.phoneAliases = const [],
    this.emailAliases = const [],
    this.rating = '4.9',
    this.appLang = 'vi',
    this.defaultVeh = '',
    this.todayVeh = '',
    this.leaves = const [],
    this.expVi = '',
    this.expJa = '',
    this.expEn = '',
    this.password,
    this.faceIdEnabled = true,
  });

  final String id;
  final String name;
  final String license;
  final List<String> langs;
  final String branch;
  final String phone;
  final String email;
  final List<String> phoneAliases;
  final List<String> emailAliases;
  final String rating;
  final String appLang;
  final String defaultVeh;
  final String todayVeh;
  final List<DriverLeave> leaves;
  final String expVi;
  final String expJa;
  final String expEn;
  final String? password;
  final bool faceIdEnabled;

  String experience(AppLang lang) => NoriI18n.tr(lang, expVi, expJa, expEn);

  bool get isTempVehicleSwapped =>
      todayVeh.isNotEmpty && defaultVeh.isNotEmpty && todayVeh != defaultVeh;

  Driver copyWith({
    String? email,
    String? appLang,
    String? todayVeh,
    String? password,
    bool? faceIdEnabled,
  }) {
    return Driver(
      id: id,
      name: name,
      license: license,
      langs: langs,
      branch: branch,
      phone: phone,
      email: email ?? this.email,
      phoneAliases: phoneAliases,
      emailAliases: emailAliases,
      rating: rating,
      appLang: appLang ?? this.appLang,
      defaultVeh: defaultVeh,
      todayVeh: todayVeh ?? this.todayVeh,
      leaves: leaves,
      expVi: expVi,
      expJa: expJa,
      expEn: expEn,
      password: password ?? this.password,
      faceIdEnabled: faceIdEnabled ?? this.faceIdEnabled,
    );
  }

  factory Driver.fromJson(Map<String, dynamic> json) {
    return Driver(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      license: json['license'] as String? ?? 'B2',
      langs: (json['langs'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      branch: json['branch'] as String? ?? 'HN',
      phone: json['phone'] as String? ?? '',
      email: json['email'] as String? ?? '',
      phoneAliases: (json['phoneAliases'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      emailAliases: (json['emailAliases'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      rating: json['rating'] as String? ?? '4.8',
      appLang: json['appLang'] as String? ?? 'vi',
      defaultVeh: json['defaultVeh'] as String? ?? '',
      todayVeh: json['todayVeh'] as String? ?? '',
      leaves: (json['leaves'] as List<dynamic>? ?? [])
          .map((e) => DriverLeave.fromJson(e as Map<String, dynamic>))
          .toList(),
      expVi: json['exp_vi'] as String? ?? '',
      expJa: json['exp_ja'] as String? ?? '',
      expEn: json['exp_en'] as String? ?? '',
      password: json['password'] as String?,
      faceIdEnabled: json['faceIdEnabled'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'license': license,
        'langs': langs,
        'branch': branch,
        'phone': phone,
        'email': email,
        'phoneAliases': phoneAliases,
        'emailAliases': emailAliases,
        'rating': rating,
        'appLang': appLang,
        'defaultVeh': defaultVeh,
        'todayVeh': todayVeh,
        'leaves': leaves.map((e) => e.toJson()).toList(),
        'exp_vi': expVi,
        'exp_ja': expJa,
        'exp_en': expEn,
        'password': password,
        'faceIdEnabled': faceIdEnabled,
      };
}
