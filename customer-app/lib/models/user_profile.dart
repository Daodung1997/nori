import '../core/i18n/nori_i18n.dart';

class UserProfile {
  const UserProfile({
    required this.id,
    required this.group,
    required this.role,
    this.loginId = '',
    required this.name,
    required this.phone,
    required this.email,
    this.branch = 'HN',
    this.companyCode = '',
    this.deptVi = '',
    this.deptJa = '',
    this.deptEn = '',
    this.status = 'active',
    this.password,
    this.faceId = true,
    this.lang = 'vi',
  });

  final String id;
  final String group; // 'staff' | 'corp' | 'spot'
  final String role; // 'R01' .. 'R05'
  final String loginId;
  final String name;
  final String phone;
  final String email;
  final String branch;
  final String companyCode;
  final String deptVi;
  final String deptJa;
  final String deptEn;
  final String status; // 'active' | 'pending' | 'locked'
  final String? password;
  final bool faceId;
  final String lang;

  String deptFor(AppLang appLang) => bi(appLang, deptVi, deptJa, deptEn);

  String roleLabel(AppLang appLang) {
    switch (role) {
      case 'R03':
        return bi(appLang, 'Quản lý doanh nghiệp (R03)', '法人管理者 (R03)',
            'Corporate Manager (R03)');
      case 'R04':
        return bi(appLang, 'Nhân viên doanh nghiệp (R04)', '法人社員 (R04)',
            'Corporate Staff (R04)');
      case 'R05':
        return bi(appLang, 'Khách hàng cá nhân (R05)', '個人顧客 (R05)',
            'Individual Customer (R05)');
      default:
        return role;
    }
  }

  UserProfile copyWith({
    String? id,
    String? group,
    String? role,
    String? name,
    String? phone,
    String? email,
    String? companyCode,
    String? status,
    String? password,
    bool? faceId,
    String? lang,
  }) {
    return UserProfile(
      id: id ?? this.id,
      group: group ?? this.group,
      role: role ?? this.role,
      loginId: loginId,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      branch: branch,
      companyCode: companyCode ?? this.companyCode,
      deptVi: deptVi,
      deptJa: deptJa,
      deptEn: deptEn,
      status: status ?? this.status,
      password: password ?? this.password,
      faceId: faceId ?? this.faceId,
      lang: lang ?? this.lang,
    );
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: (json['id'] ?? '').toString(),
      group: (json['group'] ?? 'corp').toString(),
      role: (json['role'] ?? 'R04').toString(),
      loginId: (json['loginId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      branch: (json['branch'] ?? 'HN').toString(),
      companyCode: (json['companyCode'] ?? '').toString(),
      deptVi: (json['dept_vi'] ?? '').toString(),
      deptJa: (json['dept_ja'] ?? '').toString(),
      deptEn: (json['dept_en'] ?? '').toString(),
      status: (json['status'] ?? 'active').toString(),
      password: json['password']?.toString(),
      faceId: json['faceId'] != false,
      lang: (json['lang'] ?? 'vi').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'group': group,
        'role': role,
        'loginId': loginId,
        'name': name,
        'phone': phone,
        'email': email,
        'branch': branch,
        'companyCode': companyCode,
        'dept_vi': deptVi,
        'dept_ja': deptJa,
        'dept_en': deptEn,
        'status': status,
        if (password != null) 'password': password,
        'faceId': faceId,
        'lang': lang,
      };
}
