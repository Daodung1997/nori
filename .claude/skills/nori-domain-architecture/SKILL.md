---
name: nori-domain-architecture
description: >-
  Master business logic, cross-app data flow, RBAC (R01-R05), contract models (FIXED/SHARED/SPOT),
  1:1 schedule synchronization, ODO/billing rules, 3-party chat consolidation, and 3-mode map gateway
  for the NORI (VnDriverZ) fleet & corporate shuttle platform. Activate first whenever planning features,
  changing business rules, or debugging cross-system behavior across api-server, web-admin, customer-app, and driver-app.
---

# NORI Ecosystem & Domain Architecture Skill

Use this skill to understand NORI's 4-component architecture and non-negotiable business invariants **without** re-reading all 10 markdown specs in `docs/` or scanning the entire repository.

## 1. Monorepo Topology & Runtime Ports

| Directory | Stack | Roles Served | Local Port | Production Target |
| :--- | :--- | :---: | :---: | :--- |
| `api-server/` | Rust + Axum 0.8 + Tokio + SQLx + Neon PostgreSQL 16 (`40` tables, `47` indexes, `153` routes) | `R01..R05` | `:8088` | `https://nori-api-server.onrender.com` |
| `web-admin/` | Nuxt 3 (Vue 3) + Vite + Tailwind CSS v4 + Nitro Edge (`/api/translate`, `/api/tts`) | `R01` | `:3001` | `https://nori-web-admin.vercel.app` |
| `customer-app/` | Flutter (iOS / Android / Web PWA — **NORI Booking**, `10` screens `SCR_CUS_001..010`) | `R03`, `R04`, `R05` | `:3002` | `https://nori-booking-customer.vercel.app` + DeployGate |
| `driver-app/` | Flutter (iOS / Android / Web PWA — **NORI Partner**, `7` screens `SCR_DRV_001..007`) | `R02` | `:3003` | `https://nori-partner-driver.vercel.app` + DeployGate |

For instant file/endpoint lookup by feature, read [references/file-and-route-locator.md](./references/file-and-route-locator.md).

---

## 2. Non-Negotiable Domain Invariants (Never Regress)

