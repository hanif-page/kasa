<p align="center">
  <img src="docs/brand/kasa-logo.svg" alt="Kasa logo" width="80" height="80" />
</p>

<h1 align="center">Kasa</h1>

<p align="center">
  <strong>Local-first personal expense, income, and investment tracker for Web/PWA, Android, iOS, and Tablet.</strong><br />
  Reads and writes straight to on-device SQLite — zero loading spinners, exact integer money math, and silent background sync.
</p>

---

## Live Stack

- **Frontend (Web/PWA):** `https://kasa.amrhanif15.workers.dev` *(Cloudflare)*
- **Backend API:** `https://kasa-daqx.onrender.com` *(Render Free Docker Web Service)*
- **Database:** PostgreSQL *(Neon Free, serverless)*

> **Note:** The Render backend exposes `/health` and `/api/v1/*` only (visiting `/` returns `404` by design). Cold starts on the free tier are invisible to users because every screen reads/writes local SQLite and syncs silently in the background.

---

## Key Features & Engineering Constraints

- **Strictly Single-User Per Account:** Fully isolated personal workspace authenticated via Google OAuth 2.0 (OIDC `id_token` verified against Google JWKS → 30-day app JWT). No shared accounts or social feeds.
- **Local-First / Zero Network Loading:** Every screen, filter, and chart reads exclusively from Drift SQLite (`sqlite3` native + `sqlite3.wasm` OPFS/IndexedDB on Web). Writes commit locally (`is_dirty = true`) and sync in the background using Last-Write-Wins (`updated_at`).
- **Exact Integer Minor-Unit Math:** All monetary values use `BIGINT` (SQL), `i64` (Rust), and `int` (Dart). `IDR` stores whole Rupiah (`15000` = `Rp15.000`); USD equivalents store integer cents. No floating-point types are used for balances or ledger math.
- **Zero Default Categories + Quick Onboarding:** Every new user starts with zero pre-seeded categories and a concise 3-step getting-started guide (`Create pocket group & pocket → Add categories → Log first transaction`).
- **Ultra-Minimal 4-Field Quick Entry:** Strictly `Amount`, `Pocket` (or `From → To` for Transfer), `Category` (hidden on Transfer), and optional `Note`, plus a compact 1-tap `Date/Time` pill defaulting to Now.
- **Atomic Double-Entry Transfers:** Pocket-to-pocket transfers write two linked rows (`transfer_out` + `transfer_in` sharing `transfer_group_id`) inside one transaction and are strictly excluded from Income/Expense KPIs and charts.
- **Core Analytics & Offline Export:** KPI strip, Income vs. Expense cashflow trend, Category donut + ranked bars, custom monthly cycle start day (`1–28` with safe Feb 28/29 clamping), and on-device **CSV / Excel (`.xlsx`)** export.
- **Privacy & Security:** One-tap global **Privacy Mode** masks all values as `••••••••` and suppresses analytics charts. Supports mobile PIN / biometric app lock (`local_auth`).
- **Toggleable Pluang Investment Sync:** Off by default (manual CRUD). When enabled, uses read-only OAuth 2.1 + PKCE (`portfolio:read market:read`) against `https://mcp.pluang.com/mcp`, encrypts tokens at rest (AES-256-GCM), and preserves cached offline balances with an amber **Reconnect Pluang** banner if a session expires.
- **Installable PWA:** Ships with favicon, iOS `apple-touch-icon`, and Android maskable icons so users can install Kasa straight to their home screen.

---

## Tech Stack

| Layer | Technology |
| :--- | :--- |
| **Frontend** | Flutter `3.44` / Dart `3.12` (Web/PWA, iOS, Android, Tablet) |
| **Local DB** | Drift `2.31` + SQLite (`sqlite3.wasm` + `drift_worker.js` on Web) |
| **Charts & Export** | `fl_chart`, `csv`, `excel` (`.xlsx`) |
| **Backend** | Rust `1.89` (`axum` + `sqlx` + `tokio` + `jsonwebtoken` + `aes-gcm`) |
| **Cloud DB** | Neon PostgreSQL (16+) |
| **Containerization** | Docker & Docker Compose |

---

## Repository Structure

```text
.
├── backend/              # Rust Axum API, SQLx migrations, auth, LWW sync, Pluang OAuth
│   ├── migrations/       # PostgreSQL schema (auto-run on server startup)
│   ├── src/              # auth/, db/, models/, routes/, services/
│   ├── tests/            # Integration tests (auth, sync, Pluang expiry recovery)
│   ├── Dockerfile        # Multi-stage production release image
│   └── .env.example      # Required backend environment variables template
├── app/                  # Flutter client (iOS, Android, Tablet, Web/PWA)
│   ├── lib/
│   │   ├── app/          # KasaController, KasaScope, KasaApp
│   │   ├── core/         # UUIDv7, integer MoneyFormat, cycle clamping
│   │   ├── data/         # Drift tables, DB, repositories, LWW sync, CSV/XLSX export
│   │   ├── features/     # Auth, App Lock, Shell, Pockets, Quick Entry, Ledger, Analytics, Settings
│   │   ├── theme/        # Light & Dark design system tokens (Inter + tabular numerals)
│   │   └── widgets/      # Reusable UI primitives
│   ├── test/             # Domain, repository, sync, export, widget & shell tests
│   └── web/              # index.html, manifest.json, PWA icons, sqlite3.wasm, drift_worker.js
├── docker/               # Dev Dockerfiles for Rust and Flutter toolchains
├── docs/                 # Product spec, Figma map, Pluang OAuth spec, deploy guide, brand assets
├── .agents/              # Agentic rules, skills, and automated lifecycle hooks
├── docker-compose.yml    # Local Postgres, Rust, Backend, Flutter, and Web services
└── Makefile              # Convenience shortcuts for Dockerized commands
```

