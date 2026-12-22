# Kasa — Root Agent Rules

> These rules apply across the entire repository (`backend/`, `app/`, `docker/`, `docs/`).
> Read `docs/initial-setup.md` for product specs and `docs/AGENTIC_BUILD_WORKFLOW.md` for the phased build protocol.

## 1. Non-Negotiable Product Constraints
- **Single-User Per Account:** Strictly isolated personal workspace. NEVER add shared pockets, teams, family sharing, invites, or social features.
- **Local-First / Zero Network Loading:** Every screen, filter, and chart reads exclusively from on-device Drift SQLite. Every write commits locally first (`is_dirty = true`) and syncs silently in the background. NEVER show full-screen loading spinners or blocking sync modals.
- **Integer Minor-Unit Money Math:** Store ALL monetary values as `BIGINT` (SQL), `i64` (Rust), and `int` (Dart). For `IDR`, store whole Rupiah (`0` decimals, e.g. `15000` = `Rp15.000`). For USD/cents (e.g. `usd_value_cents`), store integer cents (`2` decimals). **NEVER** use `FLOAT`, `DOUBLE`, `REAL`, `f32`, `f64`, or `double` for money or balances.
- **Zero Default Categories + Quick Onboarding:** Start every new user with **zero** pre-seeded categories so users customize categories to their needs. Provide a concise step-by-step getting-started guide in the initial empty state (create pocket group/pocket -> add categories -> log first transaction).
- **Client-Generated UUIDv7:** All entity primary keys are generated offline on-device as UUIDv7.
- **Soft Deletes Only:** Never hard-delete synced rows; set `deleted_at = NOW()` and `updated_at = NOW()` so deletions propagate across devices.
- **Ultra-Minimal 4-Field Entry:** Quick entry contains strictly `Amount`, `Pocket` (or `From -> To` for Transfer), `Category` (hidden on Transfer), and optional `Note` (+ compact 1-tap `Date/Time` defaulting to Now). NEVER add split transactions, subcategories/tags, receipt photos, recurring schedules, or currency pickers to quick-add.
- **Transfers Excluded from Analytics:** Pocket-to-pocket transfers are two linked rows sharing `transfer_group_id` (`transfer_out` + `transfer_in`) and are strictly excluded from Income/Expense KPIs and charts.
- **Core Analytics Only:** KPI Strip, Income vs. Expense Trend, Category Donut + ranked bars. NEVER add budget envelopes, AI forecasting, or debt amortization.
- **Pluang Sync Toggleable:** Disabled by default (full manual CRUD). When enabled, Pluang-synced pockets are read-only; non-Pluang investment pockets remain editable. On `401 invalid_token` / `invalid_grant`, set `status = 'expired'`, keep cached offline balance visible with amber badge + "Reconnect Pluang" CTA.

## 2. Docker-First Execution
- All builds, tests, migrations, and dev servers run through **Docker Compose** (`docker compose ...` or `make ...`). Do not assume `cargo`, `rustc`, `flutter`, or `psql` exist on the host machine.
- Use `docker compose run --rm rust ...` for Rust commands and `docker compose run --rm flutter ...` for Flutter commands.

## 3. Anti-Hallucination & Zero-Slop Protocol
- **Verify Before Claiming:** Never claim a build, test, or UI flow passes without running the actual verification command and inspecting its output.
- **No Placeholders or Stubs:** Never leave `TODO`, `unimplemented!()`, `throw UnimplementedError()`, fake mock data in production screens, or silent empty `catch {}` blocks.
- **Read Real Files & Specs First:** Before editing a module, read its existing implementation and the matching section of `docs/initial-setup.md` / `docs/FIGMA_MAP.md`.
- **Small Verified Slices:** Implement one sub-step at a time, run its gate command, and fix all warnings/errors before moving to the next sub-step.
- **Figma MCP Mandatory for UI:** Never guess colors, spacing, radii, or layout. Inspect the corresponding `node-id` from `docs/FIGMA_MAP.md` via Figma MCP before writing Flutter theme or screen code.
- **Independent Review Gate:** Every completed phase must pass an independent code-review subagent (reading `git diff` against these rules) before advancing.
