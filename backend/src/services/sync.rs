use chrono::{DateTime, NaiveDate, Utc};
use sqlx::{FromRow, PgPool, Postgres, Transaction};
use uuid::Uuid;

use crate::error::{AppError, AppResult};
use crate::models::sync::{
    CategoryDto, PocketDto, PocketGroupDto, PocketValuationDto, SyncPullResponse, SyncPushRequest,
    SyncPushResponse, TransactionDto, UserSettingsDto,
};

const VALID_POCKET_TYPES: &[&str] = &["standard", "investment_manual", "investment_pluang"];
const VALID_CATEGORY_KINDS: &[&str] = &["income", "expense"];
const VALID_TX_TYPES: &[&str] = &["income", "expense", "transfer_in", "transfer_out"];

#[derive(FromRow)]
struct UserSettingsRow {
    display_name: String,
    base_currency: String,
    cycle_start_day: i16,
    pluang_enabled: bool,
    updated_at: DateTime<Utc>,
}

impl From<UserSettingsRow> for UserSettingsDto {
    fn from(row: UserSettingsRow) -> Self {
        Self {
            display_name: row.display_name,
            base_currency: row.base_currency,
            cycle_start_day: row.cycle_start_day,
            pluang_enabled: row.pluang_enabled,
            updated_at: row.updated_at,
        }
    }
}

#[derive(FromRow)]
struct PocketGroupRow {
    id: Uuid,
    name: String,
    sort_order: i32,
    updated_at: DateTime<Utc>,
    deleted_at: Option<DateTime<Utc>>,
}

impl From<PocketGroupRow> for PocketGroupDto {
    fn from(row: PocketGroupRow) -> Self {
        Self {
            id: row.id,
            name: row.name,
            sort_order: row.sort_order,
            updated_at: row.updated_at,
            deleted_at: row.deleted_at,
        }
    }
}

#[derive(FromRow)]
struct PocketRow {
    id: Uuid,
    group_id: Uuid,
    name: String,
    currency_code: String,
    pocket_type: String,
    initial_balance_minor: i64,
    updated_at: DateTime<Utc>,
    deleted_at: Option<DateTime<Utc>>,
}

impl From<PocketRow> for PocketDto {
    fn from(row: PocketRow) -> Self {
        Self {
            id: row.id,
            group_id: row.group_id,
            name: row.name,
            currency_code: row.currency_code,
            pocket_type: row.pocket_type,
            initial_balance_minor: row.initial_balance_minor,
            updated_at: row.updated_at,
            deleted_at: row.deleted_at,
        }
    }
}

#[derive(FromRow)]
struct CategoryRow {
    id: Uuid,
    name: String,
    kind: String,
    icon: Option<String>,
    color_hex: Option<String>,
    sort_order: i32,
    updated_at: DateTime<Utc>,
    deleted_at: Option<DateTime<Utc>>,
}

impl From<CategoryRow> for CategoryDto {
    fn from(row: CategoryRow) -> Self {
        Self {
            id: row.id,
            name: row.name,
            kind: row.kind,
            icon: row.icon,
            color_hex: row.color_hex,
            sort_order: row.sort_order,
            updated_at: row.updated_at,
            deleted_at: row.deleted_at,
        }
    }
}

#[derive(FromRow)]
struct TransactionRow {
    id: Uuid,
    pocket_id: Uuid,
    tx_type: String,
    amount_minor: i64,
    category_id: Option<Uuid>,
    transfer_group_id: Option<Uuid>,
    note: Option<String>,
    occurred_at: DateTime<Utc>,
    updated_at: DateTime<Utc>,
    deleted_at: Option<DateTime<Utc>>,
}

impl From<TransactionRow> for TransactionDto {
    fn from(row: TransactionRow) -> Self {
        Self {
            id: row.id,
            pocket_id: row.pocket_id,
            tx_type: row.tx_type,
            amount_minor: row.amount_minor,
            category_id: row.category_id,
            transfer_group_id: row.transfer_group_id,
            note: row.note,
            occurred_at: row.occurred_at,
            updated_at: row.updated_at,
            deleted_at: row.deleted_at,
        }
    }
}

#[derive(FromRow)]
struct PocketValuationRow {
    id: Uuid,
    pocket_id: Uuid,
    recorded_date: NaiveDate,
    market_value_minor: i64,
    usd_value_cents: Option<i64>,
    fx_rate_idr: Option<i64>,
    updated_at: DateTime<Utc>,
}

