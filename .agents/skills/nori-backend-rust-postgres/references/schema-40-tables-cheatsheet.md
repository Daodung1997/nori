# NORI PostgreSQL 16 Schema Cheatsheet (40 Tables · 47 Indexes)

Source DDL: `api-server/migrations_postgres/0001_init_postgres.sql`.

## 1. Identity, Security & System Config (6 Tables)
- **`accounts`**: `id` PK, `role` (`R01..R05`), `login_id` UK (`R01`), `phone` UK, `email` UK, `password_hash` (Argon2id), `full_name`, `customer_profile_id` FK, `dept_vi/ja/en` (display title only, NOT RBAC!), `ui_lang`, `face_id_enabled`, `senior_ui_mode`, `status` (`ACTIVE|PENDING|LOCKED`).
- **`refresh_tokens`**: `id` PK, `account_id` FK, `token_hash` UK (SHA-256), `family_id`, `expires_at`, `revoked_at`.
- **`otp_verifications`**: `id` PK, `email`, `purpose`, `otp_code`, `attempt_count` (invalidated at `>= 5`), `expires_at` (`+300s`), `cooldown_until` (`+60s`), `consumed_at`.
- **`corporate_member_requests`**: `id` PK, `customer_profile_id` FK, `account_id` FK, `company_code`, `status` (`PENDING|APPROVED|REJECTED`), `reviewed_by_account_id`.
- **`system_configs`**: `config_key` PK, `config_value` (`turnaround_buffer_minutes`, `vehicle_idle_threshold_days`, `dispatch_hotline_phone`, `map_engine_*`, `ocr_*`, `morning_last_*`, seed version flags).
- **`branches`**: `id` PK, `code` UK (`HN`, `HP`, ...), `name_vi/ja/en`, `status` (`ACTIVE|INACTIVE`).

## 2. Fleet, Customers & Contracts (9 Tables)
- **`vehicles`**: `id` PK, `branch_id` FK, `plate_no` UK, `model_name`, `seats`, `min_license` (`B2|C|D|D2|E`), `current_odo_km`, `idle_days`, `inspection_expiry_date`, `fuel_type` (`GASOLINE|DIESEL`), `fuel_norm_l_per_100km` (technical suggestion only), `gps_device_imei`, `gps_hardware_vendor`, `gps_sim_phone`.
- **`vehicle_maintenance_periods`**: `id` PK, `vehicle_id` FK, `maint_type` (`REPAIR|REGISTRY|REPAINT`), `from_date`, `to_date` (pushes overlapping `CONFIRMED` bookings to `NEED_SUB`).
- **`vehicle_warmup_schedules`**: `id` PK, `vehicle_id` FK, `scheduled_date` (depot battery warmup when `idle_days >= 5`; never pushed to Driver App).
- **`driver_profiles`**: `id` PK (`D01..`), `account_id` FK (`1:1` with `R02`), `branch_id` FK, `license_class`, `spoken_langs_csv`, `default_vehicle_id` FK (`1:1` pair), `today_vehicle_id` FK (same-day BU swap).
- **`driver_leave_periods`**: `id` PK, `driver_id` FK, `from_date`, `to_date`, `session` (`ALL|AM|PM`), `leave_type`.
- **`customer_profiles`**: `id` PK (`CP-01..`), `profile_type` (`CORP|INDIVIDUAL`), `code` UK (`SAKURA-VN` or `IND-xxxx`), `name`, `contact_info`, `driver_notes_vi/ja/en`.
- **`contracts`**: `id` PK (`C01..`), `customer_profile_id` FK, `name`, `rental_model` (`FIXED|SHARED|SPOT`), `start_date`, `end_date`, `operating_weekdays_csv`, `fixed_start_time`, `fixed_end_time`, `approver_account_id` FK (`R03`), `paired_driver_id` FK, `paired_vehicle_id` FK, `km_calc_mode` (`DAILY|MONTHLY_POOL`), `daily_km_limit`, `monthly_km_limit` (`Km contract`; `0` preserved for `SPOT`), `excess_km_rate_vnd`.
- **`contract_assigned_accounts`**: `(contract_id, account_id)` PK.
- **`sub_reminders`**: `id` PK, `booking_id` FK, substitute BU tracking reminders.

