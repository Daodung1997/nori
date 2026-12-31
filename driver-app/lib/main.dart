import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/i18n/nori_i18n.dart';
import 'core/theme/nori_driver_theme.dart';
import 'screens/scr_drv_001_login.dart';
import 'screens/scr_drv_002_forgot_password.dart';
import 'screens/scr_drv_003_reset_password.dart';
import 'screens/scr_drv_004_home.dart';
import 'screens/scr_drv_005_mileage.dart';
import 'screens/scr_drv_006_chat.dart';
import 'screens/scr_drv_007_settings.dart';
import 'screens/scr_drv_008_checkin.dart';
import 'state/driver_store.dart';
import 'widgets/nori_driver_biometric_overlay.dart';
import 'widgets/nori_driver_emergency_overlay.dart';
import 'widgets/nori_driver_mobile_web_overlays.dart';
import 'widgets/nori_driver_notifications_overlay.dart';
import 'widgets/nori_driver_startup_splash.dart';

void main() {
  runApp(const NoriDriverApp());
}

class NoriDriverApp extends StatefulWidget {
  const NoriDriverApp({super.key, this.store});

  final DriverStore? store;

  @override
  State<NoriDriverApp> createState() => _NoriDriverAppState();
}

class _NoriDriverAppState extends State<NoriDriverApp>
    with WidgetsBindingObserver {
  late DriverStore _store;
  late bool _ownsStore;
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey _navigatorSubtreeKey = GlobalKey();
  DateTime? _lastShownToastAt;
  String? _lastScreenId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsStore = widget.store == null;
    _store = widget.store ?? DriverStore();
    _lastScreenId = _store.currentScreenId;
    _store.addListener(_onStoreChanged);
  }

  @override
  void didUpdateWidget(covariant NoriDriverApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.store != null && !identical(widget.store, _store)) {
      _store.removeListener(_onStoreChanged);
      if (_ownsStore) {
        _store.dispose();
      }
      _ownsStore = false;
      _store = widget.store!;
      _lastScreenId = _store.currentScreenId;
      _store.addListener(_onStoreChanged);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _store.onAppResumed();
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

  void _onStoreChanged() {
    if (_lastScreenId != _store.currentScreenId) {
      _lastScreenId = _store.currentScreenId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _messengerKey.currentState?.hideCurrentSnackBar();
      });
    }
    final toast = _store.latestToast;
    if (toast != null && toast.timestamp != _lastShownToastAt) {
      _lastShownToastAt = toast.timestamp;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final messenger = _messengerKey.currentState;
        if (messenger == null) return;
        messenger.hideCurrentSnackBar();

        final (borderColor, prefixIcon) = switch (toast.type) {
          NoriMsgType.success => (NoriColors.success, '✅ '),
          NoriMsgType.warning => (NoriColors.warning, '🔔 '),
          NoriMsgType.error => (NoriColors.danger, '⚠️ '),
          NoriMsgType.info => (NoriColors.teal, '💬 '),
        };

        final isAuthScreen = const {
          'SCR_DRV_001',
          'SCR_DRV_002',
          'SCR_DRV_003',
        }.contains(_store.currentScreenId);

        messenger.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(milliseconds: 2600),
            backgroundColor: Colors.white,
            elevation: 6,
            margin: EdgeInsets.fromLTRB(14, 0, 14, isAuthScreen ? 14 : 68),
            padding: EdgeInsets.zero,
            content: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border(
                  left: BorderSide(color: borderColor, width: 5),
                ),
              ),
              child: Text(
                '$prefixIcon${toast.message}',
                style: const TextStyle(
                  color: NoriColors.text,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        );
      });
    }
  }

  Widget _buildActiveScreen() {
    return switch (_store.currentScreenId) {
      'SCR_DRV_001' => ScrDrv001Login(store: _store),
      'SCR_DRV_002' => ScrDrv002ForgotPassword(store: _store),
      'SCR_DRV_003' => ScrDrv003ResetPassword(store: _store),
      'SCR_DRV_004' => ScrDrv004Home(store: _store),
      'SCR_DRV_005' => ScrDrv005Mileage(store: _store),
      'SCR_DRV_006' => ScrDrv006Chat(store: _store),
      'SCR_DRV_007' => ScrDrv007Settings(store: _store),
      'SCR_DRV_008' => ScrDrv008CheckIn(store: _store),
      _ => ScrDrv001Login(store: _store),
    };
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        return MaterialApp(
          title: 'NORI Partner',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigatorKey,
          scaffoldMessengerKey: _messengerKey,
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            dragDevices: const {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
              PointerDeviceKind.stylus,
              PointerDeviceKind.unknown,
            },
          ),
          theme: NoriDriverTheme.light(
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
            if (!kIsWeb) {
              return scaledChild;
            }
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
                    color: NoriColors.bg,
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
          home: Builder(
            builder: (innerContext) {
              final isBooting = _store.isCheckingInitialSession;
              final isAuthScreen = const {
                'SCR_DRV_001',
                'SCR_DRV_002',
                'SCR_DRV_003',
              }.contains(_store.currentScreenId);
              return Scaffold(
                backgroundColor: isBooting
                    ? const Color(0xFF042F2E)
                    : (isAuthScreen ? NoriColors.protoBar : NoriColors.bg),
                body: isBooting
                    ? AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        child: NoriDriverStartupSplash(
                          key: const ValueKey('drv_boot_splash'),
                          store: _store,
                        ),
                      )
                    : SafeArea(
                        top: isAuthScreen,
                        child: Stack(
                          children: [
                            Positioned.fill(child: _buildActiveScreen()),
                            Positioned.fill(
                              child: NoriDriverEmergencyOverlay(store: _store),
                            ),
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              child: NoriDriverLivePushBanner(store: _store),
                            ),
                            if (!isAuthScreen &&
                                _store.showPostLoginBiometricPrompt)
                              Positioned.fill(
                                child:
                                    NoriDriverBiometricOverlay(store: _store),
                              ),
                            Positioned.fill(
                              child: NoriDriverMobileWebOverlayHost(
                                store: _store,
                                navigatorKey: _navigatorKey,
                              ),
                            ),
                          ],
                        ),
                      ),
              );
            },
          ),
        );
      },
    );
  }
}