impl From<PocketValuationRow> for PocketValuationDto {
    fn from(row: PocketValuationRow) -> Self {
        Self {
            id: row.id,
            pocket_id: row.pocket_id,
            recorded_date: row.recorded_date,
            market_value_minor: row.market_value_minor,
            usd_value_cents: row.usd_value_cents,
            fx_rate_idr: row.fx_rate_idr,
            updated_at: row.updated_at,
        }
    }
}

pub async fn push(
    pool: &PgPool,
    user_id: Uuid,
    req: SyncPushRequest,
) -> AppResult<SyncPushResponse> {
    let mut tx = pool.begin().await?;

    // Serialize push against concurrent Pluang toggle updates and confirm tenant exists.
    let pluang_enabled: bool =
        sqlx::query_scalar("SELECT pluang_enabled FROM users WHERE id = $1 FOR SHARE")
            .bind(user_id)
            .fetch_optional(&mut *tx)
            .await?
            .ok_or_else(|| AppError::NotFound("User not found".to_owned()))?;

    let mut applied_count: usize = 0;

    if let Some(settings) = &req.user_settings {
        applied_count += upsert_user_settings(&mut tx, user_id, settings).await?;
    }

    for group in &req.pocket_groups {
        applied_count += upsert_pocket_group(&mut tx, user_id, group).await?;
    }

    for pocket in &req.pockets {
        applied_count += upsert_pocket(&mut tx, user_id, pluang_enabled, pocket).await?;
    }

    for category in &req.categories {
        applied_count += upsert_category(&mut tx, user_id, category).await?;
    }

    for transaction in &req.transactions {
        applied_count += upsert_transaction(&mut tx, user_id, pluang_enabled, transaction).await?;
    }

    for valuation in &req.pocket_valuations {
        applied_count += upsert_pocket_valuation(&mut tx, user_id, valuation).await?;
    }

    let synced_at: DateTime<Utc> = sqlx::query_scalar("SELECT NOW()")
        .fetch_one(&mut *tx)
        .await?;

    tx.commit().await?;

    Ok(SyncPushResponse {
        synced_at,
        applied_count,
    })
}

