import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/theme/nori_driver_theme.dart';
import '../services/nori_driver_api_client.dart';
import '../services/nori_transport.dart';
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
    if (!_store.hasEnrolledBiometric) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetCtx) => _DriverBiometricSetupGuideSheet(
          store: _store,
          isFingerprint: isFingerprint,
        ),
      );
      return;
    }

    if (NoriDriverApiClient.isTestEnv) {
      final err =
          await _store.authenticateBiometric(isFingerprint: isFingerprint);
      if (err != null && err != '__CANCELLED__' && mounted) {
        setState(() => _errorMsg = err);
      }
      return;
    }

    setState(() => _errorMsg = null);
    final sensorStatus = await requestPlatformBiometricPrompt(
      title: isFingerprint
          ? _store.bi('Đăng nhập bằng Vân tay', '指紋認証でログイン', 'Sign in with Touch ID')
          : _store.bi('Đăng nhập bằng Face ID', 'Face IDでログイン', 'Sign in with Face ID'),
      subtitle: _store.enrolledBiometricLabel,
      description: _store.bi(
        'Xác thực sinh trắc học để mở khóa ca làm việc đã liên kết trên thiết bị này.',
        'この端末にリンクされた乗務アカウントのロックを解除します。',
        'Verify biometrics to unlock the driver account linked on this device.',
      ),
      cancelLabel: _store.bi('Hủy', 'キャンセル', 'Cancel'),
      userId: _store.enrolledBiometricDriverId ?? '',
      userName: _store.enrolledBiometricName ?? '',
      isEnrollment: false,
    );
    if (!mounted || sensorStatus == 'CANCELLED') return;
    if (sensorStatus == 'NOT_ENROLLED') {
      setState(() {
        _errorMsg = _store.bi(
          'Thiết bị chưa cài đặt Face ID hoặc Vân tay trong Cài đặt hệ thống của điện thoại.',
          '端末のシステム設定にFace IDまたは指紋が登録されていません。',
          'No Face ID or Fingerprint is registered in your device OS Settings.',
        );
      });
      return;
    }
    if (sensorStatus == 'FAILED') {
      setState(() {
        _errorMsg = _store.bi(
          'Không nhận diện được sinh trắc học. Vui lòng thử lại hoặc đăng nhập bằng mật khẩu.',
          '生体認証に失敗しました。もう一度お試しいただくかパスワードでログインしてください。',
          'Biometric verification failed. Please try again or sign in with your password.',
        );
      });
      return;
    }

    if (sensorStatus == 'SUCCESS') {
      setState(() => _submitting = true);
      final err = await _store.authenticateBiometric(
        isFingerprint: isFingerprint,
        skipPlatformPrompt: true,
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        if (err != null && err != '__CANCELLED__') {
          _errorMsg = err;
        }
      });
      return;
    }

    // Desktop browser without hardware biometric authenticator ('SOFT_CONFIRM')
    final err = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _DriverBiometricScanSheet(
        store: _store,
        isFingerprint: isFingerprint,
      ),
    );
    if (!mounted) return;
    if (err != null && err.isNotEmpty && err != '__CANCELLED__') {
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
                      prefixIcon: const SizedBox(
                        width: 42,
                        height: 42,
                        child: Center(
                          child: CustomPaint(
                            size: Size(18, 18),
                            painter: _DrvUserOutlinePainter(
                              color: NoriColors.textSub,
                            ),
                          ),
                        ),
                      ),
                      errorText: _loginInlineError(),
                      hintText: _store.bi(
                        'Nhập số điện thoại hoặc email',
                        '電話番号またはメールアドレスを入力',
                        'Enter phone number or email',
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
                      prefixIcon: const SizedBox(
                        width: 42,
                        height: 42,
                        child: Center(
                          child: CustomPaint(
                            size: Size(18, 18),
                            painter: _DrvLockOutlinePainter(
                              color: NoriColors.textSub,
                            ),
                          ),
                        ),
                      ),
                      hintText: _store.bi(
                        'Nhập mật khẩu',
                        'パスワードを入力',
                        'Enter password',
                      ),
                      errorText: _pwInlineError(),
                      suffixIcon: IconButton(
                        key: const ValueKey('btn_eye_drv_pw'),
                        onPressed: () {
                          setState(() => _obscurePw = !_obscurePw);
                        },
                        icon: CustomPaint(
                          size: const Size(19, 19),
                          painter: _DrvEyePainter(
                            color: NoriColors.textSub,
                            crossed: !_obscurePw,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 2 Fixed Test Accounts with 2 Distinct Dispatch / Contract Rules
                  Container(
                    key: const ValueKey('box_drv_demo_accounts'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _store.bi(
                            '🧪 Tài khoản Test chuẩn (Chạm để điền nhanh — 2 mô hình điều phối):',
                            '🧪 テスト用乗務アカウント（2種類の契約運行ルール・タップで自動入力）:',
                            '🧪 Standard Driver Test Accounts (Tap to fill — 2 dispatch models):',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.1,
                            fontWeight: FontWeight.w700,
                            color: NoriColors.textSub,
                          ),
                        ),
                        const SizedBox(height: 7),
                        _DrvDemoAccountTile(
                          tileKey: const ValueKey('btn_demo_drv_fixed'),
                          badgeText: 'HĐ Cố định · FIXED',
                          titleText: 'Nguyễn Văn Hùng · 0912-345-678',
                          ruleText: _store.bi(
                            'HĐ tháng C01 (Chuyên gia Tanaka · Camry 5c) · 4 chặng nối tiếp',
                            '専属固定契約 C01（田中様 · Camry 5席）· 本日4区間連続',
                            'Dedicated Contract C01 (Tanaka · Camry 5-seat) · 4 legs today',
                          ),
                          accentBg: const Color(0xFFD1FAE5),
                          accentBorder: const Color(0xFF6EE7B7),
                          accentText: NoriColors.tealDark,
                          onTap: () {
                            setState(() {
                              _loginCtrl.text = '0912345678';
                              _pwCtrl.text = 'Nori@2026';
                              _loginTouched = false;
                              _pwTouched = false;
                              _errorMsg = null;
                            });
                          },
                        ),
                        const SizedBox(height: 6),
                        _DrvDemoAccountTile(
                          tileKey: const ValueKey('btn_demo_drv_shared'),
                          badgeText: 'HĐ Xe chung · SHARED',
                          titleText: 'Phó Đức Trung · 0913-456-789',
                          ruleText: _store.bi(
                            'HĐ xe chung C02 (Đón nhiều khách VP Sakura · 7c) · 3 chặng sạch',
                            '部署共有契約 C02（サクラ複数乗客 · 7席）· 本日3区間',
                            'Shared Dept Contract C02 (Multi-passenger · 7-seat) · 3 legs',
                          ),
                          accentBg: const Color(0xFFDBEAFE),
                          accentBorder: const Color(0xFF93C5FD),
                          accentText: NoriColors.primary,
                          onTap: () {
                            setState(() {
                              _loginCtrl.text = '0913456789';
                              _pwCtrl.text = 'Nori@2026';
                              _loginTouched = false;
                              _pwTouched = false;
                              _errorMsg = null;
                            });
                          },
                        ),
                      ],
                    ),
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
                          : const CustomPaint(
                              size: Size(18, 18),
                              painter: _DrvLoginArrowPainter(
                                color: Colors.white,
                              ),
                            ),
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
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 10,
                    runSpacing: 8,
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
                      _DriverBiometricPill(
                        buttonKey: const ValueKey('btn_drv_fingerprint'),
                        enabled: bioEnabled,
                        icon: CustomPaint(
                          size: const Size(19, 19),
                          painter: _DriverFingerprintPainter(
                            color: bioEnabled
                                ? NoriColors.tealDark
                                : NoriColors.textSub,
                          ),
                        ),
                        label: _store.bi('Vân tay', '指紋認証', 'Touch ID'),
                        onTap: () => _handleBiometric(isFingerprint: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_store.hasEnrolledBiometric)
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CustomPaint(
                              size: Size(13, 13),
                              painter: _DrvShieldCheckPainter(
                                color: NoriColors.success,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                _store.enrolledBiometricLabel,
                                key: const ValueKey('lbl_drv_bio_enrolled_account'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.4,
                                  color: NoriColors.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        InkWell(
                          key: const ValueKey('btn_drv_unlink_bio'),
                          onTap: () => _store.revokeBiometricEnrollment(),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Text(
                              _store.bi(
                                'Hủy liên kết',
                                '解除',
                                'Unlink',
                              ),
                              style: const TextStyle(
                                fontSize: 11,
                                color: NoriColors.danger,
                                fontWeight: FontWeight.w700,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      _store.bi(
                        'Chưa kích hoạt trên thiết bị này · Đăng nhập lần đầu để cài đặt',
                        'この端末では未設定 · 初回ログイン後に有効化できます',
                        'Not set up on this device · Sign in once to enable',
                      ),
                      key: const ValueKey('lbl_drv_bio_unenrolled_hint'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11.1,
                        color: NoriColors.textSub,
                        fontWeight: FontWeight.w500,
                      ),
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
      widget.store.authenticateBiometric(
        isFingerprint: widget.isFingerprint,
        skipPlatformPrompt: true,
      ),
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
                              ? const CustomPaint(
                                  size: Size(32, 32),
                                  painter: _DrvCheckPainter(
                                    color: NoriColors.success,
                                  ),
                                )
                              : (widget.isFingerprint
                                  ? const CustomPaint(
                                      size: Size(34, 34),
                                      painter: _DriverFingerprintPainter(
                                        color: NoriColors.tealDark,
                                      ),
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

class _DriverBiometricSetupGuideSheet extends StatelessWidget {
  const _DriverBiometricSetupGuideSheet({
    required this.store,
    required this.isFingerprint,
  });

  final DriverStore store;
  final bool isFingerprint;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Container(
              key: const ValueKey('dlg_drv_bio_setup_guide'),
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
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
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 56,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: NoriColors.tealLight,
                        shape: BoxShape.circle,
                        border: Border.all(color: NoriColors.tealBorder),
                      ),
                      child: CustomPaint(
                        size: const Size(28, 28),
                        painter: isFingerprint
                            ? const _DriverFingerprintPainter(
                                color: NoriColors.tealDark,
                              )
                            : const _DriverFaceIdPainter(
                                color: NoriColors.tealDark,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    store.bi(
                      'Chưa thiết lập trên thiết bị này',
                      'この端末では生体認証が未設定です',
                      'Not Set Up on This Device Yet',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16.2,
                      fontWeight: FontWeight.w800,
                      color: NoriColors.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    store.bi(
                      'Để bảo mật ca chạy, ứng dụng không mặc định gán tài khoản tài xế trước khi bạn cấp quyền. Vui lòng thực hiện 2 bước chuẩn sau:',
                      'セキュリティ保護のため、初回許可なしに運転手アカウントは紐付けられません。以下の手順で設定してください：',
                      'For shift security, no driver account is pre-bound before explicit authorization. Please follow 2 quick steps:',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.1,
                      height: 1.4,
                      color: NoriColors.textSub,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: NoriColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: NoriColors.divider),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          store.bi(
                            '① Đăng nhập lần đầu bằng Số điện thoại / Email & Mật khẩu.',
                            '① 初回は電話番号／メールとパスワードでログインします。',
                            '① Sign in once with your Phone / Email & Password.',
                          ),
                          style: const TextStyle(
                            fontSize: 12.1,
                            fontWeight: FontWeight.w700,
                            color: NoriColors.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          store.bi(
                            '② Bấm «Cấp quyền & Kích hoạt» trên thông báo sau khi vào màn Ca chạy, hoặc bật trong ⚙️ Cài đặt tài khoản.',
                            '② ログイン直後の許可ポップアップ、または ⚙️ アカウント設定から有効化します。',
                            '② Tap "Authorize & Enable" on the post-login prompt, or toggle it on anytime in ⚙️ Account Settings.',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.38,
                            color: NoriColors.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 42,
                    child: FilledButton(
                      key: const ValueKey('btn_drv_bio_guide_close'),
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: NoriColors.teal,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      child: Text(
                        store.bi(
                          'Đã hiểu — Đăng nhập bằng mật khẩu',
                          '了解 · パスワードでログイン',
                          'Got it — Sign in with password',
                        ),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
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

class _DrvUserOutlinePainter extends CustomPainter {
  const _DrvUserOutlinePainter({required this.color});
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

    canvas.drawCircle(Offset(w * 0.50, h * 0.33), w * 0.19, stroke);
    final shoulders = Path()
      ..moveTo(w * 0.17, h * 0.85)
      ..quadraticBezierTo(w * 0.19, h * 0.61, w * 0.50, h * 0.61)
      ..quadraticBezierTo(w * 0.81, h * 0.61, w * 0.83, h * 0.85);
    canvas.drawPath(shoulders, stroke);
  }

  @override
  bool shouldRepaint(covariant _DrvUserOutlinePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DrvLockOutlinePainter extends CustomPainter {
  const _DrvLockOutlinePainter({required this.color});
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

    final body = RRect.fromLTRBR(
      w * 0.20,
      h * 0.45,
      w * 0.80,
      h * 0.86,
      Radius.circular(w * 0.11),
    );
    canvas.drawRRect(body, stroke);

    final shackle = Path()
      ..moveTo(w * 0.32, h * 0.45)
      ..lineTo(w * 0.32, h * 0.31)
      ..arcToPoint(
        Offset(w * 0.68, h * 0.31),
        radius: Radius.circular(w * 0.18),
      )
      ..lineTo(w * 0.68, h * 0.45);
    canvas.drawPath(shackle, stroke);

    canvas.drawLine(
      Offset(w * 0.50, h * 0.61),
      Offset(w * 0.50, h * 0.71),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _DrvLockOutlinePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DrvEyePainter extends CustomPainter {
  const _DrvEyePainter({required this.color, required this.crossed});
  final Color color;
  final bool crossed;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final eye = Path()
      ..moveTo(w * 0.10, h * 0.50)
      ..quadraticBezierTo(w * 0.50, h * 0.16, w * 0.90, h * 0.50)
      ..quadraticBezierTo(w * 0.50, h * 0.84, w * 0.10, h * 0.50);
    canvas.drawPath(eye, stroke);
    canvas.drawCircle(Offset(w * 0.50, h * 0.50), w * 0.13, stroke);

    if (crossed) {
      canvas.drawLine(
        Offset(w * 0.18, h * 0.82),
        Offset(w * 0.82, h * 0.18),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DrvEyePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.crossed != crossed;
}

class _DrvLoginArrowPainter extends CustomPainter {
  const _DrvLoginArrowPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final door = Path()
      ..moveTo(w * 0.56, h * 0.16)
      ..lineTo(w * 0.78, h * 0.16)
      ..quadraticBezierTo(w * 0.86, h * 0.16, w * 0.86, h * 0.24)
      ..lineTo(w * 0.86, h * 0.76)
      ..quadraticBezierTo(w * 0.86, h * 0.84, w * 0.78, h * 0.84)
      ..lineTo(w * 0.56, h * 0.84);
    canvas.drawPath(door, stroke);

    canvas.drawLine(
      Offset(w * 0.14, h * 0.50),
      Offset(w * 0.64, h * 0.50),
      stroke,
    );
    final head = Path()
      ..moveTo(w * 0.46, h * 0.32)
      ..lineTo(w * 0.64, h * 0.50)
      ..lineTo(w * 0.46, h * 0.68);
    canvas.drawPath(head, stroke);
  }

  @override
  bool shouldRepaint(covariant _DrvLoginArrowPainter oldDelegate) =>
      oldDelegate.color != color;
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

class _DriverFingerprintPainter extends CustomPainter {
  const _DriverFingerprintPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final center = Offset(w * 0.50, h * 0.50);

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: w * 0.39),
      -math.pi * 0.82,
      math.pi * 0.64,
      false,
      stroke,
    );

    final midRidge = Path()
      ..moveTo(w * 0.21, h * 0.56)
      ..quadraticBezierTo(w * 0.20, h * 0.24, w * 0.50, h * 0.22)
      ..quadraticBezierTo(w * 0.80, h * 0.24, w * 0.79, h * 0.62);
    canvas.drawPath(midRidge, stroke);

    final lowerFlankLeft = Path()
      ..moveTo(w * 0.22, h * 0.70)
      ..quadraticBezierTo(w * 0.21, h * 0.80, w * 0.18, h * 0.86);
    canvas.drawPath(lowerFlankLeft, stroke);

    final innerArch = Path()
      ..moveTo(w * 0.32, h * 0.84)
      ..lineTo(w * 0.34, h * 0.52)
      ..arcToPoint(
        Offset(w * 0.66, h * 0.52),
        radius: Radius.circular(w * 0.16),
      )
      ..quadraticBezierTo(w * 0.66, h * 0.74, w * 0.62, h * 0.88);
    canvas.drawPath(innerArch, stroke);

    final core = Path()
      ..moveTo(w * 0.50, h * 0.48)
      ..quadraticBezierTo(w * 0.50, h * 0.72, w * 0.46, h * 0.90);
    canvas.drawPath(core, stroke);
  }

  @override
  bool shouldRepaint(covariant _DriverFingerprintPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DrvShieldCheckPainter extends CustomPainter {
  const _DrvShieldCheckPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final shield = Path()
      ..moveTo(w * 0.50, h * 0.08)
      ..lineTo(w * 0.86, h * 0.22)
      ..lineTo(w * 0.86, h * 0.50)
      ..quadraticBezierTo(w * 0.86, h * 0.78, w * 0.50, h * 0.92)
      ..quadraticBezierTo(w * 0.14, h * 0.78, w * 0.14, h * 0.50)
      ..lineTo(w * 0.14, h * 0.22)
      ..close();
    canvas.drawPath(shield, stroke);

    final check = Path()
      ..moveTo(w * 0.34, h * 0.51)
      ..lineTo(w * 0.46, h * 0.63)
      ..lineTo(w * 0.68, h * 0.39);
    canvas.drawPath(check, stroke);
  }

  @override
  bool shouldRepaint(covariant _DrvShieldCheckPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DrvCheckPainter extends CustomPainter {
  const _DrvCheckPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(w * 0.20, h * 0.53)
      ..lineTo(w * 0.42, h * 0.75)
      ..lineTo(w * 0.80, h * 0.29);
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant _DrvCheckPainter oldDelegate) =>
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

class _DrvDemoAccountTile extends StatelessWidget {
  const _DrvDemoAccountTile({
    required this.tileKey,
    required this.badgeText,
    required this.titleText,
    required this.ruleText,
    required this.accentBg,
    required this.accentBorder,
    required this.accentText,
    required this.onTap,
  });

  final Key tileKey;
  final String badgeText;
  final String titleText;
  final String ruleText;
  final Color accentBg;
  final Color accentBorder;
  final Color accentText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: tileKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accentBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      titleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w800,
                        color: NoriColors.text,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6.5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accentBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badgeText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.2,
                        fontWeight: FontWeight.w800,
                        color: accentText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2.5),
              Text(
                ruleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.9,
                  fontWeight: FontWeight.w600,
                  color: NoriColors.textSub,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
