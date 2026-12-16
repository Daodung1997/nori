import 'dart:async';
import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../services/nori_api_client.dart';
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
  bool _submitting = false;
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

  String _resolveAuthErrorText(CustomerStore store, AuthOutcome res) {
    if (res.msgId == 'MSG-AUTH-BIO-OFF') {
      return bi(
        store.lang,
        'Đăng nhập Face ID / Vân tay đang tắt trong Cài đặt. Vui lòng đăng nhập bằng mật khẩu.',
        '設定で生体認証ログインが無効になっています。パスワードでログインしてください。',
        'Biometric sign-in is disabled in Settings. Please sign in with your password.',
      );
    }
    if (res.msgId == 'MSG-AUTH-BIO-EXPIRED') {
      return bi(
        store.lang,
        'Phiên sinh trắc học đã hết hạn hoặc bị thu hồi. Vui lòng đăng nhập lại bằng mật khẩu.',
        '生体認証セッションの有効期限が切れています。パスワードで再度ログインしてください。',
        'Biometric session expired or revoked. Please sign in with your password.',
      );
    }
    return store.msgText(
      res.msgId ?? 'MSG-AUTH-E02',
      fieldTri: res.fieldTri,
    );
  }

  @override
  void dispose() {
    _identCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleLogin(CustomerStore store) async {
    if (_submitting) return;
    setState(() {
      _identTouched = true;
      _pwTouched = true;
    });
    if (_identError(store) != null || _pwError(store) != null) {
      return;
    }
    setState(() {
      _submitting = true;
      _alertText = null;
    });
    final res =
        await store.loginWithCredentialsAsync(_identCtrl.text, _pwCtrl.text);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (!res.ok) {
        _alertTone = res.isWarning ? NoriAlertTone.warn : NoriAlertTone.error;
        _alertText = _resolveAuthErrorText(store, res);
      } else {
        _alertText = null;
      }
    });
  }

  Future<void> _handleBiometric(
    CustomerStore store, {
    required bool isFingerprint,
  }) async {
    if (_submitting) return;
    if (!store.isBiometricEnabled) {
      setState(() {
        _alertTone = NoriAlertTone.warn;
        _alertText = _resolveAuthErrorText(
          store,
          const AuthOutcome(
            ok: false,
            msgId: 'MSG-AUTH-BIO-OFF',
            isWarning: true,
          ),
        );
      });
      return;
    }

    if (NoriCustomerApiClient.isTestEnv) {
      final res =
          await store.authenticateBiometric(isFingerprint: isFingerprint);
      if (!res.ok && mounted) {
        setState(() {
          _alertTone = res.isWarning ? NoriAlertTone.warn : NoriAlertTone.error;
          _alertText = _resolveAuthErrorText(store, res);
        });
      }
      return;
    }

    setState(() => _alertText = null);
    final outcome = await showModalBottomSheet<AuthOutcome?>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _CustomerBiometricScanSheet(
        store: store,
        isFingerprint: isFingerprint,
      ),
    );
    if (!mounted || outcome == null) return;
    if (!outcome.ok) {
      setState(() {
        _alertTone =
            outcome.isWarning ? NoriAlertTone.warn : NoriAlertTone.error;
        _alertText = _resolveAuthErrorText(store, outcome);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final bioEnabled = store.isBiometricEnabled;

    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: NoriTheme.authBackgroundGradient,
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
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
                                color: NoriTheme.primaryDark,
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
                      'Customer Sign In',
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
                    textInputAction: TextInputAction.next,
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
                        '0901234567 hoặc tanaka@sakura-vn.co.jp',
                        '0901234567 またはメール',
                        '0901234567 or customer email',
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
                    textInputAction: TextInputAction.done,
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

                  // Quick Demo Credentials Helper (same crisp pill style as Driver App)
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
                    child: FilledButton.icon(
                      key: const Key('btn_login_phone'),
                      onPressed:
                          _submitting ? null : () => _handleLogin(store),
                      style: FilledButton.styleFrom(
                        backgroundColor: NoriTheme.primary,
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
                            ? bi(
                                lang,
                                'Đang đăng nhập...',
                                'ログイン中...',
                                'Signing in...',
                              )
                            : bi(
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

                  // Modern Compact Biometric Quick Sign-In Bar directly below Login button (1:1 design parity with Driver App)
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
                      _CustomerBiometricPill(
                        buttonKey: const Key('btn_face_id'),
                        enabled: bioEnabled,
                        icon: CustomPaint(
                          size: const Size(19, 19),
                          painter: _FaceIdVectorPainter(
                            color: bioEnabled
                                ? NoriTheme.primaryDark
                                : NoriTheme.textSub,
                          ),
                        ),
                        label: 'Face ID',
                        onTap: () =>
                            _handleBiometric(store, isFingerprint: false),
                      ),
                      const SizedBox(width: 10),
                      _CustomerBiometricPill(
                        buttonKey: const Key('btn_fingerprint'),
                        enabled: bioEnabled,
                        icon: Icon(
                          Icons.fingerprint_rounded,
                          size: 20,
                          color: bioEnabled
                              ? NoriTheme.primaryDark
                              : NoriTheme.textSub,
                        ),
                        label: bi(lang, 'Vân tay', '指紋認証', 'Touch ID'),
                        onTap: () =>
                            _handleBiometric(store, isFingerprint: true),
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
                        color: NoriTheme.textSub,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          store.enrolledBiometricLabel,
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
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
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
                                fontWeight: FontWeight.w700,
                                color: NoriTheme.primaryDark,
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

class _CustomerBiometricPill extends StatelessWidget {
  const _CustomerBiometricPill({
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
        ? const Color(0xFFDBEAFE).withValues(alpha: 0.72)
        : NoriTheme.pillBg;
    final borderColor =
        enabled ? const Color(0xFF93C5FD) : NoriTheme.border;
    final fgColor = enabled ? NoriTheme.primaryDark : NoriTheme.textSub;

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

class _CustomerBiometricScanSheet extends StatefulWidget {
  const _CustomerBiometricScanSheet({
    required this.store,
    required this.isFingerprint,
  });

  final CustomerStore store;
  final bool isFingerprint;

  @override
  State<_CustomerBiometricScanSheet> createState() =>
      _CustomerBiometricScanSheetState();
}

class _CustomerBiometricScanSheetState
    extends State<_CustomerBiometricScanSheet>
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
    final outcome = results.first as AuthOutcome;
    if (outcome.ok) {
      setState(() => _verified = true);
      await Future<void>.delayed(const Duration(milliseconds: 220));
    }
    if (!mounted || _cancelled) return;
    Navigator.of(context).pop(outcome);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.store.lang;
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
                                ? NoriTheme.successLight
                                : const Color(0xFFDBEAFE),
                            border: Border.all(
                              color: _verified
                                  ? NoriTheme.successBorder
                                  : const Color(0xFF93C5FD),
                              width: 1.6,
                            ),
                          ),
                          child: _verified
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 34,
                                  color: NoriTheme.success,
                                )
                              : (widget.isFingerprint
                                  ? const Icon(
                                      Icons.fingerprint_rounded,
                                      size: 36,
                                      color: NoriTheme.primaryDark,
                                    )
                                  : const CustomPaint(
                                      size: Size(34, 34),
                                      painter: _FaceIdVectorPainter(
                                        color: NoriTheme.primaryDark,
                                      ),
                                    )),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _verified
                        ? bi(
                            lang,
                            'Xác thực thành công',
                            '認証が完了しました',
                            'Authenticated',
                          )
                        : (widget.isFingerprint
                            ? bi(
                                lang,
                                'Xác thực Vân tay',
                                '指紋認証（Touch ID）',
                                'Touch ID Verification',
                              )
                            : bi(
                                lang,
                                'Xác thực Face ID',
                                '顔認証（Face ID）',
                                'Face ID Verification',
                              )),
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: NoriTheme.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.store.enrolledBiometricLabel,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: NoriTheme.primaryDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    bi(
                      lang,
                      'Đang xác thực & đồng bộ lịch xe ngày hôm nay...',
                      '生体認証と本日の配車データを同期しています...',
                      'Verifying & syncing today\'s trip schedule...',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: NoriTheme.textSub,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextButton(
                    onPressed: () {
                      _cancelled = true;
                      Navigator.of(context).pop(null);
                    },
                    child: Text(
                      bi(lang, 'Hủy', 'キャンセル', 'Cancel'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: NoriTheme.textSub,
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
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFDBEAFE).withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF93C5FD)),
        ),
        child: Text(
          '⚡ $label',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: NoriTheme.primaryDark,
          ),
        ),
      ),
    );
  }
}
