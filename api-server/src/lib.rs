#![recursion_limit = "256"]

use std::{env, str::FromStr, sync::Arc};

use axum::{
    body::Body,
    extract::DefaultBodyLimit,
    http::{header, HeaderValue, Method, Request},
    middleware::{self, Next},
    response::Response,
    routing::get,
    Json, Router,
};
use sqlx::postgres::{PgConnectOptions, PgPoolOptions};
use tokio::sync::broadcast;
use tower_http::{
    cors::{AllowOrigin, CorsLayer},
    trace::TraceLayer,
};

use crate::{
    domain::translation::NoriDictionaryTranslator,
    error::ApiError,
    seed::seed_demo_data_if_empty,
    state::{AppState, AuthRateLimiter, WsEvent},
};

pub use nori_core::{auth_guard, db, domain, error, messages, seed, seed_extended, state};
pub mod routes;
pub mod seed_operational;

struct NoriDayRolloverHook;

impl state::DayRolloverHook for NoriDayRolloverHook {
    fn on_new_live_day<'a>(
        &'a self,
        app_state: &'a AppState,
        today: &'a str,
        is_clean_seed: bool,
    ) -> std::pin::Pin<Box<dyn std::future::Future<Output = ()> + Send + 'a>> {
        Box::pin(async move {
            let _ = routes::contracts::ensure_fixed_contracts_rolling_2m(app_state, today).await;
            if is_clean_seed {
                let _ =
                    seed_operational::ensure_clean_demo_accounts_today(&app_state.db, today).await;
            } else {
                let _ =
                    seed_operational::ensure_dispatch_special_cases_showcase(&app_state.db, today)
                        .await;
            }
            let _ = routes::calendar::heal_unlinked_calendar_schedules(
                &app_state.db,
                today,
                !app_state.is_test_schema,
            )
            .await;
        })
    }
}

fn build_cors_layer() -> CorsLayer {
    let methods = [
        Method::GET,
        Method::POST,
        Method::PUT,
        Method::PATCH,
        Method::DELETE,
        Method::OPTIONS,
    ];
    let headers = [
        header::AUTHORIZATION,
        header::CONTENT_TYPE,
        header::ACCEPT,
        header::ORIGIN,
    ];

    if let Ok(raw) = env::var("CORS_ALLOWED_ORIGINS") {
        let parsed: Vec<HeaderValue> = raw
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty() && *s != "*")
            .filter_map(|s| HeaderValue::from_str(s).ok())
            .collect();
        if !parsed.is_empty() {
            return CorsLayer::new()
                .allow_origin(AllowOrigin::list(parsed))
                .allow_methods(methods)
                .allow_headers(headers);
        }
    }

    CorsLayer::new()
        .allow_origin(AllowOrigin::mirror_request())
        .allow_methods(methods)
        .allow_headers(headers)
}

async fn security_headers_middleware(req: Request<Body>, next: Next) -> Response {
    let path = req.uri().path().to_string();
    let mut res = next.run(req).await;
    let headers = res.headers_mut();
    headers.insert(
        header::X_CONTENT_TYPE_OPTIONS,
        HeaderValue::from_static("nosniff"),
    );
    headers.insert(header::X_FRAME_OPTIONS, HeaderValue::from_static("DENY"));
    headers.insert(
        header::REFERRER_POLICY,
        HeaderValue::from_static("strict-origin-when-cross-origin"),
    );
    headers.insert(
        "permissions-policy",
        HeaderValue::from_static("camera=(), microphone=(), payment=()"),
    );
    headers.insert(
        header::STRICT_TRANSPORT_SECURITY,
        HeaderValue::from_static("max-age=31536000; includeSubDomains"),
    );
    headers.insert(
        "x-permitted-cross-domain-policies",
        HeaderValue::from_static("none"),
    );
    headers.insert(
        "cross-origin-opener-policy",
        HeaderValue::from_static("same-origin"),
    );
    if path.starts_with("/api/v1/auth/") || path.starts_with("/api/v1/emails/") || path.starts_with("/api/v1/smtp-settings") {
        headers.insert(
            header::CACHE_CONTROL,
            HeaderValue::from_static("no-store, no-cache, must-revalidate"),
        );
    }
    res
}

