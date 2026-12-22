use axum::{
    body::Bytes,
    extract::{DefaultBodyLimit, Path, Query, State},
    http::{header, HeaderMap, StatusCode},
    response::IntoResponse,
    routing::{get, patch, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use sqlx::{Postgres, QueryBuilder, Row, PgPool};
use uuid::Uuid;

use crate::{
    auth_guard::AuthUser,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/app-versions", get(list_app_versions).post(create_app_version))
        .route("/app-versions/batch-delete", post(batch_delete_app_versions))
        .route("/app-versions/check", get(check_mobile_version))
        .route(
            "/app-versions/upload",
            post(upload_release_package).layer(DefaultBodyLimit::max(300 * 1024 * 1024)),
        )
        .route(
            "/app-versions/{id}",
            get(get_app_version)
                .put(update_app_version)
                .delete(delete_app_version),
        )
        .route("/app-versions/{id}/status", patch(patch_app_version_status))
}

pub fn releases_router() -> Router<AppState> {
    Router::new().route("/releases/{platform}/{file_name}", get(download_release_file))
}

pub async fn ensure_default_app_versions(
    pool: &PgPool,
    sync_disk_binaries: bool,
) -> Result<(), ApiError> {
    let count: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM app_versions")
        .fetch_one(pool)
        .await?;
    if count == 0 {
        let defaults = [
            (
                "VER-CUS-AND-100",
                "CUSTOMER",
                "ANDROID",
                "1.0.0",
                1_i64,
                "1.0.0",
                0_i64,
                "ACTIVE",
                "APK",
                "vn.nori.booking.customer",
                "nori-booking-customer-v1.0.0.apk",
                "/releases/android/nori-booking-customer-v1.0.0.apk",
                "",
                "https://play.google.com/store/apps/details?id=vn.nori.booking.customer",
                "Phát hành chính thức NORI Booking v1.0.0 (Android APK): Đặt xe, theo dõi bản đồ lộ trình OSM/OSRM trực tiếp, báo nghỉ xe tháng và Chat dịch tự động 3 bên.",
                "NORI Booking v1.0.0 正式リリース（Android APK）：配車予約、リアルタイムOSM/OSRMルート地図、月極運休連絡、3者自動翻訳チャット。",
                "Official NORI Booking v1.0.0 release (Android APK): Trip booking, live OSM/OSRM street map tracking, monthly-off calendar, and 3-party translated chat.",
            ),
            (
                "VER-CUS-IOS-100",
                "CUSTOMER",
                "IOS",
                "1.0.0",
                1_i64,
                "1.0.0",
                0_i64,
                "ACTIVE",
                "IPA",
                "vn.nori.booking.customer",
                "nori-booking-customer-v1.0.0.ipa",
                "/releases/ios/nori-booking-customer-v1.0.0.ipa",
                "/releases/ios/nori-booking-customer-v1.0.0.plist",
                "https://apps.apple.com/vn/app/nori-booking/id6739001001",
                "Gói cài đặt iOS (.ipa + OTA Manifest) cho NORI Booking v1.0.0: Đầy đủ bộ AppIcon mới, bản đồ lộ trình trực tiếp và đăng nhập Face ID.",
                "NORI Booking v1.0.0 iOS配布パッケージ（.ipa + OTA Manifest）：新アプリアイコン、リアルタイムルート地図、Face IDログイン対応。",
                "iOS Enterprise/Ad-Hoc package (.ipa + OTA Manifest) for NORI Booking v1.0.0 with new brand icon, live route map, and Face ID login.",
            ),
            (
                "VER-DRV-AND-100",
                "DRIVER",
                "ANDROID",
                "1.0.0",
                1_i64,
                "1.0.0",
                0_i64,
                "ACTIVE",
                "APK",
                "vn.nori.partner.driver",
                "nori-partner-driver-v1.0.0.apk",
                "/releases/android/nori-partner-driver-v1.0.0.apk",
                "",
                "https://play.google.com/store/apps/details?id=vn.nori.partner.driver",
                "Phát hành chính thức NORI Partner v1.0.0 (Android APK): Nhận ca chạy nối chuyến, xác nhận 3 bước 1 chiều, bản đồ dẫn đường GPS và đo Km tự động.",
                "NORI Partner v1.0.0 正式リリース（Android APK）：連続運行、3段階ステータス確認、GPSルートナビ、自動距離計測。",
                "Official NORI Partner v1.0.0 release (Android APK): Multi-leg dispatch, 1-way 3-step workflow, turn-by-turn GPS route map, and auto-GPS mileage.",
            ),
            (
                "VER-DRV-IOS-100",
                "DRIVER",
                "IOS",
                "1.0.0",
                1_i64,
                "1.0.0",
                0_i64,
                "ACTIVE",
                "IPA",
                "vn.nori.partner.driver",
                "nori-partner-driver-v1.0.0.ipa",
                "/releases/ios/nori-partner-driver-v1.0.0.ipa",
                "/releases/ios/nori-partner-driver-v1.0.0.plist",
                "https://apps.apple.com/vn/app/nori-partner/id6739001002",
                "Gói cài đặt iOS (.ipa + OTA Manifest) cho NORI Partner v1.0.0: Giao diện Teal chuẩn tài xế, bản đồ dẫn đường OSRM và Chat dịch tự động.",
                "NORI Partner v1.0.0 iOS配布パッケージ（.ipa + OTA Manifest）：運転手専用ティールUI、OSRMルートナビ、自動翻訳チャット。",
                "iOS Enterprise/Ad-Hoc package (.ipa + OTA Manifest) for NORI Partner v1.0.0: Chauffeur Teal UI, OSRM route navigation, and translated chat.",
            ),
        ];

        for d in defaults {
            let disk_path = format!("releases/{}/{}", d.2.to_lowercase(), d.10);
            let (fsize, fhash) = inspect_disk_file(&disk_path);
            crate::db::query(
                "INSERT INTO app_versions (
                    id, app_code, platform, version_name, build_number, min_supported_version,
                    force_update, status, package_type, bundle_id, file_name, file_size_bytes,
                    checksum_sha256, download_url, ota_manifest_url, store_url,
                    release_notes_vi, release_notes_ja, release_notes_en, released_by
                 ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'ADMIN-01')
                 ON CONFLICT DO NOTHING",
            )
            .bind(d.0)
            .bind(d.1)
            .bind(d.2)
            .bind(d.3)
            .bind(d.4)
            .bind(d.5)
            .bind(d.6)
            .bind(d.7)
            .bind(d.8)
            .bind(d.9)
            .bind(d.10)
            .bind(fsize)
            .bind(fhash)
            .bind(d.11)
            .bind(d.12)
            .bind(d.13)
            .bind(d.14)
            .bind(d.15)
            .bind(d.16)
            .execute(pool)
            .await?;
        }
    }

    // Sync any local release binaries present on disk into PostgreSQL chunk storage
    // so cloud instances (e.g. Render ephemeral containers) can always serve them.
    if sync_disk_binaries {
        sync_local_releases_to_db(pool).await?;
    }

    Ok(())
}

const RELEASE_CHUNK_BYTES: usize = 2 * 1024 * 1024;

pub async fn persist_release_blob(
    pool: &PgPool,
    platform: &str,
    file_name: &str,
    bytes: &[u8],
    sha256_hex: &str,
) -> Result<(), ApiError> {
    let total_bytes = bytes.len() as i64;
    let expected_chunks = bytes.chunks(RELEASE_CHUNK_BYTES).count() as i64;

    let existing = crate::db::query(
        "SELECT total_bytes, checksum_sha256 FROM app_release_blobs WHERE platform = ? AND file_name = ?",
    )
    .bind(platform)
    .bind(file_name)
    .fetch_optional(pool)
    .await?;

    if let Some(row) = existing {
        let db_size: i64 = row.get("total_bytes");
        let db_hash: String = row.get("checksum_sha256");
        if db_size == total_bytes && db_hash == sha256_hex {
            let chunk_cnt: i64 = crate::db::query_scalar(
                "SELECT COUNT(*) FROM app_release_chunks WHERE platform = ? AND file_name = ?",
            )
            .bind(platform)
            .bind(file_name)
            .fetch_one(pool)
            .await?;
            if chunk_cnt == expected_chunks {
                return Ok(());
            }
        }
    }

    crate::db::query(
        "INSERT INTO app_release_blobs (platform, file_name, total_bytes, checksum_sha256, updated_at)
         VALUES (?, ?, ?, ?, TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'))
         ON CONFLICT (platform, file_name) DO UPDATE SET
           total_bytes = EXCLUDED.total_bytes,
           checksum_sha256 = EXCLUDED.checksum_sha256,
           updated_at = EXCLUDED.updated_at",
    )
    .bind(platform)
    .bind(file_name)
    .bind(total_bytes)
    .bind(sha256_hex)
    .execute(pool)
    .await?;

    crate::db::query("DELETE FROM app_release_chunks WHERE platform = ? AND file_name = ?")
        .bind(platform)
        .bind(file_name)
        .execute(pool)
        .await?;

    for (idx, chunk) in bytes.chunks(RELEASE_CHUNK_BYTES).enumerate() {
        crate::db::query(
            "INSERT INTO app_release_chunks (platform, file_name, chunk_index, chunk_data)
             VALUES (?, ?, ?, ?)",
        )
        .bind(platform)
        .bind(file_name)
        .bind(idx as i64)
        .bind(chunk)
        .execute(pool)
        .await?;
    }

    tracing::info!(
        "Synced release binary {}/{} ({} bytes, {} chunks) to PostgreSQL",
        platform,
        file_name,
        total_bytes,
        expected_chunks
    );
    Ok(())
}

async fn load_release_blob(
    pool: &PgPool,
    platform: &str,
    file_name: &str,
) -> Result<Option<Vec<u8>>, ApiError> {
    let total_opt: Option<i64> = crate::db::query_scalar(
        "SELECT total_bytes FROM app_release_blobs WHERE platform = ? AND file_name = ?",
    )
    .bind(platform)
    .bind(file_name)
    .fetch_optional(pool)
    .await?;

    let Some(total_bytes) = total_opt else {
        return Ok(None);
    };

    let rows = crate::db::query(
        "SELECT chunk_data FROM app_release_chunks
         WHERE platform = ? AND file_name = ?
         ORDER BY chunk_index ASC",
    )
    .bind(platform)
    .bind(file_name)
    .fetch_all(pool)
    .await?;

    if rows.is_empty() && total_bytes > 0 {
        return Ok(None);
    }

    let mut out = Vec::with_capacity(total_bytes.max(0) as usize);
    for r in rows {
        let part: Vec<u8> = r.get("chunk_data");
        out.extend_from_slice(&part);
    }
    Ok(Some(out))
}

async fn sync_local_releases_to_db(pool: &PgPool) -> Result<(), ApiError> {
    for plat in ["android", "ios"] {
        let dir = format!("releases/{}", plat);
        let Ok(entries) = std::fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let fname = entry.file_name().to_string_lossy().to_string();
            if fname.starts_with('.') || fname.is_empty() {
                continue;
            }
            let Ok(bytes) = std::fs::read(entry.path()) else {
                continue;
            };
            if bytes.is_empty() {
                continue;
            }
            let mut hasher = Sha256::new();
            hasher.update(&bytes);
            let sha_hex = format!("{:x}", hasher.finalize());
            let sz = bytes.len() as i64;

            persist_release_blob(pool, plat, &fname, &bytes, &sha_hex).await?;

            if !fname.to_lowercase().ends_with(".plist") {
                crate::db::query(
                    "UPDATE app_versions
                     SET file_size_bytes = ?, checksum_sha256 = ?
                     WHERE UPPER(platform) = ? AND file_name = ?
                       AND (file_size_bytes != ? OR checksum_sha256 != ?)",
                )
                .bind(sz)
                .bind(&sha_hex)
                .bind(plat.to_uppercase())
                .bind(&fname)
                .bind(sz)
                .bind(&sha_hex)
                .execute(pool)
                .await?;
            }
        }
    }
    Ok(())
}

fn inspect_disk_file(rel_path: &str) -> (i64, String) {
    if let Ok(bytes) = std::fs::read(rel_path) {
        let mut hasher = Sha256::new();
        hasher.update(&bytes);
        let hex = format!("{:x}", hasher.finalize());
        return (bytes.len() as i64, hex);
    }
    (0, String::new())
}

#[derive(Deserialize)]
pub struct AppVersionListQuery {
    pub app_code: Option<String>,
    pub platform: Option<String>,
    pub status: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize)]
