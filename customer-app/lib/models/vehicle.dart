import '../core/i18n/nori_i18n.dart';

class MaintPeriod {
  const MaintPeriod({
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

  factory MaintPeriod.fromJson(Map<String, dynamic> json) {
    return MaintPeriod(
      id: (json['id'] ?? '').toString(),
      from: (json['from'] ?? '').toString(),
      to: (json['to'] ?? json['from'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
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
  final List<MaintPeriod> maintPeriods;
  final String colorVi;
  final String colorJa;
  final String colorEn;
  final double? gpsLat;
  final double? gpsLng;
  final double? gpsSpeedKmh;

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
      gpsLat: gpsLat ?? this.gpsLat,
      gpsLng: gpsLng ?? this.gpsLng,
      gpsSpeedKmh: gpsSpeedKmh ?? this.gpsSpeedKmh,
    );
  }

  String colorFor(AppLang lang) => bi(lang, colorVi, colorJa, colorEn);

  MaintPeriod? maintOn(String isoDate, {String today = '2026-12-07'}) {
    for (final m in maintPeriods) {
      final end = m.to.isEmpty ? m.from : m.to;
      if (isoDate.compareTo(m.from) >= 0 && isoDate.compareTo(end) <= 0) {
        return m;
      }
    }
    if (maint.isNotEmpty && isoDate == today) {
      return MaintPeriod(
        id: 'MT-LEGACY',
        from: today,
        to: today,
        type: maint,
      );
    }
    return null;
  }

  factory Vehicle.fromJson(Map<String, dynamic> json) {
    final rawPeriods = (json['maintPeriods'] as List<dynamic>?) ?? const [];
    return Vehicle(
      id: (json['id'] ?? '').toString(),
      plate: (json['plate'] ?? '').toString(),
      model: (json['model'] ?? '').toString(),
      seats: (json['seats'] as num?)?.toInt() ?? 4,
      minLicense: (json['minLicense'] ?? 'B2').toString(),
      branch: (json['branch'] ?? 'HN').toString(),
      odo: (json['odo'] as num?)?.toInt() ?? 0,
      idleDays: (json['idleDays'] as num?)?.toInt() ?? 0,
      maint: (json['maint'] ?? '').toString(),
      maintPeriods: rawPeriods
          .map((e) => MaintPeriod.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      colorVi: (json['color_vi'] ?? '').toString(),
      colorJa: (json['color_ja'] ?? '').toString(),
      colorEn: (json['color_en'] ?? '').toString(),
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
        if (gpsLat != null) 'gpsLat': gpsLat,
        if (gpsLng != null) 'gpsLng': gpsLng,
        if (gpsSpeedKmh != null) 'gpsSpeedKmh': gpsSpeedKmh,
      };
}
