class AssignedCalendarDriver {
  const AssignedCalendarDriver({
    this.driverId = '',
    this.driverName = '',
    this.driverPhone = '',
    this.driverAvatarUrl = '',
    this.vehicleId = '',
    this.plateNo = '',
    this.vehicleModel = '',
    this.contractId = '',
  });

  final String driverId;
  final String driverName;
  final String driverPhone;
  final String driverAvatarUrl;
  final String vehicleId;
  final String plateNo;
  final String vehicleModel;
  final String contractId;

  bool get hasAssignedDriver => driverId.trim().isNotEmpty;

  factory AssignedCalendarDriver.fromJson(Map<String, dynamic> json) {
    return AssignedCalendarDriver(
      driverId: (json['driver_id'] ?? '').toString(),
      driverName: (json['driver_name'] ?? '').toString(),
      driverPhone: (json['driver_phone'] ?? '').toString(),
      driverAvatarUrl:
          (json['driver_avatar_url'] ?? json['avatarUrl'] ?? '').toString(),
      vehicleId: (json['vehicle_id'] ?? '').toString(),
      plateNo: (json['plate_no'] ?? '').toString(),
      vehicleModel: (json['vehicle_model'] ?? '').toString(),
      contractId: (json['contract_id'] ?? '').toString(),
    );
  }
}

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
    this.driverAvatarUrl = '',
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
    this.isReadOnlyDispatchedBooking = false,
  });

  final String id;
  final String ownerAccountId;
  final String companyName;
  final String contractId;
  final String assignedDriverId;
  final String driverName;
  final String driverPhone;
  final String driverAvatarUrl;
  final String assignedVehicleId;
  final String plateNo;
  final String passengerName;
  final String passengerPhone;
  final String deptName;
  final String scheduleDate; // YYYY-MM-DD
  final String startTime; // HH:MM
  final String endTime; // HH:MM
  final String title;
  final String routeText;
  final String mapsUrl;
  final String note;
  final String colorTag; // BLUE | EMERALD | AMBER | VIOLET | ROSE
  final String repeatGroupId;
  final String status;
  final String linkedBookingId;
  final String linkedBookingNo;
  final String linkedTripStep;
  final String actualPickupTime;
  final String actualDropoffTime;
  final bool isReadOnlyDispatchedBooking;

  int get startHour {
    final p = startTime.split(':');
    return int.tryParse(p.first) ?? 8;
  }

  factory CalendarScheduleItem.fromJson(Map<String, dynamic> json) {
    return CalendarScheduleItem(
      id: (json['id'] ?? '').toString(),
      ownerAccountId: (json['owner_account_id'] ?? '').toString(),
      companyName: (json['company_name'] ?? '').toString(),
      contractId: (json['contract_id'] ?? '').toString(),
      assignedDriverId: (json['assigned_driver_id'] ?? '').toString(),
      driverName:
          (json['driver_name'] ?? json['assigned_driver_name'] ?? '').toString(),
      driverPhone:
          (json['driver_phone'] ?? json['assigned_driver_phone'] ?? '')
              .toString(),
      driverAvatarUrl:
          (json['driver_avatar_url'] ?? json['avatarUrl'] ?? '').toString(),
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

class DriverBusySlot {
  const DriverBusySlot({
    required this.date,
    required this.startTime,
    required this.endTime,
    this.slotKind = 'OTHER_TRIP',
    this.bookingId = '',
    this.bookingNo = '',
  });

  final String date; // YYYY-MM-DD
  final String startTime; // HH:MM
  final String endTime; // HH:MM
  final String slotKind; // OWN_TRIP | OTHER_TRIP | DRIVER_LEAVE | VEHICLE_MAINT
  final String bookingId;
  final String bookingNo;

  factory DriverBusySlot.fromJson(Map<String, dynamic> json) {
    return DriverBusySlot(
      date: (json['date'] ?? '').toString(),
      startTime: (json['start_time'] ?? '').toString(),
      endTime: (json['end_time'] ?? '').toString(),
      slotKind: (json['slot_kind'] ?? 'OTHER_TRIP').toString().toUpperCase(),
      bookingId: (json['booking_id'] ?? '').toString(),
      bookingNo: (json['booking_no'] ?? '').toString(),
    );
  }
}