pub struct AppVersionDto {
    pub id: String,
    pub app_code: String,
    pub platform: String,
    pub version_name: String,
    pub build_number: i64,
    pub min_supported_version: String,
    pub force_update: bool,
    pub status: String,
    pub package_type: String,
    pub bundle_id: String,
    pub file_name: String,
    pub file_size_bytes: i64,
    pub checksum_sha256: String,
    pub download_url: String,
    pub ota_manifest_url: String,
    pub store_url: String,
    pub release_notes_vi: String,
    pub release_notes_ja: String,
    pub release_notes_en: String,
    pub released_by: String,
    pub released_at: String,
}

fn map_version_row(r: sqlx::postgres::PgRow) -> AppVersionDto {
    let platform: String = r.get("platform");
    let fname: String = r.get("file_name");
    let mut fsize: i64 = r.get("file_size_bytes");
    let mut fhash: String = r.get("checksum_sha256");
    if fsize == 0 && !fname.is_empty() {
        let rel = format!("releases/{}/{}", platform.to_lowercase(), fname);
        let (disk_sz, disk_hash) = inspect_disk_file(&rel);
        if disk_sz > 0 {
            fsize = disk_sz;
            fhash = disk_hash;
        }
    }

    AppVersionDto {
        id: r.get("id"),
        app_code: r.get("app_code"),
        platform,
        version_name: r.get("version_name"),
        build_number: r.get("build_number"),
        min_supported_version: r.get("min_supported_version"),
        force_update: r.get::<i64, _>("force_update") != 0,
        status: r.get::<String, _>("status").to_lowercase(),
        package_type: r.get("package_type"),
        bundle_id: r.get("bundle_id"),
        file_name: fname,
        file_size_bytes: fsize,
        checksum_sha256: fhash,
        download_url: r.get("download_url"),
        ota_manifest_url: r.get("ota_manifest_url"),
        store_url: r.get("store_url"),
        release_notes_vi: r.get("release_notes_vi"),
        release_notes_ja: r.get("release_notes_ja"),
        release_notes_en: r.get("release_notes_en"),
        released_by: r.get("released_by"),
        released_at: r.get("released_at"),
    }
}

