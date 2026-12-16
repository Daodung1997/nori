import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../state/customer_store.dart';
import '../widgets/auth_stepper.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';

class ScrCus003ForgotPw extends StatefulWidget {
  const ScrCus003ForgotPw({super.key});

  @override
  State<ScrCus003ForgotPw> createState() => _ScrCus003ForgotPwState();
}

class _ScrCus003ForgotPwState extends State<ScrCus003ForgotPw> {
  final TextEditingController _emailCtrl = TextEditingController();
  bool _emailTouched = false;
  String? _errorText;
  bool _prefilled = false;
  bool _sending = false;

  String? _emailInlineError(CustomerStore store) {
    if (!_emailTouched) return null;
    final clean = _emailCtrl.text.trim();
    if (clean.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const [
          'Email đã đăng ký',
          '登録メールアドレス',
          'Registered Email',
        ],
      );
    }
    if (!CustomerStore.emailRegex.hasMatch(clean)) {
      return store.msgText('MSG-COM-E03');
    }
    return null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_prefilled) {
      final store = CustomerStoreScope.of(context);
      _emailCtrl.text = store.resetTargetEmail;
      _prefilled = true;
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp(CustomerStore store) async {
    if (_sending) return;
    setState(() => _emailTouched = true);
    if (_emailInlineError(store) != null) return;
    setState(() => _sending = true);
    final res = await store.requestPasswordResetOtpAsync(_emailCtrl.text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (!res.ok) {
      setState(() {
        _errorText = store.msgText(
          res.msgId ?? 'MSG-COM-E03',
          fieldTri: res.fieldTri,
        );
      });
    } else {
      setState(() => _errorText = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;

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
                  // Auth Lock Icon + Title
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
                            Icons.lock_outline_rounded,
                            color: NoriTheme.primary,
                            size: 26,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        bi(
                          lang,
                          'Quên mật khẩu',
                          'パスワードをお忘れの方',
                          'Forgot Password',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.text,
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 2-Step Stepper (Step 1 Active)
                      AuthStepper(lang: lang, currentStep: 1),
                      const SizedBox(height: 16),

                      if (_errorText != null) ...[
                        NoriAlert(
                          text: _errorText!,
                          tone: NoriAlertTone.error,
                        ),
                        const SizedBox(height: 14),
                      ],

                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Email đã đăng ký',
                          '登録メールアドレス',
                          'Registered Email',
                        ),
                        requiredField: true,
                      ),
                      TextField(
                        key: const Key('inp_reset_email'),
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        onChanged: (_) => setState(() {
                          _emailTouched = true;
                          _errorText = null;
                        }),
                        onSubmitted: (_) => _sendOtp(store),
                        decoration: InputDecoration(
                          hintText: bi(
                            lang,
                            'Nhập email đã đăng ký',
                            '登録済みメールアドレスを入力',
                            'Enter registered email',
                          ),
                          errorText: _emailInlineError(store),
                        ),
                      ),
                      const SizedBox(height: 16),

                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton(
                          key: const Key('btn_send_reset_otp'),
                          onPressed: _sending ? null : () => _sendOtp(store),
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
                              '📧 Gửi mã xác thực (6 số)',
                              '📧 認証コードを送信（6桁）',
                              '📧 Send 6-Digit OTP Code',
                            ),
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 18),
                      const Divider(height: 1, color: Color(0xFFEEF2F6)),
                      const SizedBox(height: 10),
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
                  ),
                ),
              ),
            ),
          ),
        );
  }
}
