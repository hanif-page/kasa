use std::sync::Arc;
use std::time::Duration;

use sqlx::PgPool;

use crate::auth::google::JwksCache;
use crate::config::Config;
use crate::error::{AppError, AppResult};
use crate::services::crypto::TokenCipher;

#[derive(Clone)]
pub struct AppState {
    pub pool: PgPool,
    pub config: Arc<Config>,
    pub http: reqwest::Client,
    pub jwks: Arc<JwksCache>,
    pub cipher: Arc<TokenCipher>,
}

impl AppState {
    pub fn new(pool: PgPool, config: Config) -> AppResult<Self> {
        let http = reqwest::Client::builder()
            .timeout(Duration::from_secs(15))
            .build()
            .map_err(|err| AppError::Internal(format!("failed to build HTTP client: {err}")))?;

        let jwks = Arc::new(JwksCache::new(config.google_jwks_url.clone()));
        let cipher = Arc::new(TokenCipher::new(config.pluang_token_key));

        Ok(Self {
            pool,
            config: Arc::new(config),
            http,
            jwks,
            cipher,
        })
    }
}
