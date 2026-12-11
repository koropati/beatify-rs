use std::sync::Arc;

use anyhow::Context;
use beatify::{AppState, Config};

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    use std::io::IsTerminal;
    // Tanpa warna ANSI saat ditulis ke journald.
    tracing_subscriber::fmt()
        .with_target(false)
        .with_ansi(std::io::stderr().is_terminal())
        // Log ke stderr: stdout perintah CLI (create-admin dsb.) dibaca installer.
        .with_writer(std::io::stderr)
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
        // Pemulihan akses: ganti sandi user yang sudah ada.
        Some("reset-password") => {
            let need = |k: &str| std::env::var(k).with_context(|| format!("{k} wajib diisi"));
            let changed =
                beatify::reset_password(&db, &need("ADMIN_USERNAME")?, &need("ADMIN_PASSWORD")?)
                    .await?;
            anyhow::ensure!(changed, "user tidak ditemukan");
            println!("Sandi diganti.");
        }
        None | Some("serve") => {
            let cfg = Config::from_env()?;
            std::fs::create_dir_all(&cfg.media_dir).context("MEDIA_DIR tidak bisa dibuat")?;
            let bind = env("BIND", "127.0.0.1:8000");
            let listener = tokio::net::TcpListener::bind(&bind).await?;
            tracing::info!("Beatify API di http://{bind}");
            let state = AppState {
                db,
                cfg: Arc::new(cfg),
            };
            // Personalisasi AI otomatis (jadwal diatur admin); cek tiap 10 menit.
            let ticker = state.clone();
            tokio::spawn(async move {
                loop {
                    tokio::time::sleep(std::time::Duration::from_secs(600)).await;
                    match beatify::ai_auto_tick(&ticker).await {
                        Ok(0) => {}
                        Ok(n) => tracing::info!("personalisasi AI otomatis: {n} user"),
                        Err(e) => tracing::warn!("personalisasi AI otomatis: {}", e.1),
                    }
                }
            });
            let app = beatify::app(state);
            axum::serve(listener, app)
                .with_graceful_shutdown(shutdown())
                .await?;
        }
        Some(other) => {
            anyhow::bail!(
                "perintah tidak dikenal: {other} (pakai: serve | create-admin | reset-password)"
            )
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
