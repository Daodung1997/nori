class MileageLog {
  const MileageLog({
    required this.id,
    required this.date,
    required this.vehicleId,
    required this.driverId,
    required this.cusId,
    required this.gpsKm,
    required this.limitKm,
    required this.overRate,
    this.odoStart,
    this.odoEnd,
    this.settled = false,
    this.adjustNote = '',
  });

  final String id;
  final String date;
  final String vehicleId;
  final String driverId;
  final String cusId;
  final double gpsKm;
  final int limitKm;
  final int overRate;
  final int? odoStart;
  final int? odoEnd;
  final bool settled;
  final String adjustNote;

  double get excessKm => gpsKm > limitKm ? gpsKm - limitKm : 0;
  double get excessFee => excessKm * overRate;

  MileageLog copyWith({
    double? gpsKm,
    int? odoStart,
    int? odoEnd,
    bool? settled,
    String? adjustNote,
  }) {
    return MileageLog(
      id: id,
      date: date,
      vehicleId: vehicleId,
      driverId: driverId,
      cusId: cusId,
      gpsKm: gpsKm ?? this.gpsKm,
      limitKm: limitKm,
      overRate: overRate,
      odoStart: odoStart ?? this.odoStart,
      odoEnd: odoEnd ?? this.odoEnd,
      settled: settled ?? this.settled,
      adjustNote: adjustNote ?? this.adjustNote,
    );
  }

  factory MileageLog.fromJson(Map<String, dynamic> json) {
    return MileageLog(
      id: json['id'] as String? ?? '',
      date: json['date'] as String? ?? '',
      vehicleId: json['vehicleId'] as String? ?? '',
      driverId: json['driverId'] as String? ?? '',
      cusId: json['cusId'] as String? ?? '',
      gpsKm: (json['gpsKm'] as num?)?.toDouble() ?? 0,
      limitKm: (json['limitKm'] as num?)?.toInt() ?? 100,
      overRate: (json['overRate'] as num?)?.toInt() ?? 15000,
      odoStart: (json['odoStart'] as num?)?.toInt(),
      odoEnd: (json['odoEnd'] as num?)?.toInt(),
      settled: json['settled'] as bool? ?? false,
      adjustNote: json['adjustNote'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'vehicleId': vehicleId,
        'driverId': driverId,
        'cusId': cusId,
        'gpsKm': gpsKm,
        'limitKm': limitKm,
        'overRate': overRate,
        'odoStart': odoStart,
        'odoEnd': odoEnd,
        'settled': settled,
        'adjustNote': adjustNote,
      };
}