1. **Unified `accounts` Table, 3 Strictly Isolated Login Portals & Auto-`R03` Corporate Init (`BR-AUTH-01`):**
   - `login_id`, `phone`, and `email` are **globally unique** across the single `accounts` table.
   - Portals strictly enforce role boundaries: `/auth/web/login` (`R01` only), `/auth/driver/login` (`R02` only), `/auth/customer/login` (`R03/R04/R05`).
   - **Corporate All-in-One (`POST /api/v1/customers` with `type = 'CORP'`):** Always auto-provisions an initial **`R03` (`ACTIVE`)** Corporate Manager account linked to `customer_profile_id` so the company immediately has a valid representative/approver for contract creation (`/contracts/form` auto-selects this single `R03`).
   - **`PENDING` Employee (`R04`) Dual-Channel Approval:** Approved either by `R03` of the same `customer_profile_id` on Customer App (`SCR_CUS_008`) OR 1-click by `R01` on Web Admin (`POST /api/v1/auth/accounts/{id}/approve`). Authority is strictly determined by `accounts.role = 'R03'` + `customer_profile_id` (never by free-text `dept_vi`).
   - **Instant JWT Revocation, Daily Re-Login (`1 lần/ngày`) & At-Rest Vault (`crypto_vault.rs`):** `verify_active_jwt` checks DB `status = 'ACTIVE'`, `pwd_fp`, and Vietnam calendar day `Claims.login_day == current_vietnam_day_iso()` (`00:00+07:00` cutoff; intra-day `/auth/refresh` rotates tokens while inheriting the same day's midnight ceiling, preserving `biometric_token` for 1-tap next-day Face ID login). All phone columns, third-party API keys (`system_configs`), `smtp_password`, and `Argon2id+Pepper` password hashes are encrypted at rest with **AES-256-GCM** (`enc:v1:...`) + **HMAC-SHA256 Blind Indexes** (`phone_bidx`, `phone_last4_bidx`), and client local KV tokens/phones use authenticated encryption (`nkv:v1:...`).

2. **Strict Individual Trip & Mileage Isolation on Customer App:**
   - Even when multiple users belong to the same corporate profile (e.g., `Tanaka Kenji` and `Lê Thu Trang` in `SAKURA-VN`), Customer App **Tab 1 (`Hôm nay`)**, **Tab 2 (`Lịch trình`)**, and **History (`SCR_CUS_007`)** MUST only display and sum trips belonging to the logged-in `account_id` (`requester_account_id`). Cross-employee requests appear **only** inside `R03`'s Approval screen (`SCR_CUS_008`).

3. **Two-Way `1:1` Schedule Sync (`customer_calendar_schedules` ⇄ `bookings`) & 4-Layer Conflict Engine (`BR-BOOK-01`):**
   - Customer calendar entries link `1:1` to operational bookings via `linked_booking_id` (and Admin dispatch from a customer plan passes `source_calendar_id` to link instead of duplicating).
   - Every mutation acquires `state.schedule_mutation_lock` and validates: (1) Vehicle `inspection_expiry_date >= end_date`, (2) `vehicle_maintenance_periods`, (3) `driver_leave_periods` (`ALL` / `AM 00:00–12:00` / `PM 12:00–23:59`), (4) Driver/Vehicle overlap including `turnaround_buffer_minutes` (`system_configs`), (5) `FIXED` contract pair exclusivity (unless `Monthly-Off` exists on that date), and (6) Passenger self-overlap across both `bookings` and `customer_calendar_schedules`.

4. **Rolling 2-Month + On-Demand `O(1)` `FIXED` Contract Schedule Generation (`BR-RENT-01`):**
   - Never pre-generate 12–36 months of rows at once. Creating/updating/cloning a `FIXED` contract generates a **rolling 2-month window** (`anchor_ym` + `anchor_ym + 1`) via multi-row batch `INSERT`, while future windows auto-populate on demand via `ensure_fixed_contracts_for_window` cached in `AppState::ensured_fixed_months` (`O(1)`).

5. **Per-Leg Odometer Service Distance `Σ max(0, odo_end_km - odo_start_km)` (`BR-KM-01`):**
   - Trip execution is strictly 1-way: `WAITING -> PICKUP -> ONBOARD (records odo_start_km + actual_pickup_time) -> DONE (records odo_end_km + actual_dropoff_time)`.
   - Daily service distance MUST sum per-leg `(odo_end_km - odo_start_km)` — **never** `max(odo_end) - min(odo_start)` (which falsely charges deadhead empty gaps) and **never** unstarted `WAITING`/`PICKUP` estimates.
   - Drivers (`R02`) can edit `DailyWorkingReportSheet` for **`today` only**; past dates (`report_date < today`) return `409 MSG-DRV-E01` and open in strict Read-Only mode.

6. **Per-Contract Billing (`24–23` Cutoff), 3-Tier Fuel Norm (`effective_month`) & BU Swap Accounting:**
   - **Per-Contract `Request of Payment` (ROP):** Always computed independently per `contract_id` (`cca_no`); corporate parent accounts only display a sum roll-up of their contracts.
   - **`Km contract` & `Fuel charge` 1:1 VND Parity:** `Km contract` reads `contracts.monthly_km_limit` (`SPOT` preserves `0 km`; `FIXED`/`SHARED` fall back to `daily_km_limit * std_days` only if unset). `Consumtion_Fuel = ROUND((Km_Contract / 100) * Norm, 2)` and `Fuel_Charge = ROUND(Consumtion_Fuel * ROUND(Fuel_Price_Ex_VAT, 0), 0)` must match 1:1 across Rust, Vue UI, PDF, `.docx`, and `.xlsx`.
   - **3-Tier Fuel Safety:** Tier 1 (`/vehicles`) stores physical `fuel_type` + suggested technical norm only (no prices); Tier 2 (`contract_fuel_term_revisions`) stores committed `Norm` by `effective_month` (`YYYY-MM`) so historical closed months never recalculate; Tier 3 (`monthly_fuel_prices`) stores monthly ex-VAT Gasoline/Diesel prices.
   - **BU Substitute Day Accounting:** On Customer View (Tab 1), BU replacement days roll into the original `contract_id` ROP (annotated `[BU: Plate · Driver]` on `Details 24–23`, no duplicate monthly fee). On Driver View (Tab 2), activity splits strictly by actual driving `driver_id`.

7. **Account-Consolidated 3-Party Chat (`BR-LANG-01`):**
   - `upsert_three_party_chat_room` groups `TRIP_GROUP` rooms by **`(customer_account_id, driver_id)`** (`Admin – Driver – Customer Account`), never creating duplicate rooms when the same passenger and driver run multiple trips in a day.

8. **Centralized 3-Mode Map Gateway (`/map-settings`):**
   - **Option 1 (`LEGACY_OSM_OSRM`):** Free `0 VND` OSM + OSRM/Valhalla + Driver App GPS (requires **zero** API keys).
   - **Option 2 (`PURE_VIETMAP`):** 100% Vietmap tiles, VN industrial-park geocoding & car routing (1 server-side key, 100% VND VAT invoice).
   - **Option 3 (`HYBRID_VIETMAP_GOOGLE_PEAK`):** Vietmap base + standard Google Traffic (`TRAFFIC_AWARE`, never costly Routes Pro) during `peak_hours_csv` (`06:30-09:00,16:30-19:30`) with 5-min route cache + 200m move threshold. Billing/mileage calculations ALWAYS use vehicle ODO & timestamps, never map API keys.
