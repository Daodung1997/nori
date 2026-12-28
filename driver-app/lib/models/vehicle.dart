import '../core/i18n/nori_i18n.dart';

class MaintenancePeriod {
  const MaintenancePeriod({
    required this.id,
    required this.from,
    required this.to,
    required this.type,
    this.note = '',
  });

  final String id;
  final String from;
  final String to;
  final String type;
  final String note;

  factory MaintenancePeriod.fromJson(Map<String, dynamic> json) {
    return MaintenancePeriod(
      id: json['id'] as String? ?? '',
      from: json['from'] as String? ?? '',
      to: json['to'] as String? ?? '',
      type: json['type'] as String? ?? '',
      note: json['note'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'from': from,
        'to': to,
        'type': type,
        'note': note,
      };
}

class Vehicle {
  const Vehicle({
    required this.id,
    required this.plate,
    required this.model,
    required this.seats,
    required this.minLicense,
    required this.branch,
    required this.odo,
    this.idleDays = 0,
    this.maint = '',
    this.maintPeriods = const [],
    this.colorVi = '',
    this.colorJa = '',
    this.colorEn = '',
    this.fuelType = 'GASOLINE',
    this.gpsLat,
    this.gpsLng,
    this.gpsSpeedKmh,
  });

  final String id;
  final String plate;
  final String model;
  final int seats;
  final String minLicense;
  final String branch;
  final int odo;
  final int idleDays;
  final String maint;
  final List<MaintenancePeriod> maintPeriods;
  final String colorVi;
  final String colorJa;
  final String colorEn;
  final String fuelType;
  final double? gpsLat;
  final double? gpsLng;
  final double? gpsSpeedKmh;

  bool get isDiesel => fuelType.trim().toUpperCase() == 'DIESEL';

  String color(AppLang lang) => NoriI18n.tr(lang, colorVi, colorJa, colorEn);

  Vehicle copyWith({
    int? odo,
    int? idleDays,
    String? maint,
    double? gpsLat,
    double? gpsLng,
    double? gpsSpeedKmh,
  }) {
    return Vehicle(
      id: id,
      plate: plate,
      model: model,
      seats: seats,
      minLicense: minLicense,
      branch: branch,
      odo: odo ?? this.odo,
      idleDays: idleDays ?? this.idleDays,
      maint: maint ?? this.maint,
      maintPeriods: maintPeriods,
      colorVi: colorVi,
      colorJa: colorJa,
      colorEn: colorEn,
      fuelType: fuelType,
      gpsLat: gpsLat ?? this.gpsLat,
      gpsLng: gpsLng ?? this.gpsLng,
      gpsSpeedKmh: gpsSpeedKmh ?? this.gpsSpeedKmh,
    );
  }

  factory Vehicle.fromJson(Map<String, dynamic> json) {
    return Vehicle(
      id: json['id'] as String? ?? '',
      plate: json['plate'] as String? ?? '',
      model: json['model'] as String? ?? '',
      seats: (json['seats'] as num?)?.toInt() ?? 4,
      minLicense: json['minLicense'] as String? ?? 'B2',
      branch: json['branch'] as String? ?? 'HN',
      odo: (json['odo'] as num?)?.toInt() ?? 0,
      idleDays: (json['idleDays'] as num?)?.toInt() ?? 0,
      maint: json['maint'] as String? ?? '',
      maintPeriods: (json['maintPeriods'] as List<dynamic>? ?? [])
          .map((e) => MaintenancePeriod.fromJson(e as Map<String, dynamic>))
          .toList(),
      colorVi: json['color_vi'] as String? ?? '',
      colorJa: json['color_ja'] as String? ?? '',
      colorEn: json['color_en'] as String? ?? '',
      fuelType: json['fuelType'] as String? ?? 'GASOLINE',
      gpsLat: (json['gpsLat'] as num?)?.toDouble(),
      gpsLng: (json['gpsLng'] as num?)?.toDouble(),
      gpsSpeedKmh: (json['gpsSpeedKmh'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'plate': plate,
        'model': model,
        'seats': seats,
        'minLicense': minLicense,
        'branch': branch,
        'odo': odo,
        'idleDays': idleDays,
        'maint': maint,
        'maintPeriods': maintPeriods.map((e) => e.toJson()).toList(),
        'color_vi': colorVi,
        'color_ja': colorJa,
        'color_en': colorEn,
        'fuelType': fuelType,
        if (gpsLat != null) 'gpsLat': gpsLat,
        if (gpsLng != null) 'gpsLng': gpsLng,
        if (gpsSpeedKmh != null) 'gpsSpeedKmh': gpsSpeedKmh,
      };
}
