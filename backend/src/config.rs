use std::env;
use std::fmt;

use thiserror::Error;

const DEFAULT_BIND_ADDR: &str = "0.0.0.0:8080";
const DEFAULT_GOOGLE_JWKS_URL: &str = "https://www.googleapis.com/oauth2/v3/certs";
const DEFAULT_PLUANG_MCP_URL: &str = "https://mcp.pluang.com/mcp";
const DEFAULT_PLUANG_AUTH_URL: &str = "https://mcp.pluang.com/authorize";
const DEFAULT_PLUANG_TOKEN_URL: &str = "https://mcp.pluang.com/token";
const DEFAULT_PLUANG_REGISTER_URL: &str = "https://mcp.pluang.com/register";
const DEFAULT_PLUANG_REVOKE_URL: &str = "https://mcp.pluang.com/revoke";
const DEFAULT_PLUANG_REDIRECT_URI: &str = "http://localhost:8080/api/v1/pluang/callback";
const DEFAULT_PLUANG_SCOPES: &str = "portfolio:read market:read";
const ALLOWED_PLUANG_SCOPES: &[&str] = &["portfolio:read", "market:read"];
const DEFAULT_APP_ENV: &str = "development";

#[derive(Debug, Error)]
pub enum ConfigError {
    #[error("missing required environment variable: {0}")]
    MissingVar(&'static str),
    #[error("invalid value for {name}: {reason}")]
    InvalidVar {
        name: &'static str,
        reason: &'static str,
    },
    #[error("DEV_AUTH_BYPASS must be false when APP_ENV is production")]
    DevBypassInProduction,
    #[error("PLUANG_SCOPES must be non-empty and strictly read-only (portfolio:read market:read)")]
    ForbiddenPluangScope,
}

#[derive(Clone)]
pub struct Config {
    pub database_url: String,
    pub bind_addr: String,
    pub jwt_secret: String,
    pub google_web_client_id: String,
    pub google_jwks_url: String,
    pub pluang_token_key: [u8; 32],
    pub pluang_mcp_url: String,
    pub pluang_auth_url: String,
    pub pluang_token_url: String,
    pub pluang_register_url: String,
    pub pluang_revoke_url: String,
    pub pluang_redirect_uri: String,
    pub pluang_scopes: String,
    pub app_env: String,
    pub dev_auth_bypass: bool,
    pub allowed_origins: Vec<String>,
}

impl fmt::Debug for Config {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Config")
            .field("database_url", &"<redacted>")
            .field("bind_addr", &self.bind_addr)
            .field("jwt_secret", &"<redacted>")
            .field("google_web_client_id", &self.google_web_client_id)
            .field("google_jwks_url", &self.google_jwks_url)
            .field("pluang_token_key", &"<redacted>")
            .field("pluang_mcp_url", &self.pluang_mcp_url)
            .field("pluang_auth_url", &self.pluang_auth_url)
            .field("pluang_token_url", &self.pluang_token_url)
            .field("pluang_register_url", &self.pluang_register_url)
            .field("pluang_revoke_url", &self.pluang_revoke_url)
            .field("pluang_redirect_uri", &self.pluang_redirect_uri)
            .field("pluang_scopes", &self.pluang_scopes)
            .field("app_env", &self.app_env)
            .field("dev_auth_bypass", &self.dev_auth_bypass)
            .field("allowed_origins", &self.allowed_origins)
            .finish()
    }
}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        let app_env = env_or_default("APP_ENV", DEFAULT_APP_ENV);
        let dev_auth_bypass = parse_bool_env("DEV_AUTH_BYPASS", false)?;

        let database_url = required_env("DATABASE_URL")?;
        let jwt_secret = required_env("JWT_SECRET")?;
        if jwt_secret.trim().is_empty() {
            return Err(ConfigError::InvalidVar {
                name: "JWT_SECRET",
                reason: "must not be empty",
            });
        }
        if app_env.eq_ignore_ascii_case("production") && jwt_secret.len() < 32 {
            return Err(ConfigError::InvalidVar {
                name: "JWT_SECRET",
                reason: "must be at least 32 bytes in production",
            });
        }

        let google_web_client_id = required_env("GOOGLE_WEB_CLIENT_ID")?;
        let pluang_token_key_raw = required_env("PLUANG_TOKEN_KEY")?;
        let pluang_token_key = parse_hex_key_32(&pluang_token_key_raw)?;

        let pluang_scopes = env_or_default("PLUANG_SCOPES", DEFAULT_PLUANG_SCOPES);
        let allowed_origins = parse_csv_env("ALLOWED_ORIGINS");

        let config = Self {
            database_url,
            bind_addr: env_or_default("BIND_ADDR", DEFAULT_BIND_ADDR),
            jwt_secret,
            google_web_client_id,
            google_jwks_url: env_or_default("GOOGLE_JWKS_URL", DEFAULT_GOOGLE_JWKS_URL),
            pluang_token_key,
            pluang_mcp_url: env_or_default("PLUANG_MCP_URL", DEFAULT_PLUANG_MCP_URL),
            pluang_auth_url: env_or_default("PLUANG_AUTH_URL", DEFAULT_PLUANG_AUTH_URL),
            pluang_token_url: env_or_default("PLUANG_TOKEN_URL", DEFAULT_PLUANG_TOKEN_URL),
            pluang_register_url: env_or_default("PLUANG_REGISTER_URL", DEFAULT_PLUANG_REGISTER_URL),
            pluang_revoke_url: env_or_default("PLUANG_REVOKE_URL", DEFAULT_PLUANG_REVOKE_URL),
            pluang_redirect_uri: env_or_default("PLUANG_REDIRECT_URI", DEFAULT_PLUANG_REDIRECT_URI),
            pluang_scopes,
            app_env,
            dev_auth_bypass,
            allowed_origins,
        };

        config.validate()?;
        Ok(config)
    }

    pub fn validate(&self) -> Result<(), ConfigError> {
        if self.app_env.eq_ignore_ascii_case("production") && self.dev_auth_bypass {
            return Err(ConfigError::DevBypassInProduction);
        }
        let mut count = 0usize;
        for scope in self.pluang_scopes.split_whitespace() {
            let lower = scope.to_ascii_lowercase();
            if lower == "trade:write"
                || lower.ends_with(":write")
                || !ALLOWED_PLUANG_SCOPES.contains(&lower.as_str())
            {
                return Err(ConfigError::ForbiddenPluangScope);
            }
            count += 1;
        }
        if count == 0 {
            return Err(ConfigError::ForbiddenPluangScope);
        }
        Ok(())
    }

    pub fn is_production(&self) -> bool {
        self.app_env.eq_ignore_ascii_case("production")
    }
}

