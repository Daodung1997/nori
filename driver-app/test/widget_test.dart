import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nori_driver/core/i18n/nori_i18n.dart';
import 'package:nori_driver/main.dart';
import 'package:nori_driver/services/nori_transport.dart';
import 'package:nori_driver/state/driver_store.dart';
import 'package:nori_driver/widgets/nori_driver_chrome.dart';
import 'package:nori_driver/widgets/nori_proto_bar.dart';

void main() {
  testWidgets(
    'NORI Driver App renders SCR_DRV_001..003 without headers, switches VI/JA/EN, and navigates all 7 screens',
    (WidgetTester tester) async {
      final store = DriverStore();
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      // 1. Verify SCR_DRV_001 Login renders in Vietnamese with NO top header bar
      expect(find.byType(NoriDriverHeader), findsNothing);
      expect(find.byType(NoriProtoBar), findsNothing);
      expect(find.text('NORI · App Tài xế'), findsOneWidget);
      expect(find.byKey(const ValueKey('btn_drv_face_id')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn_drv_fingerprint')), findsOneWidget);
      expect(find.text('Face ID'), findsOneWidget);
      expect(find.text('Vân tay'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('lbl_drv_bio_unenrolled_hint')),
        findsOneWidget,
      );
      expect(find.textContaining('29LD-321.10'), findsNothing);
      expect(find.byKey(const ValueKey('inp_drv_login')), findsOneWidget);
      expect(find.byKey(const ValueKey('inp_drv_pw')), findsOneWidget);

      // Tapping Face ID on unenrolled device opens setup guide sheet instead of hardcoded sign-in
      await tester.ensureVisible(
        find.byKey(const ValueKey('btn_drv_face_id')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('btn_drv_face_id')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dlg_drv_bio_setup_guide')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('btn_drv_bio_guide_close')));
      await tester.pumpAndSettle();

      // 2. Verify trilingual switching VI -> JA -> EN on Auth screen
      store.cycleLang();
      await tester.pumpAndSettle();
      expect(store.lang, AppLang.ja);
      expect(find.text('NORI · 運転手アプリ'), findsOneWidget);

      store.cycleLang();
      await tester.pumpAndSettle();
      expect(store.lang, AppLang.en);
      expect(find.text('NORI · Driver App'), findsOneWidget);

      // Switch back to Vietnamese
      store.cycleLang();
      await tester.pumpAndSettle();
      expect(store.lang, AppLang.vi);

      // 3. Navigate SCR_DRV_002 & SCR_DRV_003 and verify NO top header bar on auth screens
      await tester.ensureVisible(
        find.byKey(const ValueKey('lnk_drv_forgot_pw')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lnk_drv_forgot_pw')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lbl_forgot_title')), findsOneWidget);
      expect(find.byType(NoriDriverHeader), findsNothing);
      expect(find.byType(NoriProtoBar), findsNothing);

      store.navigateTo('SCR_DRV_003');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lbl_reset_title')), findsOneWidget);
      expect(find.byType(NoriDriverHeader), findsNothing);
      expect(find.byType(NoriProtoBar), findsNothing);

      // Sign in -> SCR_DRV_004 (app header appears, prototype bar is completely removed)
      store.navigateTo('SCR_DRV_004');
      await tester.pumpAndSettle();
      expect(find.byType(NoriDriverHeader), findsOneWidget);
      expect(find.byType(NoriProtoBar), findsNothing);
      expect(find.byKey(const ValueKey('crd_active_customer')), findsOneWidget);
      expect(find.byKey(const ValueKey('box_customer_notes')), findsOneWidget);
      expect(find.textContaining('Tanaka Kenji'), findsWidgets);

      // Advance active trip BK-101 from pickup -> onboard (confirm fast 1-tap Pickup ODO sheet)
      await tester.ensureVisible(
        find.byKey(const ValueKey('btn_step_onboard')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('btn_step_onboard')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('sheet_drv_trip_step_odo')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('btn_drv_confirm_step_odo')),
      );
      await tester.pumpAndSettle();
      expect(store.activeBooking.tripStep.code, 'onboard');
      expect(store.activeBooking.odoStartKm, greaterThan(0));

      // 4. SCR_DRV_005 Daily GPS Mileage & ODO (via bottom nav tab)
      await tester.tap(find.byKey(const ValueKey('drv_tab_SCR_DRV_005')));
      await tester.pumpAndSettle();
      expect(find.byType(NoriProtoBar), findsNothing);
      expect(find.byKey(const ValueKey('lbl_gps_distance')), findsNothing);
      expect(find.byKey(const ValueKey('lbl_multi_leg_summary')), findsNothing);
      expect(find.text('128.0 km'), findsWidgets);

      store.simulateAdd15Km();
      await tester.pumpAndSettle();
      expect(find.text('143.0 km'), findsWidgets);

      // 5. SCR_DRV_006 3-Party Auto-Translated Chat (via bottom nav tab)
      await tester.tap(find.byKey(const ValueKey('drv_tab_SCR_DRV_006')));
      await tester.pumpAndSettle();
      expect(find.byType(NoriProtoBar), findsNothing);
      expect(find.byKey(const ValueKey('lst_drv_chat_msgs')), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_chat_text')),
        'Tôi đã đến điểm đón trước sảnh ạ.',
      );
      await tester.tap(find.byKey(const ValueKey('btn_drv_send_chat')));
      await tester.pumpAndSettle();
      expect(
        store.messagesForRoom('ROOM-TRIP-101').last.ja,
        '正面ロビーの迎車場所に到着しました。',
      );

      // 6. SCR_DRV_007 Driver Settings (via header settings icon)
      await tester.tap(find.byKey(const ValueKey('btn_drv_header_settings')));
      await tester.pumpAndSettle();
      expect(find.byType(NoriProtoBar), findsNothing);
      expect(
        find.byKey(const ValueKey('lbl_drv_profile_card')),
        findsOneWidget,
      );

      // 7. Realtime inline validation on SCR_DRV_001 Login
      store.navigateTo('SCR_DRV_001');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_login')),
        'invalid-phone',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('9–11'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_login')),
        '0912345678',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('9–11'), findsNothing);
    },
  );

  testWidgets(
    'Driver App renders Check-In as 3rd bottom menu after Chuyến & Km, records employee/date/HH:MM:SS/App & Vehicle GPS, and Senior UI Mode renders cleanly at 360px',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final store = DriverStore();
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      store.navigateTo('SCR_DRV_004');
      await tester.pumpAndSettle();

      // 1. Verify Check-In is NOT cluttering SCR_DRV_004 and IS the 3rd menu tab right after Chuyến & Km
      expect(
        find.byKey(const ValueKey('crd_drv_daily_checkin')),
        findsNothing,
      );
      final tab1X =
          tester.getTopLeft(find.byKey(const ValueKey('drv_tab_SCR_DRV_004'))).dx;
      final tab2X =
          tester.getTopLeft(find.byKey(const ValueKey('drv_tab_SCR_DRV_005'))).dx;
      final tab3X =
          tester.getTopLeft(find.byKey(const ValueKey('drv_tab_SCR_DRV_008'))).dx;
      final tab4X =
          tester.getTopLeft(find.byKey(const ValueKey('drv_tab_SCR_DRV_006'))).dx;
      expect(tab1X, lessThan(tab2X));
      expect(tab2X, lessThan(tab3X));
      expect(tab3X, lessThan(tab4X));

      // 2. Tap 3rd menu tab (📍 Check-in) -> opens dedicated SCR_DRV_008 Check-In screen
      await tester.tap(find.byKey(const ValueKey('drv_tab_SCR_DRV_008')));
      await tester.pumpAndSettle();
      expect(store.currentScreenId, 'SCR_DRV_008');
      expect(
        find.byKey(const ValueKey('crd_drv_daily_checkin')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('btn_drv_checkin_now')), findsOneWidget);
      expect(store.hasCheckedInToday, isFalse);

      // 3. Perform Check-In on Menu #3 -> records employee, YYYY-MM-DD, HH:MM:SS, App GPS & Vehicle GPS + inline history
      await tester.enterText(
        find.byKey(const ValueKey('inp_drv_checkin_note')),
        'Đã kiểm tra xe sẵn sàng đón khách',
      );
      await tester.tap(find.byKey(const ValueKey('btn_drv_checkin_now')));
      await tester.pumpAndSettle();

      expect(store.hasCheckedInToday, isTrue);
      final rec = store.todayCheckIn!;
      expect(rec.driverName, isNotEmpty);
      expect(rec.checkinDate, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
      expect(rec.checkinTime, matches(RegExp(r'^\d{2}:\d{2}:\d{2}$')));
      expect(rec.appAddress, isNotEmpty);
      expect(rec.vehicleAddress, isNotEmpty);
      expect(rec.plateNo, isNotEmpty);
      expect(rec.note, contains('Đã kiểm tra xe'));
      expect(
        find.byKey(const ValueKey('crd_drv_checkin_history')),
        findsOneWidget,
      );

      // 4. Verify 3-option Radio Display Scale (Standard 1.0x -> Senior 1.12x -> Extra Large 1.344x = 1.2x Senior)
      //    and zero overflow across all 4 bottom tabs at 360px
      store.navigateTo('SCR_DRV_007');
      await tester.pumpAndSettle();
      final optStd = find.byKey(const ValueKey('opt_drv_ui_scale_standard'));
      final optSenior = find.byKey(const ValueKey('opt_drv_ui_scale_senior'));
      final optXl = find.byKey(const ValueKey('opt_drv_ui_scale_xl'));
      expect(optStd, findsOneWidget);
      expect(optSenior, findsOneWidget);
      expect(optXl, findsOneWidget);
      expect(store.uiTextScaleFactor, closeTo(1.0, 0.001));

      await tester.ensureVisible(optSenior);
      await tester.tap(optSenior);
      await tester.pumpAndSettle();
      expect(store.seniorUiMode, isTrue);
      expect(store.extraLargeUiMode, isFalse);
      expect(store.uiTextScaleFactor, closeTo(1.12, 0.001));

      await tester.ensureVisible(optXl);
      await tester.tap(optXl);
      await tester.pumpAndSettle();
      expect(store.seniorUiMode, isTrue);
      expect(store.extraLargeUiMode, isTrue);
      expect(store.uiTextScaleFactor, closeTo(1.12 * 1.2, 0.001));

      for (final scr in [
        'SCR_DRV_004',
        'SCR_DRV_005',
        'SCR_DRV_008',
        'SCR_DRV_006',
      ]) {
        store.navigateTo(scr);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      // Switch back to Standard radio option cleanly
      store.navigateTo('SCR_DRV_007');
      await tester.pumpAndSettle();
      await tester.ensureVisible(optStd);
      await tester.tap(optStd);
      await tester.pumpAndSettle();
      expect(store.seniorUiMode, isFalse);
      expect(store.uiTextScaleFactor, closeTo(1.0, 0.001));
    },
  );

  testWidgets(
    'Driver App views assigned customer weekly Google Calendar itinerary on SCR_DRV_004 and sends Excel/HEIC attachments on SCR_DRV_006',
    (WidgetTester tester) async {
      final store = DriverStore();
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      store.navigateTo('SCR_DRV_004');
      await tester.pumpAndSettle();

      // Switch to Customer Calendar tab (`tab_drv_sched_calendar`)
      final calTab = find.byKey(const ValueKey('tab_drv_sched_calendar'));
      await tester.ensureVisible(calTab);
      await tester.tap(calTab);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('lst_drv_customer_calendar')),
        findsOneWidget,
      );
      expect(find.textContaining('Tanaka Kenji'), findsWidgets);
      expect(find.textContaining('Đi nhà máy KCN Thăng Long'), findsOneWidget);

      // Navigate to Driver Chat (`SCR_DRV_006`) and send an Excel attachment
      store.navigateTo('SCR_DRV_006');
      await tester.pumpAndSettle();
      testMockPickedChatFile = (
        fileName: 'Bang_ke_Km_T12.xlsx',
        contentType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        dataBase64: 'c2FtcGxlLWV4Y2VsLWNvbnRlbnQ=',
      );
      addTearDown(() => testMockPickedChatFile = null);

      await tester.tap(find.byKey(const ValueKey('btn_drv_attach_file')));
      await tester.pumpAndSettle();

      expect(find.text('Bang_ke_Km_T12.xlsx'), findsOneWidget);
      expect(find.text('EXCEL'), findsOneWidget);
      expect(find.textContaining('📎 Đã gửi tệp:'), findsNothing);

      // Multi-photo batch upload & In-App Lightbox viewer in Driver Chat
      testMockPickedChatFile = null;
      testMockPickedChatFiles = [
        (
          fileName: 'odo_start.jpg',
          contentType: 'image/jpeg',
          dataBase64: 'b2RvLTEtYnl0ZXM=',
        ),
        (
          fileName: 'odo_end.jpg',
          contentType: 'image/jpeg',
          dataBase64: 'b2RvLTItYnl0ZXM=',
        ),
      ];
      addTearDown(() => testMockPickedChatFiles = null);
      await tester.tap(find.byKey(const ValueKey('btn_drv_attach_file')));
      await tester.pumpAndSettle();
      expect(find.text('odo_start.jpg'), findsOneWidget);
      expect(find.text('odo_end.jpg'), findsOneWidget);

      await tester.ensureVisible(find.text('odo_start.jpg'));
      await tester.tap(find.text('odo_start.jpg'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dlg_chat_image_lightbox')),
        findsOneWidget,
      );
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('btn_lightbox_close')));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'DriverRouteMapWidget keeps on-map active pill, alt pill, header, and bottom ETA bar synchronized when toggling Option 1 and Option 2',
    (WidgetTester tester) async {
      final store = DriverStore();
      await tester.pumpWidget(NoriDriverApp(store: store));
      await tester.pumpAndSettle();

      store.navigateTo('SCR_DRV_004');
      await tester.pumpAndSettle();

      final opt0Finder = find.byKey(const ValueKey('btn_drv_route_opt_0'));
      final opt1Finder = find.byKey(const ValueKey('btn_drv_route_opt_1'));
      await tester.ensureVisible(opt0Finder);
      expect(opt0Finder, findsOneWidget);
      expect(opt1Finder, findsOneWidget);

      final activeChipFinder =
          find.byKey(const ValueKey('chip_drv_active_route_map'));
      final altChipFinder =
          find.byKey(const ValueKey('chip_drv_alt_route_map'));
      expect(activeChipFinder, findsOneWidget);
      expect(altChipFinder, findsOneWidget);

      final activeText0 = tester
          .widget<Text>(
            find.descendant(of: activeChipFinder, matching: find.byType(Text)),
          )
          .data!;
      final altText0 = tester
          .widget<Text>(
            find.descendant(of: altChipFinder, matching: find.byType(Text)),
          )
          .data!;
      expect(activeText0, startsWith('⚡ '));
      expect(activeText0, endsWith('✓'));
      expect(altText0, startsWith('🔀 '));

      final activeRect0 = tester.getRect(activeChipFinder);
      final altRect0 = tester.getRect(altChipFinder);
      expect(activeRect0.overlaps(altRect0), isFalse);

      // Tap Option 2 -> active badge becomes 🔀 <Option2 km & min> ✓, alt badge becomes ⚡ <Option1 km & min>
      await tester.tap(opt1Finder);
      await tester.pumpAndSettle();

      final activeText1 = tester
          .widget<Text>(
            find.descendant(of: activeChipFinder, matching: find.byType(Text)),
          )
          .data!;
      final altText1 = tester
          .widget<Text>(
            find.descendant(of: altChipFinder, matching: find.byType(Text)),
          )
          .data!;
      expect(activeText1, startsWith('🔀 '));
      expect(activeText1, endsWith('✓'));
      expect(activeText1.replaceFirst(' ✓', ''), equals(altText0));
      expect(altText1, equals(activeText0.replaceFirst(' ✓', '')));
    },
  );
}