async fn decrypt_display_pii_response_middleware(req: Request<Body>, next: Next) -> Response {
    let res = next.run(req).await;
    let is_json = res
        .headers()
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .map(|ct| ct.to_ascii_lowercase().contains("application/json"))
        .unwrap_or(false);
    if !is_json {
        return res;
    }

    let (mut parts, body) = res.into_parts();
    let Ok(bytes) = axum::body::to_bytes(body, 16 * 1024 * 1024).await else {
        return Response::from_parts(parts, Body::empty());
    };
    if !bytes.windows(7).any(|w| w == b"enc:v1:") {
        return Response::from_parts(parts, Body::from(bytes));
    }

    if let Ok(mut json_val) = serde_json::from_slice::<serde_json::Value>(&bytes) {
        domain::crypto_vault::decrypt_display_fields_in_json(&mut json_val);
        if let Ok(updated_bytes) = serde_json::to_vec(&json_val) {
            if let Ok(cl) = HeaderValue::from_str(&updated_bytes.len().to_string()) {
                parts.headers.insert(header::CONTENT_LENGTH, cl);
            } else {
                parts.headers.remove(header::CONTENT_LENGTH);
            }
            return Response::from_parts(parts, Body::from(updated_bytes));
        }
    }

    Response::from_parts(parts, Body::from(bytes))
}

pub fn build_app(state: AppState) -> Router {
    Router::new()
        .route("/health", get(health_check))
        .merge(routes::app_versions::releases_router())
        .nest("/api/v1", routes::api_v1_router())
        // Security: 2 MB default payload cap prevents OOM DoS on JSON endpoints;
        // large upload routes (/chat/rooms/{id}/attachments & /app-versions/upload) declare explicit higher caps.
        .layer(DefaultBodyLimit::max(2 * 1024 * 1024))
        .layer(middleware::from_fn(decrypt_display_pii_response_middleware))
        .layer(middleware::from_fn(security_headers_middleware))
        .layer(build_cors_layer())
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}

async fn health_check() -> Json<serde_json::Value> {
    Json(serde_json::json!({
        "ok": true,
        "service": "nori-api-server",
        "version": "0.2.0",
        "database": "postgresql (Neon Lakebase Postgres)",
        "spec_coverage": "53/53 tabs, 36 functional screens, 12 business rules"
    }))
}

pub async fn init_state_with_db_url(
    database_url: &str,
    jwt_secret: String,
    demo_today: String,
) -> Result<AppState, ApiError> {
    init_state_with_schema(database_url, None, jwt_secret, demo_today).await
}

