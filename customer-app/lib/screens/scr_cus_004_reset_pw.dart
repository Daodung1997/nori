import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../services/nori_api_client.dart';
import '../state/customer_store.dart';
import '../widgets/auth_stepper.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';
import '../widgets/password_rules_pills.dart';

class ScrCus004ResetPw extends StatefulWidget {
  const ScrCus004ResetPw({super.key});

  @override
  State<ScrCus004ResetPw> createState() => _ScrCus004ResetPwState();
}

class _ScrCus004ResetPwState extends State<ScrCus004ResetPw> {
  final TextEditingController _otpCtrl = TextEditingController();
  final TextEditingController _newPwCtrl = TextEditingController();
  final TextEditingController _confirmPwCtrl = TextEditingController();

  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _otpTouched = false;
  bool _newPwTouched = false;
  bool _confirmTouched = false;
  bool _resetComplete = false;
  bool _submitting = false;
  int _countdown = 60;
  Timer? _timer;

  String? _alertText;
  NoriAlertTone _alertTone = NoriAlertTone.info;
  bool _didInit = false;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  void _startCountdown() {
    _timer?.cancel();
    _countdown = 60;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_countdown <= 0) {
        t.cancel();
      } else {
        setState(() => _countdown--);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didInit) {
      final store = CustomerStoreScope.of(context);
      final preview = store.apiClient.lastOtpPreview;
      if (preview != null && preview.isNotEmpty) {
        _otpCtrl.text = preview;
      }
      if (store.resetOtpSent && store.resetTargetEmail.isNotEmpty) {
        _alertTone = NoriAlertTone.info;
        final suffix = NoriCustomerApiClient.isTestEnv
            ? ' (Mã demo: 682419)'
            : (preview != null && preview.isNotEmpty ? ' (OTP: $preview)' : '');
        _alertText = store.tr(
          '📧 Đã gửi mã OTP 6 số tới ${store.resetTargetEmail}$suffix — Vui lòng kiểm tra Email.',
          '📧 ${store.resetTargetEmail} 宛に6桁認証コードを送信しました$suffix',
          '📧 6-digit OTP sent to ${store.resetTargetEmail}$suffix — Please check your email.',
        );
      }
      _didInit = true;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _otpCtrl.dispose();
    _newPwCtrl.dispose();
    _confirmPwCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleResend(CustomerStore store) async {
    if (!NoriCustomerApiClient.isTestEnv && store.resetTargetEmail.isNotEmpty) {
      final res = await store.apiClient.requestOtp(
        email: store.resetTargetEmail,
        purpose: 'RESET_PW',
        uiLang: store.lang.code,
        appScope: 'CUSTOMER',
      );
      if (!mounted) return;
      if (!res.ok && res.statusCode != 0) {
        setState(() {
          _alertTone = NoriAlertTone.error;
          _alertText = store.tr(
            'Vui lòng chờ đủ 60 giây trước khi gửi lại mã OTP.',
            '再送信まで60秒お待ちください。',
            'Please wait 60 seconds before resending OTP.',
          );
        });
        return;
      }
    } else {
      store.resendPasswordResetOtp();
    }
    _startCountdown();
    final preview = store.apiClient.lastOtpPreview;
    if (preview != null && preview.isNotEmpty) {
      _otpCtrl.text = preview;
    }
    setState(() {
      _alertTone = NoriAlertTone.info;
      _alertText = store.tr(
        '📧 Đã gửi lại mã xác thực 6 số tới ${store.resetTargetEmail}.',
        '📧 ${store.resetTargetEmail} 宛に6桁認証コードを再送信しました。',
        '📧 Resent 6-digit verification code to ${store.resetTargetEmail}.',
      );
    });
  }

  String? _otpInlineError(CustomerStore store) {
    if (!_otpTouched) return null;
    final clean = _otpCtrl.text.trim();
    if (clean.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const [
          'Mã xác thực (6 số)',
          '認証コード（6桁）',
          'Verification Code (6 digits)',
        ],
      );
    }
    if (!RegExp(r'^\d{6}$').hasMatch(clean)) {
      return store.tr(
        'Mã OTP phải gồm đúng 6 chữ số.',
        '認証コードは6桁の数字で入力してください。',
        'OTP must be exactly 6 digits.',
      );
    }
    return null;
  }

