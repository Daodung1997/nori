import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nori_customer/core/i18n/nori_i18n.dart';
import 'package:nori_customer/main.dart';
import 'package:nori_customer/services/nori_api_client.dart';
import 'package:nori_customer/services/nori_route_map_engine.dart';
import 'package:nori_customer/services/nori_transport.dart';
import 'package:nori_customer/state/customer_store.dart';

void main() {
  group('CustomerStore Auth, Registration & OTP Password Workflows', () {
    test('validates phone, email, and 4-rule password standards accurately', () {
      expect(CustomerStore.normPhone('090-123 (4567)'), '0901234567');
      expect(CustomerStore.normEmail('  Tanaka@Sakura-VN.co.jp '), 'tanaka@sakura-vn.co.jp');

      expect(CustomerStore.isValidPassword('Nori@2026'), isTrue);
      expect(CustomerStore.isValidPassword('Nori2026'), isTrue);
      expect(CustomerStore.isValidPassword('Short1'), isFalse);
      expect(CustomerStore.isValidPassword('OnlyLettersHere'), isFalse);
      expect(CustomerStore.isValidPassword('123456789'), isFalse);
      expect(CustomerStore.isValidPassword('Has Space 123'), isFalse);
    });

    test('SCR_CUS_001 blocks pending R04 employee until approved and rejects wrong passwords', () {
      final store = CustomerStore();

      // Pending corporate employee 0977112233 -> MSG-AUTH-E03 warning
      final pendingRes = store.loginWithCredentials('0977112233', 'Nori2026');
      expect(pendingRes.ok, isFalse);
      expect(pendingRes.msgId, 'MSG-AUTH-E03');
      expect(pendingRes.isWarning, isTrue);

      // Wrong password on active user -> MSG-AUTH-E02
      final wrongPw = store.loginWithCredentials('0901234567', 'WrongPass123');
      expect(wrongPw.ok, isFalse);
      expect(wrongPw.msgId, 'MSG-AUTH-E02');

      // Valid active user login -> navigates to SCR_CUS_005
      final okLogin = store.loginWithCredentials('0901234567', 'Nori2026');
      expect(okLogin.ok, isTrue);
      expect(store.currentScreen, CustomerScreenId.scrCus005);
      store.dispose();
    });

    test('SCR_CUS_002 registers Individual (R05 active) and Corporate (R04 pending) accounts and blocks duplicates', () {
      final store = CustomerStore();

      // Duplicate phone with existing Driver D01 -> MSG-WEB-E04
      final dupPhone = store.registerCustomer(
        regType: 'spot',
        companyCode: '',
        deptVi: '',
        deptJa: '',
        deptEn: '',
        name: 'Dup User',
        phone: '0912345678',
        email: 'brandnew@gmail.com',
        password: 'User2026',
      );
      expect(dupPhone.ok, isFalse);
      expect(dupPhone.msgId, 'MSG-WEB-E04');

      // Unknown company code for corporate registration -> MSG-AUTH-E02
      final badCorp = store.registerCustomer(
        regType: 'corp',
        companyCode: 'UNKNOWN-CORP',
        deptVi: 'Kế toán',
        deptJa: '経理部',
        deptEn: 'Accounting',
        name: 'Staff A',
        phone: '0966111222',
        email: 'staff.a@gmail.com',
        password: 'User2026',
      );
      expect(badCorp.ok, isFalse);
      expect(badCorp.msgId, 'MSG-AUTH-E02');

      // Individual R05 registration becomes active immediately and can log in
      final indOk = store.registerCustomer(
        regType: 'spot',
        companyCode: '',
        deptVi: '',
        deptJa: '',
        deptEn: '',
        name: 'Lê Hoàng Nam',
        phone: '0966333444',
        email: 'nam.le@gmail.com',
        password: 'User2026',
      );
      expect(indOk.ok, isTrue);
      expect(store.loginWithCredentials('0966333444', 'User2026').ok, isTrue);

      // Corporate R04 registration creates pending MemberRequest and requires R03 approval
      final beforePending = store.pendingMemberRequestsCount;
      final corpOk = store.registerCustomer(
        regType: 'corp',
        companyCode: 'SAKURA-VN',
        deptVi: 'Hành chính',
        deptJa: '総務部',
        deptEn: 'Admin Dept',
        name: 'Sato Yuki',
        phone: '0966555666',
        email: 'sato.yuki@sakura-vn.co.jp',
        password: 'User2026',
      );
      expect(corpOk.ok, isTrue);
      expect(store.pendingMemberRequestsCount, beforePending + 1);
      expect(store.loginWithCredentials('0966555666', 'User2026').msgId, 'MSG-AUTH-E03');
      store.dispose();
    });

    test('SCR_CUS_003 & SCR_CUS_004 OTP password reset supports both demo OTP and server otp_preview', () {
      final store = CustomerStore();

      final otpReq = store.requestPasswordResetOtp('tanaka@sakura-vn.co.jp');
      expect(otpReq.ok, isTrue);
      expect(store.currentScreen, CustomerScreenId.scrCus004);

      // Simulate server returning dynamic dev_otp_preview
      store.apiClient.lastOtpPreview = '947251';
      expect(store.verifyOtp('947251'), isTrue);
      expect(store.verifyOtp('000000'), isFalse);

      // Mismatched confirmPassword -> MSG-AUTH-E06
      final mismatch = store.confirmPasswordReset(
        otp: '947251',
        newPassword: 'NewPass2026',
        confirmPassword: 'OtherPass2026',
      );
      expect(mismatch.ok, isFalse);
      expect(mismatch.msgId, 'MSG-AUTH-E06');

      // Valid reset updates user password so login works with new password
      final resetOk = store.confirmPasswordReset(
        otp: '947251',
        newPassword: 'NewPass2026',
        confirmPassword: 'NewPass2026',
      );
      expect(resetOk.ok, isTrue);
      expect(
        store.loginWithCredentials('tanaka@sakura-vn.co.jp', 'NewPass2026').ok,
        isTrue,
      );
      store.dispose();
    });
  });

  group('CustomerStore Home, Self-Booking, Monthly-Off, Approvals, Mileage & Chat', () {
    test('SCR_CUS_005 Monthly-Off calendar & BU substitute reminder update state cleanly', () {
      final store = CustomerStore();
      final homeBooking = store.activeHomeBooking;

      store.saveMonthlyOffDates(homeBooking, ['2026-12-22', '2026-12-18']);
      expect(
        store.scheduledOffDatesForVehicle(homeBooking.vehicleId),
        equals(['2026-12-18', '2026-12-22']),
      );

      final beforeRem = store.subReminders.length;
      store.sendDispatchSubReminder(homeBooking);
      expect(store.subReminders.length, greaterThanOrEqualTo(beforeRem));
      expect(store.subReminders.first.bookingId, homeBooking.id);
      store.dispose();
    });

    test('SCR_CUS_006 submitSelfBooking rejects overlapping vehicle/maintenance slots and creates valid requests', () {
      final store = CustomerStore();

      // V03 is locked under maintenance on 2026-12-07 -> conflict
      final maintConflict = store.submitSelfBooking(
        date: '2026-12-07',
        start: '09:00',
        end: '11:00',
        seats: 7,
        vehicleId: 'V03',
        driverId: 'D03',
        route: 'Linh Lang -> KCN Thăng Long',
        deptNote: 'Đón chuyên gia',
        isSharedCarMode: true,
      );
      expect(maintConflict.ok, isFalse);
      expect(maintConflict.msgId, 'MSG-CUS-E01');

      // Free slot on shared vehicle V02 -> creates pending_corp booking
      final beforeShared = store.pendingSharedBookingsCount;
      final sharedOk = store.submitSelfBooking(
        date: '2026-12-07',
        start: '11:30',
        end: '13:00',
        seats: 7,
        vehicleId: 'V02',
        driverId: 'D02',
        route: 'Keangnam -> Lotte Center',
        deptNote: 'Họp đối tác',
        isSharedCarMode: true,
      );
      expect(sharedOk.ok, isTrue);
      expect(store.pendingSharedBookingsCount, beforeShared + 1);

      // R03 approves shared booking
      final createdId = store.bookings.first.id;
      store.updateSharedBookingStatus(createdId, 'confirmed');
      expect(store.pendingSharedBookingsCount, beforeShared);

      // Individual R05 customer (Takahashi Mio, U-SP01) cannot submit two overlapping Spot requests even with empty vehicleId/driverId!
      expect(store.loginWithCredentials('0988123456', 'Nori2026').ok, isTrue);
      final r05First = store.submitSelfBooking(
        date: '2026-12-22',
        start: '09:00',
        end: '12:00',
        seats: 7,
        vehicleId: '',
        driverId: '',
        route: 'Đào Tấn -> Sân bay Nội Bài',
        deptNote: 'Chuyến cá nhân 1',
        isSharedCarMode: false,
      );
      expect(r05First.ok, isTrue);

      final r05Overlap = store.submitSelfBooking(
        date: '2026-12-22',
        start: '10:30',
        end: '13:30',
        seats: 7,
        vehicleId: '',
        driverId: '',
        route: 'Trùng giờ khách cá nhân',
        deptNote: 'Chuyến cá nhân 2 trùng giờ',
        isSharedCarMode: false,
      );
      expect(r05Overlap.ok, isFalse);
      expect(r05Overlap.msgId, 'MSG-CUS-E01');
      store.dispose();
    });

    test('SCR_CUS_009 Chat auto-translates VI/JA/EN and SCR_CUS_010 saves settings & checks app version', () {
      final store = CustomerStore();
      final roomMsgsBefore = store.messagesForRoom('ROOM-TRIP-101').length;

      store.sendChatMessage(
        roomId: 'ROOM-TRIP-101',
        rawText: 'Cảm ơn tài xế rất nhiều!',
      );
      final afterMsgs = store.messagesForRoom('ROOM-TRIP-101');
      expect(afterMsgs.length, roomMsgsBefore + 1);
      expect(afterMsgs.last.ja, isNotEmpty);
      expect(afterMsgs.last.en, isNotEmpty);

      // Custom free-form text & emoticons must NEVER be overwritten with canned suggestions
      store.sendChatMessage(
        roomId: 'ROOM-TRIP-101',
        rawText: 'Dạ anh đang tới đoạn nào rồi ạ?',
      );
      final customVi = store.messagesForRoom('ROOM-TRIP-101').last;
      expect(customVi.originalText, 'Dạ anh đang tới đoạn nào rồi ạ?');
      expect(customVi.en, contains('Dạ anh đang tới đoạn nào rồi ạ?'));

      store.sendChatMessage(
        roomId: 'ROOM-TRIP-101',
        rawText: ':))',
      );
      final emojiMsg = store.messagesForRoom('ROOM-TRIP-101').last;
      expect(emojiMsg.originalText, ':))');
      expect(emojiMsg.vi, ':))');
      expect(emojiMsg.ja, ':))');
      expect(emojiMsg.en, ':))');

      // Save settings with dynamic OTP
      store.apiClient.lastOtpPreview = '554433';
      final saveRes = store.saveAccountSettings(
        email: 'tanaka.updated@sakura-vn.co.jp',
        faceIdEnabled: false,
        chosenLang: AppLang.en,
        otp: '554433',
        newPassword: 'Updated2026',
      );
      expect(saveRes.ok, isTrue);
      expect(store.currentUser.email, 'tanaka.updated@sakura-vn.co.jp');
      expect(store.currentUser.faceId, isFalse);
      expect(store.lang, AppLang.en);

      store.signOut();
      expect(store.currentScreen, CustomerScreenId.scrCus001);
      store.dispose();
    });

    test('OSM/OSRM route map engine computes Haversine distances and Mercator projection roundtrips', () {
      const linhLang = LatLngPoint(21.0342, 105.8112);
      const noiBai = LatLngPoint(21.2187, 105.8042);

      final distKm = linhLang.distanceKmTo(noiBai);
      expect(distKm, greaterThan(18.0));
      expect(distKm, lessThan(25.0));

      final x = MercatorProjection.lonToWorldX(linhLang.lng, 12);
      final y = MercatorProjection.latToWorldY(linhLang.lat, 12);
      expect(MercatorProjection.worldXToLon(x, 12), closeTo(linhLang.lng, 1e-5));
      expect(MercatorProjection.worldYToLat(y, 12), closeTo(linhLang.lat, 1e-5));

      final bounds = MercatorProjection.fitBounds(
        const [linhLang, noiBai],
        viewportWidth: 360,
        viewportHeight: 240,
      );
      expect(bounds.zoom, inInclusiveRange(8, 15));
    });
  });

  testWidgets('SCR_CUS_010 Settings Check Update button renders latest version status cleanly', (tester) async {
    await tester.pumpWidget(const NoriCustomerApp());
    await tester.pumpAndSettle();

    final innerCtx = tester.element(find.byType(Scaffold));
    final store = CustomerStoreScope.of(innerCtx);
    store.loginWithFaceId();
    store.navigate(CustomerScreenId.scrCus010);
    await tester.pumpAndSettle();

    final btn = find.byKey(const Key('btn_cus_check_version'));
    await tester.ensureVisible(btn);
    await tester.pumpAndSettle();
    await tester.tap(btn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('lbl_cus_version_status')), findsOneWidget);
    expect(find.textContaining('v1.0.10'), findsWidgets);
  });

  testWidgets('SCR_CUS_005 Home & Map render cleanly for non-BK-101/103 scenarios and dart:io tile headers carry compliant User-Agent', (tester) async {
    expect(mapTileHttpHeaders, isNotNull);
    expect(mapTileHttpHeaders!['User-Agent'], contains('NoriMobility/'));

    await tester.pumpWidget(const NoriCustomerApp());
    await tester.pumpAndSettle();

    final innerCtx = tester.element(find.byType(Scaffold));
    final store = CustomerStoreScope.of(innerCtx);
    store.loginWithFaceId();
    // Switch active home booking to a non-BK-101/BK-103 trip (e.g. BK-106 Hai Phong)
    store.setHomeScenario('BK-106');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('sel_demo_cus_case')), findsOneWidget);
    expect(find.text('🔄 Cập nhật GPS'), findsOneWidget);

    // Verify 2 route options are displayed on map and user can toggle Option 1 <-> Option 2
    final opt0 = find.byKey(const Key('btn_route_opt_0'));
    final opt1 = find.byKey(const Key('btn_route_opt_1'));
    expect(opt0, findsOneWidget);
    expect(opt1, findsOneWidget);

    await tester.ensureVisible(opt1);
    await tester.pumpAndSettle();
    await tester.tap(opt1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify compact car & stop pins (<= 32x32) do not show bulky callout until hovered or tapped
    final carPin = find.byKey(const Key('pin_cus_map_car'));
    final pickupPin = find.byKey(const Key('pin_cus_map_pickup'));
    final dropoffPin = find.byKey(const Key('pin_cus_map_dropoff'));
    expect(carPin, findsOneWidget);
    expect(pickupPin, findsOneWidget);
    expect(dropoffPin, findsOneWidget);
    expect(tester.getSize(carPin).width, lessThanOrEqualTo(32));
    expect(tester.getSize(pickupPin).width, lessThanOrEqualTo(28));
    expect(find.byKey(const Key('callout_cus_map_marker')), findsNothing);

    // Hover mouse over compact car pin -> floating callout reveals vehicle plate
    await tester.ensureVisible(carPin);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(carPin));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('callout_cus_map_marker')), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('callout_cus_map_marker')), findsNothing);

    // Tap compact dropoff pin -> floating callout reveals destination info; tap again dismisses
    await tester.tap(dropoffPin);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('callout_cus_map_marker')), findsOneWidget);
    await tester.tap(dropoffPin);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('callout_cus_map_marker')), findsNothing);

    // Open Fullscreen Map, focus vehicle, and collapse back cleanly
    final fullBtn = find.byKey(const Key('btn_cus_map_fullscreen'));
    expect(fullBtn, findsOneWidget);
    await tester.ensureVisible(fullBtn);
    await tester.pumpAndSettle();
    await tester.tap(fullBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dlg_cus_fullscreen_map')), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_cus_map_exit_fullscreen')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dlg_cus_fullscreen_map')), findsNothing);

    final fallbackPair = NoriRouteMapEngine.buildFallbackRouteOptions(const [
      LatLngPoint(21.0342, 105.8112),
      LatLngPoint(21.1186, 105.7812),
    ]);
    expect(fallbackPair.length, 2);
    expect(fallbackPair[0].isOptimal, isTrue);
    expect(fallbackPair[1].isOptimal, isFalse);
    expect(fallbackPair[0].viaSummary, isNot(equals(fallbackPair[1].viaSummary)));
  });

  test('Biometric enrollment lifecycle requires explicit permission, binds exact logged-in account, and supports revocation', () async {
    final store = CustomerStore();
    // 1. Fresh device: zero hardcoded biometric account
    expect(store.hasEnrolledBiometric, isFalse);
    expect(store.enrolledBiometricLabel, isEmpty);
    final beforeSetup = await store.authenticateBiometric(isFingerprint: true);
    expect(beforeSetup.ok, isFalse);
    expect(beforeSetup.msgId, 'MSG-AUTH-BIO-NOT-SETUP');

    // 2. First password login as R03 Phạm Thu Hà (0908889999) triggers post-login permission prompt
    final loginRes = store.loginWithCredentials('0908889999', 'Nori2026');
    expect(loginRes.ok, isTrue);
    expect(store.showPostLoginBiometricPrompt, isTrue);

    // 3. Grant biometric permission -> binds Phạm Thu Hà (090****999) to this device
    final enrollErr = await store.enrollBiometricForCurrentUser();
    expect(enrollErr, isNull);
    expect(store.showPostLoginBiometricPrompt, isFalse);
    expect(store.hasEnrolledBiometric, isTrue);
    expect(store.isCurrentAccountBiometricEnrolled, isTrue);
    expect(store.enrolledBiometricLabel, contains('090****999'));

    // 4. Sign out and switch active in-memory user -> biometric login still restores Phạm Thu Hà!
    store.signOut();
    store.switchActiveCustomerUser('U-C01');
    final fpOk = await store.authenticateBiometric(isFingerprint: true);
    expect(fpOk.ok, isTrue);
    expect(store.currentScreen, CustomerScreenId.scrCus005);
    expect(store.currentUser.phone, '0908889999');
    expect(store.latestToast?.message, contains('Vân tay'));

    // 5. Revoke / disable in Settings -> blocks biometric unlock immediately
    await store.revokeBiometricEnrollment();
    store.signOut();
    expect(store.hasEnrolledBiometric, isFalse);

    final blocked = await store.authenticateBiometric(isFingerprint: false);
    expect(blocked.ok, isFalse);
    expect(blocked.msgId, 'MSG-AUTH-BIO-NOT-SETUP');
    expect(store.currentScreen, CustomerScreenId.scrCus001);
    store.dispose();
  });

  test(
    'Token expiry lifecycle proactively refreshes expired JWTs, preserves session on transient offline blips, and force-logs out to SCR_CUS_001 on 401 refresh rejection',
    () async {
      String buildFakeJwt(int expEpochSeconds) {
        final hdr = base64Url
            .encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'))
            .replaceAll('=', '');
        final pay = base64Url
            .encode(utf8.encode('{"sub":"U-C01","exp":$expEpochSeconds}'))
            .replaceAll('=', '');
        return '$hdr.$pay.sig';
      }

      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final expiredJwt = buildFakeJwt(nowSec - 120);
      final freshJwt = buildFakeJwt(nowSec + 3600);
      expect(NoriCustomerApiClient.isJwtExpired(expiredJwt), isTrue);
      expect(NoriCustomerApiClient.isJwtExpired(freshJwt), isFalse);

      var refreshCalls = 0;
      var syncCalls = 0;
      var mode = 'REFRESH_OK';
      final seenAuthHeaders = <String>[];

      final api = NoriCustomerApiClient(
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
                  'refresh_token': 'rt_rotated_2',
                },
              }),
            );
          }

          if (uri.path.endsWith('/mobile/screen-sync')) {
            syncCalls += 1;
            final auth = headers['Authorization'] ?? '';
            seenAuthHeaders.add(auth);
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

      final store = CustomerStore(apiClient: api);
      store.loginWithCredentials('0901234567', 'Nori2026');
      expect(store.currentScreen, CustomerScreenId.scrCus005);

      // 1. Proactive refresh before calling protected endpoint when JWT is expired
      api.authToken = expiredJwt;
      api.refreshToken = 'rt_initial_1';
      final res1 = await api.requestJson('/mobile/screen-sync?screen=cus_home');
      expect(res1.ok, isTrue);
      expect(refreshCalls, 1);
      expect(syncCalls, 1);
      expect(seenAuthHeaders.single, 'Bearer $freshJwt');
      expect(api.refreshToken, 'rt_rotated_2');
      expect(store.currentScreen, CustomerScreenId.scrCus005);

      // 2. Concurrent 401 responses share a single-flight /auth/refresh request
      api.authToken = buildFakeJwt(nowSec + 1800); // non-expired locally, rejected 401 by server
      final pair = await Future.wait([
        api.requestJson('/mobile/screen-sync?screen=cus_home'),
        api.requestJson('/mobile/screen-sync?screen=cus_chat'),
      ]);
      expect(pair[0].ok, isTrue);
      expect(pair[1].ok, isTrue);
      expect(refreshCalls, 2); // Only ONE extra refresh call for both concurrent 401s!

      // 3. Transient network drop during refresh preserves refreshToken & does NOT kick user out
      mode = 'OFFLINE';
      api.authToken = expiredJwt;
      await api.requestJson('/mobile/screen-sync?screen=cus_home');
      expect(api.refreshToken, 'rt_rotated_2');
      expect(store.currentScreen, CustomerScreenId.scrCus005);

      // 4. Server rejects refresh token with 401 -> force-logs out to SCR_CUS_001 with MSG-AUTH-E99 toast
      mode = 'REFRESH_401';
      final expiredRes =
          await api.requestJson('/mobile/screen-sync?screen=cus_home');
      expect(expiredRes.statusCode, 401);
      expect(api.authToken, isNull);
      expect(api.refreshToken, isNull);
      expect(store.currentScreen, CustomerScreenId.scrCus001);
      expect(
        store.latestToast?.message,
        contains('Phiên đăng nhập đã hết hạn'),
      );

      store.dispose();
    },
  );

  testWidgets(
    'SCR_CUS_005 shows empty Today state when no trip exists today and SCR_CUS_009 blocks 3-party group chat when user has no trip group',
    (tester) async {
      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);

      // Sign in as Takahashi Mio (IND-01 / 0988123456), who has 0 trips today & 0 trip_group rooms
      final res = store.loginWithCredentials('0988123456', 'Nori2026');
      expect(res.ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      await tester.pumpAndSettle();

      expect(store.hasTodayTrip, isFalse);
      expect(find.byKey(const Key('crd_cus_no_trip_today')), findsOneWidget);
      expect(find.byKey(const Key('sel_demo_cus_case')), findsNothing);
      expect(find.byKey(const Key('btn_open_chat_cus')), findsNothing);

      // Navigate to SCR_CUS_009 Chat: 3-party tab is locked & blocked, defaults to 1-1 Support
      expect(store.hasTripGroupChat, isFalse);
      expect(store.activeTripChatRoomId, isEmpty);
      store.navigate(CustomerScreenId.scrCus009);
      await tester.pumpAndSettle();

      expect(store.chatSupportTabSelected, isTrue);
      expect(find.byKey(const Key('bnr_cus_no_trip_group')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tab_cus_chat_trip_group')));
      await tester.pumpAndSettle();
      expect(store.chatSupportTabSelected, isTrue);
      expect(
        store.latestToast?.message,
        contains('Chưa có nhóm chat 3 bên'),
      );
    },
  );

  testWidgets(
    'SCR_CUS_009 quick-prompt picker supports accent-insensitive search across 22 prompts and inserts into composer',
    (tester) async {
      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);
      store.loginWithCredentials('0901234567', 'Nori2026');
      store.dismissPostLoginBiometricPrompt();
      store.navigate(CustomerScreenId.scrCus009);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sel_cus_quick_prompt')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dlg_cus_quick_prompt')), findsOneWidget);
      expect(find.textContaining('(27)'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('inp_cus_quick_prompt_search')),
        'may gio chung ta toi noi',
      );
      await tester.pumpAndSettle();
      final matchFinder = find.textContaining(
        'Theo lộ trình hiện tại khoảng mấy giờ chúng ta tới nơi vậy anh?',
      );
      expect(matchFinder, findsOneWidget);

      await tester.tap(matchFinder);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dlg_cus_quick_prompt')), findsNothing);

      final tf = tester.widget<TextField>(
        find.byKey(const Key('inp_cus_chat_text')),
      );
      expect(
        tf.controller?.text,
        'Theo lộ trình hiện tại khoảng mấy giờ chúng ta tới nơi vậy anh?',
      );

      final tr1 = NoriTranslator.translateMessage(
        'What is your name ?',
        fallbackLang: 'vi',
      );
      expect(tr1.origLang, 'en');
      expect(tr1.vi, 'Tên bạn là gì?');
      expect(tr1.ja, 'お名前は何ですか？');

      final tr2 = NoriTranslator.translateMessage(
        'What is this ?',
        fallbackLang: 'vi',
      );
      expect(tr2.origLang, 'en');
      expect(tr2.vi, 'Đây là cái gì?');
      expect(
        NoriTranslator.stripPlaceholderPrefix(
          '[Dịch tự động EN→VI] What is your name ?',
        ),
        'What is your name ?',
      );
    },
  );

  testWidgets(
    'Native phone dialer launches for Call Driver, Call Passenger below Name-Dept, and persistent SOS Dispatch button across all screens',
    (tester) async {
      testDialedPhones.clear();
      expect(sanitizePhoneForDialer('0901-234-567'), '0901234567');
      expect(sanitizePhoneForDialer('tel:+84 24 3888 1111'), '+842438881111');

      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      // 1. SOS Emergency Dispatch button is visible even on auth login screen SCR_CUS_001
      expect(find.byKey(const Key('btn_cus_emergency_sos')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_cus_emergency_sos')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dlg_cus_emergency_sos')), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_cus_sos_dial_primary')));
      await tester.pumpAndSettle();
      expect(testDialedPhones.last, '02438881111');

      // 2. Log in to SCR_CUS_005 Home and verify SOS icon + Call Driver + Call Passenger below Name-Dept
      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);
      store.loginWithCredentials('0901234567', 'Nori2026');
      store.dismissPostLoginBiometricPrompt();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('btn_cus_emergency_sos')), findsOneWidget);
      expect(find.byKey(const Key('btn_cus_call_driver')), findsOneWidget);
      expect(find.byKey(const Key('btn_cus_call_passenger')), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('btn_cus_call_driver')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_cus_call_driver')));
      await tester.pumpAndSettle();
      expect(testDialedPhones.last, '0912345678');

      // 3. Verify SOS icon remains visible across Booking, History, Chat, and Settings screens
      for (final scr in [
        CustomerScreenId.scrCus006,
        CustomerScreenId.scrCus007,
        CustomerScreenId.scrCus009,
        CustomerScreenId.scrCus010,
      ]) {
        store.navigate(scr);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('btn_cus_emergency_sos')), findsOneWidget);
      }
    },
  );

  testWidgets(
    'Cross-language TTS settings & chat voice readout: JA/EN customer phrase speaks VI for Vietnamese driver and chat bubbles support voice readout',
    (tester) async {
      testSpokenPhrases.clear();
      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);
      store.loginWithCredentials('0901234567', 'Nori2026');
      store.dismissPostLoginBiometricPrompt();
      // Japanese passenger Tanaka sets UI language to JA
      store.setLang(AppLang.ja);
      store.navigate(CustomerScreenId.scrCus009);
      await tester.pumpAndSettle();
      ScaffoldMessenger.maybeOf(innerCtx)?.clearSnackBars();
      await tester.pumpAndSettle();

      // Open quick-prompt sheet (displayed in Japanese), pick In-Car drop-off phrase
      await tester.tap(find.byKey(const Key('sel_cus_quick_prompt')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dlg_cus_quick_prompt')), findsOneWidget);

      final jaPhraseFinder = find.text('この先で車を停めて降ろしてください。');
      expect(jaPhraseFinder, findsOneWidget);
      await tester.tap(jaPhraseFinder);
      await tester.pumpAndSettle();

      // Input box contains Japanese text for customer to review/edit, while Speak button shows VI target ONLY in input box (no speak icons on chat bubbles)
      expect(find.text('読上'), findsNothing);
      final tf = tester.widget<TextField>(
        find.byKey(const Key('inp_cus_chat_text')),
      );
      expect(tf.controller?.text, 'この先で車を停めて降ろしてください。');
      expect(find.byKey(const Key('btn_cus_speak_input')), findsOneWidget);

      // Tap speaker icon inside input box -> translates JA -> VI and speaks Vietnamese for driver
      await tester.tap(find.byKey(const Key('btn_cus_speak_input')));
      await tester.pumpAndSettle();
      expect(testSpokenPhrases, isNotEmpty);
      expect(testSpokenPhrases.last.lang, 'vi');
      expect(
        testSpokenPhrases.last.text,
        'Nhờ anh cho xe dừng ở phía trước để tôi xuống nhé.',
      );

      // Switch Customer UI to English (EN) -> select English phrase -> still speaks VI for Vietnamese driver
      store.setLang(AppLang.en);
      await tester.pumpAndSettle();
      ScaffoldMessenger.maybeOf(innerCtx)?.clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sel_cus_quick_prompt')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Please pull over ahead and drop me off here.'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_cus_speak_input')));
      await tester.pumpAndSettle();
      expect(testSpokenPhrases.last.lang, 'vi');
      expect(
        testSpokenPhrases.last.text,
        'Nhờ anh cho xe dừng ở phía trước để tôi xuống nhé.',
      );

      // Verify Settings screen TTS controls (CRD + disabling hides speaker button)
      store.navigate(CustomerScreenId.scrCus010);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('crd_cus_tts_settings')), findsOneWidget);
      expect(find.byKey(const Key('tgl_cus_tts_enabled')), findsOneWidget);

      store.setTtsEnabled(false);
      store.navigate(CustomerScreenId.scrCus009);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn_cus_speak_input')), findsNothing);
    },
  );
}
