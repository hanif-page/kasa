use std::collections::HashSet;

use chrono::{DateTime, Duration, NaiveDate, Utc};
use reqwest::StatusCode;
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::{PgPool, Postgres, Row, Transaction};
use uuid::Uuid;

use crate::config::Config;
use crate::error::{AppError, AppResult};
use crate::models::pluang::{PluangConnectResponse, PluangStatusResponse, PluangSyncResponse};
use crate::services::crypto::{generate_pkce_pair, generate_random_token, sha256_hex, TokenCipher};

pub const READ_ONLY_SCOPES: &str = "portfolio:read market:read";
const ALLOWED_SCOPES: &[&str] = &["portfolio:read", "market:read"];
const OAUTH_STATE_TTL_MINUTES: i64 = 10;
const DEFAULT_INVESTMENT_GROUP_NAME: &str = "Investments";
const STATUS_NOT_CONNECTED: &str = "not_connected";
const STATUS_CONNECTED: &str = "connected";
const STATUS_EXPIRED: &str = "expired";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedValuation {
    pub pocket_name: String,
    pub currency_code: String,
    pub recorded_date: NaiveDate,
    pub market_value_minor: i64,
    pub usd_value_cents: Option<i64>,
    pub fx_rate_idr: Option<i64>,
}

#[derive(Debug)]
struct OAuthClientCredentials {
    client_id: String,
    client_secret: Option<String>,
}

#[derive(Debug, Deserialize)]
struct DcrResponse {
    client_id: String,
    client_secret: Option<String>,
}

#[derive(Debug, Deserialize)]
struct TokenExchangeResponse {
    access_token: String,
    refresh_token: Option<String>,
    expires_in: Option<i64>,
    scope: Option<String>,
}

#[derive(Debug, Deserialize)]
struct OAuthErrorBody {
    error: Option<Value>,
    error_description: Option<String>,
}

#[derive(Debug)]
enum McpFetchError {
    Unauthorized(String),
    Upstream(AppError),
}

#[derive(Debug)]
enum RefreshError {
    InvalidGrant(String),
    Upstream(AppError),
}

/// Ensures requested Pluang OAuth scopes are strictly read-only (`portfolio:read`, `market:read`).
/// Explicitly rejects `trade:write` and any unknown or write scope.
pub fn validate_read_only_scopes(raw_scopes: &str) -> AppResult<String> {
    let mut normalized = Vec::new();
    let mut seen = HashSet::new();

    for scope in raw_scopes.split_whitespace() {
        let lower = scope.to_ascii_lowercase();
        if lower == "trade:write"
            || lower.ends_with(":write")
            || !ALLOWED_SCOPES.contains(&lower.as_str())
        {
            return Err(AppError::BadRequest(
                "Pluang OAuth scopes must be strictly read-only (portfolio:read market:read)"
                    .to_string(),
            ));
        }
        if seen.insert(lower.clone()) {
            normalized.push(lower);
        }
    }

    if normalized.is_empty() {
        return Err(AppError::BadRequest(
            "At least one read-only Pluang OAuth scope is required".to_string(),
        ));
    }

    Ok(normalized.join(" "))
}

pub async fn get_status(pool: &PgPool, user_id: Uuid) -> AppResult<PluangStatusResponse> {
    let enabled: bool = sqlx::query_scalar("SELECT pluang_enabled FROM users WHERE id = $1")
        .bind(user_id)
        .fetch_optional(pool)
        .await?
        .ok_or_else(|| AppError::NotFound("User not found".to_string()))?;

    let conn = sqlx::query(
        "SELECT status, last_synced_at
         FROM pluang_connections
         WHERE user_id = $1",
    )
    .bind(user_id)
    .fetch_optional(pool)
    .await?;

    let (status, last_synced_at) = match conn {
        Some(row) => (
            row.try_get::<String, _>("status")?,
            row.try_get::<Option<DateTime<Utc>>, _>("last_synced_at")?,
        ),
        None => (STATUS_NOT_CONNECTED.to_string(), None),
    };

    let cached_valuations_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*)
         FROM pocket_valuations pv
         INNER JOIN pockets p ON p.id = pv.pocket_id AND p.user_id = pv.user_id
         WHERE pv.user_id = $1
           AND p.pocket_type = 'investment_pluang'
           AND p.deleted_at IS NULL",
    )
    .bind(user_id)
    .fetch_one(pool)
    .await?;

    Ok(PluangStatusResponse {
        enabled,
        status,
        last_synced_at,
        cached_valuations_count,
    })
}

