//! Pengaturan situs yang diatur admin. Saat ini: buka/tutup pendaftaran akun
//! (default tertutup).

use axum::{Json, extract::State};
use serde::{Deserialize, Serialize};

use crate::{ApiResult, AppState, JsonIn, auth::CurrentUser};

#[derive(Serialize, Deserialize)]
pub struct Settings {
    registration_open: bool,
}

pub async fn read(s: &AppState, key: &str) -> ApiResult<Option<String>> {
    Ok(
        sqlx::query_scalar("SELECT value FROM settings WHERE key = $1")
            .bind(key)
            .fetch_optional(&s.db)
            .await?,
    )
}

pub async fn write(s: &AppState, key: &str, value: &str) -> ApiResult<()> {
    sqlx::query(
        "INSERT INTO settings (key, value) VALUES ($1, $2)
         ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value",
    )
    .bind(key)
    .bind(value)
    .execute(&s.db)
    .await?;
    Ok(())
}

pub async fn registration_open(s: &AppState) -> ApiResult<bool> {
    Ok(read(s, "registration_open").await?.as_deref() == Some("true"))
}

/// Publik: dipakai halaman login untuk menampilkan tombol daftar atau tidak.
pub async fn get(State(s): State<AppState>) -> ApiResult<Json<Settings>> {
    Ok(Json(Settings {
        registration_open: registration_open(&s).await?,
    }))
}

pub async fn update(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    JsonIn(req): JsonIn<Settings>,
) -> ApiResult<Json<Settings>> {
    admin.require_admin()?;
    write(&s, "registration_open", &req.registration_open.to_string()).await?;
    get(State(s)).await
}
