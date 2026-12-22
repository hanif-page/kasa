-- Kasa Initial Schema (PostgreSQL)
-- Constraints:
--   * Strictly BIGINT for all monetary and FX columns (IDR whole Rupiah, USD cents).
--     NEVER use FLOAT, DOUBLE, REAL, NUMERIC, or DECIMAL for money/balances.
--   * Client-generated UUIDv7 primary keys for synced tables.
--   * Soft deletes only (deleted_at) on user-managed synced entities.
--   * ZERO pre-seeded default categories (users create 100% custom categories).
--   * Strict per-user tenant isolation via user_id and composite foreign keys.

CREATE TABLE users (
    id UUID PRIMARY KEY,
    google_sub TEXT NOT NULL UNIQUE,
    email TEXT NOT NULL,
    display_name TEXT NOT NULL,
    base_currency TEXT NOT NULL DEFAULT 'IDR',
    cycle_start_day SMALLINT NOT NULL DEFAULT 1 CHECK (cycle_start_day BETWEEN 1 AND 28),
    pluang_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE pocket_groups (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    sort_order INTEGER NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ,
    UNIQUE (id, user_id)
);

CREATE INDEX idx_pocket_groups_user_updated ON pocket_groups (user_id, updated_at);

CREATE TABLE pockets (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    group_id UUID NOT NULL,
    name TEXT NOT NULL,
    currency_code TEXT NOT NULL DEFAULT 'IDR',
    pocket_type TEXT NOT NULL DEFAULT 'standard'
        CHECK (pocket_type IN ('standard', 'investment_manual', 'investment_pluang')),
    initial_balance_minor BIGINT NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ,
    UNIQUE (id, user_id),
    FOREIGN KEY (group_id, user_id) REFERENCES pocket_groups (id, user_id)
);

CREATE INDEX idx_pockets_user_updated ON pockets (user_id, updated_at);
CREATE INDEX idx_pockets_group_id ON pockets (group_id);

CREATE TABLE categories (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('income', 'expense')),
    icon TEXT,
    color_hex TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ,
    UNIQUE (id, user_id)
);

CREATE INDEX idx_categories_user_updated ON categories (user_id, updated_at);

CREATE TABLE transactions (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    pocket_id UUID NOT NULL,
    type TEXT NOT NULL CHECK (type IN ('income', 'expense', 'transfer_in', 'transfer_out')),
    amount_minor BIGINT NOT NULL,
    category_id UUID,
    transfer_group_id UUID,
    note TEXT,
    occurred_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ,
    FOREIGN KEY (pocket_id, user_id) REFERENCES pockets (id, user_id),
    FOREIGN KEY (category_id, user_id) REFERENCES categories (id, user_id),
    CONSTRAINT chk_transfer_fields CHECK (
        (type IN ('transfer_in', 'transfer_out') AND transfer_group_id IS NOT NULL AND category_id IS NULL)
        OR (type IN ('income', 'expense') AND transfer_group_id IS NULL)
    ),
    CONSTRAINT chk_transfer_sign CHECK (
        (type = 'transfer_out' AND amount_minor < 0)
        OR (type = 'transfer_in' AND amount_minor > 0)
        OR (type IN ('income', 'expense'))
    )
);

CREATE INDEX idx_transactions_user_updated ON transactions (user_id, updated_at);
CREATE INDEX idx_transactions_user_occurred ON transactions (user_id, occurred_at DESC);
CREATE INDEX idx_transactions_pocket_id ON transactions (pocket_id);
CREATE INDEX idx_transactions_transfer_group_id
    ON transactions (transfer_group_id)
    WHERE transfer_group_id IS NOT NULL;

CREATE TABLE pocket_valuations (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    pocket_id UUID NOT NULL,
    recorded_date DATE NOT NULL,
    market_value_minor BIGINT NOT NULL,
    usd_value_cents BIGINT,
    fx_rate_idr BIGINT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (pocket_id, user_id) REFERENCES pockets (id, user_id)
);

CREATE INDEX idx_pocket_valuations_user_updated ON pocket_valuations (user_id, updated_at);
CREATE INDEX idx_pocket_valuations_pocket_date ON pocket_valuations (pocket_id, recorded_date DESC);

-- Backend-only Pluang OAuth 2.1 + PKCE tables (tokens & client secrets encrypted with AES-256-GCM)

CREATE TABLE pluang_connections (
    user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    encrypted_access_token TEXT,
    encrypted_refresh_token TEXT,
    token_expires_at TIMESTAMPTZ,
    scope TEXT,
    status TEXT NOT NULL DEFAULT 'not_connected'
        CHECK (status IN ('not_connected', 'connected', 'expired')),
    last_synced_at TIMESTAMPTZ,
    last_error_code TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE pluang_oauth_clients (
    redirect_uri TEXT PRIMARY KEY,
    client_id TEXT NOT NULL,
    encrypted_client_secret TEXT,
    scopes TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE pluang_oauth_states (
    state_hash TEXT PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    encrypted_code_verifier TEXT NOT NULL,
    redirect_uri TEXT NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_pluang_oauth_states_expires_at ON pluang_oauth_states (expires_at);
CREATE INDEX idx_pluang_oauth_states_user_id ON pluang_oauth_states (user_id);
