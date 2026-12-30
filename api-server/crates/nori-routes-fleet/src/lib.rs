#![recursion_limit = "256"]

pub use nori_core::{auth_guard, db, domain, error, messages, seed, seed_extended, state};

pub mod routes {
    pub use super::{
        app_versions, auth, branches, chat, drivers, mileage, notifications, vehicles,
    };
}

pub mod app_versions;
pub mod auth;
pub mod branches;
pub mod chat;
pub mod drivers;
pub mod mileage;
pub mod notifications;
pub mod vehicles;
