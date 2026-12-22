use chrono::{DateTime, NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct UserSettingsDto {
    pub display_name: String,
    pub base_currency: String,
    pub cycle_start_day: i16,
    #[serde(default)]
    pub pluang_enabled: bool,
    pub updated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PocketGroupDto {
    pub id: Uuid,
    pub name: String,
    pub sort_order: i32,
    pub updated_at: DateTime<Utc>,
    pub deleted_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PocketDto {
    pub id: Uuid,
    pub group_id: Uuid,
    pub name: String,
    pub currency_code: String,
    pub pocket_type: String,
    pub initial_balance_minor: i64,
    pub updated_at: DateTime<Utc>,
    pub deleted_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct CategoryDto {
    pub id: Uuid,
    pub name: String,
    pub kind: String,
    pub icon: Option<String>,
    pub color_hex: Option<String>,
    pub sort_order: i32,
    pub updated_at: DateTime<Utc>,
    pub deleted_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct TransactionDto {
    pub id: Uuid,
    pub pocket_id: Uuid,
    #[serde(rename = "type")]
    pub tx_type: String,
    pub amount_minor: i64,
    pub category_id: Option<Uuid>,
    pub transfer_group_id: Option<Uuid>,
    pub note: Option<String>,
    pub occurred_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
    pub deleted_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PocketValuationDto {
    pub id: Uuid,
    pub pocket_id: Uuid,
    pub recorded_date: NaiveDate,
    pub market_value_minor: i64,
    pub usd_value_cents: Option<i64>,
    pub fx_rate_idr: Option<i64>,
    pub updated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SyncPushRequest {
    #[serde(default)]
    pub user_settings: Option<UserSettingsDto>,
    #[serde(default)]
    pub pocket_groups: Vec<PocketGroupDto>,
    #[serde(default)]
    pub pockets: Vec<PocketDto>,
    #[serde(default)]
    pub categories: Vec<CategoryDto>,
    #[serde(default)]
    pub transactions: Vec<TransactionDto>,
    #[serde(default)]
    pub pocket_valuations: Vec<PocketValuationDto>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SyncPushResponse {
    pub synced_at: DateTime<Utc>,
    pub applied_count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SyncPullResponse {
    pub synced_at: DateTime<Utc>,
    pub user_settings: Option<UserSettingsDto>,
    pub pocket_groups: Vec<PocketGroupDto>,
    pub pockets: Vec<PocketDto>,
    pub categories: Vec<CategoryDto>,
    pub transactions: Vec<TransactionDto>,
    pub pocket_valuations: Vec<PocketValuationDto>,
}