fn required_env(name: &'static str) -> Result<String, ConfigError> {
    env::var(name)
        .map_err(|_| ConfigError::MissingVar(name))
        .and_then(|value| {
            if value.trim().is_empty() {
                Err(ConfigError::MissingVar(name))
            } else {
                Ok(value)
            }
        })
}

fn env_or_default(name: &'static str, default: &str) -> String {
    match env::var(name) {
        Ok(value) if !value.trim().is_empty() => value,
        _ => default.to_owned(),
    }
}

fn parse_csv_env(name: &'static str) -> Vec<String> {
    env::var(name)
        .unwrap_or_default()
        .split(',')
        .map(|entry| entry.trim().trim_end_matches('/').to_owned())
        .filter(|entry| !entry.is_empty())
        .collect()
}

fn parse_bool_env(name: &'static str, default: bool) -> Result<bool, ConfigError> {
    match env::var(name) {
        Ok(value) => match value.trim().to_ascii_lowercase().as_str() {
            "" => Ok(default),
            "true" | "1" => Ok(true),
            "false" | "0" => Ok(false),
            _ => Err(ConfigError::InvalidVar {
                name,
                reason: "expected true, false, 1, or 0",
            }),
        },
        Err(_) => Ok(default),
    }
}

fn parse_hex_key_32(raw: &str) -> Result<[u8; 32], ConfigError> {
    let bytes = hex::decode(raw.trim()).map_err(|_| ConfigError::InvalidVar {
        name: "PLUANG_TOKEN_KEY",
        reason: "must be valid 64-character hex representing 32 bytes",
    })?;
    let key: [u8; 32] = bytes.try_into().map_err(|_| ConfigError::InvalidVar {
        name: "PLUANG_TOKEN_KEY",
        reason: "must decode to exactly 32 bytes (64 hex chars)",
    })?;
    Ok(key)
}
