use axum::extract::{Query, State};
use axum::routing::{get, post};
use axum::{Json, Router};
use chrono::{DateTime, Utc};
use serde::Deserialize;

use crate::auth::AuthUser;
use crate::error::AppResult;
use crate::models::sync::{SyncPullResponse, SyncPushRequest, SyncPushResponse};
use crate::services::sync;
use crate::state::AppState;

#[derive(Debug, Deserialize)]
pub struct PullQuery {
    pub since: Option<DateTime<Utc>>,
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/push", post(push_handler))
        .route("/pull", get(pull_handler))
}

async fn push_handler(
    State(state): State<AppState>,
    auth_user: AuthUser,
    Json(req): Json<SyncPushRequest>,
) -> AppResult<Json<SyncPushResponse>> {
    let response = sync::push(&state.pool, auth_user.user_id, req).await?;
    Ok(Json(response))
}

async fn pull_handler(
    State(state): State<AppState>,
    auth_user: AuthUser,
    Query(query): Query<PullQuery>,
) -> AppResult<Json<SyncPullResponse>> {
    let response = sync::pull(&state.pool, auth_user.user_id, query.since).await?;
    Ok(Json(response))
}
