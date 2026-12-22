pub mod auth;
pub mod config;
pub mod db;
pub mod error;
pub mod models;
pub mod routes;
pub mod services;
pub mod state;

use axum::http::{header, HeaderValue, Method};
use axum::Router;
use tower_http::cors::{AllowOrigin, CorsLayer};
use tower_http::trace::TraceLayer;

use crate::state::AppState;

pub fn build_router(state: AppState) -> Router {
    let allow_origin = if !state.config.allowed_origins.is_empty() {
        let origins: Vec<HeaderValue> = state
            .config
            .allowed_origins
            .iter()
            .filter_map(|raw| match HeaderValue::from_str(raw) {
                Ok(value) => Some(value),
                Err(err) => {
                    tracing::warn!(origin = %raw, error = %err, "ignoring invalid ALLOWED_ORIGINS entry");
                    None
                }
            })
            .collect();
        AllowOrigin::list(origins)
    } else if state.config.is_production() {
        tracing::warn!(
            "ALLOWED_ORIGINS is empty in production; blocking wildcard cross-origin requests"
        );
        AllowOrigin::list(Vec::new())
    } else {
        AllowOrigin::any()
    };

    let cors = CorsLayer::new()
        .allow_origin(allow_origin)
        .allow_methods([
            Method::GET,
            Method::POST,
            Method::PUT,
            Method::PATCH,
            Method::DELETE,
            Method::OPTIONS,
        ])
        .allow_headers([header::AUTHORIZATION, header::CONTENT_TYPE, header::ACCEPT]);

    routes::api_router()
        .layer(cors)
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}
