import 'dart:async';
import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../services/nori_api_client.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';
import '../widgets/password_rules_pills.dart';

class ScrCus002SignUp extends StatefulWidget {
  const ScrCus002SignUp({super.key});

  @override
  State<ScrCus002SignUp> createState() => _ScrCus002SignUpState();
}

class _ScrCus002SignUpState extends State<ScrCus002SignUp> {
  static const List<List<String>> _departments = [
    ['Phòng Kinh doanh', '営業部', 'Sales Department'],
    ['Phòng Kỹ thuật', '技術部', 'Engineering Department'],
    ['Phòng Nhân sự - Hành chính', '人事総務部', 'HR & Admin Department'],
    ['Phòng Kế toán', '経理部', 'Accounting Department'],
  ];

  static const List<String> _presetCodes = [
    'SAKURA-VN',
    'KEIHIN-VN',
    'FJF-HP',
  ];

  String _regType = 'corp'; // 'corp' (R04) | 'spot' (R05)
  int _deptIndex = 0;

  final TextEditingController _companyCodeCtrl =
      TextEditingController(text: 'SAKURA-VN');
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _pwCtrl = TextEditingController();
  final TextEditingController _confirmPwCtrl = TextEditingController();
  bool _obscurePw = true;
  bool _obscureConfirmPw = true;

  final Set<String> _touched = <String>{};
  Map<String, String> _remoteErrors = <String, String>{};
  Timer? _uniqueDebounce;

  String? _alertText;
  NoriAlertTone _alertTone = NoriAlertTone.error;
  bool _submitting = false;

  @override
  void dispose() {
    _uniqueDebounce?.cancel();
    _companyCodeCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _pwCtrl.dispose();
    _confirmPwCtrl.dispose();
    super.dispose();
  }

  void _touch(String field, CustomerStore store, {bool checkRemote = false}) {
    setState(() {
      _touched.add(field);
      _alertText = null;
    });
    if (checkRemote) {
      _scheduleRemoteCheck(store);
    }
  }

  void _scheduleRemoteCheck(CustomerStore store) {
    _uniqueDebounce?.cancel();
    _uniqueDebounce = Timer(const Duration(milliseconds: 260), () async {
      final phone = _phoneCtrl.text.trim();
      final email = _emailCtrl.text.trim();
      final code = _regType == 'corp' ? _companyCodeCtrl.text.trim() : null;
      final errs = await store.apiClient.validateUnique(
        phone: phone.isNotEmpty ? phone : null,
        email: email.isNotEmpty ? email : null,
        companyCode: (code != null && code.isNotEmpty) ? code : null,
      );
      if (!mounted || errs == null) return;
      setState(() {
        _remoteErrors = errs;
      });
    });
  }