fn parse_semver_tuple(v: &str) -> (i64, i64, i64) {
    let clean = v.trim().trim_start_matches(['v', 'V']);
    let base = clean.split(['+', '-']).next().unwrap_or(clean);
    let mut parts = base.split('.').map(|s| s.parse::<i64>().unwrap_or(0));
    (
        parts.next().unwrap_or(0),
        parts.next().unwrap_or(0),
        parts.next().unwrap_or(0),
    )
}

fn is_valid_semver(v: &str) -> bool {
    let clean = v.trim();
    if clean.is_empty() {
        return false;
    }
    let parts: Vec<&str> = clean.split('.').collect();
    parts.len() == 3 && parts.iter().all(|p| !p.is_empty() && p.chars().all(|c| c.is_ascii_digit()))
}

async fn latest_active_label(pool: &PgPool, app_code: &str, platform: &str) -> Option<String> {
    let rows = crate::db::query(
        "SELECT version_name, build_number FROM app_versions
         WHERE app_code = ? AND platform = ? AND status = 'ACTIVE'",
    )
    .bind(app_code)
    .bind(platform)
    .fetch_all(pool)
    .await
    .ok()?;

    rows.into_iter()
        .max_by_key(|r| {
            let vn: String = r.get("version_name");
            let bn: i64 = r.get("build_number");
            (parse_semver_tuple(&vn), bn)
        })
        .map(|r| {
            format!(
                "v{} ({})",
                r.get::<String, _>("version_name"),
                r.get::<i64, _>("build_number")
            )
        })
}