pub async fn set_enabled(
    pool: &PgPool,
    http: &reqwest::Client,
    config: &Config,
    cipher: &TokenCipher,
    user_id: Uuid,
    enabled: bool,
) -> AppResult<PluangStatusResponse> {
    let updated = sqlx::query(
        "UPDATE users
         SET pluang_enabled = $2, updated_at = NOW()
         WHERE id = $1
         RETURNING id",
    )
    .bind(user_id)
    .bind(enabled)
    .fetch_optional(pool)
    .await?;

    if updated.is_none() {
        return Err(AppError::NotFound("User not found".to_string()));
    }

    if !enabled {
        let existing_conn = sqlx::query(
            "SELECT encrypted_access_token, encrypted_refresh_token
             FROM pluang_connections
             WHERE user_id = $1",
        )
        .bind(user_id)
        .fetch_optional(pool)
        .await?;

        if let Some(row) = existing_conn {
            let enc_access: Option<String> = row.try_get("encrypted_access_token")?;
            let enc_refresh: Option<String> = row.try_get("encrypted_refresh_token")?;

            if enc_access.is_some() || enc_refresh.is_some() {
                let creds = match load_oauth_client(pool, cipher, &config.pluang_redirect_uri).await
                {
                    Ok(creds) => creds,
                    Err(err) => {
                        tracing::warn!(
                            error = %err,
                            "failed to load Pluang OAuth client credentials during revocation"
                        );
                        None
                    }
                };

                if let Some(enc) = enc_refresh.as_deref() {
                    match cipher.decrypt(enc) {
                        Ok(token) => {
                            revoke_token_best_effort(
                                http,
                                &config.pluang_revoke_url,
                                &token,
                                "refresh_token",
                                creds.as_ref(),
                            )
                            .await;
                        }
                        Err(err) => {
                            tracing::warn!(
                                error = %err,
                                token_type_hint = "refresh_token",
                                "failed to decrypt Pluang token during revocation"
                            );
                        }
                    }
                }
                if let Some(enc) = enc_access.as_deref() {
                    match cipher.decrypt(enc) {
                        Ok(token) => {
                            revoke_token_best_effort(
                                http,
                                &config.pluang_revoke_url,
                                &token,
                                "access_token",
                                creds.as_ref(),
                            )
                            .await;
                        }
                        Err(err) => {
                            tracing::warn!(
                                error = %err,
                                token_type_hint = "access_token",
                                "failed to decrypt Pluang token during revocation"
                            );
                        }
                    }
                }
            }

            sqlx::query(
                "UPDATE pluang_connections
                 SET encrypted_access_token = NULL,
                     encrypted_refresh_token = NULL,
                     token_expires_at = NULL,
                     scope = NULL,
                     status = $2,
                     last_error_code = NULL,
                     updated_at = NOW()
                 WHERE user_id = $1",
            )
            .bind(user_id)
            .bind(STATUS_NOT_CONNECTED)
            .execute(pool)
            .await?;
        }

        // Remove any pending ephemeral PKCE states so disabled users cannot complete stale flows.
        sqlx::query("DELETE FROM pluang_oauth_states WHERE user_id = $1")
            .bind(user_id)
            .execute(pool)
            .await?;
    }

    get_status(pool, user_id).await
}

pub async fn start_connect(
    pool: &PgPool,
    http: &reqwest::Client,
    config: &Config,
    cipher: &TokenCipher,
    user_id: Uuid,
) -> AppResult<PluangConnectResponse> {
    let enabled = fetch_pluang_enabled(pool, user_id).await?;
    if !enabled {
        return Err(AppError::BadRequest(
            "Pluang sync is disabled. Enable it in Settings before connecting.".to_string(),
        ));
    }

    let scopes = validate_read_only_scopes(&config.pluang_scopes)?;
    let creds = ensure_oauth_client(pool, http, config, cipher, &scopes).await?;

    let state = generate_random_token(32);
    let state_hash = sha256_hex(&state);
    let (code_verifier, code_challenge) = generate_pkce_pair();
    let encrypted_verifier = cipher.encrypt(&code_verifier)?;
    let expires_at = Utc::now() + Duration::minutes(OAUTH_STATE_TTL_MINUTES);

    sqlx::query("DELETE FROM pluang_oauth_states WHERE expires_at <= NOW()")
        .execute(pool)
        .await?;

    sqlx::query(
        "INSERT INTO pluang_oauth_states (state_hash, user_id, encrypted_code_verifier, redirect_uri, expires_at)
         VALUES ($1, $2, $3, $4, $5)",
    )
    .bind(&state_hash)
    .bind(user_id)
    .bind(&encrypted_verifier)
    .bind(&config.pluang_redirect_uri)
    .bind(expires_at)
    .execute(pool)
    .await?;

    let mut auth_url = reqwest::Url::parse(&config.pluang_auth_url).map_err(|_| {
        AppError::Internal("invalid configured Pluang authorization URL".to_string())
    })?;
    auth_url
        .query_pairs_mut()
        .append_pair("response_type", "code")
        .append_pair("client_id", &creds.client_id)
        .append_pair("redirect_uri", &config.pluang_redirect_uri)
        .append_pair("scope", &scopes)
        .append_pair("state", &state)
        .append_pair("code_challenge", &code_challenge)
        .append_pair("code_challenge_method", "S256");

    Ok(PluangConnectResponse {
        authorization_url: auth_url.to_string(),
        state,
    })
}

