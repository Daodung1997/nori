import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/i18n/nori_i18n.dart';
import 'core/theme/nori_theme.dart';
import 'repositories/customer_repository.dart';
import 'screens/scr_cus_001_login.dart';
import 'screens/scr_cus_002_signup.dart';
import 'screens/scr_cus_003_forgot_pw.dart';
import 'screens/scr_cus_004_reset_pw.dart';
import 'screens/scr_cus_005_home.dart';
import 'screens/scr_cus_006_booking.dart';
import 'screens/scr_cus_007_history.dart';
import 'screens/scr_cus_008_approvals.dart';
import 'screens/scr_cus_009_chat.dart';
import 'screens/scr_cus_010_settings.dart';
import 'state/customer_store.dart';
import 'widgets/nori_biometric_permission_overlay.dart';
import 'widgets/nori_customer_bottom_nav.dart';
import 'widgets/nori_customer_startup_splash.dart';
import 'widgets/nori_emergency_dispatch_overlay.dart';
import 'widgets/nori_mobile_web_overlays.dart';
import 'widgets/nori_notifications_overlay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
  );
  runApp(const NoriCustomerApp());
}

class NoriCustomerApp extends StatefulWidget {
  const NoriCustomerApp({
    super.key,
    this.repository,
    this.store,
  });

  final CustomerRepository? repository;
  final CustomerStore? store;

  @override
  State<NoriCustomerApp> createState() => _NoriCustomerAppState();
}