async fn list_app_versions(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<AppVersionListQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;

    let app_filter = q
        .app_code
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("all"))
        .map(str::to_uppercase);
    let plat_filter = q
        .platform
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("all"))
        .map(str::to_uppercase);
    let st_filter = q
        .status
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("all"))
        .map(str::to_uppercase);
    let kw = q
        .q
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_lowercase);

    let mut count_qb: QueryBuilder<Postgres> =
        QueryBuilder::new("SELECT COUNT(*) FROM app_versions WHERE 1=1");
    let mut data_qb: QueryBuilder<Postgres> =
        QueryBuilder::new("SELECT * FROM app_versions WHERE 1=1");

    for qb in [&mut count_qb, &mut data_qb] {
        if let Some(ref ac) = app_filter {
            qb.push(" AND app_code = ").push_bind(ac.clone());
        }
        if let Some(ref pf) = plat_filter {
            qb.push(" AND platform = ").push_bind(pf.clone());
        }
        if let Some(ref sf) = st_filter {
            qb.push(" AND status = ").push_bind(sf.clone());
        }
        if let Some(ref k) = kw {
            let pat = format!("%{}%", k);
            qb.push(" AND (LOWER(version_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(file_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(bundle_id) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(release_notes_vi) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(release_notes_en) LIKE ")
                .push_bind(pat)
                .push(")");
        }
    }

    let total: i64 = count_qb.build_query_scalar().fetch_one(&state.db).await?;
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 100);
    let offset = (page - 1) * per_page;

    data_qb
        .push(" ORDER BY CASE status WHEN 'ACTIVE' THEN 0 WHEN 'DRAFT' THEN 1 ELSE 2 END, build_number DESC, released_at DESC LIMIT ")
        .push_bind(per_page)
        .push(" OFFSET ")
        .push_bind(offset);

    let rows = data_qb.build().fetch_all(&state.db).await?;
    let items: Vec<AppVersionDto> = rows.into_iter().map(map_version_row).collect();

    let total_all: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM app_versions")
        .fetch_one(&state.db)
        .await?;
    let active_count: i64 =
        crate::db::query_scalar("SELECT COUNT(*) FROM app_versions WHERE status = 'ACTIVE'")
            .fetch_one(&state.db)
            .await?;
    let force_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM app_versions WHERE status = 'ACTIVE' AND force_update = 1",
    )
    .fetch_one(&state.db)
    .await?;

    let cus_and = latest_active_label(&state.db, "CUSTOMER", "ANDROID")
        .await
        .unwrap_or_else(|| "—".to_string());
    let cus_ios = latest_active_label(&state.db, "CUSTOMER", "IOS")
        .await
        .unwrap_or_else(|| "—".to_string());
    let drv_and = latest_active_label(&state.db, "DRIVER", "ANDROID")
        .await
        .unwrap_or_else(|| "—".to_string());
    let drv_ios = latest_active_label(&state.db, "DRIVER", "IOS")
        .await
        .unwrap_or_else(|| "—".to_string());

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page,
        "summary": {
            "total_releases": total_all,
            "active_count": active_count,
            "force_update_count": force_count,
            "customer_latest_android": cus_and,
            "customer_latest_ios": cus_ios,
            "driver_latest_android": drv_and,
            "driver_latest_ios": drv_ios,
        }
    })))
}

async fn get_app_version(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<AppVersionDto>>, ApiError> {
    auth.require_admin()?;
    let row = crate::db::query("SELECT * FROM app_versions WHERE id = ?")
        .bind(&id)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("App version not found"))?;
    Ok(api_ok(map_version_row(row)))
}

#[derive(Deserialize)]
pub struct UpsertAppVersionReq {
    pub app_code: String,
    pub platform: String,
    pub version_name: String,
    pub build_number: i64,
    pub min_supported_version: Option<String>,
    pub force_update: Option<bool>,
    pub status: Option<String>,
    pub package_type: Option<String>,
    pub bundle_id: Option<String>,
    pub file_name: Option<String>,
    pub file_size_bytes: Option<i64>,
    pub checksum_sha256: Option<String>,
    pub download_url: Option<String>,
    pub ota_manifest_url: Option<String>,
    pub store_url: Option<String>,
    pub release_notes_vi: Option<String>,
    pub release_notes_ja: Option<String>,
    pub release_notes_en: Option<String>,
}

