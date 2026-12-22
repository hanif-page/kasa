use axum::body::Body;
use axum::http::{header, Request, StatusCode};
use chrono::{DateTime, Duration, NaiveDate, TimeZone, Utc};
use http_body_util::BodyExt;
use kasa_backend::auth::jwt::issue_token;
use kasa_backend::build_router;
use kasa_backend::config::Config;
use kasa_backend::db::{create_pool, run_migrations};
use kasa_backend::error::AppError;
use kasa_backend::models::sync::{
    CategoryDto, PocketDto, PocketGroupDto, PocketValuationDto, SyncPullResponse, SyncPushRequest,
    SyncPushResponse, TransactionDto, UserSettingsDto,
};
use kasa_backend::services::sync;
use kasa_backend::state::AppState;
use sqlx::PgPool;
use tower::ServiceExt;
use uuid::Uuid;

fn ts(seconds_offset: i64) -> DateTime<Utc> {
    Utc.with_ymd_and_hms(2026, 1, 15, 12, 0, 0)
        .single()
        .expect("valid fixed timestamp")
        + Duration::seconds(seconds_offset)
}

async fn setup_pool() -> PgPool {
    let database_url =
        std::env::var("DATABASE_URL").expect("DATABASE_URL must be set for sync integration tests");
    let pool = create_pool(&database_url)
        .await
        .expect("failed to connect to postgres");
    run_migrations(&pool)
        .await
        .expect("failed to run migrations");
    pool
}

async fn create_test_user(pool: &PgPool, updated_at: DateTime<Utc>) -> Uuid {
    let user_id = Uuid::now_v7();
    let google_sub = format!("sync-test-{user_id}");
    let email = format!("{user_id}@kasa.test");
    sqlx::query(
        "INSERT INTO users (id, google_sub, email, display_name, base_currency, cycle_start_day, pluang_enabled, created_at, updated_at)
         VALUES ($1, $2, $3, 'Test User', 'IDR', 1, FALSE, $4, $4)",
    )
    .bind(user_id)
    .bind(google_sub)
    .bind(email)
    .bind(updated_at)
    .execute(pool)
    .await
    .expect("failed to insert test user");
    user_id
}

async fn cleanup_user(pool: &PgPool, user_id: Uuid) {
    sqlx::query("DELETE FROM users WHERE id = $1")
        .bind(user_id)
        .execute(pool)
        .await
        .expect("failed to cleanup test user");
}

fn test_config(database_url: String) -> Config {
    Config {
        database_url,
        bind_addr: "127.0.0.1:0".to_owned(),
        jwt_secret: "test-jwt-secret-at-least-32-bytes-long".to_owned(),
        google_web_client_id: "test-client-id".to_owned(),
        google_jwks_url: "http://127.0.0.1:9/jwks".to_owned(),
        pluang_token_key: [7u8; 32],
        pluang_mcp_url: "http://127.0.0.1:9/mcp".to_owned(),
        pluang_auth_url: "http://127.0.0.1:9/authorize".to_owned(),
        pluang_token_url: "http://127.0.0.1:9/token".to_owned(),
        pluang_register_url: "http://127.0.0.1:9/register".to_owned(),
        pluang_revoke_url: "http://127.0.0.1:9/revoke".to_owned(),
        pluang_redirect_uri: "http://127.0.0.1:9/callback".to_owned(),
        pluang_scopes: "portfolio:read market:read".to_owned(),
        app_env: "development".to_owned(),
        dev_auth_bypass: false,
        allowed_origins: Vec::new(),
    }
}