class _NoriCustomerAppState extends State<NoriCustomerApp>
    with WidgetsBindingObserver {
  late CustomerStore _store;
  late bool _ownsStore;
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey _navigatorSubtreeKey = GlobalKey();
  int _lastToastStamp = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsStore = widget.store == null;
    _store = widget.store ?? CustomerStore(repository: widget.repository);
    _store.addListener(_onStoreChanged);
  }

  @override
  void didUpdateWidget(covariant NoriCustomerApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.store != null && !identical(widget.store, _store)) {
      _store.removeListener(_onStoreChanged);
      if (_ownsStore) {
        _store.dispose();
      }
      _ownsStore = false;
      _store = widget.store!;
      _store.addListener(_onStoreChanged);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _store.onAppResumed();
    }
  }

  void _onStoreChanged() {
    final toast = _store.latestToast;
    if (toast != null && toast.timestamp != _lastToastStamp) {
      _lastToastStamp = toast.timestamp;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final messenger = _messengerKey.currentState;
        if (messenger == null) return;
        messenger.hideCurrentSnackBar();

        Color accent;
        String prefix;
        switch (toast.type) {
          case NoriMsgType.error:
            accent = NoriTheme.danger;
            prefix = '⚠️ ';
          case NoriMsgType.warning:
            accent = NoriTheme.warning;
            prefix = '🔔 ';
          case NoriMsgType.success:
            accent = NoriTheme.success;
            prefix = '✅ ';
          case NoriMsgType.info:
            accent = NoriTheme.primary;
            prefix = 'ℹ️ ';
        }

        messenger.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.white,
            elevation: 6,
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            duration: const Duration(milliseconds: 2600),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: accent, width: 1.5),
            ),
            content: Row(
              children: [
                Container(
                  width: 4,
                  height: 24,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$prefix${toast.message}',
                    style: const TextStyle(
                      color: NoriTheme.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_onStoreChanged);
    if (_ownsStore) {
      _store.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomerStoreScope(
      store: _store,
      child: AnimatedBuilder(
        animation: _store,
        builder: (context, _) {
          return MaterialApp(
            title: 'NORI Booking',
            debugShowCheckedModeBanner: false,
            navigatorKey: _navigatorKey,
            scaffoldMessengerKey: _messengerKey,
            theme: NoriTheme.buildTheme(
              seniorMode: _store.seniorUiMode,
              uiScaleLevel: _store.uiScaleMode.index,
            ),
            builder: (context, child) {
              if (child == null) return const SizedBox.shrink();
              final keyedNav = KeyedSubtree(
                key: _navigatorSubtreeKey,
                child: child,
              );
              final baseMq = MediaQuery.of(context);
              final scaleFactor = _store.uiTextScaleFactor;
              final scaledChild = _store.seniorUiMode
                  ? MediaQuery(
                      data: baseMq.copyWith(
                        textScaler: TextScaler.linear(scaleFactor),
                      ),
                      child: keyedNav,
                    )
                  : keyedNav;
              if (!kIsWeb) return scaledChild;
              final mq = MediaQuery.of(context);
              if (mq.size.width <= 560) return scaledChild;
              const phoneW = 430.0;
              final phoneH = (mq.size.height - 32).clamp(640.0, 900.0);
              return ColoredBox(
                color: const Color(0xFF0F172A),
                child: Center(
                  child: Container(
                    width: phoneW,
                    height: phoneH,
                    decoration: BoxDecoration(
                      color: NoriTheme.bg,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: const Color(0xFF334155),
                        width: 3,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x88000000),
                          blurRadius: 36,
                          offset: Offset(0, 16),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: MediaQuery(
                      data: mq.copyWith(
                        size: Size(phoneW, phoneH),
                        textScaler: _store.seniorUiMode
                            ? TextScaler.linear(scaleFactor)
                            : mq.textScaler,
                      ),
                      child: keyedNav,
                    ),
                  ),
                ),
              );
            },
            home: _NoriCustomerShell(navigatorKey: _navigatorKey),
          );
        },
      ),
    );
  }
}

class _NoriCustomerShell extends StatelessWidget {
  const _NoriCustomerShell({required this.navigatorKey});

  final GlobalKey<NavigatorState> navigatorKey;

  Widget _buildActiveScreen(CustomerScreenId screen) {
    switch (screen) {
      case CustomerScreenId.scrCus001:
        return const ScrCus001Login();
      case CustomerScreenId.scrCus002:
        return const ScrCus002SignUp();
      case CustomerScreenId.scrCus003:
        return const ScrCus003ForgotPw();
      case CustomerScreenId.scrCus004:
        return const ScrCus004ResetPw();
      case CustomerScreenId.scrCus005:
        return const ScrCus005Home();
      case CustomerScreenId.scrCus006:
        return const ScrCus006Booking();
      case CustomerScreenId.scrCus007:
        return const ScrCus007History();
      case CustomerScreenId.scrCus008:
        return const ScrCus008Approvals();
      case CustomerScreenId.scrCus009:
        return const ScrCus009Chat();
      case CustomerScreenId.scrCus010:
        return const ScrCus010Settings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final isBooting = store.isCheckingInitialSession;
    final screen = store.currentScreen;
    final showBottomNav = !isBooting && !screen.isAuth;

    return Scaffold(
      backgroundColor: isBooting
          ? const Color(0xFF09183C)
          : (screen.isAuth ? NoriTheme.protoBarBg : NoriTheme.bg),
      body: isBooting
          ? AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              child: NoriCustomerStartupSplash(
                key: const ValueKey('cus_boot_splash'),
                lang: store.lang,
                stage: store.startupStage,
              ),
            )
          : SafeArea(
              top: screen.isAuth,
              bottom: !showBottomNav,
              child: Stack(
                children: [
                  Positioned.fill(child: _buildActiveScreen(screen)),
                  const Positioned.fill(
                    child: NoriEmergencyDispatchOverlay(),
                  ),
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: NoriLivePushBanner(),
                  ),
                  if (!screen.isAuth && store.showPostLoginBiometricPrompt)
                    const Positioned.fill(
                      child: NoriBiometricPermissionOverlay(),
                    ),
                  Positioned.fill(
                    child: NoriCustomerMobileWebOverlayHost(
                      navigatorKey: navigatorKey,
                    ),
                  ),
                ],
              ),
            ),
      bottomNavigationBar: showBottomNav
          ? NoriCustomerBottomNav(activeScreen: screen)
          : null,
    );
  }
}