async fn create_app_version(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpsertAppVersionReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let app_code = match req.app_code.trim().to_uppercase().as_str() {
        "DRIVER" => "DRIVER",
        _ => "CUSTOMER",
    };
    let platform = match req.platform.trim().to_uppercase().as_str() {
        "IOS" => "IOS",
        _ => "ANDROID",
    };
    let vname = req.version_name.trim().trim_start_matches(['v', 'V']).to_string();
    if !is_valid_semver(&vname) || req.build_number < 1 {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let min_ver = req
        .min_supported_version
        .as_deref()
        .map(|s| s.trim().trim_start_matches(['v', 'V']))
        .filter(|s| is_valid_semver(s))
        .unwrap_or("1.0.0")
        .to_string();

    let dup: Option<String> = crate::db::query_scalar(
        "SELECT id FROM app_versions
         WHERE app_code = ? AND platform = ? AND version_name = ? AND build_number = ? LIMIT 1",
    )
    .bind(app_code)
    .bind(platform)
    .bind(&vname)
    .bind(req.build_number)
    .fetch_optional(&state.db)
    .await?;
    if dup.is_some() {
        return Err(ApiError::conflict(
            "MSG-COM-E01",
            "Duplicate app version & build number",
        ));
    }

    let status = match req.status.as_deref().map(|s| s.trim().to_uppercase()).as_deref() {
        Some("DRAFT") => "DRAFT",
        Some("DEPRECATED") => "DEPRECATED",
        _ => "ACTIVE",
    };
    let pkg_type = req
        .package_type
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .map(|s| s.trim().to_uppercase())
        .unwrap_or_else(|| if platform == "IOS" { "IPA".to_string() } else { "APK".to_string() });
    let default_bundle = if app_code == "DRIVER" {
        "vn.nori.partner.driver"
    } else {
        "vn.nori.booking.customer"
    };
    let bundle_id = req
        .bundle_id
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(default_bundle);
    let notes_vi = req.release_notes_vi.as_deref().unwrap_or("").trim();
    let notes_ja = req
        .release_notes_ja
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(notes_vi);
    let notes_en = req
        .release_notes_en
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(notes_vi);

    let id = format!(
        "VER-{}",
        &Uuid::new_v4().simple().to_string()[..6].to_uppercase()
    );
    let released_by: String =
        crate::db::query_scalar("SELECT COALESCE(login_id, full_name) FROM accounts WHERE id = ?")
            .bind(&auth.0.sub)
            .fetch_optional(&state.db)
            .await?
            .unwrap_or_else(|| "ADMIN-01".to_string());

    crate::db::query(
        "INSERT INTO app_versions (
            id, app_code, platform, version_name, build_number, min_supported_version,
            force_update, status, package_type, bundle_id, file_name, file_size_bytes,
            checksum_sha256, download_url, ota_manifest_url, store_url,
            release_notes_vi, release_notes_ja, release_notes_en, released_by
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(app_code)
    .bind(platform)
    .bind(&vname)
    .bind(req.build_number)
    .bind(&min_ver)
    .bind(if req.force_update.unwrap_or(false) { 1_i64 } else { 0_i64 })
    .bind(status)
    .bind(&pkg_type)
    .bind(bundle_id)
    .bind(req.file_name.as_deref().unwrap_or(""))
    .bind(req.file_size_bytes.unwrap_or(0))
    .bind(req.checksum_sha256.as_deref().unwrap_or(""))
    .bind(req.download_url.as_deref().unwrap_or(""))
    .bind(req.ota_manifest_url.as_deref().unwrap_or(""))
    .bind(req.store_url.as_deref().unwrap_or(""))
    .bind(notes_vi)
    .bind(notes_ja)
    .bind(notes_en)
    .bind(&released_by)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "appVersions".to_string(),
    });

    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
}

async fn update_app_version(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<UpsertAppVersionReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let app_code = match req.app_code.trim().to_uppercase().as_str() {
        "DRIVER" => "DRIVER",
        _ => "CUSTOMER",
    };
    let platform = match req.platform.trim().to_uppercase().as_str() {
        "IOS" => "IOS",
        _ => "ANDROID",
    };
    let vname = req.version_name.trim().trim_start_matches(['v', 'V']).to_string();
    if !is_valid_semver(&vname) || req.build_number < 1 {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let min_ver = req
        .min_supported_version
        .as_deref()
        .map(|s| s.trim().trim_start_matches(['v', 'V']))
        .filter(|s| is_valid_semver(s))
        .unwrap_or("1.0.0")
        .to_string();

    let dup: Option<String> = crate::db::query_scalar(
        "SELECT id FROM app_versions
         WHERE app_code = ? AND platform = ? AND version_name = ? AND build_number = ? AND id != ? LIMIT 1",
    )
    .bind(app_code)
    .bind(platform)
    .bind(&vname)
    .bind(req.build_number)
    .bind(&id)
    .fetch_optional(&state.db)
    .await?;
    if dup.is_some() {
        return Err(ApiError::conflict(
            "MSG-COM-E01",
            "Duplicate app version & build number",
        ));
    }

    let status = match req.status.as_deref().map(|s| s.trim().to_uppercase()).as_deref() {
        Some("DRAFT") => "DRAFT",
        Some("DEPRECATED") => "DEPRECATED",
        _ => "ACTIVE",
    };
    let pkg_type = req
        .package_type
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .map(|s| s.trim().to_uppercase())
        .unwrap_or_else(|| if platform == "IOS" { "IPA".to_string() } else { "APK".to_string() });
    let notes_vi = req.release_notes_vi.as_deref().unwrap_or("").trim();
    let notes_ja = req
        .release_notes_ja
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(notes_vi);
    let notes_en = req
        .release_notes_en
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(notes_vi);

    crate::db::query(
        "UPDATE app_versions SET
            app_code = ?, platform = ?, version_name = ?, build_number = ?,
            min_supported_version = ?, force_update = ?, status = ?, package_type = ?,
            bundle_id = ?, file_name = ?, file_size_bytes = ?, checksum_sha256 = ?,
            download_url = ?, ota_manifest_url = ?, store_url = ?,
            release_notes_vi = ?, release_notes_ja = ?, release_notes_en = ?,
            updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
         WHERE id = ?",
    )
    .bind(app_code)
    .bind(platform)
    .bind(&vname)
    .bind(req.build_number)
    .bind(&min_ver)
    .bind(if req.force_update.unwrap_or(false) { 1_i64 } else { 0_i64 })
    .bind(status)
    .bind(&pkg_type)
    .bind(req.bundle_id.as_deref().unwrap_or(""))
    .bind(req.file_name.as_deref().unwrap_or(""))
    .bind(req.file_size_bytes.unwrap_or(0))
    .bind(req.checksum_sha256.as_deref().unwrap_or(""))
    .bind(req.download_url.as_deref().unwrap_or(""))
    .bind(req.ota_manifest_url.as_deref().unwrap_or(""))
    .bind(req.store_url.as_deref().unwrap_or(""))
    .bind(notes_vi)
    .bind(notes_ja)
    .bind(notes_en)
    .bind(&id)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "appVersions".to_string(),
    });

    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
}

