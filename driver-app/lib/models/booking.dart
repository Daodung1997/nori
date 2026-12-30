import '../core/i18n/nori_i18n.dart';

enum TripStep {
  waiting('waiting', 0),
  pickup('pickup', 1),
  onboard('onboard', 2),
  done('done', 3);

  const TripStep(this.code, this.order);
  final String code;
  final int order;

  static TripStep fromCode(String? raw) {
    return TripStep.values.firstWhere(
      (s) => s.code == raw,
      orElse: () => TripStep.waiting,
    );
  }

  String badgeLabel(AppLang lang) {
    return switch (this) {
      TripStep.waiting =>
        NoriI18n.tr(lang, '⏳ Chưa đón', '⏳ 未迎車', '⏳ Not Picked Up'),
      TripStep.pickup =>
        NoriI18n.tr(lang, '🚗 Đang đi đón', '🚗 迎車中', '🚗 En Route'),
      TripStep.onboard =>
        NoriI18n.tr(lang, '🧑‍💼 Khách trên xe', '🧑‍💼 乗車中', '🧑‍💼 On Board'),
      TripStep.done =>
        NoriI18n.tr(lang, '✅ Hoàn thành', '✅ 完了', '✅ Completed'),
    };
  }
}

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
    this.userId = '',
    this.deptVi = '',
    this.deptJa = '',
    this.deptEn = '',
    this.branch = 'HN',
    this.type = 'fixed',
    this.vehicleId = '',
    this.driverId = '',
    this.routeVi = '',
    this.routeJa = '',
    this.routeEn = '',
    this.mapsUrl = '',
    this.flightInfo = '',
    this.paymentType = 'invoice',
    this.paymentNoteVi = 'Công nợ',
    this.paymentNoteJa = '請求書払い',
    this.paymentNoteEn = 'Corporate Invoice',
    this.reqLang = '',
    this.colorState = 'green',
    this.mailSent = true,
    this.monthlyOff = false,
    this.isWalkIn = false,
    this.guestPhone = '',
    this.kmToday = 0,
    this.limitKm = 100,
    this.status = 'confirmed',
    this.tripStep = TripStep.waiting,
    this.actualPickupTime = '',
    this.actualDropoffTime = '',
    this.actualPickupLocation = '',
    this.actualDropoffLocation = '',
    this.odoStartKm = 0,
    this.odoEndKm = 0,
    this.parkingTollFeeVnd = 0,
    this.acvAirportFeeVnd = 0,
    this.vetcExVatVnd = 0,
  });

  final String id;
  final String bookingNo;
  final String date;
  final String endDate;
  final String start;
  final String end;
  final String cusId;
  final String passenger;
  final String userId;
  final String deptVi;
  final String deptJa;
  final String deptEn;
  final String branch;
  final String type;
  final String vehicleId;
  final String driverId;
  final String routeVi;
  final String routeJa;
  final String routeEn;
  final String mapsUrl;
  final String flightInfo;
  final String paymentType;
  final String paymentNoteVi;
  final String paymentNoteJa;
  final String paymentNoteEn;
  final String reqLang;
  final String colorState;
  final bool mailSent;
  final bool monthlyOff;
  final bool isWalkIn;
  final String guestPhone;
  final double kmToday;
  final int limitKm;
  final String status;
  final TripStep tripStep;
  final String actualPickupTime;
  final String actualDropoffTime;
  final String actualPickupLocation;
  final String actualDropoffLocation;
  final int odoStartKm;
  final int odoEndKm;
  final int parkingTollFeeVnd;
  final int acvAirportFeeVnd;
  final int vetcExVatVnd;

  bool get isCashPayment => paymentType == 'cash';
  bool get hasAirportInfo => flightInfo.trim().isNotEmpty;

  bool get hasRecordedOdoPair =>
      odoStartKm > 0 && odoEndKm >= odoStartKm && odoEndKm > 0;

  int get recordedOdoDeltaKm =>
      hasRecordedOdoPair ? (odoEndKm - odoStartKm) : 0;

  double get effectiveKm =>
      hasRecordedOdoPair ? recordedOdoDeltaKm.toDouble() : kmToday;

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

  String get pickupStopGuess {
    if (actualPickupLocation.trim().isNotEmpty) {
      return actualPickupLocation.trim();
    }
    final parts = routeVi
        .split(RegExp(r'\s*(?:→|->|↔)\s*'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return parts.isNotEmpty ? parts.first : 'Điểm đón khách';
  }

  String get dropoffStopGuess {
    if (actualDropoffLocation.trim().isNotEmpty) {
      return actualDropoffLocation.trim();
    }
    final parts = routeVi
        .split(RegExp(r'\s*(?:→|->|↔)\s*'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return parts.length >= 2 ? parts.last : (routeVi.isNotEmpty ? routeVi : 'Điểm trả khách');
  }

  String dept(AppLang lang) => NoriI18n.tr(lang, deptVi, deptJa, deptEn);
  String route(AppLang lang) => NoriI18n.tr(lang, routeVi, routeJa, routeEn);
  String paymentNote(AppLang lang) =>
      NoriI18n.tr(lang, paymentNoteVi, paymentNoteJa, paymentNoteEn);

  String resolvedMapsUrl() {
    if (mapsUrl.trim().isNotEmpty) return mapsUrl.trim();
    final q = Uri.encodeComponent(routeVi.isNotEmpty ? routeVi : 'Hanoi');
    return 'https://maps.google.com/?q=$q';
  }

  Booking copyWith({
    TripStep? tripStep,
    double? kmToday,
    String? vehicleId,
    String? driverId,
    String? status,
    String? routeVi,
    String? routeJa,
    String? routeEn,
    String? mapsUrl,
    String? actualPickupTime,
    String? actualDropoffTime,
    String? actualPickupLocation,
    String? actualDropoffLocation,
    int? odoStartKm,
    int? odoEndKm,
    int? parkingTollFeeVnd,
    int? acvAirportFeeVnd,
    int? vetcExVatVnd,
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
      routeVi: routeVi ?? this.routeVi,
      routeJa: routeJa ?? this.routeJa,
      routeEn: routeEn ?? this.routeEn,
      mapsUrl: mapsUrl ?? this.mapsUrl,
      flightInfo: flightInfo,
      paymentType: paymentType,
      paymentNoteVi: paymentNoteVi,
      paymentNoteJa: paymentNoteJa,
      paymentNoteEn: paymentNoteEn,
      reqLang: reqLang,
      colorState: colorState,
      mailSent: mailSent,
      monthlyOff: monthlyOff,
      isWalkIn: isWalkIn,
      guestPhone: guestPhone,
      kmToday: kmToday ?? this.kmToday,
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
      parkingTollFeeVnd: parkingTollFeeVnd ?? this.parkingTollFeeVnd,
      acvAirportFeeVnd: acvAirportFeeVnd ?? this.acvAirportFeeVnd,
      vetcExVatVnd: vetcExVatVnd ?? this.vetcExVatVnd,
    );
  }

  factory Booking.fromJson(Map<String, dynamic> json) {
    return Booking(
      id: json['id'] as String? ?? '',
      bookingNo: json['bookingNo'] as String? ?? '',
      date: json['date'] as String? ?? '',
      endDate: json['endDate'] as String? ?? '',
      start: json['start'] as String? ?? '',
      end: json['end'] as String? ?? '',
      cusId: json['cusId'] as String? ?? '',
      passenger: json['passenger'] as String? ?? '',
      userId:
          (json['userId'] ?? json['requester_account_id'] ?? '').toString(),
      deptVi: json['dept_vi'] as String? ?? '',
      deptJa: json['dept_ja'] as String? ?? '',
      deptEn: json['dept_en'] as String? ?? '',
      branch: json['branch'] as String? ?? 'HN',
      type: json['type'] as String? ?? 'fixed',
      vehicleId: json['vehicleId'] as String? ?? '',
      driverId: json['driverId'] as String? ?? '',
      routeVi: json['route_vi'] as String? ?? '',
      routeJa: json['route_ja'] as String? ?? '',
      routeEn: json['route_en'] as String? ?? '',
      mapsUrl: json['mapsUrl'] as String? ?? '',
      flightInfo: json['flightInfo'] as String? ?? '',
      paymentType: json['paymentType'] as String? ?? 'invoice',
      paymentNoteVi: json['paymentNote_vi'] as String? ?? 'Công nợ',
      paymentNoteJa: json['paymentNote_ja'] as String? ?? '請求書払い',
      paymentNoteEn: json['paymentNote_en'] as String? ?? 'Corporate Invoice',
      reqLang: json['reqLang'] as String? ?? '',
      colorState: json['colorState'] as String? ?? 'green',
      mailSent: json['mailSent'] as bool? ?? true,
      monthlyOff: json['monthlyOff'] as bool? ?? false,
      isWalkIn: json['isWalkIn'] as bool? ?? false,
      guestPhone: (json['guestPhone'] ?? json['guest_phone'] ?? '').toString(),
      kmToday: (json['kmToday'] as num?)?.toDouble() ?? 0,
      limitKm: (json['limitKm'] as num?)?.toInt() ?? 100,
      status: json['status'] as String? ?? 'confirmed',
      tripStep: TripStep.fromCode(json['tripStep'] as String?),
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
      parkingTollFeeVnd: ((json['parkingTollFeeVnd'] ??
                  json['parking_toll_fee_vnd']) as num?)
              ?.toInt() ??
          0,
      acvAirportFeeVnd: ((json['acvAirportFeeVnd'] ??
                  json['acv_airport_fee_vnd']) as num?)
              ?.toInt() ??
          0,
      vetcExVatVnd:
          ((json['vetcExVatVnd'] ?? json['vetc_ex_vat_vnd']) as num?)
                  ?.toInt() ??
              0,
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
        'userId': userId,
        'dept_vi': deptVi,
        'dept_ja': deptJa,
        'dept_en': deptEn,
        'branch': branch,
        'type': type,
        'vehicleId': vehicleId,
        'driverId': driverId,
        'route_vi': routeVi,
        'route_ja': routeJa,
        'route_en': routeEn,
        'mapsUrl': mapsUrl,
        'flightInfo': flightInfo,
        'paymentType': paymentType,
        'paymentNote_vi': paymentNoteVi,
        'paymentNote_ja': paymentNoteJa,
        'paymentNote_en': paymentNoteEn,
        'reqLang': reqLang,
        'colorState': colorState,
        'mailSent': mailSent,
        'monthlyOff': monthlyOff,
        'isWalkIn': isWalkIn,
        'guestPhone': guestPhone,
        'kmToday': kmToday,
        'limitKm': limitKm,
        'status': status,
        'tripStep': tripStep.code,
        'actualPickupTime': actualPickupTime,
        'actualDropoffTime': actualDropoffTime,
        'actualPickupLocation': actualPickupLocation,
        'actualDropoffLocation': actualDropoffLocation,
        'odoStartKm': odoStartKm,
        'odoEndKm': odoEndKm,
        'parkingTollFeeVnd': parkingTollFeeVnd,
        'acvAirportFeeVnd': acvAirportFeeVnd,
        'vetcExVatVnd': vetcExVatVnd,
      };
}
