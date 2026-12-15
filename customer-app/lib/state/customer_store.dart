import 'dart:async';
import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/models.dart';
import '../repositories/customer_repository.dart';
import '../services/nori_api_client.dart';

class ToastEvent {
  const ToastEvent({
    required this.message,
    required this.type,
    required this.timestamp,
  });

  final String message;
  final NoriMsgType type;
  final int timestamp;
}

class ConflictSlot {
  const ConflictSlot({
    required this.start,
    required this.end,
    required this.label,
  });

  final String start;
  final String end;
  final String label;
}

class AuthOutcome {
  const AuthOutcome({
    required this.ok,
    this.msgId,
    this.isWarning = false,
    this.fieldTri,
  });

  final bool ok;
  final String? msgId;
  final bool isWarning;
  final List<String>? fieldTri;
}

/// Reactive state container managing language, current screen navigation,
/// logged-in customer profile, bookings, member approvals, monthly off calendar,
/// mileage logs, and 3-party auto-translated chat.
class CustomerStore extends ChangeNotifier {
  CustomerStore({
    CustomerRepository? repository,
    NoriCustomerApiClient? apiClient,
  })  : _repository = repository ?? MockCustomerRepository(),
        _api = apiClient ?? NoriCustomerApiClient() {
    _applySnapshot(_repository.loadInitialData());
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(initRemoteSync());
    }
  }

  final CustomerRepository _repository;
  final NoriCustomerApiClient _api;
  bool _disposed = false;

  AppLang _lang = AppLang.vi;
  CustomerScreenId _currentScreen = CustomerScreenId.scrCus001;
  CustomerScreenId _previousScreen = CustomerScreenId.scrCus005;

  late String _today;
  late List<Vehicle> _vehicles;
  late List<Driver> _drivers;
  late List<CustomerCompanyProfile> _companyProfiles;
  late List<UserProfile> _users;
  late List<CustomerContract> _contracts;
  late List<Booking> _bookings;
  late List<MonthlyOffItem> _monthlyOffPool;
  late List<MemberRequest> _memberRequests;
  late List<MileageLog> _mileageLogs;
  late List<ChatRoom> _chatRooms;
  late List<ChatMessage> _chatMessages;
  late List<SubReminder> _subReminders;

  late UserProfile _currentUser;
  String _activeHomeBookingId = 'BK-101';
  int _gpsPosStep = 0;
  String _resetTargetEmail = 'tanaka@sakura-vn.co.jp';
  bool _resetOtpSent = false;
  ToastEvent? _latestToast;

  // Getters
  AppLang get lang => _lang;
  CustomerScreenId get currentScreen => _currentScreen;
  CustomerScreenId get previousScreen => _previousScreen;
  String get today => _today;
  List<Vehicle> get vehicles => List.unmodifiable(_vehicles);
  List<Driver> get drivers => List.unmodifiable(_drivers);
  List<CustomerCompanyProfile> get companyProfiles =>
      List.unmodifiable(_companyProfiles);
  List<UserProfile> get users => List.unmodifiable(_users);
  List<CustomerContract> get contracts => List.unmodifiable(_contracts);
  List<Booking> get bookings => List.unmodifiable(_bookings);
  List<MonthlyOffItem> get monthlyOffPool => List.unmodifiable(_monthlyOffPool);
  List<MemberRequest> get memberRequests => List.unmodifiable(_memberRequests);
  List<MileageLog> get mileageLogs => List.unmodifiable(_mileageLogs);
  List<ChatRoom> get chatRooms => List.unmodifiable(_chatRooms);
  List<ChatMessage> get chatMessages => List.unmodifiable(_chatMessages);
  List<SubReminder> get subReminders => List.unmodifiable(_subReminders);

  UserProfile get currentUser => _currentUser;
  String get activeHomeBookingId => _activeHomeBookingId;
  int get gpsPosStep => _gpsPosStep;
  String get resetTargetEmail => _resetTargetEmail;
  bool get resetOtpSent => _resetOtpSent;
  ToastEvent? get latestToast => _latestToast;
  bool get apiOnline => _api.isOnline;
  NoriCustomerApiClient get apiClient => _api;

  @override
  void dispose() {
    _disposed = true;
    _api.dispose();
    super.dispose();
  }

  Future<void> initRemoteSync() async {
    final snap = await _api.fetchBootstrapSnapshot();
    if (_disposed) return;
    if (snap != null) {
      _applySnapshot(snap, preserveSession: false);
      notifyListeners();
    }
    _api.connectRealtimeWs(() {
      unawaited(refreshFromRemote());
    });
  }

  Future<void> refreshFromRemote() async {
    final snap = await _api.fetchBootstrapSnapshot();
    if (_disposed || snap == null) return;
    _applySnapshot(snap, preserveSession: true);
    notifyListeners();
  }

  int get pendingMemberRequestsCount {
    final cc = _currentUser.companyCode.toUpperCase();
    return _memberRequests
        .where((m) =>
            m.status == 'pending' &&
            (_currentUser.role == 'R05' || cc.isEmpty || m.companyCode.toUpperCase() == cc))
        .length;
  }

  int get pendingSharedBookingsCount {
    if (_currentUser.role == 'R05') return 0;
    final myContractIds = _contracts
        .where((c) => c.code.toUpperCase() == _currentUser.companyCode.toUpperCase())
        .map((c) => c.id)
        .toSet();
    return _bookings
        .where((b) =>
            b.status == 'pending_corp' &&
            (myContractIds.isEmpty || b.cusId.isEmpty || myContractIds.contains(b.cusId)))
        .length;
  }

  int get pendingApprovalsBadgeCount =>
      _currentUser.role == 'R05'
          ? 0
          : pendingMemberRequestsCount + pendingSharedBookingsCount;

  void _applySnapshot(
    CustomerDataSnapshot snap, {
    bool preserveSession = false,
  }) {
    final prevUser = preserveSession ? _currentUser : null;
    final prevUserId = preserveSession ? _currentUser.id : 'U-C01';
    final prevBookingId = preserveSession ? _activeHomeBookingId : 'BK-101';
    final prevResetEmail = preserveSession ? _resetTargetEmail : '';
    final prevOtpSent = preserveSession ? _resetOtpSent : false;

    _today = snap.today;
    _vehicles = List<Vehicle>.from(snap.vehicles);
    _drivers = List<Driver>.from(snap.drivers);
    _companyProfiles = List<CustomerCompanyProfile>.from(snap.companyProfiles);
    _users = List<UserProfile>.from(snap.users);
    _contracts = List<CustomerContract>.from(snap.contracts);
    _bookings = List<Booking>.from(snap.bookings);
    _monthlyOffPool = List<MonthlyOffItem>.from(snap.monthlyOffPool);
    _memberRequests = List<MemberRequest>.from(snap.memberRequests);
    _mileageLogs = List<MileageLog>.from(snap.mileageLogs);
    _chatRooms = List<ChatRoom>.from(snap.chatRooms);
    _chatMessages = List<ChatMessage>.from(snap.chatMessages);
    _subReminders = List<SubReminder>.from(snap.subReminders);

    final nonStaff = _users.where((u) => u.group != 'staff').toList();
    if (nonStaff.isNotEmpty) {
      _currentUser = nonStaff.firstWhere(
        (u) =>
            u.id == prevUserId ||
            (prevUser != null &&
                (normEmail(u.email) == normEmail(prevUser.email) ||
                    normPhone(u.phone) == normPhone(prevUser.phone))),
        orElse: () => nonStaff.firstWhere(
          (u) => u.id == 'U-C01',
          orElse: () => nonStaff.first,
        ),
      );
    }
    if (_bookings.any((b) => b.id == prevBookingId)) {
      _activeHomeBookingId = prevBookingId;
    } else if (_bookings.any((b) => b.id == 'BK-101')) {
      _activeHomeBookingId = 'BK-101';
    } else if (_bookings.isNotEmpty) {
      final todayActive = _bookings
          .where((b) => b.date == _today && !b.monthlyOff && b.status != 'cancelled')
          .toList();
      _activeHomeBookingId =
          todayActive.isNotEmpty ? todayActive.first.id : _bookings.first.id;
    } else {
      _activeHomeBookingId = 'BK-STANDBY';
    }
    if (!preserveSession) {
      _gpsPosStep = 0;
    }
    _resetTargetEmail =
        prevResetEmail.isNotEmpty ? prevResetEmail : _currentUser.email;
    _resetOtpSent = prevOtpSent;
  }

  String tr(String vi, String ja, [String? en]) => bi(_lang, vi, ja, en);

  String msgText(String id, {List<String>? fieldTri}) =>
      NoriMessages.text(_lang, id, fieldTri: fieldTri);

  void emitToast(
    String msgIdOrText, {
    NoriMsgType? forceType,
    List<String>? fieldTri,
  }) {
    final spec = NoriMessages.catalog[msgIdOrText];
    final text = spec != null
        ? NoriMessages.text(_lang, msgIdOrText, fieldTri: fieldTri)
        : msgIdOrText;
    final type = forceType ?? spec?.type ?? NoriMsgType.info;
    _latestToast = ToastEvent(
      message: text,
      type: type,
      timestamp: DateTime.now().microsecondsSinceEpoch,
    );
    notifyListeners();
  }

  void clearToast() {
    _latestToast = null;
  }

  void setLang(AppLang newLang, {bool silent = false}) {
    if (_lang == newLang) return;
    _lang = newLang;
    _currentUser = _currentUser.copyWith(lang: newLang.code);
    final idx = _users.indexWhere((u) => u.id == _currentUser.id);
    if (idx != -1) {
      _users[idx] = _currentUser;
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(_api.updateSettings(uiLang: newLang.code));
    }
    if (!silent) {
      emitToast('MSG-COM-S02', forceType: NoriMsgType.success);
    } else {
      notifyListeners();
    }
  }

  void navigate(CustomerScreenId target) {
    if (_currentScreen != target &&
        !_currentScreen.isAuth &&
        target == CustomerScreenId.scrCus010) {
      _previousScreen = _currentScreen;
    } else if (_currentScreen != target &&
        target == CustomerScreenId.scrCus007 &&
        !_currentScreen.isAuth) {
      _previousScreen = _currentScreen;
    }
    _currentScreen = target;
    notifyListeners();
  }

  void goBackFromSubScreen() {
    final target = _previousScreen.isAuth
        ? CustomerScreenId.scrCus005
        : _previousScreen;
    _currentScreen = target;
    notifyListeners();
  }

  void resetDemoData() {
    _applySnapshot(_repository.resetDemoData());
    if (!NoriCustomerApiClient.isTestEnv && _currentUser.role == 'R01') {
      unawaited(
        _api.resetDemoRemote().then((remoteSnap) {
          if (!_disposed && remoteSnap != null) {
            _applySnapshot(remoteSnap);
            notifyListeners();
          }
        }),
      );
    }
    emitToast(
      tr(
        '🔄 Đã khôi phục toàn bộ dữ liệu mẫu NORI v0.2.',
        '🔄 NORI v0.2 デモデータを初期状態にリセットしました。',
        '🔄 NORI v0.2 demo data restored to initial state.',
      ),
      forceType: NoriMsgType.success,
    );
  }

  // Entity lookups
  Vehicle? vehicleById(String id) {
    for (final v in _vehicles) {
      if (v.id == id) return v;
    }
    return null;
  }

  Driver? driverById(String id) {
    for (final d in _drivers) {
      if (d.id == id) return d;
    }
    return null;
  }

  CustomerContract? contractById(String id) {
    for (final c in _contracts) {
      if (c.id == id) return c;
    }
    return null;
  }

  CustomerCompanyProfile? companyByCode(String code) {
    for (final cp in _companyProfiles) {
      if (cp.code.toUpperCase() == code.toUpperCase()) return cp;
    }
    return null;
  }

  void switchActiveCustomerUser(String userId) {
    final hit = _users.where((u) => u.id == userId).toList();
    if (hit.isEmpty) return;
    _currentUser = hit.first;
    _resetTargetEmail = _currentUser.email;
    if (_currentUser.companyCode == 'KEIHIN-VN') {
      _activeHomeBookingId = 'BK-103';
    } else if (_currentUser.companyCode == 'FJF-HP') {
      _activeHomeBookingId = 'BK-106';
    } else {
      _activeHomeBookingId = 'BK-101';
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(
        _api
            .loginCustomer(
              identifier: _currentUser.phone,
              password: _currentUser.password ?? 'Nori@2026',
            )
            .then((res) {
          if (res.ok) {
            unawaited(refreshFromRemote());
          }
        }),
      );
    }
    notifyListeners();
  }

  // Validation helpers
  static String normPhone(String raw) =>
      raw.replaceAll(RegExp(r'[\s\-().]'), '').trim();

  static String normEmail(String raw) => raw.trim().toLowerCase();

  static final RegExp emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final RegExp phoneRegex = RegExp(r'^\d{9,11}$');

  static bool isValidPassword(String pw) {
    if (pw.length < 8 || pw.length > 64) return false;
    if (RegExp(r'\s').hasMatch(pw)) return false;
    if (!RegExp(r'[A-Za-z]').hasMatch(pw)) return false;
    if (!RegExp(r'\d').hasMatch(pw)) return false;
    return true;
  }

  static bool isValidOtp(String otp) {
    final clean = otp.trim();
    return clean == '123456' || clean == '682419';
  }

  String? checkUniqueContact({String? phone, String? email, String? excludeId}) {
    final np = phone != null ? normPhone(phone) : '';
    final ne = email != null ? normEmail(email) : '';
    if (np.isNotEmpty) {
      for (final u in _users) {
        if (excludeId != null && u.id == excludeId) continue;
        if (normPhone(u.phone) == np) return 'MSG-WEB-E04';
      }
      for (final d in _drivers) {
        if (normPhone(d.phone) == np) return 'MSG-WEB-E04';
      }
    }
    if (ne.isNotEmpty) {
      for (final u in _users) {
        if (excludeId != null && u.id == excludeId) continue;
        if (normEmail(u.email) == ne) return 'MSG-WEB-E06';
      }
      for (final d in _drivers) {
        if (normEmail(d.email) == ne) return 'MSG-WEB-E06';
      }
    }
    return null;
  }

  // SCR_CUS_001 Authentication
  void loginWithFaceId() {
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(
        _api
            .loginCustomer(
              identifier: _currentUser.phone,
              useFaceId: true,
            )
            .then((res) {
          if (res.ok) {
            unawaited(refreshFromRemote());
            _api.connectRealtimeWs(() => unawaited(refreshFromRemote()));
          }
        }),
      );
    }
    emitToast('MSG-AUTH-S02', forceType: NoriMsgType.success);
    _currentScreen = CustomerScreenId.scrCus005;
    notifyListeners();
  }

  AuthOutcome loginWithCredentials(String rawIdentifier, String rawPassword) {
    final ident = rawIdentifier.trim();
    final pw = rawPassword.trim();
    if (ident.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Số điện thoại hoặc Email',
          '電話番号またはメールアドレス',
          'Phone Number or Email',
        ],
      );
    }
    final isMail = emailRegex.hasMatch(ident);
    final isPhone = phoneRegex.hasMatch(normPhone(ident));
    if (!isMail && !isPhone) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E04');
    }
    if (pw.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Mật khẩu', 'パスワード', 'Password'],
      );
    }

    final pendingReq = _memberRequests.any((r) =>
        r.status == 'pending' &&
        (isPhone
            ? normPhone(r.phone) == normPhone(ident)
            : normEmail(r.email) == normEmail(ident)));
    if (pendingReq) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-AUTH-E03',
        isWarning: true,
      );
    }

    UserProfile? matched;
    for (final u in _users) {
      if (u.group == 'staff') continue;
      final hit = isPhone
          ? normPhone(u.phone) == normPhone(ident)
          : normEmail(u.email) == normEmail(ident);
      if (hit) {
        matched = u;
        break;
      }
    }

    if (matched != null && matched.status == 'pending') {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-AUTH-E03',
        isWarning: true,
      );
    }

    final pwOk = matched != null &&
        matched.status == 'active' &&
        (matched.password != null
            ? pw == matched.password
            : (pw == 'Nori2026' || pw == 'Nori@2026' || pw == '123456aA'));

    if (!pwOk) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E02');
    }

    _currentUser = matched;
    _resetTargetEmail = matched.email;
    if (matched.companyCode == 'KEIHIN-VN') {
      _activeHomeBookingId = 'BK-103';
    } else {
      _activeHomeBookingId = 'BK-101';
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(
        _api
            .loginCustomer(
              identifier: ident,
              password: pw,
            )
            .then((res) {
          if (res.ok) {
            unawaited(refreshFromRemote());
            _api.connectRealtimeWs(() => unawaited(refreshFromRemote()));
          }
        }),
      );
    }
    _currentScreen = CustomerScreenId.scrCus005;
    notifyListeners();
    return const AuthOutcome(ok: true);
  }

  // SCR_CUS_002 Sign Up
  AuthOutcome registerCustomer({
    required String regType, // 'spot' | 'corp'
    required String companyCode,
    required String deptVi,
    required String deptJa,
    required String deptEn,
    required String name,
    required String phone,
    required String email,
    required String password,
  }) {
    final code = companyCode.trim().toUpperCase();
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final cleanEmail = email.trim();

    if (regType == 'corp' && code.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Mã doanh nghiệp', '企業コード', 'Company Code'],
      );
    }
    if (cleanName.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Họ và tên', '氏名', 'Full Name'],
      );
    }
    if (cleanPhone.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Số điện thoại', '電話番号', 'Phone Number'],
      );
    }
    if (!phoneRegex.hasMatch(normPhone(cleanPhone))) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E04');
    }
    if (cleanEmail.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Email', 'メールアドレス', 'Email'],
      );
    }
    if (!emailRegex.hasMatch(cleanEmail)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }
    if (!isValidPassword(password)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E05');
    }

    if (regType == 'corp') {
      final matchedCorp = companyByCode(code);
      if (matchedCorp == null || matchedCorp.type != 'corp') {
        return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E02');
      }
    }

    final dupMsg = checkUniqueContact(phone: cleanPhone, email: cleanEmail);
    if (dupMsg != null) {
      return AuthOutcome(ok: false, msgId: dupMsg);
    }

    if (regType == 'spot') {
      final indCode = 'IND-${(_users.length + 1).toString().padLeft(2, '0')}';
      final newUid = 'U-SP${(_users.length + 1).toString().padLeft(2, '0')}';
      final newUser = UserProfile(
        id: newUid,
        group: 'spot',
        role: 'R05',
        name: cleanName,
        phone: cleanPhone,
        email: cleanEmail,
        branch: 'HN',
        companyCode: indCode,
        deptVi: 'Khách hàng cá nhân',
        deptJa: '個人顧客',
        deptEn: 'Individual Customer',
        status: 'active',
        password: password,
        lang: _lang.code,
      );
      _users.insert(0, newUser);
      _companyProfiles.insert(
        0,
        CustomerCompanyProfile(
          id: 'CP-${(_companyProfiles.length + 1).toString().padLeft(2, '0')}',
          type: 'individual',
          code: indCode,
          name: cleanName,
          contact: '$cleanPhone · $cleanEmail',
          primaryUserId: newUid,
        ),
      );
      if (!NoriCustomerApiClient.isTestEnv) {
        unawaited(
          _api
              .registerCustomer(
                registerType: 'INDIVIDUAL',
                fullName: cleanName,
                phone: cleanPhone,
                email: cleanEmail,
                password: password,
                uiLang: _lang.code,
              )
              .then((_) => refreshFromRemote()),
        );
      }
      emitToast('MSG-AUTH-S04', forceType: NoriMsgType.success);
      return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S04');
    } else {
      final newReq = MemberRequest(
        id: 'MR-${(_memberRequests.length + 1).toString().padLeft(2, '0')}',
        companyCode: code,
        name: cleanName,
        deptVi: deptVi,
        deptJa: deptJa,
        deptEn: deptEn,
        phone: cleanPhone,
        email: cleanEmail,
        createdAt: '2026/12/08 10:30',
        status: 'pending',
      );
      _memberRequests.insert(0, newReq);
      _users.insert(
        0,
        UserProfile(
          id: 'U-P${(_users.length + 1).toString().padLeft(2, '0')}',
          group: 'corp',
          role: 'R04',
          name: cleanName,
          phone: cleanPhone,
          email: cleanEmail,
          branch: 'HN',
          companyCode: code,
          deptVi: deptVi,
          deptJa: deptJa,
          deptEn: deptEn,
          status: 'pending',
          password: password,
          lang: _lang.code,
        ),
      );
      if (!NoriCustomerApiClient.isTestEnv) {
        unawaited(
          _api
              .registerCustomer(
                registerType: 'CORPORATE',
                fullName: cleanName,
                phone: cleanPhone,
                email: cleanEmail,
                password: password,
                companyCode: code,
                department: deptVi,
                uiLang: _lang.code,
              )
              .then((_) => refreshFromRemote()),
        );
      }
      emitToast('MSG-AUTH-S03', forceType: NoriMsgType.success);
      return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S03');
    }
  }

  // SCR_CUS_003 & SCR_CUS_004 Forgot / Reset Password
  AuthOutcome requestPasswordResetOtp(String rawEmail) {
    final email = rawEmail.trim();
    if (email.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Email đã đăng ký',
          '登録メールアドレス',
          'Registered Email',
        ],
      );
    }
    if (!emailRegex.hasMatch(email)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }
    _resetTargetEmail = email;
    _resetOtpSent = true;
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(
        _api.requestOtp(
          email: email,
          purpose: 'RESET_PW',
          uiLang: _lang.code,
        ),
      );
    }
    emitToast('MSG-AUTH-S01', forceType: NoriMsgType.success);
    _currentScreen = CustomerScreenId.scrCus004;
    notifyListeners();
    return const AuthOutcome(ok: true, msgId: 'MSG-AUTH-S01');
  }

  void resendPasswordResetOtp() {
    _resetOtpSent = true;
    if (!NoriCustomerApiClient.isTestEnv && _resetTargetEmail.isNotEmpty) {
      unawaited(
        _api.requestOtp(
          email: _resetTargetEmail,
          purpose: 'RESET_PW',
          uiLang: _lang.code,
        ),
      );
    }
    emitToast('MSG-AUTH-S01', forceType: NoriMsgType.success);
  }

  bool verifyOtp(String otp) {
    final clean = otp.trim();
    if (!NoriCustomerApiClient.isTestEnv) {
      return RegExp(r'^\d{6}$').hasMatch(clean);
    }
    return isValidOtp(clean) ||
        (_api.lastOtpPreview != null && clean == _api.lastOtpPreview);
  }

  AuthOutcome confirmPasswordReset({
    required String otp,
    required String newPassword,
    required String confirmPassword,
  }) {
    final cleanOtp = otp.trim();
    if (cleanOtp.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Mã xác thực (6 số)',
          '認証コード（6桁）',
          'Verification Code (6 digits)',
        ],
      );
    }
    if (!verifyOtp(cleanOtp)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E04');
    }
    if (newPassword.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Mật khẩu mới', '新しいパスワード', 'New Password'],
      );
    }
    if (!isValidPassword(newPassword)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E05');
    }
    if (confirmPassword.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: [
          'Xác nhận mật khẩu mới',
          '新しいパスワード（確認）',
          'Confirm New Password',
        ],
      );
    }
    if (newPassword != confirmPassword) {
      return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E06');
    }

    if (_resetTargetEmail.isNotEmpty) {
      final idx = _users.indexWhere(
        (u) =>
            u.group != 'staff' &&
            normEmail(u.email) == normEmail(_resetTargetEmail),
      );
      if (idx != -1) {
        _users[idx] = _users[idx].copyWith(password: newPassword);
        if (_currentUser.id == _users[idx].id) {
          _currentUser = _users[idx];
        }
      }
      if (!NoriCustomerApiClient.isTestEnv) {
        unawaited(
          _api.resetPassword(
            email: _resetTargetEmail,
            otpCode: cleanOtp,
            newPassword: newPassword,
            confirmPassword: confirmPassword,
            purpose: 'RESET_PW',
          ),
        );
      }
    }
    _resetOtpSent = false;
    emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    return const AuthOutcome(ok: true, msgId: 'MSG-COM-S01');
  }

  // SCR_CUS_005 Home: Scenario, GPS, Sub Reminder & Monthly Off
  void setHomeScenario(String bookingId) {
    _activeHomeBookingId = bookingId;
    _gpsPosStep = 0;
    notifyListeners();
  }

  void cycleGpsPosition() {
    _gpsPosStep = (_gpsPosStep + 1) % 5;
    notifyListeners();
  }

  Booking get activeHomeBooking {
    for (final b in _bookings) {
      if (b.id == _activeHomeBookingId) return b;
    }
    if (_bookings.isNotEmpty) {
      return _bookings.first;
    }
    final branch =
        _currentUser.branch.isNotEmpty ? _currentUser.branch : 'HN';
    String cusId = '';
    for (final c in _contracts) {
      if (c.code == _currentUser.companyCode && c.code.isNotEmpty) {
        cusId = c.id;
        break;
      }
    }
    final isHp = branch.toUpperCase().contains('HP');
    return Booking(
      id: 'BK-STANDBY',
      bookingNo: 'NORI-STANDBY',
      date: _today,
      endDate: _today,
      start: '08:00',
      end: '17:30',
      cusId: cusId,
      passenger: _currentUser.name.isNotEmpty ? _currentUser.name : 'NORI Guest',
      branch: branch,
      type: 'spot',
      routeVi: isHp
          ? 'AVANI Hải Phòng → KCN Đình Vũ Hải Phòng'
          : 'Myrcella Đào Tấn → KCN Thăng Long',
      routeJa: isHp
          ? 'AVANIハイフォン → ディンヴー工業団地'
          : 'ダオタン Myrcella → タンロン工業団地',
      routeEn: isHp
          ? 'AVANI Hai Phong → Dinh Vu Industrial Park'
          : 'Myrcella Dao Tan → Thang Long Industrial Park',
      status: 'confirmed',
      tripStep: 'waiting',
    );
  }

  List<Booking> get homeScenarioBookings {
    final active = activeHomeBooking;
    if (_bookings.isEmpty) {
      return <Booking>[active];
    }
    final result = <Booking>[];
    final seen = <String>{};
    void addUnique(Booking? item) {
      if (item != null && item.id.isNotEmpty && seen.add(item.id)) {
        result.add(item);
      }
    }

    for (final b in _bookings) {
      if (b.id == 'BK-101') addUnique(b);
    }
    for (final b in _bookings) {
      if (b.id == 'BK-103') addUnique(b);
    }
    addUnique(active);

    for (final b in _bookings) {
      if (result.length >= 12) break;
      if (!b.monthlyOff && b.status != 'cancelled' && b.date == _today) {
        addUnique(b);
      }
    }
    for (final b in _bookings) {
      if (result.length >= 12) break;
      if (!b.monthlyOff && b.status != 'cancelled') {
        addUnique(b);
      }
    }
    if (result.isEmpty) {
      addUnique(active);
    }
    return result;
  }

  void sendDispatchSubReminder(Booking booking) {
    _subReminders.removeWhere((r) => r.bookingId == booking.id);
    final now = TimeOfDay.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    _subReminders.insert(
      0,
      SubReminder(
        id: 'REM-${DateTime.now().millisecondsSinceEpoch}',
        bookingId: booking.id,
        bookingNo:
            booking.bookingNo.isNotEmpty ? booking.bookingNo : booking.id,
        passenger: booking.passenger,
        date: booking.date,
        start: booking.start,
        end: booking.end,
        sentAt: '$hh:$mm',
      ),
    );
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(_api.remindSubstituteRemote(booking.id));
    }
    emitToast('MSG-CUS-S03', forceType: NoriMsgType.success);
  }

  List<String> scheduledOffDatesForVehicle(String vehicleId) {
    final list = _monthlyOffPool
        .where(
            (p) => p.vehicleId == vehicleId && p.date.compareTo(_today) >= 0)
        .map((p) => p.date)
        .toList()
      ..sort();
    return list;
  }

  void saveMonthlyOffDates(Booking booking, List<String> selectedDates) {
    final prevFutureItems = _monthlyOffPool
        .where((p) => p.vehicleId == booking.vehicleId && p.date.compareTo(_today) >= 0)
        .toList();
    _monthlyOffPool.removeWhere(
      (p) =>
          p.vehicleId == booking.vehicleId && p.date.compareTo(_today) >= 0,
    );
    final sorted = List<String>.from(selectedDates)..sort();
    for (var i = 0; i < sorted.length; i++) {
      final prevMatch = prevFutureItems.where((x) => x.date == sorted[i]).toList();
      _monthlyOffPool.add(
        MonthlyOffItem(
          id: prevMatch.isNotEmpty
              ? prevMatch.first.id
              : 'MO-${DateTime.now().millisecondsSinceEpoch}-$i',
          date: sorted[i],
          cusName: booking.passenger,
          vehicleId: booking.vehicleId,
          driverId: booking.driverId,
          noteVi: 'Khách lên lịch không dùng xe qua App',
          noteJa: 'アプリより不使用日を予約設定',
          noteEn: 'Scheduled off via Customer App',
        ),
      );
    }
    final bIdx = _bookings.indexWhere((x) => x.id == booking.id);
    if (bIdx != -1) {
      _bookings[bIdx] = _bookings[bIdx].copyWith(
        monthlyOff: sorted.contains(_today),
      );
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      final selectedSet = sorted.toSet();
      final prevDateSet = prevFutureItems.map((e) => e.date).toSet();
      final removedItems = prevFutureItems
          .where((e) => !selectedSet.contains(e.date))
          .toList();
      final addedDates = sorted
          .where((d) => !prevDateSet.contains(d))
          .toList();
      unawaited(() async {
        for (final rm in removedItems) {
          await _api.deleteMonthlyOffRemote(rm.id);
        }
        for (final offDate in addedDates) {
          await _api.reportMonthlyOffRemote(
            contractId: booking.cusId.isNotEmpty ? booking.cusId : null,
            vehicleId: booking.vehicleId,
            offDate: offDate,
            noteVi: 'Khách lên lịch không dùng xe qua App',
          );
        }
        await refreshFromRemote();
      }());
    }
    emitToast('MSG-CUS-S05', forceType: NoriMsgType.success);
  }

  // SCR_CUS_006 Booking & Overlap Conflict Detection
  List<ConflictSlot> bookedSlotsFor({
    required String date,
    required String vehicleId,
    required String driverId,
  }) {
    final slots = <ConflictSlot>[];
    if (vehicleId.isEmpty && driverId.isEmpty) return slots;

    final veh = vehicleById(vehicleId);
    final maint = veh?.maintOn(date, today: _today);
    if (maint != null && veh != null) {
      slots.add(
        ConflictSlot(
          start: '00:00',
          end: '23:59',
          label:
              '🔴 ${maint.type} (${veh.plate}: ${NoriTheme.shortDate(maint.from)}→${NoriTheme.shortDate(maint.to)})',
        ),
      );
    }

    final drv = driverById(driverId);
    final leave = drv?.leaveOn(date);
    if (leave != null && drv != null) {
      final lvStart = leave.session == 'pm' ? '12:00' : '00:00';
      final lvEnd = leave.session == 'am' ? '12:00' : '23:59';
      slots.add(
        ConflictSlot(
          start: lvStart,
          end: lvEnd,
          label:
              '🟠 ${tr('Nghỉ phép', '休暇中', 'On Leave')}: ${drv.name} (${NoriTheme.shortDate(leave.from)}→${NoriTheme.shortDate(leave.to)})',
        ),
      );
    }

    for (final b in _bookings) {
      if (b.monthlyOff) continue;
      if (const {'rejected', 'cancelled', 'unassigned', 'draft'}
          .contains(b.status)) {
        continue;
      }
      final dEnd = b.endDate.isNotEmpty ? b.endDate : b.date;
      if (date.compareTo(b.date) < 0 || date.compareTo(dEnd) > 0) continue;
      final sameVeh = vehicleId.isNotEmpty && b.vehicleId == vehicleId;
      final sameDrv = driverId.isNotEmpty && b.driverId == driverId;
      if (!sameVeh && !sameDrv) continue;
      slots.add(
        ConflictSlot(
          start: b.start,
          end: b.end,
          label: '${b.passenger} · ${b.deptFor(_lang)}',
        ),
      );
    }

    slots.sort((a, b) => a.start.compareTo(b.start));
    return slots;
  }

  ConflictSlot? findConflict({
    required String date,
    required String vehicleId,
    required String driverId,
    required String start,
    required String end,
  }) {
    if (vehicleId.isEmpty && driverId.isEmpty) return null;
    final slots = bookedSlotsFor(
      date: date,
      vehicleId: vehicleId,
      driverId: driverId,
    );
    for (final s in slots) {
      if (start.compareTo(s.end) < 0 && end.compareTo(s.start) > 0) {
        return s;
      }
    }
    return null;
  }

  String _nextBookingNo(String dateIso) {
    final d = dateIso.isNotEmpty ? dateIso : _today;
    final yymm = d.length >= 7 ? '${d.substring(2, 4)}${d.substring(5, 7)}' : '2612';
    final prefix = 'BK-$yymm-';
    var maxSeq = 0;
    for (final b in _bookings) {
      if (b.bookingNo.startsWith(prefix)) {
        final n = int.tryParse(b.bookingNo.substring(prefix.length)) ?? 0;
        if (n > maxSeq) maxSeq = n;
      }
    }
    return '$prefix${(maxSeq + 1).toString().padLeft(4, '0')}';
  }

  AuthOutcome submitSelfBooking({
    required String date,
    required String start,
    required String end,
    required int seats,
    required String vehicleId,
    required String driverId,
    required String route,
    required String flightInfo,
    required String deptNote,
    required bool isSharedCarMode,
  }) {
    if (date.trim().isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Ngày sử dụng xe', '利用日', 'Service Date'],
      );
    }
    if (route.trim().isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Điểm đón / điểm đến', '乗降地', 'Pickup / Drop-off'],
      );
    }
    final sharedContracts = _contracts
        .where((c) =>
            c.code.toUpperCase() == _currentUser.companyCode.toUpperCase() &&
            c.model == 'shared')
        .toList();
    final activeSharedContract =
        sharedContracts.isNotEmpty ? sharedContracts.first : null;
    final resolvedContractId = isSharedCarMode
        ? (activeSharedContract?.id ??
            (_currentUser.companyCode.toUpperCase() == 'SAKURA-VN' ? 'C02' : ''))
        : '';
    final checkDrvId = driverId.isNotEmpty
        ? driverId
        : (isSharedCarMode ? (activeSharedContract?.pairDriver ?? '') : '');
    final checkVehId = vehicleId.isNotEmpty
        ? vehicleId
        : (checkDrvId.isNotEmpty ? (driverById(checkDrvId)?.defaultVeh ?? '') : '');

    final conflict = findConflict(
      date: date,
      vehicleId: checkVehId,
      driverId: checkDrvId,
      start: start,
      end: end,
    );
    if (conflict != null) {
      emitToast('MSG-CUS-E01', forceType: NoriMsgType.error);
      return const AuthOutcome(ok: false, msgId: 'MSG-CUS-E01');
    }

    final bookingNo = _nextBookingNo(date);
    final newBooking = Booking(
      id: 'BK-${110 + _bookings.length + 1}',
      bookingNo: bookingNo,
      date: date,
      endDate: date,
      start: start,
      end: end,
      cusId: resolvedContractId,
      passenger: _currentUser.name,
      deptVi: deptNote.trim().isNotEmpty
          ? deptNote.trim()
          : (isSharedCarMode ? _currentUser.deptVi : 'Yêu cầu từ App Khách'),
      deptJa: deptNote.trim().isNotEmpty
          ? deptNote.trim()
          : (isSharedCarMode ? _currentUser.deptJa : '顧客アプリからの依頼'),
      deptEn: deptNote.trim().isNotEmpty
          ? deptNote.trim()
          : (isSharedCarMode ? _currentUser.deptEn : 'Customer App Request'),
      branch: 'HN',
      type: isSharedCarMode ? 'shared' : 'spot',
      vehicleId: vehicleId,
      driverId: driverId,
      reqCarSeats: seats,
      routeVi: route.trim(),
      routeJa: route.trim(),
      routeEn: route.trim(),
      flightInfo: flightInfo.trim(),
      colorState: 'yellow',
      limitKm: isSharedCarMode ? (activeSharedContract?.limitKm ?? 120) : 100,
      status: isSharedCarMode ? 'pending_corp' : 'draft',
      fromCustomerRequest: !isSharedCarMode,
    );

    _bookings.insert(0, newBooking);
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(() async {
        final ok = await _api.requestCustomerBookingRemote(
          contractId: resolvedContractId.isNotEmpty ? resolvedContractId : null,
          passengerName: _currentUser.name,
          startDate: date,
          endDate: date,
          startTime: start,
          endTime: end,
          requestedSeats: seats,
          flightInfo: flightInfo.trim().isNotEmpty ? flightInfo.trim() : null,
          routeVi: route.trim(),
          purpose: deptNote.trim().isNotEmpty ? deptNote.trim() : null,
        );
        if (ok) {
          await refreshFromRemote();
        }
      }());
    }
    final toastId = isSharedCarMode ? 'MSG-CUS-S02' : 'MSG-CUS-S01';
    emitToast(toastId, forceType: NoriMsgType.success);
    return AuthOutcome(ok: true, msgId: toastId);
  }

  // SCR_CUS_008 Corporate Manager (R03) Approvals
  void updateMemberRequestStatus(String reqId, String newStatus) {
    final idx = _memberRequests.indexWhere((m) => m.id == reqId);
    if (idx == -1) return;
    final req = _memberRequests[idx].copyWith(status: newStatus);
    _memberRequests[idx] = req;

    final uIdx = _users.indexWhere(
      (u) => normPhone(u.phone) == normPhone(req.phone),
    );
    if (uIdx != -1) {
      _users[uIdx] = _users[uIdx].copyWith(
        status: newStatus == 'approved' ? 'active' : 'locked',
      );
    } else if (newStatus == 'approved') {
      _users.insert(
        0,
        UserProfile(
          id: 'U-C${(_users.length + 1).toString().padLeft(2, '0')}',
          group: 'corp',
          role: 'R04',
          name: req.name,
          phone: req.phone,
          email: req.email,
          branch: 'HN',
          companyCode: req.companyCode,
          deptVi: req.deptVi,
          deptJa: req.deptJa,
          deptEn: req.deptEn,
          status: 'active',
        ),
      );
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(() async {
        final ok = await _api.reviewMemberRequestRemote(
          reqId: reqId,
          approve: newStatus == 'approved',
        );
        if (ok) {
          await refreshFromRemote();
        }
      }());
    }
    emitToast('MSG-CUS-S04', forceType: NoriMsgType.success);
  }

  void updateSharedBookingStatus(String bookingId, String decision) {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx == -1) return;
    final b = _bookings[idx];
    if (decision == 'confirmed' && b.vehicleId.isEmpty) {
      _bookings[idx] = b.copyWith(
        status: 'draft',
        fromCustomerRequest: true,
      );
    } else {
      _bookings[idx] = b.copyWith(status: decision);
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(() async {
        final ok = await _api.reviewBookingRequestRemote(
          bookingId: bookingId,
          approve: decision != 'rejected',
        );
        if (ok) {
          await refreshFromRemote();
        }
      }());
    }
    emitToast('MSG-CUS-S06', forceType: NoriMsgType.success);
  }

  // SCR_CUS_009 3-Party Auto-Translated Chat
  String get activeSupportChatRoomId {
    final supportRooms =
        _chatRooms.where((r) => r.type == 'cus_admin').toList();
    if (supportRooms.isNotEmpty) {
      return supportRooms.first.id;
    }
    return _currentUser.id == 'U-C01'
        ? 'ROOM-CUS-ADMIN'
        : 'ROOM-CUS-ADMIN-${_currentUser.id}';
  }

  String get activeTripChatRoomId {
    if (_bookings.isNotEmpty) {
      final homeBk = activeHomeBooking;
      final expectedId =
          'ROOM-TRIP-${homeBk.id.replaceFirst(RegExp(r'^BK-'), '')}';
      if (_chatRooms.any((r) => r.id == expectedId)) {
        return expectedId;
      }
      final tripRooms =
          _chatRooms.where((r) => r.type == 'trip_group').toList();
      if (tripRooms.isNotEmpty) {
        return tripRooms.first.id;
      }
      return expectedId;
    }
    return 'ROOM-TRIP-101';
  }

  List<ChatMessage> messagesForRoom(String roomId) =>
      _chatMessages.where((m) => m.roomId == roomId).toList();

  void sendChatMessage({
    required String roomId,
    required String rawText,
    String sender = 'cus',
  }) {
    final clean = rawText.trim();
    if (clean.isEmpty) return;
    final trPayload = NoriTranslator.translateMessage(clean);
    final now = TimeOfDay.now();
    final hhmm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    _chatMessages.add(
      ChatMessage(
        id: 'CM-${DateTime.now().millisecondsSinceEpoch}',
        roomId: roomId,
        sender: sender,
        origLang: trPayload.origLang,
        time: hhmm,
        vi: trPayload.vi,
        ja: trPayload.ja,
        en: trPayload.en,
      ),
    );
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(
        _api.sendChatMessageRemote(
          roomId: roomId,
          text: clean,
          origLang: trPayload.origLang,
        ),
      );
    }
    emitToast('MSG-CHT-S01', forceType: NoriMsgType.info);
  }

  // SCR_CUS_010 Settings
  AuthOutcome saveAccountSettings({
    required String email,
    required bool faceIdEnabled,
    required AppLang chosenLang,
    required String otp,
    required String newPassword,
  }) {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty) {
      return const AuthOutcome(
        ok: false,
        msgId: 'MSG-COM-E02',
        fieldTri: ['Email xác thực', '登録メールアドレス', 'Registered Email'],
      );
    }
    if (!emailRegex.hasMatch(cleanEmail)) {
      return const AuthOutcome(ok: false, msgId: 'MSG-COM-E03');
    }

    if (newPassword.isNotEmpty) {
      if (!isValidPassword(newPassword)) {
        return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E05');
      }
      if (!verifyOtp(otp)) {
        return const AuthOutcome(ok: false, msgId: 'MSG-AUTH-E04');
      }
    }

    final prevAccountEmail = _currentUser.email;
    _lang = chosenLang;
    _currentUser = _currentUser.copyWith(
      email: cleanEmail,
      faceId: faceIdEnabled,
      lang: chosenLang.code,
      password: newPassword.isNotEmpty ? newPassword : _currentUser.password,
    );
    final idx = _users.indexWhere((u) => u.id == _currentUser.id);
    if (idx != -1) {
      _users[idx] = _currentUser;
    }
    if (!NoriCustomerApiClient.isTestEnv) {
      unawaited(() async {
        if (newPassword.isNotEmpty) {
          await _api.resetPassword(
            email: prevAccountEmail.isNotEmpty ? prevAccountEmail : cleanEmail,
            otpCode: otp.trim(),
            newPassword: newPassword,
            confirmPassword: newPassword,
            purpose: 'CHANGE_PW',
          );
        }
        await _api.updateSettings(
          email: cleanEmail,
          uiLang: chosenLang.code,
          faceIdEnabled: faceIdEnabled,
        );
      }());
    }

    emitToast('MSG-COM-S01', forceType: NoriMsgType.success);
    return const AuthOutcome(ok: true, msgId: 'MSG-COM-S01');
  }

  void signOut() {
    unawaited(_api.logout());
    _currentScreen = CustomerScreenId.scrCus001;
    notifyListeners();
  }
}

/// InheritedNotifier scope for idiomatic, dependency-free reactive rebuilds.
class CustomerStoreScope extends InheritedNotifier<CustomerStore> {
  const CustomerStoreScope({
    super.key,
    required CustomerStore store,
    required super.child,
  }) : super(notifier: store);

  static CustomerStore of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<CustomerStoreScope>();
    assert(scope != null, 'CustomerStoreScope not found in widget tree');
    return scope!.notifier!;
  }
}