  String? _companyCodeError(CustomerStore store) {
    if (_regType != 'corp' || !_touched.contains('companyCode')) return null;
    final code = _companyCodeCtrl.text.trim().toUpperCase();
    if (code.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const ['Mã doanh nghiệp', '企業コード', 'Company Code'],
      );
    }
    final offlineOnly =
        NoriCustomerApiClient.isTestEnv && !store.apiClient.useLiveTransport;
    if (offlineOnly) {
      final corp = store.companyByCode(code);
      if (corp == null || corp.type != 'corp') {
        return store.tr(
          'Mã doanh nghiệp không tồn tại trong hệ thống.',
          '企業コードが見つかりません。',
          'Company code was not found.',
        );
      }
    }
    if (_remoteErrors.containsKey('company_code')) {
      return store.tr(
        'Mã doanh nghiệp không tồn tại trong hệ thống.',
        '企業コードが見つかりません。',
        'Company code was not found.',
      );
    }
    return null;
  }

  String? _nameError(CustomerStore store) {
    if (!_touched.contains('name')) return null;
    final clean = _nameCtrl.text.trim();
    if (clean.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const ['Họ và tên', '氏名', 'Full Name'],
      );
    }
    if (clean.length < 2) {
      return store.tr(
        'Họ và tên phải có ít nhất 2 ký tự.',
        '氏名は2文字以上で入力してください。',
        'Full name must be at least 2 characters.',
      );
    }
    return null;
  }

  String? _phoneError(CustomerStore store) {
    if (!_touched.contains('phone')) return null;
    final raw = _phoneCtrl.text.trim();
    if (raw.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const ['Số điện thoại', '電話番号', 'Phone Number'],
      );
    }
    if (!CustomerStore.phoneRegex.hasMatch(CustomerStore.normPhone(raw))) {
      return store.msgText('MSG-COM-E04');
    }
    final offlineOnly =
        NoriCustomerApiClient.isTestEnv && !store.apiClient.useLiveTransport;
    if (offlineOnly) {
      final localDup = store.checkUniqueContact(phone: raw);
      if (localDup != null) return store.msgText(localDup);
    }
    final remoteDup = _remoteErrors['phone'];
    if (remoteDup != null) return store.msgText(remoteDup);
    return null;
  }

  String? _emailError(CustomerStore store) {
    if (!_touched.contains('email')) return null;
    final raw = _emailCtrl.text.trim();
    if (raw.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const ['Email', 'メールアドレス', 'Email'],
      );
    }
    if (!CustomerStore.emailRegex.hasMatch(raw)) {
      return store.msgText('MSG-COM-E03');
    }
    final offlineOnly =
        NoriCustomerApiClient.isTestEnv && !store.apiClient.useLiveTransport;
    if (offlineOnly) {
      final localDup = store.checkUniqueContact(email: raw);
      if (localDup != null) return store.msgText(localDup);
    }
    final remoteDup = _remoteErrors['email'];
    if (remoteDup != null) return store.msgText(remoteDup);
    return null;
  }

  String? _pwError(CustomerStore store) {
    if (!_touched.contains('pw')) return null;
    if (_pwCtrl.text.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const ['Mật khẩu', 'パスワード', 'Password'],
      );
    }
    if (!CustomerStore.isValidPassword(_pwCtrl.text)) {
      return store.msgText('MSG-AUTH-E05');
    }
    return null;
  }

  String? _confirmPwError(CustomerStore store) {
    if (!_touched.contains('confirmPw')) return null;
    if (_confirmPwCtrl.text.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const [
          'Xác nhận mật khẩu',
          'パスワード（確認）',
          'Confirm Password',
        ],
      );
    }
    if (_confirmPwCtrl.text != _pwCtrl.text) {
      return store.msgText('MSG-AUTH-E06');
    }
    return null;
  }

  Future<void> _submit(CustomerStore store) async {
    if (_submitting) return;
    setState(() {
      _touched.addAll(
        const {'companyCode', 'name', 'phone', 'email', 'pw', 'confirmPw'},
      );
    });
    if (_companyCodeError(store) != null ||
        _nameError(store) != null ||
        _phoneError(store) != null ||
        _emailError(store) != null ||
        _pwError(store) != null ||
        _confirmPwError(store) != null) {
      return;
    }

    final submittedRegType = _regType;
    final submittedEmail = _emailCtrl.text.trim();
    final submittedPhone = _phoneCtrl.text.trim();
    final submittedCompany = _companyCodeCtrl.text.trim().toUpperCase();
    final dept = _departments[_deptIndex];

    setState(() {
      _submitting = true;
      _alertText = null;
    });

    final AuthOutcome res;
    try {
      res = await store.registerCustomerAsync(
        regType: submittedRegType,
        companyCode: submittedCompany,
        deptVi: dept[0],
        deptJa: dept[1],
        deptEn: dept[2],
        name: _nameCtrl.text,
        phone: submittedPhone,
        email: submittedEmail,
        password: _pwCtrl.text,
      );
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }

    if (!mounted) return;

    if (!res.ok) {
      setState(() {
        if (res.msgId == 'MSG-WEB-E04') {
          _remoteErrors = {..._remoteErrors, 'phone': 'MSG-WEB-E04'};
        } else if (res.msgId == 'MSG-WEB-E06') {
          _remoteErrors = {..._remoteErrors, 'email': 'MSG-WEB-E06'};
        } else if (res.msgId == 'MSG-AUTH-E02') {
          _remoteErrors = {..._remoteErrors, 'company_code': 'MSG-AUTH-E02'};
        }
        _alertTone = NoriAlertTone.error;
        _alertText = store.msgText(
          res.msgId ?? 'MSG-COM-E02',
          fieldTri: res.fieldTri,
        );
      });
      return;
    }

    setState(() {
      _alertTone = NoriAlertTone.ok;
      _alertText = store.msgText(res.msgId!);
      _nameCtrl.clear();
      _phoneCtrl.clear();
      _emailCtrl.clear();
      _pwCtrl.clear();
      _confirmPwCtrl.clear();
      _touched.clear();
      _remoteErrors = <String, String>{};
    });

    await _showRegistrationCheckMailDialog(
      store: store,
      isSpot: submittedRegType == 'spot',
      email: submittedEmail,
      phone: submittedPhone,
      companyCode: submittedCompany,
    );
  }

  Future<void> _showRegistrationCheckMailDialog({
    required CustomerStore store,
    required bool isSpot,
    required String email,
    required String phone,
    required String companyCode,
  }) async {
    if (!mounted) return;
    final lang = store.lang;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return Dialog(
          key: const Key('dlg_signup_check_mail'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.mark_email_read_rounded,
                        color: Color(0xFF15803D),
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isSpot
                        ? bi(
                            lang,
                            'Đăng ký thành công!\nVui lòng kiểm tra Email',
                            '登録完了！\n確認メールをご確認ください',
                            'Registration Complete!\nPlease Check Your Email',
                          )
                        : bi(
                            lang,
                            'Đã gửi hồ sơ đăng ký!\nVui lòng kiểm tra Email',
                            '申請完了！\n確認メールをご確認ください',
                            'Request Submitted!\nPlease Check Your Email',
                          ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: NoriTheme.text,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.alternate_email_rounded,
                              size: 16,
                              color: NoriTheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                email,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: NoriTheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          bi(
                            lang,
                            'Tài khoản đăng nhập: $phone hoặc $email',
                            'ログインID：$phone または $email',
                            'Login ID: $phone or $email',
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isSpot
                        ? bi(
                            lang,
                            'Hệ thống đã gửi email xác nhận kích hoạt về địa chỉ Email của bạn (hãy kiểm tra cả hộp thư Spam/Quảng cáo). Bạn có thể đăng nhập ngay bằng SĐT/Email và mật khẩu vừa tạo.',
                            '登録メールアドレス宛に有効化完了メールを送信しました（迷惑メールフォルダもご確認ください）。設定したパスワードで今すぐログインできます。',
                            'We have sent an activation confirmation email to your inbox (please check Spam/Promotions as well). You can sign in now using your phone/email and the password you set.',
                          )
                        : bi(
                            lang,
                            'Hệ thống đã gửi email xác nhận tiếp nhận đăng ký vào doanh nghiệp $companyCode. Ngay khi Quản lý công ty (R03) hoặc Admin phê duyệt, bạn sẽ nhận được email kích hoạt để đăng nhập.',
                            '企業（$companyCode）への登録受付メールを送信しました。管理者（R03）の承認が完了次第、有効化通知メールをお送りいたします。',
                            'We have sent a confirmation email for your request to join $companyCode. You will receive an activation email as soon as your Corporate Manager (R03) or Admin approves your account.',
                          ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF475569),
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 42,
                    child: ElevatedButton(
                      key: const Key('btn_signup_go_login'),
                      onPressed: () {
                        Navigator.of(dialogCtx).pop();
                        store.navigate(CustomerScreenId.scrCus001);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NoriTheme.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        bi(
                          lang,
                          'Đăng nhập ngay',
                          'ログイン画面へ',
                          'Go to Sign In',
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    key: const Key('btn_signup_stay'),
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                    child: Text(
                      bi(lang, 'Đóng', '閉じる', 'Close'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final isSpot = _regType == 'spot';

    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: NoriTheme.authBackgroundGradient,
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              decoration: BoxDecoration(
                color: NoriTheme.surface,
                borderRadius: BorderRadius.circular(16),
                boxShadow: NoriTheme.authCardShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Image.asset(
                          'assets/logo/app_logo.png',
                          width: 32,
                          height: 32,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          bi(
                            lang,
                            'Đăng ký tài khoản',
                            'アカウント新規登録',
                            'Create Account',
                          ),
                          style: const TextStyle(
                            color: NoriTheme.text,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      NoriLangPillDropdown(
                        currentLang: lang,
                        onSelected: store.setLang,
                        compact: true,
                        lightSurface: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_alertText != null) ...[
                        NoriAlert(text: _alertText!, tone: _alertTone),
                        const SizedBox(height: 12),
                      ],

                      // Account Type Selector (R05 Individual vs R04 Corporate)
                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Loại tài khoản khách hàng',
                          '顧客登録区分',
                          'Customer Account Type',
                        ),
                        requiredField: true,
                      ),
                      DropdownButtonFormField<String>(
                        key: const Key('sel_reg_type'),
                        initialValue: _regType,
                        isExpanded: true,
                        items: [
                          DropdownMenuItem(
                            value: 'spot',
                            child: Text(
                              bi(
                                lang,
                                '🚘 Khách hàng cá nhân (R05 — Kích hoạt ngay)',
                                '🚘 個人顧客（R05・即時利用可）',
                                '🚘 Individual (R05 — Instant Activation)',
                              ),
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'corp',
                            child: Text(
                              bi(
                                lang,
                                '🏢 Nhân viên doanh nghiệp (R04 — Chờ R03 duyệt)',
                                '🏢 法人社員（R04・R03承認制）',
                                '🏢 Corporate Staff (R04 — Manager Approval)',
                              ),
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _regType = val;
                              _alertText = null;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 10),

                      NoriAlert(
                        tone: NoriAlertTone.info,
                        text: isSpot
                            ? bi(
                                lang,
                                'Khách hàng cá nhân (R05) được kích hoạt ngay để tự đặt chuyến lẻ (Spot).',
                                '個人顧客（R05）は登録完了後すぐにスポット配車をご予約いただけます。',
                                'Individual accounts (R05) activate immediately to book single trips.',
                              )
                            : bi(
                                lang,
                                'Nhân viên doanh nghiệp (R04) nhập Mã công ty và chờ Quản lý (R03) phê duyệt tại tab Duyệt / Km.',
                                '法人社員（R04）は企業コードを入力し、法人管理者（R03）の承認後に利用可能です。',
                                'Corporate employees (R04) enter a Company Code and wait for R03 manager approval.',
                              ),
                      ),
                      const SizedBox(height: 12),

                      if (!isSpot) ...[
                        NoriFieldLabel(
                          label: bi(
                            lang,
                            'Mã doanh nghiệp',
                            '企業コード',
                            'Company Code',
                          ),
                          requiredField: true,
                        ),
                        TextField(
                          key: const Key('inp_reg_company_code'),
                          controller: _companyCodeCtrl,
                          textCapitalization: TextCapitalization.characters,
                          onChanged: (_) =>
                              _touch('companyCode', store, checkRemote: true),
                          decoration: InputDecoration(
                            hintText: bi(
                              lang,
                              'Nhập mã doanh nghiệp',
                              '企業コードを入力',
                              'Enter company code',
                            ),
                            errorText: _companyCodeError(store),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: _presetCodes.map((code) {
                            final active =
                                _companyCodeCtrl.text.trim().toUpperCase() ==
                                    code;
                            return GestureDetector(
                              onTap: () {
                                _companyCodeCtrl.text = code;
                                setState(() {
                                  _remoteErrors.remove('company_code');
                                });
                              },
                              child: NoriBadge(
                                label: code,
                                tone: active
                                    ? NoriBadgeTone.info
                                    : NoriBadgeTone.neutral,
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),
                        NoriFieldLabel(
                          label: bi(
                            lang,
                            'Phòng ban',
                            '所属部署',
                            'Department',
                          ),
                          requiredField: true,
                        ),
                        DropdownButtonFormField<int>(
                          key: const Key('sel_reg_dept'),
                          initialValue: _deptIndex,
                          isExpanded: true,
                          items: List.generate(_departments.length, (i) {
                            final d = _departments[i];
                            return DropdownMenuItem(
                              value: i,
                              child: Text(
                                bi(lang, d[0], d[1], d[2]),
                                style: const TextStyle(fontSize: 13.5),
                              ),
                            );
                          }),
                          onChanged: (v) {
                            if (v != null) setState(() => _deptIndex = v);
                          },
                        ),
                        const SizedBox(height: 12),
                      ],

                      NoriFieldLabel(
                        label: bi(lang, 'Họ và tên', '氏名', 'Full Name'),
                        requiredField: true,
                      ),
                      TextField(
                        key: const Key('inp_reg_name'),
                        controller: _nameCtrl,
                        onChanged: (_) => _touch('name', store),
                        decoration: InputDecoration(
                          hintText: bi(
                            lang,
                            'Nhập họ và tên',
                            '氏名を入力',
                            'Enter full name',
                          ),
                          errorText: _nameError(store),
                        ),
                      ),
                      const SizedBox(height: 12),

                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Số điện thoại',
                          '電話番号',
                          'Phone Number',
                        ),
                        requiredField: true,
                      ),
                      TextField(
                        key: const Key('inp_reg_phone'),
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        onChanged: (_) =>
                            _touch('phone', store, checkRemote: true),
                        decoration: InputDecoration(
                          hintText: bi(
                            lang,
                            'Nhập số điện thoại',
                            '電話番号を入力',
                            'Enter phone number',
                          ),
                          errorText: _phoneError(store),
                        ),
                      ),
                      const SizedBox(height: 12),

                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Email',
                          'メールアドレス',
                          'Email',
                        ),
                        requiredField: true,
                      ),
                      TextField(
                        key: const Key('inp_reg_email'),
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        onChanged: (_) =>
                            _touch('email', store, checkRemote: true),
                        decoration: InputDecoration(
                          hintText: bi(
                            lang,
                            'Nhập địa chỉ email',
                            'メールアドレスを入力',
                            'Enter email address',
                          ),
                          errorText: _emailError(store),
                        ),
                      ),
                      const SizedBox(height: 12),

                      NoriFieldLabel(
                        label: bi(lang, 'Mật khẩu', 'パスワード', 'Password'),
                        requiredField: true,
                      ),
                      TextField(
                        key: const Key('inp_reg_pw'),
                        controller: _pwCtrl,
                        obscureText: _obscurePw,
                        onChanged: (_) => _touch('pw', store),
                        decoration: InputDecoration(
                          hintText: bi(
                            lang,
                            'Nhập mật khẩu',
                            'パスワードを入力',
                            'Enter password',
                          ),
                          errorText: _pwError(store),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscurePw = !_obscurePw),
                            icon: Icon(
                              _obscurePw
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 19,
                              color: NoriTheme.textSub,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      PasswordRulesPills(lang: lang, password: _pwCtrl.text),
                      const SizedBox(height: 12),

                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Xác nhận mật khẩu',
                          'パスワード（確認）',
                          'Confirm Password',
                        ),
                        requiredField: true,
                      ),
                      TextField(
                        key: const Key('inp_reg_confirm_pw'),
                        controller: _confirmPwCtrl,
                        obscureText: _obscureConfirmPw,
                        onChanged: (_) => _touch('confirmPw', store),
                        decoration: InputDecoration(
                          hintText: bi(
                            lang,
                            'Nhập lại mật khẩu',
                            'パスワードを再入力',
                            'Re-enter password',
                          ),
                          errorText: _confirmPwError(store),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                                () => _obscureConfirmPw = !_obscureConfirmPw),
                            icon: Icon(
                              _obscureConfirmPw
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 19,
                              color: NoriTheme.textSub,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton(
                          key: const Key('btn_submit_corp_reg'),
                          onPressed: _submitting ? null : () => _submit(store),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: NoriTheme.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: _submitting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.3,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  isSpot
                                      ? bi(
                                          lang,
                                          '✅ Đăng ký & Kích hoạt ngay',
                                          '✅ 登録してすぐ利用する',
                                          '✅ Sign Up & Activate Now',
                                        )
                                      : bi(
                                          lang,
                                          '📨 Gửi đăng ký chờ Quản lý duyệt',
                                          '📨 登録申請（管理者承認待ち）',
                                          '📨 Submit Registration',
                                        ),
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),

                      const SizedBox(height: 12),
                      Center(
                        child: TextButton(
                          key: const Key('lnk_back_cus_login'),
                          onPressed: () =>
                              store.navigate(CustomerScreenId.scrCus001),
                          child: Text(
                            bi(
                              lang,
                              '← Quay lại đăng nhập',
                              '← ログインへ戻る',
                              '← Back to Sign In',
                            ),
                            style: const TextStyle(
                              color: Color(0xFF475569),
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
  }
}
