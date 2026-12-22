use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant};

use jsonwebtoken::{decode, decode_header, Algorithm, DecodingKey, Validation};
use reqwest::header::{HeaderMap, CACHE_CONTROL};
use serde::Deserialize;
use tokio::sync::RwLock;

use crate::error::{AppError, AppResult};

const DEFAULT_CACHE_TTL: Duration = Duration::from_secs(3600);
const MIN_CACHE_TTL: Duration = Duration::from_secs(60);
const MAX_CACHE_TTL: Duration = Duration::from_secs(86_400);
const GOOGLE_ISSUERS: &[&str] = &["https://accounts.google.com", "accounts.google.com"];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GoogleIdentity {
    pub sub: String,
    pub email: String,
    pub display_name: String,
}

#[derive(Debug, Clone)]
struct JwkKey {
    n: String,
    e: String,
}

#[derive(Default)]
struct CachedJwks {
    keys: HashMap<String, JwkKey>,
    expires_at: Option<Instant>,
}

impl CachedJwks {
    fn is_fresh(&self, now: Instant) -> bool {
        self.expires_at.is_some_and(|exp| now < exp)
    }
}

#[derive(Clone)]
pub struct JwksCache {
    jwks_url: String,
    inner: Arc<RwLock<CachedJwks>>,
}

#[derive(Debug, Deserialize)]
struct JwksDocument {
    keys: Vec<RawJwk>,
}

#[derive(Debug, Deserialize)]
struct RawJwk {
    #[serde(default)]
    kid: Option<String>,
    kty: String,
    #[serde(default)]
    alg: Option<String>,
    #[serde(rename = "use", default)]
    key_use: Option<String>,
    #[serde(default)]
    n: Option<String>,
    #[serde(default)]
    e: Option<String>,
}

#[derive(Debug, Deserialize)]
struct GoogleClaims {
    sub: String,
    #[serde(default)]
    email: Option<String>,
    #[serde(default)]
    email_verified: Option<bool>,
    #[serde(default)]
    name: Option<String>,
}

impl JwksCache {
    pub fn new(jwks_url: String) -> Self {
        Self {
            jwks_url,
            inner: Arc::new(RwLock::new(CachedJwks::default())),
        }
    }

    pub async fn verify_id_token(
        &self,
        client: &reqwest::Client,
        id_token: &str,
        expected_aud: &str,
    ) -> AppResult<GoogleIdentity> {
        let token = id_token.trim();
        if token.is_empty() {
            return Err(AppError::Unauthorized(
                "Missing Google ID token".to_string(),
            ));
        }

        let aud = expected_aud.trim();
        if aud.is_empty() {
            return Err(AppError::Internal(
                "Google OAuth client ID is not configured".to_string(),
            ));
        }

        let header = decode_header(token)
            .map_err(|_| AppError::Unauthorized("Malformed Google ID token header".to_string()))?;

        if header.alg != Algorithm::RS256 {
            return Err(AppError::Unauthorized(
                "Unsupported Google ID token algorithm".to_string(),
            ));
        }

        let kid = header
            .kid
            .map(|k| k.trim().to_string())
            .filter(|k| !k.is_empty())
            .ok_or_else(|| {
                AppError::Unauthorized("Missing key ID in Google ID token".to_string())
            })?;

        let jwk = self.resolve_key(client, &kid).await?;

        let decoding_key = DecodingKey::from_rsa_components(&jwk.n, &jwk.e)
            .map_err(|_| AppError::Unauthorized("Invalid Google signing key".to_string()))?;

        let mut validation = Validation::new(Algorithm::RS256);
        validation.set_audience(&[aud]);
        validation.set_issuer(GOOGLE_ISSUERS);
        validation.validate_exp = true;
        validation.set_required_spec_claims(&["exp", "iss", "aud", "sub"]);

        let token_data =
            decode::<GoogleClaims>(token, &decoding_key, &validation).map_err(|_| {
                AppError::Unauthorized("Invalid or expired Google ID token".to_string())
            })?;

        let claims = token_data.claims;
        let sub = claims.sub.trim().to_string();
        if sub.is_empty() {
            return Err(AppError::Unauthorized(
                "Google ID token missing subject".to_string(),
            ));
        }

        let email = claims
            .email
            .map(|e| e.trim().to_lowercase())
            .filter(|e| !e.is_empty())
            .ok_or_else(|| AppError::Unauthorized("Google ID token missing email".to_string()))?;

        if claims.email_verified != Some(true) {
            return Err(AppError::Unauthorized(
                "Google account email is not verified".to_string(),
            ));
        }

        let display_name = claims
            .name
            .map(|n| n.trim().to_string())
            .filter(|n| !n.is_empty())
            .or_else(|| {
                email
                    .split('@')
                    .next()
                    .map(|part| part.trim().to_string())
                    .filter(|part| !part.is_empty())
            })
            .unwrap_or_else(|| "Kasa User".to_string());

        Ok(GoogleIdentity {
            sub,
            email,
            display_name,
        })
    }

