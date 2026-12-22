use std::sync::{
    atomic::{AtomicUsize, Ordering},
    Arc,
};

use axum::http::StatusCode;
use axum::routing::post;
use axum::{Json, Router};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use chrono::NaiveDate;
use kasa_backend::config::Config;
use kasa_backend::db::{create_pool, run_migrations};
use kasa_backend::services::crypto::{
    generate_pkce_pair, generate_random_token, sha256_hex, TokenCipher,
};
use kasa_backend::services::pluang::{
    get_status, parse_decimal_to_minor, parse_portfolio_response, sync_now,
    validate_read_only_scopes, READ_ONLY_SCOPES,
};
use serde_json::json;
use sha2::{Digest, Sha256};
use tokio::net::TcpListener;
use uuid::Uuid;

#[test]
fn token_cipher_round_trip_and_format() {
    let key = [0x42u8; 32];
    let cipher = TokenCipher::new(key);

    let secret = "pluang-access-token-secret-value";
    let enc1 = cipher.encrypt(secret).expect("encrypt should succeed");
    let enc2 = cipher.encrypt(secret).expect("encrypt should succeed");

    assert!(enc1.starts_with("v1:"));
    assert!(enc2.starts_with("v1:"));
    assert_ne!(
        enc1, enc2,
        "random 12-byte nonce must produce distinct ciphertexts"
    );
    assert!(!enc1.contains(secret));

    let dec1 = cipher.decrypt(&enc1).expect("decrypt should succeed");
    let dec2 = cipher.decrypt(&enc2).expect("decrypt should succeed");
    assert_eq!(dec1, secret);
    assert_eq!(dec2, secret);
}

#[test]
fn token_cipher_rejects_wrong_key_and_tampered_payload() {
    let cipher_a = TokenCipher::new([0x11u8; 32]);
    let cipher_b = TokenCipher::new([0x22u8; 32]);

    let encrypted = cipher_a.encrypt("top-secret-token").expect("encrypt ok");
    assert!(cipher_b.decrypt(&encrypted).is_err());
    assert!(cipher_a.decrypt("not-v1:AAAA").is_err());
    assert!(cipher_a.decrypt("v1:invalid-base64!!!").is_err());
    assert!(cipher_a.decrypt("v1:AAAA").is_err());
}

#[test]
fn pkce_s256_pair_matches_rfc7636() {
    let (verifier, challenge) = generate_pkce_pair();
    assert!(verifier.len() >= 43 && verifier.len() <= 128);

    let expected = URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()));
    assert_eq!(challenge, expected);

    let tok = generate_random_token(32);
    assert!(!tok.is_empty());
    assert_eq!(sha256_hex("abc").len(), 64);
    assert_eq!(
        sha256_hex("abc"),
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    );
}

#[test]
fn strictly_read_only_scopes_enforced() {
    let valid = validate_read_only_scopes(READ_ONLY_SCOPES).expect("read-only scopes valid");
    assert_eq!(valid, "portfolio:read market:read");
    assert!(!valid.contains("trade:write"));

    assert!(validate_read_only_scopes("portfolio:read trade:write").is_err());
    assert!(validate_read_only_scopes("trade:write").is_err());
    assert!(validate_read_only_scopes("market:read account:write").is_err());
    assert!(validate_read_only_scopes("   ").is_err());
    assert!(validate_read_only_scopes("portfolio:read unknown:scope").is_err());
}

#[test]
fn parse_decimal_to_minor_rounds_without_floats() {
    assert_eq!(parse_decimal_to_minor(&json!(15000), 0), Some(15000));
    assert_eq!(parse_decimal_to_minor(&json!("15000.49"), 0), Some(15000));
    assert_eq!(parse_decimal_to_minor(&json!("15000.50"), 0), Some(15001));
    assert_eq!(parse_decimal_to_minor(&json!("123.45"), 2), Some(12345));
    assert_eq!(parse_decimal_to_minor(&json!("123.456"), 2), Some(12346));
    assert_eq!(parse_decimal_to_minor(&json!("-42.1"), 2), Some(-4210));
    assert_eq!(parse_decimal_to_minor(&json!(100.75), 2), Some(10075));
    assert_eq!(parse_decimal_to_minor(&json!("not-a-number"), 0), None);
}

