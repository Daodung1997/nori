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
      TripStep.waiting => NoriI18n.tr(lang, 'Chờ đón', '待機中', 'Waiting'),
      TripStep.pickup => NoriI18n.tr(lang, 'Đang đón', '迎車中', 'En Route'),
      TripStep.onboard =>
        NoriI18n.tr(lang, 'Khách trên xe', '乗車中', 'On Board'),
      TripStep.done => NoriI18n.tr(lang, 'Hoàn thành', '完了', 'Completed'),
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

  bool get isCashPayment => paymentType == 'cash';
  bool get hasAirportInfo => flightInfo.trim().isNotEmpty;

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
      };
}
