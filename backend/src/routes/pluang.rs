use axum::extract::{Query, State};
use axum::routing::{get, post};
use axum::{Json, Router};

use crate::auth::AuthUser;
use crate::error::{AppError, AppResult};
use crate::models::pluang::{
    PluangCallbackQuery, PluangConnectResponse, PluangStatusResponse, PluangSyncResponse,
    PluangToggleRequest,
};
use crate::services::pluang;
use crate::state::AppState;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/status", get(status_handler))
        .route("/toggle", post(toggle_handler))
        .route("/connect", get(connect_handler))
        .route("/callback", get(callback_handler))
        .route("/sync", post(sync_handler))
}

async fn status_handler(
    State(state): State<AppState>,
    user: AuthUser,
) -> AppResult<Json<PluangStatusResponse>> {
    let status = pluang::get_status(&state.pool, user.user_id).await?;
    Ok(Json(status))
}

async fn toggle_handler(
    State(state): State<AppState>,
    user: AuthUser,
    Json(req): Json<PluangToggleRequest>,
) -> AppResult<Json<PluangStatusResponse>> {
    let status = pluang::set_enabled(
        &state.pool,
        &state.http,
        &state.config,
        &state.cipher,
        user.user_id,
        req.enabled,
    )
    .await?;
    Ok(Json(status))
}

async fn connect_handler(
    State(state): State<AppState>,
    user: AuthUser,
) -> AppResult<Json<PluangConnectResponse>> {
    let response = pluang::start_connect(
        &state.pool,
        &state.http,
        &state.config,
        &state.cipher,
        user.user_id,
    )
    .await?;
    Ok(Json(response))
}

/// Browser redirect target from Pluang OAuth 2.1.
/// Authenticated strictly via the one-time SHA-256-hashed PKCE `state` row in `pluang_oauth_states`.
async fn callback_handler(
    State(state): State<AppState>,
    Query(query): Query<PluangCallbackQuery>,
) -> AppResult<Json<PluangSyncResponse>> {
    if let Some(error) = query.error.as_deref() {
        let message = query
            .error_description
            .as_deref()
            .filter(|d| !d.trim().is_empty())
            .map(|d| format!("Pluang authorization failed ({error}): {d}"))
            .unwrap_or_else(|| format!("Pluang authorization failed ({error})"));
        return Err(AppError::BadRequest(message));
    }

    let code = query.code.as_deref().ok_or_else(|| {
        AppError::BadRequest("Missing authorization code in Pluang callback".to_string())
    })?;
    let oauth_state = query.state.as_deref().ok_or_else(|| {
        AppError::BadRequest("Missing state parameter in Pluang callback".to_string())
    })?;

    let summary = pluang::handle_callback(
        &state.pool,
        &state.http,
        &state.config,
        &state.cipher,
        code,
        oauth_state,
    )
    .await?;
    Ok(Json(summary))
}

async fn sync_handler(
    State(state): State<AppState>,
    user: AuthUser,
) -> AppResult<Json<PluangSyncResponse>> {
    let summary = pluang::sync_now(
        &state.pool,
        &state.http,
        &state.config,
        &state.cipher,
        user.user_id,
    )
    .await?;
    Ok(Json(summary))
}
