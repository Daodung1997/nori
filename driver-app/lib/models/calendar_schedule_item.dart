class CalendarScheduleItem {
  const CalendarScheduleItem({
    required this.id,
    required this.ownerAccountId,
    required this.scheduleDate,
    required this.startTime,
    required this.endTime,
    required this.title,
    required this.routeText,
    this.companyName = '',
    this.contractId = '',
    this.assignedDriverId = '',
    this.driverName = '',
    this.driverPhone = '',
    this.assignedVehicleId = '',
    this.plateNo = '',
    this.passengerName = '',
    this.passengerPhone = '',
    this.deptName = '',
    this.mapsUrl = '',
    this.note = '',
    this.colorTag = 'BLUE',
    this.repeatGroupId = '',
    this.status = 'PLANNED',
    this.linkedBookingId = '',
    this.linkedBookingNo = '',
    this.linkedTripStep = '',
    this.actualPickupTime = '',
    this.actualDropoffTime = '',
  });

  final String id;
  final String ownerAccountId;
  final String companyName;
  final String contractId;
  final String assignedDriverId;
  final String driverName;
  final String driverPhone;
  final String assignedVehicleId;
  final String plateNo;
  final String passengerName;
  final String passengerPhone;
  final String deptName;
  final String scheduleDate;
  final String startTime;
  final String endTime;
  final String title;
  final String routeText;
  final String mapsUrl;
  final String note;
  final String colorTag;
  final String repeatGroupId;
  final String status;
  final String linkedBookingId;
  final String linkedBookingNo;
  final String linkedTripStep;
  final String actualPickupTime;
  final String actualDropoffTime;

  factory CalendarScheduleItem.fromJson(Map<String, dynamic> json) {
    return CalendarScheduleItem(
      id: (json['id'] ?? '').toString(),
      ownerAccountId: (json['owner_account_id'] ?? '').toString(),
      companyName: (json['company_name'] ?? '').toString(),
      contractId: (json['contract_id'] ?? '').toString(),
      assignedDriverId: (json['assigned_driver_id'] ?? '').toString(),
      driverName: (json['driver_name'] ?? '').toString(),
      driverPhone: (json['driver_phone'] ?? '').toString(),
      assignedVehicleId: (json['assigned_vehicle_id'] ?? '').toString(),
      plateNo: (json['plate_no'] ?? '').toString(),
      passengerName: (json['passenger_name'] ?? '').toString(),
      passengerPhone: (json['passenger_phone'] ?? '').toString(),
      deptName: (json['dept_name'] ?? '').toString(),
      scheduleDate: (json['schedule_date'] ?? '').toString(),
      startTime: (json['start_time'] ?? '').toString(),
      endTime: (json['end_time'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      routeText: (json['route_text'] ?? '').toString(),
      mapsUrl: (json['maps_url'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
      colorTag: (json['color_tag'] ?? 'BLUE').toString().toUpperCase(),
      repeatGroupId: (json['repeat_group_id'] ?? '').toString(),
      status: (json['status'] ?? 'PLANNED').toString(),
      linkedBookingId: (json['linked_booking_id'] ?? '').toString(),
      linkedBookingNo: (json['linked_booking_no'] ?? '').toString(),
      linkedTripStep: (json['linked_trip_step'] ?? '').toString(),
      actualPickupTime: (json['linked_actual_pickup_time'] ??
              json['actual_pickup_time'] ??
              '')
          .toString(),
      actualDropoffTime: (json['linked_actual_dropoff_time'] ??
              json['actual_dropoff_time'] ??
              '')
          .toString(),
    );
  }
}
