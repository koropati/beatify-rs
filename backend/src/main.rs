use std::sync::Arc;

use anyhow::Context;
use beatify::{AppState, Config};

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    use std::io::IsTerminal;
    // Tanpa warna ANSI saat ditulis ke journald.
    tracing_subscriber::fmt()
        .with_target(false)
        .with_ansi(std::io::stdout().is_terminal())
        .init();
    let env = |k: &str, d: &str| std::env::var(k).unwrap_or_else(|_| d.to_string());
    let db = beatify::connect(&env("DATABASE_URL", "postgres://beatify@localhost/beatify")).await?;

    match std::env::args().nth(1).as_deref() {
        // Dipakai installer: buat admin awal dari env bila belum ada admin.
        Some("create-admin") => {
            let need = |k: &str| std::env::var(k).with_context(|| format!("{k} wajib diisi"));
            let created = beatify::create_admin(
                &db,
                &need("ADMIN_USERNAME")?,
                &need("ADMIN_EMAIL")?,
                &need("ADMIN_PASSWORD")?,
            )
            .await?;
            println!(
                "{}",
                if created {
                    "Admin dibuat."
                } else {
                    "Admin sudah ada, dilewati."
                }
            );
        }
        None | Some("serve") => {
            let cfg = Config::from_env()?;
            std::fs::create_dir_all(&cfg.media_dir).context("MEDIA_DIR tidak bisa dibuat")?;
            let bind = env("BIND", "127.0.0.1:8000");
            let listener = tokio::net::TcpListener::bind(&bind).await?;
            tracing::info!("Beatify API di http://{bind}");
            let app = beatify::app(AppState {
                db,
                cfg: Arc::new(cfg),
            });
            axum::serve(listener, app)
                .with_graceful_shutdown(shutdown())
                .await?;
        }
        Some(other) => {
            anyhow::bail!("perintah tidak dikenal: {other} (pakai: serve | create-admin)")
        }
    }
    Ok(())
}

async fn shutdown() {
    let mut term =
        tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()).unwrap();
    tokio::select! {
        _ = tokio::signal::ctrl_c() => {}
        _ = term.recv() => {}
    }
}