#[tokio::test]
async fn push_and_pull_roundtrip_starts_with_zero_categories() {
    let pool = setup_pool().await;
    let user_id = create_test_user(&pool, ts(0)).await;

    let initial = sync::pull(&pool, user_id, None)
        .await
        .expect("initial pull failed");
    assert!(initial.categories.is_empty());
    assert!(initial.pocket_groups.is_empty());
    assert!(initial.pockets.is_empty());
    assert!(initial.transactions.is_empty());
    assert!(initial.pocket_valuations.is_empty());
    assert_eq!(initial.user_settings.expect("settings").cycle_start_day, 1);

    let group_id = Uuid::now_v7();
    let pocket_id = Uuid::now_v7();
    let category_id = Uuid::now_v7();
    let tx_id = Uuid::now_v7();
    let valuation_id = Uuid::now_v7();
    let recorded_date = NaiveDate::from_ymd_opt(2026, 1, 15).expect("valid date");

    let req = SyncPushRequest {
        user_settings: Some(UserSettingsDto {
            display_name: "Hanif".to_owned(),
            base_currency: "idr".to_owned(),
            cycle_start_day: 25,
            pluang_enabled: true, // must be ignored by sync push
            updated_at: ts(10),
        }),
        pocket_groups: vec![PocketGroupDto {
            id: group_id,
            name: "Bank Accounts".to_owned(),
            sort_order: 1,
            updated_at: ts(10),
            deleted_at: None,
        }],
        pockets: vec![PocketDto {
            id: pocket_id,
            group_id,
            name: "BCA".to_owned(),
            currency_code: "idr".to_owned(),
            pocket_type: "standard".to_owned(),
            initial_balance_minor: 15_000_000_000,
            updated_at: ts(10),
            deleted_at: None,
        }],
        categories: vec![CategoryDto {
            id: category_id,
            name: "Food".to_owned(),
            kind: "expense".to_owned(),
            icon: Some("utensils".to_owned()),
            color_hex: Some("#FF6B6B".to_owned()),
            sort_order: 0,
            updated_at: ts(10),
            deleted_at: None,
        }],
        transactions: vec![TransactionDto {
            id: tx_id,
            pocket_id,
            tx_type: "expense".to_owned(),
            amount_minor: -75_000,
            category_id: Some(category_id),
            transfer_group_id: None,
            note: Some("Lunch".to_owned()),
            occurred_at: ts(5),
            updated_at: ts(10),
            deleted_at: None,
        }],
        pocket_valuations: vec![PocketValuationDto {
            id: valuation_id,
            pocket_id,
            recorded_date,
            market_value_minor: 14_999_925_000,
            usd_value_cents: Some(925_000),
            fx_rate_idr: Some(16_216),
            updated_at: ts(10),
        }],
    };

    let push_res = sync::push(&pool, user_id, req).await.expect("push failed");
    assert_eq!(push_res.applied_count, 6);

    let pulled = sync::pull(&pool, user_id, None).await.expect("pull failed");
    let settings = pulled.user_settings.expect("settings present");
    assert_eq!(settings.display_name, "Hanif");
    assert_eq!(settings.base_currency, "IDR");
    assert_eq!(settings.cycle_start_day, 25);
    assert!(!settings.pluang_enabled);

    assert_eq!(pulled.pocket_groups.len(), 1);
    assert_eq!(pulled.pockets.len(), 1);
    assert_eq!(pulled.pockets[0].currency_code, "IDR");
    assert_eq!(pulled.pockets[0].initial_balance_minor, 15_000_000_000);
    assert_eq!(pulled.categories.len(), 1);
    assert_eq!(pulled.transactions.len(), 1);
    assert_eq!(pulled.transactions[0].amount_minor, -75_000);
    assert_eq!(pulled.pocket_valuations.len(), 1);
    assert_eq!(pulled.pocket_valuations[0].usd_value_cents, Some(925_000));
    assert_eq!(pulled.pocket_valuations[0].fx_rate_idr, Some(16_216));

    cleanup_user(&pool, user_id).await;
}