pub async fn init_state_with_schema(
    database_url: &str,
    isolated_schema: Option<String>,
    jwt_secret: String,
    demo_today: String,
) -> Result<AppState, ApiError> {
    domain::crypto_vault::init_crypto_vault(&jwt_secret);

    // Statement cache capacity 0 ensures 100% compatibility with Neon PgBouncer (-pooler)
    let mut opts = PgConnectOptions::from_str(database_url)
        .map_err(ApiError::internal)?
        .statement_cache_capacity(0);

    if let Some(ref schema_name) = isolated_schema {
        let safe_schema: String = schema_name
            .chars()
            .filter(|c| c.is_ascii_alphanumeric() || *c == '_')
            .collect();
        let bootstrap_pool = PgPoolOptions::new()
            .max_connections(1)
            .connect_with(opts.clone())
            .await?;
        let create_schema_sql = format!("CREATE SCHEMA IF NOT EXISTS \"{}\"", safe_schema);
        sqlx::raw_sql(&create_schema_sql)
            .execute(&bootstrap_pool)
            .await?;
        bootstrap_pool.close().await;
        opts = opts.options([("search_path", safe_schema.as_str())]);
    }

    // Run DDL migrations on a short-lived 1-connection pool and DISCARD PLANS before opening the runtime pool
    let migration_pool = PgPoolOptions::new()
        .max_connections(1)
        .connect_with(opts.clone())
        .await?;
    let schema_sql = include_str!("../migrations_postgres/0001_init_postgres.sql");
    sqlx::raw_sql(schema_sql).execute(&migration_pool).await?;
    domain::crypto_vault::ensure_crypto_vault_schema(&migration_pool).await?;
    let _ = sqlx::raw_sql("DISCARD PLANS").execute(&migration_pool).await;
    migration_pool.close().await;

    let max_conns = if isolated_schema.is_some() { 2 } else { 18 };
    let pool = PgPoolOptions::new()
        .max_connections(max_conns)
        .connect_with(opts)
        .await?;

    seed_demo_data_if_empty(&pool).await?;
    domain::email_templates::ensure_default_smtp_settings(&pool, isolated_schema.is_none()).await?;
    routes::app_versions::ensure_default_app_versions(&pool, isolated_schema.is_none()).await?;
    let is_clean_op_seed =
        isolated_schema.is_none() && seed_operational::is_clean_operational_seed_active(&pool).await;
    if !is_clean_op_seed {
        seed_extended::ensure_extended_test_dataset(&pool).await?;
    }
    domain::compact_ids::heal_oversized_entity_ids(&pool).await?;

    // Ensure Lê Thu Trang has her own independent account (U-TRANG01, <= 12 chars) in SAKURA-VN (CP-01)
    // and separate any historical/seeded Lê Thu Trang bookings away from U-C01 / U-C05.
    let has_trang_acc: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM accounts WHERE id = 'U-TRANG01'",
    )
    .fetch_one(&pool)
    .await
    .unwrap_or(0);
    if has_trang_acc == 0 {
        if let Ok(trang_pw_hash) = domain::validation::hash_password("Nori@2026") {
            let _ = crate::db::query(
                "INSERT INTO accounts (
                    id, role, login_id, phone, email, password_hash, full_name,
                    branch_id, customer_profile_id, admin_title,
                    dept_vi, dept_ja, dept_en, ui_lang, face_id_enabled, status
                 ) VALUES (
                    'U-TRANG01', 'R04', NULL, '0905112233', 'trang.le@sakura-vn.co.jp', ?, 'Lê Thu Trang',
                    'BR-01', 'CP-01', '',
                    'Phòng Kỹ thuật', '技術部', 'Engineering Department', 'vi', 1, 'ACTIVE'
                 ) ON CONFLICT (id) DO NOTHING",
            )
            .bind(&trang_pw_hash)
            .execute(&pool)
            .await;
        }
    }
    if !is_clean_op_seed {
        let _ = crate::db::query(
            "UPDATE bookings
             SET requester_account_id = 'U-TRANG01',
                 guest_phone = '0905112233',
                 guest_email = 'trang.le@sakura-vn.co.jp'
             WHERE LOWER(TRIM(passenger_name)) = 'lê thu trang'
               AND COALESCE(requester_account_id, '') IN ('', 'U-C01', 'U-C05', 'U-SAKURA-TRANG')",
        )
        .execute(&pool)
        .await;

        let _ = crate::db::query(
            "UPDATE chat_rooms
             SET customer_account_id = 'U-TRANG01',
                 customer_label = 'Lê Thu Trang'
             WHERE booking_id IN (
                 SELECT id FROM bookings WHERE requester_account_id = 'U-TRANG01'
             )",
        )
        .execute(&pool)
        .await;
    }

    let is_live_mode = demo_today.trim().is_empty() || demo_today.trim().eq_ignore_ascii_case("LIVE");
    let initial_seeded_date = if is_live_mode && isolated_schema.is_none() {
        let live_today = state::live_vietnam_today_iso();
        if !is_clean_op_seed {
            seed_extended::ensure_live_today_operational_data(&pool, &live_today).await?;
        }
        let _ = crate::db::query(
            "UPDATE bookings
             SET requester_account_id = 'U-TRANG01',
                 guest_phone = '0905112233',
                 guest_email = 'trang.le@sakura-vn.co.jp'
             WHERE LOWER(TRIM(passenger_name)) = 'lê thu trang'
               AND COALESCE(requester_account_id, '') IN ('', 'U-C01', 'U-C05', 'U-SAKURA-TRANG')",
        )
        .execute(&pool)
        .await;
        let _ = routes::calendar::heal_unlinked_calendar_schedules(&pool, &live_today, true).await;
        routes::operations::ensure_operational_checkins_and_morning_alerts(&pool, &live_today)
            .await?;
        if !is_clean_op_seed {
            let _ = routes::billing_reports::ensure_live_billing_reference_seed(&pool).await;
            let _ = routes::billing_reports::ensure_nguyen_van_hung_multi_trip_demo(&pool, &live_today)
                .await;
        }
        let _ = routes::contracts::heal_orphaned_fixed_contract_drafts(&pool).await;
        let _ = routes::chat::consolidate_chat_rooms_by_participants(&pool).await;
        live_today
    } else {
        let _ = routes::chat::consolidate_chat_rooms_by_participants(&pool).await;
        String::new()
    };

    let _ = sqlx::query(
        "UPDATE bookings b
         SET guest_phone = COALESCE(
             NULLIF((SELECT a.phone FROM accounts a WHERE a.id = b.requester_account_id LIMIT 1), ''),
             NULLIF((SELECT cp.phone FROM customer_profiles cp WHERE cp.id = b.customer_profile_id LIMIT 1), ''),
             NULLIF((SELECT cp2.phone FROM contracts ct JOIN customer_profiles cp2 ON cp2.id = ct.customer_profile_id WHERE ct.id = b.contract_id LIMIT 1), ''),
             b.guest_phone
         )
         WHERE COALESCE(b.guest_phone, '') = ''",
    )
    .execute(&pool)
    .await;

    domain::crypto_vault::migrate_sensitive_data_at_rest(&pool).await?;

    let jwt_access_expires_minutes: i64 = env::var("JWT_ACCESS_EXPIRES_MINUTES")
        .ok()
        .and_then(|v| v.parse().ok())
        .filter(|m: &i64| *m > 0)
        .unwrap_or(60);
    let jwt_refresh_expires_days: i64 = env::var("JWT_REFRESH_EXPIRES_DAYS")
        .ok()
        .and_then(|v| v.parse().ok())
        .filter(|d: &i64| *d > 0)
        .unwrap_or(30);

    let (ws_tx, _) = broadcast::channel::<WsEvent>(256);
    let translator: Arc<dyn domain::translation::TranslationAdapter> =
        Arc::new(NoriDictionaryTranslator);
    if isolated_schema.is_none() {
        let heal_pool = pool.clone();
        let heal_tr = translator.clone();
        tokio::spawn(async move {
            let _ = domain::translation::heal_placeholder_chat_translations(
                &heal_pool,
                heal_tr.as_ref(),
            )
            .await;
        });
    }

    let is_test_schema = isolated_schema.is_some();
    let app_state = AppState {
        db: pool,
        jwt_secret,
        jwt_expires_hours: (jwt_access_expires_minutes / 60).max(1),
        jwt_access_expires_minutes,
        jwt_refresh_expires_days,
        demo_today,
        is_test_schema,
        last_live_seeded_date: Arc::new(std::sync::Mutex::new(initial_seeded_date)),
        ensured_fixed_months: Arc::new(std::sync::Mutex::new(std::collections::HashSet::new())),
        schedule_mutation_lock: Arc::new(tokio::sync::Mutex::new(())),
        ws_tx,
        translator,
        rate_limiter: AuthRateLimiter::default(),
        day_rollover_hook: Some(Arc::new(NoriDayRolloverHook)),
    };

    if isolated_schema.is_none() {
        let boot_today = app_state.today_iso();
        let _ = routes::contracts::ensure_fixed_contracts_rolling_2m(&app_state, &boot_today).await;
        if is_clean_op_seed {
            let _ = seed_operational::ensure_clean_demo_accounts_today(&app_state.db, &boot_today).await;
        } else if is_live_mode {
            let _ = seed_operational::ensure_dispatch_special_cases_showcase(&app_state.db, &boot_today).await;
        }
        routes::operations::spawn_morning_noshow_scheduler(app_state.clone());
        domain::s3_storage::spawn_chat_attachment_retention_cleaner(app_state.db.clone());
    }

    Ok(app_state)
}

pub async fn drop_isolated_schema(database_url: &str, schema_name: &str) -> Result<(), ApiError> {
    let safe_schema: String = schema_name
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_')
        .collect();
    let opts = PgConnectOptions::from_str(database_url)
        .map_err(ApiError::internal)?
        .statement_cache_capacity(0);
    let pool = PgPoolOptions::new()
        .max_connections(1)
        .connect_with(opts)
        .await?;
    let drop_sql = format!("DROP SCHEMA IF EXISTS \"{}\" CASCADE", safe_schema);
    sqlx::raw_sql(&drop_sql).execute(&pool).await?;
    pool.close().await;
    Ok(())
}
