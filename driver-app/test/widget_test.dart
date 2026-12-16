import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nori_driver/core/i18n/nori_i18n.dart';
import 'package:nori_driver/main.dart';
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

      // Advance active trip BK-101 from pickup -> onboard
      await tester.tap(find.byKey(const ValueKey('btn_step_onboard')));
      await tester.pumpAndSettle();
      expect(store.activeBooking.tripStep.code, 'onboard');

      // 4. SCR_DRV_005 Daily GPS Mileage & ODO (via bottom nav tab)
      await tester.tap(find.byKey(const ValueKey('drv_tab_SCR_DRV_005')));
      await tester.pumpAndSettle();
      expect(find.byType(NoriProtoBar), findsNothing);
      expect(find.text('128.0 km'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('btn_sim_add_15km')));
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
}
