class DriverCheckInRecord {
  const DriverCheckInRecord({
    required this.id,
    required this.driverId,
    required this.driverName,
    this.driverPhone = '',
    this.branch = 'HN',
    this.vehicleId,
    this.plateNo = '',
    required this.checkinDate,
    required this.checkinTime,
    required this.checkinDatetime,
    required this.appLat,
    required this.appLng,
    required this.appAddress,
    required this.vehicleLat,
    required this.vehicleLng,
    required this.vehicleAddress,
    this.distanceAppToVehicleM = 0,
    this.note = '',
  });

  final String id;
  final String driverId;
  final String driverName;
  final String driverPhone;
  final String branch;
  final String? vehicleId;
  final String plateNo;
  final String checkinDate;
  final String checkinTime;
  final String checkinDatetime;
  final double appLat;
  final double appLng;
  final String appAddress;
  final double vehicleLat;
  final double vehicleLng;
  final String vehicleAddress;
  final int distanceAppToVehicleM;
  final String note;

  factory DriverCheckInRecord.fromJson(Map<String, dynamic> json) {
    return DriverCheckInRecord(
      id: (json['id'] ?? '').toString(),
      driverId: (json['driver_id'] ?? json['driverId'] ?? '').toString(),
      driverName: (json['driver_name'] ?? json['driverName'] ?? '').toString(),
      driverPhone:
          (json['driver_phone'] ?? json['driverPhone'] ?? '').toString(),
      branch: (json['branch'] ?? 'HN').toString(),
      vehicleId: json['vehicle_id']?.toString(),
      plateNo: (json['plate_no'] ?? json['plateNo'] ?? '').toString(),
      checkinDate:
          (json['checkin_date'] ?? json['checkinDate'] ?? '').toString(),
      checkinTime:
          (json['checkin_time'] ?? json['checkinTime'] ?? '').toString(),
      checkinDatetime:
          (json['checkin_datetime'] ?? json['checkinDatetime'] ?? '')
              .toString(),
      appLat: (json['app_lat'] as num?)?.toDouble() ?? 21.0285,
      appLng: (json['app_lng'] as num?)?.toDouble() ?? 105.8542,
      appAddress: (json['app_address'] ?? '').toString(),
      vehicleLat: (json['vehicle_lat'] as num?)?.toDouble() ?? 21.0285,
      vehicleLng: (json['vehicle_lng'] as num?)?.toDouble() ?? 105.8542,
      vehicleAddress: (json['vehicle_address'] ?? '').toString(),
      distanceAppToVehicleM:
          (json['distance_app_to_vehicle_m'] as num?)?.toInt() ?? 0,
      note: (json['note'] ?? '').toString(),
    );
  }
}
