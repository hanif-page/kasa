# Kasa — Local-First Personal Expense, Income & Investment Tracker

> **Handoff Context for Antigravity Agent**\
> This document consolidates all product decisions, architecture rules, tech stack choices, and UI/UX design specifications for building **Kasa** end-to-end.

---

## 1. Project Vision & Core Constraints

* **Goal:** Build a fast, **local-first**, multi-platform personal finance app (**iOS, Android, Tablet, and Desktop Web**) for tracking expenses, income, grouped pockets, transfers, and investments.
* **Zero Network Loading:** Every screen, filter, and chart **must** read exclusively from an on-device SQLite database. Every write commits locally first and syncs silently in the background when online. Never show full-screen loading spinners or blocking sync modals.
* **\$0/Month Infrastructure:** Designed to run completely free using Rust's minimal memory footprint on free-tier cloud hosting.
* **Account Model:** Multi-user backend (anyone can sign up with Google), strictly **single-user per account** (fully isolated personal workspace). **NO shared pockets, NO team/family collaboration, NO social features.**

---

## 2. Locked Tech Stack & Free Hosting Options

| Layer | Technology | Notes |
| :--- | :--- | :--- |
| **Mobile + Web Frontend** | **Flutter** (iOS, Android, Web/PWA) | Single codebase; adaptive layouts (`BottomNavBar` on Phone, `NavigationRail` on Tablet, `SidebarNav` on Desktop). |
| **Local On-Device DB** | **Drift** (SQLite for Flutter) | Reactive `Stream` queries, background isolates, native SQLite on mobile + `sqlite3.wasm` (OPFS/IndexedDB) on Web. |
| **Charts & Export** | **`fl_chart`** + on-device CSV/XLSX | Fast canvas-rendered charts driven by local SQLite `GROUP BY` queries; offline CSV & Excel (`.xlsx`) export. |
| **Backend API** | **Rust** (`axum` + `sqlx` + `tokio`) | Compile-time SQL checks, strict financial typing, \~10–30 MB idle RAM. |
| **Cloud Database** | **Neon PostgreSQL** *(Recommended)* | Permanent \$0 tier (0.5 GB storage, scales to zero, no inactivity pause). |
| **Authentication** | **Google OAuth 2.0 (OIDC)** -> Custom **JWT** | Rust verifies Google `id_token` via Google JWKS (`https://www.googleapis.com/oauth2/v3/certs`) and issues a 30-day app JWT. |

### Free (\$0/mo) Hosting Options

1. **Easiest Standard Rust (Recommended):** **Shuttle.dev** Community (or **Render** Free) + **Neon Postgres** + **Cloudflare Pages** (for Flutter Web). Cold starts are invisible to users because sync happens in the background.
2. **Zero Cold-Start Edge:** **Cloudflare Workers** (`worker-rs`) + **Cloudflare D1** + **Cloudflare Pages**.
3. **Always-On VPS:** **Oracle Cloud Always Free** (Ampere ARM) running Rust + self-hosted Postgres in Docker.

---

## 3. Finalized v1.0 Feature Specification

### A. Pockets, Groups & Atomic Transfers

* Users create custom **Pocket Groups** (e.g., *Cash & E-Wallet*, *Bank Accounts*, *Investments*) containing individual pockets.
* Direct **Income** and **Expense** logging into any pocket.
* **Pocket-to-Pocket Transfers** are stored as **two linked ledger entries** sharing a `transfer_group_id` (`transfer_out` on source, `transfer_in` on destination).
* Internal transfers are visually distinct (`↔`) and **strictly excluded** from Income and Expense analytics totals.

### B. Ultra-Minimal Transaction Entry (Speed First)

* **Strictly 4 core fields:**
  1. `Amount`
  2. `Pocket` (or `From Pocket -> To Pocket` when in Transfer mode)
  3. `Category` (hidden on Transfer)
  4. `Note` (optional)
* `Date/Time` defaults to **Now** via a compact 1-tap pill.
* **Explicitly Excluded:** Split transactions, subcategories/tags, receipt photo uploads, recurring schedules, currency selector in the quick-add modal.

### C. Transactions Ledger, Custom Cycle & Export

* **Custom Monthly Start Date:** User sets start day (e.g., `25th` -> cycle runs `25 Nov – 24 Dec`). Clamp safely to the last day of shorter months (e.g., Feb 28/29).
* **Timeframe Switching:** Seamless switch between **Active Cycle**, **All-Time**, **Last 30 Days**, and **Custom Date Range**.
* Fast local search (by note/category), pocket filter, type filter, and on-device **Export to CSV / Excel (`.xlsx`)**.

### D. Core Analytics Only