pub async fn handle_callback(
    pool: &PgPool,
    http: &reqwest::Client,
    config: &Config,
    cipher: &TokenCipher,
    code: &str,
    state: &str,
) -> AppResult<PluangSyncResponse> {
    let code = code.trim();
    let state = state.trim();
    if code.is_empty() || state.is_empty() {
        return Err(AppError::BadRequest(
            "OAuth callback requires non-empty code and state parameters".to_string(),
        ));
    }

    let state_hash = sha256_hex(state);
    let state_row = sqlx::query(
        "DELETE FROM pluang_oauth_states
         WHERE state_hash = $1 AND expires_at > NOW()
         RETURNING user_id, encrypted_code_verifier, redirect_uri",
    )
    .bind(&state_hash)
    .fetch_optional(pool)
    .await?
    .ok_or_else(|| AppError::Unauthorized("Invalid or expired Pluang OAuth state".to_string()))?;

    let user_id: Uuid = state_row.try_get("user_id")?;
    let encrypted_verifier: String = state_row.try_get("encrypted_code_verifier")?;
    let redirect_uri: String = state_row.try_get("redirect_uri")?;

    let enabled = fetch_pluang_enabled(pool, user_id).await?;
    if !enabled {
        return Err(AppError::BadRequest(
            "Pluang sync is disabled for this account".to_string(),
        ));
    }

    let code_verifier = cipher.decrypt(&encrypted_verifier)?;
    let creds = load_oauth_client(pool, cipher, &redirect_uri)
        .await?
        .ok_or_else(|| AppError::BadRequest("Pluang OAuth client is not registered".to_string()))?;

    let token_res = exchange_authorization_code(
        http,
        &config.pluang_token_url,
        &creds,
        code,
        &redirect_uri,
        &code_verifier,
    )
    .await?;

    let encrypted_access = cipher.encrypt(&token_res.access_token)?;
    let encrypted_refresh = match token_res.refresh_token.as_deref() {
        Some(rt) if !rt.is_empty() => Some(cipher.encrypt(rt)?),
        _ => None,
    };
    let token_expires_at = token_res
        .expires_in
        .filter(|secs| *secs > 0)
        .map(|secs| Utc::now() + Duration::seconds(secs));
    let scope = token_res
        .scope
        .unwrap_or_else(|| config.pluang_scopes.clone());

    sqlx::query(
        "INSERT INTO pluang_connections (
             user_id, encrypted_access_token, encrypted_refresh_token,
             token_expires_at, scope, status, last_error_code, updated_at
         )
         VALUES ($1, $2, $3, $4, $5, $6, NULL, NOW())
         ON CONFLICT (user_id) DO UPDATE SET
             encrypted_access_token = EXCLUDED.encrypted_access_token,
             encrypted_refresh_token = EXCLUDED.encrypted_refresh_token,
             token_expires_at = EXCLUDED.token_expires_at,
             scope = EXCLUDED.scope,
             status = EXCLUDED.status,
             last_error_code = NULL,
             updated_at = NOW()",
    )
    .bind(user_id)
    .bind(&encrypted_access)
    .bind(&encrypted_refresh)
    .bind(token_expires_at)
    .bind(&scope)
    .bind(STATUS_CONNECTED)
    .execute(pool)
    .await?;

    // Best-effort initial sync: keep connected tokens saved even if MCP is temporarily unreachable.
    match sync_now(pool, http, config, cipher, user_id).await {
        Ok(summary) => Ok(summary),
        Err(err) => {
            tracing::warn!(error = %err, "initial Pluang sync failed after OAuth callback");
            let status = get_status(pool, user_id).await?;
            Ok(PluangSyncResponse {
                status: status.status,
                synced_pockets: 0,
                synced_valuations: 0,
                last_synced_at: status.last_synced_at,
            })
        }
    }
}

pub async fn sync_now(
    pool: &PgPool,
    http: &reqwest::Client,
    config: &Config,
    cipher: &TokenCipher,
    user_id: Uuid,
) -> AppResult<PluangSyncResponse> {
    let enabled = fetch_pluang_enabled(pool, user_id).await?;
    if !enabled {
        return Err(AppError::BadRequest(
            "Pluang sync is disabled for this account".to_string(),
        ));
    }

    let conn_row = sqlx::query(
        "SELECT encrypted_access_token, encrypted_refresh_token, status
         FROM pluang_connections
         WHERE user_id = $1",
    )
    .bind(user_id)
    .fetch_optional(pool)
    .await?
    .ok_or_else(|| AppError::BadRequest("Pluang account is not connected".to_string()))?;

    let enc_access: Option<String> = conn_row.try_get("encrypted_access_token")?;
    let enc_refresh: Option<String> = conn_row.try_get("encrypted_refresh_token")?;

    let enc_access = enc_access
        .ok_or_else(|| AppError::BadRequest("Pluang account is not connected".to_string()))?;
    let mut access_token = cipher.decrypt(&enc_access)?;
    let refresh_token = match enc_refresh.as_deref() {
        Some(enc) => Some(cipher.decrypt(enc)?),
        None => None,
    };

    let raw_payload = match fetch_pluang_portfolio(http, &config.pluang_mcp_url, &access_token)
        .await
    {
        Ok(body) => body,
        Err(McpFetchError::Upstream(err)) => return Err(err),
        Err(McpFetchError::Unauthorized(err_code)) => {
            if let Some(ref rt) = refresh_token {
                let creds = match load_oauth_client(pool, cipher, &config.pluang_redirect_uri).await
                {
                    Ok(Some(c)) => c,
                    Ok(None) => {
                        mark_connection_expired(pool, user_id, &err_code).await?;
                        return Err(AppError::Unauthorized(
                            "Pluang session expired. Please reconnect.".to_string(),
                        ));
                    }
                    Err(e) => return Err(e),
                };

                match refresh_access_token(http, &config.pluang_token_url, &creds, rt).await {
                    Ok(refreshed) => {
                        access_token = refreshed.access_token;
                        let new_enc_access = cipher.encrypt(&access_token)?;
                        let new_enc_refresh = match refreshed.refresh_token.as_deref() {
                            Some(new_rt) if !new_rt.is_empty() => Some(cipher.encrypt(new_rt)?),
                            _ => enc_refresh.clone(),
                        };
                        let new_expires_at = refreshed
                            .expires_in
                            .filter(|secs| *secs > 0)
                            .map(|secs| Utc::now() + Duration::seconds(secs));

                        sqlx::query(
                            "UPDATE pluang_connections
                             SET encrypted_access_token = $2,
                                 encrypted_refresh_token = $3,
                                 token_expires_at = $4,
                                 status = $5,
                                 last_error_code = NULL,
                                 updated_at = NOW()
                             WHERE user_id = $1",
                        )
                        .bind(user_id)
                        .bind(&new_enc_access)
                        .bind(&new_enc_refresh)
                        .bind(new_expires_at)
                        .bind(STATUS_CONNECTED)
                        .execute(pool)
                        .await?;

                        match fetch_pluang_portfolio(http, &config.pluang_mcp_url, &access_token)
                            .await
                        {
                            Ok(body) => body,
                            Err(McpFetchError::Unauthorized(retry_code)) => {
                                mark_connection_expired(pool, user_id, &retry_code).await?;
                                return Err(AppError::Unauthorized(
                                    "Pluang session expired. Please reconnect.".to_string(),
                                ));
                            }
                            Err(McpFetchError::Upstream(err)) => return Err(err),
                        }
                    }
                    Err(RefreshError::InvalidGrant(grant_code)) => {
                        mark_connection_expired(pool, user_id, &grant_code).await?;
                        return Err(AppError::Unauthorized(
                            "Pluang session expired. Please reconnect.".to_string(),
                        ));
                    }
                    Err(RefreshError::Upstream(err)) => return Err(err),
                }
            } else {
                mark_connection_expired(pool, user_id, &err_code).await?;
                return Err(AppError::Unauthorized(
                    "Pluang session expired. Please reconnect.".to_string(),
                ));
            }
        }
    };

    let today = Utc::now().date_naive();
    let valuations = parse_portfolio_response(&raw_payload, today)?;
    let synced_at = Utc::now();

    let mut tx = pool.begin().await?;
    let (synced_pockets, synced_valuations) =
        persist_valuations(&mut tx, user_id, &valuations, synced_at).await?;

    sqlx::query(
        "UPDATE pluang_connections
         SET status = $2,
             last_synced_at = $3,
             last_error_code = NULL,
             updated_at = $3
         WHERE user_id = $1",
    )
    .bind(user_id)
    .bind(STATUS_CONNECTED)
    .bind(synced_at)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok(PluangSyncResponse {
        status: STATUS_CONNECTED.to_string(),
        synced_pockets,
        synced_valuations,
        last_synced_at: Some(synced_at),
    })
}