    async fn resolve_key(&self, client: &reqwest::Client, kid: &str) -> AppResult<JwkKey> {
        let now = Instant::now();
        {
            let guard = self.inner.read().await;
            if guard.is_fresh(now) {
                if let Some(key) = guard.keys.get(kid) {
                    return Ok(key.clone());
                }
            }
        }

        // Either the cache is empty/expired, or the key ID is unknown (possible key rotation).
        // Refresh at most once per verification call.
        let (fresh_keys, ttl) = self.fetch_jwks(client).await?;
        let looked_up = fresh_keys.get(kid).cloned();

        {
            let mut guard = self.inner.write().await;
            guard.keys = fresh_keys;
            guard.expires_at = Some(Instant::now() + ttl);
        }

        looked_up.ok_or_else(|| {
            AppError::Unauthorized("Google signing key not found for token".to_string())
        })
    }

    async fn fetch_jwks(
        &self,
        client: &reqwest::Client,
    ) -> AppResult<(HashMap<String, JwkKey>, Duration)> {
        let response = client.get(&self.jwks_url).send().await.map_err(|err| {
            tracing::warn!(error = %err, "Failed to fetch Google JWKS");
            AppError::Internal("Failed to fetch authentication signing keys".to_string())
        })?;

        if !response.status().is_success() {
            tracing::warn!(status = %response.status(), "Google JWKS endpoint returned error status");
            return Err(AppError::Internal(
                "Authentication signing keys endpoint unavailable".to_string(),
            ));
        }

        let ttl = parse_cache_ttl(response.headers());
        let doc = response.json::<JwksDocument>().await.map_err(|err| {
            tracing::warn!(error = %err, "Failed to decode Google JWKS document");
            AppError::Internal("Invalid authentication signing keys response".to_string())
        })?;

        let mut keys = HashMap::new();
        for raw in doc.keys {
            if raw.kty != "RSA" {
                continue;
            }
            if let Some(alg) = raw.alg.as_deref() {
                if alg != "RS256" {
                    continue;
                }
            }
            if let Some(key_use) = raw.key_use.as_deref() {
                if key_use != "sig" {
                    continue;
                }
            }
            if let (Some(kid), Some(n), Some(e)) = (raw.kid, raw.n, raw.e) {
                if !kid.is_empty() && !n.is_empty() && !e.is_empty() {
                    keys.insert(kid, JwkKey { n, e });
                }
            }
        }

        Ok((keys, ttl))
    }
}

fn parse_cache_ttl(headers: &HeaderMap) -> Duration {
    let Some(raw_header) = headers.get(CACHE_CONTROL).and_then(|v| v.to_str().ok()) else {
        return DEFAULT_CACHE_TTL;
    };

    for directive in raw_header.split(',') {
        let trimmed = directive.trim();
        if let Some(value) = trimmed.strip_prefix("max-age=") {
            if let Ok(seconds) = value.trim().parse::<u64>() {
                return Duration::from_secs(seconds).clamp(MIN_CACHE_TTL, MAX_CACHE_TTL);
            }
        }
    }

    DEFAULT_CACHE_TTL
}
