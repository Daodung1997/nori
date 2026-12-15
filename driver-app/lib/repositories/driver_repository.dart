import '../models/nori_models.dart';

class DriverSeedSnapshot {
  const DriverSeedSnapshot({
    required this.vehicles,
    required this.drivers,
    required this.contracts,
    required this.bookings,
    required this.mileageLogs,
    required this.chatRooms,
    required this.chatMessages,
    this.appNotifications = const <AppNotificationItem>[],
  });

  final List<Vehicle> vehicles;
  final List<Driver> drivers;
  final List<CustomerContract> contracts;
  final List<Booking> bookings;
  final List<MileageLog> mileageLogs;
  final List<ChatRoom> chatRooms;
  final List<ChatMessage> chatMessages;
  final List<AppNotificationItem> appNotifications;

  static List<T> _parseList<T>(
    dynamic raw,
    T Function(Map<String, dynamic>) mapper,
  ) {
    if (raw is! List) return <T>[];
    return raw
        .whereType<Map>()
        .map((m) => mapper(Map<String, dynamic>.from(m)))
        .toList();
  }

  factory DriverSeedSnapshot.fromBootstrapJson(Map<String, dynamic> json) {
    return DriverSeedSnapshot(
      vehicles: _parseList(json['vehicles'], Vehicle.fromJson),
      drivers: _parseList(json['drivers'], Driver.fromJson),
      contracts: _parseList(
        json['contracts'] ?? json['customers'],
        CustomerContract.fromJson,
      ),
      bookings: _parseList(json['bookings'], Booking.fromJson),
      mileageLogs: _parseList(json['mileageLogs'], MileageLog.fromJson),
      chatRooms: _parseList(json['chatRooms'], ChatRoom.fromJson),
      chatMessages: _parseList(json['chatMessages'], ChatMessage.fromJson),
      appNotifications: _parseList(
        json['appNotifications'],
        AppNotificationItem.fromJson,
      ),
    );
  }
}

/// Abstract repository interface ready to swap `MockDriverRepository`
/// with a real REST/HTTP implementation later without touching UI screens.
abstract class DriverRepository {
  DriverSeedSnapshot loadInitialSnapshot();
  DriverSeedSnapshot resetDemoData();

  Future<Driver?> authenticateDriver({
    required String identifier,
    required String password,
    required List<Driver> currentDrivers,
  });

  Future<bool> sendPasswordResetOtp(String email);

  bool verifyOtpCode(String otp);
}

class MockDriverRepository implements DriverRepository {
  static String _normPhone(String raw) =>
      raw.replaceAll(RegExp(r'[\s\-().]'), '').trim();

  static String _normEmail(String raw) => raw.trim().toLowerCase();

  @override
  DriverSeedSnapshot loadInitialSnapshot() => _buildSeed();

  @override
  DriverSeedSnapshot resetDemoData() => _buildSeed();

  @override
  Future<Driver?> authenticateDriver({
    required String identifier,
    required String password,
    required List<Driver> currentDrivers,
  }) async {
    final cleanId = identifier.trim();
    final isEmail = cleanId.contains('@');
    final normP = _normPhone(cleanId);
    final normE = _normEmail(cleanId);

    Driver? matched;
    for (final d in currentDrivers) {
      if (isEmail) {
        final emails = [d.email, ...d.emailAliases].map(_normEmail);
        if (emails.contains(normE)) {
          matched = d;
          break;
        }
      } else {
        final phones = [d.phone, ...d.phoneAliases].map(_normPhone);
        if (phones.contains(normP)) {
          matched = d;
          break;
        }
      }
    }

    if (matched == null) return null;
    final customPw = matched.password;
    final pwOk = customPw != null && customPw.isNotEmpty
        ? password == customPw
        : (password == 'Nori2026' || password == 'Nori@2026');
    return pwOk ? matched : null;
  }

  @override
  Future<bool> sendPasswordResetOtp(String email) async {
    return email.contains('@');
  }

  @override
  bool verifyOtpCode(String otp) {
    final trimmed = otp.trim();
    return trimmed == '123456' || trimmed == '682419';
  }