pub async fn pull(
    pool: &PgPool,
    user_id: Uuid,
    since: Option<DateTime<Utc>>,
) -> AppResult<SyncPullResponse> {
    let mut tx = pool.begin().await?;
    sqlx::query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
        .execute(&mut *tx)
        .await?;

    let synced_at: DateTime<Utc> = sqlx::query_scalar("SELECT NOW()")
        .fetch_one(&mut *tx)
        .await?;

    let user_settings =
        match since {
            Some(cursor) => sqlx::query_as::<_, UserSettingsRow>(
                "SELECT display_name, base_currency, cycle_start_day, pluang_enabled, updated_at
             FROM users
             WHERE id = $1 AND updated_at > $2",
            )
            .bind(user_id)
            .bind(cursor)
            .fetch_optional(&mut *tx)
            .await?,
            None => sqlx::query_as::<_, UserSettingsRow>(
                "SELECT display_name, base_currency, cycle_start_day, pluang_enabled, updated_at
             FROM users
             WHERE id = $1",
            )
            .bind(user_id)
            .fetch_optional(&mut *tx)
            .await?,
        }
        .map(UserSettingsDto::from);

    let pocket_groups = match since {
        Some(cursor) => {
            sqlx::query_as::<_, PocketGroupRow>(
                "SELECT id, name, sort_order, updated_at, deleted_at
             FROM pocket_groups
             WHERE user_id = $1 AND updated_at > $2
             ORDER BY updated_at ASC, id ASC",
            )
            .bind(user_id)
            .bind(cursor)
            .fetch_all(&mut *tx)
            .await?
        }
        None => {
            sqlx::query_as::<_, PocketGroupRow>(
                "SELECT id, name, sort_order, updated_at, deleted_at
             FROM pocket_groups
             WHERE user_id = $1
             ORDER BY updated_at ASC, id ASC",
            )
            .bind(user_id)
            .fetch_all(&mut *tx)
            .await?
        }
    }
    .into_iter()
    .map(PocketGroupDto::from)
    .collect();

    let pockets = match since {
        Some(cursor) => sqlx::query_as::<_, PocketRow>(
            "SELECT id, group_id, name, currency_code, pocket_type, initial_balance_minor, updated_at, deleted_at
             FROM pockets
             WHERE user_id = $1 AND updated_at > $2
             ORDER BY updated_at ASC, id ASC",
        )
        .bind(user_id)
        .bind(cursor)
        .fetch_all(&mut *tx)
        .await?,
        None => sqlx::query_as::<_, PocketRow>(
            "SELECT id, group_id, name, currency_code, pocket_type, initial_balance_minor, updated_at, deleted_at
             FROM pockets
             WHERE user_id = $1
             ORDER BY updated_at ASC, id ASC",
        )
        .bind(user_id)
        .fetch_all(&mut *tx)
        .await?,
    }
    .into_iter()
    .map(PocketDto::from)
    .collect();

    let categories = match since {
        Some(cursor) => {
            sqlx::query_as::<_, CategoryRow>(
                "SELECT id, name, kind, icon, color_hex, sort_order, updated_at, deleted_at
             FROM categories
             WHERE user_id = $1 AND updated_at > $2
             ORDER BY updated_at ASC, id ASC",
            )
            .bind(user_id)
            .bind(cursor)
            .fetch_all(&mut *tx)
            .await?
        }
        None => {
            sqlx::query_as::<_, CategoryRow>(
                "SELECT id, name, kind, icon, color_hex, sort_order, updated_at, deleted_at
             FROM categories
             WHERE user_id = $1
             ORDER BY updated_at ASC, id ASC",
            )
            .bind(user_id)
            .fetch_all(&mut *tx)
            .await?
        }
    }
    .into_iter()
    .map(CategoryDto::from)
    .collect();

    let transactions = match since {
        Some(cursor) => sqlx::query_as::<_, TransactionRow>(
            "SELECT id, pocket_id, type AS tx_type, amount_minor, category_id, transfer_group_id,
                    note, occurred_at, updated_at, deleted_at
             FROM transactions
             WHERE user_id = $1 AND updated_at > $2
             ORDER BY updated_at ASC, id ASC",
        )
        .bind(user_id)
        .bind(cursor)
        .fetch_all(&mut *tx)
        .await?,
        None => sqlx::query_as::<_, TransactionRow>(
            "SELECT id, pocket_id, type AS tx_type, amount_minor, category_id, transfer_group_id,
                    note, occurred_at, updated_at, deleted_at
             FROM transactions
             WHERE user_id = $1
             ORDER BY updated_at ASC, id ASC",
        )
        .bind(user_id)
        .fetch_all(&mut *tx)
        .await?,
    }
    .into_iter()
    .map(TransactionDto::from)
    .collect();

    let pocket_valuations = match since {
        Some(cursor) => sqlx::query_as::<_, PocketValuationRow>(
            "SELECT id, pocket_id, recorded_date, market_value_minor, usd_value_cents, fx_rate_idr, updated_at
             FROM pocket_valuations
             WHERE user_id = $1 AND updated_at > $2
             ORDER BY updated_at ASC, id ASC",
        )
        .bind(user_id)
        .bind(cursor)
        .fetch_all(&mut *tx)
        .await?,
        None => sqlx::query_as::<_, PocketValuationRow>(
            "SELECT id, pocket_id, recorded_date, market_value_minor, usd_value_cents, fx_rate_idr, updated_at
             FROM pocket_valuations
             WHERE user_id = $1
             ORDER BY updated_at ASC, id ASC",
        )
        .bind(user_id)
        .fetch_all(&mut *tx)
        .await?,
    }
    .into_iter()
    .map(PocketValuationDto::from)
    .collect();

    tx.commit().await?;

    Ok(SyncPullResponse {
        synced_at,
        user_settings,
        pocket_groups,
        pockets,
        categories,
        transactions,
        pocket_valuations,
    })
}

async fn upsert_user_settings(
    tx: &mut Transaction<'_, Postgres>,
    user_id: Uuid,
    settings: &UserSettingsDto,
) -> AppResult<usize> {
    let display_name = validate_non_empty(&settings.display_name, "display_name")?;
    let base_currency = validate_currency_code(&settings.base_currency, "base_currency")?;
    if !(1..=28).contains(&settings.cycle_start_day) {
        return Err(AppError::BadRequest(
            "cycle_start_day must be between 1 and 28".to_owned(),
        ));
    }

    // Intentionally excludes pluang_enabled: managed exclusively via /api/v1/pluang/toggle.
    let result = sqlx::query(
        "UPDATE users
         SET display_name = $2,
             base_currency = $3,
             cycle_start_day = $4,
             updated_at = $5
         WHERE id = $1 AND $5 >= updated_at",
    )
    .bind(user_id)
    .bind(display_name)
    .bind(base_currency)
    .bind(settings.cycle_start_day)
    .bind(settings.updated_at)
    .execute(&mut **tx)
    .await?;

    Ok(usize::try_from(result.rows_affected()).unwrap_or(0))
}