---

## Local Development (Docker-First)

You only need **Docker** and **Docker Compose** (no host Rust or Flutter installation required).

```bash
# 1. Build dev tool images
make build-images

# 2. Run the full local stack (Postgres :5432, Backend :8080, Web :3000)
make stack-up
# Note: if host port 8080 is occupied, run:
# BACKEND_PORT=8081 docker compose --profile app up -d postgres backend web

# 3. Stop the stack
make stack-down
```

Local dev uses `DEV_AUTH_BYPASS=true` automatically inside `docker-compose.yml` so you can sign in with any email without configuring Google Cloud Console locally.

### Running Tests & Checks

```bash
# Backend (starts Postgres 16 automatically)
make rust-check      # cargo check --all-targets && cargo clippy -- -D warnings
make rust-test       # cargo test (unit + Postgres integration tests)
make rust-fmt        # cargo fmt --all

# Frontend
make flutter-codegen # dart run build_runner build --delete-conflicting-outputs
make flutter-analyze # flutter analyze
make flutter-test    # flutter test
```

---

## How to Update & Redeploy

### 1. Updating the Backend (Render Free)

Render is connected to `main` on GitHub and **auto-redeploys on push**.

1. Verify your changes locally:
   ```bash
   make rust-check && make rust-test
   ```
2. Commit and push to `main`:
   ```bash
   git add <files>
   git commit -m "feat(backend): describe your change"
   git push origin main
   ```
3. Wait for Render to finish building `backend/Dockerfile`. Any new SQL files in `backend/migrations/` run automatically on startup via `sqlx::migrate!`.
4. Verify the live health endpoint:
   ```bash
   curl https://kasa-daqx.onrender.com/health
   # {"status":"ok"}
   ```

> **Changing environment variables** (e.g., `ALLOWED_ORIGINS`, `PLUANG_REDIRECT_URI`, rotating `JWT_SECRET`): update them in **Render → Service → Environment** and click **Save, rebuild, and deploy**.

### 2. Updating the Frontend (Cloudflare Workers / Pages)

The web frontend is a static Flutter Web release bundle built with compile-time `--dart-define` flags.

1. Verify your changes locally:
   ```bash
   make flutter-analyze && make flutter-test
   ```
2. Rebuild the production bundle with Docker:
   ```bash
   docker compose run --rm flutter flutter build web --release \
     --dart-define=API_BASE_URL=https://kasa-daqx.onrender.com \
     --dart-define=GOOGLE_WEB_CLIENT_ID=175440095201-md8rcca41rdhtkoqvbd9j5pit88g22n2.apps.googleusercontent.com \
     --dart-define=ENABLE_DEV_AUTH=false
   ```
   *(If you modified Drift tables, run `make flutter-codegen` first. If upgrading `drift` or `sqlite3`, update `app/web/drift_worker.js` and `app/web/sqlite3.wasm` to match.)*
3. Deploy the rebuilt bundle using Wrangler (recommended — avoids browser upload crashes on large WASM files):
   ```bash
   npx wrangler deploy --assets=app/build/web --name=kasa
   ```
   *(Alternative: zip the **contents** of `app/build/web/` and upload in the Cloudflare dashboard.)*
4. Hard-refresh (`Ctrl+Shift+R`) or reinstall the PWA to pick up the new assets.

### 3. When Changing Database Schema

Always keep PostgreSQL and Drift SQLite strictly in sync (see `.agents/skills/db-schema-sync/SKILL.md`):
1. Add a new sequential migration in `backend/migrations/` (never modify already-applied production migrations).
2. Update `backend/src/models/sync.rs` and `backend/src/services/sync.rs`.
3. Update `app/lib/data/tables/kasa_tables.dart`, increment `schemaVersion` with a migration in `app_database.dart`, and run `make flutter-codegen`.
4. Update `app/lib/data/sync/sync_models.dart` and `sync_service.dart`.
5. **Deploy backend first**, then rebuild and deploy the frontend.

---

## Security Notes

- **Never commit secrets:** `.env`, `.env.*`, and `google-oauth.md` are excluded via `.gitignore`.
- **Production guards:** `backend/src/config.rs` refuses to start if `APP_ENV=production` and `DEV_AUTH_BYPASS=true`, requires `JWT_SECRET >= 32` bytes, and enforces strictly read-only `PLUANG_SCOPES` (`portfolio:read market:read`).
- **CORS:** Set `ALLOWED_ORIGINS` on Render to your exact frontend origin (e.g., `https://kasa.amrhanif15.workers.dev`). Empty `ALLOWED_ORIGINS` in production blocks wildcard cross-origin requests.
- **Google OAuth:** Only the **Web Client ID** is needed (the backend verifies `id_token` via Google's public JWKS). No Client Secret is required.

For full initial free-tier hosting setup details, see [docs/DEPLOY_FREE.md](docs/DEPLOY_FREE.md).

---

## License

Add your preferred open-source license file (e.g., MIT or Apache-2.0) to `LICENSE`.
