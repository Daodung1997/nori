import 'package:flutter/material.dart';

import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_001 — Driver App Login (Face ID / Phone / Email + Password)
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

  @override
  Widget build(BuildContext context) {
    final drv = _store.currentDriver;
    final veh = _store.currentDriverVehicle;

    return Container(
      decoration: const BoxDecoration(
        gradient: NoriColors.authBackgroundGradient,
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_errorMsg != null) ...[
                  NoriAlertBanner(
                    key: const ValueKey('lbl_drv_auth_msg'),
                    text: _errorMsg!,
                    tone: NoriAlertTone.error,
                  ),
                  const SizedBox(height: 12),
                ],

                // Face ID Quick Unlock Card (with in-card Brand & Language switcher — NO top header bar)
                NoriCard(
                  gradient: NoriColors.faceIdCardGradient,
                  borderColor: NoriColors.tealBorder,
                  borderRadius: 14,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                  child: Column(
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
                      const SizedBox(height: 14),
                      const Text('🚘', style: TextStyle(fontSize: 34)),
                            const SizedBox(height: 6),
                            Text(
                              _store.bi(
                                'Mở khóa nhanh bằng khuôn mặt',
                                '顔認証でワンタップログイン',
                                'Quick Face ID Sign In',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: NoriColors.text,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${drv.name} · ${veh?.plate ?? '29LD-321.10'}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: NoriColors.textSub,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              height: 44,
                              child: FilledButton(
                                key: const ValueKey('btn_drv_face_id'),
                                onPressed: _store.signInWithFaceId,
                                style: FilledButton.styleFrom(
                                  backgroundColor: NoriColors.teal,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: Text(
                                  _store.bi(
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
                        _store.bi(
                          '— hoặc đăng nhập bằng Số điện thoại / Email —',
                          '— または電話番号・メールでログイン —',
                          '— or sign in with Phone / Email —',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFCBD5E1),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Phone / Email + Password Card
                      NoriCard(
                        borderRadius: 14,
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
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
                            const SizedBox(height: 14),

                            // Demo Quick-Fill Chips
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: NoriColors.phoneBg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: NoriColors.divider),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _store.bi(
                                      '⚡ Điền nhanh tài khoản Demo (MK: Nori2026):',
                                      '⚡ デモ運転手クイック入力 (PW: Nori2026):',
                                      '⚡ Demo Driver Quick-Fill (PW: Nori2026):',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: NoriColors.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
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
                                ],
                              ),
                            ),

                            const SizedBox(height: 14),
                            SizedBox(
                              height: 44,
                              child: FilledButton(
                                key: const ValueKey('btn_drv_login'),
                                onPressed: _submitting ? null : _handleSignIn,
                                style: FilledButton.styleFrom(
                                  backgroundColor: NoriColors.teal,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: Text(
                                  _store.bi(
                                    '🚘 Đăng nhập',
                                    '🚘 ログイン',
                                    '🚘 Sign In',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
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
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 2),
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
                    ],
                  ),
                ),
              ),
            ),
          );
  }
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
          label,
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