async fn upsert_pocket_group(
    tx: &mut Transaction<'_, Postgres>,
    user_id: Uuid,
    group: &PocketGroupDto,
) -> AppResult<usize> {
    let name = validate_non_empty(&group.name, "pocket_group.name")?;

    let result = sqlx::query(
        "INSERT INTO pocket_groups (id, user_id, name, sort_order, updated_at, deleted_at)
         VALUES ($1, $2, $3, $4, $5, $6)
         ON CONFLICT (id) DO UPDATE SET
             name = EXCLUDED.name,
             sort_order = EXCLUDED.sort_order,
             updated_at = EXCLUDED.updated_at,
             deleted_at = EXCLUDED.deleted_at
         WHERE pocket_groups.user_id = EXCLUDED.user_id
           AND EXCLUDED.updated_at >= pocket_groups.updated_at",
    )
    .bind(group.id)
    .bind(user_id)
    .bind(name)
    .bind(group.sort_order)
    .bind(group.updated_at)
    .bind(group.deleted_at)
    .execute(&mut **tx)
    .await?;

    Ok(usize::try_from(result.rows_affected()).unwrap_or(0))
}

async fn upsert_pocket(
    tx: &mut Transaction<'_, Postgres>,
    user_id: Uuid,
    pluang_enabled: bool,
    pocket: &PocketDto,
) -> AppResult<usize> {
    let name = validate_non_empty(&pocket.name, "pocket.name")?;
    let currency_code = validate_currency_code(&pocket.currency_code, "pocket.currency_code")?;
    if !VALID_POCKET_TYPES.contains(&pocket.pocket_type.as_str()) {
        return Err(AppError::BadRequest(format!(
            "Invalid pocket_type: {}",
            pocket.pocket_type
        )));
    }

    if pluang_enabled {
        if pocket.pocket_type == "investment_pluang" {
            return Err(AppError::Forbidden(
                "Pluang-synced pockets are read-only while Pluang sync is enabled".to_owned(),
            ));
        }

        let existing_type: Option<String> =
            sqlx::query_scalar("SELECT pocket_type FROM pockets WHERE id = $1 AND user_id = $2")
                .bind(pocket.id)
                .bind(user_id)
                .fetch_optional(&mut **tx)
                .await?;

        if existing_type.as_deref() == Some("investment_pluang") {
            return Err(AppError::Forbidden(
                "Pluang-synced pockets are read-only while Pluang sync is enabled".to_owned(),
            ));
        }
    }

    let group_exists: Option<i32> =
        sqlx::query_scalar("SELECT 1 FROM pocket_groups WHERE id = $1 AND user_id = $2")
            .bind(pocket.group_id)
            .bind(user_id)
            .fetch_optional(&mut **tx)
            .await?;

    if group_exists.is_none() {
        return Err(AppError::BadRequest(
            "Referenced pocket group does not exist for user".to_owned(),
        ));
    }

    let result = sqlx::query(
        "INSERT INTO pockets (
             id, user_id, group_id, name, currency_code, pocket_type,
             initial_balance_minor, updated_at, deleted_at
         )
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
         ON CONFLICT (id) DO UPDATE SET
             group_id = EXCLUDED.group_id,
             name = EXCLUDED.name,
             currency_code = EXCLUDED.currency_code,
             pocket_type = EXCLUDED.pocket_type,
             initial_balance_minor = EXCLUDED.initial_balance_minor,
             updated_at = EXCLUDED.updated_at,
             deleted_at = EXCLUDED.deleted_at
         WHERE pockets.user_id = EXCLUDED.user_id
           AND EXCLUDED.updated_at >= pockets.updated_at",
    )
    .bind(pocket.id)
    .bind(user_id)
    .bind(pocket.group_id)
    .bind(name)
    .bind(currency_code)
    .bind(&pocket.pocket_type)
    .bind(pocket.initial_balance_minor)
    .bind(pocket.updated_at)
    .bind(pocket.deleted_at)
    .execute(&mut **tx)
    .await?;

    Ok(usize::try_from(result.rows_affected()).unwrap_or(0))
}

