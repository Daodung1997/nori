use axum::{
    body::Body,
    http::{Method, Request, StatusCode},
    Router,
};
use http_body_util::BodyExt;
use nori_api_server::{build_app, drop_isolated_schema, init_state_with_schema};
use serde_json::{json, Value};
use tower::ServiceExt;

struct TestHarness {
    app: Router,
    db_url: String,
    schema: String,
}

impl TestHarness {
    async fn cleanup(self) {
        let _ = drop_isolated_schema(&self.db_url, &self.schema).await;
    }
}

async fn setup_test_harness() -> TestHarness {
    let _ = dotenvy::dotenv();
    let db_url = std::env::var("TEST_DATABASE_URL")
        .or_else(|_| std::env::var("DATABASE_URL_UNPOOLED"))
        .or_else(|_| std::env::var("DATABASE_URL"))
        .expect("DATABASE_URL_UNPOOLED or DATABASE_URL must be set for PostgreSQL integration tests");
    let test_schema = format!("test_{}", uuid::Uuid::new_v4().simple());
    let state = init_state_with_schema(
        &db_url,
        Some(test_schema.clone()),
        "test-jwt-secret".to_string(),
        "2026-12-07".to_string(),
    )
    .await
    .expect("init isolated postgres schema state");
    TestHarness {
        app: build_app(state),
        db_url,
        schema: test_schema,
    }
}

async fn send_json(
    app: &Router,
    method: Method,
    uri: &str,
    token: Option<&str>,
    payload: Option<Value>,
) -> (StatusCode, Value) {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(tok) = token {
        builder = builder.header("Authorization", format!("Bearer {}", tok));
    }
    let body = if let Some(p) = payload {
        builder = builder.header("Content-Type", "application/json");
        Body::from(serde_json::to_vec(&p).unwrap())
    } else {
        Body::empty()
    };

    let resp = app
        .clone()
        .oneshot(builder.body(body).unwrap())
        .await
        .unwrap();
    let status = resp.status();
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    let json_val: Value = serde_json::from_slice(&bytes).unwrap_or_else(|_| json!({}));
    (status, json_val)
}