#[derive(Deserialize)]
pub struct PatchAppVersionStatusReq {
    pub status: Option<String>,
    pub force_update: Option<bool>,
}

async fn patch_app_version_status(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<PatchAppVersionStatusReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    if let Some(ref st) = req.status {
        let norm = match st.trim().to_uppercase().as_str() {
            "DRAFT" => "DRAFT",
            "DEPRECATED" => "DEPRECATED",
            _ => "ACTIVE",
        };
        crate::db::query("UPDATE app_versions SET status = ?, updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') WHERE id = ?")
            .bind(norm)
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    if let Some(fu) = req.force_update {
        crate::db::query(
            "UPDATE app_versions SET force_update = ?, updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') WHERE id = ?",
        )
        .bind(if fu { 1_i64 } else { 0_i64 })
        .bind(&id)
        .execute(&state.db)
        .await?;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "appVersions".to_string(),
    });

    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
}

#[derive(Deserialize)]
pub struct BatchDeleteAppVersionsReq {
    pub ids: Vec<String>,
}

async fn delete_app_version(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    crate::db::query("DELETE FROM app_versions WHERE id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "appVersions".to_string(),
    });

    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "deleted": id })))
}

async fn batch_delete_app_versions(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<BatchDeleteAppVersionsReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let mut ids: Vec<String> = Vec::new();
    for raw in req.ids {
        let s = raw.trim().to_string();
        if !s.is_empty() && !ids.contains(&s) {
            ids.push(s);
        }
    }
    if ids.is_empty() {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E02",
            "Danh sách phiên bản cần xóa không được để trống.",
        ));
    }
    let mut deleted_ids = Vec::with_capacity(ids.len());
    for id in &ids {
        let res = crate::db::query("DELETE FROM app_versions WHERE id = ?")
            .bind(id)
            .execute(&state.db)
            .await?;
        if res.rows_affected() > 0 {
            deleted_ids.push(id.clone());
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "appVersions".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "deleted_count": deleted_ids.len(),
            "deleted_ids": deleted_ids,
        }),
    ))
}

#[derive(Deserialize)]
pub struct UploadPackageQuery {
    pub app_code: Option<String>,
    pub platform: Option<String>,
    pub version_name: Option<String>,
    pub bundle_id: Option<String>,
    pub file_name: String,
}

fn sanitize_filename(raw: &str) -> String {
    raw.chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '_' {
                c
            } else {
                '-'
            }
        })
        .collect::<String>()
        .trim_matches('.')
        .to_string()
}