async fn upsert_category(
    tx: &mut Transaction<'_, Postgres>,
    user_id: Uuid,
    category: &CategoryDto,
) -> AppResult<usize> {
    let name = validate_non_empty(&category.name, "category.name")?;
    if !VALID_CATEGORY_KINDS.contains(&category.kind.as_str()) {
        return Err(AppError::BadRequest(format!(
            "Invalid category kind: {}",
            category.kind
        )));
    }

    let result = sqlx::query(
        "INSERT INTO categories (id, user_id, name, kind, icon, color_hex, sort_order, updated_at, deleted_at)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
         ON CONFLICT (id) DO UPDATE SET
             name = EXCLUDED.name,
             kind = EXCLUDED.kind,
             icon = EXCLUDED.icon,
             color_hex = EXCLUDED.color_hex,
             sort_order = EXCLUDED.sort_order,
             updated_at = EXCLUDED.updated_at,
             deleted_at = EXCLUDED.deleted_at
         WHERE categories.user_id = EXCLUDED.user_id
           AND EXCLUDED.updated_at >= categories.updated_at",
    )
    .bind(category.id)
    .bind(user_id)
    .bind(name)
    .bind(&category.kind)
    .bind(&category.icon)
    .bind(&category.color_hex)
    .bind(category.sort_order)
    .bind(category.updated_at)
    .bind(category.deleted_at)
    .execute(&mut **tx)
    .await?;

    Ok(usize::try_from(result.rows_affected()).unwrap_or(0))
}

async fn upsert_transaction(
    tx: &mut Transaction<'_, Postgres>,
    user_id: Uuid,
    pluang_enabled: bool,
    transaction: &TransactionDto,
) -> AppResult<usize> {
    validate_transaction(transaction)?;

    let target_pocket_type: String =
        sqlx::query_scalar("SELECT pocket_type FROM pockets WHERE id = $1 AND user_id = $2")
            .bind(transaction.pocket_id)
            .bind(user_id)
            .fetch_optional(&mut **tx)
            .await?
            .ok_or_else(|| {
                AppError::BadRequest("Referenced pocket does not exist for user".to_owned())
            })?;

    if pluang_enabled {
        if target_pocket_type == "investment_pluang" {
            return Err(AppError::Forbidden(
                "Transactions on Pluang-synced pockets are read-only while Pluang sync is enabled"
                    .to_owned(),
            ));
        }

        let existing_pocket_type: Option<String> = sqlx::query_scalar(
            "SELECT p.pocket_type
             FROM transactions t
             JOIN pockets p ON p.id = t.pocket_id AND p.user_id = t.user_id
             WHERE t.id = $1 AND t.user_id = $2",
        )
        .bind(transaction.id)
        .bind(user_id)
        .fetch_optional(&mut **tx)
        .await?;

        if existing_pocket_type.as_deref() == Some("investment_pluang") {
            return Err(AppError::Forbidden(
                "Transactions on Pluang-synced pockets are read-only while Pluang sync is enabled"
                    .to_owned(),
            ));
        }
    }

    if let Some(category_id) = transaction.category_id {
        let category_exists: Option<i32> =
            sqlx::query_scalar("SELECT 1 FROM categories WHERE id = $1 AND user_id = $2")
                .bind(category_id)
                .bind(user_id)
                .fetch_optional(&mut **tx)
                .await?;

        if category_exists.is_none() {
            return Err(AppError::BadRequest(
                "Referenced category does not exist for user".to_owned(),
            ));
        }
    }

    let result = sqlx::query(
        "INSERT INTO transactions (
             id, user_id, pocket_id, type, amount_minor, category_id,
             transfer_group_id, note, occurred_at, updated_at, deleted_at
         )
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
         ON CONFLICT (id) DO UPDATE SET
             pocket_id = EXCLUDED.pocket_id,
             type = EXCLUDED.type,
             amount_minor = EXCLUDED.amount_minor,
             category_id = EXCLUDED.category_id,
             transfer_group_id = EXCLUDED.transfer_group_id,
             note = EXCLUDED.note,
             occurred_at = EXCLUDED.occurred_at,
             updated_at = EXCLUDED.updated_at,
             deleted_at = EXCLUDED.deleted_at
         WHERE transactions.user_id = EXCLUDED.user_id
           AND EXCLUDED.updated_at >= transactions.updated_at",
    )
    .bind(transaction.id)
    .bind(user_id)
    .bind(transaction.pocket_id)
    .bind(&transaction.tx_type)
    .bind(transaction.amount_minor)
    .bind(transaction.category_id)
    .bind(transaction.transfer_group_id)
    .bind(&transaction.note)
    .bind(transaction.occurred_at)
    .bind(transaction.updated_at)
    .bind(transaction.deleted_at)
    .execute(&mut **tx)
    .await?;

    Ok(usize::try_from(result.rows_affected()).unwrap_or(0))
}

