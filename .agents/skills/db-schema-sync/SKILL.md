---
name: db-schema-sync
description: >-
  Enforces 100% schema parity between PostgreSQL migrations (backend/migrations/)
  and Drift SQLite tables (app/lib/data/). Use whenever creating or altering any
  database table, column, or sync DTO.
---

# Database Schema Parity Checklist

Whenever any synced table (`users`, `pocket_groups`, `pockets`, `categories`, `transactions`, `pocket_valuations`) is created or modified:

1. **Column Parity Check:**
   - Primary key is UUIDv7 (`UUID` in Postgres, `TEXT` in SQLite).
   - Monetary columns are `BIGINT` (`i64` in Rust, `int` in Dart). **NEVER** `FLOAT`/`DOUBLE`/`REAL`.
   - Every synced table has `updated_at` (UTC) and (except `users` and `pocket_valuations`) `deleted_at` (nullable UTC).
   - Every local SQLite synced table adds `is_dirty` (`BOOLEAN DEFAULT false`).
2. **Update All 4 Places Together:**
   - `backend/migrations/<seq>_*.sql`
   - `backend/src/models/sync.rs` + `backend/src/services/sync.rs`
   - `app/lib/data/tables/*.dart` + Drift migration + `dart run build_runner build --delete-conflicting-outputs`
   - `app/lib/data/sync/sync_service.dart` (push/pull serialization)
3. **Verify Both Sides in Docker:**
   - `docker compose run --rm rust cargo test`
   - `docker compose run --rm flutter flutter test`