async fn mark_connection_expired(pool: &PgPool, user_id: Uuid, error_code: &str) -> AppResult<()> {
    // IMPORTANT: Never delete or zero cached pocket_valuations on token expiry.
    sqlx::query(
        "UPDATE pluang_connections
         SET status = $2,
             last_error_code = $3,
             updated_at = NOW()
         WHERE user_id = $1",
    )
    .bind(user_id)
    .bind(STATUS_EXPIRED)
    .bind(error_code)
    .execute(pool)
    .await?;
    Ok(())
}

async fn fetch_pluang_enabled(pool: &PgPool, user_id: Uuid) -> AppResult<bool> {
    sqlx::query_scalar("SELECT pluang_enabled FROM users WHERE id = $1")
        .bind(user_id)
        .fetch_optional(pool)
        .await?
        .ok_or_else(|| AppError::NotFound("User not found".to_string()))
}

async fn load_oauth_client(
    pool: &PgPool,
    cipher: &TokenCipher,
    redirect_uri: &str,
) -> AppResult<Option<OAuthClientCredentials>> {
    let row = sqlx::query(
        "SELECT client_id, encrypted_client_secret
         FROM pluang_oauth_clients
         WHERE redirect_uri = $1",
    )
    .bind(redirect_uri)
    .fetch_optional(pool)
    .await?;

    match row {
        Some(row) => {
            let client_id: String = row.try_get("client_id")?;
            let enc_secret: Option<String> = row.try_get("encrypted_client_secret")?;
            let client_secret = match enc_secret.as_deref() {
                Some(enc) => Some(cipher.decrypt(enc)?),
                None => None,
            };
            Ok(Some(OAuthClientCredentials {
                client_id,
                client_secret,
            }))
        }
        None => Ok(None),
    }
}