/// Streams raw binary `.apk`, `.aab`, `.ipa`, or `.zip` package upload to `releases/{android|ios}/`,
/// computes exact SHA-256 & byte size, and generates an Apple OTA `manifest.plist` for `.ipa` files.
async fn upload_release_package(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<UploadPackageQuery>,
    body: Bytes,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    if body.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let safe_name = sanitize_filename(&q.file_name);
    if safe_name.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let lower = safe_name.to_lowercase();
    let platform = if lower.ends_with(".ipa")
        || q.platform
            .as_deref()
            .is_some_and(|p| p.eq_ignore_ascii_case("IOS"))
    {
        "ios"
    } else {
        "android"
    };

    let pkg_type = if lower.ends_with(".ipa") {
        "IPA"
    } else if lower.ends_with(".aab") {
        "AAB"
    } else if lower.ends_with(".zip") {
        "IOS_BUNDLE"
    } else {
        "APK"
    };

    let dir = format!("releases/{}", platform);
    tokio::fs::create_dir_all(&dir)
        .await
        .map_err(ApiError::internal)?;
    let full_path = format!("{}/{}", dir, safe_name);
    tokio::fs::write(&full_path, &body)
        .await
        .map_err(ApiError::internal)?;

    let mut hasher = Sha256::new();
    hasher.update(&body);
    let sha256_hex = format!("{:x}", hasher.finalize());
    persist_release_blob(&state.db, platform, &safe_name, &body, &sha256_hex).await?;
    let download_url = format!("/releases/{}/{}", platform, safe_name);

    let mut ota_manifest_url = String::new();
    if platform == "ios" {
        let stem = safe_name
            .trim_end_matches(".ipa")
            .trim_end_matches(".IPA")
            .trim_end_matches(".zip");
        let plist_name = format!("{}.plist", stem);
        let app_title = if q
            .app_code
            .as_deref()
            .is_some_and(|a| a.eq_ignore_ascii_case("DRIVER"))
        {
            "NORI Partner"
        } else {
            "NORI Booking"
        };
        let bundle_id = q.bundle_id.as_deref().unwrap_or(
            if app_title == "NORI Partner" {
                "vn.nori.partner.driver"
            } else {
                "vn.nori.booking.customer"
            },
        );
        let ver = q.version_name.as_deref().unwrap_or("1.0.0");
        let plist_xml = build_ios_ota_plist(&download_url, bundle_id, ver, app_title);
        let plist_path = format!("{}/{}", dir, plist_name);
        tokio::fs::write(&plist_path, plist_xml.as_bytes())
            .await
            .map_err(ApiError::internal)?;
        let mut ph = Sha256::new();
        ph.update(plist_xml.as_bytes());
        let plist_sha = format!("{:x}", ph.finalize());
        persist_release_blob(&state.db, "ios", &plist_name, plist_xml.as_bytes(), &plist_sha)
            .await?;
        ota_manifest_url = format!("/releases/ios/{}", plist_name);
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "file_name": safe_name,
            "file_size_bytes": body.len(),
            "checksum_sha256": sha256_hex,
            "package_type": pkg_type,
            "download_url": download_url,
            "ota_manifest_url": ota_manifest_url,
        }),
    ))
}

pub fn build_ios_ota_plist(ipa_url: &str, bundle_id: &str, version: &str, title: &str) -> String {
    format!(
        r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>items</key>
  <array>
    <dict>
      <key>assets</key>
      <array>
        <dict>
          <key>kind</key>
          <string>software-package</string>
          <key>url</key>
          <string>{ipa_url}</string>
        </dict>
      </array>
      <key>metadata</key>
      <dict>
        <key>bundle-identifier</key>
        <string>{bundle_id}</string>
        <key>bundle-version</key>
        <string>{version}</string>
        <key>kind</key>
        <string>software</string>
        <key>title</key>
        <string>{title}</string>
      </dict>
    </dict>
  </array>
</dict>
</plist>
"#
    )
}

async fn download_release_file(
    State(state): State<AppState>,
    req_headers: HeaderMap,
    Path((platform, file_name)): Path<(String, String)>,
) -> Result<impl IntoResponse, ApiError> {
    let plat = match platform.to_lowercase().as_str() {
        "android" => "android",
        "ios" => "ios",
        _ => return Err(ApiError::not_found("Invalid platform")),
    };
    let safe_name = sanitize_filename(&file_name);
    if safe_name.is_empty() || safe_name != file_name {
        return Err(ApiError::not_found("Invalid release file name"));
    }

    let expected_db_sha: Option<String> = crate::db::query_scalar(
        "SELECT checksum_sha256 FROM app_release_blobs WHERE platform = ? AND file_name = ?",
    )
    .bind(plat)
    .bind(&safe_name)
    .fetch_optional(&state.db)
    .await?;

    let dir = format!("releases/{}", plat);
    let path = format!("{}/{}", dir, safe_name);
    let disk_candidate = match tokio::fs::read(&path).await {
        Ok(b) if !b.is_empty() => {
            if let Some(ref exp_sha) = expected_db_sha {
                let mut hasher = Sha256::new();
                hasher.update(&b);
                let disk_sha = format!("{:x}", hasher.finalize());
                if &disk_sha == exp_sha {
                    Some(b)
                } else {
                    None
                }
            } else {
                Some(b)
            }
        }
        _ => None,
    };

    let mut bytes = match disk_candidate {
        Some(b) => b,
        None => {
            let Some(db_bytes) = load_release_blob(&state.db, plat, &safe_name).await? else {
                return Err(ApiError::not_found("Release binary not found"));
            };
            let _ = tokio::fs::create_dir_all(&dir).await;
            let _ = tokio::fs::write(&path, &db_bytes).await;
            db_bytes
        }
    };

    let lower = safe_name.to_lowercase();
    if lower.ends_with(".plist") {
        if let Some(raw_host) = req_headers.get(header::HOST).and_then(|v| v.to_str().ok()) {
            // Security: Validate Host header strictly against [A-Za-z0-9.-:] to prevent XML/Host Header Injection
            let host_valid = !raw_host.is_empty()
                && raw_host.len() <= 253
                && raw_host
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | ':'));
            if host_valid {
                let proto = match req_headers
                    .get("x-forwarded-proto")
                    .and_then(|v| v.to_str().ok())
                {
                    Some("http") => "http",
                    Some("https") => "https",
                    _ if raw_host.starts_with("localhost") || raw_host.starts_with("127.") => "http",
                    _ => "https",
                };
                if let Ok(mut xml) = String::from_utf8(bytes.clone()) {
                    let target_prefix = format!("<string>{}://{}/releases/", proto, raw_host);
                    if xml.contains("<string>/releases/") {
                        xml = xml.replace("<string>/releases/", &target_prefix);
                    }
                    if xml.contains("<string>http://localhost:8088/releases/") {
                        xml = xml.replace("<string>http://localhost:8088/releases/", &target_prefix);
                    }
                    bytes = xml.into_bytes();
                }
            }
        }
    }

    let content_type = if lower.ends_with(".apk") {
        "application/vnd.android.package-archive"
    } else if lower.ends_with(".plist") {
        "application/xml; charset=utf-8"
    } else if lower.ends_with(".zip") {
        "application/zip"
    } else {
        "application/octet-stream"
    };

    let mut headers = HeaderMap::new();
    headers.insert(header::CONTENT_TYPE, content_type.parse().unwrap());
    headers.insert(
        header::CACHE_CONTROL,
        "no-cache, no-store, must-revalidate".parse().unwrap(),
    );
    if !lower.ends_with(".plist") {
        if let Ok(disp) = format!("attachment; filename=\"{}\"", safe_name).parse() {
            headers.insert(header::CONTENT_DISPOSITION, disp);
        }
    }

    Ok((StatusCode::OK, headers, bytes))
}