* **KPI Strip:** Total Income, Total Expense, Net Cashflow (excluding transfers).
* **Chart 1:** **Income vs. Expense Cashflow Trend** (grouped bars/line over cycles).
* **Chart 2:** **Category Breakdown** (minimalist Donut Chart + ranked horizontal progress bars).
* **Explicitly Excluded:** Budget envelopes, AI forecasting, complex debt amortization.

### E. Privacy & Security

* **One-Tap Privacy Mode:** Global eye toggle in header/sidebar that masks all monetary values across cards, rows, and charts as `••••••••`. Optional *"Start web sessions with Privacy Mode ON"*.
* **Mobile App Lock:** Native **PIN / Biometric (Face ID / Fingerprint)** lock on iOS and Android.

### F. Pluang Investment Auto-Sync Module (Enable / Disable Toggle)

* Dedicated **Pluang Investment Sync** toggle in Settings (with live status surfaced inside the *Investments* pocket group):
  * **When Disabled (Default):** Full manual **Add / Update / Delete** on all investment pockets and entries. Zero background API calls; no OAuth tokens stored.
  * **When Enabled:** User authenticates via Pluang's official read-only OAuth MCP server (`https://mcp.pluang.com/mcp`, OAuth 2.1 + PKCE).
    * Rust polls daily + supports manual **"Sync Now"** and caches latest IDR valuation + USD equivalent (`USD/IDR` rate) in SQLite.
    * Pluang-synced pockets (US Stocks, ID Stocks, spot Crypto, Cash) become **read-only** to prevent conflicts, while non-Pluang manual investments (e.g., Gold, Mutual Funds / Reksa Dana) remain manually editable.
  * **OAuth Expiry Recovery:** If Pluang returns `401 invalid_token` / `invalid_grant`, Rust sets `pluang_status = 'expired'`. The app continues showing the **last cached offline balance** with an amber badge (*"Session expired"*) and a prominent **"Reconnect Pluang"** button that re-runs OAuth and triggers an immediate fresh sync.
  * **Early Verification Note:** Before coding the Pluang OAuth callback, verify `https://mcp.pluang.com/mcp` RFC 9728 / RFC 8414 metadata to confirm whether Dynamic Client Registration accepts a custom HTTPS redirect URI on the Rust backend.

---

## 4. Database Schema & Sync Architecture

### Non-Negotiable Data Rules

1. **Integer Money Math:** Store all monetary amounts as `BIGINT` (`i64` in Rust, `int` in Dart) in minor currency units. **NEVER use `FLOAT` or `DOUBLE`.**
2. **Client-Generated UUIDv7:** All primary keys are generated offline on-device so mobile and web never collide.
3. **Soft Deletes:** Deleting any record sets `deleted_at = now()` so deletions propagate across devices.
4. **Future-Ready Investment Columns:** Keep `currency_code` (default user base currency, e.g., `IDR`) and `pocket_type` (`standard` | `investment_manual` | `investment_pluang`) on `pockets`.

### Core Tables (PostgreSQL & Drift SQLite Mirror)

* `users`: `id (UUIDv7)`, `google_sub (UNIQUE)`, `email`, `display_name`, `base_currency`, `cycle_start_day (1..28)`, `pluang_enabled (bool)`, `created_at`, `updated_at`
* `pocket_groups`: `id (UUIDv7)`, `user_id`, `name`, `sort_order`, `updated_at`, `deleted_at`
* `pockets`: `id (UUIDv7)`, `user_id`, `group_id`, `name`, `currency_code`, `pocket_type`, `initial_balance_minor (BIGINT)`, `updated_at`, `deleted_at`
* `transactions`: `id (UUIDv7)`, `user_id`, `pocket_id`, `type` (`income` | `expense` | `transfer_in` | `transfer_out`), `amount_minor (BIGINT, signed)`, `category_id`, `transfer_group_id (nullable UUID)`, `note`, `occurred_at`, `updated_at`, `deleted_at`
* `pluang_connections` *(Backend only)*: `user_id (PK)`, `encrypted_access_token`, `encrypted_refresh_token`, `status` (`not_connected` | `connected` | `expired`), `last_synced_at`, `updated_at`
* `pocket_valuations`: `id (UUIDv7)`, `pocket_id`, `recorded_date`, `market_value_minor (BIGINT)`, `usd_value_cents (BIGINT, nullable)`, `fx_rate_idr (BIGINT, nullable)`, `updated_at`
* *(Local SQLite only)*: Every synced table includes `is_dirty (bool)` for the offline push queue.

### Offline-First Sync Endpoints

