import 'package:flutter/material.dart';

import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';
import '../widgets/auth_widgets.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_002 — Driver App Forgot Password Step 1 (Send 6-Digit Email OTP)
class ScrDrv002ForgotPassword extends StatefulWidget {
  const ScrDrv002ForgotPassword({super.key, required this.store});

  final DriverStore store;

  @override
  State<ScrDrv002ForgotPassword> createState() =>
      _ScrDrv002ForgotPasswordState();
}

class _ScrDrv002ForgotPasswordState extends State<ScrDrv002ForgotPassword> {
  late final TextEditingController _emailCtrl;
  bool _emailTouched = false;
  String? _errorMsg;
  bool _sending = false;

  DriverStore get _store => widget.store;

  String? _emailInlineError() {
    if (!_emailTouched) return null;
    final clean = _emailCtrl.text.trim();
    if (clean.isEmpty) {
      return _store.msg(
        'MSG-COM-E02',
        fieldVi: 'Email đã đăng ký',
        fieldJa: '登録メールアドレス',
        fieldEn: 'Registered Email',
      );
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(clean)) {
      return _store.msg('MSG-COM-E03');
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(text: _store.pendingResetEmail);
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _emailTouched = true);
    if (_emailInlineError() != null) return;
    setState(() {
      _errorMsg = null;
      _sending = true;
    });
    final err = await _store.requestForgotPasswordOtp(_emailCtrl.text);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _errorMsg = err;
    });
  }

  @override
  Widget build(BuildContext context) {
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
                              Icons.lock_outline_rounded,
                              color: NoriColors.tealDark,
                              size: 26,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _store.bi(
                            'Quên mật khẩu',
                            'パスワードをお忘れの方',
                            'Forgot Password',
                          ),
                          key: const ValueKey('lbl_forgot_title'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: NoriColors.text,
                          ),
                        ),
                        const SizedBox(height: 16),

                        AuthStepper(lang: _store.lang, currentStep: 1),
                        const SizedBox(height: 14),

                        NoriAlertBanner(
                          key: const ValueKey('lbl_drv_no_email_note'),
                          tone: NoriAlertTone.info,
                          text: _store.bi(
                            'ℹ️ Nếu chưa đăng ký Email, vui lòng liên hệ Bộ phận Điều phối để được cấp lại mật khẩu.',
                            'ℹ️ メール未登録の場合は配車デスクへパスワード再発行をご依頼ください。',
                            'ℹ️ If you do not have a registered email, please contact Dispatch to reset your password.',
                          ),
                        ),
                        const SizedBox(height: 12),

                        if (_errorMsg != null) ...[
                          NoriAlertBanner(
                            key: const ValueKey('lbl_forgot_msg'),
                            tone: NoriAlertTone.error,
                            text: _errorMsg!,
                          ),
                          const SizedBox(height: 12),
                        ],

                        RichText(
                          text: TextSpan(
                            text: _store.bi(
                              'Email đã đăng ký',
                              '登録メールアドレス',
                              'Registered Email',
                            ),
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
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          key: const ValueKey('inp_reset_email'),
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          maxLength: 100,
                          onChanged: (_) => setState(() {
                            _emailTouched = true;
                            _errorMsg = null;
                          }),
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: _store.bi(
                              'Nhập email đã đăng ký',
                              '登録済みメールアドレスを入力',
                              'Enter registered email',
                            ),
                            errorText: _emailInlineError(),
                          ),
                        ),
                        const SizedBox(height: 16),

                        SizedBox(
                          height: 44,
                          child: FilledButton(
                            key: const ValueKey('btn_send_reset_otp'),
                            onPressed: _sending ? null : _submit,
                            style: FilledButton.styleFrom(
                              backgroundColor: NoriColors.teal,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: Text(
                              _store.bi(
                                'Gửi mã xác thực',
                                '認証コードを送信',
                                'Send Verification Code',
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
                    ),
                  ),
                ),
              ),
            ),
          );
  }
}