#[derive(Deserialize)]
pub struct CheckMobileVersionQuery {
    pub app_code: String,
    pub platform: String,
    pub current_version: Option<String>,
    pub current_build: Option<i64>,
}

/// Public mobile endpoint checked by `NORI Booking` (Customer) and `NORI Partner` (Driver)
/// to detect optional updates or mandatory `force_update` locks.
async fn check_mobile_version(
    State(state): State<AppState>,
    Query(q): Query<CheckMobileVersionQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let app_code = q.app_code.trim().to_uppercase();
    let platform = q.platform.trim().to_uppercase();
    let cur_ver = q.current_version.as_deref().unwrap_or("1.0.0");
    let cur_build = q.current_build.unwrap_or(1);

    let rows = crate::db::query(
        "SELECT * FROM app_versions WHERE app_code = ? AND platform = ? AND status = 'ACTIVE'",
    )
    .bind(&app_code)
    .bind(&platform)
    .fetch_all(&state.db)
    .await?;

    let latest = rows
        .into_iter()
        .map(map_version_row)
        .max_by_key(|v| (parse_semver_tuple(&v.version_name), v.build_number));

    let Some(lat) = latest else {
        return Ok(api_ok(serde_json::json!({
            "has_update": false,
            "force_update": false,
        })));
    };

    let cur_tuple = (parse_semver_tuple(cur_ver), cur_build);
    let lat_tuple = (parse_semver_tuple(&lat.version_name), lat.build_number);
    let min_tuple = parse_semver_tuple(&lat.min_supported_version);

    let has_update = lat_tuple > cur_tuple;
    let below_min = cur_tuple.0 < min_tuple;
    let must_force = (has_update && lat.force_update) || below_min;

    Ok(api_ok(serde_json::json!({
        "has_update": has_update,
        "force_update": must_force,
        "latest_version": lat.version_name,
        "latest_build": lat.build_number,
        "min_supported_version": lat.min_supported_version,
        "package_type": lat.package_type,
        "file_name": lat.file_name,
        "file_size_bytes": lat.file_size_bytes,
        "download_url": lat.download_url,
        "ota_manifest_url": lat.ota_manifest_url,
        "store_url": lat.store_url,
        "release_notes_vi": lat.release_notes_vi,
        "release_notes_ja": lat.release_notes_ja,
        "release_notes_en": lat.release_notes_en,
    })))
}

#[cfg(test)]
mod tests {
    use super::{build_ios_ota_plist, is_valid_semver, parse_semver_tuple, sanitize_filename};

    #[test]
    fn semver_parsing_and_validation() {
        assert_eq!(parse_semver_tuple("1.0.0"), (1, 0, 0));
        assert_eq!(parse_semver_tuple("v2.14.5+10"), (2, 14, 5));
        assert_eq!(parse_semver_tuple("1.2.3-beta.1"), (1, 2, 3));
        assert!(parse_semver_tuple("1.2.0") > parse_semver_tuple("1.1.9"));

        assert!(is_valid_semver("1.0.0"));
        assert!(is_valid_semver("2.10.3"));
        assert!(!is_valid_semver("1.0"));
        assert!(!is_valid_semver("v1.0.0"));
        assert!(!is_valid_semver("1.0.x"));
        assert!(!is_valid_semver(""));
    }

    #[test]
    fn sanitize_filename_blocks_path_traversal() {
        assert_eq!(
            sanitize_filename("nori-booking-customer-v1.0.0.apk"),
            "nori-booking-customer-v1.0.0.apk"
        );
        assert_ne!(sanitize_filename("../../etc/passwd"), "../../etc/passwd");
        assert!(!sanitize_filename("../evil.apk").contains('/'));
    }

    #[test]
    fn build_ota_plist_contains_required_apple_manifest_keys() {
        let xml = build_ios_ota_plist(
            "https://nori-api-server.onrender.com/releases/ios/nori-booking-v1.0.0.ipa",
            "vn.nori.booking.customer",
            "1.0.0",
            "NORI Booking",
        );
        assert!(xml.contains("<string>software-package</string>"));
        assert!(xml.contains("<string>vn.nori.booking.customer</string>"));
        assert!(xml.contains("<string>1.0.0</string>"));
        assert!(xml.contains("<string>NORI Booking</string>"));
    }
}
