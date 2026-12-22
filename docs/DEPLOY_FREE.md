# Kasa — Free ($0/mo) Public Deployment Guide

> Recommended stack: **Neon PostgreSQL** (Database) + **Render Free** (Dockerized Rust Backend) + **Cloudflare Pages** (Flutter Web/PWA).

---

## 1. Architecture Overview

```text
Users on Internet
   ├──▶ Cloudflare Pages (Flutter Web + sqlite3.wasm + drift_worker.js)
   │        └── local-first Drift SQLite (instant reads/writes, zero loading spinners)
   │        └── background HTTPS sync ──▶ Render Free (Rust Axum API container)
   │                                         ├── verifies Google id_token via JWKS
   │                                         ├── stores synced data in Neon PostgreSQL
   │                                         └── runs Pluang OAuth 2.1 + PKCE sync
   └──▶ Android / iOS apps (same Render API URL + Neon DB)
```

---

## 2. Database — Neon PostgreSQL ($0/mo)

1. Sign up at [neon.tech](https://neon.tech) and create a new project (e.g. `kasa-prod`, choose a nearby region like **Singapore `ap-southeast-1`** for Indonesia latency).
2. Copy the **Pooled Connection String** (`postgres://...?sslmode=require`).
3. No manual SQL needed: Kasa's Rust backend automatically runs `migrations/0001_initial_schema.sql` on startup via `sqlx::migrate!`.

---

## 3. Backend API — Render Free ($0/mo)

> Note: Render Free spins down after 15 min idle (~30s cold start), which is **invisible to Kasa users** because all screens read/write local SQLite and sync runs silently in the background.

1. Push this repo to a **GitHub** repository (**make sure `google-oauth.md` and `.env` files are ignored by `.gitignore`!**).
2. In [render.com](https://render.com) -> **New** -> **Web Service** -> connect your GitHub repo.
3. Configure:
   - **Language / Runtime:** `Docker`
   - **Root Directory:** `backend`
   - **Dockerfile Path:** `Dockerfile`
   - **Instance Type:** `Free`
   - **Health Check Path:** `/health`
4. Add **Environment Variables**:
   - `APP_ENV` = `production`
   - `DEV_AUTH_BYPASS` = `false` *(backend refuses to start in production if `true`)*
   - `BIND_ADDR` = `0.0.0.0:8080`
   - `DATABASE_URL` = *(your Neon `postgres://...?sslmode=require` URL)*
   - `JWT_SECRET` = *(generate with `openssl rand -hex 32`)*
   - `PLUANG_TOKEN_KEY` = *(generate with `openssl rand -hex 32` — must be 64 hex chars)*
   - `GOOGLE_WEB_CLIENT_ID` = `175440095201-md8rcca41rdhtkoqvbd9j5pit88g22n2.apps.googleusercontent.com`
   - `PLUANG_REDIRECT_URI` = `https://<your-render-service>.onrender.com/api/v1/pluang/callback`
5. Deploy and verify `https://<your-render-service>.onrender.com/health` returns `{"status":"ok"}`.

*(Before inviting the public, also restrict CORS `allow_origin` in `backend/src/lib.rs` to your Cloudflare Pages URL instead of `Any`.)*

---

## 4. Frontend Web/PWA — Cloudflare Pages ($0/mo)

1. Build the production Flutter Web bundle using Docker:
   ```bash
   docker compose run --rm flutter flutter build web --release \
     --dart-define=API_BASE_URL=https://<your-render-service>.onrender.com \
     --dart-define=GOOGLE_WEB_CLIENT_ID=175440095201-md8rcca41rdhtkoqvbd9j5pit88g22n2.apps.googleusercontent.com \
     --dart-define=ENABLE_DEV_AUTH=false
   ```
   *(Confirm `app/build/web/sqlite3.wasm` and `app/build/web/drift_worker.js` are present!)*
2. In [dash.cloudflare.com](https://dash.cloudflare.com) -> **Workers & Pages** -> **Create** -> **Pages**:
   - Upload `app/build/web` directly via **Direct Upload** (or connect GitHub with a build action using `flutter build web --release`).
   - Add a `app/web/_headers` file if you want SharedArrayBuffer / cross-origin isolation for OPFS speed (optional; IndexedDB fallback works automatically without it).
3. Copy your live URL: `https://<your-project>.pages.dev`.

---

## 5. Google Cloud Console — Allow Public Sign-In

1. Open [console.cloud.google.com](https://console.cloud.google.com) -> **APIs & Services** -> **Credentials** -> edit your **Kasa Web** OAuth 2.0 Client ID.
2. Add **Authorized JavaScript origins**:
   - `http://localhost:3000` *(local dev)*
   - `https://<your-project>.pages.dev` *(production)*
   - *(and your custom domain if you add one)*
3. Under **OAuth consent screen**:
   - Keep **Testing** while only testing with your own email(s), or click **Publish App** so anyone with a Google account can sign in.
4. **Security hygiene:** Kasa verifies Google `id_token` via public JWKS and does **not** use the OAuth Client Secret. Delete/exclude `google-oauth.md` from git and rotate the Client Secret in Google Cloud Console if this repo will ever be shared.

---

## 6. Alternative Free Hosts

- **Oracle Cloud Always Free (Ampere ARM VPS):** Run `docker compose` 24/7 with zero cold starts (Rust backend + Postgres + Caddy auto-HTTPS).
- **Supabase Free / Koyeb Free:** Alternative Postgres/container hosts if Render cold starts ever bother you (though local-first sync hides cold starts from Kasa users).
