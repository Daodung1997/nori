import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../services/nori_driver_api_client.dart';
import '../state/driver_store.dart';
import '../widgets/auth_widgets.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_003 — Driver App Reset Password Step 2 (6-Digit OTP & New Password)
class ScrDrv003ResetPassword extends StatefulWidget {
  const ScrDrv003ResetPassword({super.key, required this.store});

  final DriverStore store;

  @override
  State<ScrDrv003ResetPassword> createState() => _ScrDrv003ResetPasswordState();
}

class _ScrDrv003ResetPasswordState extends State<ScrDrv003ResetPassword> {
  final TextEditingController _otpCtrl = TextEditingController();
  final TextEditingController _newPwCtrl = TextEditingController();
  final TextEditingController _cfmPwCtrl = TextEditingController();

  bool _obscureNew = true;
  bool _obscureCfm = true;
  bool _otpTouched = false;
  bool _newPwTouched = false;
  bool _cfmTouched = false;
  bool _isCompleted = false;
  bool _submitting = false;
  String? _errorMsg;
  String? _infoMsg;
  int _resendSeconds = 60;
  Timer? _countdownTimer;

  DriverStore get _store => widget.store;

  String? _otpInlineError() {
    if (!_otpTouched) return null;
    final clean = _otpCtrl.text.trim();
    if (clean.isEmpty) {
      return _store.msg(
        'MSG-COM-E02',
        fieldVi: 'Mã xác thực (6 số)',
        fieldJa: '認証コード（6桁）',
        fieldEn: 'Verification Code (6 digits)',
      );
    }
    if (!RegExp(r'^\d{6}$').hasMatch(clean)) {
      return _store.bi(
        'Mã OTP phải gồm đúng 6 chữ số.',
        '認証コードは6桁の数字で入力してください。',
        'OTP must be exactly 6 digits.',
      );
    }
    return null;
  }

  String? _newPwInlineError() {
    if (!_newPwTouched) return null;
    if (_newPwCtrl.text.isEmpty) {
      return _store.msg(
        'MSG-COM-E02',
        fieldVi: 'Mật khẩu mới',
        fieldJa: '新しいパスワード',
        fieldEn: 'New Password',
      );
    }
    if (!NoriI18n.isValidPassword(_newPwCtrl.text)) {
      return _store.msg('MSG-AUTH-E05');
    }
    return null;
  }