async fn upsert_pocket_valuation(
    tx: &mut Transaction<'_, Postgres>,
    user_id: Uuid,
    valuation: &PocketValuationDto,
) -> AppResult<usize> {
    let pocket_exists: Option<i32> =
        sqlx::query_scalar("SELECT 1 FROM pockets WHERE id = $1 AND user_id = $2")
            .bind(valuation.pocket_id)
            .bind(user_id)
            .fetch_optional(&mut **tx)
            .await?;

    if pocket_exists.is_none() {
        return Err(AppError::BadRequest(
            "Referenced pocket does not exist for user".to_owned(),
        ));
    }

    let result = sqlx::query(
        "INSERT INTO pocket_valuations (
             id, user_id, pocket_id, recorded_date, market_value_minor,
             usd_value_cents, fx_rate_idr, updated_at
         )
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
         ON CONFLICT (id) DO UPDATE SET
             pocket_id = EXCLUDED.pocket_id,
             recorded_date = EXCLUDED.recorded_date,
             market_value_minor = EXCLUDED.market_value_minor,
             usd_value_cents = EXCLUDED.usd_value_cents,
             fx_rate_idr = EXCLUDED.fx_rate_idr,
             updated_at = EXCLUDED.updated_at
         WHERE pocket_valuations.user_id = EXCLUDED.user_id
           AND EXCLUDED.updated_at >= pocket_valuations.updated_at",
    )
    .bind(valuation.id)
    .bind(user_id)
    .bind(valuation.pocket_id)
    .bind(valuation.recorded_date)
    .bind(valuation.market_value_minor)
    .bind(valuation.usd_value_cents)
    .bind(valuation.fx_rate_idr)
    .bind(valuation.updated_at)
    .execute(&mut **tx)
    .await?;

    Ok(usize::try_from(result.rows_affected()).unwrap_or(0))
}

fn validate_transaction(transaction: &TransactionDto) -> AppResult<()> {
    if !VALID_TX_TYPES.contains(&transaction.tx_type.as_str()) {
        return Err(AppError::BadRequest(format!(
            "Invalid transaction type: {}",
            transaction.tx_type
        )));
    }

    match transaction.tx_type.as_str() {
        "transfer_out" => {
            if transaction.transfer_group_id.is_none() {
                return Err(AppError::BadRequest(
                    "transfer_out requires transfer_group_id".to_owned(),
                ));
            }
            if transaction.category_id.is_some() {
                return Err(AppError::BadRequest(
                    "transfer_out must not have category_id".to_owned(),
                ));
            }
            if transaction.amount_minor >= 0 {
                return Err(AppError::BadRequest(
                    "transfer_out amount_minor must be negative".to_owned(),
                ));
            }
        }
        "transfer_in" => {
            if transaction.transfer_group_id.is_none() {
                return Err(AppError::BadRequest(
                    "transfer_in requires transfer_group_id".to_owned(),
                ));
            }
            if transaction.category_id.is_some() {
                return Err(AppError::BadRequest(
                    "transfer_in must not have category_id".to_owned(),
                ));
            }
            if transaction.amount_minor <= 0 {
                return Err(AppError::BadRequest(
                    "transfer_in amount_minor must be positive".to_owned(),
                ));
            }
        }
        "income" | "expense" => {
            if transaction.transfer_group_id.is_some() {
                return Err(AppError::BadRequest(
                    "income and expense transactions must not have transfer_group_id".to_owned(),
                ));
            }
        }
        _ => {
            return Err(AppError::BadRequest(format!(
                "Invalid transaction type: {}",
                transaction.tx_type
            )));
        }
    }

    Ok(())
}

fn validate_non_empty(value: &str, field: &str) -> AppResult<String> {
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return Err(AppError::BadRequest(format!("{field} must not be empty")));
    }
    Ok(trimmed.to_owned())
}

fn validate_currency_code(value: &str, field: &str) -> AppResult<String> {
    let trimmed = value.trim();
    if trimmed.len() != 3 || !trimmed.bytes().all(|b| b.is_ascii_alphabetic()) {
        return Err(AppError::BadRequest(format!(
            "{field} must be a 3-letter currency code"
        )));
    }
    Ok(trimmed.to_ascii_uppercase())
}