#[tokio::test]
async fn push_lww_newer_wins_and_older_ignored() {
    let pool = setup_pool().await;
    let user_id = create_test_user(&pool, ts(0)).await;
    let group_id = Uuid::now_v7();

    let first = SyncPushRequest {
        pocket_groups: vec![PocketGroupDto {
            id: group_id,
            name: "Initial".to_owned(),
            sort_order: 1,
            updated_at: ts(20),
            deleted_at: None,
        }],
        ..Default::default()
    };
    assert_eq!(
        sync::push(&pool, user_id, first)
            .await
            .expect("first")
            .applied_count,
        1
    );

    let older = SyncPushRequest {
        pocket_groups: vec![PocketGroupDto {
            id: group_id,
            name: "Stale".to_owned(),
            sort_order: 99,
            updated_at: ts(10),
            deleted_at: None,
        }],
        ..Default::default()
    };
    assert_eq!(
        sync::push(&pool, user_id, older)
            .await
            .expect("older")
            .applied_count,
        0
    );

    let pulled = sync::pull(&pool, user_id, None).await.expect("pull");
    assert_eq!(pulled.pocket_groups[0].name, "Initial");
    assert_eq!(pulled.pocket_groups[0].sort_order, 1);

    let equal = SyncPushRequest {
        pocket_groups: vec![PocketGroupDto {
            id: group_id,
            name: "SameTs".to_owned(),
            sort_order: 2,
            updated_at: ts(20),
            deleted_at: None,
        }],
        ..Default::default()
    };
    assert_eq!(
        sync::push(&pool, user_id, equal)
            .await
            .expect("equal")
            .applied_count,
        1
    );

    let newer = SyncPushRequest {
        pocket_groups: vec![PocketGroupDto {
            id: group_id,
            name: "Newest".to_owned(),
            sort_order: 3,
            updated_at: ts(30),
            deleted_at: None,
        }],
        ..Default::default()
    };
    assert_eq!(
        sync::push(&pool, user_id, newer)
            .await
            .expect("newer")
            .applied_count,
        1
    );

    let pulled = sync::pull(&pool, user_id, None).await.expect("pull final");
    assert_eq!(pulled.pocket_groups[0].name, "Newest");
    assert_eq!(pulled.pocket_groups[0].sort_order, 3);

    cleanup_user(&pool, user_id).await;
}

#[tokio::test]
async fn push_soft_delete_propagates_on_pull() {
    let pool = setup_pool().await;
    let user_id = create_test_user(&pool, ts(0)).await;
    let group_id = Uuid::now_v7();
    let pocket_id = Uuid::now_v7();
    let tx_id = Uuid::now_v7();

    sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            pocket_groups: vec![PocketGroupDto {
                id: group_id,
                name: "Cash".to_owned(),
                sort_order: 0,
                updated_at: ts(10),
                deleted_at: None,
            }],
            pockets: vec![PocketDto {
                id: pocket_id,
                group_id,
                name: "Wallet".to_owned(),
                currency_code: "IDR".to_owned(),
                pocket_type: "standard".to_owned(),
                initial_balance_minor: 500_000,
                updated_at: ts(10),
                deleted_at: None,
            }],
            transactions: vec![TransactionDto {
                id: tx_id,
                pocket_id,
                tx_type: "expense".to_owned(),
                amount_minor: -25_000,
                category_id: None,
                transfer_group_id: None,
                note: Some("Coffee".to_owned()),
                occurred_at: ts(10),
                updated_at: ts(10),
                deleted_at: None,
            }],
            ..Default::default()
        },
    )
    .await
    .expect("initial push");

    sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            transactions: vec![TransactionDto {
                id: tx_id,
                pocket_id,
                tx_type: "expense".to_owned(),
                amount_minor: -25_000,
                category_id: None,
                transfer_group_id: None,
                note: Some("Coffee".to_owned()),
                occurred_at: ts(10),
                updated_at: ts(25),
                deleted_at: Some(ts(25)),
            }],
            ..Default::default()
        },
    )
    .await
    .expect("soft delete push");

    let delta = sync::pull(&pool, user_id, Some(ts(10)))
        .await
        .expect("delta pull");
    assert!(delta.pocket_groups.is_empty());
    assert!(delta.pockets.is_empty());
    assert_eq!(delta.transactions.len(), 1);
    assert_eq!(delta.transactions[0].id, tx_id);
    assert_eq!(delta.transactions[0].deleted_at, Some(ts(25)));

    cleanup_user(&pool, user_id).await;
}

