import '../core/i18n/nori_i18n.dart';

class Booking {
  const Booking({
    required this.id,
    required this.bookingNo,
    required this.date,
    required this.endDate,
    required this.start,
    required this.end,
    required this.cusId,
    required this.passenger,
    this.deptVi = '',
    this.deptJa = '',
    this.deptEn = '',
    this.branch = 'HN',
    this.type = 'spot',
    this.vehicleId = '',
    this.driverId = '',
    this.reqCarSeats = 7,
    this.routeVi = '',
    this.routeJa = '',
    this.routeEn = '',
    this.mapsUrl = '',
    this.flightInfo = '',
    this.paymentType = 'invoice',
    this.paymentNoteVi = 'Công nợ',
    this.paymentNoteJa = '請求書払い',
    this.paymentNoteEn = 'Corporate Invoice',
    this.colorState = 'green',
    this.mailSent = false,
    this.monthlyOff = false,
    this.kmToday = 0,
    this.limitKm = 100,
    this.status = 'confirmed',
    this.tripStep = 'waiting',
    this.actualPickupTime = '',
    this.actualDropoffTime = '',
    this.actualPickupLocation = '',
    this.actualDropoffLocation = '',
    this.odoStartKm = 0,
    this.odoEndKm = 0,
    this.fromCustomerRequest = false,
    this.userId = '',
    this.guestPhone = '',
  });

  final String id;
  final String bookingNo;
  final String date;
  final String endDate;
  final String start;
  final String end;
  final String cusId;
  final String passenger;
  final String deptVi;
  final String deptJa;
  final String deptEn;
  final String branch;
  final String type; // 'fixed' | 'shared' | 'spot'
  final String vehicleId;
  final String driverId;
  final int reqCarSeats;
  final String routeVi;
  final String routeJa;
  final String routeEn;
  final String mapsUrl;
  final String flightInfo;
  final String paymentType;
  final String paymentNoteVi;
  final String paymentNoteJa;
  final String paymentNoteEn;
  final String colorState;
  final bool mailSent;
  final bool monthlyOff;
  final double kmToday;
  final int limitKm;
  final String status;
  final String tripStep;
  final String actualPickupTime;
  final String actualDropoffTime;
  final String actualPickupLocation;
  final String actualDropoffLocation;
  final int odoStartKm;
  final int odoEndKm;
  final bool fromCustomerRequest;
  final String userId;
  final String guestPhone;

  static int? parseHhMmToMinutes(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return null;
    final parts = clean.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return h * 60 + m;
  }

  static String shortHhMm(String raw) {
    final clean = raw.trim();
    return clean.length >= 5 ? clean.substring(0, 5) : clean;
  }

  bool get hasActualPickup => parseHhMmToMinutes(actualPickupTime) != null;
  bool get hasActualDropoff => parseHhMmToMinutes(actualDropoffTime) != null;
  bool get hasAnyActualTime => hasActualPickup || hasActualDropoff;

  double get effectiveKm =>
      (odoEndKm >= odoStartKm && odoEndKm > 0 && odoStartKm > 0)
          ? (odoEndKm - odoStartKm).toDouble()
          : kmToday;

  String deptFor(AppLang lang) => bi(lang, deptVi, deptJa, deptEn);
  String routeFor(AppLang lang) => bi(lang, routeVi, routeJa, routeEn);
  String paymentNoteFor(AppLang lang) =>
      bi(lang, paymentNoteVi, paymentNoteJa, paymentNoteEn);

  Booking copyWith({
    String? status,
    String? tripStep,
    bool? monthlyOff,
    bool? fromCustomerRequest,
    String? vehicleId,
    String? driverId,
    String? guestPhone,
    String? actualPickupTime,
    String? actualDropoffTime,
    String? actualPickupLocation,
    String? actualDropoffLocation,
    int? odoStartKm,
    int? odoEndKm,
  }) {
    return Booking(
      id: id,
      bookingNo: bookingNo,
      date: date,
      endDate: endDate,
      start: start,
      end: end,
      cusId: cusId,
      passenger: passenger,
      deptVi: deptVi,
      deptJa: deptJa,
      deptEn: deptEn,
      branch: branch,
      type: type,
      vehicleId: vehicleId ?? this.vehicleId,
      driverId: driverId ?? this.driverId,
      reqCarSeats: reqCarSeats,
      routeVi: routeVi,
      routeJa: routeJa,
      routeEn: routeEn,
      mapsUrl: mapsUrl,
      flightInfo: flightInfo,
      paymentType: paymentType,
      paymentNoteVi: paymentNoteVi,
      paymentNoteJa: paymentNoteJa,
      paymentNoteEn: paymentNoteEn,
      colorState: colorState,
      mailSent: mailSent,
      monthlyOff: monthlyOff ?? this.monthlyOff,
      kmToday: kmToday,
      limitKm: limitKm,
      status: status ?? this.status,
      tripStep: tripStep ?? this.tripStep,
      actualPickupTime: actualPickupTime ?? this.actualPickupTime,
      actualDropoffTime: actualDropoffTime ?? this.actualDropoffTime,
      actualPickupLocation: actualPickupLocation ?? this.actualPickupLocation,
      actualDropoffLocation:
          actualDropoffLocation ?? this.actualDropoffLocation,
      odoStartKm: odoStartKm ?? this.odoStartKm,
      odoEndKm: odoEndKm ?? this.odoEndKm,
      fromCustomerRequest: fromCustomerRequest ?? this.fromCustomerRequest,
      userId: userId,
      guestPhone: guestPhone ?? this.guestPhone,
    );
  }

