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

part 'scr_cus_001_login_widgets.dart';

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
