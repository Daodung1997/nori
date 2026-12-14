import '../core/i18n/nori_i18n.dart';

class MemberRequest {
  const MemberRequest({
    required this.id,
    required this.companyCode,
    required this.name,
    required this.deptVi,
    required this.deptJa,
    required this.deptEn,
    required this.phone,
    required this.email,
    required this.createdAt,
    this.status = 'pending',
  });

  final String id;
  final String companyCode;
  final String name;
  final String deptVi;
  final String deptJa;
  final String deptEn;
  final String phone;
  final String email;
  final String createdAt;
  final String status; // 'pending' | 'approved' | 'rejected'

  String deptFor(AppLang lang) => bi(lang, deptVi, deptJa, deptEn);

  MemberRequest copyWith({String? status}) {
    return MemberRequest(
      id: id,
      companyCode: companyCode,
      name: name,
      deptVi: deptVi,
      deptJa: deptJa,
      deptEn: deptEn,
      phone: phone,
      email: email,
      createdAt: createdAt,
      status: status ?? this.status,
    );
  }

  factory MemberRequest.fromJson(Map<String, dynamic> json) {
    return MemberRequest(
      id: (json['id'] ?? '').toString(),
      companyCode: (json['companyCode'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      deptVi: (json['dept_vi'] ?? '').toString(),
      deptJa: (json['dept_ja'] ?? '').toString(),
      deptEn: (json['dept_en'] ?? json['dept_vi'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      createdAt: (json['createdAt'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'companyCode': companyCode,
        'name': name,
        'dept_vi': deptVi,
        'dept_ja': deptJa,
        'dept_en': deptEn,
        'phone': phone,
        'email': email,
        'createdAt': createdAt,
        'status': status,
      };
}