  String? _cfmPwInlineError() {
    if (!_cfmTouched) return null;
    if (_cfmPwCtrl.text.isEmpty) {
      return _store.msg(
        'MSG-COM-E02',
        fieldVi: 'Xác nhận mật khẩu mới',
        fieldJa: '新しいパスワード（確認）',
        fieldEn: 'Confirm New Password',
      );
    }
    if (_cfmPwCtrl.text != _newPwCtrl.text) {
      return _store.msg('MSG-AUTH-E06');
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final preview = _store.apiClient.lastOtpPreview;
    if (preview != null && preview.isNotEmpty) {
      _otpCtrl.text = preview;
    } else if (NoriDriverApiClient.isTestEnv) {
      _otpCtrl.text = '682419';
    }
    _newPwCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    if (_store.resetOtpSentBanner && _store.pendingResetEmail.isNotEmpty) {
      final email = _store.pendingResetEmail;
      _infoMsg = _otpCtrl.text.isNotEmpty
          ? _store.bi(
              '📧 Đã gửi mã xác thực tới $email (Mã OTP: ${_otpCtrl.text})',
              '📧 $email 宛に認証コードを送信しました（OTP: ${_otpCtrl.text}）',
              '📧 Verification code sent to $email (OTP: ${_otpCtrl.text})',
            )
          : _store.bi(
              '📧 Đã gửi mã xác thực 6 số tới hộp thư $email — Vui lòng kiểm tra Email.',
              '📧 $email 宛に6桁認証コードを送信しました。メールをご確認ください。',
              '📧 6-digit verification code sent to $email — Please check your inbox.',
            );
    }
    _startCountdown();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _resendSeconds = 60);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds -= 1);
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _otpCtrl.dispose();
    _newPwCtrl.dispose();
    _cfmPwCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleResend() async {
    final email = _store.pendingResetEmail;
    if (email.isEmpty) {
      _store.navigateTo('SCR_DRV_002');
      return;
    }
    final err = await _store.resendResetOtp();
    if (!mounted) return;
    if (err != null) {
      setState(() => _errorMsg = err);
      return;
    }
    final preview = _store.apiClient.lastOtpPreview;
    if (preview != null && preview.isNotEmpty) {
      _otpCtrl.text = preview;
    }
    setState(() {
      _errorMsg = null;
      _infoMsg = preview != null && preview.isNotEmpty
          ? _store.bi(
              '📧 Đã gửi lại mã xác thực tới $email (Mã OTP: $preview)',
              '📧 $email 宛に認証コードを再送信しました（OTP: $preview）',
              '📧 Verification code resent to $email (OTP: $preview)',
            )
          : _store.bi(
              '📧 Đã gửi lại mã xác thực 6 số tới hộp thư $email — Vui lòng kiểm tra Email.',
              '📧 $email 宛に6桁認証コードを再送信しました。メールをご確認ください。',
              '📧 Resent 6-digit verification code to $email — Please check your inbox.',
            );
    });
    _startCountdown();
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    setState(() {
      _otpTouched = true;
      _newPwTouched = true;
      _cfmTouched = true;
      _errorMsg = null;
      _infoMsg = null;
    });
    if (_otpInlineError() != null ||
        _newPwInlineError() != null ||
        _cfmPwInlineError() != null) {
      return;
    }
    setState(() => _submitting = true);
    final err = await _store.completePasswordResetAsync(
      otp: _otpCtrl.text,
      newPassword: _newPwCtrl.text,
      confirmPassword: _cfmPwCtrl.text,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (err != null) {
      setState(() => _errorMsg = err);
      return;
    }
    _countdownTimer?.cancel();
    setState(() {
      _isCompleted = true;
      _otpCtrl.clear();
      _newPwCtrl.clear();
      _cfmPwCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final targetEmail = _store.pendingResetEmail.isNotEmpty
        ? _store.pendingResetEmail
        : _store.bi('Chưa chọn Email', 'メール未指定', 'No email selected');

    return Container(
      decoration: const BoxDecoration(
        gradient: NoriColors.authBackgroundGradient,
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: NoriCard(
              borderRadius: 16,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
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
                      ),
                      NoriLangDropdownPill(
                        store: _store,
                        lightSurface: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Center(
                          child: Container(
                            width: 52,
                            height: 52,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: NoriColors.tealLight,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: NoriColors.tealBorder),
                            ),
                            child: const Icon(
                              Icons.vpn_key_outlined,
                              color: NoriColors.tealDark,
                              size: 25,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _store.bi(
                            'Đặt lại mật khẩu',
                            '新しいパスワード設定',
                            'Reset Password',
                          ),
                          key: const ValueKey('lbl_reset_title'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: NoriColors.text,
                          ),
                        ),
                        const SizedBox(height: 16),

                        AuthStepper(
                          lang: _store.lang,
                          currentStep: 2,
                          allCompleted: _isCompleted,
                        ),
                        const SizedBox(height: 14),

                        if (_isCompleted) ...[
                          const SizedBox(height: 6),
                          Center(
                            child: Container(
                              width: 54,
                              height: 54,
                              alignment: Alignment.center,
                              decoration: const BoxDecoration(
                                color: NoriColors.successLight,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.check_rounded,
                                color: NoriColors.success,
                                size: 30,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _store.bi(
                              'Đặt lại mật khẩu thành công',
                              'パスワードの再設定が完了しました',
                              'Password Reset Complete',
                            ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 44,
                            child: FilledButton(
                              onPressed: () => _store.navigateTo('SCR_DRV_001'),
                              style: FilledButton.styleFrom(
                                backgroundColor: NoriColors.teal,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                _store.bi(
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
                          if (_infoMsg != null) ...[
                            NoriAlertBanner(
                              tone: NoriAlertTone.info,
                              text: _infoMsg!,
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (_errorMsg != null) ...[
                            NoriAlertBanner(
                              key: const ValueKey('lbl_reset_msg'),
                              tone: NoriAlertTone.error,
                              text: _errorMsg!,
                            ),
                            const SizedBox(height: 12),
                          ],

                          // Email chip with countdown / Resend & Change Email
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: NoriColors.primaryLight,
                              borderRadius: BorderRadius.circular(9),
                              border:
                                  Border.all(color: const Color(0xFFBFDBFE)),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '✉️ $targetEmail',
                                    key: const ValueKey('lbl_target_email'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: NoriColors.primaryDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  key: const ValueKey('lnk_resend_otp'),
                                  onTap: _handleResend,
                                  child: Text(
                                    _resendSeconds > 0
                                        ? '${_store.bi('Gửi lại', '再送', 'Resend')} (${_resendSeconds}s)'
                                        : _store.bi('Gửi lại', '再送', 'Resend'),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: NoriColors.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  key: const ValueKey('lnk_change_email'),
                                  onTap: () => _store.navigateTo(
                                    'SCR_DRV_002',
                                    resetEmail: _store.pendingResetEmail,
                                  ),
                                  child: Text(
                                    _store.bi('Đổi Email', '変更', 'Change'),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: NoriColors.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          Row(
                            children: [
                              Expanded(
                                child: _FieldLabel(
                                  text: _store.bi(
                                    'Mã xác thực (6 số)',
                                    '認証コード（6桁）',
                                    'Verification Code (6 digits)',
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () => setState(() {
                                  _otpCtrl.text = '682419';
                                  _otpTouched = false;
                                }),
                                child: const Text(
                                  '⚡ OTP: 682419',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: NoriColors.tealDark,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            key: const ValueKey('inp_reset_otp'),
                            controller: _otpCtrl,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            maxLength: 6,
                            onChanged: (_) => setState(() {
                              _otpTouched = true;
                              _errorMsg = null;
                            }),
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 6,
                            ),
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: _store.bi(
                                'Nhập mã OTP 6 chữ số',
                                '6桁のOTPコードを入力',
                                'Enter 6-digit OTP code',
                              ),
                              hintStyle: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w400,
                                letterSpacing: 0,
                                color: NoriColors.textSub,
                              ),
                              errorText: _otpInlineError(),
                            ),
                          ),
                          const SizedBox(height: 12),

                          _FieldLabel(
                            text: _store.bi(
                              'Mật khẩu mới',
                              '新しいパスワード',
                              'New Password',
                            ),
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            key: const ValueKey('inp_reset_new_pw'),
                            controller: _newPwCtrl,
                            obscureText: _obscureNew,
                            maxLength: 64,
                            onChanged: (_) => setState(() {
                              _newPwTouched = true;
                              _errorMsg = null;
                            }),
                            decoration: InputDecoration(
                              counterText: '',
                              errorText: _newPwInlineError(),
                              hintText: _store.bi(
                                'Nhập mật khẩu mới',
                                '新しいパスワードを入力',
                                'Enter new password',
                              ),
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setState(() => _obscureNew = !_obscureNew);
                                },
                                icon: Icon(
                                  _obscureNew
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 19,
                                  color: NoriColors.textSub,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 7),
                          PasswordRulesPills(
                            password: _newPwCtrl.text,
                            lang: _store.lang,
                          ),
                          const SizedBox(height: 12),

                          _FieldLabel(
                            text: _store.bi(
                              'Xác nhận mật khẩu mới',
                              '新しいパスワード（確認）',
                              'Confirm New Password',
                            ),
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            key: const ValueKey('inp_reset_confirm_pw'),
                            controller: _cfmPwCtrl,
                            obscureText: _obscureCfm,
                            maxLength: 64,
                            onChanged: (_) => setState(() {
                              _cfmTouched = true;
                              _errorMsg = null;
                            }),
                            onSubmitted: (_) => _handleSubmit(),
                            decoration: InputDecoration(
                              counterText: '',
                              errorText: _cfmPwInlineError(),
                              hintText: _store.bi(
                                'Nhập lại mật khẩu mới',
                                '新しいパスワードを再入力',
                                'Re-enter new password',
                              ),
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setState(() => _obscureCfm = !_obscureCfm);
                                },
                                icon: Icon(
                                  _obscureCfm
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 19,
                                  color: NoriColors.textSub,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),

                          SizedBox(
                            height: 44,
                            child: FilledButton(
                              key: const ValueKey('btn_confirm_reset_pw'),
                              onPressed: _submitting ? null : _handleSubmit,
                              style: FilledButton.styleFrom(
                                backgroundColor: NoriColors.teal,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                _store.bi(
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

                          const SizedBox(height: 18),
                          const Divider(color: NoriColors.divider, height: 1),
                          const SizedBox(height: 14),
                          Center(
                            child: InkWell(
                              key: const ValueKey('lnk_back_drv_login'),
                              onTap: () => _store.navigateTo('SCR_DRV_001'),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                child: Text(
                                  _store.bi(
                                    '← Quay lại đăng nhập',
                                    '← ログインへ戻る',
                                    '← Back to Sign In',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: NoriColors.textMuted,
                                  ),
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

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});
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