  factory Booking.fromJson(Map<String, dynamic> json) {
    return Booking(
      id: (json['id'] ?? '').toString(),
      bookingNo: (json['bookingNo'] ?? '').toString(),
      date: (json['date'] ?? '').toString(),
      endDate: (json['endDate'] ?? json['date'] ?? '').toString(),
      start: (json['start'] ?? '').toString(),
      end: (json['end'] ?? '').toString(),
      cusId: (json['cusId'] ?? '').toString(),
      passenger: (json['passenger'] ?? '').toString(),
      deptVi: (json['dept_vi'] ?? '').toString(),
      deptJa: (json['dept_ja'] ?? '').toString(),
      deptEn: (json['dept_en'] ?? '').toString(),
      branch: (json['branch'] ?? 'HN').toString(),
      type: (json['type'] ?? 'spot').toString(),
      vehicleId: (json['vehicleId'] ?? '').toString(),
      driverId: (json['driverId'] ?? '').toString(),
      reqCarSeats: (json['reqCarSeats'] as num?)?.toInt() ?? 7,
      routeVi: (json['route_vi'] ?? '').toString(),
      routeJa: (json['route_ja'] ?? '').toString(),
      routeEn: (json['route_en'] ?? '').toString(),
      mapsUrl: (json['mapsUrl'] ?? '').toString(),
      flightInfo: (json['flightInfo'] ?? '').toString(),
      paymentType: (json['paymentType'] ?? 'invoice').toString(),
      paymentNoteVi: (json['paymentNote_vi'] ?? 'Công nợ').toString(),
      paymentNoteJa: (json['paymentNote_ja'] ?? '請求書払い').toString(),
      paymentNoteEn:
          (json['paymentNote_en'] ?? 'Corporate Invoice').toString(),
      colorState: (json['colorState'] ?? 'green').toString(),
      mailSent: json['mailSent'] == true,
      monthlyOff: json['monthlyOff'] == true,
      kmToday: (json['kmToday'] as num?)?.toDouble() ?? 0,
      limitKm: (json['limitKm'] as num?)?.toInt() ?? 100,
      status: (json['status'] ?? 'confirmed').toString(),
      tripStep: (json['tripStep'] ?? 'waiting').toString(),
      actualPickupTime:
          (json['actualPickupTime'] ?? json['actual_pickup_time'] ?? '')
              .toString(),
      actualDropoffTime:
          (json['actualDropoffTime'] ?? json['actual_dropoff_time'] ?? '')
              .toString(),
      actualPickupLocation:
          (json['actualPickupLocation'] ?? json['actual_pickup_location'] ?? '')
              .toString(),
      actualDropoffLocation: (json['actualDropoffLocation'] ??
              json['actual_dropoff_location'] ??
              '')
          .toString(),
      odoStartKm:
          ((json['odoStartKm'] ?? json['odo_start_km']) as num?)?.toInt() ?? 0,
      odoEndKm:
          ((json['odoEndKm'] ?? json['odo_end_km']) as num?)?.toInt() ?? 0,
      fromCustomerRequest: json['fromCustomerRequest'] == true,
      userId: (json['userId'] ?? json['requester_account_id'] ?? '').toString(),
      guestPhone: (json['guestPhone'] ?? json['guest_phone'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'bookingNo': bookingNo,
        'date': date,
        'endDate': endDate,
        'start': start,
        'end': end,
        'cusId': cusId,
        'passenger': passenger,
        'dept_vi': deptVi,
        'dept_ja': deptJa,
        'dept_en': deptEn,
        'branch': branch,
        'type': type,
        'vehicleId': vehicleId,
        'driverId': driverId,
        'reqCarSeats': reqCarSeats,
        'route_vi': routeVi,
        'route_ja': routeJa,
        'route_en': routeEn,
        'mapsUrl': mapsUrl,
        'flightInfo': flightInfo,
        'paymentType': paymentType,
        'paymentNote_vi': paymentNoteVi,
        'paymentNote_ja': paymentNoteJa,
        'paymentNote_en': paymentNoteEn,
        'colorState': colorState,
        'mailSent': mailSent,
        'monthlyOff': monthlyOff,
        'kmToday': kmToday,
        'limitKm': limitKm,
        'status': status,
        'tripStep': tripStep,
        'actualPickupTime': actualPickupTime,
        'actualDropoffTime': actualDropoffTime,
        'actualPickupLocation': actualPickupLocation,
        'actualDropoffLocation': actualDropoffLocation,
        'odoStartKm': odoStartKm,
        'odoEndKm': odoEndKm,
        'fromCustomerRequest': fromCustomerRequest,
        'guestPhone': guestPhone,
      };
}

class SubReminder {
  const SubReminder({
    required this.id,
    required this.bookingId,
    required this.bookingNo,
    required this.passenger,
    required this.date,
    required this.start,
    required this.end,
    required this.sentAt,
  });

  final String id;
  final String bookingId;
  final String bookingNo;
  final String passenger;
  final String date;
  final String start;
  final String end;
  final String sentAt;

  factory SubReminder.fromJson(Map<String, dynamic> json) {
    return SubReminder(
      id: (json['id'] ?? '').toString(),
      bookingId: (json['bookingId'] ?? '').toString(),
      bookingNo: (json['bookingNo'] ?? '').toString(),
      passenger: (json['passenger'] ?? '').toString(),
      date: (json['date'] ?? '').toString(),
      start: (json['start'] ?? '').toString(),
      end: (json['end'] ?? '').toString(),
      sentAt: (json['sentAt'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'bookingId': bookingId,
        'bookingNo': bookingNo,
        'passenger': passenger,
        'date': date,
        'start': start,
        'end': end,
        'sentAt': sentAt,
      };
}
