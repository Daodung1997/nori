-- NORI (ノリ) v0.2 Production PostgreSQL 16 DDL Migration
-- Compatible with PostgreSQL 16+ (e.g. Docker vndrivez_postgres on port 5438)

CREATE TABLE IF NOT EXISTS system_configs (
  config_key VARCHAR(64) PRIMARY KEY,
  config_value TEXT NOT NULL,
  description TEXT NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS branches (
  id VARCHAR(36) PRIMARY KEY,
  code VARCHAR(20) NOT NULL UNIQUE,
  name_vi TEXT NOT NULL,
  name_ja TEXT NOT NULL,
  name_en TEXT NOT NULL,
  region_vi TEXT NOT NULL DEFAULT '',
  region_ja TEXT NOT NULL DEFAULT '',
  region_en TEXT NOT NULL DEFAULT '',
  address TEXT NOT NULL DEFAULT '',
  manager_name TEXT NOT NULL DEFAULT '',
  phone VARCHAR(20) NOT NULL DEFAULT '',
  status VARCHAR(16) NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'INACTIVE')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS customer_profiles (
  id VARCHAR(36) PRIMARY KEY,
  profile_type VARCHAR(16) NOT NULL CHECK (profile_type IN ('CORP', 'INDIVIDUAL')),
  code VARCHAR(32) NOT NULL UNIQUE,
  name TEXT NOT NULL,
  contact_info TEXT NOT NULL DEFAULT '',
  phone VARCHAR(20) NOT NULL DEFAULT '',
  email VARCHAR(255) NOT NULL DEFAULT '',
  address TEXT NOT NULL DEFAULT '',
  general_note TEXT NOT NULL DEFAULT '',
  driver_notes_vi TEXT NOT NULL DEFAULT '',
  driver_notes_ja TEXT NOT NULL DEFAULT '',
  driver_notes_en TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS accounts (
  id VARCHAR(36) PRIMARY KEY,
  role VARCHAR(8) NOT NULL CHECK (role IN ('R01', 'R02', 'R03', 'R04', 'R05')),
  login_id VARCHAR(64) UNIQUE,
  phone VARCHAR(20) NOT NULL UNIQUE,
  email VARCHAR(255) NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  full_name TEXT NOT NULL,
  branch_id VARCHAR(36) REFERENCES branches(id) ON DELETE SET NULL,
  customer_profile_id VARCHAR(36) REFERENCES customer_profiles(id) ON DELETE SET NULL,
  admin_title TEXT NOT NULL DEFAULT '',
  dept_vi TEXT NOT NULL DEFAULT '',
  dept_ja TEXT NOT NULL DEFAULT '',
  dept_en TEXT NOT NULL DEFAULT '',
  ui_lang VARCHAR(4) NOT NULL DEFAULT 'vi' CHECK (ui_lang IN ('vi', 'ja', 'en')),
  face_id_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  status VARCHAR(16) NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'PENDING', 'LOCKED')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS corporate_member_requests (
  id VARCHAR(36) PRIMARY KEY,
  customer_profile_id VARCHAR(36) NOT NULL REFERENCES customer_profiles(id) ON DELETE CASCADE,
  account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  company_code VARCHAR(32) NOT NULL,
  full_name TEXT NOT NULL,
  phone VARCHAR(20) NOT NULL,
  email VARCHAR(255) NOT NULL,
  dept_vi TEXT NOT NULL DEFAULT '',
  status VARCHAR(16) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED')),
  reviewed_by_account_id VARCHAR(36) REFERENCES accounts(id) ON DELETE SET NULL,
  reject_reason TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  reviewed_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS vehicles (
  id VARCHAR(36) PRIMARY KEY,
  branch_id VARCHAR(36) NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
  plate_no VARCHAR(32) NOT NULL UNIQUE,
  model_name TEXT NOT NULL,
  seats INTEGER NOT NULL CHECK (seats > 0),
  min_license VARCHAR(8) NOT NULL CHECK (min_license IN ('B2', 'C', 'D', 'D2', 'E')),
  color_vi TEXT NOT NULL DEFAULT '',
  color_ja TEXT NOT NULL DEFAULT '',
  color_en TEXT NOT NULL DEFAULT '',
  current_odo_km INTEGER NOT NULL DEFAULT 0,
  idle_days INTEGER NOT NULL DEFAULT 0,
  last_active_date VARCHAR(16) NOT NULL DEFAULT '',
  gps_lat DOUBLE PRECISION NOT NULL DEFAULT 21.0285,
  gps_lng DOUBLE PRECISION NOT NULL DEFAULT 105.8542,
  gps_speed_kmh DOUBLE PRECISION NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS vehicle_maintenance_periods (
  id VARCHAR(36) PRIMARY KEY,
  vehicle_id VARCHAR(36) NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  maint_type VARCHAR(16) NOT NULL CHECK (maint_type IN ('REPAIR', 'REGISTRY', 'REPAINT')),
  from_date DATE NOT NULL,
  to_date DATE NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS vehicle_warmup_schedules (
  id VARCHAR(36) PRIMARY KEY,
  vehicle_id VARCHAR(36) NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  scheduled_date DATE NOT NULL,
  created_by_account_id VARCHAR(36) REFERENCES accounts(id) ON DELETE SET NULL,
  note TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS driver_profiles (
  id VARCHAR(36) PRIMARY KEY,
  account_id VARCHAR(36) NOT NULL UNIQUE REFERENCES accounts(id) ON DELETE CASCADE,
  branch_id VARCHAR(36) NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
  license_class VARCHAR(8) NOT NULL CHECK (license_class IN ('B2', 'C', 'D', 'D2', 'E')),
  spoken_langs_csv VARCHAR(32) NOT NULL DEFAULT 'VI',
  default_vehicle_id VARCHAR(36) REFERENCES vehicles(id) ON DELETE SET NULL,
  today_vehicle_id VARCHAR(36) REFERENCES vehicles(id) ON DELETE SET NULL,
  exp_vi TEXT NOT NULL DEFAULT '',
  exp_ja TEXT NOT NULL DEFAULT '',
  exp_en TEXT NOT NULL DEFAULT '',
  rating DOUBLE PRECISION NOT NULL DEFAULT 5.0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS driver_leave_periods (
  id VARCHAR(36) PRIMARY KEY,
  driver_id VARCHAR(36) NOT NULL REFERENCES driver_profiles(id) ON DELETE CASCADE,
  from_date DATE NOT NULL,
  to_date DATE NOT NULL,
  session VARCHAR(8) NOT NULL DEFAULT 'ALL' CHECK (session IN ('ALL', 'AM', 'PM')),
  leave_type VARCHAR(16) NOT NULL DEFAULT 'ANNUAL' CHECK (leave_type IN ('ANNUAL', 'SICK', 'PERSONAL', 'COMP')),
  note TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS contracts (
  id VARCHAR(36) PRIMARY KEY,
  customer_profile_id VARCHAR(36) NOT NULL REFERENCES customer_profiles(id) ON DELETE RESTRICT,
  name TEXT NOT NULL,
  rental_model VARCHAR(16) NOT NULL CHECK (rental_model IN ('FIXED', 'SHARED', 'SPOT')),
  start_date VARCHAR(16) NOT NULL DEFAULT '',
  end_date VARCHAR(16) NOT NULL DEFAULT '',
  auto_renew BOOLEAN NOT NULL DEFAULT FALSE,
  operating_weekdays_csv VARCHAR(64) NOT NULL DEFAULT 'mon,tue,wed,thu,fri',
  fixed_start_time VARCHAR(8) NOT NULL DEFAULT '07:30',
  fixed_end_time VARCHAR(8) NOT NULL DEFAULT '17:30',
  fixed_schedule_vi TEXT NOT NULL DEFAULT '',
  fixed_schedule_ja TEXT NOT NULL DEFAULT '',
  fixed_schedule_en TEXT NOT NULL DEFAULT '',
  target_dept TEXT NOT NULL DEFAULT '',
  approver_account_id VARCHAR(36) REFERENCES accounts(id) ON DELETE SET NULL,
  paired_driver_id VARCHAR(36) REFERENCES driver_profiles(id) ON DELETE SET NULL,
  paired_vehicle_id VARCHAR(36) REFERENCES vehicles(id) ON DELETE SET NULL,
  km_calc_mode VARCHAR(16) NOT NULL DEFAULT 'DAILY' CHECK (km_calc_mode IN ('DAILY', 'MONTHLY_POOL')),
  daily_km_limit INTEGER NOT NULL DEFAULT 100,
  monthly_km_limit INTEGER NOT NULL DEFAULT 2600,
  excess_km_rate_vnd INTEGER NOT NULL DEFAULT 12000,
  contract_note TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS contract_assigned_accounts (
  contract_id VARCHAR(36) NOT NULL REFERENCES contracts(id) ON DELETE CASCADE,
  account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  PRIMARY KEY (contract_id, account_id)
);

CREATE TABLE IF NOT EXISTS booking_sequences (
  prefix VARCHAR(4) NOT NULL CHECK (prefix IN ('CT', 'BK')),
  yymm VARCHAR(4) NOT NULL,
  last_seq INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (prefix, yymm)
);

CREATE TABLE IF NOT EXISTS bookings (
  id VARCHAR(36) PRIMARY KEY,
  booking_no VARCHAR(20) NOT NULL UNIQUE,
  branch_id VARCHAR(36) NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
  contract_id VARCHAR(36) REFERENCES contracts(id) ON DELETE SET NULL,
  customer_profile_id VARCHAR(36) REFERENCES customer_profiles(id) ON DELETE SET NULL,
  requester_account_id VARCHAR(36) REFERENCES accounts(id) ON DELETE SET NULL,
  rental_type VARCHAR(16) NOT NULL CHECK (rental_type IN ('FIXED', 'SHARED', 'SPOT', 'WALKIN')),
  is_walk_in BOOLEAN NOT NULL DEFAULT FALSE,
  passenger_name TEXT NOT NULL,
  guest_phone VARCHAR(20) NOT NULL DEFAULT '',
  guest_email VARCHAR(255) NOT NULL DEFAULT '',
  guest_lang VARCHAR(4) NOT NULL DEFAULT 'vi' CHECK (guest_lang IN ('vi', 'ja', 'en')),
  dept_name TEXT NOT NULL DEFAULT '',
  purpose TEXT NOT NULL DEFAULT '',
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  start_time VARCHAR(8) NOT NULL,
  end_time VARCHAR(8) NOT NULL,
  requested_seats INTEGER NOT NULL DEFAULT 7,
  driver_id VARCHAR(36) REFERENCES driver_profiles(id) ON DELETE SET NULL,
  vehicle_id VARCHAR(36) REFERENCES vehicles(id) ON DELETE SET NULL,
  is_substitute_bu BOOLEAN NOT NULL DEFAULT FALSE,
  original_driver_id VARCHAR(36) REFERENCES driver_profiles(id) ON DELETE SET NULL,
  original_vehicle_id VARCHAR(36) REFERENCES vehicles(id) ON DELETE SET NULL,
  color_state VARCHAR(16) NOT NULL DEFAULT 'GREEN' CHECK (color_state IN ('GREEN', 'YELLOW', 'KEEP')),
  status VARCHAR(20) NOT NULL DEFAULT 'CONFIRMED' CHECK (status IN ('PENDING_CORP', 'DRAFT', 'CONFIRMED', 'NEED_SUB', 'SUB_ASSIGNED', 'REJECTED', 'CANCELLED')),
  trip_step VARCHAR(16) NOT NULL DEFAULT 'WAITING' CHECK (trip_step IN ('WAITING', 'PICKUP', 'ONBOARD', 'DONE')),
  payment_type VARCHAR(16) NOT NULL DEFAULT 'INVOICE' CHECK (payment_type IN ('INVOICE', 'CASH')),
  cash_amount_vnd INTEGER NOT NULL DEFAULT 0,
  flight_info TEXT NOT NULL DEFAULT '',
  route_vi TEXT NOT NULL DEFAULT '',
  route_ja TEXT NOT NULL DEFAULT '',
  route_en TEXT NOT NULL DEFAULT '',
  maps_url TEXT NOT NULL DEFAULT '',
  dispatch_note TEXT NOT NULL DEFAULT '',
  reject_reason TEXT NOT NULL DEFAULT '',
  mail_sent BOOLEAN NOT NULL DEFAULT FALSE,
  from_customer_request BOOLEAN NOT NULL DEFAULT FALSE,
  gps_service_km DOUBLE PRECISION NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS monthly_off_schedules (
  id VARCHAR(36) PRIMARY KEY,
  contract_id VARCHAR(36) REFERENCES contracts(id) ON DELETE CASCADE,
  booking_id VARCHAR(36) REFERENCES bookings(id) ON DELETE CASCADE,
  vehicle_id VARCHAR(36) NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  driver_id VARCHAR(36) REFERENCES driver_profiles(id) ON DELETE SET NULL,
  off_date DATE NOT NULL,
  reported_by_account_id VARCHAR(36) REFERENCES accounts(id) ON DELETE SET NULL,
  note_vi TEXT NOT NULL DEFAULT '',
  note_ja TEXT NOT NULL DEFAULT '',
  note_en TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (vehicle_id, off_date)
);

CREATE TABLE IF NOT EXISTS daily_mileage_settlements (
  id VARCHAR(36) PRIMARY KEY,
  service_date DATE NOT NULL,
  vehicle_id VARCHAR(36) NOT NULL REFERENCES vehicles(id) ON DELETE RESTRICT,
  driver_id VARCHAR(36) NOT NULL REFERENCES driver_profiles(id) ON DELETE RESTRICT,
  contract_id VARCHAR(36) REFERENCES contracts(id) ON DELETE SET NULL,
  customer_profile_id VARCHAR(36) REFERENCES customer_profiles(id) ON DELETE SET NULL,
  gps_km DOUBLE PRECISION NOT NULL DEFAULT 0,
  adjusted_km DOUBLE PRECISION,
  adjust_reason TEXT NOT NULL DEFAULT '',
  daily_limit_km INTEGER NOT NULL DEFAULT 100,
  over_rate_vnd INTEGER NOT NULL DEFAULT 12000,
  excess_km DOUBLE PRECISION NOT NULL DEFAULT 0,
  excess_fee_vnd INTEGER NOT NULL DEFAULT 0,
  is_settled BOOLEAN NOT NULL DEFAULT FALSE,
  settled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (service_date, vehicle_id)
);

CREATE TABLE IF NOT EXISTS chat_rooms (
  id VARCHAR(36) PRIMARY KEY,
  room_type VARCHAR(16) NOT NULL CHECK (room_type IN ('TRIP_GROUP', 'CUS_ADMIN', 'DRV_ADMIN')),
  booking_id VARCHAR(36) REFERENCES bookings(id) ON DELETE SET NULL,
  customer_account_id VARCHAR(36) REFERENCES accounts(id) ON DELETE SET NULL,
  driver_id VARCHAR(36) REFERENCES driver_profiles(id) ON DELETE SET NULL,
  customer_label TEXT NOT NULL DEFAULT '',
  driver_label TEXT NOT NULL DEFAULT '',
  booking_no_label VARCHAR(20) NOT NULL DEFAULT '',
  plate_no_label VARCHAR(32) NOT NULL DEFAULT '',
  title_vi TEXT NOT NULL DEFAULT '',
  title_ja TEXT NOT NULL DEFAULT '',
  title_en TEXT NOT NULL DEFAULT '',
  sub_vi TEXT NOT NULL DEFAULT '',
  sub_ja TEXT NOT NULL DEFAULT '',
  sub_en TEXT NOT NULL DEFAULT '',
  is_substitute_bu BOOLEAN NOT NULL DEFAULT FALSE,
  unread_admin INTEGER NOT NULL DEFAULT 0,
  unread_cus INTEGER NOT NULL DEFAULT 0,
  unread_drv INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS chat_messages (
  id VARCHAR(36) PRIMARY KEY,
  room_id VARCHAR(36) NOT NULL REFERENCES chat_rooms(id) ON DELETE CASCADE,
  sender_account_id VARCHAR(36) REFERENCES accounts(id) ON DELETE SET NULL,
  sender_role VARCHAR(16) NOT NULL CHECK (sender_role IN ('CUS', 'DRV', 'ADMIN')),
  sender_name TEXT NOT NULL,
  orig_lang VARCHAR(4) NOT NULL CHECK (orig_lang IN ('vi', 'ja', 'en')),
  orig_text TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS chat_message_translations (
  message_id VARCHAR(36) NOT NULL REFERENCES chat_messages(id) ON DELETE CASCADE,
  lang VARCHAR(4) NOT NULL CHECK (lang IN ('vi', 'ja', 'en')),
  translated_text TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (message_id, lang)
);

CREATE TABLE IF NOT EXISTS otp_verifications (
  id VARCHAR(36) PRIMARY KEY,
  email VARCHAR(255) NOT NULL,
  purpose VARCHAR(16) NOT NULL CHECK (purpose IN ('RESET_PW', 'CHANGE_PW')),
  otp_code VARCHAR(12) NOT NULL,
  attempt_count INTEGER NOT NULL DEFAULT 0,
  is_invalidated BOOLEAN NOT NULL DEFAULT FALSE,
  expires_at TIMESTAMPTZ NOT NULL,
  cooldown_until TIMESTAMPTZ NOT NULL,
  consumed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS web_notifications (
  id VARCHAR(36) PRIMARY KEY,
  notif_type VARCHAR(24) NOT NULL CHECK (notif_type IN ('SUB_REMINDER', 'NEW_BOOKING', 'DRIVER_LEAVE', 'VEHICLE_MAINT', 'MONTHLY_OFF')),
  title_vi TEXT NOT NULL,
  title_ja TEXT NOT NULL,
  title_en TEXT NOT NULL,
  desc_vi TEXT NOT NULL,
  desc_ja TEXT NOT NULL,
  desc_en TEXT NOT NULL,
  target_route TEXT NOT NULL DEFAULT '/scr_web_004',
  ref_key VARCHAR(128) UNIQUE,
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS email_outbox_logs (
  id VARCHAR(36) PRIMARY KEY,
  template_id VARCHAR(32) NOT NULL,
  recipient_email VARCHAR(255) NOT NULL,
  lang VARCHAR(4) NOT NULL CHECK (lang IN ('vi', 'ja', 'en')),
  subject TEXT NOT NULL,
  body TEXT NOT NULL,
  related_entity_id VARCHAR(64) NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS sub_reminders (
  id VARCHAR(36) PRIMARY KEY,
  booking_id VARCHAR(36) NOT NULL,
  booking_no VARCHAR(24) NOT NULL,
  passenger TEXT NOT NULL,
  service_date VARCHAR(16) NOT NULL,
  start_time VARCHAR(8) NOT NULL,
  end_time VARCHAR(8) NOT NULL,
  sent_at VARCHAR(16) NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