async fn ensure_oauth_client(
    pool: &PgPool,
    http: &reqwest::Client,
    config: &Config,
    cipher: &TokenCipher,
    scopes: &str,
) -> AppResult<OAuthClientCredentials> {
    if let Some(existing) = load_oauth_client(pool, cipher, &config.pluang_redirect_uri).await? {
        return Ok(existing);
    }

    let register_body = json!({
        "client_name": "Kasa Personal Finance Tracker",
        "redirect_uris": [config.pluang_redirect_uri],
        "grant_types": ["authorization_code", "refresh_token"],
        "response_types": ["code"],
        "token_endpoint_auth_method": "client_secret_post",
        "scope": scopes,
    });

    let response = http
        .post(&config.pluang_register_url)
        .json(&register_body)
        .send()
        .await
        .map_err(|err| {
            tracing::warn!(error = %err, "Pluang dynamic client registration request failed");
            AppError::Upstream {
                code: "pluang_register_failed",
                message: "Failed to register OAuth client with Pluang".to_string(),
            }
        })?;

    if !response.status().is_success() {
        let status = response.status();
        let body = response.text().await.unwrap_or_default();
        let parsed = serde_json::from_str::<serde_json::Value>(&body).ok();
        let error_code = parsed
            .as_ref()
            .and_then(|v| v.get("error"))
            .and_then(|v| v.as_str())
            .unwrap_or("unknown");
        tracing::warn!(%status, %error_code, "Pluang dynamic client registration returned error status");

        if error_code == "invalid_redirect_uri" {
            return Err(AppError::UnprocessableEntity(
                "Pluang currently requires pre-approval for hosted HTTPS callback domains (invalid_redirect_uri). Request allowlisting from Pluang for your backend host, or keep using manual investment pockets."
                    .to_string(),
            ));
        }
        return Err(AppError::Upstream {
            code: "pluang_register_failed",
            message: format!("Pluang rejected OAuth client registration ({error_code})"),
        });
    }

    let dcr: DcrResponse = response.json().await.map_err(|err| {
        tracing::warn!(error = %err, "failed to parse Pluang DCR response");
        AppError::Upstream {
            code: "pluang_register_invalid",
            message: "Invalid OAuth client registration response from Pluang".to_string(),
        }
    })?;

    let enc_secret = match dcr.client_secret.as_deref() {
        Some(secret) if !secret.is_empty() => Some(cipher.encrypt(secret)?),
        _ => None,
    };

    sqlx::query(
        "INSERT INTO pluang_oauth_clients (redirect_uri, client_id, encrypted_client_secret, scopes)
         VALUES ($1, $2, $3, $4)
         ON CONFLICT (redirect_uri) DO NOTHING",
    )
    .bind(&config.pluang_redirect_uri)
    .bind(&dcr.client_id)
    .bind(&enc_secret)
    .bind(scopes)
    .execute(pool)
    .await?;

    // Re-load from DB so concurrent registrations converge on the single persisted client.
    load_oauth_client(pool, cipher, &config.pluang_redirect_uri)
        .await?
        .ok_or_else(|| AppError::Internal("failed to persist Pluang OAuth client".to_string()))
}

async fn exchange_authorization_code(
    http: &reqwest::Client,
    token_url: &str,
    creds: &OAuthClientCredentials,
    code: &str,
    redirect_uri: &str,
    code_verifier: &str,
) -> AppResult<TokenExchangeResponse> {
    let mut form: Vec<(&str, &str)> = vec![
        ("grant_type", "authorization_code"),
        ("code", code),
        ("redirect_uri", redirect_uri),
        ("client_id", &creds.client_id),
        ("code_verifier", code_verifier),
    ];
    if let Some(secret) = creds.client_secret.as_deref() {
        form.push(("client_secret", secret));
    }

    let response = http
        .post(token_url)
        .form(&form)
        .send()
        .await
        .map_err(|err| {
            tracing::warn!(error = %err, "Pluang token exchange request failed");
            AppError::Upstream {
                code: "pluang_token_exchange_failed",
                message: "Failed to contact Pluang token endpoint".to_string(),
            }
        })?;

    if !response.status().is_success() {
        let status = response.status();
        let body = response.text().await.unwrap_or_default();
        let error_code = extract_oauth_error_code(&body).unwrap_or("token_exchange_error");
        tracing::warn!(%status, error_code, "Pluang token exchange rejected");
        return Err(AppError::Unauthorized(
            "Pluang rejected the authorization code".to_string(),
        ));
    }

    response
        .json::<TokenExchangeResponse>()
        .await
        .map_err(|_| AppError::Upstream {
            code: "pluang_token_invalid",
            message: "Invalid token response from Pluang".to_string(),
        })
}

async fn refresh_access_token(
    http: &reqwest::Client,
    token_url: &str,
    creds: &OAuthClientCredentials,
    refresh_token: &str,
) -> Result<TokenExchangeResponse, RefreshError> {
    let mut form: Vec<(&str, &str)> = vec![
        ("grant_type", "refresh_token"),
        ("refresh_token", refresh_token),
        ("client_id", &creds.client_id),
    ];
    if let Some(secret) = creds.client_secret.as_deref() {
        form.push(("client_secret", secret));
    }

    let response = http
        .post(token_url)
        .form(&form)
        .send()
        .await
        .map_err(|err| {
            tracing::warn!(error = %err, "Pluang token refresh request failed");
            RefreshError::Upstream(AppError::Upstream {
                code: "pluang_refresh_failed",
                message: "Failed to contact Pluang token endpoint".to_string(),
            })
        })?;

    let status = response.status();
    if status == StatusCode::UNAUTHORIZED || status == StatusCode::BAD_REQUEST {
        let body = response.text().await.unwrap_or_default();
        if let Some(code) = extract_oauth_error_code(&body) {
            if code == "invalid_grant" || code == "invalid_token" {
                return Err(RefreshError::InvalidGrant(code.to_string()));
            }
        }
        if status == StatusCode::UNAUTHORIZED {
            return Err(RefreshError::InvalidGrant("invalid_token".to_string()));
        }
        let error_code = match serde_json::from_str::<OAuthErrorBody>(&body)
            .ok()
            .and_then(|parsed| parsed.error)
        {
            Some(Value::String(code)) => match code.to_ascii_lowercase().as_str() {
                "invalid_client" => "invalid_client",
                "invalid_request" => "invalid_request",
                "unauthorized_client" => "unauthorized_client",
                "unsupported_grant_type" => "unsupported_grant_type",
                "invalid_scope" => "invalid_scope",
                _ => "other",
            },
            _ => "other",
        };
        tracing::warn!(%status, error_code, "Pluang token refresh returned non-grant 400 error");
        return Err(RefreshError::Upstream(AppError::Upstream {
            code: "pluang_refresh_failed",
            message: "Pluang token refresh request was rejected".to_string(),
        }));
    }

    if !status.is_success() {
        tracing::warn!(%status, "Pluang token refresh returned unexpected status");
        return Err(RefreshError::Upstream(AppError::Upstream {
            code: "pluang_refresh_failed",
            message: "Pluang token refresh failed".to_string(),
        }));
    }

    response.json::<TokenExchangeResponse>().await.map_err(|_| {
        RefreshError::Upstream(AppError::Upstream {
            code: "pluang_token_invalid",
            message: "Invalid refresh token response from Pluang".to_string(),
        })
    })
}