#[test]
fn parse_portfolio_response_handles_mcp_sse_and_computes_usd_cents() {
    let date = NaiveDate::from_ymd_opt(2026, 12, 22).expect("valid date");
    let sse = concat!(
        "event: message\n",
        "data: {\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"{\\\"fx_rate_idr\\\":16000,\\\"holdings\\\":[{\\\"name\\\":\\\"Pluang US Stocks\\\",\\\"market_value_idr\\\":\\\"16000000.4\\\"},{\\\"name\\\":\\\"Pluang Crypto\\\",\\\"market_value_minor\\\":5000000,\\\"usd_value\\\":\\\"312.50\\\"}]}\"}]}}\n\n"
    );

    let vals = parse_portfolio_response(sse, date).expect("SSE payload should parse");
    assert_eq!(vals.len(), 2);

    assert_eq!(vals[0].pocket_name, "Pluang US Stocks");
    assert_eq!(vals[0].market_value_minor, 16_000_000);
    assert_eq!(vals[0].fx_rate_idr, Some(16_000));
    assert_eq!(vals[0].usd_value_cents, Some(100_000));
    assert_eq!(vals[0].recorded_date, date);

    assert_eq!(vals[1].pocket_name, "Pluang Crypto");
    assert_eq!(vals[1].market_value_minor, 5_000_000);
    assert_eq!(vals[1].usd_value_cents, Some(31_250));
}

#[tokio::test]
async fn sync_401_invalid_token_marks_expired_and_preserves_cached_valuations() {
    let Ok(database_url) = std::env::var("DATABASE_URL") else {
        eprintln!("skipping DB-backed Pluang test because DATABASE_URL is not set");
        return;
    };

    let pool = create_pool(&database_url).await.expect("connect postgres");
    run_migrations(&pool).await.expect("run migrations");

    let mcp_hits = Arc::new(AtomicUsize::new(0));
    let mcp_hits_clone = Arc::clone(&mcp_hits);
    let token_hits = Arc::new(AtomicUsize::new(0));
    let token_hits_clone = Arc::clone(&token_hits);

    let mock_app = Router::new()
        .route(
            "/mcp",
            post(move || {
                let hits = Arc::clone(&mcp_hits_clone);
                async move {
                    hits.fetch_add(1, Ordering::SeqCst);
                    (
                        StatusCode::UNAUTHORIZED,
                        Json(json!({
                            "error": "invalid_token",
                            "error_description": "access token expired"
                        })),
                    )
                }
            }),
        )
        .route(
            "/token",
            post(move || {
                let hits = Arc::clone(&token_hits_clone);
                async move {
                    hits.fetch_add(1, Ordering::SeqCst);
                    (
                        StatusCode::BAD_REQUEST,
                        Json(json!({
                            "error": "invalid_grant",
                            "error_description": "refresh token revoked"
                        })),
                    )
                }
            }),
        );

    let listener = TcpListener::bind("127.0.0.1:0")
        .await
        .expect("bind mock server");
    let addr = listener.local_addr().expect("mock local addr");
    let server = tokio::spawn(async move {
        axum::serve(listener, mock_app).await.expect("serve mock");
    });

    let key = [0x99u8; 32];
    let cipher = TokenCipher::new(key);
    let base_url = format!("http://{addr}");
    let redirect_uri = format!("{base_url}/callback-{id}", id = Uuid::now_v7());

    let config = Config {
        database_url,
        bind_addr: "127.0.0.1:0".to_string(),
        jwt_secret: "test-jwt-secret".to_string(),
        google_web_client_id: "test-client-id".to_string(),
        google_jwks_url: format!("{base_url}/jwks"),
        pluang_token_key: key,
        pluang_mcp_url: format!("{base_url}/mcp"),
        pluang_auth_url: format!("{base_url}/authorize"),
        pluang_token_url: format!("{base_url}/token"),
        pluang_register_url: format!("{base_url}/register"),
        pluang_revoke_url: format!("{base_url}/revoke"),
        pluang_redirect_uri: redirect_uri.clone(),
        pluang_scopes: READ_ONLY_SCOPES.to_string(),
        app_env: "test".to_string(),
        dev_auth_bypass: false,
        allowed_origins: Vec::new(),
    };

    let user_id = Uuid::now_v7();
    let group_id = Uuid::now_v7();
    let pocket_id = Uuid::now_v7();
    let val_id = Uuid::now_v7();
    let cached_value_minor: i64 = 25_000_000;
    let cached_usd_cents: i64 = 156_250;
    let cached_fx: i64 = 16_000;

    sqlx::query(
        "INSERT INTO users (id, google_sub, email, display_name, base_currency, cycle_start_day, pluang_enabled)
         VALUES ($1, $2, $3, $4, 'IDR', 1, TRUE)",
    )
    .bind(user_id)
    .bind(format!("sub-{user_id}"))
    .bind(format!("{user_id}@example.test"))
    .bind("Test Investor")
    .execute(&pool)
    .await
    .expect("insert user");

    sqlx::query(
        "INSERT INTO pocket_groups (id, user_id, name, sort_order)
         VALUES ($1, $2, 'Investments', 1)",
    )
    .bind(group_id)
    .bind(user_id)
    .execute(&pool)
    .await
    .expect("insert group");

    sqlx::query(
        "INSERT INTO pockets (id, user_id, group_id, name, currency_code, pocket_type, initial_balance_minor)
         VALUES ($1, $2, $3, 'Pluang US Stocks', 'IDR', 'investment_pluang', 0)",
    )
    .bind(pocket_id)
    .bind(user_id)
    .bind(group_id)
    .execute(&pool)
    .await
    .expect("insert pocket");

    sqlx::query(
        "INSERT INTO pocket_valuations (id, user_id, pocket_id, recorded_date, market_value_minor, usd_value_cents, fx_rate_idr)
         VALUES ($1, $2, $3, CURRENT_DATE, $4, $5, $6)",
    )
    .bind(val_id)
    .bind(user_id)
    .bind(pocket_id)
    .bind(cached_value_minor)
    .bind(cached_usd_cents)
    .bind(cached_fx)
    .execute(&pool)
    .await
    .expect("insert cached valuation");

    let enc_secret = cipher
        .encrypt("mock-client-secret")
        .expect("encrypt secret");
    sqlx::query(
        "INSERT INTO pluang_oauth_clients (redirect_uri, client_id, encrypted_client_secret, scopes)
         VALUES ($1, 'mock-client-id', $2, $3)",
    )
    .bind(&redirect_uri)
    .bind(&enc_secret)
    .bind(READ_ONLY_SCOPES)
    .execute(&pool)
    .await
    .expect("insert oauth client");

    let enc_access = cipher.encrypt("expired-access").expect("encrypt access");
    let enc_refresh = cipher.encrypt("revoked-refresh").expect("encrypt refresh");
    sqlx::query(
        "INSERT INTO pluang_connections (user_id, encrypted_access_token, encrypted_refresh_token, status, scope)
         VALUES ($1, $2, $3, 'connected', $4)",
    )
    .bind(user_id)
    .bind(&enc_access)
    .bind(&enc_refresh)
    .bind(READ_ONLY_SCOPES)
    .execute(&pool)
    .await
    .expect("insert connection");

    let http = reqwest::Client::new();
    let sync_err = sync_now(&pool, &http, &config, &cipher, user_id).await;
    assert!(sync_err.is_err(), "expired session must return error");
    assert_eq!(mcp_hits.load(Ordering::SeqCst), 1);
    assert_eq!(token_hits.load(Ordering::SeqCst), 1);

    let status = get_status(&pool, user_id).await.expect("status ok");
    assert!(status.enabled);
    assert_eq!(status.status, "expired");
    assert_eq!(status.cached_valuations_count, 1);

    let preserved: i64 = sqlx::query_scalar(
        "SELECT market_value_minor FROM pocket_valuations WHERE id = $1 AND user_id = $2",
    )
    .bind(val_id)
    .bind(user_id)
    .fetch_one(&pool)
    .await
    .expect("cached valuation must remain intact");
    assert_eq!(preserved, cached_value_minor);

    // Clean up test rows.
    sqlx::query("DELETE FROM pluang_oauth_clients WHERE redirect_uri = $1")
        .bind(&redirect_uri)
        .execute(&pool)
        .await
        .expect("cleanup oauth client");
    sqlx::query("DELETE FROM users WHERE id = $1")
        .bind(user_id)
        .execute(&pool)
        .await
        .expect("cleanup user");

    server.abort();
}