  String? _newPwInlineError(CustomerStore store) {
    if (!_newPwTouched) return null;
    if (_newPwCtrl.text.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const ['Mật khẩu mới', '新しいパスワード', 'New Password'],
      );
    }
    if (!CustomerStore.isValidPassword(_newPwCtrl.text)) {
      return store.msgText('MSG-AUTH-E05');
    }
    return null;
  }

  String? _confirmInlineError(CustomerStore store) {
    if (!_confirmTouched) return null;
    if (_confirmPwCtrl.text.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const [
          'Xác nhận mật khẩu mới',
          '新しいパスワード（確認）',
          'Confirm New Password',
        ],
      );
    }
    if (_confirmPwCtrl.text != _newPwCtrl.text) {
      return store.msgText('MSG-AUTH-E06');
    }
    return null;
  }

  Future<void> _submitReset(CustomerStore store) async {
    if (_submitting) return;
    setState(() {
      _otpTouched = true;
      _newPwTouched = true;
      _confirmTouched = true;
    });
    if (_otpInlineError(store) != null ||
        _newPwInlineError(store) != null ||
        _confirmInlineError(store) != null) {
      return;
    }
    setState(() => _submitting = true);
    final res = await store.confirmPasswordResetAsync(
      otp: _otpCtrl.text,
      newPassword: _newPwCtrl.text,
      confirmPassword: _confirmPwCtrl.text,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (!res.ok) {
      setState(() {
        _alertTone = NoriAlertTone.error;
        _alertText = store.msgText(
          res.msgId ?? 'MSG-AUTH-E04',
          fieldTri: res.fieldTri,
        );
      });
      return;
    }

    setState(() {
      _alertText = null;
      _resetComplete = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final targetEmail = store.resetTargetEmail.isNotEmpty
        ? store.resetTargetEmail
        : bi(lang, 'Chưa chọn Email', 'メール未指定', 'No email selected');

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
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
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
                      ),
                      NoriLangPillDropdown(
                        currentLang: lang,
                        onSelected: store.setLang,
                        compact: true,
                        lightSurface: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Center(
                        child: Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                NoriTheme.primaryLight,
                                Color(0xFFDBEAFE),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: NoriTheme.primaryBorder),
                          ),
                          child: const Icon(
                            Icons.vpn_key_outlined,
                            color: NoriTheme.primary,
                            size: 25,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        bi(
                          lang,
                          'Đặt lại mật khẩu',
                          '新しいパスワード設定',
                          'Reset Password',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.text,
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 2-Step Stepper
                      AuthStepper(
                        lang: lang,
                        currentStep: 2,
                        allDone: _resetComplete,
                      ),
                      const SizedBox(height: 16),

                      if (_resetComplete) ...[
                        const SizedBox(height: 6),
                        Center(
                          child: Container(
                            width: 54,
                            height: 54,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: NoriTheme.successLight,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              color: NoriTheme.success,
                              size: 30,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          bi(
                            lang,
                            'Đặt lại mật khẩu thành công!',
                            'パスワードの再設定が完了しました',
                            'Password Reset Complete!',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: NoriTheme.text,
                          ),
                        ),
                        const SizedBox(height: 18),
                        SizedBox(
                          height: 44,
                          child: ElevatedButton(
                            onPressed: () =>
                                store.navigate(CustomerScreenId.scrCus001),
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
                                'ログインへ',
                                'Sign In Now',
                              ),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ] else ...[
                        if (_alertText != null) ...[
                          NoriAlert(text: _alertText!, tone: _alertTone),
                          const SizedBox(height: 14),
                        ],

                        // Email Chip with Countdown / Resend & Change Email
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: NoriTheme.primaryLight,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: NoriTheme.primaryBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '✉️ $targetEmail',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: NoriTheme.primaryDark,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              GestureDetector(
                                key: const Key('lnk_resend_otp'),
                                onTap: () => _handleResend(store),
                                child: Text(
                                  _countdown > 0
                                      ? '${bi(lang, 'Gửi lại', '再送', 'Resend')} (${_countdown}s)'
                                      : bi(lang, 'Gửi lại', '再送', 'Resend'),
                                  style: const TextStyle(
                                    color: NoriTheme.primary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                key: const Key('lnk_change_email'),
                                onTap: () =>
                                    store.navigate(CustomerScreenId.scrCus003),
                                child: Text(
                                  bi(lang, 'Đổi Email', '変更', 'Change'),
                                  style: const TextStyle(
                                    color: Color(0xFF475569),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 6-Digit OTP Input
                        Row(
                          children: [
                            Expanded(
                              child: NoriFieldLabel(
                                label: bi(
                                  lang,
                                  'Mã xác thực (6 số)',
                                  '認証コード（6桁）',
                                  'Verification Code (6 digits)',
                                ),
                                requiredField: true,
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () => setState(() {
                                _otpCtrl.text = '682419';
                                _otpTouched = false;
                              }),
                              child: const Padding(
                                padding: EdgeInsets.only(bottom: 5),
                                child: Text(
                                  '⚡ OTP: 682419',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: NoriTheme.accent,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        TextField(
                          key: const Key('inp_reset_otp'),
                          controller: _otpCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          maxLength: 6,
                          textAlign: TextAlign.center,
                          onChanged: (_) => setState(() {
                            _otpTouched = true;
                          }),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 6,
                          ),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: bi(
                              lang,
                              'Nhập mã OTP 6 chữ số',
                              '6桁のOTPコードを入力',
                              'Enter 6-digit OTP code',
                            ),
                            hintStyle: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w400,
                              letterSpacing: 0,
                              color: NoriTheme.textSub,
                            ),
                            errorText: _otpInlineError(store),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // New Password + Live Rule Pills
                        NoriFieldLabel(
                          label: bi(
                            lang,
                            'Mật khẩu mới',
                            '新しいパスワード',
                            'New Password',
                          ),
                          requiredField: true,
                        ),
                        TextField(
                          key: const Key('inp_reset_new_pw'),
                          controller: _newPwCtrl,
                          obscureText: _obscureNew,
                          onChanged: (_) => setState(() {
                            _newPwTouched = true;
                          }),
                          decoration: InputDecoration(
                            hintText: bi(
                              lang,
                              'Nhập mật khẩu mới',
                              '新しいパスワードを入力',
                              'Enter new password',
                            ),
                            errorText: _newPwInlineError(store),
                            suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => _obscureNew = !_obscureNew),
                              icon: Icon(
                                _obscureNew
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 19,
                                color: NoriTheme.textSub,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        PasswordRulesPills(
                          lang: lang,
                          password: _newPwCtrl.text,
                        ),
                        const SizedBox(height: 12),

                        // Confirm New Password
                        NoriFieldLabel(
                          label: bi(
                            lang,
                            'Xác nhận mật khẩu mới',
                            '新しいパスワード（確認）',
                            'Confirm New Password',
                          ),
                          requiredField: true,
                        ),
                        TextField(
                          key: const Key('inp_reset_confirm_pw'),
                          controller: _confirmPwCtrl,
                          obscureText: _obscureConfirm,
                          onChanged: (_) => setState(() {
                            _confirmTouched = true;
                          }),
                          onSubmitted: (_) => _submitReset(store),
                          decoration: InputDecoration(
                            hintText: bi(
                              lang,
                              'Nhập lại mật khẩu mới',
                              '新しいパスワードを再入力',
                              'Re-enter new password',
                            ),
                            errorText: _confirmInlineError(store),
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                  () => _obscureConfirm = !_obscureConfirm),
                              icon: Icon(
                                _obscureConfirm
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
                          height: 44,
                          child: ElevatedButton(
                            key: const Key('btn_confirm_reset_pw'),
                            onPressed: _submitting ? null : () => _submitReset(store),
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
                                'Đặt lại mật khẩu',
                                'パスワードを再設定',
                                'Reset Password',
                              ),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),
                        const Divider(height: 1, color: Color(0xFFEEF2F6)),
                        const SizedBox(height: 8),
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
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
  }
}
