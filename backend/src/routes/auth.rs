use axum::extract::State;
use axum::routing::post;
use axum::{Json, Router};
use sqlx::FromRow;
use uuid::Uuid;

use crate::auth::jwt::issue_token;
use crate::error::{AppError, AppResult};
use crate::models::auth::{AuthResponse, DevAuthRequest, GoogleAuthRequest};
use crate::state::AppState;

#[derive(Debug, FromRow)]
struct UserRow {
    id: Uuid,
    email: String,
    display_name: String,
    base_currency: String,
    cycle_start_day: i16,
    pluang_enabled: bool,
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/google", post(google_auth))
        .route("/dev", post(dev_auth))
}

async fn google_auth(
    State(state): State<AppState>,
    Json(req): Json<GoogleAuthRequest>,
) -> AppResult<Json<AuthResponse>> {
    let identity = state
        .jwks
        .verify_id_token(
            &state.http,
            &req.id_token,
            &state.config.google_web_client_id,
        )
        .await?;

    let row = upsert_user(
        &state,
        &identity.sub,
        &identity.email,
        &identity.display_name,
    )
    .await?;

    build_auth_response(&state.config.jwt_secret, row)
}

async fn dev_auth(
    State(state): State<AppState>,
    Json(req): Json<DevAuthRequest>,
) -> AppResult<Json<AuthResponse>> {
    if !state.config.dev_auth_bypass || state.config.is_production() {
        return Err(AppError::NotFound("Not found".to_string()));
    }

    let email = req.email.trim().to_lowercase();
    if email.is_empty() || !email.contains('@') {
        return Err(AppError::BadRequest("Invalid email address".to_string()));
    }

    let display_name = req
        .display_name
        .as_deref()
        .map(str::trim)
        .filter(|name| !name.is_empty())
        .map(ToOwned::to_owned)
        .or_else(|| {
            email
                .split('@')
                .next()
                .map(str::trim)
                .filter(|part| !part.is_empty())
                .map(ToOwned::to_owned)
        })
        .unwrap_or_else(|| "Dev User".to_string());

    let google_sub = format!("dev:{email}");
    let row = upsert_user(&state, &google_sub, &email, &display_name).await?;

    build_auth_response(&state.config.jwt_secret, row)
}

async fn upsert_user(
    state: &AppState,
    google_sub: &str,
    email: &str,
    display_name: &str,
) -> AppResult<UserRow> {
    let new_id = Uuid::now_v7();

    // Intentionally seeds ZERO default categories so new users define their own.
    let row = sqlx::query_as::<_, UserRow>(
        r#"
        INSERT INTO users (id, google_sub, email, display_name, updated_at)
        VALUES ($1, $2, $3, $4, NOW())
        ON CONFLICT (google_sub) DO UPDATE
            SET email = EXCLUDED.email,
                display_name = CASE
                    WHEN users.display_name = '' THEN EXCLUDED.display_name
                    ELSE users.display_name
                END,
                updated_at = CASE
                    WHEN users.email IS DISTINCT FROM EXCLUDED.email
                         OR users.display_name = ''
                    THEN NOW()
                    ELSE users.updated_at
                END
        RETURNING id, email, display_name, base_currency, cycle_start_day, pluang_enabled
        "#,
    )
    .bind(new_id)
    .bind(google_sub)
    .bind(email)
    .bind(display_name)
    .fetch_one(&state.pool)
    .await?;

    Ok(row)
}

fn build_auth_response(jwt_secret: &str, row: UserRow) -> AppResult<Json<AuthResponse>> {
    let access_token = issue_token(jwt_secret, row.id, &row.email)?;

    Ok(Json(AuthResponse {
        access_token,
        user_id: row.id,
        email: row.email,
        display_name: row.display_name,
        base_currency: row.base_currency,
        cycle_start_day: row.cycle_start_day,
        pluang_enabled: row.pluang_enabled,
    }))
}