  DriverSeedSnapshot _buildSeed() {
    final vehicles = <Vehicle>[
      const Vehicle(
        id: 'V01',
        plate: '29LD-321.10',
        model: 'Toyota Camry 2.5Q (2023)',
        seats: 5,
        minLicense: 'B2',
        branch: 'HN',
        odo: 45200,
        colorVi: 'Đen',
        colorJa: 'ブラック',
        colorEn: 'Black',
      ),
      const Vehicle(
        id: 'V02',
        plate: '29E-897.27',
        model: 'Toyota Innova Cross (2026)',
        seats: 7,
        minLicense: 'B2',
        branch: 'HN',
        odo: 31800,
        colorVi: 'Trắng',
        colorJa: 'パールホワイト',
        colorEn: 'Pearl White',
      ),
      const Vehicle(
        id: 'V03',
        plate: '29LD-322.04',
        model: 'Toyota Fortuner (2023)',
        seats: 7,
        minLicense: 'B2',
        branch: 'HN',
        odo: 28450,
        idleDays: 1,
        maint: 'Repair',
        maintPeriods: [
          MaintenancePeriod(
            id: 'MT-01',
            from: '2026-12-07',
            to: '2026-12-09',
            type: 'Repair',
            note: 'Brake & oil service',
          ),
        ],
        colorVi: 'Đen',
        colorJa: 'ブラック',
        colorEn: 'Black',
      ),
      const Vehicle(
        id: 'V04',
        plate: '29LD-320.00',
        model: 'Ford Transit VIP 10-seat (2022)',
        seats: 10,
        minLicense: 'D',
        branch: 'HN',
        odo: 14900,
        idleDays: 1,
        colorVi: 'Bạc',
        colorJa: 'シルバー',
        colorEn: 'Silver',
      ),
      const Vehicle(
        id: 'V05',
        plate: '29K-098.73',
        model: 'Toyota Hiace 16-seat (2014)',
        seats: 16,
        minLicense: 'D',
        branch: 'HN',
        odo: 68200,
        idleDays: 6,
        maintPeriods: [
          MaintenancePeriod(
            id: 'MT-02',
            from: '2026-12-15',
            to: '2026-12-15',
            type: 'Registry',
            note: 'Periodic inspection',
          ),
        ],
        colorVi: 'Bạc',
        colorJa: 'シルバー',
        colorEn: 'Silver',
      ),
      const Vehicle(
        id: 'V06',
        plate: '29H-967.44',
        model: 'Toyota Innova (2020)',
        seats: 7,
        minLicense: 'B2',
        branch: 'HP',
        odo: 41300,
        colorVi: 'Bạc',
        colorJa: 'シルバー',
        colorEn: 'Silver',
      ),
      const Vehicle(
        id: 'V07',
        plate: '29K-098.60',
        model: 'THACO County 29-seat (2024)',
        seats: 29,
        minLicense: 'E',
        branch: 'JS',
        odo: 52100,
        colorVi: 'Trắng - Xanh',
        colorJa: 'ホワイト',
        colorEn: 'White-Blue',
      ),
      const Vehicle(
        id: 'V08',
        plate: '29K-034.07',
        model: 'Toyota Innova Cross (2026)',
        seats: 7,
        minLicense: 'B2',
        branch: 'HN',
        odo: 8400,
        idleDays: 5,
        colorVi: 'Trắng',
        colorJa: 'ホワイト',
        colorEn: 'White',
      ),
    ];

    final drivers = <Driver>[
      const Driver(
        id: 'D01',
        name: 'Nguyễn Văn Hùng',
        license: 'B2',
        langs: ['VI', 'EN', 'JA'],
        branch: 'HN',
        phone: '0912345678',
        phoneAliases: ['0912345001'],
        email: 'hung.driver@nori-car.vn',
        emailAliases: ['hung.drv@nori.vn'],
        rating: '4.9',
        appLang: 'vi',
        defaultVeh: 'V01',
        todayVeh: 'V01',
        expVi: '8 năm · Chuyên khách Nhật VIP',
        expJa: '経験8年・日系VIP専属',
        expEn: '8 yrs · Japanese VIP Specialist',
      ),
      const Driver(
        id: 'D02',
        name: 'Phó Đức Trung',
        license: 'B2',
        langs: ['VI'],
        branch: 'HN',
        phone: '0913456789',
        email: 'trung.driver@nori-car.vn',
        rating: '4.8',
        appLang: 'vi',
        defaultVeh: 'V02',
        todayVeh: 'V02',
        leaves: [
          DriverLeave(
            id: 'LV-02',
            from: '2026-12-12',
            to: '2026-12-13',
            type: 'personal',
            note: 'Việc gia đình / Family',
          ),
        ],
        expVi: '6 năm · Đưa đón khối doanh nghiệp',
        expJa: '経験6年・法人送迎担当',
        expEn: '6 yrs · Corporate Service',
      ),
      const Driver(
        id: 'D03',
        name: 'Trần Quốc Bảo',
        license: 'B2',
        langs: ['VI', 'EN'],
        branch: 'HN',
        phone: '0914567890',
        email: 'bao.driver@nori-car.vn',
        rating: '4.8',
        appLang: 'vi',
        defaultVeh: 'V03',
        todayVeh: 'V03',
        leaves: [
          DriverLeave(
            id: 'LV-01',
            from: '2026-12-07',
            to: '2026-12-10',
            type: 'annual',
            note: 'Nghỉ phép năm 4 ngày / 4-day Annual Leave',
          ),
        ],
        expVi: '5 năm · Đưa đón chuyên gia',
        expJa: '経験5年・駐在員送迎担当',
        expEn: '5 yrs · Expat Chauffeur',
      ),
      const Driver(
        id: 'D04',
        name: 'Nguyễn Hữu Quang',
        license: 'D',
        langs: ['VI', 'EN'],
        branch: 'HN',
        phone: '0915678901',
        email: 'quang.driver@nori-car.vn',
        rating: '4.9',
        appLang: 'vi',
        defaultVeh: 'V04',
        todayVeh: 'V04',
        expVi: '7 năm · Chuyên xe 10–16 chỗ VIP',
        expJa: '経験7年・VIPワゴン担当',
        expEn: '7 yrs · VIP Van Specialist',
      ),
      const Driver(
        id: 'D05',
        name: 'Nguyễn Minh Quân',
        license: 'D',
        langs: ['VI'],
        branch: 'HN',
        phone: '0916789012',
        email: 'quan.driver@nori-car.vn',
        rating: '4.7',
        appLang: 'vi',
        defaultVeh: 'V05',
        todayVeh: 'V05',
        expVi: '6 năm · Đưa đón đoàn & Sân bay',
        expJa: '経験6年・団体・空港送迎担当',
        expEn: '6 yrs · Group & Airport Service',
      ),
      const Driver(
        id: 'D06',
        name: 'Nguyễn Quyết Chiến',
        license: 'D2',
        langs: ['VI', 'EN'],
        branch: 'HP',
        phone: '0917890123',
        email: 'chien.hp@nori-car.vn',
        rating: '4.9',
        appLang: 'vi',
        defaultVeh: 'V06',
        todayVeh: 'V06',
        expVi: '8 năm · Tuyến Nội Bài ↔ Hải Phòng',
        expJa: '経験8年・ハイフォン・空港送迎',
        expEn: '8 yrs · Noi Bai ↔ Hai Phong Route',
      ),
      const Driver(
        id: 'D07',
        name: 'Đỗ Duy Tưởng',
        license: 'E',
        langs: ['VI', 'JA', 'EN'],
        branch: 'JS',
        phone: '0918901234',
        email: 'tuong.js@nori-car.vn',
        rating: '4.8',
        appLang: 'ja',
        defaultVeh: 'V07',
        todayVeh: 'V07',
        expVi: '9 năm · Tiếng Nhật N3 · Xe Bus 29–34 chỗ',
        expJa: '経験9年・日本語N3・29〜34席バス',
        expEn: '9 yrs · JLPT N3 · 29–34 Seat Bus',
      ),
      const Driver(
        id: 'D08',
        name: 'Lê Thành Long',
        license: 'B2',
        langs: ['VI', 'EN', 'JA'],
        branch: 'HN',
        phone: '0919001122',
        email: 'long.bu@nori-car.vn',
        rating: '4.8',
        appLang: 'en',
        expVi: '5 năm · Tài xế tăng cường đa tuyến',
        expJa: '経験5年・フリー応援ドライバー',
        expEn: '5 yrs · Flexible Relief Driver',
      ),
    ];

    final contracts = <CustomerContract>[
      const CustomerContract(
        id: 'C01',
        code: 'SAKURA-VN',
        name: 'Sakura Electronics VN — Tanaka Kenji',
        model: 'fixed',
        contractStart: '2026-01-01',
        contractEnd: '2026-12-31',
        weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'],
        fixedStart: '07:30',
        fixedEnd: '17:30',
        modelVi: 'Thuê tháng · Xe riêng cố định',
        modelJa: '月極・専属固定',
        modelEn: 'Monthly · Dedicated Car',
        fixedScheduleVi: 'Đào Tấn ↔ KCN Thăng Long',
        fixedScheduleJa: 'ダオタン ↔ タンロン工業団地',
        fixedScheduleEn: 'Dao Tan ↔ Thang Long IP',
        pairDriver: 'D01',
        limitKm: 100,
        overRate: 15000,
        contractNote: 'Đã bao gồm phí cầu đường nội thành, chưa gồm VAT.',
        notesVi:
            '1. Giữ điều hòa 25°C, tránh hướng gió lạnh trực tiếp.\n2. Mở cửa sau bên trái, chuẩn bị sẵn nước suối nhiệt độ phòng.\n3. Ưu tiên đi cầu Nhật Tân, hạn chế phanh gấp.',
        notesJa:
            '1. エアコンは25℃設定（冷風の直当て厳禁）。\n2. 後部左ドアを開閉し、常温のミネラルウォーターを常備。\n3. ニャッタン橋ルート優先、急ブレーキ厳禁。',
        notesEn:
            '1. Keep A/C at 25°C (avoid blowing cold air directly).\n2. Open rear-left door and keep room-temp bottled water ready.\n3. Prefer Nhat Tan Bridge route; avoid sudden braking.',
      ),
      const CustomerContract(
        id: 'C02',
        code: 'SAKURA-VN',
        name: 'Sakura Electronics VN — Xe chung khối Văn phòng',
        model: 'shared',
        contractStart: '2026-06-01',
        contractEnd: '2027-05-31',
        weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'],
        fixedStart: '08:00',
        fixedEnd: '17:30',
        modelVi: 'Thuê tháng · Xe chung phòng ban',
        modelJa: '月極・部署共有',
        modelEn: 'Monthly · Shared Car',
        fixedScheduleVi: 'Đặt lịch theo chuyến cho các phòng ban',
        fixedScheduleJa: '各部署からの事前予約制',
        fixedScheduleEn: 'Advance trip booking across departments',
        pairDriver: 'D02',
        limitKm: 120,
        overRate: 14000,
        notesVi:
            '1. Xác nhận tên nhân viên và phòng ban trước khi khởi hành.\n2. Nhắc khách kiểm tra chỉ số ODO khi đi công tác ngoại tỉnh.',
        notesJa:
            '1. 乗車時に社員名と所属部署を確認すること。\n2. 省外移動時はメーター確認を徹底すること。',
        notesEn:
            '1. Confirm employee name & department before departure.\n2. Remind passenger to check ODO on out-of-province trips.',
      ),
      const CustomerContract(
        id: 'C03',
        code: 'KEIHIN-VN',
        name: 'Keihin Logistics VN — Sato Hiroshi',
        model: 'fixed',
        contractStart: '2025-11-01',
        contractEnd: '2027-10-31',
        weekdays: ['mon', 'tue', 'wed', 'thu', 'fri', 'sat'],
        fixedStart: '08:00',
        fixedEnd: '17:00',
        modelVi: 'Thuê tháng · Xe riêng cố định',
        modelJa: '月極・専属固定',
        modelEn: 'Monthly · Dedicated Car',
        fixedScheduleVi: 'Kim Mã ↔ KCN Quế Võ Bắc Ninh',
        fixedScheduleJa: 'キムマー ↔ クエヴォ工業団地',
        fixedScheduleEn: 'Kim Ma ↔ Que Vo IP Bac Ninh',
        pairDriver: 'D03',
        limitKm: 100,
        overRate: 15000,
        notesVi:
            '1. Khách thường họp điện thoại trên xe, giữ không gian yên tĩnh.\n2. Đón đúng 07:55 tại sảnh chính tòa nhà Lotte Center.',
        notesJa:
            '1. 車内で電話会議が多いため静粛を保つこと。\n2. 07:55厳守でロッテセンター正面ロビー待機。',
        notesEn:
            '1. Passenger takes frequent phone meetings — keep cabin quiet.\n2. Wait at Lotte Center main lobby sharply at 07:55.',
      ),
      const CustomerContract(
        id: 'C04',
        code: 'FJF-HP',
        name: 'FJF Hải Phòng — Đưa đón Sân bay Nội Bài',
        model: 'spot',
        modelVi: 'Thuê theo chuyến',
        modelJa: 'スポット利用',
        modelEn: 'Per-Trip Rental',
        fixedScheduleVi: 'Đưa đón theo lịch chuyến bay Nội Bài ↔ Hải Phòng',
        fixedScheduleJa: 'ノイバイ空港 ↔ ハイフォン送迎',
        fixedScheduleEn: 'Airport transfer Noi Bai ↔ Hai Phong',
        pairDriver: 'D06',
        limitKm: 150,
        overRate: 16000,
        notesVi:
            '1. Cầm bảng đón tên đoàn tại cổng A1 Nhà ga T2 Nội Bài.\n2. Hỗ trợ xếp hành lý lớn, đi cao tốc 5B Hà Nội – Hải Phòng.',
        notesJa:
            '1. ノイバイT2到着口A1でネームボード掲示。\n2. 大型荷物対応、ハノイ-ハイフォン高速5B号線利用。',
        notesEn:
            '1. Hold printed name board at Noi Bai T2 Gate A1.\n2. Assist with large luggage; take Expressway 5B Hanoi–Hai Phong.',
      ),
    ];

    final bookings = <Booking>[
      const Booking(
        id: 'BK-101',
        bookingNo: 'CT-2612-0001',
        date: '2026-12-07',
        endDate: '2026-12-07',
        start: '07:30',
        end: '11:30',
        cusId: 'C01',
        passenger: 'Tanaka Kenji',
        deptVi: 'Ban Giám đốc',
        deptJa: '経営企画室',
        deptEn: 'Executive Office',
        branch: 'HN',
        type: 'fixed',
        vehicleId: 'V01',
        driverId: 'D01',
        routeVi: 'Myrcella Đào Tấn → KCN Thăng Long',
        routeJa: 'ダオタン → タンロン工業団地',
        routeEn: 'Myrcella Dao Tan → Thang Long IP',
        mapsUrl: 'https://maps.google.com/?q=KCN+Thang+Long+Hanoi',
        paymentType: 'invoice',
        paymentNoteVi: 'Công nợ',
        paymentNoteJa: '請求書払い',
        paymentNoteEn: 'Corporate Invoice',
        kmToday: 62,
        limitKm: 100,
        status: 'confirmed',
        tripStep: TripStep.pickup,
      ),
      const Booking(
        id: 'BK-105',
        bookingNo: 'BK-2612-0003',
        date: '2026-12-07',
        endDate: '2026-12-07',
        start: '13:30',
        end: '16:30',
        cusId: 'C01',
        passenger: 'Mr. Arino',
        deptVi: 'Đón sân bay',
        deptJa: '空港送迎',
        deptEn: 'Airport Pickup',
        branch: 'HN',
        type: 'spot',
        vehicleId: 'V01',
        driverId: 'D01',
        routeVi: 'Sân bay Nội Bài T2 → Hotel Du Parc Hanoi',
        routeJa: 'ノイバイ空港T2 → ホテルデュパルク',
        routeEn: 'Noi Bai Airport T2 → Hotel Du Parc Hanoi',
        mapsUrl: 'https://maps.google.com/?q=Noi+Bai+International+Airport+T2',
        flightInfo: '✈️ JL751 · 14:15 · Bảng đón: Mr. ARINO',
        paymentType: 'cash',
        paymentNoteVi: 'Thu tiền mặt: 2,500,000 ₫',
        paymentNoteJa: '現金精算: 2,500,000 VND',
        paymentNoteEn: 'Cash: 2,500,000 VND',
        reqLang: 'EN',
        mailSent: false,
        kmToday: 66,
        limitKm: 100,
        status: 'confirmed',
        tripStep: TripStep.waiting,
      ),
      const Booking(
        id: 'BK-102',
        bookingNo: 'BK-2612-0001',
        date: '2026-12-07',
        endDate: '2026-12-07',
        start: '08:30',
        end: '11:00',
        cusId: 'C02',
        passenger: 'Nguyễn Hoàng Nam',
        deptVi: 'Phòng Kinh doanh',
        deptJa: '営業部',
        deptEn: 'Sales Dept',
        branch: 'HN',
        type: 'shared',
        vehicleId: 'V02',
        driverId: 'D02',
        routeVi: 'VP Kim Mã → KCN Đồng Văn III',
        routeJa: 'キムマーオフィス → ドンバンIII工業団地',
        routeEn: 'Kim Ma Office → Dong Van III IP',
        mapsUrl: 'https://maps.google.com/?q=KCN+Dong+Van+3',
        kmToday: 34,
        limitKm: 120,
        status: 'confirmed',
        tripStep: TripStep.done,
      ),
      const Booking(
        id: 'BK-103',
        bookingNo: 'CT-2612-0002',
        date: '2026-12-07',
        endDate: '2026-12-07',
        start: '08:00',
        end: '17:00',
        cusId: 'C03',
        passenger: 'Sato Hiroshi',
        deptVi: 'Giám đốc Nhà máy',
        deptJa: '工場長',
        deptEn: 'Factory Director',
        branch: 'HN',
        type: 'fixed',
        vehicleId: 'V03',
        driverId: 'D03',
        routeVi: 'Lotte Center → KCN Quế Võ Bắc Ninh',
        routeJa: 'ロッテセンター → クエヴォ工業団地',
        routeEn: 'Lotte Center → Que Vo IP Bac Ninh',
        mapsUrl: 'https://maps.google.com/?q=Lotte+Center+Hanoi',
        colorState: 'yellow',
        mailSent: false,
        kmToday: 0,
        limitKm: 100,
        status: 'need_sub',
        tripStep: TripStep.waiting,
      ),
      const Booking(
        id: 'BK-104',
        bookingNo: 'BK-2612-0002',
        date: '2026-12-07',
        endDate: '2026-12-07',
        start: '14:00',
        end: '16:30',
        cusId: 'C02',
        passenger: 'Lê Thu Trang',
        deptVi: 'Phòng Kỹ thuật',
        deptJa: '技術部',
        deptEn: 'Engineering Dept',
        branch: 'HN',
        type: 'shared',
        vehicleId: 'V02',
        driverId: 'D02',
        routeVi: 'VP Kim Mã → Khu Công nghệ cao Hòa Lạc',
        routeJa: 'キムマー → ホアラックハイテクパーク',
        routeEn: 'Kim Ma Office → Hoa Lac Hi-Tech Park',
        mapsUrl: 'https://maps.google.com/?q=Hoa+Lac+Hi-Tech+Park',
        colorState: 'yellow',
        mailSent: false,
        kmToday: 42,
        limitKm: 120,
        status: 'pending_corp',
        tripStep: TripStep.waiting,
      ),
      const Booking(
        id: 'BK-106',
        bookingNo: 'BK-2612-0004',
        date: '2026-12-07',
        endDate: '2026-12-07',
        start: '13:00',
        end: '18:00',
        cusId: 'C04',
        passenger: 'Đoàn FJF (3 khách)',
        deptVi: 'Chi nhánh Hải Phòng',
        deptJa: 'ハイフォン拠点',
        deptEn: 'Hai Phong Branch',
        branch: 'HP',
        type: 'spot',
        vehicleId: 'V06',
        driverId: 'D06',
        routeVi: 'Nội Bài T2 → Khách sạn AVANI Hải Phòng',
        routeJa: 'ノイバイ空港 → AVANIハイフォンホテル',
        routeEn: 'Noi Bai T2 → AVANI Hai Phong Hotel',
        mapsUrl: 'https://maps.google.com/?q=AVANI+Hai+Phong+Harbour+View',
        flightInfo: '✈️ VN311 · 13:45 · Bảng đón: ARAI / MURAKAMI / TANIGUCHI',
        paymentType: 'invoice',
        paymentNoteVi: 'Công nợ',
        paymentNoteJa: '請求書払い',
        paymentNoteEn: 'Corporate Invoice',
        reqLang: 'EN',
        kmToday: 118,
        limitKm: 150,
        status: 'confirmed',
        tripStep: TripStep.pickup,
      ),
      const Booking(
        id: 'BK-107',
        bookingNo: 'CT-2612-0003',
        date: '2026-12-08',
        endDate: '2026-12-09',
        start: '08:00',
        end: '17:00',
        cusId: 'C01',
        passenger: 'Tanaka Kenji',
        deptVi: 'Lịch cố định tháng',
        deptJa: '月極固定',
        deptEn: 'Monthly Schedule',
        branch: 'HN',
        type: 'fixed',
        vehicleId: 'V01',
        driverId: 'D01',
        routeVi: 'Myrcella Đào Tấn → KCN Thăng Long',
        routeJa: 'ダオタン → タンロン工業団地',
        routeEn: 'Myrcella Dao Tan → Thang Long IP',
        kmToday: 0,
        limitKm: 100,
        status: 'confirmed',
        tripStep: TripStep.waiting,
      ),
      const Booking(
        id: 'BK-108',
        bookingNo: 'CT-2612-0004',
        date: '2026-12-07',
        endDate: '2026-12-08',
        start: '07:00',
        end: '16:30',
        cusId: 'C04',
        passenger: 'Trường Quốc tế Nhật Bản',
        deptVi: 'Đội xe Bus trường Nhật',
        deptJa: '日本人学校バス',
        deptEn: 'Japanese School Bus',
        branch: 'JS',
        type: 'fixed',
        vehicleId: 'V07',
        driverId: 'D07',
        routeVi: 'Tuyến K — Mỹ Đình ↔ Trường Quốc tế Nhật Bản',
        routeJa: 'Kルート — ミーディン ↔ 日本人学校',
        routeEn: 'Route K — My Dinh ↔ Japanese International School',
        mapsUrl: 'https://maps.google.com/?q=Japanese+International+School+Hanoi',
        reqLang: 'JA',
        kmToday: 54,
        limitKm: 120,
        status: 'confirmed',
        tripStep: TripStep.pickup,
      ),
      const Booking(
        id: 'BK-109',
        bookingNo: 'BK-2612-0005',
        date: '2026-12-07',
        endDate: '2026-12-08',
        start: '09:00',
        end: '18:00',
        cusId: 'C04',
        passenger: 'OMORI KAISOTEN — Mr. Morita',
        deptVi: 'Đoàn công tác (2 ngày)',
        deptJa: '出張送迎（2日間）',
        deptEn: 'Business Trip (2 days)',
        branch: 'HN',
        type: 'spot',
        routeVi: 'Nội Bài T2 → Azumaya Linh Lang → KCN Thăng Long',
        routeJa: 'ノイバイ空港T2 → アズマヤ → タンロン工業団地',
        routeEn: 'Noi Bai T2 → Azumaya Linh Lang → Thang Long IP',
        mapsUrl: 'https://maps.google.com/?q=Azumaya+Hotel+Linh+Lang',
        flightInfo: '✈️ JL751 · 14:30 · Bảng đón: Mr. MORITA',
        paymentType: 'cash',
        paymentNoteVi: 'Thu tiền mặt: 2,500,000 ₫/ngày',
        paymentNoteJa: '現金精算: 2,500,000 VND/日',
        paymentNoteEn: 'Cash: 2,500,000 VND/day',
        reqLang: 'EN',
        colorState: 'yellow',
        mailSent: false,
        status: 'draft',
      ),
      const Booking(
        id: 'BK-110',
        bookingNo: 'BK-2612-0006',
        date: '2026-12-09',
        endDate: '2026-12-10',
        start: '07:30',
        end: '17:30',
        cusId: 'C04',
        passenger: 'DNP Vietnam — Đoàn 25 khách',
        deptVi: 'Giữ chỗ trước',
        deptJa: '事前仮予約',
        deptEn: 'Tentative Reservation',
        branch: 'JS',
        type: 'spot',
        routeVi: 'Đặt trước xe 29 chỗ — Lịch trình chi tiết cập nhật sau',
        routeJa: '29人乗りバス事前予約（詳細行程は後日確定）',
        routeEn: '29-seat bus reservation — Detailed itinerary to follow',
        reqLang: 'JA',
        colorState: 'keep',
        mailSent: false,
        limitKm: 150,
        status: 'draft',
      ),
    ];

    final mileageLogs = <MileageLog>[
      const MileageLog(
        id: 'ML-01',
        date: '2026-12-07',
        vehicleId: 'V01',
        driverId: 'D01',
        cusId: 'C01',
        gpsKm: 128,
        limitKm: 100,
        overRate: 15000,
        odoStart: 45200,
        odoEnd: 45328,
      ),
      const MileageLog(
        id: 'ML-02',
        date: '2026-12-07',
        vehicleId: 'V02',
        driverId: 'D02',
        cusId: 'C02',
        gpsKm: 76,
        limitKm: 120,
        overRate: 14000,
        odoStart: 31800,
        odoEnd: 31876,
      ),
      const MileageLog(
        id: 'ML-03',
        date: '2026-12-07',
        vehicleId: 'V06',
        driverId: 'D06',
        cusId: 'C04',
        gpsKm: 118,
        limitKm: 150,
        overRate: 16000,
        odoStart: 41300,
        odoEnd: 41418,
        settled: true,
      ),
      const MileageLog(
        id: 'ML-04',
        date: '2026-12-06',
        vehicleId: 'V01',
        driverId: 'D01',
        cusId: 'C01',
        gpsKm: 110,
        limitKm: 100,
        overRate: 15000,
        odoStart: 45090,
        odoEnd: 45200,
        settled: true,
      ),
    ];

    final chatRooms = <ChatRoom>[
      const ChatRoom(
        id: 'ROOM-TRIP-101',
        type: 'trip_group',
        bookingNo: 'CT-2612-0001',
        titleVi: 'CT-2612-0001 · Tanaka Kenji & Nguyễn Văn Hùng',
        titleJa: 'CT-2612-0001 · 田中健二様 & グエン・バン・フン',
        titleEn: 'CT-2612-0001 · Tanaka Kenji & Nguyen Van Hung',
        subVi: '07/12 · 29LD-321.10 · Hà Nội',
        subJa: '12/07 · 29LD-321.10 · ハノイ',
        subEn: '07/12 · 29LD-321.10 · Hanoi',
      ),
      const ChatRoom(
        id: 'ROOM-TRIP-105',
        type: 'trip_group',
        bookingNo: 'BK-2612-0003',
        titleVi: 'BK-2612-0003 · Mr. Arino & Nguyễn Văn Hùng',
        titleJa: 'BK-2612-0003 · Mr. Arino & グエン・バン・フン',
        titleEn: 'BK-2612-0003 · Mr. Arino & Nguyen Van Hung',
        subVi: '07/12 · 13:30 · Sân bay Nội Bài T2',
        subJa: '12/07 · 13:30 · ノイバイ空港T2',
        subEn: '07/12 · 13:30 · Noi Bai Airport T2',
      ),
      const ChatRoom(
        id: 'ROOM-DRV-ADMIN',
        type: 'drv_admin',
        bookingNo: '1550',
        titleVi: 'Điều hành NORI (Admin Dispatch)',
        titleJa: 'NORI配車デスク（管理者）',
        titleEn: 'NORI Admin Dispatch Desk',
        subVi: 'Kênh điều hành 1-1 riêng cho Tài xế',
        subJa: '運転手・配車デスク専用チャンネル',
        subEn: 'Direct 1-on-1 channel with Dispatch',
      ),
    ];

    final chatMessages = <ChatMessage>[
      const ChatMessage(
        id: 'CM-01',
        roomId: 'ROOM-TRIP-101',
        sender: 'cus',
        origLang: 'ja',
        time: '07:18',
        ja: 'おはようございます。今日は少し荷物が多いので、正面ロビーの前までお願いできますか？',
        vi: 'Chào buổi sáng. Hôm nay tôi có hơi nhiều hành lý nên nhờ anh chạy vào sát trước sảnh chính giúp nhé?',
        en: 'Good morning. I have extra luggage today — could you pull up right in front of the main lobby?',
      ),
      const ChatMessage(
        id: 'CM-02',
        roomId: 'ROOM-TRIP-101',
        sender: 'drv',
        origLang: 'vi',
        time: '07:19',
        vi: 'Dạ vâng anh Tanaka! Em đã mở sẵn cốp sau, còn khoảng 4 phút nữa xe tới sảnh chính ạ.',
        ja: 'かしこまりました、田中様！トランクを空けて準備しております。あと約4分で正面ロビーに到着いたします。',
        en: 'Sure thing, Mr. Tanaka! I have the trunk ready and will arrive at the main lobby in about 4 minutes.',
      ),
      const ChatMessage(
        id: 'CM-03',
        roomId: 'ROOM-TRIP-101',
        sender: 'admin',
        origLang: 'vi',
        time: '07:20',
        vi: 'Admin đã xác nhận lịch đón sáng nay 07:30 và ghi nhận tuyến cao tốc Nhật Tân. Chúc anh Tanaka chuyến đi thuận lợi!',
        ja: '管理者より今朝07:30の迎車とニャッタン橋ルートを確認いたしました。田中様、いってらっしゃいませ！',
        en: 'Admin confirmed this morning 07:30 pickup and Nhat Tan Bridge route. Have a smooth trip, Mr. Tanaka!',
      ),
      const ChatMessage(
        id: 'CM-04',
        roomId: 'ROOM-TRIP-101',
        sender: 'cus',
        origLang: 'ja',
        time: '07:21',
        ja: 'ありがとうございます。5分ほどで下に降ります。',
        vi: 'Cảm ơn anh. Khoảng 5 phút nữa tôi sẽ xuống dưới sảnh.',
        en: 'Thank you. I will come down to the lobby in about 5 minutes.',
      ),
      const ChatMessage(
        id: 'CM-07',
        roomId: 'ROOM-DRV-ADMIN',
        sender: 'drv',
        origLang: 'vi',
        time: '08:15',
        vi: 'Admin ơi, chiều nay chạy nối thêm chuyến sân bay #1565 lúc 13:30 khách trả tiền mặt 2,500,000₫ đúng không ạ?',
        ja: '管理者様、本日13:30の空港追加便#1565は現金回収2,500,000 VNDでよろしいでしょうか？',
        en: 'Hi Admin, for the afternoon airport multi-leg #1565 at 13:30, should I collect 2,500,000 VND in cash?',
      ),
      const ChatMessage(
        id: 'CM-08',
        roomId: 'ROOM-DRV-ADMIN',
        sender: 'admin',
        origLang: 'vi',
        time: '08:16',
        vi: 'Đúng rồi Hùng nhé, thu tiền mặt 2,500,000₫ và nhớ cầm bảng đón Mr. ARINO tại cổng A1 T2.',
        ja: 'はい、フンさん。現金2,500,000 VNDを回収し、T2到着口A1でMr. ARINOのボード掲示をお願いします。',
        en: 'Yes Hung, collect 2,500,000 VND cash and hold the Mr. ARINO name board at T2 Gate A1.',
      ),
      const ChatMessage(
        id: 'CM-09',
        roomId: 'ROOM-TRIP-105',
        sender: 'cus',
        origLang: 'en',
        time: '12:40',
        en: 'Hi driver, flight JL751 is on schedule. I will exit at Gate A1 around 14:15.',
        vi: 'Chào tài xế, chuyến bay JL751 đúng giờ. Tôi sẽ ra cổng A1 khoảng 14:15 nhé.',
        ja: '運転手さん、JL751便は定刻通りです。14:15頃にA1出口へ出ます。',
      ),
      const ChatMessage(
        id: 'CM-10',
        roomId: 'ROOM-TRIP-105',
        sender: 'drv',
        origLang: 'vi',
        time: '12:42',
        vi: 'Dạ vâng Mr. Arino! Em sẽ đứng sẵn cầm bảng đón tại cổng A1 từ 14:00 ạ.',
        ja: '承知いたしました、Arino様！14:00よりA1出口でネームボードを持ってお待ちしております。',
        en: 'Understood, Mr. Arino! I will be waiting at Gate A1 with your name board from 14:00.',
      ),
    ];

    return DriverSeedSnapshot(
      vehicles: vehicles,
      drivers: drivers,
      contracts: contracts,
      bookings: bookings,
      mileageLogs: mileageLogs,
      chatRooms: chatRooms,
      chatMessages: chatMessages,
    );
  }
}