#[tokio::test]
async fn test_platform_auth_separation_and_corporate_r03_approval_flow() {
    let harness = setup_test_harness().await;
    let app = &harness.app;

    // 1. Web Admin R01 logs in via login_id (verifying Rotating Refresh Token + Replay Family Revocation + Logout)
    let (st, admin_first_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rt_1 = admin_first_login["data"]["refresh_token"]
        .as_str()
        .expect("login must issue refresh_token")
        .to_string();
    assert!(rt_1.starts_with("rt_"));
    assert_eq!(admin_first_login["data"]["expires_in"], 3600);

    // 1b. Exchange rt_1 -> fresh token + rotated rt_2
    let (st, refreshed_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/refresh",
        None,
        Some(json!({ "refresh_token": rt_1 })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rt_2 = refreshed_res["data"]["refresh_token"]
        .as_str()
        .unwrap()
        .to_string();
    assert_ne!(rt_1, rt_2);

    // 1c. Replaying consumed rt_1 must fail with 401 AND revoke the entire family (invalidating rt_2!)
    let (st, replay_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/refresh",
        None,
        Some(json!({ "refresh_token": rt_1 })),
    )
    .await;
    assert_eq!(st, StatusCode::UNAUTHORIZED);
    assert_eq!(replay_res["code"], "MSG-AUTH-E99");

    let (st, family_revoked_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/refresh",
        None,
        Some(json!({ "refresh_token": rt_2 })),
    )
    .await;
    assert_eq!(st, StatusCode::UNAUTHORIZED);
    assert_eq!(family_revoked_res["code"], "MSG-AUTH-E99");

    // 1d. Fresh login -> test /auth/logout revoking refresh token, then login for remaining suite steps
    let (_, logout_test_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    let rt_logout = logout_test_login["data"]["refresh_token"].as_str().unwrap();
    let (st, logout_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/logout",
        None,
        Some(json!({ "refresh_token": rt_logout })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(logout_res["data"]["logged_out"], true);

    let (st, after_logout_refresh) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/refresh",
        None,
        Some(json!({ "refresh_token": rt_logout })),
    )
    .await;
    assert_eq!(st, StatusCode::UNAUTHORIZED);
    assert_eq!(after_logout_refresh["code"], "MSG-AUTH-E99");

    let (st, admin_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let admin_token = admin_res["data"]["token"].as_str().unwrap().to_string();

    // 2. Pending R04 employee (U-P01 / 0977112233) cannot login before R03 approval -> MSG-AUTH-E03
    let (st, pending_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0977112233", "password": "Nori@2026" })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);
    assert_eq!(pending_res["code"], "MSG-AUTH-E03");

    // 3. Global cross-platform phone uniqueness: registering with Driver D01's phone fails -> MSG-WEB-E04
    let (st, dup_phone) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/register",
        None,
        Some(json!({
            "register_type": "INDIVIDUAL",
            "full_name": "Dup Phone User",
            "phone": "0912345678",
            "email": "unique.new@gmail.com",
            "password": "User@2026",
            "confirm_password": "User@2026"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(dup_phone["code"], "MSG-WEB-E04");

    // 4. R04 Staff (Tanaka) cannot approve member requests -> MSG-CUS-E01
    let (_, tanaka_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0901234567", "password": "Nori2026" })),
    )
    .await;
    let tanaka_token = tanaka_login["data"]["token"].as_str().unwrap();

    let (st, forbidden_appr) = send_json(
        &app,
        Method::POST,
        "/api/v1/corporate/member-requests/MR-01/review",
        Some(tanaka_token),
        Some(json!({ "decision": "APPROVE" })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);
    assert_eq!(forbidden_appr["code"], "MSG-CUS-E01");

    // 5. R03 Corporate Manager (Ms. Ha) approves MR-01 -> unlocks R04 login + logs EML_CORP_001
    let (_, r03_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0908889999", "password": "Nori@2026" })),
    )
    .await;
    let r03_token = r03_login["data"]["token"].as_str().unwrap();

    let (st, appr_ok) = send_json(
        &app,
        Method::POST,
        "/api/v1/corporate/member-requests/MR-01/review",
        Some(r03_token),
        Some(json!({ "decision": "APPROVE" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(appr_ok["code"], "MSG-CUS-S05");

    // Now the approved R04 employee can sign in!
    let (st, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0977112233", "password": "Nori@2026" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    let (st, outbox) = send_json(
        &app,
        Method::GET,
        "/api/v1/emails/outbox",
        Some(&admin_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(outbox["data"]
        .as_array()
        .unwrap()
        .iter()
        .any(|e| e["template_id"] == "EML_CORP_001"));
    harness.cleanup().await;
}

#[tokio::test]
async fn test_otp_five_attempt_lockout_and_password_policy() {
    let harness = setup_test_harness().await;
    let app = &harness.app;

    let (st, otp_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/otp/request",
        None,
        Some(json!({ "email": "admin@nori-car.vn", "purpose": "RESET_PW" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(otp_res["code"], "MSG-AUTH-S03");
    let real_otp = otp_res["data"]["dev_otp_preview"]
        .as_str()
        .unwrap()
        .to_string();

    // Weak password without digits fails -> MSG-AUTH-E05
    let (st, weak_pw) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/password/reset",
        None,
        Some(json!({
            "email": "admin@nori-car.vn",
            "otp_code": real_otp,
            "new_password": "OnlyLettersPassword",
            "confirm_password": "OnlyLettersPassword"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::BAD_REQUEST);
    assert_eq!(weak_pw["code"], "MSG-AUTH-E05");

    // Submit 5 wrong OTP attempts -> auto-invalidates OTP
    for _ in 0..5 {
        let (st, wrong) = send_json(
            &app,
            Method::POST,
            "/api/v1/auth/password/reset",
            None,
            Some(json!({
                "email": "admin@nori-car.vn",
                "otp_code": "000000",
                "new_password": "NewPass2026",
                "confirm_password": "NewPass2026"
            })),
        )
        .await;
        assert_eq!(st, StatusCode::BAD_REQUEST);
        assert_eq!(wrong["code"], "MSG-AUTH-E04");
    }

    // 6th attempt even with the REAL OTP must be rejected!
    let (st, locked_out) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/password/reset",
        None,
        Some(json!({
            "email": "admin@nori-car.vn",
            "otp_code": real_otp,
            "new_password": "NewPass2026",
            "confirm_password": "NewPass2026"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::BAD_REQUEST);
    assert_eq!(locked_out["code"], "MSG-AUTH-E04");
    harness.cleanup().await;
}

#[tokio::test]
async fn test_dispatch_license_hierarchy_conflicts_draft_promotion_and_monthly_off_pool() {
    let harness = setup_test_harness().await;
    let app = &harness.app;

    let (_, admin_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    let admin_token = admin_res["data"]["token"].as_str().unwrap();

    // 1. License mismatch: Driver D01 (B2) cannot drive 29-seat THACO County V07 (requires E) -> MSG-WEB-E02
    let (st, lic_err) = send_json(
        &app,
        Method::POST,
        "/api/v1/bookings",
        Some(admin_token),
        Some(json!({
            "passenger_name": "Group Tour 29S",
            "start_date": "2026-12-20",
            "start_time": "08:00",
            "end_time": "17:00",
            "requested_seats": 29,
            "driver_id": "D01",
            "vehicle_id": "V07",
            "save_as_draft": false
        })),
    )
    .await;
    assert_eq!(st, StatusCode::BAD_REQUEST);
    assert_eq!(lic_err["code"], "MSG-WEB-E02");

    // 2. Maintenance conflict: V03 is under REPAIR 2026-12-07..2026-12-09 -> MSG-WEB-E01
    let (st, maint_err) = send_json(
        &app,
        Method::POST,
        "/api/v1/bookings",
        Some(admin_token),
        Some(json!({
            "passenger_name": "Maint Conflict Test",
            "start_date": "2026-12-07",
            "start_time": "09:00",
            "end_time": "12:00",
            "driver_id": "D08",
            "vehicle_id": "V03",
            "save_as_draft": false
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(maint_err["code"], "MSG-WEB-E01");

    // 3. Time overlap conflict: V01 already has BK-101 on 2026-12-07 07:30-11:30 -> MSG-WEB-E01
    let (st, overlap_err) = send_json(
        &app,
        Method::POST,
        "/api/v1/bookings",
        Some(admin_token),
        Some(json!({
            "passenger_name": "Overlap Test",
            "start_date": "2026-12-07",
            "start_time": "09:00",
            "end_time": "11:00",
            "driver_id": "D08",
            "vehicle_id": "V01",
            "save_as_draft": false
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(overlap_err["code"], "MSG-WEB-E01");

    // 4. Promoting seeded DRAFT BK-109 (BK-2612-0005) to CONFIRMED with D04 (D) & V04 (10-seat D) preserves exact booking_no!
    let (st, promo_ok) = send_json(
        &app,
        Method::PUT,
        "/api/v1/bookings/BK-109",
        Some(admin_token),
        Some(json!({
            "passenger_name": "OMORI KAISOTEN — Mr. Morita",
            "start_date": "2026-12-07",
            "end_date": "2026-12-08",
            "start_time": "09:00",
            "end_time": "18:00",
            "driver_id": "D04",
            "vehicle_id": "V04",
            "save_as_draft": false,
            "payment_type": "CASH",
            "cash_amount_vnd": 2500000,
            "route_vi": "Nội Bài T2 → Azumaya Linh Lang → KCN Thăng Long"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(promo_ok["code"], "MSG-WEB-S01");
    assert_eq!(promo_ok["data"]["booking_no"], "BK-2612-0005");
    assert_eq!(promo_ok["data"]["status"], "CONFIRMED");

    // 5. Monthly-Off Pool: V01 was reported Monthly Off on 2026-12-16 -> appears as MONTHLY_OFF_POOL in Tab 5!
    let (st, avail) = send_json(
        &app,
        Method::GET,
        "/api/v1/dispatch/available-vehicles?start_date=2026-12-16&min_seats=5",
        Some(admin_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let v01_entry = avail["data"]
        .as_array()
        .unwrap()
        .iter()
        .find(|v| v["vehicle_id"] == "V01")
        .expect("V01 must be available on Monthly Off date");
    assert_eq!(v01_entry["availability_source"], "MONTHLY_OFF_POOL");
    harness.cleanup().await;
}

#[tokio::test]
async fn test_driver_one_way_trip_steps_auto_gps_mileage_and_3party_chat_translation() {
    let harness = setup_test_harness().await;
    let app = &harness.app;

    let (_, drv_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/driver/login",
        None,
        Some(json!({ "identifier": "0912345678", "password": "Nori2026" })),
    )
    .await;
    let drv_token = drv_login["data"]["token"].as_str().unwrap();

    let (_, adm_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    let adm_token = adm_login["data"]["token"].as_str().unwrap();

    // BK-105 is currently at WAITING. Trying to skip directly to DONE must fail -> MSG-DRV-E01
    let (st, skip_err) = send_json(
        &app,
        Method::POST,
        "/api/v1/driver/trips/BK-105/step",
        Some(drv_token),
        Some(json!({ "next_step": "DONE", "gps_service_km": 66.0 })),
    )
    .await;
    assert_eq!(st, StatusCode::BAD_REQUEST);
    assert_eq!(skip_err["code"], "MSG-DRV-E01");

    // Advance BK-105 1-way: WAITING -> PICKUP -> ONBOARD -> DONE (66.0 km)
    // Combined with BK-101 (62.0 km on 2026-12-07 for V01), total = 128.0 km > 100 km limit -> MSG-DRV-W01!
    for (step, km) in [("PICKUP", 0.0), ("ONBOARD", 0.0), ("DONE", 66.0)] {
        let (st, res) = send_json(
            &app,
            Method::POST,
            "/api/v1/driver/trips/BK-105/step",
            Some(drv_token),
            Some(json!({ "next_step": step, "gps_service_km": km })),
        )
        .await;
        assert_eq!(st, StatusCode::OK);
        if step == "DONE" {
            assert_eq!(res["code"], "MSG-DRV-W01");
            assert_eq!(res["data"]["excess_km"].as_f64().unwrap(), 28.0);
        }
    }

    let (st, settle_ok) = send_json(
        &app,
        Method::POST,
        "/api/v1/mileage/settlements/ML-01/settle",
        Some(adm_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(settle_ok["code"], "MSG-WEB-S03");

    // 3-Party Chat Privacy & Auto-Translation Cache (BR-LANG-01):
    let (st, drv_rooms) = send_json(
        &app,
        Method::GET,
        "/api/v1/chat/rooms",
        Some(drv_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rooms_arr = drv_rooms["data"].as_array().unwrap();
    assert!(!rooms_arr.iter().any(|r| r["room_type"] == "CUS_ADMIN"));

    let (st, msgs) = send_json(
        &app,
        Method::GET,
        "/api/v1/chat/rooms/ROOM-TRIP-101/messages?lang=vi",
        Some(drv_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let tanaka_msg = &msgs["data"].as_array().unwrap()[3];
    assert_eq!(tanaka_msg["orig_lang"], "ja");
    assert_eq!(tanaka_msg["display_text"], "Tôi đang xuống sảnh ngay bây giờ.");
    harness.cleanup().await;
}

#[tokio::test]
async fn test_bootstrap_realtime_unique_validator_and_demo_reset() {
    let harness = setup_test_harness().await;
    let app = &harness.app;

    // Security Guard: Unauthenticated bootstrap & demo reset must be rejected with 401
    let (st_unauth_boot, _) = send_json(&app, Method::GET, "/api/v1/bootstrap", None, None).await;
    assert_eq!(st_unauth_boot, StatusCode::UNAUTHORIZED);
    let (st_unauth_reset, _) = send_json(&app, Method::POST, "/api/v1/demo/reset", None, None).await;
    assert_eq!(st_unauth_reset, StatusCode::UNAUTHORIZED);

    // Security Guard: Passwordless use_face_id without signed biometric_token must be rejected with 401
    let (st_bio_bypass, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0901234567", "use_face_id": true })),
    )
    .await;
    assert_eq!(st_bio_bypass, StatusCode::UNAUTHORIZED);

    // Security Guard: Hardcoded OTP "682419" without requesting OTP must fail with 400
    let (st_otp_backdoor, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/password/reset",
        None,
        Some(json!({
            "email": "admin@nori-car.vn",
            "otp_code": "682419",
            "new_password": "HackedPassword123",
            "confirm_password": "HackedPassword123"
        })),
    )
    .await;
    assert_eq!(st_otp_backdoor, StatusCode::BAD_REQUEST);

    // Authenticate as Admin R01 and Customer R04
    let (_, admin_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    let admin_jwt = admin_login["data"]["token"].as_str().unwrap().to_string();

    let (_, cus_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0901234567", "password": "Nori@2026" })),
    )
    .await;
    let cus_jwt = cus_login["data"]["token"].as_str().unwrap().to_string();

    // Non-admin R04 cannot execute /demo/reset -> 403 Forbidden
    let (st_cus_reset, _) =
        send_json(&app, Method::POST, "/api/v1/demo/reset", Some(&cus_jwt), None).await;
    assert_eq!(st_cus_reset, StatusCode::FORBIDDEN);

    // 1. Authenticated Bootstrap returns unified 3-app relational snapshot
    let (st, boot) =
        send_json(&app, Method::GET, "/api/v1/bootstrap", Some(&admin_jwt), None).await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(boot["data"]["today"], "2026-12-07");
    assert_eq!(boot["data"]["vehicles"].as_array().unwrap().len(), 32);
    assert_eq!(boot["data"]["drivers"].as_array().unwrap().len(), 32);
    assert_eq!(boot["data"]["bookings"].as_array().unwrap().len(), 88);

    // 2. Real-time unique validator catches duplicate phone, login_id, plate, and unknown company_code
    let (st, val_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/validate/unique",
        None,
        Some(json!({
            "login_id": "ADMIN-01",
            "phone": "0912345678",
            "email": "tanaka@sakura-vn.co.jp",
            "plate_no": "29LD-321.10",
            "company_code": "NO-SUCH-CORP"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(val_res["data"]["valid"], false);
    assert_eq!(val_res["data"]["errors"]["login_id"], "MSG-WEB-E07");
    assert_eq!(val_res["data"]["errors"]["phone"], "MSG-WEB-E04");
    assert_eq!(val_res["data"]["errors"]["email"], "MSG-WEB-E06");
    assert_eq!(val_res["data"]["errors"]["plate_no"], "MSG-WEB-E03");
    assert_eq!(val_res["data"]["errors"]["company_code"], "MSG-AUTH-E02");

    // 3. Admin Demo Reset restores database cleanly
    let (st, reset_res) =
        send_json(app, Method::POST, "/api/v1/demo/reset", Some(&admin_jwt), None).await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(reset_res["data"]["vehicles"].as_array().unwrap().len(), 32);
    harness.cleanup().await;
}

#[tokio::test]
async fn test_screen_sql_pagination_filtering_and_search() {
    let harness = setup_test_harness().await;
    let app = &harness.app;

    let (_, admin_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    let admin_jwt = admin_login["data"]["token"].as_str().unwrap().to_string();

    // 1. Vehicles SQL pagination (page=1&per_page=3 -> 3 items, total=32) + branch filter
    let (st, veh_p1) = send_json(
        &app,
        Method::GET,
        "/api/v1/vehicles?page=1&per_page=3",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(veh_p1["data"]["total"], 32);
    assert_eq!(veh_p1["data"]["page"], 1);
    assert_eq!(veh_p1["data"]["per_page"], 3);
    assert_eq!(veh_p1["data"]["items"].as_array().unwrap().len(), 3);

    let (st, veh_search) = send_json(
        &app,
        Method::GET,
        "/api/v1/vehicles?branch=HN&q=29LD-321.10&page=1&per_page=10",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(veh_search["data"]["total"], 1);
    assert_eq!(veh_search["data"]["items"][0]["plate_no"], "29LD-321.10");

    // 2. Drivers SQL pagination + language skill filter
    let (st, drv_ja) = send_json(
        &app,
        Method::GET,
        "/api/v1/drivers?lang=JA&page=1&per_page=2",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(drv_ja["data"]["total"].as_i64().unwrap() >= 2);
    assert_eq!(drv_ja["data"]["items"].as_array().unwrap().len(), 2);

    // 3. Customers & Customer Detail dual SQL pagination (SAKURA-VN code lookup)
    let (st, cus_list) = send_json(
        &app,
        Method::GET,
        "/api/v1/customers?profile_type=corp&q=SAKURA&page=1&per_page=5",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(cus_list["data"]["total"], 1);
    assert_eq!(cus_list["data"]["items"][0]["code"], "SAKURA-VN");

    let (st, cus_detail) = send_json(
        &app,
        Method::GET,
        "/api/v1/customers/SAKURA-VN?contracts_page=1&contracts_per_page=5&accounts_page=1&accounts_per_page=5",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(cus_detail["data"]["profile"]["code"], "SAKURA-VN");
    assert!(cus_detail["data"]["contracts_block"]["total"].as_i64().unwrap() >= 1);
    assert!(cus_detail["data"]["accounts_block"]["total"].as_i64().unwrap() >= 1);

    // 4. Dispatch Board & Matrix SQL pagination
    let (st, board) = send_json(
        &app,
        Method::GET,
        "/api/v1/dispatch/board?date=2026-12-07&page=1&per_page=2",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(board["data"]["total"].as_i64().unwrap() >= 3);
    assert_eq!(board["data"]["items"].as_array().unwrap().len(), 2);

    let (st, mat) = send_json(
        &app,
        Method::GET,
        "/api/v1/dispatch/matrix?mode=vehicle&from_date=2026-12-01&days=30&page=1&per_page=3",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(mat["data"]["total"], 32);
    assert_eq!(mat["data"]["rows"].as_array().unwrap().len(), 3);

    // 5. Contracts, Accounts, Mileage, Chat Rooms, and Notifications SQL pagination
    let (st, cts) = send_json(
        &app,
        Method::GET,
        "/api/v1/contracts?page=1&per_page=2",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(cts["data"]["total"].as_i64().unwrap() >= 3);
    assert_eq!(cts["data"]["items"].as_array().unwrap().len(), 2);

    let (st, mil) = send_json(
        &app,
        Method::GET,
        "/api/v1/mileage/settlements?filter=over&page=1&per_page=5",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(mil["data"]["summary"]["over_count"].as_i64().unwrap() >= 1);

    let (st, rooms_p) = send_json(
        &app,
        Method::GET,
        "/api/v1/chat/rooms?page=1&per_page=2",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(rooms_p["data"]["total"].as_i64().unwrap() >= 2);
    assert_eq!(rooms_p["data"]["items"].as_array().unwrap().len(), 2);

    let (st, notifs) = send_json(
        &app,
        Method::GET,
        "/api/v1/notifications?filter=all&page=1&per_page=5",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(notifs["data"]["total_all"].as_i64().unwrap() >= 1);
    for item in notifs["data"]["items"].as_array().unwrap() {
        let tr = item["target_route"].as_str().unwrap_or("");
        assert!(!tr.starts_with("/scr_web_"), "expected English route, got {}", tr);
    }

    // 6. Single booking detail endpoint for Dispatch Edit Modal
    let (st, bk_detail) = send_json(
        &app,
        Method::GET,
        "/api/v1/bookings/BK-101",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(bk_detail["data"]["id"], "BK-101");
    assert_eq!(bk_detail["data"]["contract_code"], "C01");

    // 7. Live Fleet Map & End-of-Day Overdue Trip Reconciliation
    let (st, fleet_map) = send_json(
        &app,
        Method::GET,
        "/api/v1/dispatch/fleet-map?date=2026-12-07",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(fleet_map["data"]["vehicles"].as_array().unwrap().len(), 32);
    assert!(fleet_map["data"]["kpi"]["overdue_count"].as_i64().unwrap() >= 2);
    assert!(fleet_map["data"]["overdue_trips"].as_array().unwrap().len() >= 2);

    // Force-complete BK-491 (ONBOARD overdue from 2026-12-06) -> settles mileage & marks DONE
    let (st, res_491) = send_json(
        &app,
        Method::POST,
        "/api/v1/bookings/BK-491/resolve-status",
        Some(&admin_jwt),
        Some(json!({ "action": "COMPLETE", "gps_service_km": 78.0 })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(res_491["data"]["new_trip_step"], "DONE");

    // Batch Smart EOD Sweep closes remaining overdue unpicked bookings (e.g. BK-492 -> CANCELLED)
    let (st, sweep) = send_json(
        &app,
        Method::POST,
        "/api/v1/dispatch/reconcile-overdue",
        Some(&admin_jwt),
        Some(json!({ "date": "2026-12-07", "mode": "AUTO_SMART" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(sweep["data"]["cancelled_no_show_count"].as_i64().unwrap() >= 1);

    let (st, fleet_after) = send_json(
        &app,
        Method::GET,
        "/api/v1/dispatch/fleet-map?date=2026-12-07",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(fleet_after["data"]["kpi"]["overdue_count"], 0);
    harness.cleanup().await;
}

#[tokio::test]
async fn test_master_crud_mileage_csv_configs_and_app_versions_lifecycle() {
    let harness = setup_test_harness().await;
    let app = &harness.app;

    // 1. Health endpoint & System Configs
    let (st, health) = send_json(app, Method::GET, "/health", None, None).await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(health["ok"], true);

    let (_, admin_login) = send_json(
        app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    let admin_jwt = admin_login["data"]["token"].as_str().unwrap().to_string();

    let (st, cfgs) = send_json(app, Method::GET, "/api/v1/configs", Some(&admin_jwt), None).await;
    assert_eq!(st, StatusCode::OK);
    assert!(!cfgs["data"].as_array().unwrap().is_empty());

    // 2. Branch Master CRUD & Status Toggle
    let (st, new_br) = send_json(
        app,
        Method::POST,
        "/api/v1/branches",
        Some(&admin_jwt),
        Some(json!({
            "code": "BN",
            "name_vi": "Chi nhánh Bắc Ninh",
            "name_ja": "バクニン拠点",
            "name_en": "Bac Ninh Branch",
            "address": "KCN VSIP Bắc Ninh",
            "phone": "02223888999"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let br_id = new_br["data"]["id"].as_str().unwrap().to_string();

    let (st, _) = send_json(
        app,
        Method::PATCH,
        &format!("/api/v1/branches/{}/status", br_id),
        Some(&admin_jwt),
        Some(json!({ "status": "INACTIVE" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    // 3. Vehicle CRUD + Warmup
    let (st, new_veh) = send_json(
        app,
        Method::POST,
        "/api/v1/vehicles",
        Some(&admin_jwt),
        Some(json!({
            "branch_id": "HN",
            "plate_no": "30K-998.88",
            "model_name": "Toyota Alphard VIP",
            "seats": 7,
            "min_license": "B2",
            "current_odo_km": 12500
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let veh_id = new_veh["data"]["id"].as_str().unwrap().to_string();

    let (st, _) = send_json(
        app,
        Method::POST,
        &format!("/api/v1/vehicles/{}/warmup", veh_id),
        Some(&admin_jwt),
        Some(json!({ "scheduled_date": "2026-12-07" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    // 4. Contract Clone & New Fixed Contract Auto-Generate Monthly Bookings
    let (st, cloned_ct) = send_json(
        app,
        Method::POST,
        "/api/v1/contracts/C01/clone",
        Some(&admin_jwt),
        Some(json!({
            "paired_vehicle_id": veh_id,
            "start_date": "2027-01-01",
            "end_date": "2027-06-30"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(cloned_ct["data"]["contract_id"].as_str().is_some());
    assert!(cloned_ct["data"]["generated_count"].as_i64().unwrap_or(0) > 0);
    assert_eq!(cloned_ct["data"]["generated_month"], "2027-01");

    // Attempting to create another FIXED contract overlapping 2027-01..2027-06 on the same vehicle must fail -> 409 MSG-WEB-E01
    let (st_ov_ct, ov_ct_err) = send_json(
        app,
        Method::POST,
        "/api/v1/contracts",
        Some(&admin_jwt),
        Some(json!({
            "customer_profile_id": "CP-01",
            "name": "Hợp đồng cố định trùng xe",
            "rental_model": "FIXED",
            "start_date": "2027-02-01",
            "end_date": "2027-12-31",
            "operating_weekdays": ["mon", "wed", "fri"],
            "fixed_start_time": "08:00",
            "fixed_end_time": "17:00",
            "paired_driver_id": "D01",
            "paired_vehicle_id": veh_id,
            "daily_km_limit": 100,
            "excess_km_rate_vnd": 15000
        })),
    )
    .await;
    assert_eq!(st_ov_ct, StatusCode::CONFLICT);
    assert_eq!(ov_ct_err["code"], "MSG-WEB-E01");

    // Non-overlapping FIXED contract period (2027-07-01..2027-12-31) succeeds & auto-generates 2027-07 trips
    let (st, created_ct) = send_json(
        app,
        Method::POST,
        "/api/v1/contracts",
        Some(&admin_jwt),
        Some(json!({
            "customer_profile_id": "CP-01",
            "name": "Hợp đồng cố định tự sinh lịch tháng",
            "rental_model": "FIXED",
            "start_date": "2027-07-01",
            "end_date": "2027-12-31",
            "operating_weekdays": ["mon", "wed", "fri"],
            "fixed_start_time": "08:00",
            "fixed_end_time": "17:00",
            "paired_driver_id": "D01",
            "paired_vehicle_id": veh_id,
            "daily_km_limit": 100,
            "excess_km_rate_vnd": 15000
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(created_ct["data"]["generated_count"].as_i64().unwrap_or(0) >= 12);
    assert_eq!(created_ct["data"]["generated_month"], "2027-07");

    // 5. Mileage GPS Adjustment, Post-Settlement Lock & CSV Export
    let (st, adj_ok) = send_json(
        app,
        Method::PATCH,
        "/api/v1/mileage/settlements/ML-01/adjust",
        Some(&admin_jwt),
        Some(json!({
            "adjusted_km": 135.5,
            "adjust_reason": "Cộng bù 7.5km đường vòng cầu Nhật Tân"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(adj_ok["data"]["excess_km"].as_f64().unwrap(), 35.5);

    // Finalizing ML-01 locks further adjustments with 409 Conflict
    let (st, _) = send_json(
        app,
        Method::POST,
        "/api/v1/mileage/settlements/ML-01/settle",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    let (st, locked_adj) = send_json(
        app,
        Method::PATCH,
        "/api/v1/mileage/settlements/ML-01/adjust",
        Some(&admin_jwt),
        Some(json!({
            "adjusted_km": 140.0,
            "adjust_reason": "Sửa lại sau khi đã chốt"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(locked_adj["code"], "MSG-WEB-E01");

    let csv_req = Request::builder()
        .method(Method::GET)
        .uri("/api/v1/mileage/export.csv")
        .header("Authorization", format!("Bearer {}", admin_jwt))
        .body(Body::empty())
        .unwrap();
    let csv_resp = app.clone().oneshot(csv_req).await.unwrap();
    assert_eq!(csv_resp.status(), StatusCode::OK);
    let csv_bytes = csv_resp.into_body().collect().await.unwrap().to_bytes();
    let csv_text = String::from_utf8_lossy(&csv_bytes);
    assert!(csv_text.contains("SAKURA") || csv_text.contains("29LD-321.10"));

    // 6. App Versions Master CRUD & Mobile Version Check (optional + force_update)
    let (st, ver_check_cur) = send_json(
        app,
        Method::GET,
        "/api/v1/app-versions/check?app_code=CUSTOMER&platform=ANDROID&current_version=1.0.0&current_build=1",
        None,
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(ver_check_cur["data"]["has_update"], false);

    let (st, created_ver) = send_json(
        app,
        Method::POST,
        "/api/v1/app-versions",
        Some(&admin_jwt),
        Some(json!({
            "app_code": "CUSTOMER",
            "platform": "ANDROID",
            "version_name": "1.1.0",
            "build_number": 2,
            "min_supported_version": "1.1.0",
            "force_update": true,
            "status": "ACTIVE",
            "package_type": "APK",
            "bundle_id": "vn.nori.booking.customer",
            "file_name": "nori-booking-customer-v1.1.0.apk",
            "download_url": "/releases/android/nori-booking-customer-v1.1.0.apk",
            "release_notes_vi": "Bản cập nhật bắt buộc v1.1.0"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let created_ver_id = created_ver["data"]["id"].as_str().unwrap().to_string();

    let (st, ver_check_new) = send_json(
        app,
        Method::GET,
        "/api/v1/app-versions/check?app_code=CUSTOMER&platform=ANDROID&current_version=1.0.0&current_build=1",
        None,
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(ver_check_new["data"]["has_update"], true);
    assert_eq!(ver_check_new["data"]["force_update"], true);
    assert_eq!(ver_check_new["data"]["latest_version"], "1.1.0");

    let (st, _) = send_json(
        app,
        Method::PATCH,
        &format!("/api/v1/app-versions/{}/status", created_ver_id),
        Some(&admin_jwt),
        Some(json!({ "status": "ARCHIVED" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    harness.cleanup().await;
}

#[tokio::test]
async fn test_strict_anti_overlap_across_driver_vehicle_customer_pool_and_seed_dataset() {
    let harness = setup_test_harness().await;
    let app = &harness.app;

    let (_, admin_login) = send_json(
        app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    let admin_jwt = admin_login["data"]["token"].as_str().unwrap().to_string();

    // 1. Audit seeded dataset: ZERO driver overlaps, ZERO vehicle overlaps, ZERO customer/passenger overlaps!
    let (st_boot, boot) =
        send_json(app, Method::GET, "/api/v1/bootstrap", Some(&admin_jwt), None).await;
    assert_eq!(st_boot, StatusCode::OK);
    let bks = boot["data"]["bookings"].as_array().unwrap();
    let to_min = |t: &str| -> i32 {
        let mut sp = t.split(':');
        let h: i32 = sp.next().and_then(|x| x.parse().ok()).unwrap_or(0);
        let m: i32 = sp.next().and_then(|x| x.parse().ok()).unwrap_or(0);
        h * 60 + m
    };
    for i in 0..bks.len() {
        for j in (i + 1)..bks.len() {
            let a = &bks[i];
            let b = &bks[j];
            let a_st_code = a["status"].as_str().unwrap_or("");
            let b_st_code = b["status"].as_str().unwrap_or("");
            if matches!(a_st_code, "cancelled" | "rejected")
                || matches!(b_st_code, "cancelled" | "rejected")
                || a["monthlyOff"].as_bool().unwrap_or(false)
                || b["monthlyOff"].as_bool().unwrap_or(false)
            {
                continue;
            }
            let a_sd = a["date"].as_str().unwrap_or("");
            let a_ed = a["endDate"].as_str().filter(|s| !s.is_empty()).unwrap_or(a_sd);
            let b_sd = b["date"].as_str().unwrap_or("");
            let b_ed = b["endDate"].as_str().filter(|s| !s.is_empty()).unwrap_or(b_sd);
            if a_ed < b_sd || b_ed < a_sd {
                continue;
            }
            let a_s = to_min(a["start"].as_str().unwrap_or("00:00"));
            let a_e = to_min(a["end"].as_str().unwrap_or("00:00"));
            let b_s = to_min(b["start"].as_str().unwrap_or("00:00"));
            let b_e = to_min(b["end"].as_str().unwrap_or("00:00"));
            if !(a_s < b_e && a_e > b_s) {
                continue;
            }

            let a_active = matches!(a_st_code, "confirmed" | "sub_assigned" | "need_sub");
            let b_active = matches!(b_st_code, "confirmed" | "sub_assigned" | "need_sub");
            let a_drv = a["driverId"].as_str().unwrap_or("");
            let b_drv = b["driverId"].as_str().unwrap_or("");
            if a_active && b_active && !a_drv.is_empty() {
                assert_ne!(
                    a_drv, b_drv,
                    "Seed driver overlap between {} and {} on {}",
                    a["id"], b["id"], a_sd
                );
            }
            let a_veh = a["vehicleId"].as_str().unwrap_or("");
            let b_veh = b["vehicleId"].as_str().unwrap_or("");
            if a_active && b_active && !a_veh.is_empty() {
                assert_ne!(
                    a_veh, b_veh,
                    "Seed vehicle overlap between {} and {} on {}",
                    a["id"], b["id"], a_sd
                );
            }
            let a_uid = a["userId"].as_str().unwrap_or("");
            let b_uid = b["userId"].as_str().unwrap_or("");
            if !a_uid.is_empty() {
                assert_ne!(
                    a_uid, b_uid,
                    "Seed customer account overlap between {} and {} for user {}",
                    a["id"], b["id"], a_uid
                );
            }
        }
    }

    // 2. Customer Tanaka (U-C01) already has BK-101 (07:30-11:30 on 2026-12-07) -> self-booking at 09:00-10:30 fails with 409!
    let (_, tanaka_login) = send_json(
        app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0901234567", "password": "Nori@2026" })),
    )
    .await;
    let tanaka_jwt = tanaka_login["data"]["token"].as_str().unwrap().to_string();

    let (st_cus_ov, cus_ov_res) = send_json(
        app,
        Method::POST,
        "/api/v1/bookings/customer-request",
        Some(&tanaka_jwt),
        Some(json!({
            "start_date": "2026-12-07",
            "start_time": "09:00",
            "end_time": "10:30",
            "requested_seats": 5,
            "route_vi": "Đào Tấn → Lotte Center"
        })),
    )
    .await;
    assert_eq!(st_cus_ov, StatusCode::CONFLICT);
    assert_eq!(cus_ov_res["code"], "MSG-WEB-E01");

    // 3. Individual R05 Customer (Takahashi Mio, U-SP01) books 1st request OK, 2nd overlapping request is rejected!
    let (_, mio_login) = send_json(
        app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0988123456", "password": "Nori@2026" })),
    )
    .await;
    let mio_jwt = mio_login["data"]["token"].as_str().unwrap().to_string();

    let (st_mio_1, _) = send_json(
        app,
        Method::POST,
        "/api/v1/bookings/customer-request",
        Some(&mio_jwt),
        Some(json!({
            "start_date": "2026-12-20",
            "start_time": "09:00",
            "end_time": "12:00",
            "requested_seats": 7,
            "route_vi": "Đào Tấn → Sân bay Nội Bài"
        })),
    )
    .await;
    assert_eq!(st_mio_1, StatusCode::OK);

    let (st_mio_2, mio_2_err) = send_json(
        app,
        Method::POST,
        "/api/v1/bookings/customer-request",
        Some(&mio_jwt),
        Some(json!({
            "start_date": "2026-12-20",
            "start_time": "10:00",
            "end_time": "14:00",
            "requested_seats": 7,
            "route_vi": "Trùng giờ khách lẻ R05"
        })),
    )
    .await;
    assert_eq!(st_mio_2, StatusCode::CONFLICT);
    assert_eq!(mio_2_err["code"], "MSG-WEB-E01");

    // Admin trying to create another overlapping booking (even as DRAFT!) for Individual CP-04 on 2026-12-20 10:30-11:30 also fails!
    let (st_adm_ind_ov, _) = send_json(
        app,
        Method::POST,
        "/api/v1/bookings",
        Some(&admin_jwt),
        Some(json!({
            "customer_profile_id": "CP-04",
            "requester_account_id": "U-SP01",
            "passenger_name": "Takahashi Mio",
            "start_date": "2026-12-20",
            "start_time": "10:30",
            "end_time": "11:30",
            "save_as_draft": true,
            "route_vi": "Trùng nháp khách lẻ"
        })),
    )
    .await;
    assert_eq!(st_adm_ind_ov, StatusCode::CONFLICT);

    // 4. Monthly-Off Pool vehicle (V01 on 2026-12-16 via MO-02):
    //    - 1st pool spot booking (09:00-12:00) succeeds!
    //    - 2nd overlapping pool spot booking (10:00-13:00) MUST fail with 409!
    //    - Deleting MO-02 while V01 is actively serving that pool trip MUST fail with 409!
    let (st_pool_1, _) = send_json(
        app,
        Method::POST,
        "/api/v1/bookings",
        Some(&admin_jwt),
        Some(json!({
            "is_walk_in": true,
            "passenger_name": "Khách Pool Ca Sáng",
            "guest_phone": "0909998877",
            "start_date": "2026-12-16",
            "start_time": "09:00",
            "end_time": "12:00",
            "driver_id": "D01",
            "vehicle_id": "V01",
            "save_as_draft": false,
            "route_vi": "Khách sạn Melia → KCN Thăng Long"
        })),
    )
    .await;
    assert_eq!(st_pool_1, StatusCode::OK);

    let (st_pool_2, _) = send_json(
        app,
        Method::POST,
        "/api/v1/bookings",
        Some(&admin_jwt),
        Some(json!({
            "is_walk_in": true,
            "passenger_name": "Khách Pool Đè Giờ",
            "guest_phone": "0909998866",
            "start_date": "2026-12-16",
            "start_time": "10:00",
            "end_time": "13:00",
            "driver_id": "D01",
            "vehicle_id": "V01",
            "save_as_draft": false,
            "route_vi": "Lotte → Nội Bài"
        })),
    )
    .await;
    assert_eq!(st_pool_2, StatusCode::CONFLICT);

    let (st_del_mo, _) = send_json(
        app,
        Method::DELETE,
        "/api/v1/monthly-off/MO-02",
        Some(&admin_jwt),
        None,
    )
    .await;
    assert_eq!(st_del_mo, StatusCode::CONFLICT);

    harness.cleanup().await;
}

#[tokio::test]
async fn test_security_hardening_otp_jwt_rbac_ssrf_and_storage() {
    let _ = dotenvy::dotenv();
    let db_url = std::env::var("TEST_DATABASE_URL")
        .or_else(|_| std::env::var("DATABASE_URL_UNPOOLED"))
        .or_else(|_| std::env::var("DATABASE_URL"))
        .expect("DATABASE_URL must be set for PostgreSQL integration tests");
    let test_schema = format!("test_{}", uuid::Uuid::new_v4().simple());
    let mut state = init_state_with_schema(
        &db_url,
        Some(test_schema.clone()),
        "test-jwt-secret".to_string(),
        "2026-12-07".to_string(),
    )
    .await
    .expect("init isolated postgres schema state");

    // Simulate production AppState (is_test_schema = false) to verify OTP is NEVER leaked when SMTP is disabled
    state.is_test_schema = false;
    let prod_app = build_app(state.clone());

    // Ensure NORI_EXPOSE_DEV_OTP is not set during this assertion
    let prev_expose = std::env::var("NORI_EXPOSE_DEV_OTP").ok();
    std::env::remove_var("NORI_EXPOSE_DEV_OTP");

    // 1. Register a fresh Customer R05 and verify production OTP request does NOT leak dev_otp_preview / otp_preview
    let (st_reg, _) = send_json(
        &prod_app,
        Method::POST,
        "/api/v1/auth/customer/register",
        None,
        Some(json!({
            "register_type": "INDIVIDUAL",
            "full_name": "Security Audit Customer",
            "phone": "0988776655",
            "email": "sec.audit@nori-test.vn",
            "password": "SecUser2026",
            "confirm_password": "SecUser2026"
        })),
    )
    .await;
    assert_eq!(st_reg, StatusCode::OK);

    let (st_otp_prod, otp_prod_res) = send_json(
        &prod_app,
        Method::POST,
        "/api/v1/auth/otp/request",
        None,
        Some(json!({ "email": "admin@nori-car.vn", "purpose": "RESET_PW" })),
    )
    .await;
    assert_eq!(st_otp_prod, StatusCode::OK);
    assert!(
        otp_prod_res["data"]["dev_otp_preview"].is_null(),
        "Production mode MUST NOT leak dev_otp_preview when SMTP is disabled"
    );
    assert!(
        otp_prod_res["data"]["otp_preview"].is_null(),
        "Production mode MUST NOT leak otp_preview when SMTP is disabled"
    );

    if let Some(val) = prev_expose {
        std::env::set_var("NORI_EXPOSE_DEV_OTP", val);
    }

    // Re-enable test_schema flag for the remainder of the test so we can test OTP password reset revocation
    state.is_test_schema = true;
    let app = build_app(state);

    // 2. Login as Customer R05 & enroll FaceID -> obtain short-lived access_token & 30-day biometric_token
    let (st_cus, cus_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0988776655", "password": "SecUser2026" })),
    )
    .await;
    assert_eq!(st_cus, StatusCode::OK);
    let cus_access_tok = cus_login["data"]["token"].as_str().unwrap().to_string();

    let (st_enroll, enroll_res) = send_json(
        &app,
        Method::PATCH,
        "/api/v1/auth/settings",
        Some(&cus_access_tok),
        Some(json!({ "face_id_enabled": true })),
    )
    .await;
    assert_eq!(st_enroll, StatusCode::OK);
    let bio_tok = enroll_res["data"]["biometric_token"]
        .as_str()
        .expect("biometric token issued")
        .to_string();

    // 2a. Biometric token MUST be rejected as an API Authorization Bearer token (401)
    let (st_bio_as_api, _) = send_json(
        &app,
        Method::GET,
        "/api/v1/auth/me",
        Some(&bio_tok),
        None,
    )
    .await;
    assert_eq!(st_bio_as_api, StatusCode::UNAUTHORIZED);

    // 2b. Access token MUST be rejected when submitted as a FaceID biometric_token (401)
    let (st_access_as_bio, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({
            "identifier": "0988776655",
            "use_face_id": true,
            "biometric_token": cus_access_tok
        })),
    )
    .await;
    assert_eq!(st_access_as_bio, StatusCode::UNAUTHORIZED);

    // 2c. Genuine biometric_token succeeds for FaceID login
    let (st_bio_ok, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({
            "identifier": "0988776655",
            "use_face_id": true,
            "biometric_token": bio_tok
        })),
    )
    .await;
    assert_eq!(st_bio_ok, StatusCode::OK);

    // 3. Cross-role RBAC & Storage Metadata Redaction for non-admin Customer
    for restricted_uri in [
        "/api/v1/drivers",
        "/api/v1/drivers/D01",
        "/api/v1/vehicles",
        "/api/v1/vehicles/V01",
        "/api/v1/configs",
    ] {
        let (st_forbid, _) = send_json(&app, Method::GET, restricted_uri, Some(&cus_access_tok), None).await;
        assert_eq!(
            st_forbid,
            StatusCode::FORBIDDEN,
            "Customer token must be forbidden from {}",
            restricted_uri
        );
    }

    let (st_stor_cus, stor_cus) = send_json(
        &app,
        Method::GET,
        "/api/v1/chat/storage-status",
        Some(&cus_access_tok),
        None,
    )
    .await;
    assert_eq!(st_stor_cus, StatusCode::OK);
    assert!(stor_cus["data"]["s3_bucket"].is_null());
    assert!(stor_cus["data"]["s3_region"].is_null());

    // 4. Reset Customer password -> BOTH pre-reset access_token AND pre-reset biometric_token are immediately revoked!
    let (st_otp, otp_res) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/otp/request",
        None,
        Some(json!({ "email": "sec.audit@nori-test.vn", "purpose": "RESET_PW" })),
    )
    .await;
    assert_eq!(st_otp, StatusCode::OK);
    let otp_code = otp_res["data"]["dev_otp_preview"].as_str().unwrap();

    let (st_rst, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/password/reset",
        None,
        Some(json!({
            "email": "sec.audit@nori-test.vn",
            "otp_code": otp_code,
            "new_password": "NewSecUser2027",
            "confirm_password": "NewSecUser2027"
        })),
    )
    .await;
    assert_eq!(st_rst, StatusCode::OK);

    let (st_old_access, _) = send_json(
        &app,
        Method::GET,
        "/api/v1/auth/me",
        Some(&cus_access_tok),
        None,
    )
    .await;
    assert_eq!(
        st_old_access,
        StatusCode::UNAUTHORIZED,
        "Pre-reset access JWT must be immediately invalidated via pwd_fp mismatch"
    );

    let (st_old_bio, _) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({
            "identifier": "0988776655",
            "use_face_id": true,
            "biometric_token": bio_tok
        })),
    )
    .await;
    assert_eq!(
        st_old_bio,
        StatusCode::UNAUTHORIZED,
        "Pre-reset biometric JWT must be immediately invalidated via pwd_fp mismatch"
    );

    // 5. Admin SMTP SSRF & XSS URL validation
    let (_, admin_login) = send_json(
        &app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    let admin_jwt = admin_login["data"]["token"].as_str().unwrap();

    for ssrf_host in [
        "169.254.169.254",
        "metadata.google.internal",
        "10.0.0.15",
        "192.168.1.1",
        "0.0.0.0",
    ] {
        let (st_ssrf, _) = send_json(
            &app,
            Method::PUT,
            "/api/v1/emails/smtp-settings",
            Some(admin_jwt),
            Some(json!({
                "enabled": true,
                "provider_preset": "CUSTOM",
                "smtp_host": ssrf_host,
                "smtp_port": 587,
                "tls_mode": "STARTTLS",
                "from_name": "NORI",
                "from_email": "no-reply@nori-car.vn"
            })),
        )
        .await;
        assert_eq!(
            st_ssrf,
            StatusCode::BAD_REQUEST,
            "SSRF SMTP host {} must be rejected",
            ssrf_host
        );
    }

    // XSS scheme in mailpit_web_url must be rejected
    let (st_xss_url, _) = send_json(
        &app,
        Method::PUT,
        "/api/v1/emails/smtp-settings",
        Some(admin_jwt),
        Some(json!({
            "enabled": false,
            "provider_preset": "MAILPIT",
            "smtp_host": "127.0.0.1",
            "smtp_port": 1025,
            "tls_mode": "NONE",
            "from_name": "NORI",
            "from_email": "no-reply@nori-car.vn",
            "mailpit_web_url": "javascript:alert(document.domain)"
        })),
    )
    .await;
    assert_eq!(st_xss_url, StatusCode::BAD_REQUEST);

    let _ = drop_isolated_schema(&db_url, &test_schema).await;
}

#[tokio::test]
async fn test_customer_calendar_auto_syncs_to_driver_today_trips_and_blocks_driver_conflicts() {
    let harness = setup_test_harness().await;
    let app = &harness.app;

    // Login as Customer Tanaka Kenji (U-C01, paired to D01 / V01 on C01), Driver Hùng (D01), and Admin (R01)
    let (_, tanaka_login) = send_json(
        app,
        Method::POST,
        "/api/v1/auth/customer/login",
        None,
        Some(json!({ "identifier": "0901234567", "password": "Nori@2026" })),
    )
    .await;
    let tanaka_jwt = tanaka_login["data"]["token"].as_str().unwrap().to_string();

    let (_, drv_login) = send_json(
        app,
        Method::POST,
        "/api/v1/auth/driver/login",
        None,
        Some(json!({ "identifier": "0912345678", "password": "Nori@2026" })),
    )
    .await;
    let drv_jwt = drv_login["data"]["token"].as_str().unwrap().to_string();

    let (_, adm_login) = send_json(
        app,
        Method::POST,
        "/api/v1/auth/web/login",
        None,
        Some(json!({ "login_id": "ADMIN-01", "password": "Nori@2026" })),
    )
    .await;
    let admin_jwt = adm_login["data"]["token"].as_str().unwrap().to_string();

    // 1. Driver D01 already has BK-105 on 2026-12-07 (13:30-16:30).
    //    Tanaka trying to create a calendar schedule overlapping 14:00-15:30 MUST fail with 409 MSG-CUS-E01!
    let (st_drv_busy, drv_busy_res) = send_json(
        app,
        Method::POST,
        "/api/v1/calendar-schedules",
        Some(&tanaka_jwt),
        Some(json!({
            "dates": ["2026-12-07"],
            "start_time": "14:00",
            "end_time": "15:30",
            "title": "Họp trùng ca chiều tài xế",
            "route_text": "Đào Tấn -> Lotte Center"
        })),
    )
    .await;
    assert_eq!(st_drv_busy, StatusCode::CONFLICT);
    assert_eq!(drv_busy_res["code"], "MSG-CUS-E01");

    // 2. Tanaka creates a non-overlapping evening schedule today (2026-12-07, 18:00-21:30)
    //    -> succeeds AND immediately materializes an operational booking in Driver Hùng's Today trips!
    let (st_cal_ok, cal_ok_res) = send_json(
        app,
        Method::POST,
        "/api/v1/calendar-schedules",
        Some(&tanaka_jwt),
        Some(json!({
            "dates": ["2026-12-07"],
            "start_time": "18:00",
            "end_time": "21:30",
            "title": "Tiệc đối tác Lotte Center",
            "route_text": "KCN Thăng Long -> Lotte Center Hà Nội",
            "note": "Đón tại cổng chính nhà máy"
        })),
    )
    .await;
    assert_eq!(st_cal_ok, StatusCode::OK);
    let created_cal_id = cal_ok_res["data"]["created_ids"][0]
        .as_str()
        .unwrap()
        .to_string();

    // Driver Hùng's `/api/v1/driver/trips/today` immediately includes the 18:00-21:30 trip!
    let (st_drv_today, drv_today_res) = send_json(
        app,
        Method::GET,
        "/api/v1/driver/trips/today",
        Some(&drv_jwt),
        None,
    )
    .await;
    assert_eq!(st_drv_today, StatusCode::OK);
    let today_arr = drv_today_res["data"].as_array().unwrap();
    assert!(
        today_arr.iter().any(|t| t["start_time"] == "18:00"
            && t["end_time"] == "21:30"
            && t["passenger_name"] == "Tanaka Kenji"),
        "Newly created today customer schedule must appear in Driver's Today trips!"
    );

    // 2b. GET /api/v1/calendar-schedules returns driver_busy_slots (including BK-105 13:30-16:30)
    //     and blocks customer_request_booking from overlapping Tanaka's 18:00-21:30 schedule!
    let (st_cal_get, cal_get_res) = send_json(
        app,
        Method::GET,
        "/api/v1/calendar-schedules?from=2026-12-07&to=2026-12-07",
        Some(&tanaka_jwt),
        None,
    )
    .await;
    assert_eq!(st_cal_get, StatusCode::OK);
    let busy_slots = cal_get_res["data"]["driver_busy_slots"].as_array().unwrap();
    assert!(
        busy_slots
            .iter()
            .any(|s| s["date"] == "2026-12-07" && s["start_time"] == "13:30" && s["end_time"] == "16:30"),
        "driver_busy_slots must report D01's 13:30-16:30 busy slot for instant client-side validation!"
    );
    let linked_bk_id = cal_get_res["data"]["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|it| it["id"] == created_cal_id)
        .and_then(|it| it["linked_booking_id"].as_str())
        .expect("calendar schedule must expose linked_booking_id")
        .to_string();

    let (st_req_ov, req_ov_res) = send_json(
        app,
        Method::POST,
        "/api/v1/bookings/customer-request",
        Some(&tanaka_jwt),
        Some(json!({
            "start_date": "2026-12-07",
            "start_time": "19:00",
            "end_time": "20:30",
            "requested_seats": 5,
            "route_vi": "Lotte Center -> Đào Tấn"
        })),
    )
    .await;
    assert_eq!(st_req_ov, StatusCode::CONFLICT);
    assert_eq!(req_ov_res["code"], "MSG-WEB-E01");

    // 2c. Reverse sync: Admin editing the linked booking's time updates customer_calendar_schedules in lockstep!
    let (st_adm_upd, _) = send_json(
        app,
        Method::PUT,
        &format!("/api/v1/bookings/{}", linked_bk_id),
        Some(&admin_jwt),
        Some(json!({
            "customer_profile_id": "CP-01",
            "requester_account_id": "U-C01",
            "passenger_name": "Tanaka Kenji",
            "start_date": "2026-12-07",
            "end_date": "2026-12-07",
            "start_time": "18:15",
            "end_time": "21:45",
            "driver_id": "D01",
            "vehicle_id": "V01",
            "save_as_draft": false,
            "route_vi": "KCN Thăng Long -> Lotte Center Hà Nội"
        })),
    )
    .await;
    assert_eq!(st_adm_upd, StatusCode::OK);

    let (_, cal_after_adm_upd) = send_json(
        app,
        Method::GET,
        "/api/v1/calendar-schedules?from=2026-12-07&to=2026-12-07",
        Some(&tanaka_jwt),
        None,
    )
    .await;
    assert!(
        cal_after_adm_upd["data"]["items"]
            .as_array()
            .unwrap()
            .iter()
            .any(|it| it["id"] == created_cal_id && it["start_time"] == "18:15" && it["end_time"] == "21:45"),
        "Admin booking update must reverse-sync customer_calendar_schedules time!"
    );

    // 3. Updating the calendar schedule time to 18:30-22:00 updates Driver's Today operational booking in lockstep
    let (st_upd_cal, _) = send_json(
        app,
        Method::PUT,
        &format!("/api/v1/calendar-schedules/{}", created_cal_id),
        Some(&tanaka_jwt),
        Some(json!({
            "schedule_date": "2026-12-07",
            "start_time": "18:30",
            "end_time": "22:00",
            "title": "Tiệc đối tác Lotte Center (Đổi giờ)",
            "route_text": "KCN Thăng Long -> Lotte Center Hà Nội"
        })),
    )
    .await;
    assert_eq!(st_upd_cal, StatusCode::OK);

    let (_, drv_today_after_upd) = send_json(
        app,
        Method::GET,
        "/api/v1/driver/trips/today",
        Some(&drv_jwt),
        None,
    )
    .await;
    assert!(
        drv_today_after_upd["data"]
            .as_array()
            .unwrap()
            .iter()
            .any(|t| t["start_time"] == "18:30" && t["end_time"] == "22:00"),
        "Updated schedule time must reflect in Driver's Today operational booking!"
    );

    // 4. Deleting the calendar schedule cancels the linked operational booking from Driver's Today trips
    let (st_del_cal, _) = send_json(
        app,
        Method::DELETE,
        &format!("/api/v1/calendar-schedules/{}", created_cal_id),
        Some(&tanaka_jwt),
        None,
    )
    .await;
    assert_eq!(st_del_cal, StatusCode::OK);

    let (_, drv_today_after_del) = send_json(
        app,
        Method::GET,
        "/api/v1/driver/trips/today",
        Some(&drv_jwt),
        None,
    )
    .await;
    assert!(
        !drv_today_after_del["data"]
            .as_array()
            .unwrap()
            .iter()
            .any(|t| t["start_time"] == "18:30" && t["end_time"] == "22:00"),
        "Deleted customer schedule must cancel its operational booking from Driver's Today trips!"
    );

    // 5. Dedicated FIXED Contract Protection:
    //    On Thursday 2026-12-10 (Mon-Fri 07:30-17:30, NO Monthly-Off on C01), Admin trying to assign
    //    an unrelated walk-in customer onto Tanaka's dedicated D01/V01 MUST fail with 409 MSG-WEB-E01!
    let (st_fixed_guard, fixed_guard_res) = send_json(
        app,
        Method::POST,
        "/api/v1/bookings",
        Some(&admin_jwt),
        Some(json!({
            "is_walk_in": true,
            "passenger_name": "Khách Vãng Lai Chèn Xe Tháng",
            "guest_phone": "0909111222",
            "start_date": "2026-12-10",
            "start_time": "14:00",
            "end_time": "16:00",
            "driver_id": "D01",
            "vehicle_id": "V01",
            "save_as_draft": false,
            "route_vi": "Nội Bài → Khách sạn Daewoo"
        })),
    )
    .await;
    assert_eq!(st_fixed_guard, StatusCode::CONFLICT);
    assert_eq!(fixed_guard_res["code"], "MSG-WEB-E01");

    harness.cleanup().await;
}
