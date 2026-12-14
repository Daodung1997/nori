import 'dart:math' as math;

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
  final bool settled;
  final String adjustNote;

  double get roundedKm => math.max(0, (gpsKm * 10).round() / 10.0);
  double get overKm => math.max(0, ((roundedKm - limitKm) * 10).round() / 10.0);
  int get overFee => (overKm * overRate).round();

  factory MileageLog.fromJson(Map<String, dynamic> json) {
    return MileageLog(
      id: (json['id'] ?? '').toString(),
      date: (json['date'] ?? '').toString(),
      vehicleId: (json['vehicleId'] ?? '').toString(),
      driverId: (json['driverId'] ?? '').toString(),
      cusId: (json['cusId'] ?? '').toString(),
      gpsKm: (json['gpsKm'] as num?)?.toDouble() ?? 0,
      limitKm: (json['limitKm'] as num?)?.toInt() ?? 100,
      overRate: (json['overRate'] as num?)?.toInt() ?? 15000,
      settled: json['settled'] == true,
      adjustNote: (json['adjustNote'] ?? '').toString(),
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
        'settled': settled,
        'adjustNote': adjustNote,
      };
}