## 3. Schedules, Dispatch, Operations & Mileage (8 Tables)
- **`booking_sequences`**: `(prefix, yymm)` PK (`CT` for contract trips, `BK` for walk-in/spot), `last_seq`.
- **`bookings`**: `id` PK, `booking_no` UK, `branch_id`, `contract_id`, `customer_profile_id`, `requester_account_id`, `rental_type`, `passenger_name`, `start_date`, `end_date`, `start_time`, `end_time`, `driver_id`, `vehicle_id`, `is_substitute_bu`, `color_state` (`GREEN|YELLOW|KEEP`), `status` (`PENDING_CORP|DRAFT|CONFIRMED|NEED_SUB|SUB_ASSIGNED|REJECTED|CANCELLED`), `trip_step` (`WAITING|PICKUP|ONBOARD|DONE`), `odo_start_km`, `odo_end_km`, `actual_pickup_time`, `actual_dropoff_time`, `gps_service_km`, `payment_type` (`INVOICE|CASH`), `cash_amount_vnd`, `flight_info`, `mail_sent`.
- **`customer_calendar_schedules`**: `id` PK (`CAL-..`), `owner_account_id` FK, `customer_profile_id` FK, `service_date`, `start_time`, `end_time`, `assigned_driver_id`, `assigned_vehicle_id`, `linked_booking_id` FK (`1:1` sync with `bookings.id`), `status` (`PLANNED|CANCELLED`).
- **`monthly_off_schedules`**: `id` PK, `contract_id`, `booking_id`, `vehicle_id`, `driver_id`, `off_date` (releases `FIXED` car/driver into `MONTHLY_OFF_POOL`).
- **`driver_checkins`**: `id` PK, `driver_id`, `vehicle_id`, `checkin_date`, `checkin_time`, `app_lat/lng`, `vehicle_lat/lng`, `distance_app_to_vehicle_m`.
- **`morning_route_baselines`**: `00:00` baseline ETA & coordinates to first pickup of the day.
- **`morning_noshow_alerts`**: `15-minute` (`05:00–23:45`) movement scan alerts + operator call resolution (`NO_ANSWER_NEED_SUB` -> `NEED_SUB`).
- **`daily_mileage_settlements`**: `id` PK, `service_date`, `vehicle_id`, `driver_id`, `contract_id`, `gps_km`, `adjusted_km`, `adjust_reason`, `daily_limit_km`, `over_rate_vnd`, `excess_km`, `excess_fee_vnd`, `is_settled`.

## 4. Billing `24–23`, Fuel 3-Tier & Daily Working Reports (6 Tables)
- **`contract_billing_terms`**: `contract_id` PK, `cca_no`, `cutoff_start_day` (`24`), `cutoff_end_day` (`23`), `base_monthly_fee_vnd`, `weekday_start_time` (`08:00`), `weekday_end_time` (`20:00`), `weekend_start_time` (`08:00`), `weekend_end_time` (`17:00`), `ot_hourly_rate_vnd`, `sunday_sub_day_rate_vnd`, `national_holiday_rate_vnd`, `overnight_rate_vnd`, `vat_percent` (`8|10|0`).
- **`contract_fuel_term_revisions`**: `id` PK, `contract_id` FK, `effective_month` (`YYYY-MM`), `fuel_norm_l_per_100km`, `price_mode` (`MONTHLY_TABLE|CONTRACT_FIXED`), `fixed_price_ex_vat_vnd`, `note` (lookup latest `effective_month <= billing_month`).
- **`monthly_fuel_prices`**: `billing_month` PK (`YYYY-MM`), `gasoline_ex_vat_vnd`, `diesel_ex_vat_vnd`.
- **`driver_daily_working_reports`**: `id` PK, `report_date`, `vehicle_id`, `driver_id`, `rental_pay_mode` (`MONTHLY|SPOT|PAY_NOW|PAY_LATER`), `odo_start_km`, `odo_end_km`, `parking_bridge_fee_vnd`, `acv_airport_fee_vnd`, `vetc_ex_vat_vnd`, `refuel_odo_km`, `refuel_station`, `fuel_gasoline_liters`, `fuel_diesel_liters`, `checklist_json` (16 items), `passenger_signed_name`, `status`.
- **`driver_trip_leg_logs`**: `id` PK, `report_id` FK, `leg_seq`, `from_place`, `to_place`, `start_time`, `end_time`, `odo_start_km`, `odo_end_km`, `parking_toll_fee_vnd`, `acv_airport_fee_vnd`, `vetc_ex_vat_vnd`.
- **`vetc_transactions`**: `id` PK, `vehicle_id`, `plate_no`, `pass_time`, `station_name`, `amount_inc_vat_vnd`, `amount_ex_vat_vnd` (`Sheet E` reconciliation).

## 5. Chat, Notifications, Email & OTA Binary Chunks (11 Tables)
- **`chat_rooms`** (`TRIP_GROUP|CUS_ADMIN|DRV_ADMIN`), **`chat_messages`**, **`chat_message_translations`**, **`chat_attachments`** (S3 metadata, 60-day retention).
- **`web_notifications`**, **`app_notifications`** (trilingual `title_vi/ja/en`, `body_vi/ja/en`), **`smtp_settings`**, **`email_outbox_logs`**.
- **`app_versions`**, **`app_release_blobs`**, **`app_release_chunks`** (2MB bytea chunks for container-safe APK/IPA hosting).
