use std::process::ExitCode;

use kasa_backend::config::Config;
use kasa_backend::state::AppState;
use kasa_backend::{build_router, db};
use tracing_subscriber::EnvFilter;

#[tokio::main]
async fn main() -> ExitCode {
    dotenvy::dotenv().ok();

    let env_filter = EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| EnvFilter::new("info,kasa_backend=debug"));
    tracing_subscriber::fmt().with_env_filter(env_filter).init();

    if let Err(err) = run().await {
        tracing::error!(error = %err, "server failed to start or crashed");
        return ExitCode::FAILURE;
    }

    ExitCode::SUCCESS
}

async fn run() -> Result<(), Box<dyn std::error::Error>> {
    let config = Config::from_env()?;
    tracing::info!(
        app_env = %config.app_env,
        bind_addr = %config.bind_addr,
        dev_auth_bypass = config.dev_auth_bypass,
        pluang_scopes = %config.pluang_scopes,
        "configuration loaded"
    );

    let pool = db::create_pool(&config.database_url).await?;
    db::run_migrations(&pool).await?;
    tracing::info!("database migrations applied");

    let bind_addr = config.bind_addr.clone();
    let state = AppState::new(pool, config)?;
    let app = build_router(state);

    let listener = tokio::net::TcpListener::bind(&bind_addr).await?;
    tracing::info!(addr = %bind_addr, "kasa_backend listening");
    axum::serve(listener, app).await?;

    Ok(())
}
