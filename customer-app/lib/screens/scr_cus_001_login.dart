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
                borderRadius: BorderRadius.circular(16),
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
                          width: 36,
                          height: 36,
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
                  if (_alertText != null) ...[
                        NoriAlert(
                          text: _alertText!,
                          tone: _alertTone,
                        ),
                        const SizedBox(height: 14),
                      ],

                      // Face ID Quick Unlock Box
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [NoriTheme.primaryLight, Colors.white],
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: NoriTheme.primaryBorder),
                        ),
                        child: Column(
                          children: [
                            const Text('👤', style: TextStyle(fontSize: 32)),
                            const SizedBox(height: 4),
                            Text(
                              bi(
                                lang,
                                'Mở khóa nhanh bằng khuôn mặt',
                                '顔認証でワンタップログイン',
                                'Quick Face ID Sign In',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${user.name} · ${user.phone}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: NoriTheme.textSub,
                              ),
                            ),
                            const SizedBox(height: 11),
                            SizedBox(
                              width: double.infinity,
                              height: 44,
                              child: ElevatedButton(
                                key: const Key('btn_face_id'),
                                onPressed: store.loginWithFaceId,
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
                                    '🔓 Đăng nhập bằng Face ID',
                                    '🔓 Face IDでログイン',
                                    '🔓 Sign In with Face ID',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),
                      Text(
                        bi(
                          lang,
                          '— hoặc đăng nhập bằng Số điện thoại / Email —',
                          '— または電話番号・メールでログイン —',
                          '— or sign in with Phone / Email —',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: NoriTheme.textSub,
                        ),
                      ),
                      const SizedBox(height: 14),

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
                      const SizedBox(height: 8),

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

                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton(
                          key: const Key('btn_login_phone'),
                          onPressed: () => _handleLogin(store),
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
                              '📱 Đăng nhập',
                              '📱 ログイン',
                              '📱 Sign In',
                            ),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 12),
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