#[tokio::test]
async fn cross_user_uuid_overwrite_and_foreign_refs_are_blocked() {
    let pool = setup_pool().await;
    let user_a = create_test_user(&pool, ts(0)).await;
    let user_b = create_test_user(&pool, ts(0)).await;

    let group_a = Uuid::now_v7();
    let pocket_a = Uuid::now_v7();
    let category_a = Uuid::now_v7();
    let tx_a = Uuid::now_v7();

    sync::push(
        &pool,
        user_a,
        SyncPushRequest {
            pocket_groups: vec![PocketGroupDto {
                id: group_a,
                name: "User A Group".to_owned(),
                sort_order: 0,
                updated_at: ts(10),
                deleted_at: None,
            }],
            pockets: vec![PocketDto {
                id: pocket_a,
                group_id: group_a,
                name: "User A Pocket".to_owned(),
                currency_code: "IDR".to_owned(),
                pocket_type: "standard".to_owned(),
                initial_balance_minor: 1_000_000,
                updated_at: ts(10),
                deleted_at: None,
            }],
            categories: vec![CategoryDto {
                id: category_a,
                name: "User A Cat".to_owned(),
                kind: "expense".to_owned(),
                icon: None,
                color_hex: None,
                sort_order: 0,
                updated_at: ts(10),
                deleted_at: None,
            }],
            transactions: vec![TransactionDto {
                id: tx_a,
                pocket_id: pocket_a,
                tx_type: "expense".to_owned(),
                amount_minor: -10_000,
                category_id: Some(category_a),
                transfer_group_id: None,
                note: Some("private".to_owned()),
                occurred_at: ts(10),
                updated_at: ts(10),
                deleted_at: None,
            }],
            ..Default::default()
        },
    )
    .await
    .expect("user a push");

    // Direct overwrite attempt on group & category with newer timestamps is ignored (0 rows applied).
    let hijack_group = sync::push(
        &pool,
        user_b,
        SyncPushRequest {
            pocket_groups: vec![PocketGroupDto {
                id: group_a,
                name: "Hacked".to_owned(),
                sort_order: 0,
                updated_at: ts(999),
                deleted_at: Some(ts(999)),
            }],
            categories: vec![CategoryDto {
                id: category_a,
                name: "Hacked Cat".to_owned(),
                kind: "expense".to_owned(),
                icon: None,
                color_hex: None,
                sort_order: 0,
                updated_at: ts(999),
                deleted_at: None,
            }],
            ..Default::default()
        },
    )
    .await
    .expect("should silently skip cross-user conflicts");
    assert_eq!(hijack_group.applied_count, 0);

    // Referencing User A's group_id from User B's pocket must fail.
    let err = sync::push(
        &pool,
        user_b,
        SyncPushRequest {
            pockets: vec![PocketDto {
                id: Uuid::now_v7(),
                group_id: group_a,
                name: "Rogue Pocket".to_owned(),
                currency_code: "IDR".to_owned(),
                pocket_type: "standard".to_owned(),
                initial_balance_minor: 0,
                updated_at: ts(100),
                deleted_at: None,
            }],
            ..Default::default()
        },
    )
    .await
    .expect_err("foreign group ref must fail");
    assert!(matches!(err, AppError::BadRequest(_)));

    // Referencing User A's pocket_id from User B's transaction must fail.
    let err = sync::push(
        &pool,
        user_b,
        SyncPushRequest {
            transactions: vec![TransactionDto {
                id: Uuid::now_v7(),
                pocket_id: pocket_a,
                tx_type: "income".to_owned(),
                amount_minor: 100,
                category_id: None,
                transfer_group_id: None,
                note: None,
                occurred_at: ts(100),
                updated_at: ts(100),
                deleted_at: None,
            }],
            ..Default::default()
        },
    )
    .await
    .expect_err("foreign pocket ref must fail");
    assert!(matches!(err, AppError::BadRequest(_)));

    // User B with own pocket referencing User A's category_id must fail.
    let group_b = Uuid::now_v7();
    let pocket_b = Uuid::now_v7();
    let err = sync::push(
        &pool,
        user_b,
        SyncPushRequest {
            pocket_groups: vec![PocketGroupDto {
                id: group_b,
                name: "User B Group".to_owned(),
                sort_order: 0,
                updated_at: ts(50),
                deleted_at: None,
            }],
            pockets: vec![PocketDto {
                id: pocket_b,
                group_id: group_b,
                name: "User B Pocket".to_owned(),
                currency_code: "IDR".to_owned(),
                pocket_type: "standard".to_owned(),
                initial_balance_minor: 0,
                updated_at: ts(50),
                deleted_at: None,
            }],
            transactions: vec![TransactionDto {
                id: Uuid::now_v7(),
                pocket_id: pocket_b,
                tx_type: "expense".to_owned(),
                amount_minor: -500,
                category_id: Some(category_a),
                transfer_group_id: None,
                note: None,
                occurred_at: ts(50),
                updated_at: ts(50),
                deleted_at: None,
            }],
            ..Default::default()
        },
    )
    .await
    .expect_err("foreign category ref must fail");
    assert!(matches!(err, AppError::BadRequest(_)));

    // Confirm User A's rows are completely intact and User B sees nothing (rollback held too).
    let pulled_a = sync::pull(&pool, user_a, None).await.expect("pull a");
    assert_eq!(pulled_a.pocket_groups[0].name, "User A Group");
    assert_eq!(pulled_a.pocket_groups[0].deleted_at, None);
    assert_eq!(pulled_a.categories[0].name, "User A Cat");
    assert_eq!(pulled_a.transactions[0].note.as_deref(), Some("private"));

    let pulled_b = sync::pull(&pool, user_b, None).await.expect("pull b");
    assert!(pulled_b.pocket_groups.is_empty());
    assert!(pulled_b.pockets.is_empty());
    assert!(pulled_b.categories.is_empty());
    assert!(pulled_b.transactions.is_empty());

    cleanup_user(&pool, user_a).await;
    cleanup_user(&pool, user_b).await;
}

