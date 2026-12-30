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
      id: (json['id'] ?? '').toString(),
      from: (json['from'] ?? '').toString(),
      to: (json['to'] ?? json['from'] ?? '').toString(),
      session: (json['session'] ?? 'all').toString(),
      type: (json['type'] ?? 'annual').toString(),
      note: (json['note'] ?? '').toString(),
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
    this.rating = '4.9',
    this.appLang = 'vi',
    this.defaultVeh = '',
    this.todayVeh = '',
    this.leaves = const [],
    this.expVi = '',
    this.expJa = '',
    this.expEn = '',
    this.avatarUrl = '',
  });

  final String id;
  final String name;
  final String license;
  final List<String> langs;
  final String branch;
  final String phone;
  final String email;
  final String rating;
  final String appLang;
  final String defaultVeh;
  final String todayVeh;
  final List<DriverLeave> leaves;
  final String expVi;
  final String expJa;
  final String expEn;
  final String avatarUrl;

  String expFor(AppLang lang) => bi(lang, expVi, expJa, expEn);

  DriverLeave? leaveOn(String isoDate) {
    for (final lv in leaves) {
      final end = lv.to.isEmpty ? lv.from : lv.to;
      if (isoDate.compareTo(lv.from) >= 0 && isoDate.compareTo(end) <= 0) {
        return lv;
      }
    }
    return null;
  }

  factory Driver.fromJson(Map<String, dynamic> json) {
    final rawLangs = (json['langs'] as List<dynamic>?) ?? const [];
    final rawLeaves = (json['leaves'] as List<dynamic>?) ?? const [];
    return Driver(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      license: (json['license'] ?? 'B2').toString(),
      langs: rawLangs.map((e) => e.toString()).toList(),
      branch: (json['branch'] ?? 'HN').toString(),
      phone: (json['phone'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      rating: (json['rating'] ?? '4.9').toString(),
      appLang: (json['appLang'] ?? 'vi').toString(),
      defaultVeh: (json['defaultVeh'] ?? '').toString(),
      todayVeh: (json['todayVeh'] ?? '').toString(),
      leaves: rawLeaves
          .map((e) => DriverLeave.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      expVi: (json['exp_vi'] ?? '').toString(),
      expJa: (json['exp_ja'] ?? '').toString(),
      expEn: (json['exp_en'] ?? '').toString(),
      avatarUrl: (json['avatarUrl'] ?? json['avatar_url'] ?? '').toString(),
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
        'rating': rating,
        'appLang': appLang,
        'defaultVeh': defaultVeh,
        'todayVeh': todayVeh,
        'leaves': leaves.map((e) => e.toJson()).toList(),
        'exp_vi': expVi,
        'exp_ja': expJa,
        'exp_en': expEn,
        'avatarUrl': avatarUrl,
      };
}