async fn revoke_token_best_effort(
    http: &reqwest::Client,
    revoke_url: &str,
    token: &str,
    token_type_hint: &str,
    creds: Option<&OAuthClientCredentials>,
) {
    let mut form: Vec<(&str, &str)> = vec![("token", token), ("token_type_hint", token_type_hint)];
    if let Some(c) = creds {
        form.push(("client_id", &c.client_id));
        if let Some(secret) = c.client_secret.as_deref() {
            form.push(("client_secret", secret));
        }
    }

    match http.post(revoke_url).form(&form).send().await {
        Ok(res) if res.status().is_success() => {}
        Ok(res) => {
            tracing::warn!(
                status = %res.status(),
                token_type_hint,
                "Pluang token revocation returned non-success status"
            );
        }
        Err(err) => {
            tracing::warn!(
                error = %err,
                token_type_hint,
                "Pluang token revocation request failed"
            );
        }
    }
}

async fn fetch_pluang_portfolio(
    http: &reqwest::Client,
    mcp_url: &str,
    access_token: &str,
) -> Result<String, McpFetchError> {
    let payload = json!({
        "jsonrpc": "2.0",
        "id": 1,
        "method": "tools/call",
        "params": {
            "name": "get_portfolio",
            "arguments": {}
        }
    });

    let response = http
        .post(mcp_url)
        .bearer_auth(access_token)
        .header("accept", "application/json, text/event-stream")
        .json(&payload)
        .send()
        .await
        .map_err(|err| {
            tracing::warn!(error = %err, "Pluang MCP request failed");
            McpFetchError::Upstream(AppError::Upstream {
                code: "pluang_mcp_unreachable",
                message: "Failed to reach Pluang MCP server".to_string(),
            })
        })?;

    let status = response.status();
    let www_auth = response
        .headers()
        .get(reqwest::header::WWW_AUTHENTICATE)
        .and_then(|v| v.to_str().ok())
        .map(str::to_owned);
    let body = response.text().await.unwrap_or_default();

    if status == StatusCode::UNAUTHORIZED {
        let code = extract_oauth_error_code(&body)
            .or_else(|| {
                www_auth
                    .as_deref()
                    .filter(|h| h.to_ascii_lowercase().contains("invalid_token"))
                    .map(|_| "invalid_token")
            })
            .unwrap_or("invalid_token");
        return Err(McpFetchError::Unauthorized(code.to_string()));
    }

    if !status.is_success() {
        tracing::warn!(%status, "Pluang MCP returned non-success status");
        return Err(McpFetchError::Upstream(AppError::Upstream {
            code: "pluang_mcp_error",
            message: "Pluang MCP server returned an error".to_string(),
        }));
    }

    if let Some(code) = extract_oauth_error_code(&body) {
        if code == "invalid_token" || code == "invalid_grant" {
            return Err(McpFetchError::Unauthorized(code.to_string()));
        }
    }

    Ok(body)
}

fn extract_oauth_error_code(body: &str) -> Option<&'static str> {
    let parsed = serde_json::from_str::<OAuthErrorBody>(body).ok()?;
    if let Some(err) = parsed.error.as_ref() {
        match err {
            Value::String(code) => {
                if code.eq_ignore_ascii_case("invalid_token") {
                    return Some("invalid_token");
                }
                if code.eq_ignore_ascii_case("invalid_grant") {
                    return Some("invalid_grant");
                }
            }
            Value::Object(obj) => {
                if let Some(msg) = obj.get("message").and_then(Value::as_str) {
                    let lower = msg.to_ascii_lowercase();
                    if lower.contains("invalid_token") {
                        return Some("invalid_token");
                    }
                    if lower.contains("invalid_grant") {
                        return Some("invalid_grant");
                    }
                }
            }
            _ => {}
        }
    }
    if let Some(desc) = parsed.error_description.as_deref() {
        let lower = desc.to_ascii_lowercase();
        if lower.contains("invalid_token") {
            return Some("invalid_token");
        }
        if lower.contains("invalid_grant") {
            return Some("invalid_grant");
        }
    }
    None
}