#[tokio::test]
async fn transfer_validation_and_atomic_rollback() {
    let pool = setup_pool().await;
    let user_id = create_test_user(&pool, ts(0)).await;
    let group_id = Uuid::now_v7();
    let pocket_src = Uuid::now_v7();
    let pocket_dst = Uuid::now_v7();
    let category_id = Uuid::now_v7();
    let transfer_group_id = Uuid::now_v7();

    sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            pocket_groups: vec![PocketGroupDto {
                id: group_id,
                name: "Accounts".to_owned(),
                sort_order: 0,
                updated_at: ts(5),
                deleted_at: None,
            }],
            pockets: vec![
                PocketDto {
                    id: pocket_src,
                    group_id,
                    name: "BCA".to_owned(),
                    currency_code: "IDR".to_owned(),
                    pocket_type: "standard".to_owned(),
                    initial_balance_minor: 1_000_000,
                    updated_at: ts(5),
                    deleted_at: None,
                },
                PocketDto {
                    id: pocket_dst,
                    group_id,
                    name: "GoPay".to_owned(),
                    currency_code: "IDR".to_owned(),
                    pocket_type: "standard".to_owned(),
                    initial_balance_minor: 0,
                    updated_at: ts(5),
                    deleted_at: None,
                },
            ],
            categories: vec![CategoryDto {
                id: category_id,
                name: "Misc".to_owned(),
                kind: "expense".to_owned(),
                icon: None,
                color_hex: None,
                sort_order: 0,
                updated_at: ts(5),
                deleted_at: None,
            }],
            ..Default::default()
        },
    )
    .await
    .expect("setup push");

    // Valid transfer pair succeeds.
    let valid_res = sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            transactions: vec![
                TransactionDto {
                    id: Uuid::now_v7(),
                    pocket_id: pocket_src,
                    tx_type: "transfer_out".to_owned(),
                    amount_minor: -250_000,
                    category_id: None,
                    transfer_group_id: Some(transfer_group_id),
                    note: Some("Top up".to_owned()),
                    occurred_at: ts(10),
                    updated_at: ts(10),
                    deleted_at: None,
                },
                TransactionDto {
                    id: Uuid::now_v7(),
                    pocket_id: pocket_dst,
                    tx_type: "transfer_in".to_owned(),
                    amount_minor: 250_000,
                    category_id: None,
                    transfer_group_id: Some(transfer_group_id),
                    note: Some("Top up".to_owned()),
                    occurred_at: ts(10),
                    updated_at: ts(10),
                    deleted_at: None,
                },
            ],
            ..Default::default()
        },
    )
    .await
    .expect("valid transfer");
    assert_eq!(valid_res.applied_count, 2);

    let invalid_cases = vec![
        TransactionDto {
            id: Uuid::now_v7(),
            pocket_id: pocket_src,
            tx_type: "transfer_out".to_owned(),
            amount_minor: -100,
            category_id: None,
            transfer_group_id: None,
            note: None,
            occurred_at: ts(15),
            updated_at: ts(15),
            deleted_at: None,
        },
        TransactionDto {
            id: Uuid::now_v7(),
            pocket_id: pocket_src,
            tx_type: "transfer_out".to_owned(),
            amount_minor: -100,
            category_id: Some(category_id),
            transfer_group_id: Some(Uuid::now_v7()),
            note: None,
            occurred_at: ts(15),
            updated_at: ts(15),
            deleted_at: None,
        },
        TransactionDto {
            id: Uuid::now_v7(),
            pocket_id: pocket_src,
            tx_type: "transfer_out".to_owned(),
            amount_minor: 100,
            category_id: None,
            transfer_group_id: Some(Uuid::now_v7()),
            note: None,
            occurred_at: ts(15),
            updated_at: ts(15),
            deleted_at: None,
        },
        TransactionDto {
            id: Uuid::now_v7(),
            pocket_id: pocket_dst,
            tx_type: "transfer_in".to_owned(),
            amount_minor: -100,
            category_id: None,
            transfer_group_id: Some(Uuid::now_v7()),
            note: None,
            occurred_at: ts(15),
            updated_at: ts(15),
            deleted_at: None,
        },
        TransactionDto {
            id: Uuid::now_v7(),
            pocket_id: pocket_dst,
            tx_type: "income".to_owned(),
            amount_minor: 100,
            category_id: None,
            transfer_group_id: Some(Uuid::now_v7()),
            note: None,
            occurred_at: ts(15),
            updated_at: ts(15),
            deleted_at: None,
        },
    ];

    for bad_tx in invalid_cases {
        let sentinel_group = Uuid::now_v7();
        let err = sync::push(
            &pool,
            user_id,
            SyncPushRequest {
                pocket_groups: vec![PocketGroupDto {
                    id: sentinel_group,
                    name: "Should Rollback".to_owned(),
                    sort_order: 99,
                    updated_at: ts(20),
                    deleted_at: None,
                }],
                transactions: vec![bad_tx],
                ..Default::default()
            },
        )
        .await
        .expect_err("invalid transfer must fail");
        assert!(matches!(err, AppError::BadRequest(_)));
    }

    let pulled = sync::pull(&pool, user_id, None).await.expect("pull");
    assert_eq!(pulled.pocket_groups.len(), 1);
    assert_eq!(pulled.transactions.len(), 2);

    cleanup_user(&pool, user_id).await;
}

