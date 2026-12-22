# Kasa — Architecture & Engineering Guardrails

This file codifies the architectural invariants required across both `backend/` (Rust) and `app/` (Flutter).

## Data & Sync Invariants
1. **Schema Parity:** Every synced table (`users`, `pocket_groups`, `pockets`, `categories`, `transactions`, `pocket_valuations`) must stay structurally mirrored between PostgreSQL (`backend/migrations/`) and Drift SQLite (`app/lib/data/`). Use the `db-schema-sync` skill whenever modifying any table. New users start with **zero** seeded categories (100% user-defined).
2. **IDR Currency Precision:** For `IDR`, `amount_minor` / `initial_balance_minor` / `market_value_minor` store whole Rupiah (`15000` = `Rp15.000`, 0 decimal places). USD equivalents (`usd_value_cents`) store integer cents (2 decimal places).
2. **Last-Write-Wins (LWW):** Sync conflict resolution compares `updated_at` (UTC timestamps). Server `/api/v1/sync/push` upserts atomically inside a single PostgreSQL transaction and returns server `synced_at`.
3. **Strict Tenant Isolation:** Every backend query MUST filter by `user_id` extracted from the verified JWT (`AuthUser`), never from untrusted request body fields.
4. **Atomic Transfers:** Creating a transfer writes both `transfer_out` (`amount_minor < 0`) and `transfer_in` (`amount_minor > 0`) with the same `transfer_group_id` inside a single SQLite/Postgres transaction. Editing or deleting one leg updates/soft-deletes both legs atomically.
5. **Custom Cycle Clamping:** Monthly cycles start on `cycle_start_day` (`1..28`) and safely clamp to the last day of shorter months (e.g., Feb 28/29) without throwing date exceptions.

## Security Invariants
- Never log JWT secrets, Google `id_token`, or Pluang OAuth access/refresh tokens.
- Encrypt Pluang OAuth tokens at rest in `pluang_connections` using AES-256-GCM.
- `DEV_AUTH_BYPASS` (if implemented for local testing) MUST default to `false` and refuse to run when `APP_ENV=production`.

## UI & Design Invariants
- All monetary values and dates MUST use `FontFeature.tabularFigures()`.
- All monetary displays MUST respect global Privacy Mode (`••••••••` when enabled).
- Responsive navigation adapts strictly by breakpoint: Phone (`BottomNavBar`) -> Tablet (`NavigationRail`) -> Desktop Web (`SidebarNav`).
- Always verify against Figma MCP (`docs/FIGMA_MAP.md`) before building or modifying UI components.
