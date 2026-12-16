import 'dart:async';
import 'package:flutter/material.dart';

import '../core/theme/nori_driver_theme.dart';
import '../services/nori_driver_api_client.dart';
import '../state/driver_store.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_001 — Driver App Login (Phone / Email + Password + Modern Face ID & Fingerprint)
class ScrDrv001Login extends StatefulWidget {
  const ScrDrv001Login({super.key, required this.store});

  final DriverStore store;

  @override
  State<ScrDrv001Login> createState() => _ScrDrv001LoginState();
}

class _ScrDrv001LoginState extends State<ScrDrv001Login> {
  final TextEditingController _loginCtrl = TextEditingController();
  final TextEditingController _pwCtrl = TextEditingController();
  bool _obscurePw = true;
  bool _loginTouched = false;
  bool _pwTouched = false;
  String? _errorMsg;
  bool _submitting = false;

  DriverStore get _store => widget.store;

  String? _loginInlineError() {
    if (!_loginTouched) return null;
    final clean = _loginCtrl.text.trim();
    if (clean.isEmpty) {
      return _store.msg(
        'MSG-COM-E02',
        fieldVi: 'Số điện thoại hoặc Email',
        fieldJa: '電話番号またはメールアドレス',
        fieldEn: 'Phone Number or Email',
      );
    }
    final isEmail = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(clean);
    final normPhone = clean.replaceAll(RegExp(r'[\s\-().]'), '');
    final isPhone = RegExp(r'^\d{9,11}$').hasMatch(normPhone);
    if (!isEmail && !isPhone) {
      return _store.msg('MSG-COM-E04');
    }
    return null;
  }

  String? _pwInlineError() {
    if (!_pwTouched) return null;
    if (_pwCtrl.text.trim().isEmpty) {
      return _store.msg(
        'MSG-COM-E02',
        fieldVi: 'Mật khẩu',
        fieldJa: 'パスワード',
        fieldEn: 'Password',
      );
    }
    return null;
  }

  @override
  void dispose() {
    _loginCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  void _quickFillDemo(String phone, String pw) {
    setState(() {
      _loginCtrl.text = phone;
      _pwCtrl.text = pw;
      _loginTouched = false;
      _pwTouched = false;
      _errorMsg = null;
    });
  }

  Future<void> _handleSignIn() async {
    if (_submitting) return;
    setState(() {
      _loginTouched = true;
      _pwTouched = true;
    });
    if (_loginInlineError() != null || _pwInlineError() != null) {
      return;
    }
    setState(() {
      _errorMsg = null;
      _submitting = true;
    });
    final err = await _store.signInWithCredentials(
      identifier: _loginCtrl.text,
      password: _pwCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _errorMsg = err;
    });
  }

