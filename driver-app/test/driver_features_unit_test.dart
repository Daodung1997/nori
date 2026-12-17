import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nori_driver/core/i18n/nori_i18n.dart';
import 'package:nori_driver/main.dart';
import 'package:nori_driver/models/nori_models.dart';
import 'package:nori_driver/services/nori_driver_api_client.dart';
import 'package:nori_driver/services/nori_route_map_engine.dart';
import 'package:nori_driver/services/nori_transport.dart';
import 'package:nori_driver/state/driver_store.dart';

void main() {
  group('DriverStore Auth, OTP Password Reset & Settings Workflows', () {
    test('SCR_DRV_001 authenticates registered driver by phone or email and rejects invalid credentials', () async {
      final store = DriverStore();

      final badFormat = await store.signInWithCredentials(
        identifier: 'not-a-phone',
        password: 'Nori2026',
      );
      expect(badFormat, isNotNull);

      final wrongPw = await store.signInWithCredentials(
        identifier: '0912345678',
        password: 'WrongPassword123',
      );
      expect(wrongPw, isNotNull);

      final okPhone = await store.signInWithCredentials(
        identifier: '0912345678',
        password: 'Nori2026',
      );
      expect(okPhone, isNull);
      expect(store.currentScreenId, 'SCR_DRV_004');
      expect(store.loggedDriverId, 'D01');
      store.dispose();
    });

    test('SCR_DRV_002 & SCR_DRV_003 OTP password reset enforces 4-rule policy and accepts dynamic server OTP', () async {
      final store = DriverStore();

      final reqErr = await store.requestForgotPasswordOtp('hung.driver@nori-car.vn');
      expect(reqErr, isNull);
      expect(store.currentScreenId, 'SCR_DRV_003');

      // Server returns dynamic OTP preview
      store.apiClient.lastOtpPreview = '839104';
      expect(store.verifyOtp('839104'), isTrue);
      expect(store.verifyOtp('000000'), isFalse);

      // Weak password fails
      final weakErr = store.completePasswordReset(
        otp: '839104',
        newPassword: 'OnlyLettersPassword',
        confirmPassword: 'OnlyLettersPassword',
      );
      expect(weakErr, isNotNull);

      // Mismatched confirm password fails
      final mismatchErr = store.completePasswordReset(
        otp: '839104',
        newPassword: 'DriverNew2026',
        confirmPassword: 'Different2026',
      );
      expect(mismatchErr, isNotNull);

      // Valid reset updates driver password
      final resetErr = store.completePasswordReset(
        otp: '839104',
        newPassword: 'DriverNew2026',
        confirmPassword: 'DriverNew2026',
      );
      expect(resetErr, isNull);

      final loginNew = await store.signInWithCredentials(
        identifier: '0912345678',
        password: 'DriverNew2026',
      );
      expect(loginNew, isNull);
      store.dispose();
    });

    test('SCR_DRV_007 saveAccountSettings updates email, language, Face ID, password, and supports signOut', () {
      final store = DriverStore();
      store.apiClient.lastOtpPreview = '716253';

      final saveErr = store.saveAccountSettings(
        email: 'hung.updated@nori-car.vn',
        selectedLang: AppLang.ja,
        faceIdEnabled: false,
        otp: '716253',
        newPassword: 'UpdatedDrv2026',
      );
      expect(saveErr, isNull);
      expect(store.currentDriver.email, 'hung.updated@nori-car.vn');
      expect(store.currentDriver.faceIdEnabled, isFalse);
      expect(store.lang, AppLang.ja);

      store.signOut();
      expect(store.currentScreenId, 'SCR_DRV_001');
      store.dispose();
    });
  });

  group('DriverStore 1-Way Trip State Machine, Multi-Leg, GPS Mileage & 3-Party Chat', () {
    test('SCR_DRV_004 enforces strict 1-way 3-step progression (waiting -> pickup -> onboard -> done)', () {
      final store = DriverStore();

      // Find a trip starting at TripStep.waiting (BK-105)
      store.selectBooking('BK-105');
      final startStep = store.bookings.firstWhere((b) => b.id == 'BK-105').tripStep;
      expect(startStep, TripStep.waiting);

      // Skipping directly from waiting -> onboard or done is blocked
      expect(store.advanceTripStep('BK-105', TripStep.onboard), isFalse);
      expect(store.advanceTripStep('BK-105', TripStep.done), isFalse);

      // Sequential progression succeeds: waiting -> pickup -> onboard -> done
      expect(store.advanceTripStep('BK-105', TripStep.pickup), isTrue);
      // Backward regression pickup -> waiting is blocked
      expect(store.advanceTripStep('BK-105', TripStep.waiting), isFalse);

      expect(store.advanceTripStep('BK-105', TripStep.onboard), isTrue);
      expect(store.advanceTripStep('BK-105', TripStep.done), isTrue);

      final finalStep = store.bookings.firstWhere((b) => b.id == 'BK-105').tripStep;
      expect(finalStep, TripStep.done);

      // Multi-leg '+' itinerary for V01 has multiple legs on today's schedule
      expect(store.sameDayLegsForVehicle('V01').length, greaterThanOrEqualTo(2));
      store.dispose();
    });

    test('SCR_DRV_005 GPS mileage & confirmDailyOdo validate ODO bounds and compute excess Km fee', () {
      final store = DriverStore();
      final beforeKm = store.totalGpsKmTodayForVehicle('V01');

      store.simulateAdd15Km();
      expect(store.totalGpsKmTodayForVehicle('V01'), closeTo(beforeKm + 15.0, 0.01));

      // endOdo < startOdo must fail validation
      final badOdo = store.confirmDailyOdo(startOdo: 45200, endOdo: 45100);
      expect(badOdo, isNotNull);

      // Valid ODO range updates vehicle ODO and daily mileage log (145 km vs 100 km limit = 45 excess km)
      final okOdo = store.confirmDailyOdo(startOdo: 45200, endOdo: 45345);
      expect(okOdo, isNull);
      expect(store.vehicleById('V01')?.odo, 45345);

      final log = store.todayMileageLogForVehicle('V01');
      expect(log, isNotNull);
      expect(log!.gpsKm, 145.0);
      expect(log.excessKm, 45.0);
      expect(log.excessFee, greaterThan(0));
      store.dispose();
    });

    test('SCR_DRV_006 sendDriverChatMessage auto-translates VI to JA & EN and resolves room IDs', () {
      final store = DriverStore();
      expect(DriverStore.roomIdForBooking('BK-101'), 'ROOM-TRIP-101');

      final beforeCount = store.messagesForRoom('ROOM-TRIP-101').length;
      store.sendDriverChatMessage('ROOM-TRIP-101', 'Tôi đã đến điểm đón trước sảnh ạ.');
      final msgs = store.messagesForRoom('ROOM-TRIP-101');

      expect(msgs.length, beforeCount + 1);
      expect(msgs.last.sender, 'drv');
      expect(msgs.last.ja, isNotEmpty);
      expect(msgs.last.en, isNotEmpty);

      // Free-form driver message & symbols stay verbatim and never get replaced by canned suggestions
      store.sendDriverChatMessage('ROOM-TRIP-101', 'Dạ em đang chờ ở cổng phụ tòa B nhé');
      final customDrv = store.messagesForRoom('ROOM-TRIP-101').last;
      expect(customDrv.originalText, 'Dạ em đang chờ ở cổng phụ tòa B nhé');
      expect(customDrv.en, contains('Dạ em đang chờ ở cổng phụ tòa B nhé'));

      store.sendDriverChatMessage('ROOM-TRIP-101', '::0');
      final symDrv = store.messagesForRoom('ROOM-TRIP-101').last;
      expect(symDrv.originalText, '::0');
      expect(symDrv.vi, '::0');
      expect(symDrv.ja, '::0');
      expect(symDrv.en, '::0');
      store.dispose();
    });

    test('Driver OSM/OSRM route map engine computes Haversine distances and Mercator projection bounds', () {
      const pickup = LatLngPoint(21.0342, 105.8112);
      const industrialPark = LatLngPoint(21.1245, 105.7764);

      expect(pickup.distanceKmTo(industrialPark), greaterThan(8.0));
      final fit = MercatorProjection.fitBounds(
        const [pickup, industrialPark],
        viewportWidth: 360,
        viewportHeight: 220,
      );
      expect(fit.zoom, inInclusiveRange(8, 15));
    });
  });

  testWidgets('SCR_DRV_007 Settings Check Update button renders latest version status cleanly', (tester) async {
    final store = DriverStore();
    store.signInWithFaceId();
    store.navigateTo('SCR_DRV_007');

    await tester.pumpWidget(NoriDriverApp(store: store));
    await tester.pumpAndSettle();

    final btn = find.byKey(const ValueKey('btn_drv_check_version'));
    await tester.ensureVisible(btn);
    await tester.pumpAndSettle();
    await tester.tap(btn);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('lbl_drv_version_status')), findsOneWidget);
    expect(find.textContaining('v1.0.11'), findsWidgets);
    store.dispose();
  });

  testWidgets('SCR_DRV_004 shows empty Today state & blocks 3-party chat for standby driver (0 trips), and renders Route Map cleanly for assigned driver', (tester) async {
    expect(mapTileHttpHeaders, isNotNull);
    expect(mapTileHttpHeaders!['User-Agent'], contains('NoriMobility/'));

    final store = DriverStore();
    // 1. Standby driver with NO assigned bookings today (D04: 0915678901)
    await store.signInWithCredentials(
      identifier: '0915678901',
      password: 'Nori2026',
    );
    store.dismissPostLoginBiometricPrompt();

    await tester.pumpWidget(NoriDriverApp(store: store));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(store.hasTodayAssignedTrip, isFalse);
    expect(find.byKey(const ValueKey('crd_drv_no_trip_today')), findsOneWidget);
    expect(find.byKey(const ValueKey('crd_active_customer')), findsNothing);
    expect(find.byKey(const ValueKey('lnk_drv_map')), findsNothing);

    // 3-party chat is locked & blocked when driver has 0 trip groups
    expect(store.hasDriverTripGroupChat, isFalse);
    store.navigateTo('SCR_DRV_006');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bnr_drv_no_trip_group')), findsOneWidget);
    expect(store.isDriverAdminRoomId(store.activeChatRoomId), isTrue);
    await tester.tap(find.byKey(const ValueKey('tab_drv_chat_trip_group')));
    await tester.pumpAndSettle();
    expect(store.isDriverAdminRoomId(store.activeChatRoomId), isTrue);
    expect(store.latestToast?.message, contains('Chưa có nhóm chat 3 bên'));

    // 2. Assigned driver (D06: 0917890123) renders Today hero card + Route Map cleanly
    store.signOut();
    await store.signInWithCredentials(
      identifier: '0917890123',
      password: 'Nori2026',
    );
    store.dismissPostLoginBiometricPrompt();
    await tester.pumpAndSettle();

    expect(store.hasTodayAssignedTrip, isTrue);
    expect(find.byKey(const ValueKey('lnk_drv_map')), findsOneWidget);

    // Verify 2 route options render on Driver Map and switching Option 2 works cleanly
    final opt0 = find.byKey(const ValueKey('btn_drv_route_opt_0'));
    final opt1 = find.byKey(const ValueKey('btn_drv_route_opt_1'));
    expect(opt0, findsOneWidget);
    expect(opt1, findsOneWidget);

    await tester.ensureVisible(opt1);
    await tester.pumpAndSettle();
    await tester.tap(opt1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify compact car & stop pins (<= 32x32) do not show bulky callout until hovered or tapped
    final carPin = find.byKey(const ValueKey('pin_drv_map_car'));
    final pickupPin = find.byKey(const ValueKey('pin_drv_map_pickup'));
    final dropoffPin = find.byKey(const ValueKey('pin_drv_map_dropoff'));
    expect(carPin, findsOneWidget);
    expect(pickupPin, findsOneWidget);
    expect(dropoffPin, findsOneWidget);
    expect(tester.getSize(carPin).width, lessThanOrEqualTo(32));
    expect(tester.getSize(pickupPin).width, lessThanOrEqualTo(28));
    expect(find.byKey(const ValueKey('callout_drv_map_marker')), findsNothing);

    // Hover mouse over compact car pin -> floating callout reveals vehicle plate
    await tester.ensureVisible(carPin);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(carPin));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('callout_drv_map_marker')), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('callout_drv_map_marker')), findsNothing);

    // Tap compact dropoff pin -> floating callout reveals destination info; tap again dismisses
    await tester.tap(dropoffPin);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('callout_drv_map_marker')), findsOneWidget);
    await tester.tap(dropoffPin);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('callout_drv_map_marker')), findsNothing);

    // Open Fullscreen Map on Driver App and collapse back cleanly
    final fullBtn = find.byKey(const ValueKey('btn_drv_map_fullscreen'));
    expect(fullBtn, findsOneWidget);
    await tester.ensureVisible(fullBtn);
    await tester.pumpAndSettle();
    await tester.tap(fullBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dlg_drv_fullscreen_map')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('btn_drv_map_exit_fullscreen')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dlg_drv_fullscreen_map')), findsNothing);

    final fallbackPair = NoriRouteMapEngine.buildFallbackRouteOptions(const [
      LatLngPoint(21.0342, 105.8112),
      LatLngPoint(21.1186, 105.7812),
    ]);
    expect(fallbackPair.length, 2);
    expect(fallbackPair[0].isOptimal, isTrue);
    expect(fallbackPair[1].isOptimal, isFalse);

    store.navigateTo('SCR_DRV_005');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    store.dispose();
  });

  test('Driver biometric enrollment lifecycle requires explicit permission, binds exact driver account, and supports revocation', () async {
    final store = DriverStore();
    // 1. Fresh device: zero hardcoded biometric driver account
    expect(store.hasEnrolledBiometric, isFalse);
    expect(store.enrolledBiometricLabel, isEmpty);
    final beforeErr = await store.authenticateBiometric(isFingerprint: true);
    expect(beforeErr, isNotNull);

    // 2. First password login as D06 Chiến (0917890123) triggers post-login permission prompt
    final signInErr = await store.signInWithCredentials(
      identifier: '0917890123',
      password: 'Nori2026',
    );
    expect(signInErr, isNull);
    expect(store.loggedDriverId, 'D06');
    expect(store.showPostLoginBiometricPrompt, isTrue);

    // 3. Grant biometric permission -> binds D06 (091****123) to this device
    final enrollErr = await store.enrollBiometricForCurrentDriver();
    expect(enrollErr, isNull);
    expect(store.showPostLoginBiometricPrompt, isFalse);
    expect(store.hasEnrolledBiometric, isTrue);
    expect(store.isCurrentDriverBiometricEnrolled, isTrue);
    expect(store.enrolledBiometricLabel, contains('091****123'));

    // 4. Sign out and sign in temporarily as D01 -> sign out -> biometric login restores D06 specifically!
    store.signOut();
    await store.signInWithCredentials(
      identifier: '0912345678',
      password: 'Nori2026',
    );
    store.signOut();
    final fpErr = await store.authenticateBiometric(isFingerprint: true);
    expect(fpErr, isNull);
    expect(store.currentScreenId, 'SCR_DRV_004');
    expect(store.loggedDriverId, 'D06');
    expect(store.latestToast?.message, contains('Vân tay'));

    // 5. Revoke biometric enrollment -> blocks biometric unlock immediately
    await store.revokeBiometricEnrollment();
    store.signOut();
    expect(store.hasEnrolledBiometric, isFalse);

    final blockedErr = await store.authenticateBiometric(isFingerprint: false);
    expect(blockedErr, isNotNull);
    expect(store.currentScreenId, 'SCR_DRV_001');
    store.dispose();
  });

  testWidgets(
    'Single-driver isolation: logged-in driver sees ONLY own profile, schedule & history and zero cross-driver switchers',
    (tester) async {
      final store = DriverStore();
      final err = await store.signInWithCredentials(
        identifier: '0917890123', // D06 Chiến (HP)
        password: 'Nori2026',
      );
      expect(err, isNull);
      store.dismissPostLoginBiometricPrompt();

      // Store exposes ONLY D06's profile, bookings, and mileage logs
      expect(store.loggedDriverId, 'D06');
      expect(store.drivers.map((d) => d.id).toList(), equals(['D06']));
      expect(store.driverById('D01'), isNull);
      expect(store.driverById('D07'), isNull);
      expect(store.bookings.every((b) => b.driverId == 'D06'), isTrue);
      expect(store.mileageLogs.every((m) => m.driverId == 'D06'), isTrue);

      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      // No cross-driver switcher buttons exist anywhere on SCR_DRV_004
      expect(find.byKey(const ValueKey('demo_drv_D01')), findsNothing);
      expect(find.byKey(const ValueKey('demo_drv_D06')), findsNothing);
      expect(find.byKey(const ValueKey('demo_drv_D07')), findsNothing);
      expect(find.byKey(const ValueKey('btn_toggle_temp_veh')), findsNothing);
      expect(find.byKey(const ValueKey('bar_drv_identity')), findsOneWidget);

      // Personal schedule & history tabs render and switch cleanly
      expect(find.byKey(const ValueKey('tab_drv_sched_today')), findsOneWidget);
      expect(find.byKey(const ValueKey('tab_drv_sched_upcoming')), findsOneWidget);
      expect(find.byKey(const ValueKey('tab_drv_sched_history')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('tab_drv_sched_history')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tab_drv_sched_history')));
      await tester.pumpAndSettle();

      // SCR_DRV_005 renders personal mileage & trip history card
      store.navigateTo('SCR_DRV_005');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('crd_drv_mileage_history')), findsOneWidget);

      // SCR_DRV_007 Settings has no global demo reset button
      store.navigateTo('SCR_DRV_007');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('btn_reset_demo_settings')), findsNothing);

      store.dispose();
    },
  );

  test(
    'Driver token expiry lifecycle proactively refreshes expired JWTs, preserves session on transient offline blips, and force-logs out to SCR_DRV_001 on 401 refresh rejection',
    () async {
      String buildFakeJwt(int expEpochSeconds) {
        final hdr = base64Url
            .encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'))
            .replaceAll('=', '');
        final pay = base64Url
            .encode(utf8.encode('{"sub":"DRV-ACC-01","exp":$expEpochSeconds}'))
            .replaceAll('=', '');
        return '$hdr.$pay.sig';
      }

      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final expiredJwt = buildFakeJwt(nowSec - 120);
      final freshJwt = buildFakeJwt(nowSec + 3600);
      expect(NoriDriverApiClient.isJwtExpired(expiredJwt), isTrue);
      expect(NoriDriverApiClient.isJwtExpired(freshJwt), isFalse);

      var refreshCalls = 0;
      var mode = 'REFRESH_OK';

      final api = NoriDriverApiClient(
        baseUrl: 'https://mock.nori.local/api/v1',
        httpTransportOverride: ({
          required method,
          required uri,
          required headers,
          body,
          required timeout,
        }) async {
          if (uri.path.endsWith('/auth/refresh')) {
            refreshCalls += 1;
            await Future<void>.delayed(const Duration(milliseconds: 10));
            if (mode == 'OFFLINE') {
              throw Exception('SocketException: Temporary 4G drop');
            }
            if (mode == 'REFRESH_401') {
              return (
                statusCode: 401,
                body: jsonEncode({'ok': false, 'code': 'MSG-AUTH-E99'}),
              );
            }
            return (
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'data': {
                  'token': freshJwt,
                  'refresh_token': 'rt_drv_rotated_2',
                },
              }),
            );
          }

          if (uri.path.endsWith('/mobile/screen-sync')) {
            final auth = headers['Authorization'] ?? '';
            if (auth != 'Bearer $freshJwt') {
              return (
                statusCode: 401,
                body: jsonEncode({'ok': false, 'code': 'MSG-AUTH-E99'}),
              );
            }
            return (
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'data': {'today': '2026-12-16'},
              }),
            );
          }

          return (
            statusCode: 200,
            body: jsonEncode({'ok': true, 'data': {}}),
          );
        },
      );

      final store = DriverStore(apiClient: api);
      final loginErr = await store.signInWithCredentials(
        identifier: '0912345678',
        password: 'Nori2026',
      );
      expect(loginErr, isNull);
      expect(store.currentScreenId, 'SCR_DRV_004');

      // 1. Proactive refresh when JWT is expired
      api.authToken = expiredJwt;
      api.refreshToken = 'rt_drv_initial_1';
      final res1 = await api.requestJson('/mobile/screen-sync?screen=drv_home');
      expect(res1.ok, isTrue);
      expect(refreshCalls, 1);
      expect(api.refreshToken, 'rt_drv_rotated_2');
      expect(store.currentScreenId, 'SCR_DRV_004');

      // 2. Concurrent 401 responses share a single-flight /auth/refresh request
      api.authToken = buildFakeJwt(nowSec + 1800);
      final pair = await Future.wait([
        api.requestJson('/mobile/screen-sync?screen=drv_home'),
        api.requestJson('/mobile/screen-sync?screen=drv_chat'),
      ]);
      expect(pair[0].ok, isTrue);
      expect(pair[1].ok, isTrue);
      expect(refreshCalls, 2);

      // 3. Transient network drop during refresh preserves refreshToken & does NOT kick driver out
      mode = 'OFFLINE';
      api.authToken = expiredJwt;
      await api.requestJson('/mobile/screen-sync?screen=drv_home');
      expect(api.refreshToken, 'rt_drv_rotated_2');
      expect(store.currentScreenId, 'SCR_DRV_004');

      // 4. Server rejects refresh token with 401 -> force-logs out to SCR_DRV_001 with MSG-AUTH-E99 toast
      mode = 'REFRESH_401';
      final expiredRes =
          await api.requestJson('/mobile/screen-sync?screen=drv_home');
      expect(expiredRes.statusCode, 401);
      expect(api.authToken, isNull);
      expect(api.refreshToken, isNull);
      expect(store.currentScreenId, 'SCR_DRV_001');
      expect(
        store.latestToast?.message,
        contains('Phiên đăng nhập đã hết hạn'),
      );

      // 5. Protected endpoint returning 401 with missing refreshToken also force-logs out immediately
      store.navigateTo('SCR_DRV_004');
      api.authToken = buildFakeJwt(nowSec + 1800);
      api.refreshToken = null;
      final missingRtRes =
          await api.requestJson('/mobile/screen-sync?screen=drv_home');
      expect(missingRtRes.statusCode, 401);
      expect(store.currentScreenId, 'SCR_DRV_001');

      store.dispose();
    },
  );

  testWidgets(
    'SCR_DRV_006 quick-prompt picker supports accent-insensitive search across 22 driver prompts and inserts into composer',
    (tester) async {
      final store = DriverStore();
      await store.signInWithCredentials(
        identifier: '0912345678',
        password: 'Nori2026',
      );
      store.dismissPostLoginBiometricPrompt();
      store.navigateTo('SCR_DRV_006');

      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('sel_drv_quick_prompt')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dlg_drv_quick_prompt')),
        findsOneWidget,
      );
      expect(find.textContaining('(26)'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_quick_prompt_search')),
        '20 phut nua chung ta se toi noi',
      );
      await tester.pumpAndSettle();
      final matchFinder = find.textContaining(
        'Đường thông thoáng, dự kiến khoảng 20 phút nữa chúng ta sẽ tới nơi ạ.',
      );
      expect(matchFinder, findsOneWidget);

      await tester.tap(matchFinder);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dlg_drv_quick_prompt')), findsNothing);

      final tf = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_chat_text')),
      );
      expect(
        tf.controller?.text,
        'Đường thông thoáng, dự kiến khoảng 20 phút nữa chúng ta sẽ tới nơi ạ.',
      );
      store.dispose();
    },
  );

  test(
    'Live first-time driver login hydrates driver profile, vehicle, and today trips immediately with transient retry resilience',
    () async {
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final header = base64Url
          .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
          .replaceAll('=', '');
      final payload = base64Url
          .encode(
            utf8.encode(
              jsonEncode({'sub': 'DRV-ACC-32', 'role': 'R02', 'exp': nowSec + 1800}),
            ),
          )
          .replaceAll('=', '');
      final validJwt = '$header.$payload.sig';

      var drvHomeAttempts = 0;
      var bootstrapCalls = 0;

      final api = NoriDriverApiClient(
        baseUrl: 'http://fake.nori.local/api/v1',
        httpTransportOverride: ({
          required method,
          required uri,
          required headers,
          body,
          required timeout,
        }) async {
          if (uri.path.endsWith('/auth/driver/login')) {
            return (
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'data': {
                  'token': validJwt,
                  'refresh_token': 'rt_first_login_32',
                  'biometric_token': validJwt,
                  'account': {
                    'id': 'DRV-ACC-32',
                    'role': 'R02',
                    'phone': '0912000032',
                    'email': 'driver32@nori-car.vn',
                    'full_name': 'Hà Văn Dũng',
                    'branch_id': 'BR-12',
                    'driver_id': 'D32',
                    'ui_lang': 'vi',
                    'face_id_enabled': true,
                    'status': 'ACTIVE',
                  },
                  'driver_profile': {
                    'id': 'D32',
                    'name': 'Hà Văn Dũng',
                    'license': 'B2',
                    'langs': ['VI', 'EN', 'JA'],
                    'branch': 'HY',
                    'phone': '0912000032',
                    'email': 'driver32@nori-car.vn',
                    'rating': '5.0',
                    'appLang': 'vi',
                    'faceIdEnabled': true,
                    'defaultVeh': '',
                    'todayVeh': 'V32',
                  },
                },
              }),
            );
          }

          if (uri.path.endsWith('/bootstrap')) {
            bootstrapCalls++;
            return (
              statusCode: 200,
              body: jsonEncode({'ok': true, 'data': {}}),
            );
          }

          if (uri.path.endsWith('/mobile/screen-sync')) {
            final screen = uri.queryParameters['screen'] ?? '';
            if (screen == 'drv_home') {
              drvHomeAttempts++;
              // Simulate a transient first-attempt network hiccup on first login
              if (drvHomeAttempts == 1) {
                throw StateError('Simulated transient socket reset');
              }
              return (
                statusCode: 200,
                body: jsonEncode({
                  'ok': true,
                  'data': {
                    'today': NoriI18n.todayIso,
                    'drivers': [
                      {
                        'id': 'D32',
                        'name': 'Hà Văn Dũng',
                        'license': 'B2',
                        'langs': ['VI', 'EN', 'JA'],
                        'branch': 'HY',
                        'phone': '0912000032',
                        'email': 'driver32@nori-car.vn',
                        'rating': '5.0',
                        'appLang': 'vi',
                        'faceIdEnabled': true,
                        'defaultVeh': '',
                        'todayVeh': 'V32',
                        'leaves': <Map<String, dynamic>>[],
                      },
                    ],
                    'vehicles': [
                      {
                        'id': 'V32',
                        'plate': '89A-532.43',
                        'model': 'Toyota Innova Cross HEV (2025)',
                        'seats': 7,
                        'minLicense': 'B2',
                        'branch': 'HY',
                        'odo': 15400,
                      },
                    ],
                    'bookings': [
                      {
                        'id': 'BK-FIRST-32',
                        'bookingNo': 'BK-2612-0108',
                        'date': NoriI18n.todayIso,
                        'endDate': NoriI18n.todayIso,
                        'start': '08:00',
                        'end': '17:00',
                        'cusId': 'C32',
                        'passenger': 'Sato Ken',
                        'branch': 'HY',
                        'type': 'fixed',
                        'vehicleId': 'V32',
                        'driverId': 'D32',
                        'route_vi': 'KCN Thăng Long II → Hà Nội',
                        'route_ja': 'タンロンII工業団地 → ハノイ',
                        'route_en': 'Thang Long II IP → Hanoi',
                        'status': 'confirmed',
                        'tripStep': 'waiting',
                      },
                    ],
                    'contracts': <Map<String, dynamic>>[],
                    'appNotifications': <Map<String, dynamic>>[],
                  },
                }),
              );
            }
            return (
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'data': {
                  'chatRooms': [
                    {
                      'id': 'ROOM-DRV-ADMIN-D32',
                      'type': 'drv_admin',
                      'driverId': 'D32',
                      'unreadDrv': 2,
                      'title_vi': 'Điều phối NORI',
                    },
                  ],
                  'chatMessages': <Map<String, dynamic>>[],
                  'mileageLogs': <Map<String, dynamic>>[],
                },
              }),
            );
          }

          return (
            statusCode: 200,
            body: jsonEncode({'ok': true, 'data': {}}),
          );
        },
      );

      final store = DriverStore(apiClient: api, forceLiveMode: true);
      // Before first login, live store starts completely empty
      expect(store.drivers, isEmpty);
      expect(store.bookings, isEmpty);

      final err = await store.signInWithCredentials(
        identifier: '0912000032',
        password: 'Nori@2026',
      );
      expect(err, isNull);
      expect(store.currentScreenId, 'SCR_DRV_004');

      // Fast /mobile/screen-sync?screen=drv_home retried once and avoided heavy /bootstrap
      expect(drvHomeAttempts, 2);
      expect(bootstrapCalls, 0);

      // Driver identity, vehicle, and today's assigned trip are 100% loaded immediately
      expect(store.loggedDriverId, 'D32');
      expect(store.currentDriver.name, 'Hà Văn Dũng');
      expect(store.currentDriver.email, 'driver32@nori-car.vn');
      expect(store.currentDriver.branch, 'HY');
      expect(store.currentDriverVehicle?.plate, '89A-532.43');
      expect(store.hasTodayAssignedTrip, isTrue);
      expect(store.activeBooking.id, 'BK-FIRST-32');
      expect(store.activeBooking.passenger, 'Sato Ken');

      // Allow non-blocking secondary warm-up (chat & mileage) to complete
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(store.unreadChatMessagesCount, 2);

      store.dispose();
    },
  );

  test(
    'Multi-stop route engine resolves 4-stop text routes without mapsUrl, extracts coordinates, and builds multi-waypoint Google Maps URL',
    () {
      final stops = NoriRouteMapEngine.resolveTripStops(
        routeText:
            'Lotte Center -> KCN Yên Phong (Bắc Ninh) → Số 99 Đường Lê Văn Thiêm → KCN Thăng Long II (Họp đối tác)',
        mapsUrl: '',
        branch: 'HN',
      );
      expect(stops.pickupLabel, 'Lotte Center');
      expect(
        stops.midLabels,
        ['KCN Yên Phong (Bắc Ninh)', 'Số 99 Đường Lê Văn Thiêm'],
      );
      expect(stops.dropoffLabel, 'KCN Thăng Long II');
      expect(stops.midWaypoints.length, 2);
      expect(stops.pickupResolved, isTrue);
      expect(stops.midResolved[0], isTrue);
      expect(stops.midResolved[1], isFalse); // custom street before async geocode
      expect(stops.dropoffResolved, isTrue);

      // Unresolved street stop is passed as encoded Vietnamese address to Google Maps Directions
      final dirUrl = stops.googleMapsDirectionsUrl;
      expect(dirUrl, contains('origin=21.03210,105.81260'));
      expect(dirUrl, contains('destination=20.92350,106.05120'));
      expect(dirUrl, contains('waypoints=21.19820,105.96150%7C'));
      expect(dirUrl, contains('99'));

      // Once geocoder caches exact coordinate for custom street, resolveTripStops resolves all 4 stops in 0ms
      NoriRouteMapEngine.cachePlaceCoordinate(
        'Số 99 Đường Lê Văn Thiêm',
        const LatLngPoint(20.99812, 105.80245),
      );
      final afterCache = NoriRouteMapEngine.resolveTripStops(
        routeText:
            'Lotte Center -> KCN Yên Phong (Bắc Ninh) → Số 99 Đường Lê Văn Thiêm → KCN Thăng Long II (Họp đối tác)',
        mapsUrl: '',
        branch: 'HN',
      );
      expect(afterCache.hasUnresolvedStops, isFalse);
      expect(afterCache.midWaypoints[1].lat, closeTo(20.99812, 0.0001));

      final tr1 = NoriI18n.translateMessage(
        'What is your name ?',
        fallbackLang: 'vi',
      );
      expect(tr1.origLang, 'en');
      expect(tr1.vi, 'Tên bạn là gì?');
      expect(tr1.ja, 'お名前は何ですか？');

      final tr2 = NoriI18n.translateMessage(
        'What is this ?',
        fallbackLang: 'vi',
      );
      expect(tr2.origLang, 'en');
      expect(tr2.vi, 'Đây là cái gì?');
      expect(
        NoriI18n.stripPlaceholderPrefix(
          '[Dịch tự động EN→VI] What is your name ?',
        ),
        'What is your name ?',
      );
    },
  );

  testWidgets(
    'Driver App shows Passenger Phone + Call Passenger below Name-Dept on SCR_DRV_004 and persistent SOS Dispatch button across all screens',
    (tester) async {
      testDialedPhones.clear();
      expect(sanitizePhoneForDialer('0901-234-567'), '0901234567');

      final store = DriverStore();
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      // 1. SOS Emergency Dispatch icon is visible on SCR_DRV_001 Login
      expect(
        find.byKey(const ValueKey('btn_drv_emergency_sos')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('btn_drv_emergency_sos')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dlg_drv_emergency_sos')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('btn_drv_sos_dial_primary')));
      await tester.pumpAndSettle();
      expect(testDialedPhones.last, '02438881111');

      // 2. Navigate to SCR_DRV_004 Home (corporate booking BK-101 Tanaka Kenji)
      store.navigateTo('SCR_DRV_004');
      await tester.pumpAndSettle();

      expect(find.textContaining('👤 Tanaka Kenji'), findsOneWidget);
      expect(find.textContaining('📞 0901234567'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('btn_drv_call_passenger')),
        findsOneWidget,
      );

      // Verify amber customer notes box sits strictly BELOW passenger phone and ABOVE route
      final phoneRect = tester.getRect(
        find.byKey(const ValueKey('btn_drv_call_passenger')),
      );
      final notesRect = tester.getRect(
        find.byKey(const ValueKey('box_customer_notes')),
      );
      final routeRect = tester.getRect(
        find.byKey(const ValueKey('txt_drv_active_route')),
      );
      expect(notesRect.top, greaterThanOrEqualTo(phoneRect.bottom));
      expect(routeRect.top, greaterThanOrEqualTo(notesRect.bottom));

      // Verify 3-line clamping + Show more / Show less toggle on narrow mobile viewport
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpAndSettle();

      final collapsedText = tester.widget<Text>(
        find.byKey(const ValueKey('txt_drv_customer_notes_body')),
      );
      expect(collapsedText.maxLines, 3);
      expect(collapsedText.overflow, TextOverflow.ellipsis);
      expect(
        find.byKey(const ValueKey('btn_drv_notes_toggle')),
        findsOneWidget,
      );
      expect(find.text('Xem thêm'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('btn_drv_notes_toggle')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('btn_drv_notes_toggle')));
      await tester.pumpAndSettle();

      final expandedText = tester.widget<Text>(
        find.byKey(const ValueKey('txt_drv_customer_notes_body')),
      );
      expect(expandedText.maxLines, isNull);
      expect(find.text('Thu gọn'), findsOneWidget);

      // Collapse back to 3 lines
      await tester.tap(find.byKey(const ValueKey('btn_drv_notes_toggle')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('txt_drv_customer_notes_body')),
            )
            .maxLines,
        3,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('btn_drv_call_passenger')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('btn_drv_call_passenger')));
      await tester.pumpAndSettle();
      expect(testDialedPhones.last, '0901234567');

      // 3. Verify SOS icon remains visible across SCR_DRV_005, SCR_DRV_006, SCR_DRV_007
      for (final scrId in ['SCR_DRV_005', 'SCR_DRV_006', 'SCR_DRV_007']) {
        store.navigateTo(scrId);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('btn_drv_emergency_sos')),
          findsOneWidget,
        );
      }

      store.dispose();
    },
  );

  testWidgets(
    'Cross-language TTS settings & chat voice readout: VI/EN driver phrase speaks JA for Japanese guest, EN for English guest, and VI for Vietnamese guest',
    (tester) async {
      testSpokenPhrases.clear();
      final store = DriverStore();
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      // 1. Driver UI = Vietnamese (VI), active trip BK-101 passenger = Tanaka Kenji (Japanese guest)
      final innerCtx = tester.element(find.byType(Scaffold));
      store.setLang(AppLang.vi);
      store.selectBooking('BK-101');
      store.selectChatRoom('ROOM-TRIP-101');
      store.navigateTo('SCR_DRV_006');
      await tester.pumpAndSettle();
      ScaffoldMessenger.maybeOf(innerCtx)?.clearSnackBars();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('sel_drv_quick_prompt')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dlg_drv_quick_prompt')),
        findsOneWidget,
      );

      const viInCar =
          'Xin mời anh/chị thắt dây an toàn, chúng ta bắt đầu xuất phát ạ.';
      await tester.tap(find.text(viInCar));
      await tester.pumpAndSettle();

      // Input holds Vietnamese text for driver to edit, speak button targets Japanese (JA) ONLY in input box (no speak icons on chat bubbles)
      expect(find.text('Đọc'), findsNothing);
      final tfVi = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_chat_text')),
      );
      expect(tfVi.controller?.text, viInCar);
      expect(
        find.byKey(const ValueKey('btn_drv_speak_input')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('btn_drv_speak_input')));
      await tester.pumpAndSettle();
      expect(testSpokenPhrases, isNotEmpty);
      expect(testSpokenPhrases.last.lang, 'ja');
      expect(
        testSpokenPhrases.last.text,
        'シートベルトをお締めください。それでは出発いたします。',
      );

      // 2. Driver UI = English (EN) while passenger is still Japanese (Tanaka Kenji) -> still speaks Japanese (JA)
      store.setLang(AppLang.en);
      await tester.pumpAndSettle();
      ScaffoldMessenger.maybeOf(innerCtx)?.clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sel_drv_quick_prompt')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Please fasten your seatbelt; we are departing now.'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('btn_drv_speak_input')));
      await tester.pumpAndSettle();
      expect(testSpokenPhrases.last.lang, 'ja');
      expect(
        testSpokenPhrases.last.text,
        'シートベルトをお締めください。それでは出発いたします。',
      );

      // 3. Switch to English guest (Mr. Arino) while Driver UI = VI -> speaks English (EN)
      store.setLang(AppLang.vi);
      final enTarget = store.resolveComposerTtsLang(
        roomId: 'ROOM-TRIP-105',
        isAdminRoom: false,
        passengerHint: 'Mr. Arino',
      );
      expect(enTarget, 'en');

      // 4. Vietnamese passenger (Phạm Thu Hà) while Driver UI = EN -> speaks Vietnamese (VI)
      store.setLang(AppLang.en);
      final viTarget = store.resolveComposerTtsLang(
        roomId: 'ROOM-CUSTOM-VI',
        isAdminRoom: false,
        passengerHint: 'Phạm Thu Hà',
      );
      expect(viTarget, 'vi');

      // 5. Verify Settings screen TTS controls + auto-speak on quick select
      store.setLang(AppLang.vi);
      store.navigateTo('SCR_DRV_007');
      await tester.pumpAndSettle();
      ScaffoldMessenger.maybeOf(innerCtx)?.clearSnackBars();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('crd_drv_tts_settings')),
        findsOneWidget,
      );
      store.setTtsAutoSpeakQuickSelect(true);

      store.navigateTo('SCR_DRV_006');
      await tester.pumpAndSettle();
      final countBefore = testSpokenPhrases.length;
      await tester.tap(find.byKey(const ValueKey('sel_drv_quick_prompt')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Nhiệt độ điều hòa trong xe hiện tại đã vừa ý anh/chị chưa ạ?'),
      );
      await tester.pumpAndSettle();
      expect(testSpokenPhrases.length, countBefore + 1);
      expect(testSpokenPhrases.last.lang, 'ja');
      expect(
        testSpokenPhrases.last.text,
        '車内のエアコンの温度はいかがでしょうか？',
      );

      store.dispose();
    },
  );
}
