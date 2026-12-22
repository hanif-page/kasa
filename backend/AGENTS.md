# Kasa Backend Rules (`backend/`)

- **Stack:** Rust (`axum` + `sqlx` + `tokio` + `postgres`).
- **Docker Execution:** Run all cargo commands via `docker compose run --rm rust <cmd>` (with `postgres` service running for integration tests).
- **Money Types:** Always `i64` mapped to Postgres `BIGINT`. Never `f32`/`f64`/`REAL`/`DOUBLE PRECISION`.
- **Error Handling:** Use typed `AppError` returning consistent JSON error bodies (`{ "error": { "code": "...", "message": "..." } }`). Never `.unwrap()` or `.expect()` in request handlers.
- **Auth & Isolation:** Every `/api/v1/sync/*` and `/api/v1/pluang/*` endpoint (except OAuth callback verified via signed PKCE state) MUST require the `AuthUser` JWT extractor and scope all SQL queries by `user_id = $1`.
- **Transactions:** `POST /api/v1/sync/push` MUST execute all upserts inside a single `sqlx::Transaction` with LWW (`WHERE EXCLUDED.updated_at >= table.updated_at`).
- **Pluang OAuth:** Verify RFC 9728 / RFC 8414 metadata on `https://mcp.pluang.com/mcp` before finalizing OAuth registration. On `401 invalid_token` / `invalid_grant`, set `pluang_connections.status = 'expired'` without wiping cached `pocket_valuations`.
- **Gate:** Every change must pass `cargo check --all-targets && cargo clippy --all-targets -- -D warnings && cargo test`.