* `POST /api/v1/auth/google` — Accepts `{ id_token }`, validates against Google JWKS + Web Client ID (`aud`), upserts user, returns `{ access_token, user_id, email }`.
* `POST /api/v1/sync/push` — Receives batched dirty records from client; Rust upserts using Last-Write-Wins (`updated_at`) inside a single Postgres transaction and returns server `synced_at`.
* `GET /api/v1/sync/pull?since=<timestamp>` — Returns all records for `user_id` modified since `since` so other devices (phone, tablet, web) stay in sync.
* `GET /api/v1/pluang/status`, `POST /api/v1/pluang/toggle`, `GET /api/v1/pluang/connect` (OAuth start), `GET /api/v1/pluang/callback`, `POST /api/v1/pluang/sync`.

### Google Cloud Console Setup (3 OAuth Client IDs)

1. **Web Client ID:** Used by Flutter Web **and** passed as `serverClientId` on Android/iOS so Google issues an `id_token` matching the Rust backend's `aud` check.
2. **Android Client ID:** Package name + SHA-1 fingerprints.
3. **iOS Client ID:** Bundle ID.

---

## 5. UI/UX Design System & Figma MCP Links

* **Visual Direction:** **Clean Fintech Minimalist** (crisp Light & Dark modes, hairline 1px borders, 8px spacing grid, `Inter` / `Plus Jakarta Sans`, mandatory **Tabular Numerals (`FontFeature.tabularFigures()`)** on all amounts and dates).
* **Figma MCP Rule:** Before implementing any Flutter theme, widget, or screen, **always inspect the corresponding `node-id` via Figma MCP** to match exact Light/Dark variables, radii, typography, and responsive layouts.

### Figma Section Map *(Paste your 4 Figma Section URLs here)*

* `00_Design_System_&_Components`: `<PASTE_FIGMA_SECTION_00_URL>`
* `01_Phone (390 × 844)`: `<PASTE_FIGMA_SECTION_01_URL>`
* `02_Tablet (1024 × 768)`: `<PASTE_FIGMA_SECTION_02_URL>`
* `03_Desktop_Web (1440 × 900)`: `<PASTE_FIGMA_SECTION_03_URL>`

---

## 6. Monorepo Structure & 5-Phase Execution Plan

```text
kasa-tracker/
├── .agents/
│   ├── mcp_config.json          # Figma MCP config ("serverUrl": "http://127.0.0.1:3845/mcp")
│   └── rules/architecture.md    # Strict coding, local-first & Figma MCP guardrails
├── docs/
│   ├── initial.md               # This context file
│   └── FIGMA_MAP.md             # Figma Section & Frame URLs
├── backend/                     # Rust (Axum + SQLx + Postgres + Pluang MCP client)
└── app/                         # Flutter (iOS + Android + Web + Drift SQLite)
```

### Phased Build Order (Verify Each Phase Before Moving On)

1. **Phase 1 — Rust Backend (`backend/`):** Scaffold Axum + SQLx migrations, Google JWKS auth + JWT middleware, `/sync/push` & `/sync/pull`, and Pluang OAuth/Reconnect endpoints. **Gate:** `cargo check && cargo test`.
2. **Phase 2 — Flutter Local-First Engine (`app/lib/data/`):** Implement Drift SQLite schema (mobile + `sqlite3.wasm` web), UUIDv7 generator, atomic double-entry transfers, custom cycle date clamping, background auto-sync queue, and CSV/XLSX export. **Gate:** `flutter analyze && flutter test`.
3. **Phase 3 — Flutter Design System via Figma MCP (`app/lib/theme/` & `app/lib/widgets/`):** Read `00_Design_System_&_Components` via Figma MCP and generate Light/Dark `ThemeData`, tabular numeral styles, and reusable widgets (`PocketCard`, `TransactionRow`, `SyncStatusPill`, `PrivacyMaskedText`, `PluangStatusBanner`).
4. **Phase 4 — Adaptive UI Wired to Live Drift Streams (`app/lib/features/`):** Build responsive shell (`BottomNavBar` -> `NavigationRail` -> `SidebarNav`) and all feature screens (`Auth & App Lock`, `Pockets & Detail`, `4-Field Quick Entry & Transfer`, `Transactions & Export`, `Core Analytics`, `Settings & Pluang Toggle`) by reading `01_Phone`, `02_Tablet`, and `03_Desktop_Web` via Figma MCP.
5. **Phase 5 — End-to-End Verification:** Run Rust locally + `flutter run -d chrome`, visually verify Phone/Tablet/Desktop viewports against Figma, and test offline logging -> auto-push on reconnect.

---

## 7. Immediate Instruction for Antigravity Agent

Read this `initial.md` completely. Confirm that you understand all product constraints (especially **single-user only**, **zero network loading**, **integer minor-unit math**, **4-field entry**, and the **Pluang Enable/Disable + Reconnect module**), verify your **Figma MCP** connection, and propose the exact file scaffold for **Phase 1 (Rust Backend)** and **`.agents/rules/architecture.md`** before writing code.