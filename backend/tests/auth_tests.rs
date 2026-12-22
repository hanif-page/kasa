use std::sync::Arc;

use axum::body::Body;
use axum::http::{header, Request, StatusCode};
use axum::routing::get;
use axum::{Json, Router};
use chrono::Utc;
use jsonwebtoken::{encode, Algorithm, EncodingKey, Header};
use serde_json::json;
use sqlx::postgres::PgPoolOptions;
use tower::ServiceExt;
use uuid::Uuid;

use kasa_backend::auth::jwt::TOKEN_TTL_SECONDS;
use kasa_backend::auth::{issue_token, verify_token, AuthUser, Claims, JwksCache};
use kasa_backend::config::Config;
use kasa_backend::routes;
use kasa_backend::services::crypto::TokenCipher;
use kasa_backend::state::AppState;

const TEST_SECRET: &str = "test-jwt-secret-key-for-kasa-auth-tests";

fn test_state(app_env: &str, dev_auth_bypass: bool, jwks_url: &str) -> AppState {
    let config = Config {
        database_url: "postgres://postgres:postgres@127.0.0.1:5432/kasa_test".to_string(),
        bind_addr: "127.0.0.1:0".to_string(),
        jwt_secret: TEST_SECRET.to_string(),
        google_web_client_id: "test-google-client-id.apps.googleusercontent.com".to_string(),
        google_jwks_url: jwks_url.to_string(),
        pluang_token_key: [7u8; 32],
        pluang_mcp_url: "https://mcp.pluang.com/mcp".to_string(),
        pluang_auth_url: "https://mcp.pluang.com/authorize".to_string(),
        pluang_token_url: "https://mcp.pluang.com/token".to_string(),
        pluang_register_url: "https://mcp.pluang.com/register".to_string(),
        pluang_revoke_url: "https://mcp.pluang.com/revoke".to_string(),
        pluang_redirect_uri: "http://127.0.0.1:8080/api/v1/pluang/callback".to_string(),
        pluang_scopes: "portfolio:read market:read".to_string(),
        app_env: app_env.to_string(),
        dev_auth_bypass,
        allowed_origins: Vec::new(),
    };

    let pool = PgPoolOptions::new()
        .connect_lazy(&config.database_url)
        .expect("lazy pool creation should not connect");

    AppState {
        pool,
        config: Arc::new(config),
        http: reqwest::Client::new(),
        jwks: Arc::new(JwksCache::new(jwks_url.to_string())),
        cipher: Arc::new(TokenCipher::new([7u8; 32])),
    }
}

fn protected_test_router(state: AppState) -> Router {
    async fn me(user: AuthUser) -> Json<serde_json::Value> {
        Json(json!({
            "user_id": user.user_id,
            "email": user.email,
        }))
    }

    Router::new().route("/protected", get(me)).with_state(state)
}

#[test]
fn jwt_issue_and_verify_round_trip() {
    let user_id = Uuid::now_v7();
    let email = "alice@example.com";

    let token = issue_token(TEST_SECRET, user_id, email).expect("issue_token should succeed");
    let claims = verify_token(TEST_SECRET, &token).expect("verify_token should succeed");

    assert_eq!(claims.sub, user_id);
    assert_eq!(claims.email, email);
    assert_eq!(
        i64::try_from(claims.exp - claims.iat).expect("ttl fits i64"),
        TOKEN_TTL_SECONDS
    );
}

#[test]
fn jwt_verify_rejects_wrong_secret() {
    let user_id = Uuid::now_v7();
    let token = issue_token(TEST_SECRET, user_id, "alice@example.com").expect("issue_token");
    let err = verify_token("different-secret", &token).expect_err("wrong secret must fail");
    let debug = format!("{err:?}");
    assert!(debug.contains("Unauthorized"));
}

#[test]
fn jwt_verify_rejects_expired_token() {
    let now = Utc::now().timestamp();
    let expired_claims = Claims {
        sub: Uuid::now_v7(),
        email: "expired@example.com".to_string(),
        iat: usize::try_from(now - 3600).expect("iat"),
        exp: usize::try_from(now - 120).expect("exp"),
    };

    let token = encode(
        &Header::new(Algorithm::HS256),
        &expired_claims,
        &EncodingKey::from_secret(TEST_SECRET.as_bytes()),
    )
    .expect("encode expired token");

    let err = verify_token(TEST_SECRET, &token).expect_err("expired token must fail");
    assert!(format!("{err:?}").contains("Unauthorized"));
}

#[test]
fn jwt_verify_rejects_malformed_and_empty_tokens() {
    for bad in ["", "   ", "not-a-jwt", "a.b.c", "eyJhbGciOiJub25lIn0.e30."] {
        let err = verify_token(TEST_SECRET, bad).expect_err("malformed token must fail");
        assert!(format!("{err:?}").contains("Unauthorized"));
    }
}

#[tokio::test]
async fn auth_user_extractor_accepts_valid_bearer_token() {
    let state = test_state("development", false, "http://127.0.0.1:1/jwks");
    let app = protected_test_router(state);

    let user_id = Uuid::now_v7();
    let token = issue_token(TEST_SECRET, user_id, "valid@example.com").expect("issue_token");

    let response = app
        .oneshot(
            Request::builder()
                .uri("/protected")
                .header(header::AUTHORIZATION, format!("Bearer {token}"))
                .body(Body::empty())
                .expect("build request"),
        )
        .await
        .expect("send request");

    assert_eq!(response.status(), StatusCode::OK);
}