#[tokio::test]
async fn pluang_read_only_guard_enforced_when_enabled() {
    let pool = setup_pool().await;
    let user_id = create_test_user(&pool, ts(0)).await;
    let group_id = Uuid::now_v7();
    let pluang_pocket_id = Uuid::now_v7();
    let manual_pocket_id = Uuid::now_v7();

    // While disabled, full CRUD on investment_pluang pockets is allowed.
    sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            pocket_groups: vec![PocketGroupDto {
                id: group_id,
                name: "Investments".to_owned(),
                sort_order: 0,
                updated_at: ts(5),
                deleted_at: None,
            }],
            pockets: vec![
                PocketDto {
                    id: pluang_pocket_id,
                    group_id,
                    name: "Pluang US Stocks".to_owned(),
                    currency_code: "IDR".to_owned(),
                    pocket_type: "investment_pluang".to_owned(),
                    initial_balance_minor: 5_000_000,
                    updated_at: ts(5),
                    deleted_at: None,
                },
                PocketDto {
                    id: manual_pocket_id,
                    group_id,
                    name: "Gold".to_owned(),
                    currency_code: "IDR".to_owned(),
                    pocket_type: "investment_manual".to_owned(),
                    initial_balance_minor: 2_000_000,
                    updated_at: ts(5),
                    deleted_at: None,
                },
            ],
            ..Default::default()
        },
    )
    .await
    .expect("setup while pluang disabled");

    // Enable Pluang sync on the user record.
    sqlx::query("UPDATE users SET pluang_enabled = TRUE WHERE id = $1")
        .bind(user_id)
        .execute(&pool)
        .await
        .expect("enable pluang");

    // New investment_pluang pocket blocked (even if push payload tries pluang_enabled: false).
    let err = sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            user_settings: Some(UserSettingsDto {
                display_name: "Test User".to_owned(),
                base_currency: "IDR".to_owned(),
                cycle_start_day: 1,
                pluang_enabled: false,
                updated_at: ts(10),
            }),
            pockets: vec![PocketDto {
                id: Uuid::now_v7(),
                group_id,
                name: "Pluang Crypto".to_owned(),
                currency_code: "IDR".to_owned(),
                pocket_type: "investment_pluang".to_owned(),
                initial_balance_minor: 1_000,
                updated_at: ts(10),
                deleted_at: None,
            }],
            ..Default::default()
        },
    )
    .await
    .expect_err("new pluang pocket must be forbidden");
    assert!(matches!(err, AppError::Forbidden(_)));

    // Mutating/downgrading existing investment_pluang pocket blocked.
    let err = sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            pockets: vec![PocketDto {
                id: pluang_pocket_id,
                group_id,
                name: "Tampered".to_owned(),
                currency_code: "IDR".to_owned(),
                pocket_type: "standard".to_owned(),
                initial_balance_minor: 0,
                updated_at: ts(20),
                deleted_at: Some(ts(20)),
            }],
            ..Default::default()
        },
    )
    .await
    .expect_err("existing pluang pocket mutation must be forbidden");
    assert!(matches!(err, AppError::Forbidden(_)));

    // Transaction targeting investment_pluang pocket blocked.
    let err = sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            transactions: vec![TransactionDto {
                id: Uuid::now_v7(),
                pocket_id: pluang_pocket_id,
                tx_type: "income".to_owned(),
                amount_minor: 500_000,
                category_id: None,
                transfer_group_id: None,
                note: None,
                occurred_at: ts(20),
                updated_at: ts(20),
                deleted_at: None,
            }],
            ..Default::default()
        },
    )
    .await
    .expect_err("tx on pluang pocket must be forbidden");
    assert!(matches!(err, AppError::Forbidden(_)));

    // Manual investment pocket and valuations remain allowed.
    let ok_res = sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            pockets: vec![PocketDto {
                id: manual_pocket_id,
                group_id,
                name: "Gold Updated".to_owned(),
                currency_code: "IDR".to_owned(),
                pocket_type: "investment_manual".to_owned(),
                initial_balance_minor: 2_500_000,
                updated_at: ts(25),
                deleted_at: None,
            }],
            pocket_valuations: vec![PocketValuationDto {
                id: Uuid::now_v7(),
                pocket_id: pluang_pocket_id,
                recorded_date: NaiveDate::from_ymd_opt(2026, 1, 15).expect("valid date"),
                market_value_minor: 5_400_000,
                usd_value_cents: Some(33_300),
                fx_rate_idr: Some(16_216),
                updated_at: ts(25),
            }],
            ..Default::default()
        },
    )
    .await
    .expect("manual pocket and valuation allowed");
    assert_eq!(ok_res.applied_count, 2);

    cleanup_user(&pool, user_id).await;
}

