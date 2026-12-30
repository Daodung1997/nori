import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nori_customer/core/i18n/nori_i18n.dart';
import 'package:nori_customer/core/utils/nori_number_formatter.dart';
import 'package:nori_customer/main.dart';
import 'package:nori_customer/models/models.dart';
import 'package:nori_customer/repositories/customer_repository.dart';
import 'package:nori_customer/services/nori_api_client.dart';
import 'package:nori_customer/services/nori_route_map_engine.dart';
import 'package:nori_customer/services/nori_transport.dart';
import 'package:nori_customer/state/customer_store.dart';
import 'package:nori_customer/widgets/driver_id_avatar.dart';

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
    expect(find.textContaining('v1.0.12'), findsWidgets);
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

  test(
    'NoriRouteMapEngine 3-Option Map Mode switching updates tile proxy URLs, badges, and traffic jam classification',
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
      expect(NoriRouteMapEngine.mapModeNotifier.value.isCommercialMode, isFalse);

      final prevRev = NoriRouteMapEngine.mapModeNotifier.value.revision;
      NoriRouteMapEngine.applyMapModeJson({
        'engine_mode': 'HYBRID_VIETMAP_GOOGLE_PEAK',
        'use_vietmap_tiles': true,
        'use_vietmap_places': true,
        'traffic_aware_active': true,
        'demo_peak_traffic_simulation': true,
        'mode_badge_vi': '🚦 Cao điểm · Google Traffic',
        'attribution': '© Vietmap · Google Maps Traffic',
      });
      expect(
        NoriRouteMapEngine.mapModeNotifier.value.revision,
        greaterThan(prevRev),
      );
      expect(NoriRouteMapEngine.mapModeNotifier.value.isCommercialMode, isTrue);
      expect(
        NoriRouteMapEngine.buildStreetTileUrl(12, 3251, 1803),
        contains('/map-engine/tiles/12/3251/1803.png'),
      );

      const jamGeom = DrivingRouteGeometry(
        points: [LatLngPoint(21.03, 105.81), LatLngPoint(21.11, 105.78)],
        distanceKm: 14.2,
        durationMinutes: 36,
        fromOsrm: true,
        congestionDelayMinutes: 14,
        trafficLevel: 'TRAFFIC_JAM',
      );
      expect(jamGeom.isTrafficJam, isTrue);
      expect(jamGeom.isSlowTraffic, isFalse);

      const slowGeom = DrivingRouteGeometry(
        points: [LatLngPoint(21.03, 105.81), LatLngPoint(21.11, 105.78)],
        distanceKm: 14.2,
        durationMinutes: 27,
        fromOsrm: true,
        congestionDelayMinutes: 7,
        trafficLevel: 'SLOW',
      );
      expect(slowGeom.isTrafficJam, isFalse);
      expect(slowGeom.isSlowTraffic, isTrue);

      // Reset to Option 1 defaults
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
    'Strict per-individual trip & mileage isolation across same-company SAKURA-VN accounts (Tanaka U-C01, Hoàng Nam U-C02, Lê Thu Trang U-C05, and R03 Manager Phạm Thu Hà U-AP01)',
    (WidgetTester tester) async {
      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);

      // 1. Tanaka Kenji (U-C01, R04): never sees Lê Thu Trang or Nguyễn Hoàng Nam on Today, Chat, Approvals, or Personal History
      expect(store.loginWithCredentials('0901234567', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      await tester.pumpAndSettle();
      expect(
        store.todayAllTrips.any((b) => b.passenger.contains('Lê Thu Trang')),
        isFalse,
      );
      expect(
        store.todayAllTrips.any((b) => b.passenger.contains('Hoàng Nam')),
        isFalse,
      );
      store.navigate(CustomerScreenId.scrCus008);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('crd_corp_trip_approval_BK-104')),
        findsNothing,
      );

      // 2. Nguyễn Hoàng Nam (U-C02, R04): only sees his own BK-102 (34 km) and 0 dedicated C01 Camry logs
      store.signOut();
      await tester.pumpAndSettle();
      expect(store.loginWithCredentials('0905556677', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      await tester.pumpAndSettle();
      expect(store.todayAllTrips.map((b) => b.id).toList(), ['BK-102']);
      expect(store.personalMileageLogsForMonth('2026-12'), isEmpty);

      store.navigate(CustomerScreenId.scrCus007);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lbl_cus_hist_total_km')), findsOneWidget);
      expect(find.text('34 km'), findsWidgets);
      expect(
        find.byKey(const Key('crd_personal_hist_trip_BK-102')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('crd_personal_hist_trip_BK-101')),
        findsNothing,
      );

      // 3. Lê Thu Trang (U-C05, R04): independent account sees only her own BK-104 request (0 completed km)
      store.signOut();
      await tester.pumpAndSettle();
      expect(store.loginWithCredentials('0905112233', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      await tester.pumpAndSettle();
      expect(
        store.todayAllTrips.any((b) => b.passenger.contains('Tanaka')),
        isFalse,
      );
      expect(store.mySubmittedBookingRequests.map((b) => b.id), ['BK-104']);

      store.navigate(CustomerScreenId.scrCus007);
      await tester.pumpAndSettle();
      expect(find.text('0 km'), findsOneWidget);

      // 4. Phạm Thu Hà (U-AP01, R03 Corporate Manager):
      //    - Today tab has 0 personal trips (colleague trips do NOT appear on Manager's Today tab!)
      //    - Approve tab (`SCR_CUS_008`) shows Lê Thu Trang's BK-104 for approval!
      store.signOut();
      await tester.pumpAndSettle();
      expect(store.loginWithCredentials('0908889999', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      await tester.pumpAndSettle();
      expect(store.hasTodayTrip, isFalse);

      store.navigate(CustomerScreenId.scrCus008);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('crd_corp_trip_approval_BK-104')),
        findsOneWidget,
      );

      // Manager SCR_CUS_007 defaults to Personal (0 km) and can toggle to Company Contract view
      store.navigate(CustomerScreenId.scrCus007);
      await tester.pumpAndSettle();
      expect(find.text('0 km'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_hist_scope_corp')));
      await tester.pumpAndSettle();
      expect(find.text('0 km'), findsNothing);
    },
  );

  testWidgets(
    'Customer App: Tab 1 prioritizes active trip & hides completed trips from upcoming; Tab 2 defaults to Day view, renders own bookings in Blue (not Red busy), resets form after save, and evaluates Overtime',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final baseSnap = MockCustomerRepository().loadInitialData();
      final customBookings = <Booking>[
        const Booking(
          id: 'BK-DONE-01',
          bookingNo: 'CT-261207-01',
          date: '2026-12-07',
          endDate: '2026-12-07',
          start: '08:00',
          end: '09:00',
          cusId: 'C01',
          userId: 'U-C01',
          passenger: 'Tanaka Kenji',
          vehicleId: 'V01',
          driverId: 'D01',
          routeVi: 'Myrcella Đào Tấn → KCN Thăng Long',
          routeJa: 'ダオタン → タンロン工業団地',
          routeEn: 'Dao Tan → Thang Long IP',
          status: 'confirmed',
          tripStep: 'done',
          kmToday: 24,
          odoStartKm: 45200,
          odoEndKm: 45224,
          actualPickupTime: '08:02',
          actualDropoffTime: '08:54',
        ),
        const Booking(
          id: 'BK-DONE-02',
          bookingNo: 'CT-261207-11',
          date: '2026-12-07',
          endDate: '2026-12-07',
          start: '10:00',
          end: '11:15',
          cusId: 'C01',
          userId: 'U-C01',
          passenger: 'Tanaka Kenji',
          vehicleId: 'V01',
          driverId: 'D01',
          routeVi: 'KCN Thăng Long → Sân bay Nội Bài T2',
          routeJa: 'タンロン → ノイバイ空港',
          routeEn: 'Thang Long IP → Noi Bai T2',
          status: 'confirmed',
          tripStep: 'done',
          kmToday: 22,
          odoStartKm: 45224,
          odoEndKm: 45246,
          actualPickupTime: '09:45',
          actualDropoffTime: '11:45',
        ),
        const Booking(
          id: 'BK-CUR-03',
          bookingNo: 'CT-261207-12',
          date: '2026-12-07',
          endDate: '2026-12-07',
          start: '14:00',
          end: '15:15',
          cusId: 'C01',
          userId: 'U-C01',
          passenger: 'Tanaka Kenji',
          vehicleId: 'V01',
          driverId: 'D01',
          routeVi: 'Sân bay Nội Bài T2 → Lotte Center Đào Tấn',
          routeJa: 'ノイバイ空港 → ロッテセンター',
          routeEn: 'Noi Bai T2 → Lotte Center',
          status: 'confirmed',
          tripStep: 'pickup',
          kmToday: 28,
        ),
        const Booking(
          id: 'BK-NEXT-04',
          bookingNo: 'CT-261207-13',
          date: '2026-12-07',
          endDate: '2026-12-07',
          start: '16:00',
          end: '18:00',
          cusId: 'C01',
          userId: 'U-C01',
          passenger: 'Tanaka Kenji',
          vehicleId: 'V01',
          driverId: 'D01',
          routeVi: 'Lotte Center → KCN Thăng Long (Họp đối tác)',
          routeJa: 'ロッテセンター → タンロン工業団地',
          routeEn: 'Lotte Center → Thang Long IP',
          status: 'confirmed',
          tripStep: 'waiting',
          kmToday: 0,
        ),
        // External busy booking of another passenger on the SAME driver D01
        const Booking(
          id: 'BK-EXT-99',
          bookingNo: 'BK-261207-99',
          date: '2026-12-07',
          endDate: '2026-12-07',
          start: '19:30',
          end: '20:30',
          cusId: 'C02',
          userId: 'U-C02',
          passenger: 'Nguyễn Hoàng Nam',
          vehicleId: 'V01',
          driverId: 'D01',
          routeVi: 'Kim Mã → Sân bay Nội Bài',
          status: 'confirmed',
          tripStep: 'waiting',
        ),
      ];

      final customRepo = _FixedSnapshotRepo(
        CustomerDataSnapshot(
          today: baseSnap.today,
          vehicles: baseSnap.vehicles,
          drivers: baseSnap.drivers,
          companyProfiles: baseSnap.companyProfiles,
          users: baseSnap.users,
          contracts: baseSnap.contracts,
          bookings: customBookings,
          monthlyOffPool: const <MonthlyOffItem>[],
          memberRequests: baseSnap.memberRequests,
          mileageLogs: const <MileageLog>[],
          chatRooms: baseSnap.chatRooms,
          chatMessages: baseSnap.chatMessages,
          subReminders: const <SubReminder>[],
        ),
      );

      // 1. Verify Recorded ODO & Actual Pickup/Drop-off timestamps on BK-DONE-02 (no per-trip OT calculation)
      final recTrip = customBookings[1];
      expect(recTrip.effectiveKm, 22);
      expect(recTrip.actualPickupTime, '09:45');
      expect(recTrip.actualDropoffTime, '11:45');

      await tester.pumpWidget(NoriCustomerApp(repository: customRepo));
      await tester.pumpAndSettle();
      final store = CustomerStoreScope.of(tester.element(find.byType(Scaffold)));
      expect(store.loginWithCredentials('0901234567', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      await tester.pumpAndSettle();

      // 2. Tab 1 Hôm nay:
      //    - Auto-opens active current trip BK-CUR-03 (14:00-15:15, pickup), NOT old completed 08:00 trip!
      //    - "Các chuyến tiếp theo trong ngày" ONLY lists BK-NEXT-04 (16:00-18:00), excluding BK-DONE-01 & BK-DONE-02!
      expect(store.activeHomeBooking.id, 'BK-CUR-03');
      expect(
        store.todayUpcomingOtherTrips.any((b) => b.id == 'BK-DONE-01'),
        isFalse,
      );
      expect(
        store.todayUpcomingOtherTrips.any((b) => b.id == 'BK-DONE-02'),
        isFalse,
      );
      expect(
        store.todayUpcomingOtherTrips.any((b) => b.id == 'BK-NEXT-04'),
        isTrue,
      );

      // 3. Tab 2 Lịch trình (SCR_CUS_006):
      //    - Defaults directly to Day hourly timeline (`cal_day_hourly_timeline`) on current day!
      //    - Tanaka's own bookings (CT-261207-01, CT-261207-11, CT-261207-12, CT-261207-13) render as personal Blue cards, NOT red busy slots!
      //    - External passenger's trip (BK-261207-99) DOES render as an external busy slot!
      store.navigate(CustomerScreenId.scrCus006);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('cal_day_hourly_timeline')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('cal_week_agenda_view')), findsNothing);

      final personalDayItems = store.personalTimelineItemsForDate('2026-12-07');
      bool hasBkNo(String bno) => personalDayItems.any(
            (s) =>
                s.linkedBookingNo == bno ||
                store.resolveCalendarScheduleStatus(s).linkedBooking?.bookingNo ==
                    bno,
          );
      expect(hasBkNo('CT-261207-01'), isTrue);
      expect(hasBkNo('CT-261207-11'), isTrue);
      expect(hasBkNo('CT-261207-12'), isTrue);
      expect(hasBkNo('BK-261207-99'), isFalse);

      final extBusy = store.externalDriverBusySlotsForDate('2026-12-07');
      expect(extBusy.any((s) => s.bookingNo == 'CT-261207-01'), isFalse);
      expect(extBusy.any((s) => s.bookingNo == 'CT-261207-11'), isFalse);
      expect(extBusy.any((s) => s.bookingNo == 'CT-261207-12'), isFalse);
      expect(extBusy.any((s) => s.bookingNo == 'BK-261207-99'), isTrue);

      // 4. Open '+ Lên lịch đi mới' popup sheet -> create a new schedule in free window -> sheet closes & reopening resets ALL fields cleanly!
      await tester.tap(find.byKey(const Key('btn_cal_quick_add_top')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('sheet_cus_schedule_composer')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('inp_cal_title')),
        'Ăn trưa khách VIP',
      );
      await tester.enterText(
        find.byKey(const Key('inp_pickup_drop')),
        'KCN Thăng Long -> Khách sạn Daewoo',
      );
      await tester.enterText(
        find.byKey(const Key('inp_cal_note')),
        'Đón cổng chính',
      );
      final freeChip = find.textContaining('11:30–13:15');
      await tester.ensureVisible(freeChip);
      await tester.tap(freeChip);
      await tester.pumpAndSettle();

      final submitBtn = find.byKey(const Key('btn_submit_booking'));
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      // Sheet closes automatically on save; reopening '+ Lên lịch đi mới' has ALL form text fields reset to empty!
      expect(
        find.byKey(const Key('sheet_cus_schedule_composer')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('btn_cal_quick_add_top')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byKey(const Key('inp_cal_title'))).controller?.text,
        isEmpty,
      );
      expect(
        tester.widget<TextField>(find.byKey(const Key('inp_pickup_drop'))).controller?.text,
        isEmpty,
      );
      expect(
        tester.widget<TextField>(find.byKey(const Key('inp_cus_maps_url'))).controller?.text,
        isEmpty,
      );
      expect(
        tester.widget<TextField>(find.byKey(const Key('inp_cal_note'))).controller?.text,
        isEmpty,
      );
      await tester.tap(find.byKey(const Key('btn_close_schedule_composer')));
      await tester.pumpAndSettle();

      // 5. History screen (SCR_CUS_007) displays Recorded Actual times & ODO without per-trip Overtime badges!
      store.navigate(CustomerScreenId.scrCus007);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lbl_cus_hist_total_ot')), findsNothing);
      expect(
        find.byKey(const Key('badge_cus_trip_ot_BK-DONE-02')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('box_cus_trip_time_ot_BK-DONE-02')),
        findsOneWidget,
      );
      expect(
        find.textContaining('09:45 → 11:45 · ODO 45224→45246 (22 km)'),
        findsOneWidget,
      );

      // 6. Chat screen (SCR_CUS_009):
      //    4+ trips of Tanaka (U-C01) all with Driver D01 collapse into ONLY 1 3-party group (no dropdown clutter!)
      store.navigate(CustomerScreenId.scrCus009);
      await tester.pumpAndSettle();
      expect(store.customerThreePartyGroups.length, 1);
      expect(store.customerThreePartyGroups.single.driverId, 'D01');
      expect(
        find.byKey(const Key('bar_cus_single_3p_group')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('sel_cus_chat_trip')), findsNothing);
    },
  );

  testWidgets(
    'SCR_CUS_009 consolidates multiple trips across 2 drivers into ONLY 2 3-party options for the logged-in account (ignoring other company colleagues)',
    (WidgetTester tester) async {
      final baseSnap = MockCustomerRepository().loadInitialData();
      final multiDriverBookings = <Booking>[
        for (var i = 0; i < 3; i++)
          Booking(
            id: 'BK-D01-$i',
            bookingNo: 'CT-261207-0$i',
            date: '2026-12-07',
            endDate: '2026-12-07',
            start: '0${8 + i}:00',
            end: '0${9 + i}:00',
            cusId: 'C01',
            userId: 'U-C01',
            passenger: 'Tanaka Kenji',
            vehicleId: 'V01',
            driverId: 'D01',
            status: 'confirmed',
          ),
        for (var j = 0; j < 2; j++)
          Booking(
            id: 'BK-D02-$j',
            bookingNo: 'BK-261207-2$j',
            date: '2026-12-07',
            endDate: '2026-12-07',
            start: '${14 + j * 2}:00',
            end: '${15 + j * 2}:00',
            cusId: 'C02',
            userId: 'U-C01',
            passenger: 'Tanaka Kenji',
            vehicleId: 'V02',
            driverId: 'D02',
            status: 'confirmed',
          ),
        // Colleague in same company CP-01 (Lê Thu Trang / U-C02) with Driver D03 -> MUST NOT appear in Tanaka's chat!
        const Booking(
          id: 'BK-COLLEAGUE-D03',
          bookingNo: 'BK-261207-99',
          date: '2026-12-07',
          endDate: '2026-12-07',
          start: '10:00',
          end: '12:00',
          cusId: 'C02',
          userId: 'U-C02',
          passenger: 'Lê Thu Trang',
          vehicleId: 'V03',
          driverId: 'D03',
          status: 'confirmed',
        ),
      ];

      final repo = _FixedSnapshotRepo(
        CustomerDataSnapshot(
          today: baseSnap.today,
          vehicles: baseSnap.vehicles,
          drivers: baseSnap.drivers,
          companyProfiles: baseSnap.companyProfiles,
          users: baseSnap.users,
          contracts: baseSnap.contracts,
          bookings: multiDriverBookings,
          monthlyOffPool: const <MonthlyOffItem>[],
          memberRequests: baseSnap.memberRequests,
          mileageLogs: const <MileageLog>[],
          chatRooms: baseSnap.chatRooms,
          chatMessages: baseSnap.chatMessages,
          subReminders: const <SubReminder>[],
        ),
      );

      await tester.pumpWidget(NoriCustomerApp(repository: repo));
      await tester.pumpAndSettle();
      final store = CustomerStoreScope.of(tester.element(find.byType(Scaffold)));
      expect(store.loginWithCredentials('0901234567', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      store.navigate(CustomerScreenId.scrCus009);
      await tester.pumpAndSettle();

      // 5 trips of Tanaka across 2 drivers (D01, D02) -> ONLY 2 options! D03 of colleague U-C02 is excluded!
      final groups = store.customerThreePartyGroups;
      expect(groups.length, 2);
      expect(groups.map((g) => g.driverId).toSet(), equals({'D01', 'D02'}));
      expect(find.byKey(const Key('sel_cus_chat_trip')), findsOneWidget);
    },
  );

  testWidgets(
    'Customer App deduplicates overlapping Admin dispatch & Customer calendar schedules and sums recorded ODO deltas for today mileage',
    (WidgetTester tester) async {
      final baseRepo = MockCustomerRepository();
      final baseSnap = baseRepo.loadInitialData();

      // Simulate Tanaka Kenji (U-C01) on 2026-12-07 with:
      // - Trip 1 DONE: 07:45-09:00 (Admin shifted pickup by 15m from 08:00), ODO 45200 -> 45224 (24 km)
      // - Trip 2 DONE: 10:00-11:15, ODO 45234 -> 45256 (22 km, with 10 km deadhead gap between Trip 1 & Trip 2)
      // - Trip 3 PICKUP (not started yet): 14:00-15:15, estimated kmToday = 28.0 (odoStart=0, odoEnd=0)
      final bookings = <Booking>[
        const Booking(
          id: 'BK-DEDUP-T1',
          bookingNo: 'CT-261207-01',
          date: '2026-12-07',
          endDate: '2026-12-07',
          start: '07:45',
          end: '09:00',
          cusId: 'C01',
          userId: 'U-C01',
          passenger: 'Tanaka Kenji',
          vehicleId: 'V01',
          driverId: 'D01',
          routeVi: 'Myrcella Đào Tấn, Ba Đình → Cổng A KCN Thăng Long',
          status: 'confirmed',
          tripStep: 'done',
          kmToday: 24.0,
          odoStartKm: 45200,
          odoEndKm: 45224,
        ),
        const Booking(
          id: 'BK-DEDUP-T2',
          bookingNo: 'CT-261207-11',
          date: '2026-12-07',
          endDate: '2026-12-07',
          start: '10:00',
          end: '11:15',
          cusId: 'C01',
          userId: 'U-C01',
          passenger: 'Tanaka Kenji',
          vehicleId: 'V01',
          driverId: 'D01',
          routeVi: 'KCN Thăng Long → Sân bay Nội Bài T2',
          status: 'confirmed',
          tripStep: 'done',
          kmToday: 22.0,
          odoStartKm: 45234,
          odoEndKm: 45256,
        ),
        const Booking(
          id: 'BK-DEDUP-T3',
          bookingNo: 'CT-261207-12',
          date: '2026-12-07',
          endDate: '2026-12-07',
          start: '14:00',
          end: '15:15',
          cusId: 'C01',
          userId: 'U-C01',
          passenger: 'Tanaka Kenji',
          vehicleId: 'V01',
          driverId: 'D01',
          routeVi: 'Sân bay Nội Bài T2 → Lotte Center Đào Tấn',
          status: 'confirmed',
          tripStep: 'picking',
          kmToday: 28.0,
        ),
      ];

      final repo = _FixedSnapshotRepo(
        CustomerDataSnapshot(
          today: '2026-12-07',
          vehicles: baseSnap.vehicles,
          drivers: baseSnap.drivers,
          companyProfiles: baseSnap.companyProfiles,
          users: baseSnap.users,
          contracts: baseSnap.contracts,
          bookings: bookings,
          monthlyOffPool: const <MonthlyOffItem>[],
          memberRequests: baseSnap.memberRequests,
          mileageLogs: const <MileageLog>[],
          chatRooms: baseSnap.chatRooms,
          chatMessages: baseSnap.chatMessages,
          subReminders: const <SubReminder>[],
        ),
      );

      await tester.pumpWidget(NoriCustomerApp(repository: repo));
      await tester.pumpAndSettle();
      final store = CustomerStoreScope.of(tester.element(find.byType(Scaffold)));
      expect(store.loginWithCredentials('0901234567', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      await tester.pumpAndSettle();

      // 1) Attempting to self-create an overlapping schedule over an existing schedule OR dispatched trip is strictly blocked
      final overlapCalErr = store.previewCalendarConflict(
        dates: const ['2026-12-07'],
        startTime: '08:00',
        endTime: '09:30',
      );
      expect(overlapCalErr, isNotNull);

      final overlapDispErr = store.previewCalendarConflict(
        dates: const ['2026-12-07'],
        startTime: '14:30',
        endTime: '15:00',
      );
      expect(overlapDispErr, isNotNull);
      expect(overlapDispErr, contains('CT-261207-12'));

      // 2) Even if an unlinked CalendarScheduleItem exists at 08:00-09:15 (slightly different start & route from 07:45-09:00),
      //    resolveCalendarScheduleStatus, todayAllTrips, and personalTimelineItemsForDate deduplicate 1-to-1!
      final unlinkedCal = CalendarScheduleItem(
        id: 'CAL-UNLINKED-MORNING',
        ownerAccountId: 'U-C01',
        scheduleDate: '2026-12-07',
        startTime: '08:00',
        endTime: '09:15',
        title: 'Đi nhà máy Thăng Long',
        routeText: 'Đào Tấn -> Thăng Long',
        passengerName: 'Tanaka Kenji',
        assignedDriverId: 'D01',
        assignedVehicleId: 'V01',
      );
      final resolved = store.resolveCalendarScheduleStatus(unlinkedCal);
      expect(resolved.linkedBooking?.id, 'BK-DEDUP-T1');
      expect(resolved.code, 'COMPLETED');

      // 3) Today vehicle total km sums ONLY recorded pickup->dropoff ODO deltas (24 + 22 = 46 km),
      //    ignoring the 10 km deadhead gap and ignoring Trip 3's unstarted 28 km estimate!
      expect(store.todayVehicleTotalKmForBooking(store.activeHomeBooking), 46);
    },
  );

  test(
    'Customer App encrypts sensitive local KV tokens/phones (nkv:v1) and enforces once-per-day re-login while preserving Face ID token',
    () async {
      // 1) Encrypted at-rest local KV for tokens, phone identifier, and login day
      writeLocalKV('nori_cus_auth_token', 'jwt_cus_secret_123');
      writeLocalKV('nori_cus_refresh_token', 'rt_cus_secret_456');
      writeLocalKV('nori_cus_bio_ident', '0901234567');
      writeLocalKV('nori_cus_login_day', '2026-12-30');

      final rawJwt = readRawStoredLocalKV('nori_cus_auth_token') ?? '';
      final rawRt = readRawStoredLocalKV('nori_cus_refresh_token') ?? '';
      final rawPhone = readRawStoredLocalKV('nori_cus_bio_ident') ?? '';
      final rawDay = readRawStoredLocalKV('nori_cus_login_day') ?? '';

      expect(rawJwt.startsWith('nkv:v1:'), isTrue);
      expect(rawRt.startsWith('nkv:v1:'), isTrue);
      expect(rawPhone.startsWith('nkv:v1:'), isTrue);
      expect(rawDay.startsWith('nkv:v1:'), isTrue);
      expect(rawJwt.contains('jwt_cus_secret_123'), isFalse);
      expect(rawPhone.contains('0901234567'), isFalse);

      expect(readLocalKV('nori_cus_auth_token'), 'jwt_cus_secret_123');
      expect(readLocalKV('nori_cus_refresh_token'), 'rt_cus_secret_456');
      expect(readLocalKV('nori_cus_bio_ident'), '0901234567');
      expect(readLocalKV('nori_cus_login_day'), '2026-12-30');

      // 2) Intra-day requests stay authenticated, whereas cross-day rollover forces daily re-login
      var protectedCalls = 0;
      var logoutCalls = 0;
      final api = NoriCustomerApiClient(
        baseUrl: 'http://nori-daily-test.local/api/v1',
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
      final store = CustomerStore(apiClient: api);
      expect(store.loginWithCredentials('0901234567', 'Nori2026').ok, isTrue);
      expect(store.currentScreen, CustomerScreenId.scrCus005);

      api.commitDeviceBiometricEnrollment(
        accountId: 'U-C01',
        identifier: '0901234567',
        displayName: 'Tanaka Kenji',
        token: 'bio_faceid_tok_cus',
      );
      api.authToken = 'jwt_today_valid';
      api.refreshToken = 'rt_today_valid';

      // Same Vietnam calendar day -> API request succeeds without logout
      final sameDayRes =
          await api.requestJson('/mobile/screen-sync?screen=cus_home');
      expect(sameDayRes.ok, isTrue);
      expect(protectedCalls, 1);
      expect(logoutCalls, 0);
      expect(store.currentScreen, CustomerScreenId.scrCus005);

      // Simulate crossing Vietnam midnight (previous login day was 2026-12-29)
      api.debugSetSessionLoginDay('2026-12-29');
      final nextDayRes =
          await api.requestJson('/mobile/screen-sync?screen=cus_home');
      expect(nextDayRes.statusCode, 401);
      expect(protectedCalls, 1); // Protected endpoint blocked locally before sending stale request
      expect(logoutCalls, 1); // Best-effort /auth/logout sent to revoke yesterday's refresh token
      expect(api.authToken, isNull);
      expect(api.refreshToken, isNull);
      // Enrolled biometric token is preserved for 1-tap Face ID re-authentication today!
      expect(api.biometricToken, 'bio_faceid_tok_cus');
      expect(store.currentScreen, CustomerScreenId.scrCus001);
      expect(store.latestToast?.message, isNotEmpty);

      store.dispose();
    },
  );

  test(
    'Customer App NoriThousandsNumberFormatter blocks letters and formats xxx,xxx,xxx cleanly',
    () {
      const fmt = NoriThousandsNumberFormatter();
      final res = fmt.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
          text: '2abc500xyz000',
          selection: TextSelection.collapsed(offset: 13),
        ),
      );
      expect(res.text, '2,500,000');
      expect(NoriNumberFormat.parseInt(res.text), 2500000);
    },
  );

  testWidgets(
    'SCR_CUS_001 renders exactly 2 fixed test account cards (R03 Manager & R04 Dedicated Contract) and signs in with Nori@2026',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('box_cus_demo_accounts')), findsOneWidget);
      expect(find.byKey(const Key('btn_demo_cus_r03')), findsOneWidget);
      expect(find.byKey(const Key('btn_demo_cus_r04')), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_demo_cus_r03')));
      await tester.pumpAndSettle();
      final identTf = tester.widget<TextField>(find.byKey(const Key('inp_phone')));
      final pwTf = tester.widget<TextField>(find.byKey(const Key('inp_app_pw')));
      expect(identTf.controller?.text, '0908889999');
      expect(pwTf.controller?.text, 'Nori@2026');

      await tester.tap(find.byKey(const Key('btn_demo_cus_r04')));
      await tester.pumpAndSettle();
      expect(identTf.controller?.text, '0901234567');
      expect(pwTf.controller?.text, 'Nori@2026');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Customer App renders Driver 3x4 ID photo on Today (SCR_CUS_005) & Calendar (SCR_CUS_006) and opens ID Card zoom modal cleanly',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const samplePngDataUrl =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7Z0ioAAAAASUVORK5CYII=';

      expect(DriverIdAvatar.decodeDataUrlBytes(samplePngDataUrl), isNotNull);
      expect(
        DriverIdAvatar.decodeDataUrlBytes('data:image/svg+xml;base64,PHN2Zz4='),
        isNull,
      );
      expect(
        DriverIdAvatar.resolveAvatarHttpUrl(
          '/api/v1/drivers/avatars/DRVAV-550e8400.jpg',
        ),
        endsWith('/api/v1/drivers/avatars/DRVAV-550e8400.jpg'),
      );
      expect(
        DriverIdAvatar.resolveAvatarHttpUrl(
          'http://localhost:8088/api/v1/drivers/avatars/DRVAV-550e8400.jpg',
        ),
        endsWith('/api/v1/drivers/avatars/DRVAV-550e8400.jpg'),
      );

      final baseSnap = MockCustomerRepository().loadInitialData();
      final driversWithPhoto = baseSnap.drivers.map((d) {
        if (d.id == 'D01') {
          final map = d.toJson()..['avatarUrl'] = samplePngDataUrl;
          return Driver.fromJson(map);
        }
        return d;
      }).toList();

      final customSnap = CustomerDataSnapshot(
        today: baseSnap.today,
        vehicles: baseSnap.vehicles,
        drivers: driversWithPhoto,
        companyProfiles: baseSnap.companyProfiles,
        users: baseSnap.users,
        contracts: baseSnap.contracts,
        bookings: baseSnap.bookings,
        monthlyOffPool: baseSnap.monthlyOffPool,
        memberRequests: baseSnap.memberRequests,
        mileageLogs: baseSnap.mileageLogs,
        chatRooms: baseSnap.chatRooms,
        chatMessages: baseSnap.chatMessages,
        subReminders: baseSnap.subReminders,
      );

      final repo = _FixedSnapshotRepo(customSnap);
      await tester.pumpWidget(NoriCustomerApp(repository: repo));
      await tester.pumpAndSettle();
      final store =
          CustomerStoreScope.of(tester.element(find.byType(Scaffold)));
      expect(store.loginWithCredentials('0901234567', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      await tester.pumpAndSettle();
      expect(store.driverById('D01')?.avatarUrl, samplePngDataUrl);

      // Tab 1 (Today): Driver 3x4 ID avatar renders and opens zoom recognition dialog
      final todayAvatar = find.byKey(const Key('img_cus_today_driver_avatar'));
      expect(todayAvatar, findsOneWidget);
      await tester.tap(todayAvatar);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dlg_cus_driver_id_card')), findsOneWidget);
      expect(find.byKey(const Key('img_dlg_driver_id_photo')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('btn_close_driver_id_card')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dlg_cus_driver_id_card')), findsNothing);

      // Tab 2 (Calendar): Assigned driver strip also displays the 3x4 ID photo
      store.navigate(CustomerScreenId.scrCus006);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('img_cus_cal_driver_avatar')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SCR_CUS_008 Phạm Thu Hà (R03) approvals remove approved/rejected trip & member items immediately and Startup Splash routes directly without Login->Home flash',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 920));
      addTearDown(() {
        tester.binding.setSurfaceSize(null);
        writeLocalKV('nori_cus_active_session', null);
        writeLocalKV('nori_cus_account_id', null);
        writeLocalKV('nori_cus_auth_token', null);
      });

      // Part 1: R03 Manager Phạm Thu Hà (0908889999) approves trip BK-104 & member MR-01 and rejects MR-02
      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();
      final store =
          CustomerStoreScope.of(tester.element(find.byType(Scaffold)));
      expect(store.loginWithCredentials('0908889999', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      store.navigate(CustomerScreenId.scrCus008);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('crd_corp_trip_approval_BK-104')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('btn_approve_member_MR-01')), findsOneWidget);
      expect(find.byKey(const Key('btn_reject_member_MR-02')), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_approve_corp_trip_BK-104')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('crd_corp_trip_approval_BK-104')),
        findsNothing,
      );

      final approveMemBtn = find.byKey(const Key('btn_approve_member_MR-01'));
      await tester.ensureVisible(approveMemBtn);
      await tester.tap(approveMemBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn_approve_member_MR-01')), findsNothing);
      expect(find.textContaining('Đỗ Minh Khôi'), findsNothing);

      final rejectMemBtn = find.byKey(const Key('btn_reject_member_MR-02'));
      await tester.ensureVisible(rejectMemBtn);
      await tester.tap(rejectMemBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn_reject_member_MR-02')), findsNothing);
      expect(find.textContaining('Suzuki Rina'), findsNothing);

      // Part 2: Startup Welcome Splash holds screen while checking token and goes directly to Home (SCR_CUS_005)
      writeLocalKV('nori_cus_active_session', '1');
      writeLocalKV('nori_cus_account_id', 'U-AP01');
      writeLocalKV(
        'nori_cus_login_day',
        NoriCustomerApiClient.currentVietnamDayIso(),
      );
      final validApi = NoriCustomerApiClient(
        baseUrl: 'http://nori-splash-test.local/api/v1',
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
                    'id': 'U-AP01',
                    'role': 'R03',
                    'full_name': 'Phạm Thu Hà',
                    'phone': '0908889999',
                    'email': 'ha.pham@sakura-vn.co.jp',
                    'customer_profile_id': 'CP-01',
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
      )..authToken = 'jwt_valid_boot_cus';

      final bootStore = CustomerStore(
        apiClient: validApi,
        enableStartupSplashForTest: true,
      );
      await tester.pumpWidget(NoriCustomerApp(store: bootStore));
      // Immediately on frame 0: Splash screen is visible, Login screen is NOT mounted!
      expect(
        find.byKey(const ValueKey('scr_cus_startup_splash')),
        findsOneWidget,
      );
      expect(bootStore.isCheckingInitialSession, isTrue);

      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      // Transitions directly from Splash -> Home (SCR_CUS_005)
      expect(
        find.byKey(const ValueKey('scr_cus_startup_splash')),
        findsNothing,
      );
      expect(bootStore.currentScreen, CustomerScreenId.scrCus005);
      bootStore.dispose();
    },
  );
}

class _FixedSnapshotRepo extends CustomerRepository {
  _FixedSnapshotRepo(this._snap);
  final CustomerDataSnapshot _snap;

  @override
  CustomerDataSnapshot loadInitialData() => _snap;

  @override
  CustomerDataSnapshot resetDemoData() => _snap;
}
