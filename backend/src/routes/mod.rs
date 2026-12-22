use axum::http::StatusCode;
use axum::routing::get;
use axum::{Json, Router};
use serde_json::{json, Value};

use crate::state::AppState;

pub mod auth;
pub mod pluang;
pub mod sync;

pub fn api_router() -> Router<AppState> {
    Router::new()
        .route("/health", get(health_check))
        .nest("/api/v1/auth", auth::router())
        .nest("/api/v1/sync", sync::router())
        .nest("/api/v1/pluang", pluang::router())
}

async fn health_check() -> (StatusCode, Json<Value>) {
    (StatusCode::OK, Json(json!({ "status": "ok" })))
}
