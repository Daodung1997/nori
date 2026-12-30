import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../services/nori_api_client.dart';
import '../services/nori_transport.dart';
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
    if (res.msgId == 'MSG-AUTH-BIO-NOT-SETUP' ||
        res.msgId == 'MSG-AUTH-BIO-OFF') {
      return bi(
        store.lang,
        'Chưa thiết lập Face ID / Vân tay trên thiết bị này. Vui lòng đăng nhập lần đầu bằng mật khẩu để cấp quyền.',
        'この端末では生体認証が未設定です。初回はパスワードでログインして有効化してください。',
        'Face ID / Fingerprint is not set up on this device yet. Please sign in once with your password to authorize.',
      );
    }
    if (res.msgId == 'MSG-AUTH-BIO-OS-NONE') {
      return bi(
        store.lang,
        'Thiết bị chưa cài đặt Face ID hoặc Vân tay trong Cài đặt hệ thống của điện thoại.',
        '端末のシステム設定にFace IDまたは指紋が登録されていません。',
        'No Face ID or Fingerprint is registered in your device OS Settings.',
      );
    }
    if (res.msgId == 'MSG-AUTH-BIO-FAILED') {
      return bi(
        store.lang,
        'Không nhận diện được sinh trắc học. Vui lòng thử lại hoặc đăng nhập bằng mật khẩu.',
        '生体認証に失敗しました。もう一度お試しいただくかパスワードでログインしてください。',
        'Biometric verification failed. Please try again or sign in with your password.',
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
    if (!store.hasEnrolledBiometric) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetCtx) => _CustomerBiometricSetupGuideSheet(
          store: store,
          isFingerprint: isFingerprint,
        ),
      );
      return;
    }

    if (NoriCustomerApiClient.isTestEnv) {
      final res =
          await store.authenticateBiometric(isFingerprint: isFingerprint);
      if (!res.ok && res.msgId != 'MSG-AUTH-BIO-CANCELLED' && mounted) {
        setState(() {
          _alertTone = res.isWarning ? NoriAlertTone.warn : NoriAlertTone.error;
          _alertText = _resolveAuthErrorText(store, res);
        });
      }
      return;
    }

    setState(() => _alertText = null);
    final sensorStatus = await requestPlatformBiometricPrompt(
      title: isFingerprint
          ? bi(store.lang, 'Đăng nhập bằng Vân tay', '指紋認証でログイン', 'Sign in with Touch ID')
          : bi(store.lang, 'Đăng nhập bằng Face ID', 'Face IDでログイン', 'Sign in with Face ID'),
      subtitle: store.enrolledBiometricLabel,
      description: bi(
        store.lang,
        'Xác thực sinh trắc học để mở khóa tài khoản đã liên kết trên thiết bị này.',
        'この端末にリンクされたアカウントのロックを解除します。',
        'Verify biometrics to unlock the account linked on this device.',
      ),
      cancelLabel: bi(store.lang, 'Hủy', 'キャンセル', 'Cancel'),
      userId: store.enrolledBiometricAccountId ?? '',
      userName: store.enrolledBiometricName ?? '',
      isEnrollment: false,
    );
    if (!mounted || sensorStatus == 'CANCELLED') return;
    if (sensorStatus == 'NOT_ENROLLED') {
      setState(() {
        _alertTone = NoriAlertTone.warn;
        _alertText = _resolveAuthErrorText(
          store,
          const AuthOutcome(
            ok: false,
            msgId: 'MSG-AUTH-BIO-OS-NONE',
            isWarning: true,
          ),
        );
      });
      return;
    }
    if (sensorStatus == 'FAILED') {
      setState(() {
        _alertTone = NoriAlertTone.error;
        _alertText = _resolveAuthErrorText(
          store,
          const AuthOutcome(ok: false, msgId: 'MSG-AUTH-BIO-FAILED'),
        );
      });
      return;
    }

    if (sensorStatus == 'SUCCESS') {
      setState(() => _submitting = true);
      final outcome = await store.authenticateBiometric(
        isFingerprint: isFingerprint,
        skipPlatformPrompt: true,
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        if (!outcome.ok && outcome.msgId != 'MSG-AUTH-BIO-CANCELLED') {
          _alertTone =
              outcome.isWarning ? NoriAlertTone.warn : NoriAlertTone.error;
          _alertText = _resolveAuthErrorText(store, outcome);
        }
      });
      return;
    }

    // Desktop browser without hardware biometric authenticator ('SOFT_CONFIRM')
    final outcome = await showModalBottomSheet<AuthOutcome?>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _CustomerBiometricScanSheet(
        store: store,
        isFingerprint: isFingerprint,
      ),
    );
    if (!mounted || outcome == null) return;
    if (!outcome.ok && outcome.msgId != 'MSG-AUTH-BIO-CANCELLED') {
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

                  // Phone or Email Field (Pure Vector User Icon + Unified Placeholder)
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
                      prefixIcon: const SizedBox(
                        width: 42,
                        height: 42,
                        child: Center(
                          child: CustomPaint(
                            size: Size(18, 18),
                            painter: _UserOutlineVectorPainter(
                              color: NoriTheme.textSub,
                            ),
                          ),
                        ),
                      ),
                      hintText: bi(
                        lang,
                        'Nhập số điện thoại hoặc email',
                        '電話番号またはメールアドレスを入力',
                        'Enter phone number or email',
                      ),
                      errorText: _identError(store),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Password Field (Pure Vector Lock & Eye Icons + Unified Placeholder)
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
                      prefixIcon: const SizedBox(
                        width: 42,
                        height: 42,
                        child: Center(
                          child: CustomPaint(
                            size: Size(18, 18),
                            painter: _LockOutlineVectorPainter(
                              color: NoriTheme.textSub,
                            ),
                          ),
                        ),
                      ),
                      hintText: bi(
                        lang,
                        'Nhập mật khẩu',
                        'パスワードを入力',
                        'Enter password',
                      ),
                      errorText: _pwError(store),
                      suffixIcon: IconButton(
                        key: const Key('btn_eye_cus_pw'),
                        onPressed: () =>
                            setState(() => _obscurePw = !_obscurePw),
                        icon: CustomPaint(
                          size: const Size(19, 19),
                          painter: _EyeVectorPainter(
                            color: NoriTheme.textSub,
                            crossed: !_obscurePw,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 2 Fixed Test Accounts with 2 Distinct RBAC & Scheduling Rules
                  Container(
                    key: const Key('box_cus_demo_accounts'),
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
                          bi(
                            lang,
                            '🧪 Tài khoản Test chuẩn (Chạm để điền nhanh — 2 quyền khác nhau):',
                            '🧪 テスト用アカウント（2種類の権限・タップで自動入力）:',
                            '🧪 Standard Test Accounts (Tap to fill — 2 distinct rules):',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.1,
                            fontWeight: FontWeight.w700,
                            color: NoriTheme.textSub,
                          ),
                        ),
                        const SizedBox(height: 7),
                        _DemoAccountChip(
                          tileKey: const Key('btn_demo_cus_r03'),
                          badgeText: 'R03 · Quản lý DN',
                          titleText: 'Phạm Thu Hà · 0908-889-999',
                          ruleText: bi(
                            lang,
                            'SAKURA-VN · Duyệt nhân sự/đơn xe & Lịch xe chung C02',
                            'SAKURA-VN · 社員/配車承認・共有車スケジュール (C02)',
                            'SAKURA-VN · Approve staff/trips & Shared car schedule (C02)',
                          ),
                          accentBg: const Color(0xFFFEF3C7),
                          accentBorder: const Color(0xFFFCD34D),
                          accentText: const Color(0xFF92400E),
                          onTap: () {
                            setState(() {
                              _identCtrl.text = '0908889999';
                              _pwCtrl.text = 'Nori@2026';
                              _identTouched = false;
                              _pwTouched = false;
                              _alertText = null;
                            });
                          },
                        ),
                        const SizedBox(height: 6),
                        _DemoAccountChip(
                          tileKey: const Key('btn_demo_cus_r04'),
                          badgeText: 'R04 · Xe riêng HĐ',
                          titleText: 'Tanaka Kenji · 0901-234-567',
                          ruleText: bi(
                            lang,
                            'SAKURA-VN · HĐ cố định C01 (Camry 5c) · Tự đặt lịch thẳng',
                            'SAKURA-VN · 専属固定契約 C01 (Camry 5席) · 直接予約',
                            'SAKURA-VN · Dedicated car C01 (Camry 5-seat) · Direct booking',
                          ),
                          accentBg: const Color(0xFFDBEAFE),
                          accentBorder: const Color(0xFF93C5FD),
                          accentText: NoriTheme.primaryDark,
                          onTap: () {
                            setState(() {
                              _identCtrl.text = '0901234567';
                              _pwCtrl.text = 'Nori@2026';
                              _identTouched = false;
                              _pwTouched = false;
                              _alertText = null;
                            });
                          },
                        ),
                      ],
                    ),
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
                          : const CustomPaint(
                              size: Size(18, 18),
                              painter: _LoginArrowVectorPainter(
                                color: Colors.white,
                              ),
                            ),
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
                      Flexible(
                        child: _CustomerBiometricPill(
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
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: _CustomerBiometricPill(
                          buttonKey: const Key('btn_fingerprint'),
                          enabled: bioEnabled,
                          icon: CustomPaint(
                            size: const Size(19, 19),
                            painter: _FingerprintVectorPainter(
                              color: bioEnabled
                                  ? NoriTheme.primaryDark
                                  : NoriTheme.textSub,
                            ),
                          ),
                          label: bi(lang, 'Vân tay', '指紋認証', 'Touch ID'),
                          onTap: () =>
                              _handleBiometric(store, isFingerprint: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (store.hasEnrolledBiometric)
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
                              painter: _ShieldCheckVectorPainter(
                                color: NoriTheme.success,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                store.enrolledBiometricLabel,
                                key: const Key('lbl_bio_enrolled_account'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.4,
                                  color: NoriTheme.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        InkWell(
                          key: const Key('btn_unlink_bio'),
                          onTap: () => store.revokeBiometricEnrollment(),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Text(
                              bi(
                                lang,
                                'Hủy liên kết',
                                '解除',
                                'Unlink',
                              ),
                              style: const TextStyle(
                                fontSize: 11,
                                color: NoriTheme.danger,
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
                      bi(
                        lang,
                        'Chưa kích hoạt trên thiết bị này · Đăng nhập lần đầu để cài đặt',
                        'この端末では未設定 · 初回ログイン後に有効化できます',
                        'Not set up on this device · Sign in once to enable',
                      ),
                      key: const Key('lbl_bio_unenrolled_hint'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11.1,
                        color: NoriTheme.textSub,
                        fontWeight: FontWeight.w500,
                      ),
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
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.8,
                    fontWeight: FontWeight.w700,
                    color: fgColor,
                    letterSpacing: -0.1,
                  ),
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
      widget.store.authenticateBiometric(
        isFingerprint: widget.isFingerprint,
        skipPlatformPrompt: true,
      ),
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
                              ? const CustomPaint(
                                  size: Size(32, 32),
                                  painter: _CheckVectorPainter(
                                    color: NoriTheme.success,
                                  ),
                                )
                              : (widget.isFingerprint
                                  ? const CustomPaint(
                                      size: Size(34, 34),
                                      painter: _FingerprintVectorPainter(
                                        color: NoriTheme.primaryDark,
                                      ),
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

class _CustomerBiometricSetupGuideSheet extends StatelessWidget {
  const _CustomerBiometricSetupGuideSheet({
    required this.store,
    required this.isFingerprint,
  });

  final CustomerStore store;
  final bool isFingerprint;

  @override
  Widget build(BuildContext context) {
    final lang = store.lang;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Container(
              key: const Key('dlg_cus_bio_setup_guide'),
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
                        color: NoriTheme.primaryLight,
                        shape: BoxShape.circle,
                        border: Border.all(color: NoriTheme.primaryBorder),
                      ),
                      child: CustomPaint(
                        size: const Size(28, 28),
                        painter: isFingerprint
                            ? const _FingerprintVectorPainter(
                                color: NoriTheme.primaryDark,
                              )
                            : const _FaceIdVectorPainter(
                                color: NoriTheme.primaryDark,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    bi(
                      lang,
                      'Chưa thiết lập trên thiết bị này',
                      'この端末では生体認証が未設定です',
                      'Not Set Up on This Device Yet',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16.2,
                      fontWeight: FontWeight.w800,
                      color: NoriTheme.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    bi(
                      lang,
                      'Để bảo mật, ứng dụng không mặc định gán tài khoản sinh trắc học trước khi bạn cấp quyền. Vui lòng thực hiện 2 bước chuẩn sau:',
                      'セキュリティ保護のため、初回許可なしにアカウントは紐付けられません。以下の手順で設定してください：',
                      'For your security, no account is pre-bound before explicit authorization. Please follow 2 quick steps:',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.1,
                      height: 1.4,
                      color: NoriTheme.textSub,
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
                        Text(
                          bi(
                            lang,
                            '① Đăng nhập lần đầu bằng Số điện thoại / Email & Mật khẩu.',
                            '① 初回は電話番号／メールとパスワードでログインします。',
                            '① Sign in once with your Phone / Email & Password.',
                          ),
                          style: const TextStyle(
                            fontSize: 12.1,
                            fontWeight: FontWeight.w700,
                            color: NoriTheme.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          bi(
                            lang,
                            '② Bấm «Cấp quyền & Kích hoạt» trên thông báo sau khi vào trang chủ, hoặc bật trong ⚙️ Cài đặt tài khoản.',
                            '② ログイン直後の許可ポップアップ、または ⚙️ アカウント設定から有効化します。',
                            '② Tap "Authorize & Enable" on the post-login prompt, or toggle it on anytime in ⚙️ Account Settings.',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.38,
                            color: NoriTheme.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 42,
                    child: FilledButton(
                      key: const Key('btn_bio_guide_close'),
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: NoriTheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      child: Text(
                        bi(
                          lang,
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

class _UserOutlineVectorPainter extends CustomPainter {
  const _UserOutlineVectorPainter({required this.color});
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
  bool shouldRepaint(covariant _UserOutlineVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _LockOutlineVectorPainter extends CustomPainter {
  const _LockOutlineVectorPainter({required this.color});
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
  bool shouldRepaint(covariant _LockOutlineVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _EyeVectorPainter extends CustomPainter {
  const _EyeVectorPainter({required this.color, required this.crossed});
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
  bool shouldRepaint(covariant _EyeVectorPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.crossed != crossed;
}

class _LoginArrowVectorPainter extends CustomPainter {
  const _LoginArrowVectorPainter({required this.color});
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
  bool shouldRepaint(covariant _LoginArrowVectorPainter oldDelegate) =>
      oldDelegate.color != color;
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

class _FingerprintVectorPainter extends CustomPainter {
  const _FingerprintVectorPainter({required this.color});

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

    // Outer canopy ridge
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: w * 0.39),
      -math.pi * 0.82,
      math.pi * 0.64,
      false,
      stroke,
    );

    // Mid-outer left & right ridges
    final midLeft = Path()
      ..moveTo(w * 0.21, h * 0.56)
      ..quadraticBezierTo(w * 0.20, h * 0.24, w * 0.50, h * 0.22)
      ..quadraticBezierTo(w * 0.80, h * 0.24, w * 0.79, h * 0.62);
    canvas.drawPath(midLeft, stroke);

    final lowerFlankLeft = Path()
      ..moveTo(w * 0.22, h * 0.70)
      ..quadraticBezierTo(w * 0.21, h * 0.80, w * 0.18, h * 0.86);
    canvas.drawPath(lowerFlankLeft, stroke);

    // Inner biometric arch
    final innerArch = Path()
      ..moveTo(w * 0.32, h * 0.84)
      ..lineTo(w * 0.34, h * 0.52)
      ..arcToPoint(
        Offset(w * 0.66, h * 0.52),
        radius: Radius.circular(w * 0.16),
      )
      ..quadraticBezierTo(w * 0.66, h * 0.74, w * 0.62, h * 0.88);
    canvas.drawPath(innerArch, stroke);

    // Core fingerprint ridge
    final core = Path()
      ..moveTo(w * 0.50, h * 0.48)
      ..quadraticBezierTo(w * 0.50, h * 0.72, w * 0.46, h * 0.90);
    canvas.drawPath(core, stroke);
  }

  @override
  bool shouldRepaint(covariant _FingerprintVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ShieldCheckVectorPainter extends CustomPainter {
  const _ShieldCheckVectorPainter({required this.color});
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
  bool shouldRepaint(covariant _ShieldCheckVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _CheckVectorPainter extends CustomPainter {
  const _CheckVectorPainter({required this.color});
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
  bool shouldRepaint(covariant _CheckVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DemoAccountChip extends StatelessWidget {
  const _DemoAccountChip({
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
                        color: NoriTheme.text,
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
                  color: NoriTheme.textSub,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