#[tokio::test]
async fn auth_user_extractor_rejects_missing_and_invalid_headers() {
    let state = test_state("development", false, "http://127.0.0.1:1/jwks");

    let now = Utc::now().timestamp();
    let expired_token = encode(
        &Header::new(Algorithm::HS256),
        &Claims {
            sub: Uuid::now_v7(),
            email: "old@example.com".to_string(),
            iat: usize::try_from(now - 3600).expect("iat"),
            exp: usize::try_from(now - 120).expect("exp"),
        },
        &EncodingKey::from_secret(TEST_SECRET.as_bytes()),
    )
    .expect("encode expired token");

    let bad_headers = [
        None,
        Some("Basic dXNlcjpwYXNz".to_string()),
        Some("Bearer".to_string()),
        Some("Bearer ".to_string()),
        Some("Bearer not.a.jwt".to_string()),
        Some(format!("Bearer {expired_token}")),
        Some(format!("Bearer {expired_token} extra")),
    ];

    for auth_header in bad_headers {
        let app = protected_test_router(state.clone());
        let mut builder = Request::builder().uri("/protected");
        if let Some(val) = auth_header {
            builder = builder.header(header::AUTHORIZATION, val);
        }

        let response = app
            .oneshot(builder.body(Body::empty()).expect("build request"))
            .await
            .expect("send request");

        assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
    }
}

#[tokio::test]
async fn dev_auth_route_returns_404_when_bypass_disabled() {
    let state = test_state("development", false, "http://127.0.0.1:1/jwks");
    let app = Router::new()
        .nest("/api/v1/auth", routes::auth::router())
        .with_state(state);

    let response = app
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/auth/dev")
                .header(header::CONTENT_TYPE, "application/json")
                .body(Body::from(
                    r#"{"email":"dev@example.com","display_name":"Dev"}"#,
                ))
                .expect("build request"),
        )
        .await
        .expect("send request");

    assert_eq!(response.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn dev_auth_route_returns_404_in_production_even_if_bypass_true() {
    for env_name in ["production", "Production", "PRODUCTION"] {
        let state = test_state(env_name, true, "http://127.0.0.1:1/jwks");
        let app = Router::new()
            .nest("/api/v1/auth", routes::auth::router())
            .with_state(state);

        let response = app
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/api/v1/auth/dev")
                    .header(header::CONTENT_TYPE, "application/json")
                    .body(Body::from(
                        r#"{"email":"dev@example.com","display_name":"Dev"}"#,
                    ))
                    .expect("build request"),
            )
            .await
            .expect("send request");

        assert_eq!(response.status(), StatusCode::NOT_FOUND);
    }
}

#[tokio::test]
async fn google_jwks_rejects_invalid_headers_and_unknown_kid() {
    let mock_jwks = Router::new().route(
        "/certs",
        get(|| async {
            (
                [(header::CACHE_CONTROL, "public, max-age=300")],
                Json(json!({ "keys": [] })),
            )
        }),
    );

    let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
        .await
        .expect("bind mock jwks server");
    let addr = listener.local_addr().expect("mock addr");
    let server = tokio::spawn(async move {
        let _ = axum::serve(listener, mock_jwks).await;
    });

    let cache = JwksCache::new(format!("http://{addr}/certs"));
    let client = reqwest::Client::new();
    let aud = "test-aud.apps.googleusercontent.com";

    // Empty token
    assert!(cache.verify_id_token(&client, "   ", aud).await.is_err());

    // Malformed token
    assert!(cache
        .verify_id_token(&client, "malformed.token", aud)
        .await
        .is_err());

    // HS256 token rejected (must be RS256)
    let hs256_token = issue_token(TEST_SECRET, Uuid::now_v7(), "x@example.com").expect("hs256");
    assert!(cache
        .verify_id_token(&client, &hs256_token, aud)
        .await
        .is_err());

    // RS256 header with unknown kid rejected against mock JWKS
    // Header: {"alg":"RS256","typ":"JWT","kid":"missing-kid"}
    let header_b64 = "eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCIsImtpZCI6Im1pc3Npbmcta2lkIn0";
    let payload_b64 = "eyJzdWIiOiIxMjMifQ";
    let fake_rs256 = format!("{header_b64}.{payload_b64}.c2ln");
    let err = cache
        .verify_id_token(&client, &fake_rs256, aud)
        .await
        .expect_err("unknown kid must fail");
    assert!(format!("{err:?}").contains("Unauthorized"));

    server.abort();
}

#[tokio::test]
async fn cors_restricts_origins_when_configured() {
    let mut state = test_state("production", false, "http://127.0.0.1:9/jwks");
    let mut config = (*state.config).clone();
    config.allowed_origins = vec!["https://kasa.amrhanif15.workers.dev".to_string()];
    state.config = Arc::new(config);

    let app = kasa_backend::build_router(state);

    let allowed_req = Request::builder()
        .uri("/health")
        .header(header::ORIGIN, "https://kasa.amrhanif15.workers.dev")
        .body(Body::empty())
        .expect("request build should succeed");
    let allowed_res = app.clone().oneshot(allowed_req).await.expect("oneshot ok");
    assert_eq!(
        allowed_res
            .headers()
            .get(header::ACCESS_CONTROL_ALLOW_ORIGIN)
            .and_then(|v| v.to_str().ok()),
        Some("https://kasa.amrhanif15.workers.dev")
    );

    let blocked_req = Request::builder()
        .uri("/health")
        .header(header::ORIGIN, "https://evil.example.com")
        .body(Body::empty())
        .expect("request build should succeed");
    let blocked_res = app.oneshot(blocked_req).await.expect("oneshot ok");
    assert!(
        blocked_res
            .headers()
            .get(header::ACCESS_CONTROL_ALLOW_ORIGIN)
            .is_none(),
        "disallowed origin must not receive access-control-allow-origin"
    );
}
