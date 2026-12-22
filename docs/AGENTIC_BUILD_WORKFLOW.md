# Kasa — Step-by-Step Agentic Build Workflow

> **Audience:** Antigravity Agents, Sub-Agents, and the Human Developer.
> **Goal:** Execute the full **Kasa** system end-to-end inside **Docker containers** with minimal hallucination, zero slop, automated self-feedback, and real browser user testing.

---

## 0. How the Agentic System Prevents Hallucination & Slop

1. **Always-On Guardrails (`AGENTS.md`, `backend/AGENTS.md`, `app/AGENTS.md`, `.agents/rules/architecture.md`)**
   - Automatically injected by directory scope so every agent knows the hard constraints (`BIGINT`/`i64`/`int` money math, local-first reads, UUIDv7, soft deletes, 4-field entry, Figma-first UI).
2. **Lifecycle Hooks (`.agents/hooks.json`)**
   - `PreToolUse` (`check_money_types.py`): Immediately blocks any SQL migration defining a monetary column as `FLOAT`/`DOUBLE`/`REAL`/`NUMERIC`/`DECIMAL`.
   - `Stop` (`verify_phase_gate.py`): Before the agent is allowed to finish a turn, runs Dockerized `cargo check` (if `backend/` changed) and `flutter analyze` (if `app/` changed). On failure, returns `{"decision": "continue"}` with the compiler output so the agent self-corrects automatically.
3. **On-Demand Skills (`.agents/skills/`)**
   - `kasa-build-orchestrator`: Standardizes the Slice -> Gate -> Independent Review -> E2E QA loop.
   - `db-schema-sync`: Enforces 100% parity between Postgres migrations and Drift SQLite tables.
   - `figma-to-flutter`: Forces Figma MCP inspection before writing any Flutter theme/widget/screen.
   - `kasa-e2e-qa`: Boots the full Docker stack and runs real Chrome user testing + Figma screenshot comparison.
4. **Fresh-Context Subagent Review**
   - Every phase ends with an independent `research` subagent (`Role: "Code & Spec Reviewer"`) auditing `git diff` against `docs/initial-setup.md` and `AGENTS.md`.

---

## Phase 1 — Dockerized Rust Backend (`backend/`)

**Prerequisite:** Docker images built (`make build-images`) and Postgres healthy (`make db-up`).

### Sub-Steps (Execute & Verify One Slice at a Time)
1. **1.1 Scaffold & Migrations:**
   - Initialize `backend/Cargo.toml`, `config.rs`, `error.rs`, `db/mod.rs`, `main.rs`, and `migrations/0001_initial_schema.sql` (`users`, `pocket_groups`, `pockets`, `categories`, `transactions`, `pluang_connections`, `pocket_valuations`). Do **not** seed default categories (users start with zero categories). Store `IDR` amounts in whole Rupiah (`15000` = `Rp15.000`).
   - Verify: `make rust-check` + migration runs cleanly against `postgres`.
2. **1.2 Auth & Tenant Isolation:**
   - Implement `auth/google.rs` (Google JWKS fetch/cache + `aud` check), `auth/jwt.rs` (30-day JWT), `auth/middleware.rs` (`AuthUser` extractor), and `POST /api/v1/auth/google` (plus optional dev-only bypass disabled in production).
   - Write integration tests verifying valid/invalid tokens and cross-user isolation.
   - Verify: `make rust-test`.
3. **1.3 Offline-First Sync Engine:**
   - Implement `POST /api/v1/sync/push` (atomic Postgres transaction, LWW `WHERE EXCLUDED.updated_at >= table.updated_at`, returns `synced_at`) and `GET /api/v1/sync/pull?since=<ts>`.
   - Write integration tests for LWW conflict resolution, soft-delete propagation, and atomic double-entry transfers.
   - Verify: `make rust-test`.
4. **1.4 Pluang Investment Auto-Sync Module:**
   - First verify `https://mcp.pluang.com/mcp` RFC 9728 / RFC 8414 metadata.
   - Implement `services/crypto.rs` (AES-256-GCM token encryption), `services/pluang.rs` (OAuth 2.1 + PKCE, valuation sync, `401 invalid_token`/`invalid_grant` -> `status = 'expired'` preserving cached valuations), and routes (`/status`, `/toggle`, `/connect`, `/callback`, `/sync`).
   - Write unit/integration tests for encryption round-trip and `401 -> expired` recovery.
   - Verify: `make rust-check && make rust-test`.
5. **1.5 Phase 1 Independent Review Gate:**
   - Launch `research` subagent (`Role: "Backend Code & Spec Reviewer"`) to audit `git diff` against `backend/AGENTS.md` and `docs/initial-setup.md`. Fix all High/Medium findings and re-run `make rust-check && make rust-test`.

---

## Phase 2 — Flutter Local-First Data Engine (`app/lib/data/`)

**Prerequisite:** Phase 1 signed off.

### Sub-Steps
1. **2.1 Flutter Scaffold & Drift SQLite (Native + `sqlite3.wasm` Web):**
   - Initialize `app/` with `drift`, `sqlite3`, `fl_chart`, `excel`, `csv`, `uuid`, `http`, `local_auth`, `flutter_secure_storage`, and web `sqlite3.wasm` + `drift_worker.js`.
   - Mirror all synced tables from `0001_initial_schema.sql` using the `db-schema-sync` skill (with local `is_dirty` column).
   - Run `make flutter-codegen && make flutter-analyze`.
