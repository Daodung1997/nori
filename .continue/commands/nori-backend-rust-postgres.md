---
name: nori-backend-rust-postgres
description: "Senior Backend engineering playbook for NORI's Rust Axum API Server (api-server/) and Neon PostgreSQL 16 (40 tables, 47 indexes). Activate whenever writing or debugging Rust rou..."
invokable: true
---
<!-- AUTO-GENERATED from .agents/skills/nori-backend-rust-postgres/SKILL.md — do not edit directly.
     Run `node scripts/sync-skills.mjs` to regenerate. -->


# NORI Backend Engineering Skill (`api-server` · Rust + Axum + SQLx + PostgreSQL)

Follow these production patterns whenever modifying `api-server/`. For the full 40-table schema and index map, read [references/schema-40-tables-cheatsheet.md](./references/schema-40-tables-cheatsheet.md).

## 1. Architecture & Route Mounting Conventions

- **Root vs `/api/v1` Paths (`src/lib.rs`):**
  - Root paths (NOT under `/api/v1`): `GET /health` and `GET /releases/{platform}/{file_name}` (chunked OTA APK/IPA streaming from `app_release_chunks`).
  - WebSocket: `GET /api/v1/ws/chat` (authenticates JWT, pushes `WsEvent::StateSynced`, `ChatMessageCreated`, `NotificationCreated`, `AppNotificationCreated`).
  - Business REST endpoints (`153` route definitions): mounted under `/api/v1/*` across `src/routes/{auth,branches,vehicles,drivers,customers,contracts,dispatch,calendar,operations,mileage,billing_reports,billing_reports_views,daily_report_ocr,map_engine,chat,notifications,app_versions,bootstrap}.rs`.
- **Standard Response & Error Envelope (`src/error.rs`):**
  - Return `api_ok(data)` or `api_ok_msg("MSG-WEB-S01", data)` (`SuccessEnvelope<T>`).
  - Map all validation/conflict failures to `ApiError` (`400`, `401`, `403`, `404`, `409`, `429`) with trilingual `MSG-*` codes (`vi`, `ja`, `en`).
  - Batch deletion uses `POST /api/v1/<resource>/batch-delete` or `batch-cancel` accepting `{"ids": ["..."]}` (note: individual `DELETE` is not exposed on every master table—check `routes/*.rs` before calling from scripts).

---

## 2. High-Scale PostgreSQL & SQLx Performance Rules (Neon Cloud Ready)

1. **Zero N+1 Queries on Lists, Matrices & Statements:**
   - Never execute SQL inside a `for` loop over vehicles, drivers, contracts, or dates.
   - Batch-fetch related child records in **1 query** using PostgreSQL array binding (`WHERE contract_id = ANY($1)` with `&contract_ids as &[String]`) and assemble in Rust via `HashMap`.
   - Combine multi-card KPI counts into a single table scan using `COUNT(*) FILTER (WHERE ...)` and run independent queries concurrently via `tokio::try_join!`.
   - On multi-row inserts (e.g., monthly `FIXED` contract booking generation), use `sqlx::QueryBuilder` multi-tuple `INSERT` + `next_booking_nos_batch` (1 atomic sequence bump).
   - Keep `GET` handlers strictly read-only on hot paths (avoid redundant `UPDATE`/`INSERT` side effects during reads; use `AppState::ensured_fixed_months` `O(1)` memory cache to guard on-demand `FIXED` contract window generation).

2. **Concurrency, Locks & Cache Invalidation (`src/state.rs`):**
   - **Schedule Mutation Lock:** Every handler mutating `bookings`, `customer_calendar_schedules`, `contracts` (schedule fields), `monthly_off_schedules`, `driver_leave_periods`, or `vehicle_maintenance_periods` MUST acquire:
     ```rust
     let _mutation_guard = state.schedule_mutation_lock.lock().await;
     ```
   - **Fixed-Months Cache Invalidation:** Whenever creating, updating, cloning, or deleting a `FIXED` contract (or its paired driver/vehicle/weekdays/dates), call `state.invalidate_fixed_months_cache();`.
   - **Realtime Sync:** Broadcast `state.broadcast_ws(WsEvent::StateSynced { scope: "...".into() })` after committing mutations so Web Admin, Customer App, and Driver App refresh without polling lag.

3. **Security, Daily Session Ceiling & Cryptographic Vault (`src/auth_guard.rs` & `src/domain/crypto_vault.rs`):**
   - Extract `auth: AuthUser` in every protected handler. `AuthUser` is verified live against PostgreSQL (`accounts.status == 'ACTIVE'`, `pwd_fp` match, and `Claims.login_day == current_vietnam_day_iso(Utc::now())`). Refresh token families (`refresh_tokens.login_day_vn`) rotate intra-day without extending `expires_at` past `next_vietnam_midnight_utc` (`00:00:00+07:00`).
   - **Never store plaintext phones, passwords, OTPs, or API keys in PostgreSQL:** Always encrypt phone columns via `crypto_vault::encrypt_phone` (paired with `phone_blind_index` -> `phone_bidx` & `phone_last4_blind_index` -> `phone_last4_bidx` on `accounts` / `customer_profiles`) and decrypt via `decrypt_phone` / `decrypt_opt_phone` when mapping rows; encrypt API keys & SMTP secrets via `encrypt_secret` / `decrypt_secret`; hash OTPs via `hash_otp_code` / `verify_otp_code`.
   - Enforce anti-IDOR scoping:
     - `R02` (Driver): restrict mutations/reads to `auth.driver_id`. Block edits to `driver_daily_working_reports` when `report_date < state.active_today_iso()` (`409 MSG-DRV-E01`).
     - `R03/R04/R05` (Customer): restrict personal schedule/trip/mileage queries to `auth.sub` (`account_id`), and corporate approval/contract queries to `auth.customer_profile_id`.
     - `R01` (Admin): full operational access (`auth.require_role(&["R01"])?`).

4. **Graceful External Service Fallbacks:**
   - **SMTP (`domain/email_templates.rs`):** Never fail (`500`) a booking, approval, or OTP transaction if external SMTP times out or hits sandbox quota (`535`). Log the full single-language rendered email to `email_outbox_logs` with warning status so Admin can resend from `/email-settings`.
   - **S3 (`domain/s3_storage.rs`):** Never expose public S3 URLs directly; serve chat attachments through `/api/v1/chat/attachments/{att_id}/preview|download` after verifying room membership, with `Content-Security-Policy: default-src 'none'` and `X-Content-Type-Options: nosniff`.

---

## 3. Build, Test & Local Verification Commands

```bash
cd "/home/dungdao/Documents/Base Clone AI/VnDriverZ/api-server"

# 1. Fast compile & run all 39 library unit tests (no live DB mutation)
cargo test --lib && cargo build --bins

# 2. Run local API server on :8088 (reads api-server/.env DATABASE_URL)
./target/debug/nori-api-server

# 3. Verify health
curl -sS http://localhost:8088/health
```
