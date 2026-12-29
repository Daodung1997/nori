use std::collections::{HashMap, HashSet};

use chrono::NaiveDate;
use serde::Deserialize;
use sqlx::PgPool;

use crate::{
    domain::validation::{dates_between, parse_hhmm, validate_date_range, validate_within_contract},
    error::ApiError,
};

#[derive(Debug, Clone, Deserialize)]
pub struct SnapshotMaintItem {
    pub vehicle_id: String,
    pub maint_type: String,
    pub from_date: String,
    pub to_date: String,
    pub plate_no: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct SnapshotInspExpiredItem {
    pub vehicle_id: String,
    pub plate_no: String,
    pub inspection_expiry_date: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct SnapshotLeaveItem {
    pub driver_id: String,
    pub session: String,
    pub from_date: String,
    pub to_date: String,
    pub drv_name: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct SnapshotBookingItem {
    pub id: String,
    pub booking_no: String,
    pub vehicle_id: Option<String>,
    pub driver_id: Option<String>,
    pub rental_type: String,
    pub is_substitute_bu: i64,
    pub status: String,
    pub start_date: String,
    pub end_date: String,
    pub start_time: String,
    pub end_time: String,
    #[serde(skip)]
    pub start_min: i32,
    #[serde(skip)]
    pub end_min: i32,
}

#[derive(Debug, Clone, Deserialize)]
pub struct SnapshotCalItem {
    pub id: String,
    pub owner_account_id: String,
    pub customer_profile_id: Option<String>,
    pub assigned_driver_id: Option<String>,
    pub assigned_vehicle_id: Option<String>,
    pub linked_booking_id: Option<String>,
    pub passenger_name: String,
    pub schedule_date: String,
    pub start_time: String,
    pub end_time: String,
    #[serde(skip)]
    pub start_min: i32,
    #[serde(skip)]
    pub end_min: i32,
}

#[derive(Debug, Clone, Deserialize)]
pub struct SnapshotFixedContractItem {
    pub id: String,
    pub customer_profile_id: String,
    pub name: String,
    pub start_date: String,
    pub end_date: String,
    pub operating_weekdays_csv: String,
    pub fixed_start_time: String,
    pub fixed_end_time: String,
    pub paired_driver_id: Option<String>,
    pub paired_vehicle_id: Option<String>,
    pub eff_vehicle_id: Option<String>,
    #[serde(skip)]
    pub fst_min: i32,
    #[serde(skip)]
    pub fet_min: i32,
}

#[derive(Debug, Clone, Deserialize)]
struct SnapshotMonthlyOffRaw {
    off_date: String,
    contract_id: Option<String>,
    vehicle_id: Option<String>,
    driver_id: Option<String>,
}

#[derive(Debug, Deserialize)]
struct SnapshotPayloadRaw {
    buffer_min: String,
    maint: Vec<SnapshotMaintItem>,
    insp_expired: Vec<SnapshotInspExpiredItem>,
    leaves: Vec<SnapshotLeaveItem>,
    bookings: Vec<SnapshotBookingItem>,
    cal_schedules: Vec<SnapshotCalItem>,
    fixed_contracts: Vec<SnapshotFixedContractItem>,
    all_fixed_vehicles: Vec<String>,
    monthly_offs: Vec<SnapshotMonthlyOffRaw>,
}

/// High-speed single-query in-memory conflict evaluator for Dispatch dropdowns & availability grids.
/// Eliminates N+1 * M-day remote SQL round-trips (reducing 350+ queries to 1 single CTE JSON query).
pub struct DispatchConflictSnapshot {
    pub end_date: String,
    pub req_start_min: i32,
    pub req_end_min: i32,
    pub buffer_min: i32,
    pub window_days: Vec<(NaiveDate, String)>,
    maint_by_vehicle: HashMap<String, Vec<SnapshotMaintItem>>,
    insp_expired_by_vehicle: HashMap<String, SnapshotInspExpiredItem>,
    leaves_by_driver: HashMap<String, Vec<SnapshotLeaveItem>>,
    conflict_bookings: Vec<SnapshotBookingItem>,
    conflict_booking_idxs_by_veh: HashMap<String, Vec<usize>>,
    conflict_booking_idxs_by_drv: HashMap<String, Vec<usize>>,
    all_active_bookings_by_veh: HashMap<String, Vec<SnapshotBookingItem>>,
    cal_by_vehicle: HashMap<String, Vec<SnapshotCalItem>>,
    cal_by_driver: HashMap<String, Vec<SnapshotCalItem>>,
    fixed_by_vehicle: HashMap<String, Vec<SnapshotFixedContractItem>>,
    fixed_by_driver: HashMap<String, Vec<SnapshotFixedContractItem>>,
    vehicles_with_any_fixed_contract: HashSet<String>,
    moff_veh_dates: HashSet<(String, String)>,
    moff_drv_dates: HashSet<(String, String)>,
    moff_contract_dates: HashSet<(String, String)>,
    vehicles_with_window_moff: HashSet<String>,
}

impl DispatchConflictSnapshot {
    pub async fn load(
        pool: &PgPool,
        start_date: &str,
        end_date: &str,
        start_time: &str,
        end_time: &str,
        exclude_booking_id: Option<&str>,
    ) -> Result<Self, ApiError> {
        let (sd, ed) = validate_date_range(start_date, end_date)?;
        let req_start_min = parse_hhmm(start_time)?;
        let req_end_min = parse_hhmm(end_time)?;
        let excl = exclude_booking_id.map(str::trim).unwrap_or("");

        let raw_json: String = crate::db::query_scalar(
            "SELECT CAST(json_build_object(
                'buffer_min', COALESCE(
                    (SELECT config_value FROM system_configs WHERE config_key = 'turnaround_buffer_minutes' LIMIT 1),
                    '0'
                ),
                'maint', COALESCE((
                    SELECT json_agg(json_build_object(
                        'vehicle_id', m.vehicle_id,
                        'maint_type', m.maint_type,
                        'from_date', m.from_date,
                        'to_date', m.to_date,
                        'plate_no', COALESCE(v.plate_no, m.vehicle_id)
                    ))
                    FROM vehicle_maintenance_periods m
                    LEFT JOIN vehicles v ON v.id = m.vehicle_id
                    WHERE NOT (m.to_date < ? OR m.from_date > ?)
                ), '[]'::json),
                'insp_expired', COALESCE((
                    SELECT json_agg(json_build_object(
                        'vehicle_id', v.id,
                        'plate_no', v.plate_no,
                        'inspection_expiry_date', COALESCE(v.inspection_expiry_date, '')
                    ))
                    FROM vehicles v
                    WHERE COALESCE(v.inspection_expiry_date, '') != '' AND v.inspection_expiry_date < ?
                ), '[]'::json),
                'leaves', COALESCE((
                    SELECT json_agg(json_build_object(
                        'driver_id', l.driver_id,
                        'session', l.session,
                        'from_date', l.from_date,
                        'to_date', l.to_date,
                        'drv_name', COALESCE(a.full_name, l.driver_id)
                    ))
                    FROM driver_leave_periods l
                    LEFT JOIN driver_profiles dp ON dp.id = l.driver_id
                    LEFT JOIN accounts a ON a.id = dp.account_id
                    WHERE NOT (l.to_date < ? OR l.from_date > ?)
                ), '[]'::json),
                'bookings', COALESCE((
                    SELECT json_agg(json_build_object(
                        'id', b.id,
                        'booking_no', b.booking_no,
                        'vehicle_id', b.vehicle_id,
                        'driver_id', b.driver_id,
                        'rental_type', b.rental_type,
                        'is_substitute_bu', b.is_substitute_bu,
                        'status', b.status,
                        'start_date', b.start_date,
                        'end_date', b.end_date,
                        'start_time', b.start_time,
                        'end_time', b.end_time
                    ) ORDER BY b.start_time ASC)
                    FROM bookings b
                    WHERE b.id != ?
                      AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                      AND NOT (b.end_date < ? OR b.start_date > ?)
                ), '[]'::json),
                'cal_schedules', COALESCE((
                    SELECT json_agg(json_build_object(
                        'id', c.id,
                        'owner_account_id', c.owner_account_id,
                        'customer_profile_id', c.customer_profile_id,
                        'assigned_driver_id', c.assigned_driver_id,
                        'assigned_vehicle_id', c.assigned_vehicle_id,
                        'linked_booking_id', c.linked_booking_id,
                        'passenger_name', c.passenger_name,
                        'schedule_date', c.schedule_date,
                        'start_time', c.start_time,
                        'end_time', c.end_time
                    ))
                    FROM customer_calendar_schedules c
                    WHERE c.status != 'CANCELLED'
                      AND c.schedule_date >= ?
                      AND c.schedule_date <= ?
                      AND (c.linked_booking_id IS NULL OR c.linked_booking_id != ?)
                ), '[]'::json),
                'fixed_contracts', COALESCE((
                    SELECT json_agg(json_build_object(
                        'id', ct.id,
                        'customer_profile_id', ct.customer_profile_id,
                        'name', ct.name,
                        'start_date', ct.start_date,
                        'end_date', ct.end_date,
                        'operating_weekdays_csv', ct.operating_weekdays_csv,
                        'fixed_start_time', ct.fixed_start_time,
                        'fixed_end_time', ct.fixed_end_time,
                        'paired_driver_id', ct.paired_driver_id,
                        'paired_vehicle_id', ct.paired_vehicle_id,
                        'eff_vehicle_id', COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
                    ))
                    FROM contracts ct
                    LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
                    WHERE ct.rental_model = 'FIXED'
                      AND NOT (ct.end_date < ? OR ct.start_date > ?)
                ), '[]'::json),
                'all_fixed_vehicles', COALESCE((
                    SELECT json_agg(DISTINCT ct.paired_vehicle_id)
                    FROM contracts ct
                    WHERE ct.rental_model = 'FIXED' AND ct.paired_vehicle_id IS NOT NULL
                ), '[]'::json),
                'monthly_offs', COALESCE((
                    SELECT json_agg(json_build_object(
                        'off_date', mo.off_date,
                        'contract_id', mo.contract_id,
                        'vehicle_id', mo.vehicle_id,
                        'driver_id', mo.driver_id
                    ))
                    FROM monthly_off_schedules mo
                    WHERE mo.off_date >= ? AND mo.off_date <= ?
                ), '[]'::json)
            ) AS TEXT)",
        )
        .bind(start_date)
        .bind(end_date)
        .bind(end_date)
        .bind(start_date)
        .bind(end_date)
        .bind(excl)
        .bind(start_date)
        .bind(end_date)
        .bind(start_date)
        .bind(end_date)
        .bind(excl)
        .bind(start_date)
        .bind(end_date)
        .bind(start_date)
        .bind(end_date)
        .fetch_one(pool)
        .await?;

        let parsed: SnapshotPayloadRaw = serde_json::from_str(&raw_json)
            .map_err(|e| ApiError::internal(format!("conflict snapshot parse error: {}", e)))?;

        Ok(Self::from_raw(
            sd,
            ed,
            end_date.to_string(),
            req_start_min,
            req_end_min,
            parsed,
        ))
    }

    fn from_raw(
        sd: NaiveDate,
        ed: NaiveDate,
        end_date: String,
        req_start_min: i32,
        req_end_min: i32,
        raw: SnapshotPayloadRaw,
    ) -> Self {
        let buffer_min = raw.buffer_min.parse::<i32>().unwrap_or(0);
        // Cap enumerated window days to 366 days so extreme multi-year spans stay sub-millisecond
        let capped_ed = ed.min(sd + chrono::Duration::days(366));
        let window_days: Vec<(NaiveDate, String)> = dates_between(sd, capped_ed)
            .into_iter()
            .map(|d| (d, d.format("%Y-%m-%d").to_string()))
            .collect();

        let mut maint_by_vehicle: HashMap<String, Vec<SnapshotMaintItem>> = HashMap::new();
        for m in raw.maint {
            maint_by_vehicle
                .entry(m.vehicle_id.clone())
                .or_default()
                .push(m);
        }

        let mut insp_expired_by_vehicle = HashMap::new();
        for i in raw.insp_expired {
            insp_expired_by_vehicle
                .entry(i.vehicle_id.clone())
                .or_insert(i);
        }

        let mut leaves_by_driver: HashMap<String, Vec<SnapshotLeaveItem>> = HashMap::new();
        for l in raw.leaves {
            leaves_by_driver
                .entry(l.driver_id.clone())
                .or_default()
                .push(l);
        }

        let mut conflict_bookings = Vec::new();
        let mut conflict_booking_idxs_by_veh: HashMap<String, Vec<usize>> = HashMap::new();
        let mut conflict_booking_idxs_by_drv: HashMap<String, Vec<usize>> = HashMap::new();
        let mut all_active_bookings_by_veh: HashMap<String, Vec<SnapshotBookingItem>> =
            HashMap::new();

        for mut b in raw.bookings {
            b.start_min = parse_hhmm(&b.start_time).unwrap_or(0);
            b.end_min = parse_hhmm(&b.end_time).unwrap_or(24 * 60);

            if let Some(ref v) = b.vehicle_id {
                let v_trim = v.trim();
                if !v_trim.is_empty() {
                    all_active_bookings_by_veh
                        .entry(v_trim.to_string())
                        .or_default()
                        .push(b.clone());
                }
            }

            if matches!(
                b.status.as_str(),
                "CONFIRMED" | "SUB_ASSIGNED" | "NEED_SUB"
            ) {
                let idx = conflict_bookings.len();
                if let Some(ref v) = b.vehicle_id {
                    let v_trim = v.trim();
                    if !v_trim.is_empty() {
                        conflict_booking_idxs_by_veh
                            .entry(v_trim.to_string())
                            .or_default()
                            .push(idx);
                    }
                }
                if let Some(ref d) = b.driver_id {
                    let d_trim = d.trim();
                    if !d_trim.is_empty() {
                        conflict_booking_idxs_by_drv
                            .entry(d_trim.to_string())
                            .or_default()
                            .push(idx);
                    }
                }
                conflict_bookings.push(b);
            }
        }

        let mut cal_by_vehicle: HashMap<String, Vec<SnapshotCalItem>> = HashMap::new();
        let mut cal_by_driver: HashMap<String, Vec<SnapshotCalItem>> = HashMap::new();
        for mut c in raw.cal_schedules {
            c.start_min = parse_hhmm(&c.start_time).unwrap_or(0);
            c.end_min = parse_hhmm(&c.end_time).unwrap_or(24 * 60);
            if let Some(ref v) = c.assigned_vehicle_id {
                let vt = v.trim();
                if !vt.is_empty() {
                    cal_by_vehicle.entry(vt.to_string()).or_default().push(c.clone());
                }
            }
            if let Some(ref d) = c.assigned_driver_id {
                let dt = d.trim();
                if !dt.is_empty() {
                    cal_by_driver.entry(dt.to_string()).or_default().push(c);
                }
            }
        }

        let mut fixed_by_vehicle: HashMap<String, Vec<SnapshotFixedContractItem>> = HashMap::new();
        let mut fixed_by_driver: HashMap<String, Vec<SnapshotFixedContractItem>> = HashMap::new();
        for mut ct in raw.fixed_contracts {
            ct.fst_min = parse_hhmm(&ct.fixed_start_time).unwrap_or(0);
            ct.fet_min = parse_hhmm(&ct.fixed_end_time).unwrap_or(24 * 60);
            if let Some(ref v) = ct.eff_vehicle_id {
                let vt = v.trim();
                if !vt.is_empty() {
                    fixed_by_vehicle
                        .entry(vt.to_string())
                        .or_default()
                        .push(ct.clone());
                }
            }
            if let Some(ref d) = ct.paired_driver_id {
                let dt = d.trim();
                if !dt.is_empty() {
                    fixed_by_driver.entry(dt.to_string()).or_default().push(ct);
                }
            }
        }

        let vehicles_with_any_fixed_contract: HashSet<String> = raw
            .all_fixed_vehicles
            .into_iter()
            .filter(|s| !s.trim().is_empty())
            .collect();

        let mut moff_veh_dates = HashSet::new();
        let mut moff_drv_dates = HashSet::new();
        let mut moff_contract_dates = HashSet::new();
        let mut vehicles_with_window_moff = HashSet::new();

        for mo in raw.monthly_offs {
            let dt = mo.off_date;
            if let Some(v) = mo.vehicle_id.filter(|s| !s.trim().is_empty()) {
                vehicles_with_window_moff.insert(v.clone());
                moff_veh_dates.insert((v, dt.clone()));
            }
            if let Some(d) = mo.driver_id.filter(|s| !s.trim().is_empty()) {
                moff_drv_dates.insert((d, dt.clone()));
            }
            if let Some(c) = mo.contract_id.filter(|s| !s.trim().is_empty()) {
                moff_contract_dates.insert((c, dt));
            }
        }

        Self {
            end_date,
            req_start_min,
            req_end_min,
            buffer_min,
            window_days,
            maint_by_vehicle,
            insp_expired_by_vehicle,
            leaves_by_driver,
            conflict_bookings,
            conflict_booking_idxs_by_veh,
            conflict_booking_idxs_by_drv,
            all_active_bookings_by_veh,
            cal_by_vehicle,
            cal_by_driver,
            fixed_by_vehicle,
            fixed_by_driver,
            vehicles_with_any_fixed_contract,
            moff_veh_dates,
            moff_drv_dates,
            moff_contract_dates,
            vehicles_with_window_moff,
        }
    }

    pub fn vehicle_has_monthly_off(&self, vehicle_id: &str) -> bool {
        self.vehicles_with_window_moff.contains(vehicle_id)
    }

    /// Restricts `window_days` to a comma-separated list of explicit `YYYY-MM-DD` dates
    /// (e.g. `T2–T6` or `T2–T7` schedule creation) so off-pattern days do not trigger false conflicts.
    pub fn filter_window_dates(&mut self, target_dates_csv: Option<&str>) {
        let Some(csv) = target_dates_csv.map(str::trim).filter(|s| !s.is_empty()) else {
            return;
        };
        let allowed: HashSet<String> = csv
            .split(',')
            .map(str::trim)
            .filter(|s| s.len() == 10)
            .map(ToString::to_string)
            .collect();
        if allowed.is_empty() {
            return;
        }
        self.window_days.retain(|(_, iso)| allowed.contains(iso));
        if let Some((_, last_iso)) = self.window_days.last() {
            self.end_date = last_iso.clone();
        }
    }

    pub fn vehicle_has_any_fixed_contract(&self, vehicle_id: &str) -> bool {
        self.vehicles_with_any_fixed_contract.contains(vehicle_id)
    }

    pub fn driver_has_any_leave_in_window(&self, driver_id: &str) -> bool {
        let Some(leaves) = self.leaves_by_driver.get(driver_id) else {
            return false;
        };
        leaves.iter().any(|l| {
            self.window_days.iter().any(|(_, ds)| {
                ds.as_str() >= l.from_date.as_str() && ds.as_str() <= l.to_date.as_str()
            })
        })
    }

    pub fn vehicle_same_day_trips(&self, vehicle_id: &str) -> Vec<serde_json::Value> {
        let has_moff = self.vehicle_has_monthly_off(vehicle_id);
        let Some(list) = self.all_active_bookings_by_veh.get(vehicle_id) else {
            return Vec::new();
        };
        list.iter()
            .filter(|bk| !(bk.rental_type == "FIXED" && has_moff))
            .map(|bk| {
                serde_json::json!({
                    "id": bk.id,
                    "booking_no": bk.booking_no,
                    "start": bk.start_time,
                    "end": bk.end_time,
                })
            })
            .collect()
    }

    fn is_fixed_trip_monthly_off(
        &self,
        rental_type: &str,
        is_substitute_bu: i64,
        vehicle_id: Option<&str>,
        driver_id: Option<&str>,
        day_str: &str,
    ) -> bool {
        if !rental_type.eq_ignore_ascii_case("FIXED") || is_substitute_bu != 0 {
            return false;
        }
        if let Some(v) = vehicle_id.map(str::trim).filter(|s| !s.is_empty()) {
            if self
                .moff_veh_dates
                .contains(&(v.to_string(), day_str.to_string()))
            {
                return true;
            }
        }
        if let Some(d) = driver_id.map(str::trim).filter(|s| !s.is_empty()) {
            if self
                .moff_drv_dates
                .contains(&(d.to_string(), day_str.to_string()))
            {
                return true;
            }
        }
        false
    }

    fn has_contract_monthly_off(
        &self,
        day_str: &str,
        contract_id: &str,
        eff_vid: Option<&str>,
        paired_did: Option<&str>,
    ) -> bool {
        if self
            .moff_contract_dates
            .contains(&(contract_id.to_string(), day_str.to_string()))
        {
            return true;
        }
        if let Some(v) = eff_vid.map(str::trim).filter(|s| !s.is_empty()) {
            if self
                .moff_veh_dates
                .contains(&(v.to_string(), day_str.to_string()))
            {
                return true;
            }
        }
        if let Some(d) = paired_did.map(str::trim).filter(|s| !s.is_empty()) {
            if self
                .moff_drv_dates
                .contains(&(d.to_string(), day_str.to_string()))
            {
                return true;
            }
        }
        false
    }

    /// Evaluates Driver / Vehicle resource conflict in pure RAM (0 SQL queries).
    /// Returns `Some(conflict_reason_vi)` if busy/unavailable, or `None` if available.
    pub fn check_resource_conflict(
        &self,
        vehicle_id: Option<&str>,
        driver_id: Option<&str>,
        customer_profile_id: Option<&str>,
    ) -> Option<String> {
        let vid = vehicle_id.map(str::trim).filter(|s| !s.is_empty());
        let did = driver_id.map(str::trim).filter(|s| !s.is_empty());
        let req_cprof = customer_profile_id
            .map(str::trim)
            .filter(|s| !s.is_empty());

        // 2. Vehicle Maintenance + 2b. Inspection Expiry
        if let Some(v) = vid {
            if let Some(maints) = self.maint_by_vehicle.get(v) {
                for m in maints {
                    let hits_active_day = self.window_days.iter().any(|(_, ds)| {
                        ds.as_str() >= m.from_date.as_str() && ds.as_str() <= m.to_date.as_str()
                    });
                    if hits_active_day {
                        return Some(format!(
                            "Xe {} đang khóa bảo dưỡng ({}: {} → {})",
                            m.plate_no, m.maint_type, m.from_date, m.to_date
                        ));
                    }
                }
            }
            if let Some(i) = self.insp_expired_by_vehicle.get(v) {
                if !self.end_date.is_empty() && i.inspection_expiry_date <= self.end_date {
                    return Some(format!(
                        "Xe {} hết hạn đăng kiểm ({}) trước ngày hoàn thành chuyến ({})",
                        i.plate_no, i.inspection_expiry_date, self.end_date
                    ));
                }
            }
        }

        // 3. Driver Leave periods (ALL / AM / PM)
        if let Some(d) = did {
            if let Some(leaves) = self.leaves_by_driver.get(d) {
                for l in leaves {
                    let hits_active_day = self.window_days.iter().any(|(_, ds)| {
                        ds.as_str() >= l.from_date.as_str() && ds.as_str() <= l.to_date.as_str()
                    });
                    if !hits_active_day {
                        continue;
                    }
                    let (lv_start, lv_end) = match l.session.as_str() {
                        "AM" => (0, 12 * 60),
                        "PM" => (12 * 60, 24 * 60),
                        _ => (0, 24 * 60),
                    };
                    if self.req_start_min < lv_end && self.req_end_min > lv_start {
                        return Some(format!(
                            "Tài xế {} đang nghỉ phép ca {} ({} → {})",
                            l.drv_name, l.session, l.from_date, l.to_date
                        ));
                    }
                }
            }
        }

        // 4. Overlapping active bookings day-by-day
        if vid.is_some() || did.is_some() {
            let mut cand_idxs: Vec<usize> = Vec::new();
            if let Some(v) = vid {
                if let Some(ixs) = self.conflict_booking_idxs_by_veh.get(v) {
                    cand_idxs.extend_from_slice(ixs);
                }
            }
            if let Some(d) = did {
                if let Some(ixs) = self.conflict_booking_idxs_by_drv.get(d) {
                    for &ix in ixs {
                        if !cand_idxs.contains(&ix) {
                            cand_idxs.push(ix);
                        }
                    }
                }
            }

            if !cand_idxs.is_empty() {
                for (_, day_str) in &self.window_days {
                    for &ix in &cand_idxs {
                        let cand = &self.conflict_bookings[ix];
                        if day_str.as_str() < cand.start_date.as_str()
                            || day_str.as_str() > cand.end_date.as_str()
                        {
                            continue;
                        }
                        if self.is_fixed_trip_monthly_off(
                            &cand.rental_type,
                            cand.is_substitute_bu,
                            cand.vehicle_id.as_deref(),
                            cand.driver_id.as_deref(),
                            day_str,
                        ) {
                            continue;
                        }
                        if self.req_start_min < (cand.end_min + self.buffer_min)
                            && (self.req_end_min + self.buffer_min) > cand.start_min
                        {
                            let same_drv = did.is_some() && did == cand.driver_id.as_deref();
                            let target_lbl = if same_drv { "Tài xế" } else { "Xe" };
                            return Some(format!(
                                "{} đã có chuyến #{} ({}–{}) ngày {}",
                                target_lbl,
                                cand.booking_no,
                                cand.start_time,
                                cand.end_time,
                                day_str
                            ));
                        }
                    }
                }
            }

            // 4b. Customer pre-planned calendar schedules assigned to this driver/vehicle
            let empty_cals: Vec<SnapshotCalItem> = Vec::new();
            let v_cals = vid
                .and_then(|v| self.cal_by_vehicle.get(v))
                .unwrap_or(&empty_cals);
            let d_cals = did
                .and_then(|d| self.cal_by_driver.get(d))
                .unwrap_or(&empty_cals);
            for cal in v_cals.iter().chain(d_cals.iter()) {
                let hits_active_day = self
                    .window_days
                    .iter()
                    .any(|(_, ds)| ds.as_str() == cal.schedule_date.as_str());
                if !hits_active_day {
                    continue;
                }
                if self.is_fixed_trip_monthly_off(
                    "FIXED",
                    0,
                    cal.assigned_vehicle_id.as_deref(),
                    cal.assigned_driver_id.as_deref(),
                    &cal.schedule_date,
                ) {
                    continue;
                }
                if self.req_start_min < (cal.end_min + self.buffer_min)
                    && (self.req_end_min + self.buffer_min) > cal.start_min
                {
                    let same_drv = did.is_some() && did == cal.assigned_driver_id.as_deref();
                    let target_lbl = if same_drv { "Tài xế" } else { "Xe" };
                    return Some(format!(
                        "{} đã có lịch trình khách '{}' ({}–{}) ngày {}",
                        target_lbl,
                        cal.passenger_name,
                        cal.start_time,
                        cal.end_time,
                        cal.schedule_date
                    ));
                }
            }

            // 4c. Protect dedicated FIXED contract driver/vehicle pairs from unrelated customers
            let empty_cts: Vec<SnapshotFixedContractItem> = Vec::new();
            let v_cts = vid
                .and_then(|v| self.fixed_by_vehicle.get(v))
                .unwrap_or(&empty_cts);
            let d_cts = did
                .and_then(|d| self.fixed_by_driver.get(d))
                .unwrap_or(&empty_cts);
            for ct in v_cts.iter().chain(d_cts.iter()) {
                if req_cprof.is_some() && req_cprof == Some(ct.customer_profile_id.as_str()) {
                    continue;
                }
                if !(self.req_start_min < ct.fet_min && self.req_end_min > ct.fst_min) {
                    continue;
                }
                for (day, day_str) in &self.window_days {
                    if validate_within_contract(
                        *day,
                        &ct.start_date,
                        &ct.end_date,
                        Some(&ct.operating_weekdays_csv),
                    )
                    .is_err()
                    {
                        continue;
                    }
                    if self.has_contract_monthly_off(
                        day_str,
                        &ct.id,
                        ct.eff_vehicle_id.as_deref(),
                        ct.paired_driver_id.as_deref(),
                    ) {
                        continue;
                    }
                    let same_drv = did.is_some() && did == ct.paired_driver_id.as_deref();
                    let target_lbl = if same_drv { "Tài xế" } else { "Xe" };
                    return Some(format!(
                        "{} đang chuyên trách hợp đồng cố định #{} ({} · {}–{}) ngày {} (chưa báo nghỉ Monthly-Off)",
                        target_lbl,
                        ct.id,
                        ct.name,
                        ct.fixed_start_time,
                        ct.fixed_end_time,
                        day_str
                    ));
                }
            }
        }

        None
    }

    /// Evaluates Driver / Vehicle resource conflict on one specific day `(day, day_str)`
    /// against a pre-loaded multi-day/monthly snapshot without mutating the original window permanently.
    pub fn check_resource_conflict_on_single_day(
        &mut self,
        day: NaiveDate,
        day_str: &str,
        vehicle_id: Option<&str>,
        driver_id: Option<&str>,
        customer_profile_id: Option<&str>,
    ) -> Option<String> {
        let prev_days = std::mem::replace(
            &mut self.window_days,
            vec![(day, day_str.to_string())],
        );
        let prev_end = std::mem::replace(&mut self.end_date, day_str.to_string());
        let res = self.check_resource_conflict(vehicle_id, driver_id, customer_profile_id);
        self.window_days = prev_days;
        self.end_date = prev_end;
        res
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn in_memory_snapshot_evaluates_booking_leave_and_fixed_contract_conflicts() {
        let sd = NaiveDate::from_ymd_opt(2027, 1, 1).unwrap();
        let ed = NaiveDate::from_ymd_opt(2027, 1, 5).unwrap();
        let raw = SnapshotPayloadRaw {
            buffer_min: "0".into(),
            maint: vec![SnapshotMaintItem {
                vehicle_id: "V09".into(),
                maint_type: "BD định kỳ".into(),
                from_date: "2027-01-01".into(),
                to_date: "2027-01-03".into(),
                plate_no: "29A-999.99".into(),
            }],
            insp_expired: vec![],
            leaves: vec![SnapshotLeaveItem {
                driver_id: "D02".into(),
                session: "AM".into(),
                from_date: "2027-01-02".into(),
                to_date: "2027-01-02".into(),
                drv_name: "Trần Quốc Bảo".into(),
            }],
            bookings: vec![SnapshotBookingItem {
                id: "BK-1".into(),
                booking_no: "CT-001".into(),
                vehicle_id: Some("V03".into()),
                driver_id: Some("D03".into()),
                rental_type: "SPOT".into(),
                is_substitute_bu: 0,
                status: "CONFIRMED".into(),
                start_date: "2027-01-04".into(),
                end_date: "2027-01-04".into(),
                start_time: "08:30".into(),
                end_time: "10:00".into(),
                start_min: 0,
                end_min: 0,
            }],
            cal_schedules: vec![],
            fixed_contracts: vec![SnapshotFixedContractItem {
                id: "C01".into(),
                customer_profile_id: "CP-01".into(),
                name: "Sakura VN".into(),
                start_date: "2026-01-01".into(),
                end_date: "2027-12-31".into(),
                operating_weekdays_csv: "mon,tue,wed,thu,fri".into(),
                fixed_start_time: "07:30".into(),
                fixed_end_time: "17:30".into(),
                paired_driver_id: Some("D01".into()),
                paired_vehicle_id: Some("V01".into()),
                eff_vehicle_id: Some("V01".into()),
                fst_min: 0,
                fet_min: 0,
            }],
            all_fixed_vehicles: vec!["V01".into()],
            monthly_offs: vec![],
        };

        let snap = DispatchConflictSnapshot::from_raw(
            sd,
            ed,
            "2027-01-05".into(),
            8 * 60,
            9 * 60,
            raw,
        );

        // Unrelated customer CP-03 cannot grab CP-01's dedicated FIXED driver D01
        let d01_cp03 = snap.check_resource_conflict(None, Some("D01"), Some("CP-03"));
        assert!(d01_cp03.unwrap().contains("chuyên trách hợp đồng cố định #C01"));

        // Own customer CP-01 CAN select their dedicated driver D01 if no overlapping trip exists
        let d01_cp01 = snap.check_resource_conflict(None, Some("D01"), Some("CP-01"));
        assert!(d01_cp01.is_none());

        // AM leave blocks 08:00-09:00
        assert!(snap
            .check_resource_conflict(None, Some("D02"), Some("CP-03"))
            .unwrap()
            .contains("nghỉ phép ca AM"));

        // Overlapping booking on 2027-01-04 08:30-10:00 blocks 08:00-09:00
        assert!(snap
            .check_resource_conflict(None, Some("D03"), Some("CP-03"))
            .unwrap()
            .contains("CT-001"));

        // Vehicle maintenance blocks V09
        assert!(snap
            .check_resource_conflict(Some("V09"), None, Some("CP-03"))
            .unwrap()
            .contains("khóa bảo dưỡng"));

        // Free driver D08 has no conflict
        assert!(snap
            .check_resource_conflict(None, Some("D08"), Some("CP-03"))
            .is_none());
    }
}
