#![recursion_limit = "256"]

pub use nori_core::{auth_guard, db, domain, error, messages, seed, seed_extended, state};

pub mod seed_operational {
    pub use nori_core::state::{
        is_clean_operational_seed_active, CLEAN_OPERATIONAL_SEED_KEY, CLEAN_OPERATIONAL_SEED_VAL,
    };
}

pub mod routes {
    pub use super::{
        billing_reports, billing_reports_views, calendar, contracts, dispatch, dispatch_series,
        map_engine, operations,
    };
    pub use nori_routes_fleet::{
        app_versions, auth, branches, chat, drivers, mileage, notifications, vehicles,
    };
}

pub mod billing_reports;
pub mod billing_reports_views;
pub mod calendar;
pub mod contracts;
pub mod dispatch;
pub mod dispatch_series;
pub mod map_engine;
pub mod operations;