#[tokio::test]
async fn pull_delta_cursor_and_cycle_validation() {
    let pool = setup_pool().await;
    let user_id = create_test_user(&pool, ts(0)).await;
    let g1 = Uuid::now_v7();
    let g2 = Uuid::now_v7();

    sync::push(
        &pool,
        user_id,
        SyncPushRequest {
            pocket_groups: vec![
                PocketGroupDto {
                    id: g1,
                    name: "Old Group".to_owned(),
                    sort_order: 0,
                    updated_at: ts(10),
                    deleted_at: None,
                },
                PocketGroupDto {
                    id: g2,
                    name: "New Group".to_owned(),
                    sort_order: 1,
                    updated_at: ts(20),
                    deleted_at: None,
                },
            ],
            ..Default::default()
        },
    )
    .await
    .expect("push groups");

    let after_10 = sync::pull(&pool, user_id, Some(ts(10)))
        .await
        .expect("pull after 10");
    assert!(after_10.user_settings.is_none());
    assert_eq!(after_10.pocket_groups.len(), 1);
    assert_eq!(after_10.pocket_groups[0].id, g2);

    let after_20 = sync::pull(&pool, user_id, Some(ts(20)))
        .await
        .expect("pull after 20");
    assert!(after_20.pocket_groups.is_empty());

    for invalid_day in [0i16, 29i16] {
        let err = sync::push(
            &pool,
            user_id,
            SyncPushRequest {
                user_settings: Some(UserSettingsDto {
                    display_name: "Test".to_owned(),
                    base_currency: "IDR".to_owned(),
                    cycle_start_day: invalid_day,
                    pluang_enabled: false,
                    updated_at: ts(30),
                }),
                ..Default::default()
            },
        )
        .await
        .expect_err("invalid cycle_start_day must fail");
        assert!(matches!(err, AppError::BadRequest(_)));
    }

    cleanup_user(&pool, user_id).await;
}