  Future<void> _handleBiometric({required bool isFingerprint}) async {
    if (_submitting) return;
    if (!_store.isBiometricEnabled) {
      setState(() {
        _errorMsg = _store.bi(
          'Đăng nhập Face ID / Vân tay đang tắt trong Cài đặt. Vui lòng đăng nhập bằng mật khẩu.',
          '設定で生体認証ログインが無効になっています。パスワードでログインしてください。',
          'Biometric sign-in is disabled in Settings. Please sign in with your password.',
        );
      });
      return;
    }

    if (NoriDriverApiClient.isTestEnv) {
      final err =
          await _store.authenticateBiometric(isFingerprint: isFingerprint);
      if (err != null && mounted) {
        setState(() => _errorMsg = err);
      }
      return;
    }

    setState(() => _errorMsg = null);
    final err = await showModalBottomSheet<String?>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _DriverBiometricScanSheet(
        store: _store,
        isFingerprint: isFingerprint,
      ),
    );
    if (!mounted) return;
    if (err != null && err.isNotEmpty) {
      setState(() => _errorMsg = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bioEnabled = _store.isBiometricEnabled;

    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: NoriColors.authBackgroundGradient,
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: NoriCard(
              borderRadius: 20,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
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
                              'NORI PARTNER',
                              style: TextStyle(
                                color: NoriColors.tealDark,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.7,
                              ),
                            ),
                            Text(
                              _store.bi(
                                'NORI · App Tài xế',
                                'NORI · 運転手アプリ',
                                'NORI · Driver App',
                              ),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: NoriColors.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                      NoriLangDropdownPill(
                        store: _store,
                        lightSurface: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  Text(
                    _store.bi(
                      'Đăng nhập ca làm việc',
                      '乗務アカウントにログイン',
                      'Driver Sign In',
                    ),
                    style: const TextStyle(
                      fontSize: 18.5,
                      fontWeight: FontWeight.w800,
                      color: NoriColors.text,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _store.bi(
                      'Nhận lịch điều phối, dẫn đường GPS & chat dịch tự động',
                      '配車スケジュール・GPSナビ・自動翻訳チャット',
                      'Dispatch schedule, GPS navigation & auto-translated chat',
                    ),
                    style: const TextStyle(
                      fontSize: 12.2,
                      color: NoriColors.textSub,
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_errorMsg != null) ...[
                    NoriAlertBanner(
                      key: const ValueKey('lbl_drv_auth_msg'),
                      text: _errorMsg!,
                      tone: NoriAlertTone.error,
                    ),
                    const SizedBox(height: 14),
                  ],

                  _RequiredLabel(
                    text: _store.bi(
                      'Số điện thoại hoặc Email',
                      '電話番号またはメールアドレス',
                      'Phone Number or Email',
                    ),
                  ),
                  const SizedBox(height: 5),
                  TextField(
                    key: const ValueKey('inp_drv_login'),
                    controller: _loginCtrl,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    maxLength: 100,
                    onChanged: (_) => setState(() {
                      _loginTouched = true;
                      _errorMsg = null;
                    }),
                    decoration: InputDecoration(
                      counterText: '',
                      prefixIcon: const Icon(
                        Icons.person_outline_rounded,
                        size: 19,
                        color: NoriColors.textSub,
                      ),
                      errorText: _loginInlineError(),
                      hintText: _store.bi(
                        '0912345678 hoặc hung.driver@nori-car.vn',
                        '0912345678 またはメール',
                        '0912345678 or driver email',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  _RequiredLabel(
                    text: _store.bi(
                      'Mật khẩu',
                      'パスワード',
                      'Password',
                    ),
                  ),
                  const SizedBox(height: 5),
                  TextField(
                    key: const ValueKey('inp_drv_pw'),
                    controller: _pwCtrl,
                    obscureText: _obscurePw,
                    textInputAction: TextInputAction.done,
                    maxLength: 64,
                    onChanged: (_) => setState(() {
                      _pwTouched = true;
                      _errorMsg = null;
                    }),
                    onSubmitted: (_) => _handleSignIn(),
                    decoration: InputDecoration(
                      counterText: '',
                      prefixIcon: const Icon(
                        Icons.lock_outline_rounded,
                        size: 19,
                        color: NoriColors.textSub,
                      ),
                      hintText: '••••••••',
                      errorText: _pwInlineError(),
                      suffixIcon: IconButton(
                        key: const ValueKey('btn_eye_drv_pw'),
                        onPressed: () {
                          setState(() => _obscurePw = !_obscurePw);
                        },
                        icon: Icon(
                          _obscurePw
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 19,
                          color: NoriColors.textSub,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Demo Quick-Fill Chips
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _DemoFillChip(
                        label: 'D01 Hùng (HN · B2)',
                        onTap: () => _quickFillDemo(
                          '0912345678',
                          'Nori2026',
                        ),
                      ),
                      _DemoFillChip(
                        label: 'D06 Chiến (HP · D2)',
                        onTap: () => _quickFillDemo(
                          '0917890123',
                          'Nori2026',
                        ),
                      ),
                      _DemoFillChip(
                        label: 'D07 Tưởng (JS · E)',
                        onTap: () => _quickFillDemo(
                          '0918901234',
                          'Nori2026',
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),
                  SizedBox(
                    height: 46,
                    child: FilledButton.icon(
                      key: const ValueKey('btn_drv_login'),
                      onPressed: _submitting ? null : _handleSignIn,
                      style: FilledButton.styleFrom(
                        backgroundColor: NoriColors.teal,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: _submitting
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.login_rounded, size: 18),
                      label: Text(
                        _submitting
                            ? _store.bi(
                                'Đang đăng nhập...',
                                'ログイン中...',
                                'Signing in...',
                              )
                            : _store.bi(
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
                          color: NoriColors.divider,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          _store.bi(
                            'hoặc mở khóa nhanh',
                            'または生体認証',
                            'or biometric unlock',
                          ),
                          style: const TextStyle(
                            fontSize: 11.2,
                            fontWeight: FontWeight.w600,
                            color: NoriColors.textSub,
                          ),
                        ),
                      ),
                      const Expanded(
                        child: Divider(
                          height: 1,
                          thickness: 1,
                          color: NoriColors.divider,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 11),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _DriverBiometricPill(
                        buttonKey: const ValueKey('btn_drv_face_id'),
                        enabled: bioEnabled,
                        icon: CustomPaint(
                          size: const Size(19, 19),
                          painter: _DriverFaceIdPainter(
                            color: bioEnabled
                                ? NoriColors.tealDark
                                : NoriColors.textSub,
                          ),
                        ),
                        label: 'Face ID',
                        onTap: () => _handleBiometric(isFingerprint: false),
                      ),
                      const SizedBox(width: 10),
                      _DriverBiometricPill(
                        buttonKey: const ValueKey('btn_drv_fingerprint'),
                        enabled: bioEnabled,
                        icon: Icon(
                          Icons.fingerprint_rounded,
                          size: 20,
                          color: bioEnabled
                              ? NoriColors.tealDark
                              : NoriColors.textSub,
                        ),
                        label: _store.bi('Vân tay', '指紋認証', 'Touch ID'),
                        onTap: () => _handleBiometric(isFingerprint: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        bioEnabled
                            ? Icons.verified_user_outlined
                            : Icons.lock_person_outlined,
                        size: 12.5,
                        color: NoriColors.textSub,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _store.enrolledBiometricLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.2,
                            color: NoriColors.textSub,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),
                  const Divider(height: 1, color: NoriColors.divider),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      InkWell(
                        key: const ValueKey('lnk_drv_forgot_pw'),
                        onTap: () => _store.navigateTo('SCR_DRV_002'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            _store.bi(
                              'Quên mật khẩu?',
                              'パスワードをお忘れの方',
                              'Forgot password?',
                            ),
                            style: const TextStyle(
                              color: NoriColors.tealDark,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      Text(
                        _store.bi(
                          'Tài khoản do công ty cấp',
                          '会社発行アカウント',
                          'Company-issued account',
                        ),
                        style: const TextStyle(
                          color: NoriColors.textSub,
                          fontSize: 11.5,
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

class _DriverBiometricPill extends StatelessWidget {
  const _DriverBiometricPill({
    required this.buttonKey,
    required this.enabled,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Key buttonKey;
  final bool enabled;
  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bgColor = enabled
        ? NoriColors.tealLight.withValues(alpha: 0.72)
        : NoriColors.surfaceMuted;
    final borderColor = enabled ? NoriColors.tealBorder : NoriColors.divider;
    final fgColor = enabled ? NoriColors.tealDark : NoriColors.textSub;

    return Material(
      color: bgColor,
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
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.8,
                  fontWeight: FontWeight.w700,
                  color: fgColor,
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

class _DriverBiometricScanSheet extends StatefulWidget {
  const _DriverBiometricScanSheet({
    required this.store,
    required this.isFingerprint,
  });

  final DriverStore store;
  final bool isFingerprint;

  @override
  State<_DriverBiometricScanSheet> createState() =>
      _DriverBiometricScanSheetState();
}

class _DriverBiometricScanSheetState extends State<_DriverBiometricScanSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  bool _verified = false;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
    unawaited(_runVerification());
  }

  Future<void> _runVerification() async {
    final results = await Future.wait<dynamic>([
      widget.store.authenticateBiometric(isFingerprint: widget.isFingerprint),
      Future<void>.delayed(const Duration(milliseconds: 520)),
    ]);
    if (!mounted || _cancelled) return;
    final err = results.first as String?;
    if (err == null) {
      setState(() => _verified = true);
      await Future<void>.delayed(const Duration(milliseconds: 220));
    }
    if (!mounted || _cancelled) return;
    Navigator.of(context).pop(err ?? '');
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x400F172A),
                    blurRadius: 28,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _pulseCtrl,
                    builder: (context, _) {
                      final scale = 0.94 + (_pulseCtrl.value * 0.10);
                      return Transform.scale(
                        scale: _verified ? 1.0 : scale,
                        child: Container(
                          width: 68,
                          height: 68,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _verified
                                ? NoriColors.successLight
                                : NoriColors.tealLight,
                            border: Border.all(
                              color: _verified
                                  ? NoriColors.success
                                  : NoriColors.tealBorder,
                              width: 1.6,
                            ),
                          ),
                          child: _verified
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 34,
                                  color: NoriColors.success,
                                )
                              : (widget.isFingerprint
                                  ? const Icon(
                                      Icons.fingerprint_rounded,
                                      size: 36,
                                      color: NoriColors.tealDark,
                                    )
                                  : const CustomPaint(
                                      size: Size(34, 34),
                                      painter: _DriverFaceIdPainter(
                                        color: NoriColors.tealDark,
                                      ),
                                    )),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _verified
                        ? s.bi(
                            'Xác thực thành công',
                            '認証が完了しました',
                            'Authenticated',
                          )
                        : (widget.isFingerprint
                            ? s.bi(
                                'Xác thực Vân tay',
                                '指紋認証（Touch ID）',
                                'Touch ID Verification',
                              )
                            : s.bi(
                                'Xác thực Face ID',
                                '顔認証（Face ID）',
                                'Face ID Verification',
                              )),
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: NoriColors.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.enrolledBiometricLabel,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: NoriColors.tealDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.bi(
                      'Đang xác thực & đồng bộ ca chạy ngày hôm nay...',
                      '生体認証と本日の乗務データを同期しています...',
                      'Verifying & syncing today\'s shift schedule...',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: NoriColors.textSub,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextButton(
                    onPressed: () {
                      _cancelled = true;
                      Navigator.of(context).pop(null);
                    },
                    child: Text(
                      s.bi('Hủy', 'キャンセル', 'Cancel'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: NoriColors.textSub,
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

class _DriverFaceIdPainter extends CustomPainter {
  const _DriverFaceIdPainter({required this.color});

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

    final brackets = Path()
      ..moveTo(pad, pad + arm)
      ..lineTo(pad, pad + r)
      ..quadraticBezierTo(pad, pad, pad + r, pad)
      ..lineTo(pad + arm, pad)
      ..moveTo(w - pad - arm, pad)
      ..lineTo(w - pad - r, pad)
      ..quadraticBezierTo(w - pad, pad, w - pad, pad + r)
      ..lineTo(w - pad, pad + arm)
      ..moveTo(w - pad, h - pad - arm)
      ..lineTo(w - pad, h - pad - r)
      ..quadraticBezierTo(w - pad, h - pad, w - pad - r, h - pad)
      ..lineTo(w - pad - arm, h - pad)
      ..moveTo(pad + arm, h - pad)
      ..lineTo(pad + r, h - pad)
      ..quadraticBezierTo(pad, h - pad, pad, h - pad - r)
      ..lineTo(pad, h - pad - arm);
    canvas.drawPath(brackets, stroke);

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

    final nose = Path()
      ..moveTo(w * 0.50, h * 0.36)
      ..lineTo(w * 0.50, h * 0.52)
      ..lineTo(w * 0.45, h * 0.52);
    canvas.drawPath(nose, stroke);

    final smile = Path()
      ..moveTo(w * 0.36, h * 0.64)
      ..quadraticBezierTo(w * 0.50, h * 0.74, w * 0.64, h * 0.64);
    canvas.drawPath(smile, stroke);
  }

  @override
  bool shouldRepaint(covariant _DriverFaceIdPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _RequiredLabel extends StatelessWidget {
  const _RequiredLabel({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: NoriColors.textSecondary,
        ),
        children: const [
          TextSpan(
            text: ' *',
            style: TextStyle(
              color: NoriColors.danger,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _DemoFillChip extends StatelessWidget {
  const _DemoFillChip({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: NoriColors.tealLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: NoriColors.tealBorder),
        ),
        child: Text(
          '⚡ $label',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: NoriColors.tealDark,
          ),
        ),
      ),
    );
  }
}
