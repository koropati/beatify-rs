//! Pengaturan situs yang diatur admin. Saat ini: buka/tutup pendaftaran akun
//! (default tertutup).

use axum::{Json, extract::State};
use serde::{Deserialize, Serialize};

use crate::{ApiResult, AppState, JsonIn, auth::CurrentUser};

#[derive(Serialize, Deserialize)]
pub struct Settings {
    registration_open: bool,
}

pub async fn registration_open(s: &AppState) -> ApiResult<bool> {
    let v: Option<String> =
        sqlx::query_scalar("SELECT value FROM settings WHERE key = 'registration_open'")
            .fetch_optional(&s.db)
            .await?;
    Ok(v.as_deref() == Some("true"))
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
    sqlx::query(
        "INSERT INTO settings (key, value) VALUES ('registration_open', $1)
         ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value",
    )
    .bind(req.registration_open.to_string())
    .execute(&s.db)
    .await?;
    get(State(s)).await
}