async fn persist_valuations(
    tx: &mut Transaction<'_, Postgres>,
    user_id: Uuid,
    valuations: &[ParsedValuation],
    synced_at: DateTime<Utc>,
) -> AppResult<(usize, usize)> {
    if valuations.is_empty() {
        return Ok((0, 0));
    }

    let group_id = match sqlx::query_scalar::<_, Uuid>(
        "SELECT id FROM pocket_groups
         WHERE user_id = $1 AND deleted_at IS NULL AND LOWER(name) = LOWER($2)
         ORDER BY sort_order ASC
         LIMIT 1",
    )
    .bind(user_id)
    .bind(DEFAULT_INVESTMENT_GROUP_NAME)
    .fetch_optional(&mut **tx)
    .await?
    {
        Some(id) => id,
        None => {
            let new_group_id = Uuid::now_v7();
            sqlx::query(
                "INSERT INTO pocket_groups (id, user_id, name, sort_order, updated_at)
                 VALUES ($1, $2, $3, 100, $4)",
            )
            .bind(new_group_id)
            .bind(user_id)
            .bind(DEFAULT_INVESTMENT_GROUP_NAME)
            .bind(synced_at)
            .execute(&mut **tx)
            .await?;
            new_group_id
        }
    };

    let mut touched_pockets = HashSet::new();
    let mut synced_valuations = 0usize;

    for val in valuations {
        let pocket_id = match sqlx::query_scalar::<_, Uuid>(
            "SELECT id FROM pockets
             WHERE user_id = $1
               AND pocket_type = 'investment_pluang'
               AND LOWER(name) = LOWER($2)
               AND deleted_at IS NULL
             LIMIT 1",
        )
        .bind(user_id)
        .bind(&val.pocket_name)
        .fetch_optional(&mut **tx)
        .await?
        {
            Some(id) => id,
            None => {
                let new_pocket_id = Uuid::now_v7();
                sqlx::query(
                    "INSERT INTO pockets (
                         id, user_id, group_id, name, currency_code,
                         pocket_type, initial_balance_minor, updated_at
                     )
                     VALUES ($1, $2, $3, $4, $5, 'investment_pluang', 0, $6)",
                )
                .bind(new_pocket_id)
                .bind(user_id)
                .bind(group_id)
                .bind(&val.pocket_name)
                .bind(&val.currency_code)
                .bind(synced_at)
                .execute(&mut **tx)
                .await?;
                new_pocket_id
            }
        };

        touched_pockets.insert(pocket_id);

        let existing_valuation_id: Option<Uuid> = sqlx::query_scalar(
            "SELECT id FROM pocket_valuations
             WHERE user_id = $1 AND pocket_id = $2 AND recorded_date = $3
             LIMIT 1",
        )
        .bind(user_id)
        .bind(pocket_id)
        .bind(val.recorded_date)
        .fetch_optional(&mut **tx)
        .await?;

        if let Some(valuation_id) = existing_valuation_id {
            sqlx::query(
                "UPDATE pocket_valuations
                 SET market_value_minor = $3,
                     usd_value_cents = $4,
                     fx_rate_idr = $5,
                     updated_at = $6
                 WHERE id = $1 AND user_id = $2",
            )
            .bind(valuation_id)
            .bind(user_id)
            .bind(val.market_value_minor)
            .bind(val.usd_value_cents)
            .bind(val.fx_rate_idr)
            .bind(synced_at)
            .execute(&mut **tx)
            .await?;
        } else {
            let new_val_id = Uuid::now_v7();
            sqlx::query(
                "INSERT INTO pocket_valuations (
                     id, user_id, pocket_id, recorded_date,
                     market_value_minor, usd_value_cents, fx_rate_idr, updated_at
                 )
                 VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
            )
            .bind(new_val_id)
            .bind(user_id)
            .bind(pocket_id)
            .bind(val.recorded_date)
            .bind(val.market_value_minor)
            .bind(val.usd_value_cents)
            .bind(val.fx_rate_idr)
            .bind(synced_at)
            .execute(&mut **tx)
            .await?;
        }

        synced_valuations += 1;
    }

    Ok((touched_pockets.len(), synced_valuations))
}

/// Parses an MCP Streamable HTTP response (SSE `data:` payload, JSON-RPC 2.0 envelope,
/// or direct JSON object) into strictly integer minor-unit valuations (`i64`).
pub fn parse_portfolio_response(
    body: &str,
    default_date: NaiveDate,
) -> AppResult<Vec<ParsedValuation>> {
    let json_text = extract_json_from_sse_or_raw(body);
    let root: Value = serde_json::from_str(json_text).map_err(|_| AppError::Upstream {
        code: "pluang_mcp_invalid_payload",
        message: "Failed to parse Pluang portfolio payload".to_string(),
    })?;

    if root.get("error").is_some() {
        return Err(AppError::Upstream {
            code: "pluang_mcp_error",
            message: "Pluang MCP returned a tool error".to_string(),
        });
    }

    let payload = unwrap_mcp_result(&root)?;

    let top_level_fx = find_minor_field(
        &payload,
        &["fx_rate_idr", "usd_idr_rate", "exchange_rate_idr"],
        0,
    )
    .filter(|rate| *rate > 0);

    let items = payload
        .get("holdings")
        .or_else(|| payload.get("pockets"))
        .or_else(|| payload.get("valuations"))
        .or_else(|| payload.get("assets"))
        .and_then(Value::as_array)
        .ok_or_else(|| AppError::Upstream {
            code: "pluang_mcp_invalid_payload",
            message: "Pluang portfolio response is missing holdings list".to_string(),
        })?;

    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let Some(name) = item
            .get("pocket_name")
            .or_else(|| item.get("name"))
            .or_else(|| item.get("asset_class"))
            .or_else(|| item.get("asset_type"))
            .or_else(|| item.get("symbol"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
        else {
            continue;
        };

        let Some(market_value_minor) = find_minor_field(
            item,
            &[
                "market_value_minor",
                "value_idr_minor",
                "market_value_idr",
                "value_idr",
                "balance_idr",
                "market_value",
                "value",
                "balance",
            ],
            0,
        ) else {
            continue;
        };

        let currency_code = item
            .get("currency_code")
            .or_else(|| item.get("currency"))
            .and_then(Value::as_str)
            .map(|s| s.trim().to_ascii_uppercase())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "IDR".to_string());

        let fx_rate_idr = find_minor_field(
            item,
            &["fx_rate_idr", "usd_idr_rate", "exchange_rate_idr"],
            0,
        )
        .filter(|rate| *rate > 0)
        .or(top_level_fx);

        let usd_value_cents = find_minor_field(item, &["usd_value_cents"], 0)
            .or_else(|| find_minor_field(item, &["usd_value", "value_usd", "market_value_usd"], 2))
            .or_else(|| {
                if currency_code == "IDR" {
                    fx_rate_idr.and_then(|fx| idr_to_usd_cents(market_value_minor, fx))
                } else {
                    None
                }
            });

        let recorded_date = item
            .get("recorded_date")
            .and_then(Value::as_str)
            .and_then(|s| NaiveDate::parse_from_str(s, "%Y-%m-%d").ok())
            .unwrap_or(default_date);

        out.push(ParsedValuation {
            pocket_name: name.to_string(),
            currency_code,
            recorded_date,
            market_value_minor,
            usd_value_cents,
            fx_rate_idr,
        });
    }

    Ok(out)
}