2. **2.2 Core Domain Repositories & Money/Cycle Utilities:**
   - UUIDv7 offline generator, integer minor-unit formatter (with `tabularFigures` support), custom monthly cycle calculator (day `1..28`, safe Feb 28/29 clamping), and atomic double-entry transfer repository (`transfer_out` + `transfer_in` sharing `transfer_group_id`).
   - Enforce read-only guard on `investment_pluang` pockets when `pluang_enabled == true`.
   - Write unit tests for UUIDv7 ordering, cycle clamping (Jan/Feb leap & non-leap), atomic transfers, and analytics queries excluding transfers.
3. **2.3 Silent Background Sync Engine & Offline Export:**
   - Implement dirty-queue `SyncService` (`push` dirty rows -> clear `is_dirty` -> `pull?since=last_synced_at` -> upsert into Drift) with non-blocking `SyncStatus` stream (`synced` | `syncing` | `offline` | `error`).
   - Implement offline CSV and Excel (`.xlsx`) exporters reading directly from Drift.
   - Write unit tests mocking HTTP push/pull + verifying CSV/XLSX output bytes.
4. **2.4 Phase 2 Independent Review Gate:**
   - Run `make flutter-analyze && make flutter-test` and independent `research` subagent review against `app/AGENTS.md`.

---

## Phase 3 — Flutter Design System via Figma MCP (`app/lib/theme/` & `app/lib/widgets/`)

**Prerequisite:** `00_Design_System_&_Components` URL populated in `docs/FIGMA_MAP.md`.

### Sub-Steps
1. Load `figma-to-flutter` and `figma-design-to-code` skills.
2. Inspect `00_Design_System_&_Components` via Figma MCP (`get_design_context`, `get_variable_defs`, `get_screenshot`).
3. Generate Light & Dark `ThemeData` + custom `ThemeExtension` tokens (`Inter` / `Plus Jakarta Sans`, 8px grid, 1px hairline borders, `FontFeature.tabularFigures()`).
4. Build reusable primitives (`PrivacyMaskedText`, `PocketCard`, `TransactionRow`, `SyncStatusPill`, `PluangStatusBanner`) + widget tests verifying Privacy Mode masks every number as `••••••••`.
5. Run `make flutter-analyze && make flutter-test` + independent reviewer check.

---

## Phase 4 — Adaptive UI Screens Wired to Drift Streams (`app/lib/features/`)

**Prerequisite:** `01_Phone`, `02_Tablet`, and `03_Desktop_Web` URLs populated in `docs/FIGMA_MAP.md`.

### Sub-Steps (Inspect All 3 Viewports via Figma MCP Before Each Screen)
1. **Adaptive Shell:** `BottomNavBar` (Phone) -> `NavigationRail` (Tablet) -> `SidebarNav` (Desktop Web) + global header Privacy Mode eye toggle & `SyncStatusPill`.
2. **Auth & Mobile App Lock:** Google Sign-In + native PIN/Biometric lock (`local_auth`, graceful Web fallback).
3. **Pockets, Pocket Detail & First-Run Onboarding:** Grouped pockets (`Cash & E-Wallet`, `Bank Accounts`, `Investments`), Pluang status banner inside Investments group, instant live balances from Drift `Stream`s, plus a concise step-by-step quick-start checklist when the user has zero pockets/categories (1. Create a Pocket Group & Pocket -> 2. Add your own Categories -> 3. Log your first transaction).
4. **4-Field Quick Entry & Transfer Sheet/Modal:** Strictly `Amount`, `Pocket` (or `From -> To`), `Category` (hidden on Transfer), optional `Note`, compact 1-tap `Date/Time` pill (defaults to Now).
5. **Transactions Ledger & Export:** Custom cycle / All-Time / Last 30 Days / Custom Range switcher, instant local search, pocket & type filters, distinct `↔` transfer rows, CSV & XLSX export.
6. **Core Analytics:** KPI strip (Income, Expense, Net Cashflow — excluding transfers), Income vs. Expense Cashflow Trend (`fl_chart`), Category Donut + ranked horizontal progress bars.
7. **Settings & Pluang Module:** Base currency, cycle start day (`1..28`), Privacy Mode default on Web, App Lock toggle, Pluang Sync Enable/Disable toggle + Reconnect CTA on expired session.
8. **Gate:** `make flutter-analyze && make flutter-test` + independent reviewer audit.

---

## Phase 5 — Full-Stack Dockerized E2E User Testing & Visual Self-Feedback

**Prerequisite:** Phases 1–4 complete.

1. Activate the `kasa-e2e-qa` skill.
2. Boot the full stack: `make stack-up` (`postgres` + `backend` + `web`).
3. Run the `browser` subagent (`Role: "Live E2E User Tester"`) across `390×844`, `1024×768`, and `1440×900` to execute every user journey (including offline logging -> reconnect auto-push) and capture screenshots.
4. Visually compare browser screenshots against Figma MCP `get_screenshot` outputs.
5. Fix every functional or visual discrepancy, re-run all automated gates (`make rust-check && make rust-test && make flutter-analyze && make flutter-test`), and re-verify in the browser until 100% clean.