#[tokio::test]
async fn sync_http_routes_require_auth_and_roundtrip() {
    let database_url = std::env::var("DATABASE_URL").expect("DATABASE_URL must be set");
    let pool = setup_pool().await;
    let user_id = create_test_user(&pool, ts(0)).await;
    let config = test_config(database_url);
    let jwt_secret = config.jwt_secret.clone();
    let state = AppState::new(pool.clone(), config).expect("app state");
    let app = build_router(state);

    // Unauthenticated requests return 401.
    let unauth_pull = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/v1/sync/pull")
                .body(Body::empty())
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(unauth_pull.status(), StatusCode::UNAUTHORIZED);

    let unauth_push = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/sync/push")
                .header(header::CONTENT_TYPE, "application/json")
                .body(Body::from("{}"))
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(unauth_push.status(), StatusCode::UNAUTHORIZED);

    let token = issue_token(&jwt_secret, user_id, "route@kasa.test").expect("jwt");
    let group_id = Uuid::now_v7();
    let payload = SyncPushRequest {
        pocket_groups: vec![PocketGroupDto {
            id: group_id,
            name: "HTTP Group".to_owned(),
            sort_order: 0,
            updated_at: ts(42),
            deleted_at: None,
        }],
        ..Default::default()
    };

    let push_res = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/sync/push")
                .header(header::AUTHORIZATION, format!("Bearer {token}"))
                .header(header::CONTENT_TYPE, "application/json")
                .body(Body::from(
                    serde_json::to_vec(&payload).expect("serialize push"),
                ))
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(push_res.status(), StatusCode::OK);
    let push_bytes = push_res
        .into_body()
        .collect()
        .await
        .expect("body")
        .to_bytes();
    let push_body: SyncPushResponse =
        serde_json::from_slice(&push_bytes).expect("deserialize push");
    assert_eq!(push_body.applied_count, 1);

    let since_param = ts(41).to_rfc3339();
    let pull_res = app
        .oneshot(
            Request::builder()
                .uri(format!(
                    "/api/v1/sync/pull?since={}",
                    since_param.replace('+', "%2B")
                ))
                .header(header::AUTHORIZATION, format!("Bearer {token}"))
                .body(Body::empty())
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(pull_res.status(), StatusCode::OK);
    let pull_bytes = pull_res
        .into_body()
        .collect()
        .await
        .expect("body")
        .to_bytes();
    let pull_body: SyncPullResponse =
        serde_json::from_slice(&pull_bytes).expect("deserialize pull");
    assert_eq!(pull_body.pocket_groups.len(), 1);
    assert_eq!(pull_body.pocket_groups[0].id, group_id);

    cleanup_user(&pool, user_id).await;
}
