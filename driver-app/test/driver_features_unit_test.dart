import 'dart:convert';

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
    expect(find.textContaining('v1.0.4'), findsWidgets);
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
}
