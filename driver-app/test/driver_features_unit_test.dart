import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nori_driver/core/i18n/nori_i18n.dart';
import 'package:nori_driver/core/utils/nori_number_formatter.dart';
import 'package:nori_driver/main.dart';
import 'package:nori_driver/models/nori_models.dart';
import 'package:nori_driver/services/nori_driver_api_client.dart';
import 'package:nori_driver/services/nori_route_map_engine.dart';
import 'package:nori_driver/services/nori_transport.dart';
import 'package:nori_driver/state/driver_store.dart';
import 'package:nori_driver/widgets/driver_route_map_widget.dart';
import 'package:nori_driver/widgets/daily_report_voice_assistant.dart';
import 'package:nori_driver/widgets/daily_working_report_sheet.dart';
import 'package:nori_driver/widgets/driver_today_multi_trip_strip.dart';
import 'package:nori_driver/widgets/driver_trip_time_overtime_strip.dart';
import 'package:nori_driver/widgets/trip_step_odo_prompt_sheet.dart';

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
    expect(find.textContaining('v1.0.12'), findsWidgets);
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

  test(
    'Driver NoriRouteMapEngine 3-Option Map Mode switching updates tile proxy URLs and traffic congestion flags',
    () {
      NoriRouteMapEngine.applyMapModeJson({
        'engine_mode': 'LEGACY_OSM_OSRM',
        'use_vietmap_tiles': false,
        'use_vietmap_places': false,
        'traffic_aware_active': false,
        'demo_peak_traffic_simulation': false,
      });
      expect(
        NoriRouteMapEngine.buildStreetTileUrl(12, 3251, 1803),
        'https://tile.openstreetmap.de/12/3251/1803.png',
      );

      NoriRouteMapEngine.applyMapModeJson({
        'engine_mode': 'PURE_VIETMAP',
        'use_vietmap_tiles': true,
        'use_vietmap_places': true,
        'traffic_aware_active': false,
        'demo_peak_traffic_simulation': false,
        'mode_badge_vi': '🗺️ Option 2: 100% Vietmap',
      });
      expect(NoriRouteMapEngine.mapModeNotifier.value.isCommercialMode, isTrue);
      expect(
        NoriRouteMapEngine.buildStreetTileUrl(12, 3251, 1803),
        contains('/map-engine/tiles/12/3251/1803.png'),
      );

      const jamGeom = DrivingRouteGeometry(
        points: [LatLngPoint(21.03, 105.81), LatLngPoint(21.11, 105.78)],
        distanceKm: 15.0,
        durationMinutes: 38,
        fromOsrm: true,
        congestionDelayMinutes: 15,
        trafficLevel: 'TRAFFIC_JAM',
      );
      expect(jamGeom.isTrafficJam, isTrue);

      NoriRouteMapEngine.applyMapModeJson({
        'engine_mode': 'LEGACY_OSM_OSRM',
        'use_vietmap_tiles': false,
        'use_vietmap_places': false,
        'traffic_aware_active': false,
        'demo_peak_traffic_simulation': false,
      });
    },
  );

  testWidgets(
    'SCR_DRV_005 Daily Working Report sheet opens, chains per-leg ODO, displays 16-item vehicle inspection checklist, and submits report',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = DriverStore();
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();
      store.navigateTo('SCR_DRV_005');
      await tester.pumpAndSettle();

      final openBtn = find.byKey(const ValueKey('btn_open_daily_working_report'));
      await tester.scrollUntilVisible(
        openBtn,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(openBtn, findsOneWidget);

      await tester.tap(openBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('sheet_drv_daily_working_report')),
        findsOneWidget,
      );

      // Verify 3 fees (Parking/Toll, ACV Airport, VETC ex-VAT) are attached per trip leg and auto-summed
      expect(
        find.byKey(const ValueKey('inp_drv_leg_parking_0')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('inp_drv_leg_acv_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('inp_drv_leg_vetc_0')), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_leg_parking_0')),
        '20000',
      );
      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_leg_acv_0')),
        '15000',
      );
      await tester.pumpAndSettle();

      // Add a chained trip leg and enter VETC on the second/new leg
      final addLegBtn = find.byKey(const ValueKey('btn_drv_add_report_leg'));
      expect(addLegBtn, findsOneWidget);
      await tester.tap(addLegBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_leg_vetc_1')),
        '32407',
      );
      await tester.pumpAndSettle();

      final summaryWidget = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('lbl_drv_legs_fee_summary')),
          matching: find.byType(Text),
        ),
      );
      expect(summaryWidget.data, contains('20000'));
      expect(summaryWidget.data, contains('15000'));
      expect(summaryWidget.data, contains('32407'));

      // Verify explicit Gasoline vs Diesel toggle on Fuel Refueling section
      final dieselBtn = find.byKey(const ValueKey('btn_drv_fuel_diesel'));
      await tester.ensureVisible(dieselBtn);
      await tester.tap(dieselBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_fuel_liters')),
        '44.5',
      );
      await tester.pumpAndSettle();

      // Verify submit button is reachable and submits cleanly, updating SCR_DRV_005 total km immediately
      final submitBtn =
          find.byKey(const ValueKey('btn_drv_submit_daily_working_report'));
      expect(submitBtn, findsOneWidget);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      // Sheet closes on successful submit and SCR_DRV_005 displays updated status & Diesel badge
      expect(
        find.byKey(const ValueKey('sheet_drv_daily_working_report')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('box_drv_today_report_status')),
        findsOneWidget,
      );

      // Verify past-date report opens strictly in Read-Only mode (no Add Leg button, read-only banner shown)
      store.applySubmittedDailyWorkingReportLocal({
        'report_date': '2025-12-01',
        'vehicle_id': 'V01',
        'odo_start_km': 44100,
        'odo_end_km': 44178,
        'fuel_gasoline_liters': 35.0,
        'legs': [
          {
            'leg_seq': 1,
            'from_place': 'Đào Tấn',
            'to_place': 'KCN Thăng Long',
            'start_time': '08:00',
            'end_time': '17:00',
            'odo_start_km': 44100,
            'odo_end_km': 44178,
          },
        ],
      });
      await tester.pumpAndSettle();

      // Dismiss toast snackbar so bottom history list is completely uncovered
      final innerScaffoldCtx = tester.element(find.byType(Scaffold).first);
      ScaffoldMessenger.maybeOf(innerScaffoldCtx)?.clearSnackBars();
      await tester.pumpAndSettle();

      final pastRow =
          find.byKey(const ValueKey('row_drv_history_report_2025-12-01'));
      await tester.scrollUntilVisible(
        pastRow,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(pastRow);
      await tester.pumpAndSettle();
      await tester.tap(pastRow);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('sheet_drv_report_history_viewer')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('lbl_drv_report_readonly_banner')),
        findsOneWidget,
      );
      // Redundant 4-box horizontal date strip is omitted; clean calendar picker button remains
      expect(
        find.byKey(const ValueKey('list_drv_history_report_dates')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('btn_drv_history_pick_calendar')),
        findsOneWidget,
      );
      // Strictly display-only: ZERO editable TextField widgets inside the history viewer popup
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('sheet_drv_report_history_viewer')),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );

      // Tapping close button on display-only past report popup closes cleanly
      await tester.tap(
        find.byKey(const ValueKey('btn_drv_close_report_history_bottom')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('sheet_drv_report_history_viewer')),
        findsNothing,
      );

      store.dispose();
    },
  );

  testWidgets(
    'SCR_DRV_004 omits top multi-trip strip and uses sequential 3-step bar (1. Đang đón -> 2. Khách trên xe + ODO -> 3. Hoàn thành + ODO)',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = DriverStore();
      store.navigateTo('SCR_DRV_004');
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      // Header displays clean driver name; redundant top multi-trip strip, trip status pill, & extra CTA buttons are absent
      expect(find.text('Nguyễn Văn Hùng'), findsOneWidget);
      expect(find.byKey(const ValueKey('bar_drv_identity')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chip_drv_identity_vehicle_state')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('strip_drv_today_multi_trips')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('btn_drv_cta_pickup_odo')),
        findsNothing,
      );

      // Select BK-105 (initially TripStep.waiting) via bottom schedule list
      final bk105Row = find.byKey(const ValueKey('trip_item_BK-105'));
      await tester.ensureVisible(bk105Row);
      await tester.tap(bk105Row);
      await tester.pumpAndSettle();
      expect(store.activeBooking.id, 'BK-105');
      expect(store.activeBooking.tripStep, TripStep.waiting);

      // Step 1: Tap '1. Đang đón' -> transitions WAITING -> PICKUP
      final step1Btn = find.byKey(const ValueKey('btn_step_pickup'));
      await tester.ensureVisible(step1Btn);
      await tester.tap(step1Btn);
      await tester.pumpAndSettle();
      expect(
        store.bookings.firstWhere((b) => b.id == 'BK-105').tripStep,
        TripStep.pickup,
      );

      // Step 2: Tap '2. Khách trên xe' -> opens ODO & pickup time sheet -> transitions PICKUP -> ONBOARD
      final step2Btn = find.byKey(const ValueKey('btn_step_onboard'));
      await tester.ensureVisible(step2Btn);
      await tester.tap(step2Btn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('sheet_drv_trip_step_odo')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_step_odo')),
        '46000',
      );
      await tester.tap(
        find.byKey(const ValueKey('btn_drv_confirm_step_odo')),
      );
      await tester.pumpAndSettle();

      final afterPickup = store.bookings.firstWhere((b) => b.id == 'BK-105');
      expect(afterPickup.tripStep, TripStep.onboard);
      expect(afterPickup.odoStartKm, 46000);
      expect(afterPickup.actualPickupTime.isNotEmpty, isTrue);

      // Step 3: Tap '3. Hoàn thành' -> opens ODO & drop-off time sheet -> transitions ONBOARD -> DONE
      final step3Btn = find.byKey(const ValueKey('btn_step_done'));
      await tester.ensureVisible(step3Btn);
      await tester.tap(step3Btn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_step_odo')),
        '46038',
      );
      await tester.tap(
        find.byKey(const ValueKey('btn_drv_confirm_step_odo')),
      );
      await tester.pumpAndSettle();

      final afterDone = store.bookings.firstWhere((b) => b.id == 'BK-105');
      expect(afterDone.tripStep, TripStep.done);
      expect(afterDone.odoEndKm, 46038);
      expect(afterDone.effectiveKm, 38);
      expect(afterDone.actualDropoffTime.isNotEmpty, isTrue);

      store.dispose();
    },
  );

  testWidgets(
    'DriverTodayMultiTripStrip fits <=3 trips on 1 row and activates horizontal scrolling with arrows & scrollbar when >3 trips',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = DriverStore();
      Booking mkTrip(String id, String st, String et, TripStep step) => Booking(
            id: id,
            bookingNo: id,
            date: '2026-12-07',
            endDate: '2026-12-07',
            start: st,
            end: et,
            cusId: 'C01',
            passenger: 'Tanaka Kenji',
            vehicleId: 'V01',
            driverId: 'D01',
            kmToday: 22,
            tripStep: step,
          );

      final fiveTrips = [
        mkTrip('T1', '08:00', '09:00', TripStep.done),
        mkTrip('T2', '10:00', '11:00', TripStep.done),
        mkTrip('T3', '13:00', '14:00', TripStep.pickup),
        mkTrip('T4', '15:00', '16:00', TripStep.waiting),
        mkTrip('T5', '17:00', '18:00', TripStep.waiting),
      ];

      // 1) 3 trips -> 1-row fit, NO horizontal scroll container
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(14),
              child: DriverTodayMultiTripStrip(
                store: store,
                todayTrips: fiveTrips.take(3).toList(),
                activeBookingId: 'T3',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('scroll_drv_today_multi_trips')),
        findsNothing,
      );
      final strip3Rect = tester
          .getRect(find.byKey(const ValueKey('strip_drv_today_multi_trips')));
      for (final id in const ['T1', 'T2', 'T3']) {
        final r = tester.getRect(find.byKey(ValueKey('pill_drv_trip_$id')));
        expect(r.right <= strip3Rect.right, isTrue);
      }

      // 2) 5 trips (> 3) -> activates horizontal scroll strip + next/prev arrow buttons
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(14),
              child: DriverTodayMultiTripStrip(
                store: store,
                todayTrips: fiveTrips,
                activeBookingId: 'T1',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollFinder =
          find.byKey(const ValueKey('scroll_drv_today_multi_trips'));
      expect(scrollFinder, findsOneWidget);
      expect(
        find.byKey(const ValueKey('btn_drv_trips_scroll_next')),
        findsOneWidget,
      );

      final scrollableState = tester.state<ScrollableState>(
        find.descendant(of: scrollFinder, matching: find.byType(Scrollable)),
      );
      expect(scrollableState.position.pixels, 0);

      // Tap '>' arrow button -> scrolls horizontally right so T5 comes into view
      await tester.tap(find.byKey(const ValueKey('btn_drv_trips_scroll_next')));
      await tester.pumpAndSettle();
      expect(scrollableState.position.pixels, greaterThan(0));

      store.dispose();
    },
  );

  testWidgets(
    'Driver App Scheduled vs Actual Time + ODO strip and TripStepOdoPromptSheet record ODO & timestamps without per-trip Overtime calculation',
    (WidgetTester tester) async {
      final store = DriverStore();
      await store.signInWithCredentials(
        identifier: '0912345678',
        password: 'Nori2026',
      );

      const recordedDoneTrip = Booking(
        id: 'BK-DRV-REC-1',
        bookingNo: 'CT-261228-11',
        date: '2026-12-28',
        endDate: '2026-12-28',
        start: '10:00',
        end: '11:15',
        cusId: 'C01',
        passenger: 'Tanaka Kenji',
        vehicleId: 'V01',
        driverId: 'D01',
        tripStep: TripStep.done,
        odoStartKm: 45224,
        odoEndKm: 45246,
        actualPickupTime: '10:00',
        actualDropoffTime: '11:45',
      );
      expect(recordedDoneTrip.effectiveKm, 22);
      expect(recordedDoneTrip.hasActualPickup, isTrue);
      expect(recordedDoneTrip.hasActualDropoff, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                DriverTripTimeOvertimeStrip(
                  lang: AppLang.vi,
                  booking: recordedDoneTrip,
                ),
                Expanded(
                  child: TripStepOdoPromptSheet(
                    store: store,
                    booking: const Booking(
                      id: 'BK-DRV-REC-2',
                      bookingNo: 'CT-261228-12',
                      date: '2026-12-28',
                      endDate: '2026-12-28',
                      start: '14:00',
                      end: '15:15',
                      cusId: 'C01',
                      passenger: 'Tanaka Kenji',
                      vehicleId: 'V01',
                      driverId: 'D01',
                      tripStep: TripStep.onboard,
                      odoStartKm: 45246,
                      actualPickupTime: '14:00',
                    ),
                    targetStep: TripStep.done,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('box_drv_trip_time_ot_BK-DRV-REC-1')),
        findsOneWidget,
      );
      expect(find.textContaining('10:00 → 11:45 · ODO 45224→45246 (22 km)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('badge_drv_trip_ot_BK-DRV-REC-1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('box_drv_step_overtime_preview')),
        findsNothing,
      );

      store.dispose();
    },
  );

  test(
    'Driver App SCR_DRV_006 consolidates multiple trips of the same customer account into 1 single 3-party chat group',
    () {
      final store = DriverStore();
      // Default demo data for D01 has Tanaka Kenji (multiple trips) + Mr. Arino -> collapses strictly by unique customer!
      final groupsBefore = store.driverThreePartyGroups;
      expect(groupsBefore.length, 2);

      // Even if Tanaka Kenji (U-C01) books 3 more trips today with D01, all resolve to ROOM-TRIP-101 and group count stays 2!
      for (final b in store.bookings) {
        if (b.passenger == 'Tanaka Kenji' && b.driverId == 'D01') {
          expect(store.resolveRoomIdForBooking(b.id), 'ROOM-TRIP-101');
        }
      }
      store.dispose();
    },
  );

  testWidgets(
    'Driver App total trip distance strictly sums per-leg (odoEnd - odoStart) excluding deadhead gaps and unstarted trips',
    (WidgetTester tester) async {
      final store = DriverStore();
      await store.signInWithCredentials(
        identifier: '0912345678',
        password: 'Nori2026',
      );

      // Submit a multi-leg daily working report where:
      // - Leg 1: 45200 -> 45224 (24 km)
      // - Deadhead gap between Leg 1 dropoff and Leg 2 pickup: 45224 -> 45234 (10 km empty)
      // - Leg 2: 45234 -> 45256 (22 km)
      // Total MUST be 24 + 22 = 46 km (NOT 45256 - 45200 = 56 km!)
      store.applySubmittedDailyWorkingReportLocal({
        'report_date': NoriI18n.todayIso,
        'vehicle_id': 'V01',
        'work_start_time': '08:00',
        'work_end_time': '11:45',
        'odo_start_km': 45200,
        'odo_end_km': 45256,
        'legs': [
          {
            'leg_seq': 1,
            'from_place': 'Myrcella Đào Tấn',
            'to_place': 'KCN Thăng Long',
            'start_time': '08:00',
            'end_time': '09:00',
            'odo_start_km': 45200,
            'odo_end_km': 45224,
          },
          {
            'leg_seq': 2,
            'from_place': 'KCN Thăng Long',
            'to_place': 'Sân bay Nội Bài T2',
            'start_time': '10:00',
            'end_time': '11:45',
            'odo_start_km': 45234,
            'odo_end_km': 45256,
          },
        ],
      });

      expect(store.totalGpsKmTodayForVehicle('V01'), 46.0);
      final todayRep = store.todayDailyWorkingReportForVehicle('V01');
      expect(todayRep, isNotNull);
      expect(todayRep!['distance_km'], 46);

      store.dispose();
    },
  );

  testWidgets(
    'SCR_DRV_005 omits route map, puts Daily Working Report card on top, and auto-fills 6 legs from scanned paper report photo',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() {
        tester.binding.setSurfaceSize(null);
        testMockPickedReportPhoto = null;
      });

      final store = DriverStore();
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();
      store.navigateTo('SCR_DRV_005');
      await tester.pumpAndSettle();

      // 1. Route map is completely omitted from Tab 2 (Chuyến & Km)
      expect(find.byType(DriverRouteMapWidget), findsNothing);

      // 2. Daily Working Report priority card is rendered above the compact Km/Limit summary card,
      // and redundant GPS banner / per-trip breakdown boxes are omitted
      final topReportCard =
          find.byKey(const ValueKey('crd_drv_top_daily_report_priority'));
      final kmCalcCard = find.byKey(const ValueKey('crd_km_calc'));
      expect(topReportCard, findsOneWidget);
      expect(kmCalcCard, findsOneWidget);
      expect(find.byKey(const ValueKey('lbl_gps_distance')), findsNothing);
      expect(find.byKey(const ValueKey('btn_sim_add_15km')), findsNothing);
      expect(find.byKey(const ValueKey('lbl_multi_leg_summary')), findsNothing);
      expect(
        tester.getTopLeft(topReportCard).dy,
        lessThan(tester.getTopLeft(kmCalcCard).dy),
      );

      // 2b. Redundant external photo buttons on Tab 2 are omitted (consolidated inside popup)
      expect(
        find.byKey(const ValueKey('btn_tab2_capture_paper_report')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('btn_tab2_pick_paper_report')),
        findsNothing,
      );

      // 3. Open Daily Working Report sheet -> open [📷🎤 Hỗ trợ] popup -> pick paper photo (IMG_20261228_110042.jpg)
      testMockPickedReportPhoto = (
        fileName: 'IMG_20261228_110042.jpg',
        contentType: 'image/jpeg',
        dataBase64: base64Encode(const <int>[0xFF, 0xD8, 0xFF, 0xD9]),
        nativeOcrText: '',
      );

      await tester.tap(
        find.byKey(const ValueKey('btn_open_daily_working_report')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('sheet_drv_daily_working_report')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('btn_drv_open_input_assist_popup')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('btn_drv_pick_paper_photo')),
      );
      await tester.pumpAndSettle();

      // Populates all 6 handwritten legs (19930 -> 19975 = 45 km)
      expect(
        find.byKey(const ValueKey('lbl_drv_ocr_scan_result')),
        findsOneWidget,
      );
      expect(find.textContaining('45 km'), findsWidgets);
      expect(find.text('96 TNV'), findsWidgets);
      expect(find.text('T6.TCT'), findsOneWidget);

      store.dispose();
    },
  );

  testWidgets(
    'DailyWorkingReportSheet renders enlarged input widths/heights (>=52px tall, full-width route boxes) and supports full-sentence & per-field Vietnamese voice input',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() {
        tester.binding.setSurfaceSize(null);
        testMockVoiceTranscript = null;
      });

      // 1. Validate Vietnamese spoken number / time / currency / liters normalizers
      expect(
        normalizeVoiceForSingleField(
          'bốn mươi lăm nghìn hai trăm sáu mươi hai',
          DailyReportVoiceFieldKind.odometerKm,
        ),
        '45262',
      );
      expect(
        normalizeVoiceForSingleField(
          '7 giờ rưỡi',
          DailyReportVoiceFieldKind.timeHm,
        ),
        '07:30',
      );
      expect(
        normalizeVoiceForSingleField(
          '8 giờ kém 15',
          DailyReportVoiceFieldKind.timeHm,
        ),
        '07:45',
      );
      expect(
        normalizeVoiceForSingleField(
          '5 giờ chiều',
          DailyReportVoiceFieldKind.timeHm,
        ),
        '17:00',
      );
      expect(
        normalizeVoiceForSingleField(
          'ba mươi lăm nghìn',
          DailyReportVoiceFieldKind.currencyVnd,
        ),
        '35000',
      );
      expect(
        normalizeVoiceForSingleField(
          '38 phẩy 5 lít',
          DailyReportVoiceFieldKind.litersDecimal,
        ),
        '38.5',
      );

      final store = DriverStore();
      await store.signInWithCredentials(
        identifier: '0912345678',
        password: 'Nori2026',
      );
      store.dismissPostLoginBiometricPrompt();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DailyWorkingReportSheet(
              store: store,
              vehicleId: 'V01',
              plateNo: '29LD-321.10',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 2. Default view focuses on manual entry (no bulky OCR/Voice banners on screen),
      // while header button opens the compact Input Assist Popup when clicked!
      expect(
        find.byKey(const ValueKey('crd_drv_paper_ocr_scanner')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('crd_drv_voice_assistant_banner')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('btn_drv_open_input_assist_popup')),
        findsOneWidget,
      );

      // Verify enlarged input dimensions immediately visible above the fold
      final fromSize = tester.getSize(
        find.byKey(const ValueKey('inp_drv_leg_from_0')),
      );
      final odoStartSize = tester.getSize(
        find.byKey(const ValueKey('inp_drv_leg_odo_start_0')),
      );
      expect(fromSize.height, greaterThanOrEqualTo(52));
      expect(fromSize.width, greaterThanOrEqualTo(340));
      expect(odoStartSize.height, greaterThanOrEqualTo(52));
      expect(odoStartSize.width, greaterThanOrEqualTo(160));

      // 3. Tapping the compact Assist button opens the popup with both OCR & Voice options,
      // and clicking 'Đọc cả chặng' inside the popup closes the popup & auto-fills the manual form!
      testMockVoiceTranscript =
          'Từ Myrcella Đào Tấn đến KCN Thăng Long, 7 giờ 30 đến 11 giờ 30, km đầu 45200 km cuối 45262, cầu phà 35 nghìn, đổ 38,5 lít xăng tại Petrolimex Trần Hưng Đạo';
      await tester.tap(
        find.byKey(const ValueKey('btn_drv_open_input_assist_popup')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dlg_drv_input_assist_popup')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('crd_drv_paper_ocr_scanner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('crd_drv_voice_assistant_banner')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('btn_drv_voice_smart_fill')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dlg_drv_input_assist_popup')),
        findsNothing,
      );

      final fromTf = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_leg_from_0')),
      );
      final toTf = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_leg_to_0')),
      );
      final startTf = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_leg_start_0')),
      );
      final endTf = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_leg_end_0')),
      );
      final odoStartTf = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_leg_odo_start_0')),
      );
      final odoEndTf = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_leg_odo_end_0')),
      );
      final parkingTf = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_leg_parking_0')),
      );
      final litersTf = tester.widget<TextField>(
        find.byKey(const ValueKey('inp_drv_fuel_liters')),
      );

      expect(fromTf.controller?.text, 'Myrcella Đào Tấn');
      expect(toTf.controller?.text, 'KCN Thăng Long');
      expect(startTf.controller?.text, '07:30');
      expect(endTf.controller?.text, '11:30');
      expect(odoStartTf.controller?.text, '45,200');
      expect(odoEndTf.controller?.text, '45,262');
      expect(parkingTf.controller?.text, '35,000');
      expect(litersTf.controller?.text, '38.5');
      expect(find.text('62 km'), findsOneWidget);

      // 4. Per-field inline microphone button updates that exact field via spoken Vietnamese words
      testMockVoiceTranscript = 'bốn mươi lăm nghìn hai trăm tám mươi';
      final odoEndMic = find.byKey(const ValueKey('btn_voice_leg_odo_end_0'));
      await tester.ensureVisible(odoEndMic);
      await tester.pumpAndSettle();
      await tester.tap(odoEndMic);
      await tester.pumpAndSettle();

      expect(odoEndTf.controller?.text, '45,280');
      expect(find.text('80 km'), findsOneWidget);

      store.dispose();
    },
  );

  test(
    'NoriThousandsNumberFormatter blocks letters, formats xxx,xxx,xxx, handles Backspace over comma & mid-string caret preservation',
    () {
      const intFmt = NoriThousandsNumberFormatter();
      const decFmt = NoriThousandsNumberFormatter(allowDecimal: true);

      // 1. Blocks letters & formats integer thousand separators
      final r1 = intFmt.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
          text: '34abc500xyz000',
          selection: TextSelection.collapsed(offset: 14),
        ),
      );
      expect(r1.text, '34,500,000');
      expect(r1.selection.baseOffset, 10);
      expect(NoriNumberFormat.parseInt(r1.text), 34500000);

      // 2. Mid-string insertion preserves caret right after inserted digit as comma shifts
      final rMid = intFmt.formatEditUpdate(
        const TextEditingValue(
          text: '34,500',
          selection: TextSelection.collapsed(offset: 2),
        ),
        const TextEditingValue(
          text: '3498,500',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      expect(rMid.text, '3,498,500');
      expect(rMid.selection.baseOffset, 5); // "3,498|,500"

      // 3. Backspace directly after a comma ("12,|345" -> deletes ',' -> deletes '2' -> "1|,345")
      final rBs = intFmt.formatEditUpdate(
        const TextEditingValue(
          text: '12,345',
          selection: TextSelection.collapsed(offset: 3),
        ),
        const TextEditingValue(
          text: '12345',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      expect(rBs.text, '1,345');
      expect(rBs.selection.baseOffset, 1);

      // 4. Vietnamese virtual keypad decimal ',' press converts cleanly to '.' ("38," -> "38.")
      final rDec = decFmt.formatEditUpdate(
        const TextEditingValue(
          text: '38',
          selection: TextSelection.collapsed(offset: 2),
        ),
        const TextEditingValue(
          text: '38,',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      expect(rDec.text, '38.');
      final rDec2 = decFmt.formatEditUpdate(
        rDec,
        const TextEditingValue(
          text: '38.5',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      expect(rDec2.text, '38.5');
      expect(NoriNumberFormat.parseDouble(rDec2.text), 38.5);
    },
  );

  test(
    'Driver App encrypts sensitive local KV tokens/phones (nkv:v1) and enforces once-per-day re-login while preserving biometric token',
    () async {
      // 1) Encrypted at-rest local KV for tokens, driver phone, and login day
      writeLocalKV('nori_drv_auth_token', 'jwt_drv_secret_789');
      writeLocalKV('nori_drv_refresh_token', 'rt_drv_secret_012');
      writeLocalKV('nori_drv_bio_ident', '0912345678');
      writeLocalKV('nori_drv_login_day', '2026-12-30');

      final rawJwt = readRawStoredLocalKV('nori_drv_auth_token') ?? '';
      final rawRt = readRawStoredLocalKV('nori_drv_refresh_token') ?? '';
      final rawPhone = readRawStoredLocalKV('nori_drv_bio_ident') ?? '';
      final rawDay = readRawStoredLocalKV('nori_drv_login_day') ?? '';

      expect(rawJwt.startsWith('nkv:v1:'), isTrue);
      expect(rawRt.startsWith('nkv:v1:'), isTrue);
      expect(rawPhone.startsWith('nkv:v1:'), isTrue);
      expect(rawDay.startsWith('nkv:v1:'), isTrue);
      expect(rawJwt.contains('jwt_drv_secret_789'), isFalse);
      expect(rawPhone.contains('0912345678'), isFalse);

      expect(readLocalKV('nori_drv_auth_token'), 'jwt_drv_secret_789');
      expect(readLocalKV('nori_drv_refresh_token'), 'rt_drv_secret_012');
      expect(readLocalKV('nori_drv_bio_ident'), '0912345678');
      expect(readLocalKV('nori_drv_login_day'), '2026-12-30');

      // 2) Intra-day requests stay authenticated, whereas cross-day rollover forces daily re-login
      var protectedCalls = 0;
      var logoutCalls = 0;
      final api = NoriDriverApiClient(
        baseUrl: 'http://nori-drv-daily-test.local/api/v1',
        httpTransportOverride: ({
          required method,
          required uri,
          required headers,
          body,
          required timeout,
        }) async {
          if (uri.path.endsWith('/auth/logout')) {
            logoutCalls += 1;
          } else {
            protectedCalls += 1;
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

      api.commitDeviceBiometricEnrollment(
        driverId: 'D01',
        identifier: '0912345678',
        displayName: 'Nguyễn Văn Hùng',
        token: 'bio_faceid_tok_drv',
      );
      api.authToken = 'jwt_drv_today_valid';
      api.refreshToken = 'rt_drv_today_valid';

      // Same Vietnam calendar day -> API request succeeds without logout
      final sameDayRes =
          await api.requestJson('/mobile/screen-sync?screen=drv_home');
      expect(sameDayRes.ok, isTrue);
      expect(protectedCalls, 1);
      expect(logoutCalls, 0);
      expect(store.currentScreenId, 'SCR_DRV_004');

      // Simulate crossing Vietnam midnight (previous login day was 2026-12-29)
      api.debugSetSessionLoginDay('2026-12-29');
      final nextDayRes =
          await api.requestJson('/mobile/screen-sync?screen=drv_home');
      expect(nextDayRes.statusCode, 401);
      expect(protectedCalls, 1);
      expect(logoutCalls, 1);
      expect(api.authToken, isNull);
      expect(api.refreshToken, isNull);
      expect(api.biometricToken, 'bio_faceid_tok_drv');
      expect(store.currentScreenId, 'SCR_DRV_001');
      expect(store.latestToast?.message, isNotEmpty);

      store.dispose();
    },
  );

  testWidgets(
    'SCR_DRV_001 renders 2 fixed test account cards (FIXED Dedicated & SHARED Corporate) and fills Nori@2026 cleanly',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = DriverStore();
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('box_drv_demo_accounts')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('btn_demo_drv_fixed')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn_demo_drv_shared')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('btn_demo_drv_fixed')));
      await tester.pumpAndSettle();
      final loginTf =
          tester.widget<TextField>(find.byKey(const ValueKey('inp_drv_login')));
      final pwTf =
          tester.widget<TextField>(find.byKey(const ValueKey('inp_drv_pw')));
      expect(loginTf.controller?.text, '0912345678');
      expect(pwTf.controller?.text, 'Nori@2026');

      await tester.tap(find.byKey(const ValueKey('btn_demo_drv_shared')));
      await tester.pumpAndSettle();
      expect(loginTf.controller?.text, '0913456789');
      expect(pwTf.controller?.text, 'Nori@2026');
      expect(tester.takeException(), isNull);
      store.dispose();
    },
  );

  testWidgets(
    'SCR_DRV_004 renders unified 4-step pipeline (Chưa đón -> Đang đi đón -> Khách trên xe -> Hoàn thành) and allows reverting to Chưa đón before onboarding',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = DriverStore();
      store.navigateTo('SCR_DRV_004');
      store.selectBooking('BK-105'); // Initially TripStep.waiting

      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      // 1. Clean 3-button bottom bar renders (1. Đang đi đón -> 2. Khách trên xe -> 3. Hoàn thành), with NO 4th Chưa đón button
      expect(
        find.byKey(const ValueKey('box_drv_vehicle_live_status')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('btn_step_waiting')), findsNothing);
      expect(find.byKey(const ValueKey('btn_step_pickup')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn_step_onboard')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn_step_done')), findsOneWidget);
      expect(
        find.textContaining('Trạng thái chuyến: Chưa đón'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('btn_drv_pause_to_waiting')),
        findsNothing,
      );

      // 2. Tap '1. Đang đi đón' -> switches to PICKUP ('Trạng thái chuyến: Đang đi đón') & reveals top '↩ Về Chưa đón' button
      final step1Btn = find.byKey(const ValueKey('btn_step_pickup'));
      await tester.ensureVisible(step1Btn);
      await tester.tap(step1Btn);
      await tester.pumpAndSettle();

      expect(store.activeBooking.tripStep, TripStep.pickup);
      expect(
        find.textContaining('Trạng thái chuyến: Đang đi đón'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('btn_drv_pause_to_waiting')),
        findsOneWidget,
      );

      // 3. Before passenger boards (`odoStartKm == 0`), tapping top '↩ Về Chưa đón' (`btn_drv_pause_to_waiting`) reverts to Chưa đón
      final revertBtn = find.byKey(const ValueKey('btn_drv_pause_to_waiting'));
      await tester.ensureVisible(revertBtn);
      await tester.tap(revertBtn);
      await tester.pumpAndSettle();

      expect(store.activeBooking.tripStep, TripStep.waiting);
      expect(
        find.textContaining('Trạng thái chuyến: Chưa đón'),
        findsOneWidget,
      );

      // 4. Advance to PICKUP -> ONBOARD (with ODO 46,100) -> reverting to Chưa đón is now blocked
      await tester.tap(step1Btn);
      await tester.pumpAndSettle();
      expect(
        store.advanceTripStep('BK-105', TripStep.onboard, odoKm: 46100),
        isTrue,
      );
      await tester.pumpAndSettle();

      expect(store.activeBooking.tripStep, TripStep.onboard);
      expect(
        find.textContaining('Trạng thái chuyến: Khách trên xe'),
        findsOneWidget,
      );
      expect(store.pausePickupToStandby('BK-105'), isFalse);
      expect(
        find.byKey(const ValueKey('btn_drv_pause_to_waiting')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      store.dispose();
    },
  );

  test(
    'Upgraded Vietnamese Voice NLP handles dot-thousand ODOs (45.200), vạn/chục/kém slang, and natural routes without leading Từ',
    () {
      // 1) Google/iOS STT dot-thousands + "giờ kém" + "giờ rưỡi" + "ba chục"
      final cmd1 = parseSpokenDailyReportCommand(
        'Từ 96 Tô Ngọc Vân đến 23 Phan Chu Trinh 8 giờ kém 15 đến 9 giờ rưỡi km đầu 45.200 km cuối 45.262 vé cầu ba chục',
      );
      expect(cmd1.fromPlace, '96 Tô Ngọc Vân');
      expect(cmd1.toPlace, '23 Phan Chu Trinh');
      expect(cmd1.startTime, '07:45');
      expect(cmd1.endTime, '09:30');
      expect(cmd1.odoStartKm, 45200);
      expect(cmd1.odoEndKm, 45262);
      expect(cmd1.parkingFeeVnd, 30000);

      // 2) Natural speech without "Từ" at start ("Đón khách ... trả ... từ cây số 19.930 đến 19.975")
      final cmd2 = parseSpokenDailyReportCommand(
        'Đón khách Đào Tấn trả sân bay Nội Bài 14h15 đến 5 giờ chiều từ cây số 19.930 đến 19.975 sân bay 15 nghìn vetc 65k',
      );
      expect(cmd2.fromPlace, 'Đào Tấn');
      expect(cmd2.toPlace, 'Sân bay Nội Bài');
      expect(cmd2.startTime, '14:15');
      expect(cmd2.endTime, '17:00');
      expect(cmd2.odoStartKm, 19930);
      expect(cmd2.odoEndKm, 19975);
      expect(cmd2.acvFeeVnd, 15000);
      expect(cmd2.vetcFeeVnd, 65000);

      // 3) Spoken "vạn rưỡi" ODO normalizer
      expect(
        normalizeVoiceForSingleField(
          'bốn vạn rưỡi',
          DailyReportVoiceFieldKind.odometerKm,
        ),
        '45000',
      );
    },
  );

  testWidgets(
    'Driver App Startup Welcome Splash verifies stored session token before routing directly to Home (SCR_DRV_004) or Login (SCR_DRV_001)',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() {
        tester.binding.setSurfaceSize(null);
        writeLocalKV('nori_drv_active_session', null);
        writeLocalKV('nori_drv_driver_id', null);
        writeLocalKV('nori_drv_auth_token', null);
      });

      // 1) Valid intra-day token -> renders Splash first, then lands directly on SCR_DRV_004 without flashing Login
      writeLocalKV('nori_drv_active_session', '1');
      writeLocalKV('nori_drv_driver_id', 'D01');
      writeLocalKV(
        'nori_drv_login_day',
        NoriDriverApiClient.currentVietnamDayIso(),
      );
      final validApi = NoriDriverApiClient(
        baseUrl: 'http://nori-drv-splash-test.local/api/v1',
        httpTransportOverride: ({
          required method,
          required uri,
          required headers,
          body,
          required timeout,
        }) async {
          if (uri.path.endsWith('/auth/me')) {
            return (
              statusCode: 200,
              body: jsonEncode({
                'ok': true,
                'data': {
                  'account': {
                    'id': 'U-DRV-01',
                    'role': 'R02',
                    'driver_id': 'D01',
                    'full_name': 'Nguyễn Văn Hùng',
                    'ui_lang': 'vi',
                  },
                },
              }),
            );
          }
          return (
            statusCode: 200,
            body: jsonEncode({'ok': true, 'data': {}}),
          );
        },
      )..authToken = 'jwt_valid_boot_drv';

      final bootStore = DriverStore(
        apiClient: validApi,
        enableStartupSplashForTest: true,
      );
      await tester.pumpWidget(NoriDriverApp(store: bootStore));
      expect(
        find.byKey(const ValueKey('scr_drv_startup_splash')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('inp_drv_login')), findsNothing);

      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('scr_drv_startup_splash')),
        findsNothing,
      );
      expect(bootStore.currentScreenId, 'SCR_DRV_004');
      bootStore.dispose();

      // 2) Expired / 401 token -> renders Splash first, then lands cleanly on SCR_DRV_001 Login
      writeLocalKV('nori_drv_active_session', '1');
      writeLocalKV('nori_drv_driver_id', 'D01');
      final expiredApi = NoriDriverApiClient(
        baseUrl: 'http://nori-drv-splash-test.local/api/v1',
        httpTransportOverride: ({
          required method,
          required uri,
          required headers,
          body,
          required timeout,
        }) async {
          return (
            statusCode: 401,
            body: jsonEncode({'ok': false, 'code': 'MSG-AUTH-E99'}),
          );
        },
      )..authToken = 'jwt_expired_boot_drv';

      final expStore = DriverStore(
        apiClient: expiredApi,
        enableStartupSplashForTest: true,
      );
      await tester.pumpWidget(NoriDriverApp(store: expStore));
      expect(
        find.byKey(const ValueKey('scr_drv_startup_splash')),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      expect(expStore.currentScreenId, 'SCR_DRV_001');
      expect(find.byKey(const ValueKey('inp_drv_login')), findsOneWidget);
      expStore.dispose();
    },
  );
}
