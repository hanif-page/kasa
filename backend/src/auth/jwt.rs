use chrono::Utc;
use jsonwebtoken::{decode, encode, Algorithm, DecodingKey, EncodingKey, Header, Validation};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::error::{AppError, AppResult};

pub const TOKEN_TTL_SECONDS: i64 = 30 * 24 * 60 * 60;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct Claims {
    pub sub: Uuid,
    pub email: String,
    pub iat: usize,
    pub exp: usize,
}

pub fn issue_token(secret: &str, user_id: Uuid, email: &str) -> AppResult<String> {
    if secret.is_empty() {
        return Err(AppError::Internal(
            "JWT secret is not configured".to_string(),
        ));
    }

    let now_ts = Utc::now().timestamp();
    let exp_ts = now_ts
        .checked_add(TOKEN_TTL_SECONDS)
        .ok_or_else(|| AppError::Internal("Token expiration overflow".to_string()))?;

    let iat = usize::try_from(now_ts)
        .map_err(|_| AppError::Internal("Invalid system clock timestamp".to_string()))?;
    let exp = usize::try_from(exp_ts)
        .map_err(|_| AppError::Internal("Invalid token expiration timestamp".to_string()))?;

    let claims = Claims {
        sub: user_id,
        email: email.to_string(),
        iat,
        exp,
    };

    encode(
        &Header::new(Algorithm::HS256),
        &claims,
        &EncodingKey::from_secret(secret.as_bytes()),
    )
    .map_err(|_| AppError::Internal("Failed to sign authentication token".to_string()))
}

pub fn verify_token(secret: &str, token: &str) -> AppResult<Claims> {
    if secret.is_empty() {
        return Err(AppError::Internal(
            "JWT secret is not configured".to_string(),
        ));
    }

    let trimmed = token.trim();
    if trimmed.is_empty() {
        return Err(AppError::Unauthorized(
            "Missing authentication token".to_string(),
        ));
    }

    let mut validation = Validation::new(Algorithm::HS256);
    validation.validate_exp = true;
    validation.set_required_spec_claims(&["exp", "sub", "iat"]);

    let token_data = decode::<Claims>(
        trimmed,
        &DecodingKey::from_secret(secret.as_bytes()),
        &validation,
    )
    .map_err(|_| AppError::Unauthorized("Invalid or expired authentication token".to_string()))?;

    Ok(token_data.claims)
}
