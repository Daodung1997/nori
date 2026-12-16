import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';

class ScrCus001Login extends StatefulWidget {
  const ScrCus001Login({super.key});

  @override
  State<ScrCus001Login> createState() => _ScrCus001LoginState();
}

class _ScrCus001LoginState extends State<ScrCus001Login> {
  final TextEditingController _identCtrl = TextEditingController();
  final TextEditingController _pwCtrl = TextEditingController();
  bool _obscurePw = true;
  bool _identTouched = false;
  bool _pwTouched = false;
  String? _alertText;
  NoriAlertTone _alertTone = NoriAlertTone.error;

  String? _identError(CustomerStore store) {
    if (!_identTouched) return null;
    final ident = _identCtrl.text.trim();
    if (ident.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const [
          'Số điện thoại hoặc Email',
          '電話番号またはメールアドレス',
          'Phone Number or Email',
        ],
      );
    }
    final isMail = CustomerStore.emailRegex.hasMatch(ident);
    final isPhone =
        CustomerStore.phoneRegex.hasMatch(CustomerStore.normPhone(ident));
    if (!isMail && !isPhone) {
      return store.msgText('MSG-COM-E04');
    }
    return null;
  }

  String? _pwError(CustomerStore store) {
    if (!_pwTouched) return null;
    if (_pwCtrl.text.trim().isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const ['Mật khẩu', 'パスワード', 'Password'],
      );
    }
    return null;
  }

  @override
  void dispose() {
    _identCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  void _handleLogin(CustomerStore store) {
    setState(() {
      _identTouched = true;
      _pwTouched = true;
    });
    if (_identError(store) != null || _pwError(store) != null) {
      return;
    }
    final res = store.loginWithCredentials(_identCtrl.text, _pwCtrl.text);
    if (!res.ok) {
      setState(() {
        _alertTone =
            res.isWarning ? NoriAlertTone.warn : NoriAlertTone.error;
        _alertText = store.msgText(
          res.msgId ?? 'MSG-AUTH-E02',
          fieldTri: res.fieldTri,
        );
      });
    } else {
      setState(() => _alertText = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final user = store.currentUser;

    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: NoriTheme.authBackgroundGradient,
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              decoration: BoxDecoration(
                color: NoriTheme.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFFE2E8F0).withValues(alpha: 0.9),
                ),
                boxShadow: NoriTheme.authCardShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/logo/app_logo.png',
                          width: 38,
                          height: 38,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'NORI BOOKING',
                              style: TextStyle(
                                color: NoriTheme.primary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.7,
                              ),
                            ),
                            Text(
                              bi(
                                lang,
                                'NORI · App Khách hàng',
                                'NORI · 顧客アプリ',
                                'NORI · Customer App',
                              ),
                              style: const TextStyle(
                                color: NoriTheme.text,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      NoriLangPillDropdown(
                        key: const Key('sel_cus_auth_lang'),
                        currentLang: lang,
                        onSelected: store.setLang,
                        compact: true,
                        lightSurface: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  Text(
                    bi(
                      lang,
                      'Đăng nhập tài khoản',
                      'アカウントにログイン',
                      'Sign In to Your Account',
                    ),
                    style: const TextStyle(
                      fontSize: 18.5,
                      fontWeight: FontWeight.w800,
                      color: NoriTheme.text,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    bi(
                      lang,
                      'Đặt xe doanh nghiệp & theo dõi lộ trình GPS thời gian thực',
                      '法人配車予約・リアルタイムGPS追跡',
                      'Corporate ride booking & realtime GPS route tracking',
                    ),
                    style: const TextStyle(
                      fontSize: 12.2,
                      color: NoriTheme.textSub,
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_alertText != null) ...[
                    NoriAlert(
                      text: _alertText!,
                      tone: _alertTone,
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Phone or Email Field
                  NoriFieldLabel(
                    label: bi(
                      lang,
                      'Số điện thoại hoặc Email',
                      '電話番号またはメールアドレス',
                      'Phone Number or Email',
                    ),
                    requiredField: true,
                  ),
                  TextField(
                    key: const Key('inp_phone'),
                    controller: _identCtrl,
                    keyboardType: TextInputType.emailAddress,
                    onChanged: (_) => setState(() {
                      _identTouched = true;
                      _alertText = null;
                    }),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(
                        Icons.person_outline_rounded,
                        size: 19,
                        color: NoriTheme.textSub,
                      ),
                      hintText: bi(
                        lang,
                        'Nhập Số điện thoại hoặc Email',
                        '電話番号またはメールアドレス',
                        'Enter phone number or email',
                      ),
                      errorText: _identError(store),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Password Field with Show/Hide Eye
                  NoriFieldLabel(
                    label: bi(lang, 'Mật khẩu', 'パスワード', 'Password'),
                    requiredField: true,
                  ),
                  TextField(
                    key: const Key('inp_app_pw'),
                    controller: _pwCtrl,
                    obscureText: _obscurePw,
                    onChanged: (_) => setState(() {
                      _pwTouched = true;
                      _alertText = null;
                    }),
                    onSubmitted: (_) => _handleLogin(store),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(
                        Icons.lock_outline_rounded,
                        size: 19,
                        color: NoriTheme.textSub,
                      ),
                      hintText: '••••••••',
                      errorText: _pwError(store),
                      suffixIcon: IconButton(
                        key: const Key('btn_eye_cus_pw'),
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
                  const SizedBox(height: 10),

                  // Quick Demo Credentials Helper
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _DemoAccountChip(
                        label: 'Tanaka (R04)',
                        onTap: () {
                          setState(() {
                            _identCtrl.text = '0901234567';
                            _pwCtrl.text = 'Nori2026';
                            _identTouched = false;
                            _pwTouched = false;
                            _alertText = null;
                          });
                        },
                      ),
                      _DemoAccountChip(
                        label: 'Phạm Thu Hà (R03)',
                        onTap: () {
                          setState(() {
                            _identCtrl.text = '0908889999';
                            _pwCtrl.text = 'Nori2026';
                            _identTouched = false;
                            _pwTouched = false;
                            _alertText = null;
                          });
                        },
                      ),
                      _DemoAccountChip(
                        label: 'Takahashi (R05)',
                        onTap: () {
                          setState(() {
                            _identCtrl.text = 'mio.takahashi@gmail.com';
                            _pwCtrl.text = 'Nori2026';
                            _identTouched = false;
                            _pwTouched = false;
                            _alertText = null;
                          });
                        },
                      ),
                      _DemoAccountChip(
                        label: 'Bảo (Pending R04)',
                        onTap: () {
                          setState(() {
                            _identCtrl.text = '0987654321';
                            _pwCtrl.text = 'Nori2026';
                            _identTouched = false;
                            _pwTouched = false;
                            _alertText = null;
                          });
                        },
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      key: const Key('btn_login_phone'),
                      onPressed: () => _handleLogin(store),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NoriTheme.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.login_rounded, size: 18),
                      label: Text(
                        bi(
                          lang,
                          'Đăng nhập',
                          'ログイン',
                          'Sign In',
                        ),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),

                  // Modern Compact Biometric Quick Sign-In Bar directly below Login button
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                        child: Divider(
                          height: 1,
                          thickness: 1,
                          color: Color(0xFFE2E8F0),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          bi(
                            lang,
                            'hoặc mở khóa nhanh',
                            'または生体認証',
                            'or biometric unlock',
                          ),
                          style: const TextStyle(
                            fontSize: 11.2,
                            fontWeight: FontWeight.w600,
                            color: NoriTheme.textSub,
                          ),
                        ),
                      ),
                      const Expanded(
                        child: Divider(
                          height: 1,
                          thickness: 1,
                          color: Color(0xFFE2E8F0),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 11),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _CompactBiometricButton(
                        buttonKey: const Key('btn_face_id'),
                        icon: const CustomPaint(
                          size: Size(19, 19),
                          painter: _FaceIdVectorPainter(
                            color: NoriTheme.primary,
                          ),
                        ),
                        label: 'Face ID',
                        onTap: () => store.loginWithFaceId(isFingerprint: false),
                      ),
                      const SizedBox(width: 10),
                      _CompactBiometricButton(
                        buttonKey: const Key('btn_fingerprint'),
                        icon: const Icon(
                          Icons.fingerprint_rounded,
                          size: 20,
                          color: NoriTheme.primary,
                        ),
                        label: bi(lang, 'Vân tay', '指紋認証', 'Touch ID'),
                        onTap: () => store.loginWithFaceId(isFingerprint: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.verified_user_outlined,
                        size: 12.5,
                        color: NoriTheme.textSub,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '${user.name} · ${user.phone}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.2,
                            color: NoriTheme.textSub,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            key: const Key('lnk_cus_forgot_pw'),
                            onPressed: () =>
                                store.navigate(CustomerScreenId.scrCus003),
                            style: TextButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              minimumSize: const Size(0, 32),
                            ),
                            child: Text(
                              bi(
                                lang,
                                'Quên mật khẩu?',
                                'パスワードをお忘れの方',
                                'Forgot password?',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: NoriTheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            key: const Key('lnk_cus_register'),
                            onPressed: () =>
                                store.navigate(CustomerScreenId.scrCus002),
                            style: TextButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              minimumSize: const Size(0, 32),
                            ),
                            child: Text(
                              bi(
                                lang,
                                'Đăng ký tài khoản mới',
                                '新規アカウント登録',
                                'Create account',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: NoriTheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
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

class _CompactBiometricButton extends StatelessWidget {
  const _CompactBiometricButton({
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Key buttonKey;
  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: NoriTheme.primaryLight.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        key: buttonKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: NoriTheme.primaryBorder.withValues(alpha: 0.85),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12.8,
                  fontWeight: FontWeight.w700,
                  color: NoriTheme.primary,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FaceIdVectorPainter extends CustomPainter {
  const _FaceIdVectorPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final pad = w * 0.08;
    final arm = w * 0.25;
    final r = w * 0.14;

    // 4 iOS-style rounded scanner brackets
    final brackets = Path()
      // Top-left
      ..moveTo(pad, pad + arm)
      ..lineTo(pad, pad + r)
      ..quadraticBezierTo(pad, pad, pad + r, pad)
      ..lineTo(pad + arm, pad)
      // Top-right
      ..moveTo(w - pad - arm, pad)
      ..lineTo(w - pad - r, pad)
      ..quadraticBezierTo(w - pad, pad, w - pad, pad + r)
      ..lineTo(w - pad, pad + arm)
      // Bottom-right
      ..moveTo(w - pad, h - pad - arm)
      ..lineTo(w - pad, h - pad - r)
      ..quadraticBezierTo(w - pad, h - pad, w - pad - r, h - pad)
      ..lineTo(w - pad - arm, h - pad)
      // Bottom-left
      ..moveTo(pad + arm, h - pad)
      ..lineTo(pad + r, h - pad)
      ..quadraticBezierTo(pad, h - pad, pad, h - pad - r)
      ..lineTo(pad, h - pad - arm);
    canvas.drawPath(brackets, stroke);

    // Eyes
    canvas.drawLine(
      Offset(w * 0.35, h * 0.34),
      Offset(w * 0.35, h * 0.43),
      stroke,
    );
    canvas.drawLine(
      Offset(w * 0.65, h * 0.34),
      Offset(w * 0.65, h * 0.43),
      stroke,
    );

    // Nose contour
    final nose = Path()
      ..moveTo(w * 0.50, h * 0.36)
      ..lineTo(w * 0.50, h * 0.52)
      ..lineTo(w * 0.45, h * 0.52);
    canvas.drawPath(nose, stroke);

    // Gentle smile arc
    final smile = Path()
      ..moveTo(w * 0.36, h * 0.64)
      ..quadraticBezierTo(w * 0.50, h * 0.74, w * 0.64, h * 0.64);
    canvas.drawPath(smile, stroke);
  }

  @override
  bool shouldRepaint(covariant _FaceIdVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DemoAccountChip extends StatelessWidget {
  const _DemoAccountChip({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: NoriTheme.pillBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: NoriTheme.border),
        ),
        child: Text(
          '⚡ $label',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: NoriTheme.textBody,
          ),
        ),
      ),
    );
  }
}
