import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nori_customer/core/i18n/nori_i18n.dart';
import 'package:nori_customer/main.dart';
import 'package:nori_customer/models/app_notification_item.dart';
import 'package:nori_customer/state/customer_store.dart';
import 'package:nori_customer/widgets/nori_app_header.dart';
import 'package:nori_customer/widgets/nori_proto_bar.dart';

void main() {
  testWidgets(
    'NORI Customer App smoke test: SCR_CUS_001 renders without top header, language switching VI/JA/EN works, and all 10 screens mount cleanly',
    (WidgetTester tester) async {
      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      // 1. Verify SCR_CUS_001 Login renders in Vietnamese default with NO top header bar
      // and compact Face ID + Fingerprint buttons below the Sign In button
      expect(find.text('SCR_CUS_001 ▾'), findsNothing);
      expect(find.text('NORI · App Khách hàng'), findsOneWidget);
      expect(find.byKey(const Key('btn_face_id')), findsOneWidget);
      expect(find.byKey(const Key('btn_fingerprint')), findsOneWidget);
      expect(find.text('Face ID'), findsOneWidget);
      expect(find.text('Vân tay'), findsOneWidget);

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);

      // 2. Switch language to Japanese (JA) via in-card dropdown / store
      await tester.tap(find.byKey(const Key('sel_cus_auth_lang')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('日本語').last);
      await tester.pumpAndSettle();
      expect(find.text('NORI · 顧客アプリ'), findsOneWidget);
      expect(find.text('指紋認証'), findsOneWidget);

      // 3. Switch language to English (EN)
      await tester.tap(find.byKey(const Key('sel_cus_auth_lang')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English').last);
      await tester.pumpAndSettle();
      expect(find.text('NORI · Customer App'), findsOneWidget);
      expect(find.text('Touch ID'), findsOneWidget);

      // Switch back to Vietnamese (VI)
      await tester.tap(find.byKey(const Key('sel_cus_auth_lang')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tiếng Việt').last);
      await tester.pumpAndSettle();
      expect(find.text('NORI · App Khách hàng'), findsOneWidget);

      // 4. Fresh device has NO hardcoded biometric account; tapping Face ID shows setup guide
      expect(find.byKey(const Key('lbl_bio_unenrolled_hint')), findsOneWidget);
      expect(find.textContaining('0901234567'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('btn_face_id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_face_id')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dlg_cus_bio_setup_guide')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_bio_guide_close')));
      await tester.pumpAndSettle();

      // First-time password login -> navigates to Home & prompts for biometric permission
      await tester.enterText(find.byKey(const Key('inp_phone')), '0901234567');
      await tester.enterText(find.byKey(const Key('inp_app_pw')), 'Nori2026');
      await tester.ensureVisible(find.byKey(const Key('btn_login_phone')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_login_phone')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dlg_cus_bio_permission')), findsOneWidget);

      // Authorize & enable biometrics on this device
      await tester.tap(find.byKey(const Key('btn_bio_prompt_enable')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dlg_cus_bio_permission')), findsNothing);
      expect(store.hasEnrolledBiometric, isTrue);

      // Sign out -> Login screen now displays masked linked account -> 1-tap Face ID unlocks Home
      store.signOut();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lbl_bio_enrolled_account')), findsOneWidget);
      expect(find.textContaining('090****567'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('btn_face_id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_face_id')));
      await tester.pumpAndSettle();
      expect(find.byType(NoriProtoBar), findsNothing);
      expect(find.byType(NoriAppHeader), findsOneWidget);
      expect(find.textContaining('Nguyễn Văn Hùng'), findsOneWidget);
      expect(find.text('🔄 Cập nhật GPS'), findsOneWidget);

      // 5. Verify all 10 screens render without errors across VI / JA / EN (zero prototype bar anywhere)
      for (final lang in AppLang.values) {
        store.setLang(lang, silent: true);
        for (final scr in CustomerScreenId.values) {
          store.navigate(scr);
          await tester.pumpAndSettle();
          expect(find.byType(NoriProtoBar), findsNothing);
          if (scr.isAuth) {
            expect(find.byType(NoriAppHeader), findsNothing);
          } else {
            expect(find.byType(NoriAppHeader), findsOneWidget);
          }
          expect(find.byType(NoriLangPillDropdown), findsOneWidget);
        }
      }

      // 6. Verify Smart 3-Way Auto-Translation in SCR_CUS_009 Chat
      store.setLang(AppLang.ja, silent: true);
      store.navigate(CustomerScreenId.scrCus009);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('inp_cus_chat_text')),
        'Tôi đang xuống sảnh ngay bây giờ.',
      );
      await tester.tap(find.byKey(const Key('btn_cus_send_chat')));
      await tester.pumpAndSettle();

      expect(find.text('今からロビーへ降ります。'), findsWidgets);
    },
  );

  testWidgets(
    'NORI Customer business flows: overlap conflict check, Monthly Off calendar, and R03 approvals',
    (WidgetTester tester) async {
      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);

      // Overlap check on V02 (booked 08:30-11:00 and 14:00-16:30 on 2026-12-07)
      final conflictHit = store.findConflict(
        date: '2026-12-07',
        vehicleId: 'V02',
        driverId: 'D02',
        start: '09:00',
        end: '10:30',
      );
      expect(conflictHit, isNotNull);

      final freeSlot = store.findConflict(
        date: '2026-12-07',
        vehicleId: 'V02',
        driverId: 'D02',
        start: '11:15',
        end: '13:15',
      );
      expect(freeSlot, isNull);

      // R03 Corporate Manager approves pending member request MR-01 (Đỗ Minh Khôi)
      final initialBadge = store.pendingApprovalsBadgeCount;
      expect(initialBadge, equals(3)); // MR-01, MR-02 + BK-104
      store.updateMemberRequestStatus('MR-01', 'approved');
      expect(store.pendingApprovalsBadgeCount, equals(2));

      // Newly approved corporate member can now sign in
      final loginOutcome =
          store.loginWithCredentials('0977112233', 'Nori2026');
      expect(loginOutcome.ok, isTrue);
      expect(store.currentScreen, equals(CustomerScreenId.scrCus005));
    },
  );

  testWidgets(
    'Realtime inline validation shows error message directly below input fields on typing',
    (WidgetTester tester) async {
      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      // Type invalid phone/email on SCR_CUS_001 -> inline error renders below inp_phone immediately
      await tester.enterText(find.byKey(const Key('inp_phone')), 'abc');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('9–11'),
        findsOneWidget,
      );

      // Type valid phone -> inline error clears immediately
      await tester.enterText(find.byKey(const Key('inp_phone')), '0901234567');
      await tester.pumpAndSettle();
      expect(find.textContaining('9–11'), findsNothing);
    },
  );

  testWidgets(
    'Realtime booking request tracker on SCR_CUS_006 and smart notification deep-link routing work end-to-end',
    (WidgetTester tester) async {
      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);

      // Sign in as Tanaka (R04) and submit a shared-car booking request
      final loginOk = store.loginWithCredentials('0901234567', 'Nori2026');
      expect(loginOk.ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      store.navigate(CustomerScreenId.scrCus006);
      await tester.pumpAndSettle();

      final submitRes = store.submitSelfBooking(
        date: '2026-12-20',
        start: '13:30',
        end: '16:00',
        seats: 7,
        vehicleId: '',
        driverId: '',
        route: 'Lotte Center → KCN Thăng Long',
        deptNote: 'Họp kỹ thuật',
        isSharedCarMode: true,
      );
      expect(submitRes.ok, isTrue);
      await tester.pumpAndSettle();

      // Live booking request tracker immediately renders below the form
      expect(find.byKey(const Key('card_cus_recent_requests')), findsOneWidget);
      expect(find.textContaining('Lotte Center → KCN Thăng Long'), findsWidgets);

      // Smart notification routing: CORP_APPROVAL_REQ -> SCR_CUS_008, CORP_APPROVED -> SCR_CUS_006
      store.openNotificationBooking(
        const AppNotificationItem(
          id: 'AN-TEST-CORP-REQ',
          kind: 'CORP_APPROVAL_REQ',
          severity: 'WARNING',
          bookingId: 'BK-104',
          bookingNo: 'BK-2612-0004',
          titleVi: '📝 Yêu cầu xe chung chờ phê duyệt',
          titleJa: '📝 共有車両リクエスト承認待ち',
          titleEn: '📝 Shared car request awaiting approval',
          bodyVi: 'Test',
          bodyJa: 'Test',
          bodyEn: 'Test',
          createdAt: '2026-12-16T03:00:00Z',
        ),
      );
      expect(store.currentScreen, equals(CustomerScreenId.scrCus008));

      store.openNotificationBooking(
        const AppNotificationItem(
          id: 'AN-TEST-CORP-APPR',
          kind: 'CORP_APPROVED',
          severity: 'SUCCESS',
          bookingId: 'BK-104',
          bookingNo: 'BK-2612-0004',
          titleVi: '✅ Quản lý đã phê duyệt yêu cầu xe',
          titleJa: '✅ 共有車両リクエスト承認済',
          titleEn: '✅ Corporate manager approved your request',
          bodyVi: 'Test',
          bodyJa: 'Test',
          bodyEn: 'Test',
          createdAt: '2026-12-16T03:01:00Z',
        ),
      );
      expect(store.currentScreen, equals(CustomerScreenId.scrCus006));
    },
  );

  testWidgets(
    'SCR_CUS_006 2-field route & Google Maps input auto-generates multi-stop mapsUrl when typing -> or - route text',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);
      final loginOk = store.loginWithCredentials('0901234567', 'Nori2026');
      expect(loginOk.ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      store.navigate(CustomerScreenId.scrCus006);
      await tester.pumpAndSettle();

      // Enter multi-stop route separated by -> and - in Field 1 (`inp_pickup_drop`)
      final routeField = find.byKey(const Key('inp_pickup_drop'));
      await tester.ensureVisible(routeField);
      await tester.enterText(
        routeField,
        'Lotte Center -> KCN Yên Phong - KCN Thăng Long (Họp đối tác)',
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Field 2 (`inp_cus_maps_url`) automatically generated the multi-stop Google Maps URL
      final mapsTf = tester.widget<TextField>(
        find.byKey(const Key('inp_cus_maps_url')),
      );
      expect(
        mapsTf.controller?.text,
        contains('https://www.google.com/maps/dir/?api=1&origin=21.03210,105.81260'),
      );
      expect(
        mapsTf.controller?.text,
        contains('&waypoints=21.19820,105.96150'),
      );
      expect(
        mapsTf.controller?.text,
        contains('&destination=21.11860,105.78120'),
      );

      // Switch to free time slot (11:30-13:15) and submit booking
      final freeChip = find.textContaining('11:30–13:15');
      await tester.ensureVisible(freeChip);
      await tester.tap(freeChip);
      await tester.pumpAndSettle();

      final submitBtn = find.byKey(const Key('btn_submit_booking'));
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final newest = store.bookings.first;
      expect(
        newest.routeVi,
        'Lotte Center -> KCN Yên Phong - KCN Thăng Long (Họp đối tác)',
      );
      expect(newest.mapsUrl, contains('https://www.google.com/maps/dir/?api=1&'));
      expect(newest.mapsUrl, contains('&waypoints=21.19820,105.96150'));
    },
  );

  testWidgets(
    'SCR_CUS_006 Pick on Map popup (Chọn trên Maps) picks stop on map and syncs route + GPS mapsUrl',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);
      expect(store.loginWithCredentials('0901234567', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      store.navigate(CustomerScreenId.scrCus006);
      await tester.pumpAndSettle();

      // Open interactive Map Picker popup via "Chọn trên Maps"
      final pickMapBtn = find.byKey(const Key('btn_cus_pick_map'));
      await tester.ensureVisible(pickMapBtn);
      await tester.tap(pickMapBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dlg_cus_map_picker')), findsOneWidget);

      // Switch to "Thêm điểm" slot and search for KCN Yên Phong
      await tester.tap(find.byKey(const Key('btn_cus_map_slot_add')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('inp_cus_map_search')),
        'Yên Phong',
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('list_cus_map_suggestions')), findsOneWidget);
      await tester.tap(find.byKey(const Key('item_cus_map_sug_0')));
      await tester.pumpAndSettle();

      // Confirm point selection -> closes popup and updates both Route & Google Maps Link
      await tester.tap(find.byKey(const Key('btn_cus_map_confirm')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dlg_cus_map_picker')), findsNothing);

      final routeTf = tester.widget<TextField>(
        find.byKey(const Key('inp_pickup_drop')),
      );
      expect(
        routeTf.controller?.text,
        'Lotte Center → KCN Thăng Long → KCN Yên Phong (Bắc Ninh) (Họp đối tác)',
      );

      final mapsTf = tester.widget<TextField>(
        find.byKey(const Key('inp_cus_maps_url')),
      );
      expect(mapsTf.controller?.text, contains('origin=21.03210,105.81260'));
      expect(mapsTf.controller?.text, contains('waypoints=21.11860,105.78120'));
      expect(mapsTf.controller?.text, contains('destination=21.19820,105.96150'));
    },
  );

  testWidgets(
    'SCR_CUS_006 route textarea (3-5 lines) handles long multi-line addresses on 360px mobile without overflow or pushing buttons down',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const NoriCustomerApp());
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.byType(Scaffold));
      final store = CustomerStoreScope.of(innerCtx);
      expect(store.loginWithCredentials('0901234567', 'Nori2026').ok, isTrue);
      store.dismissPostLoginBiometricPrompt();
      store.navigate(CustomerScreenId.scrCus006);
      await tester.pumpAndSettle();

      final routeFinder = find.byKey(const Key('inp_pickup_drop'));
      final pickMapFinder = find.byKey(const Key('btn_cus_pick_map'));
      expect(find.byKey(const Key('btn_cus_open_map_picker')), findsNothing);
      await tester.ensureVisible(routeFinder);

      final routeTf = tester.widget<TextField>(routeFinder);
      expect(routeTf.minLines, equals(3));
      expect(routeTf.maxLines, equals(5));
      expect(routeTf.keyboardType, equals(TextInputType.multiline));

      // Verify button stays pinned in header above full-width textarea before & after long address
      final btnTopBefore = tester.getTopLeft(pickMapFinder).dy;
      final tfTopBefore = tester.getTopLeft(routeFinder).dy;
      expect(btnTopBefore, lessThan(tfTopBefore));

      await tester.enterText(
        routeFinder,
        'Tòa nhà Lotte Center, Số 54 Đường Liễu Giai, Phường Cống Vị, Quận Ba Đình, Hà Nội\n'
        'Khu Công Nghiệp Yên Phong Mở Rộng, Huyện Yên Phong, Tỉnh Bắc Ninh\n'
        'Khu Công Nghiệp Thăng Long, Xã Kim Chung, Huyện Đông Anh, Hà Nội (Đón đoàn chuyên gia khảo sát)',
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      final btnTopAfter = tester.getTopLeft(pickMapFinder).dy;
      final tfTopAfter = tester.getTopLeft(routeFinder).dy;
      expect(btnTopAfter, equals(btnTopBefore));
      expect(btnTopAfter, lessThan(tfTopAfter));

      // Submit and verify multiline newlines normalize cleanly to ' -> '
      final freeChip = find.textContaining('11:30–13:15');
      await tester.ensureVisible(freeChip);
      await tester.tap(freeChip);
      await tester.pumpAndSettle();

      final submitBtn = find.byKey(const Key('btn_submit_booking'));
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final newest = store.bookings.first;
      expect(newest.routeVi, isNot(contains('\n')));
      expect(
        newest.routeVi,
        contains('Tòa nhà Lotte Center, Số 54 Đường Liễu Giai, Phường Cống Vị, Quận Ba Đình, Hà Nội -> Khu Công Nghiệp Yên Phong Mở Rộng'),
      );
    },
  );
}
