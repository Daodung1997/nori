-- NORI (ノリ) v0.2 Production PostgreSQL DDL Migration (Neon Lakebase Postgres 16/17/18 — 22 Tables)
-- Covers all 53 tabs of SPEC-BUS SUPPORT.xlsx, 12 Business Rules (BR-AUTH-01..BR-FLEET-01), Open Issues Q-01..Q-04, and Mobile App Version Master

-- 1. Dynamic System Configurations (Solves Q-01..Q-04 & OTP policies)
CREATE TABLE IF NOT EXISTS system_configs (
  config_key TEXT PRIMARY KEY,
  config_value TEXT NOT NULL,
  description TEXT NOT NULL,
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 2. Dynamic Branches (SCR_WEB_019, BR-FLEET-01)
CREATE TABLE IF NOT EXISTS branches (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  name_vi TEXT NOT NULL,
  name_ja TEXT NOT NULL,
  name_en TEXT NOT NULL,
  region_vi TEXT NOT NULL DEFAULT '',
  region_ja TEXT NOT NULL DEFAULT '',
  region_en TEXT NOT NULL DEFAULT '',
  address TEXT NOT NULL DEFAULT '',
  manager_name TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'INACTIVE')),
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 3. Customer Profiles — Corporate & Individual (SCR_WEB_009 / 009-1 / 009-2, BR-NOTE-01)
CREATE TABLE IF NOT EXISTS customer_profiles (
  id TEXT PRIMARY KEY,
  profile_type TEXT NOT NULL CHECK (profile_type IN ('CORP', 'INDIVIDUAL')),
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  contact_info TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  email TEXT NOT NULL DEFAULT '',
  address TEXT NOT NULL DEFAULT '',
  general_note TEXT NOT NULL DEFAULT '',
  driver_notes_vi TEXT NOT NULL DEFAULT '',
  driver_notes_ja TEXT NOT NULL DEFAULT '',
  driver_notes_en TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 4. Unified Identity & Accounts across R01..R05 (BR-AUTH-01 Global Cross-Platform Uniqueness)
CREATE TABLE IF NOT EXISTS accounts (
  id TEXT PRIMARY KEY,
  role TEXT NOT NULL CHECK (role IN ('R01', 'R02', 'R03', 'R04', 'R05')),
  login_id TEXT UNIQUE,
  phone TEXT NOT NULL UNIQUE,
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  full_name TEXT NOT NULL,
  branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
  customer_profile_id TEXT REFERENCES customer_profiles(id) ON DELETE SET NULL,
  admin_title TEXT NOT NULL DEFAULT '',
  dept_vi TEXT NOT NULL DEFAULT '',
  dept_ja TEXT NOT NULL DEFAULT '',
  dept_en TEXT NOT NULL DEFAULT '',
  ui_lang TEXT NOT NULL DEFAULT 'vi' CHECK (ui_lang IN ('vi', 'ja', 'en')),
  face_id_enabled BIGINT NOT NULL DEFAULT 1,
  status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'PENDING', 'LOCKED')),
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 5. Corporate Member Approval Requests (SCR_CUS_003 -> SCR_CUS_008, BR-CORP-01)
CREATE TABLE IF NOT EXISTS corporate_member_requests (
  id TEXT PRIMARY KEY,
  customer_profile_id TEXT NOT NULL REFERENCES customer_profiles(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  company_code TEXT NOT NULL,
  full_name TEXT NOT NULL,
  phone TEXT NOT NULL,
  email TEXT NOT NULL,
  dept_vi TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED')),
  reviewed_by_account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
  reject_reason TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  reviewed_at TEXT
);

-- 6. Fleet Vehicles (SCR_WEB_012 / 013, BR-FLEET-01)
CREATE TABLE IF NOT EXISTS vehicles (
  id TEXT PRIMARY KEY,
  branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
  plate_no TEXT NOT NULL UNIQUE,
  model_name TEXT NOT NULL,
  seats BIGINT NOT NULL CHECK (seats > 0),
  min_license TEXT NOT NULL CHECK (min_license IN ('B2', 'C', 'D', 'D2', 'E')),
  color_vi TEXT NOT NULL DEFAULT '',
  color_ja TEXT NOT NULL DEFAULT '',
  color_en TEXT NOT NULL DEFAULT '',
  current_odo_km BIGINT NOT NULL DEFAULT 0,
  idle_days BIGINT NOT NULL DEFAULT 0,
  last_active_date TEXT NOT NULL DEFAULT '',
  gps_lat DOUBLE PRECISION NOT NULL DEFAULT 21.0285,
  gps_lng DOUBLE PRECISION NOT NULL DEFAULT 105.8542,
  gps_speed_kmh DOUBLE PRECISION NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 7. Vehicle Maintenance & Technical Lock Periods (SCR_WEB_012 / 013, BR-FLEET-01)
CREATE TABLE IF NOT EXISTS vehicle_maintenance_periods (
  id TEXT PRIMARY KEY,
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  maint_type TEXT NOT NULL CHECK (maint_type IN ('REPAIR', 'REGISTRY', 'REPAINT')),
  from_date TEXT NOT NULL,
  to_date TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 8. Vehicle Engine Warm-up Schedules for Idle >= Threshold Days (SCR_WEB_012, Q-04)
CREATE TABLE IF NOT EXISTS vehicle_warmup_schedules (
  id TEXT PRIMARY KEY,
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  scheduled_date TEXT NOT NULL,
  created_by_account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 9. Driver Profiles extending R02 Accounts (SCR_WEB_014 / 015, BR-PAIR-01, BR-FLEET-01)
CREATE TABLE IF NOT EXISTS driver_profiles (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL UNIQUE REFERENCES accounts(id) ON DELETE CASCADE,
  branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
  license_class TEXT NOT NULL CHECK (license_class IN ('B2', 'C', 'D', 'D2', 'E')),
  spoken_langs_csv TEXT NOT NULL DEFAULT 'VI',
  default_vehicle_id TEXT REFERENCES vehicles(id) ON DELETE SET NULL,
  today_vehicle_id TEXT REFERENCES vehicles(id) ON DELETE SET NULL,
  exp_vi TEXT NOT NULL DEFAULT '',
  exp_ja TEXT NOT NULL DEFAULT '',
  exp_en TEXT NOT NULL DEFAULT '',
  rating DOUBLE PRECISION NOT NULL DEFAULT 5.0,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 10. Driver Leave Periods (SCR_WEB_014 / 015, BR-FLEET-01)
CREATE TABLE IF NOT EXISTS driver_leave_periods (
  id TEXT PRIMARY KEY,
  driver_id TEXT NOT NULL REFERENCES driver_profiles(id) ON DELETE CASCADE,
  from_date TEXT NOT NULL,
  to_date TEXT NOT NULL,
  session TEXT NOT NULL DEFAULT 'ALL' CHECK (session IN ('ALL', 'AM', 'PM')),
  leave_type TEXT NOT NULL DEFAULT 'ANNUAL' CHECK (leave_type IN ('ANNUAL', 'SICK', 'PERSONAL', 'COMP')),
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 11. Rental Contracts — 1 Contract = 1 Vehicle Principle (SCR_WEB_010 / 011, BR-RENT-01, Q-01)
CREATE TABLE IF NOT EXISTS contracts (
  id TEXT PRIMARY KEY,
  customer_profile_id TEXT NOT NULL REFERENCES customer_profiles(id) ON DELETE RESTRICT,
  name TEXT NOT NULL,
  rental_model TEXT NOT NULL CHECK (rental_model IN ('FIXED', 'SHARED', 'SPOT')),
  start_date TEXT NOT NULL DEFAULT '',
  end_date TEXT NOT NULL DEFAULT '',
  auto_renew BIGINT NOT NULL DEFAULT 0,
  operating_weekdays_csv TEXT NOT NULL DEFAULT 'mon,tue,wed,thu,fri',
  fixed_start_time TEXT NOT NULL DEFAULT '07:30',
  fixed_end_time TEXT NOT NULL DEFAULT '17:30',
  fixed_schedule_vi TEXT NOT NULL DEFAULT '',
  fixed_schedule_ja TEXT NOT NULL DEFAULT '',
  fixed_schedule_en TEXT NOT NULL DEFAULT '',
  target_dept TEXT NOT NULL DEFAULT '',
  approver_account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
  paired_driver_id TEXT REFERENCES driver_profiles(id) ON DELETE SET NULL,
  paired_vehicle_id TEXT REFERENCES vehicles(id) ON DELETE SET NULL,
  km_calc_mode TEXT NOT NULL DEFAULT 'DAILY' CHECK (km_calc_mode IN ('DAILY', 'MONTHLY_POOL')),
  daily_km_limit BIGINT NOT NULL DEFAULT 100,
  monthly_km_limit BIGINT NOT NULL DEFAULT 2600,
  excess_km_rate_vnd BIGINT NOT NULL DEFAULT 12000,
  contract_note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 12. Contract Assigned Customer Accounts (M-N Join)
CREATE TABLE IF NOT EXISTS contract_assigned_accounts (
  contract_id TEXT NOT NULL REFERENCES contracts(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  PRIMARY KEY (contract_id, account_id)
);

-- 13. Monthly Booking Sequence Generator (CT-YYMM-XXXX & BK-YYMM-XXXX, BR-SALES-01)
CREATE TABLE IF NOT EXISTS booking_sequences (
  prefix TEXT NOT NULL CHECK (prefix IN ('CT', 'BK')),
  yymm TEXT NOT NULL,
  last_seq BIGINT NOT NULL DEFAULT 0,
  PRIMARY KEY (prefix, yymm)
);

-- 14. Bookings & Dispatch Schedules (SCR_WEB_004 / 006 / 007, SCR_CUS_006 / 008, SCR_DRV_004)
CREATE TABLE IF NOT EXISTS bookings (
  id TEXT PRIMARY KEY,
  booking_no TEXT NOT NULL UNIQUE,
  branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
  contract_id TEXT REFERENCES contracts(id) ON DELETE SET NULL,
  customer_profile_id TEXT REFERENCES customer_profiles(id) ON DELETE SET NULL,
  requester_account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
  rental_type TEXT NOT NULL CHECK (rental_type IN ('FIXED', 'SHARED', 'SPOT', 'WALKIN')),
  is_walk_in BIGINT NOT NULL DEFAULT 0,
  passenger_name TEXT NOT NULL,
  guest_phone TEXT NOT NULL DEFAULT '',
  guest_email TEXT NOT NULL DEFAULT '',
  guest_lang TEXT NOT NULL DEFAULT 'vi' CHECK (guest_lang IN ('vi', 'ja', 'en')),
  dept_name TEXT NOT NULL DEFAULT '',
  purpose TEXT NOT NULL DEFAULT '',
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  requested_seats BIGINT NOT NULL DEFAULT 7,
  driver_id TEXT REFERENCES driver_profiles(id) ON DELETE SET NULL,
  vehicle_id TEXT REFERENCES vehicles(id) ON DELETE SET NULL,
  is_substitute_bu BIGINT NOT NULL DEFAULT 0,
  original_driver_id TEXT REFERENCES driver_profiles(id) ON DELETE SET NULL,
  original_vehicle_id TEXT REFERENCES vehicles(id) ON DELETE SET NULL,
  color_state TEXT NOT NULL DEFAULT 'GREEN' CHECK (color_state IN ('GREEN', 'YELLOW', 'KEEP')),
  status TEXT NOT NULL DEFAULT 'CONFIRMED' CHECK (status IN ('PENDING_CORP', 'DRAFT', 'CONFIRMED', 'NEED_SUB', 'SUB_ASSIGNED', 'REJECTED', 'CANCELLED')),
  trip_step TEXT NOT NULL DEFAULT 'WAITING' CHECK (trip_step IN ('WAITING', 'PICKUP', 'ONBOARD', 'DONE')),
  payment_type TEXT NOT NULL DEFAULT 'INVOICE' CHECK (payment_type IN ('INVOICE', 'CASH')),
  cash_amount_vnd BIGINT NOT NULL DEFAULT 0,
  flight_info TEXT NOT NULL DEFAULT '',
  route_vi TEXT NOT NULL DEFAULT '',
  route_ja TEXT NOT NULL DEFAULT '',
  route_en TEXT NOT NULL DEFAULT '',
  maps_url TEXT NOT NULL DEFAULT '',
  dispatch_note TEXT NOT NULL DEFAULT '',
  reject_reason TEXT NOT NULL DEFAULT '',
  mail_sent BIGINT NOT NULL DEFAULT 0,
  from_customer_request BIGINT NOT NULL DEFAULT 0,
  gps_service_km DOUBLE PRECISION NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

CREATE INDEX IF NOT EXISTS idx_bookings_dates ON bookings(start_date, end_date);
CREATE INDEX IF NOT EXISTS idx_bookings_vehicle ON bookings(vehicle_id, start_date, end_date);
CREATE INDEX IF NOT EXISTS idx_bookings_driver ON bookings(driver_id, start_date, end_date);

-- 15. Monthly-Off Schedules — Unused Monthly Car Pool (SCR_CUS_005, SCR_WEB_004 Tab 5, BR-POOL-01)
CREATE TABLE IF NOT EXISTS monthly_off_schedules (
  id TEXT PRIMARY KEY,
  contract_id TEXT REFERENCES contracts(id) ON DELETE CASCADE,
  booking_id TEXT REFERENCES bookings(id) ON DELETE CASCADE,
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  driver_id TEXT REFERENCES driver_profiles(id) ON DELETE SET NULL,
  off_date TEXT NOT NULL,
  reported_by_account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
  note_vi TEXT NOT NULL DEFAULT '',
  note_ja TEXT NOT NULL DEFAULT '',
  note_en TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  UNIQUE (vehicle_id, off_date)
);

-- 16. Daily GPS Mileage Settlements (SCR_WEB_017, SCR_CUS_007, SCR_DRV_005, BR-KM-01)
CREATE TABLE IF NOT EXISTS daily_mileage_settlements (
  id TEXT PRIMARY KEY,
  service_date TEXT NOT NULL,
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id) ON DELETE RESTRICT,
  driver_id TEXT NOT NULL REFERENCES driver_profiles(id) ON DELETE RESTRICT,
  contract_id TEXT REFERENCES contracts(id) ON DELETE SET NULL,
  customer_profile_id TEXT REFERENCES customer_profiles(id) ON DELETE SET NULL,
  gps_km DOUBLE PRECISION NOT NULL DEFAULT 0,
  adjusted_km DOUBLE PRECISION,
  adjust_reason TEXT NOT NULL DEFAULT '',
  daily_limit_km BIGINT NOT NULL DEFAULT 100,
  over_rate_vnd BIGINT NOT NULL DEFAULT 12000,
  excess_km DOUBLE PRECISION NOT NULL DEFAULT 0,
  excess_fee_vnd BIGINT NOT NULL DEFAULT 0,
  is_settled BIGINT NOT NULL DEFAULT 0,
  settled_at TEXT,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  UNIQUE (service_date, vehicle_id)
);

-- 17. Chat Rooms — 3-Party & 1-1 Private Channels (SCR_WEB_016, SCR_CUS_009, SCR_DRV_006, BR-LANG-01)
CREATE TABLE IF NOT EXISTS chat_rooms (
  id TEXT PRIMARY KEY,
  room_type TEXT NOT NULL CHECK (room_type IN ('TRIP_GROUP', 'CUS_ADMIN', 'DRV_ADMIN')),
  booking_id TEXT REFERENCES bookings(id) ON DELETE SET NULL,
  customer_account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
  driver_id TEXT REFERENCES driver_profiles(id) ON DELETE SET NULL,
  customer_label TEXT NOT NULL DEFAULT '',
  driver_label TEXT NOT NULL DEFAULT '',
  booking_no_label TEXT NOT NULL DEFAULT '',
  plate_no_label TEXT NOT NULL DEFAULT '',
  title_vi TEXT NOT NULL DEFAULT '',
  title_ja TEXT NOT NULL DEFAULT '',
  title_en TEXT NOT NULL DEFAULT '',
  sub_vi TEXT NOT NULL DEFAULT '',
  sub_ja TEXT NOT NULL DEFAULT '',
  sub_en TEXT NOT NULL DEFAULT '',
  is_substitute_bu BIGINT NOT NULL DEFAULT 0,
  unread_admin BIGINT NOT NULL DEFAULT 0,
  unread_cus BIGINT NOT NULL DEFAULT 0,
  unread_drv BIGINT NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 18. Chat Messages (Original Text + Source Language Permanent Storage)
CREATE TABLE IF NOT EXISTS chat_messages (
  id TEXT PRIMARY KEY,
  room_id TEXT NOT NULL REFERENCES chat_rooms(id) ON DELETE CASCADE,
  sender_account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
  sender_role TEXT NOT NULL CHECK (sender_role IN ('CUS', 'DRV', 'ADMIN')),
  sender_name TEXT NOT NULL,
  orig_lang TEXT NOT NULL CHECK (orig_lang IN ('vi', 'ja', 'en')),
  orig_text TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 19. Chat Message Translation Cache (Viewport Lazy Translation Cache — BR-LANG-01)
CREATE TABLE IF NOT EXISTS chat_message_translations (
  message_id TEXT NOT NULL REFERENCES chat_messages(id) ON DELETE CASCADE,
  lang TEXT NOT NULL CHECK (lang IN ('vi', 'ja', 'en')),
  translated_text TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  PRIMARY KEY (message_id, lang)
);

-- 20. Email OTP Verifications (BR-AUTH-01: 5-min TTL, 60s Cooldown, Auto-invalidate at 5 wrong tries)
CREATE TABLE IF NOT EXISTS otp_verifications (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL,
  purpose TEXT NOT NULL CHECK (purpose IN ('RESET_PW', 'CHANGE_PW')),
  otp_code TEXT NOT NULL,
  attempt_count BIGINT NOT NULL DEFAULT 0,
  is_invalidated BIGINT NOT NULL DEFAULT 0,
  expires_at TEXT NOT NULL,
  cooldown_until TEXT NOT NULL,
  consumed_at TEXT,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 21. Header Web Notification Bell & Single-Language Email Outbox Audit Logs
CREATE TABLE IF NOT EXISTS web_notifications (
  id TEXT PRIMARY KEY,
  notif_type TEXT NOT NULL CHECK (notif_type IN ('SUB_REMINDER', 'NEW_BOOKING', 'DRIVER_LEAVE', 'VEHICLE_MAINT', 'MONTHLY_OFF', 'CUSTOMER_CALENDAR', 'INSPECTION_EXPIRY', 'MORNING_ALERT', 'TRIP_STATUS', 'OVER_KM', 'CORP_PENDING')),
  title_vi TEXT NOT NULL,
  title_ja TEXT NOT NULL,
  title_en TEXT NOT NULL,
  desc_vi TEXT NOT NULL DEFAULT '',
  desc_ja TEXT NOT NULL DEFAULT '',
  desc_en TEXT NOT NULL DEFAULT '',
  target_route TEXT NOT NULL DEFAULT '/dispatch',
  ref_key TEXT UNIQUE,
  is_read BIGINT NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

CREATE TABLE IF NOT EXISTS email_outbox_logs (
  id TEXT PRIMARY KEY,
  template_id TEXT NOT NULL,
  recipient_email TEXT NOT NULL,
  lang TEXT NOT NULL CHECK (lang IN ('vi', 'ja', 'en')),
  subject TEXT NOT NULL,
  body TEXT NOT NULL,
  related_entity_id TEXT NOT NULL DEFAULT '',
  delivery_status TEXT NOT NULL DEFAULT 'LOGGED_ONLY',
  smtp_target TEXT NOT NULL DEFAULT '',
  delivery_error TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

ALTER TABLE email_outbox_logs ADD COLUMN IF NOT EXISTS delivery_status TEXT NOT NULL DEFAULT 'LOGGED_ONLY';
ALTER TABLE email_outbox_logs ADD COLUMN IF NOT EXISTS smtp_target TEXT NOT NULL DEFAULT '';
ALTER TABLE email_outbox_logs ADD COLUMN IF NOT EXISTS delivery_error TEXT NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS smtp_settings (
  id TEXT PRIMARY KEY,
  enabled BIGINT NOT NULL DEFAULT 1,
  provider_preset TEXT NOT NULL DEFAULT 'MAILPIT',
  smtp_host TEXT NOT NULL DEFAULT '127.0.0.1',
  smtp_port BIGINT NOT NULL DEFAULT 1029,
  tls_mode TEXT NOT NULL DEFAULT 'none' CHECK (tls_mode IN ('none', 'starttls', 'tls')),
  smtp_username TEXT NOT NULL DEFAULT '',
  smtp_password TEXT NOT NULL DEFAULT '',
  from_name TEXT NOT NULL DEFAULT 'NORI Control',
  from_email TEXT NOT NULL DEFAULT 'no-reply@nori-car.vn',
  mailpit_web_url TEXT NOT NULL DEFAULT 'http://localhost:8029',
  config_source TEXT NOT NULL DEFAULT 'ENV' CHECK (config_source IN ('ENV', 'ADMIN_UI')),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

CREATE TABLE IF NOT EXISTS sub_reminders (
  id TEXT PRIMARY KEY,
  booking_id TEXT NOT NULL,
  booking_no TEXT NOT NULL,
  passenger TEXT NOT NULL,
  service_date TEXT NOT NULL,
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  sent_at TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

-- 22. Mobile App Version Master & Release Package Registry (Android .apk / iOS .ipa)
CREATE TABLE IF NOT EXISTS app_versions (
  id TEXT PRIMARY KEY,
  app_code TEXT NOT NULL CHECK (app_code IN ('CUSTOMER', 'DRIVER')),
  platform TEXT NOT NULL CHECK (platform IN ('ANDROID', 'IOS')),
  version_name TEXT NOT NULL,
  build_number BIGINT NOT NULL DEFAULT 1,
  min_supported_version TEXT NOT NULL DEFAULT '1.0.0',
  force_update BIGINT NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'DRAFT', 'DEPRECATED')),
  package_type TEXT NOT NULL DEFAULT 'APK',
  bundle_id TEXT NOT NULL DEFAULT '',
  file_name TEXT NOT NULL DEFAULT '',
  file_size_bytes BIGINT NOT NULL DEFAULT 0,
  checksum_sha256 TEXT NOT NULL DEFAULT '',
  download_url TEXT NOT NULL DEFAULT '',
  ota_manifest_url TEXT NOT NULL DEFAULT '',
  store_url TEXT NOT NULL DEFAULT '',
  release_notes_vi TEXT NOT NULL DEFAULT '',
  release_notes_ja TEXT NOT NULL DEFAULT '',
  release_notes_en TEXT NOT NULL DEFAULT '',
  released_by TEXT NOT NULL DEFAULT 'ADMIN-01',
  released_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  UNIQUE (app_code, platform, version_name, build_number)
);

-- 23. Persistent Cloud Binary Storage for Mobile Release Packages (.apk / .ipa / .plist)
-- Survives ephemeral container restarts on Render without storing >50MB binaries in Git
CREATE TABLE IF NOT EXISTS app_release_blobs (
  platform TEXT NOT NULL,
  file_name TEXT NOT NULL,
  total_bytes BIGINT NOT NULL,
  checksum_sha256 TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
  PRIMARY KEY (platform, file_name)
);

CREATE TABLE IF NOT EXISTS app_release_chunks (
  platform TEXT NOT NULL,
  file_name TEXT NOT NULL,
  chunk_index BIGINT NOT NULL,
  chunk_data BYTEA NOT NULL,
  PRIMARY KEY (platform, file_name, chunk_index),
  FOREIGN KEY (platform, file_name) REFERENCES app_release_blobs(platform, file_name) ON DELETE CASCADE
);

-- 24. Rotating Refresh Tokens (SHA-256 Hashed + Family Replay Detection)
CREATE TABLE IF NOT EXISTS refresh_tokens (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  token_hash TEXT NOT NULL UNIQUE,
  family_id TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  revoked_at TEXT,
  replaced_by_id TEXT,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
);

CREATE INDEX IF NOT EXISTS idx_refresh_tokens_account ON refresh_tokens(account_id);
CREATE INDEX IF NOT EXISTS idx_refresh_tokens_family ON refresh_tokens(family_id);

-- 25. Realtime Mobile App Notifications (Customer App R03/R04/R05 & Driver App R02)
CREATE TABLE IF NOT EXISTS app_notifications (
  id TEXT PRIMARY KEY,
  target_role TEXT NOT NULL CHECK (target_role IN ('CUSTOMER', 'DRIVER')),
  target_account_id TEXT,
  target_customer_profile_id TEXT,
  target_driver_id TEXT,
  notif_kind TEXT NOT NULL,
  severity TEXT NOT NULL DEFAULT 'INFO',
  booking_id TEXT,
  booking_no TEXT NOT NULL DEFAULT '',
  title_vi TEXT NOT NULL,
  title_ja TEXT NOT NULL,
  title_en TEXT NOT NULL,
  body_vi TEXT NOT NULL DEFAULT '',
  body_ja TEXT NOT NULL DEFAULT '',
  body_en TEXT NOT NULL DEFAULT '',
  is_read BIGINT NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
);

CREATE INDEX IF NOT EXISTS idx_app_notifs_driver ON app_notifications(target_driver_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_app_notifs_customer ON app_notifications(target_customer_profile_id, target_account_id, created_at DESC);

-- 26. Read-Receipt & Read-At Timestamps for 3-Party Chat Messages and Notifications
ALTER TABLE chat_messages ADD COLUMN IF NOT EXISTS read_by_admin_at TEXT;
ALTER TABLE chat_messages ADD COLUMN IF NOT EXISTS read_by_cus_at TEXT;
ALTER TABLE chat_messages ADD COLUMN IF NOT EXISTS read_by_drv_at TEXT;
ALTER TABLE web_notifications ADD COLUMN IF NOT EXISTS read_at TEXT;
ALTER TABLE app_notifications ADD COLUMN IF NOT EXISTS read_at TEXT;

-- 27. Sub-second real-time CLOCK_TIMESTAMP() defaults so consecutive inserts always sort newest-first deterministically
ALTER TABLE branches ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE customer_profiles ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE accounts ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE vehicles ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE vehicle_maintenance_periods ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE driver_profiles ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE driver_leave_periods ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE contracts ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE bookings ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE monthly_off_schedules ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');
ALTER TABLE daily_mileage_settlements ALTER COLUMN created_at SET DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US');

-- 28. Explicit Pickup & Drop-off Address + GPS Coordinates on Bookings (SCR_WEB_004)
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS pickup_text TEXT NOT NULL DEFAULT '';
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS pickup_lat DOUBLE PRECISION;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS pickup_lng DOUBLE PRECISION;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS dropoff_text TEXT NOT NULL DEFAULT '';
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS dropoff_lat DOUBLE PRECISION;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS dropoff_lng DOUBLE PRECISION;

-- 29. Driver Live GPS & Senior / Elder-Friendly UI Mode Preference
ALTER TABLE driver_profiles ADD COLUMN IF NOT EXISTS gps_lat DOUBLE PRECISION NOT NULL DEFAULT 21.0285;
ALTER TABLE driver_profiles ADD COLUMN IF NOT EXISTS gps_lng DOUBLE PRECISION NOT NULL DEFAULT 105.8542;
ALTER TABLE driver_profiles ADD COLUMN IF NOT EXISTS gps_address TEXT NOT NULL DEFAULT '';
ALTER TABLE driver_profiles ADD COLUMN IF NOT EXISTS gps_updated_at TEXT NOT NULL DEFAULT '';
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS senior_ui_mode BIGINT NOT NULL DEFAULT 0;

-- 30. Driver Daily Shift Check-In & Audit History (Driver App + Web Admin Dispatch)
CREATE TABLE IF NOT EXISTS driver_checkins (
  id TEXT PRIMARY KEY,
  driver_id TEXT NOT NULL REFERENCES driver_profiles(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  driver_name TEXT NOT NULL,
  driver_phone TEXT NOT NULL DEFAULT '',
  branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
  vehicle_id TEXT REFERENCES vehicles(id) ON DELETE SET NULL,
  plate_no TEXT NOT NULL DEFAULT '',
  checkin_date TEXT NOT NULL,
  checkin_time TEXT NOT NULL,
  checkin_datetime TEXT NOT NULL,
  app_lat DOUBLE PRECISION NOT NULL,
  app_lng DOUBLE PRECISION NOT NULL,
  app_address TEXT NOT NULL DEFAULT '',
  vehicle_lat DOUBLE PRECISION NOT NULL,
  vehicle_lng DOUBLE PRECISION NOT NULL,
  vehicle_address TEXT NOT NULL DEFAULT '',
  distance_app_to_vehicle_m BIGINT NOT NULL DEFAULT 0,
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US')
);

CREATE INDEX IF NOT EXISTS idx_driver_checkins_driver_date ON driver_checkins(driver_id, checkin_date, checkin_time DESC);
CREATE INDEX IF NOT EXISTS idx_driver_checkins_date_time ON driver_checkins(checkin_date DESC, checkin_time DESC);

-- 31. Morning 00:00 Vehicle-to-Nearest-Appointment Distance & ETA Baselines
CREATE TABLE IF NOT EXISTS morning_route_baselines (
  id TEXT PRIMARY KEY,
  alert_date TEXT NOT NULL,
  booking_id TEXT NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  booking_no TEXT NOT NULL,
  branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
  driver_id TEXT REFERENCES driver_profiles(id) ON DELETE SET NULL,
  driver_name TEXT NOT NULL DEFAULT '',
  driver_phone TEXT NOT NULL DEFAULT '',
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  plate_no TEXT NOT NULL DEFAULT '',
  passenger_name TEXT NOT NULL DEFAULT '',
  pickup_time TEXT NOT NULL,
  pickup_address TEXT NOT NULL DEFAULT '',
  pickup_lat DOUBLE PRECISION NOT NULL,
  pickup_lng DOUBLE PRECISION NOT NULL,
  baseline_vehicle_lat DOUBLE PRECISION NOT NULL,
  baseline_vehicle_lng DOUBLE PRECISION NOT NULL,
  baseline_vehicle_address TEXT NOT NULL DEFAULT '',
  baseline_distance_km DOUBLE PRECISION NOT NULL,
  baseline_eta_minutes BIGINT NOT NULL,
  latest_vehicle_lat DOUBLE PRECISION NOT NULL,
  latest_vehicle_lng DOUBLE PRECISION NOT NULL,
  latest_vehicle_address TEXT NOT NULL DEFAULT '',
  latest_distance_km DOUBLE PRECISION NOT NULL,
  latest_eta_minutes BIGINT NOT NULL,
  has_moved BIGINT NOT NULL DEFAULT 0,
  scanned_at_00h TEXT NOT NULL,
  last_checked_at TEXT NOT NULL,
  UNIQUE (alert_date, booking_id)
);

CREATE INDEX IF NOT EXISTS idx_morning_baselines_date ON morning_route_baselines(alert_date, pickup_time ASC);

-- 32. Morning 05:00+ (Every 15 Minutes) Unmoved Vehicle / Driver No-Show Operator Alerts
CREATE TABLE IF NOT EXISTS morning_noshow_alerts (
  id TEXT PRIMARY KEY,
  alert_date TEXT NOT NULL,
  first_triggered_slot TEXT NOT NULL DEFAULT '05:00',
  last_check_slot TEXT NOT NULL DEFAULT '05:00',
  check_count BIGINT NOT NULL DEFAULT 1,
  booking_id TEXT NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  booking_no TEXT NOT NULL,
  branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
  driver_id TEXT REFERENCES driver_profiles(id) ON DELETE SET NULL,
  driver_name TEXT NOT NULL DEFAULT '',
  driver_phone TEXT NOT NULL DEFAULT '',
  driver_checked_in BIGINT NOT NULL DEFAULT 0,
  driver_checkin_time TEXT,
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  plate_no TEXT NOT NULL DEFAULT '',
  passenger_name TEXT NOT NULL DEFAULT '',
  customer_name TEXT NOT NULL DEFAULT '',
  pickup_time TEXT NOT NULL,
  pickup_address TEXT NOT NULL DEFAULT '',
  pickup_lat DOUBLE PRECISION NOT NULL,
  pickup_lng DOUBLE PRECISION NOT NULL,
  baseline_vehicle_lat DOUBLE PRECISION NOT NULL,
  baseline_vehicle_lng DOUBLE PRECISION NOT NULL,
  baseline_vehicle_address TEXT NOT NULL DEFAULT '',
  current_vehicle_lat DOUBLE PRECISION NOT NULL,
  current_vehicle_lng DOUBLE PRECISION NOT NULL,
  current_vehicle_address TEXT NOT NULL DEFAULT '',
  baseline_distance_km DOUBLE PRECISION NOT NULL,
  current_distance_km DOUBLE PRECISION NOT NULL,
  baseline_eta_minutes BIGINT NOT NULL,
  current_eta_minutes BIGINT NOT NULL,
  severity TEXT NOT NULL DEFAULT 'WARNING' CHECK (severity IN ('WARNING', 'CRITICAL')),
  is_read BIGINT NOT NULL DEFAULT 0,
  read_at TEXT,
  read_by_name TEXT NOT NULL DEFAULT '',
  call_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (call_status IN ('PENDING', 'CALLED_CONFIRMED', 'NO_ANSWER_NEED_SUB')),
  called_at TEXT,
  called_by_name TEXT NOT NULL DEFAULT '',
  operator_note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US'),
  UNIQUE (alert_date, booking_id)
);

CREATE INDEX IF NOT EXISTS idx_morning_alerts_date ON morning_noshow_alerts(alert_date, is_read ASC, pickup_time ASC);

-- 33. Vehicle Inspection Expiry Date & 1-Month Advance Warning Support
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS inspection_expiry_date TEXT NOT NULL DEFAULT '';
CREATE INDEX IF NOT EXISTS idx_vehicles_inspection_expiry ON vehicles(inspection_expiry_date);

-- 34. Personal Google Calendar-Style Customer Trip & Weekly Schedules
CREATE TABLE IF NOT EXISTS customer_calendar_schedules (
  id TEXT PRIMARY KEY,
  owner_account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  customer_profile_id TEXT REFERENCES customer_profiles(id) ON DELETE SET NULL,
  contract_id TEXT REFERENCES contracts(id) ON DELETE SET NULL,
  assigned_driver_id TEXT REFERENCES driver_profiles(id) ON DELETE SET NULL,
  assigned_vehicle_id TEXT REFERENCES vehicles(id) ON DELETE SET NULL,
  linked_booking_id TEXT REFERENCES bookings(id) ON DELETE SET NULL,
  passenger_name TEXT NOT NULL,
  passenger_phone TEXT NOT NULL DEFAULT '',
  dept_name TEXT NOT NULL DEFAULT '',
  schedule_date TEXT NOT NULL,
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  title TEXT NOT NULL,
  route_text TEXT NOT NULL,
  maps_url TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  color_tag TEXT NOT NULL DEFAULT 'BLUE' CHECK (color_tag IN ('BLUE', 'EMERALD', 'AMBER', 'VIOLET', 'ROSE')),
  repeat_group_id TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'PLANNED' CHECK (status IN ('PLANNED', 'COMPLETED', 'CANCELLED')),
  created_at TEXT NOT NULL DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US'),
  updated_at TEXT NOT NULL DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US')
);

CREATE INDEX IF NOT EXISTS idx_cus_cal_owner_date ON customer_calendar_schedules(owner_account_id, schedule_date, start_time);
CREATE INDEX IF NOT EXISTS idx_cus_cal_driver_date ON customer_calendar_schedules(assigned_driver_id, schedule_date, start_time);

-- 35. Chat File & Photo Attachments (Excel, Word, PDF, Images incl. iPhone HEIC) on S3 with 2-Month Retention
CREATE TABLE IF NOT EXISTS chat_attachments (
  id TEXT PRIMARY KEY,
  message_id TEXT REFERENCES chat_messages(id) ON DELETE CASCADE,
  room_id TEXT NOT NULL REFERENCES chat_rooms(id) ON DELETE CASCADE,
  uploader_account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
  file_name TEXT NOT NULL,
  file_ext TEXT NOT NULL,
  content_type TEXT NOT NULL,
  category TEXT NOT NULL CHECK (category IN ('IMAGE', 'EXCEL', 'WORD', 'PDF')),
  size_bytes BIGINT NOT NULL DEFAULT 0,
  storage_backend TEXT NOT NULL DEFAULT 'S3' CHECK (storage_backend IN ('S3', 'S3_LOCAL_COMPAT')),
  s3_bucket TEXT NOT NULL DEFAULT '',
  s3_key TEXT NOT NULL,
  preview_s3_key TEXT NOT NULL DEFAULT '',
  is_heic BIGINT NOT NULL DEFAULT 0,
  is_expired_deleted BIGINT NOT NULL DEFAULT 0,
  expires_at TEXT NOT NULL,
  deleted_at TEXT,
  created_at TEXT NOT NULL DEFAULT TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US')
);

CREATE INDEX IF NOT EXISTS idx_chat_attachments_message ON chat_attachments(message_id);
CREATE INDEX IF NOT EXISTS idx_chat_attachments_room ON chat_attachments(room_id);
CREATE INDEX IF NOT EXISTS idx_chat_attachments_expiry ON chat_attachments(is_expired_deleted, expires_at);

-- 36. Allow extended web_notifications types (CUSTOMER_CALENDAR, INSPECTION_EXPIRY, MORNING_ALERT, etc.) on existing schemas
ALTER TABLE web_notifications DROP CONSTRAINT IF EXISTS web_notifications_notif_type_check;
ALTER TABLE customer_calendar_schedules ADD COLUMN IF NOT EXISTS linked_booking_id TEXT REFERENCES bookings(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS idx_cus_cal_linked_booking ON customer_calendar_schedules(linked_booking_id);

-- 37. Vehicle Option 2 GPS Blackbox Linkage & Car Chassis Routing Profile Fields
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS gps_provider TEXT NOT NULL DEFAULT 'APP_ONLY';
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS gps_device_id TEXT NOT NULL DEFAULT '';
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS gps_sim_note TEXT NOT NULL DEFAULT '';
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS routing_profile TEXT NOT NULL DEFAULT 'CAR_SUV_MPV';
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS allow_toll_highway BIGINT NOT NULL DEFAULT 1;
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS last_gps_source TEXT NOT NULL DEFAULT 'APP_GPS';
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS last_gps_at TEXT NOT NULL DEFAULT '';
CREATE UNIQUE INDEX IF NOT EXISTS idx_vehicles_unique_gps_device_id
  ON vehicles (UPPER(BTRIM(gps_device_id)))
  WHERE COALESCE(BTRIM(gps_device_id), '') != '';