fn extract_json_from_sse_or_raw(body: &str) -> &str {
    let trimmed = body.trim();
    if trimmed.starts_with('{') || trimmed.starts_with('[') {
        return trimmed;
    }

    trimmed
        .lines()
        .filter_map(|line| line.trim().strip_prefix("data:"))
        .map(str::trim)
        .filter(|line| !line.is_empty() && *line != "[DONE]")
        .next_back()
        .unwrap_or(trimmed)
}

fn unwrap_mcp_result(root: &Value) -> AppResult<Value> {
    let Some(result) = root.get("result") else {
        return Ok(root.clone());
    };

    if let Some(structured) = result.get("structuredContent") {
        return Ok(structured.clone());
    }

    if let Some(content) = result.get("content").and_then(Value::as_array) {
        for entry in content {
            if let Some(text) = entry.get("text").and_then(Value::as_str) {
                if let Ok(parsed) = serde_json::from_str::<Value>(text) {
                    return Ok(parsed);
                }
            }
        }
    }

    Ok(result.clone())
}

fn find_minor_field(obj: &Value, keys: &[&str], decimals: u32) -> Option<i64> {
    for key in keys {
        if let Some(value) = obj.get(*key) {
            if let Some(parsed) = parse_decimal_to_minor(value, decimals) {
                return Some(parsed);
            }
        }
    }
    None
}

fn idr_to_usd_cents(idr_minor: i64, fx_rate_idr: i64) -> Option<i64> {
    if fx_rate_idr <= 0 {
        return None;
    }
    let numerator = i128::from(idr_minor).checked_mul(100)?;
    let fx = i128::from(fx_rate_idr);
    let rounded = if numerator >= 0 {
        (numerator.checked_add(fx / 2)?) / fx
    } else {
        (numerator.checked_sub(fx / 2)?) / fx
    };
    i64::try_from(rounded).ok()
}

/// Converts a JSON integer, decimal number, or decimal string strictly into rounded integer
/// minor units (`i64`) with `decimals` fractional places using pure digit arithmetic (no floats).
pub fn parse_decimal_to_minor(value: &Value, decimals: u32) -> Option<i64> {
    match value {
        Value::Number(num) => {
            if let Some(i) = num.as_i64() {
                let scale = 10_i128.checked_pow(decimals)?;
                return i64::try_from(i128::from(i).checked_mul(scale)?).ok();
            }
            parse_decimal_str_to_minor(&num.to_string(), decimals)
        }
        Value::String(s) => parse_decimal_str_to_minor(s, decimals),
        _ => None,
    }
}

fn parse_decimal_str_to_minor(raw: &str, decimals: u32) -> Option<i64> {
    let s = raw.trim();
    if s.is_empty() {
        return None;
    }

    let (negative, unsigned) = if let Some(rest) = s.strip_prefix('-') {
        (true, rest)
    } else if let Some(rest) = s.strip_prefix('+') {
        (false, rest)
    } else {
        (false, s)
    };

    if unsigned.is_empty() {
        return None;
    }

    let (int_part, frac_part) = match unsigned.split_once('.') {
        Some((i, f)) => (i, f),
        None => (unsigned, ""),
    };

    if !int_part.bytes().all(|b| b.is_ascii_digit())
        || !frac_part.bytes().all(|b| b.is_ascii_digit())
    {
        return None;
    }
    if int_part.is_empty() && frac_part.is_empty() {
        return None;
    }

    let mut scaled: i128 = if int_part.is_empty() {
        0
    } else {
        int_part.parse::<i128>().ok()?
    };

    let frac_bytes = frac_part.as_bytes();
    let dec = decimals as usize;
    for idx in 0..dec {
        let digit = frac_bytes
            .get(idx)
            .map(|b| i128::from(b - b'0'))
            .unwrap_or(0);
        scaled = scaled.checked_mul(10)?.checked_add(digit)?;
    }

    // Half-up rounding using exact next decimal digit.
    if let Some(next_digit) = frac_bytes.get(dec) {
        if *next_digit >= b'5' {
            scaled = scaled.checked_add(1)?;
        }
    }

    let signed = if negative { -scaled } else { scaled };
    i64::try_from(signed).ok()
}
