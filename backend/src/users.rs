use axum::{
    Json,
    extract::{Multipart, Path, State},
    http::StatusCode,
};
use serde::{Deserialize, Serialize};

use crate::{
    ApiResult, AppState, JsonIn, Message, User, UserOut,
    auth::{
        CurrentUser, MCP_PREFIX, ensure_free, find_user, hash_password, now, sha256_hex,
        verify_password,
    },
    err, media, message, validate_email,
};

pub async fn me(State(s): State<AppState>, CurrentUser(u): CurrentUser) -> Json<UserOut> {
    Json(s.user_out(u))
}

#[derive(Deserialize)]
pub struct UpdateProfile {
    username: String,
    email: Option<String>,
}

pub async fn update_me(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    JsonIn(req): JsonIn<UpdateProfile>,
) -> ApiResult<Json<UserOut>> {
    let email = req.email.filter(|e| *e != u.email);
    if let Some(e) = &email {
        validate_email(e)?;
    }
    ensure_free(&s, None, Some(&req.username), u.id).await?;
    ensure_free(&s, email.as_deref(), None, u.id).await?;
    sqlx::query("UPDATE users SET username = $1, email = COALESCE($2, email) WHERE id = $3")
        .bind(&req.username)
        .bind(email)
        .bind(u.id)
        .execute(&s.db)
        .await?;
    Ok(Json(s.user_out(find_user(&s, u.id).await?)))
}

#[derive(Deserialize)]
pub struct ChangePassword {
    current_password: String,
    new_password: String,
}

pub async fn change_password(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    JsonIn(req): JsonIn<ChangePassword>,
) -> ApiResult<Json<Message>> {
    if !verify_password(req.current_password, u.hashed_password).await {
        return Err(err(
            StatusCode::BAD_REQUEST,
            "Current password is incorrect",
        ));
    }
    sqlx::query("UPDATE users SET hashed_password = $1 WHERE id = $2")
        .bind(hash_password(req.new_password).await)
        .bind(u.id)
        .execute(&s.db)
        .await?;
    Ok(message("Password changed successfully"))
}

pub async fn upload_picture(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    mp: Multipart,
) -> ApiResult<Json<UserOut>> {
    save_picture(&s, u, mp).await
}

/// Admin mengganti foto profil user lain.
pub async fn admin_upload_picture(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    Path(id): Path<i64>,
    mp: Multipart,
) -> ApiResult<Json<UserOut>> {
    admin.require_admin()?;
    let user = find_user(&s, id).await?;
    save_picture(&s, user, mp).await
}

async fn save_picture(s: &AppState, u: User, mp: Multipart) -> ApiResult<Json<UserOut>> {
    let mut parts = media::read_multipart(mp).await?;
    let file = media::required(&mut parts, "file")?;
    let name = media::save_image(&s.cfg.media_dir, file, "profile", 1024).await?;
    sqlx::query("UPDATE users SET profile_picture = $1 WHERE id = $2")
        .bind(&name)
        .bind(u.id)
        .execute(&s.db)
        .await?;
    // Hapus foto lama agar avatar tidak menumpuk di disk.
    media::remove(&s.cfg.media_dir, u.profile_picture.as_deref()).await;
    Ok(Json(s.user_out(find_user(s, u.id).await?)))
}

// ---------- Token MCP ----------

#[derive(Serialize)]
pub struct McpToken {
    token: String,
}

/// Buat token MCP baru (token lama tidak berlaku). Token hanya ditampilkan sekali.
pub async fn create_mcp_token(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
) -> ApiResult<Json<McpToken>> {
    let random: String = rand::random::<[u8; 32]>()
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    let token = format!("{MCP_PREFIX}{random}");
    sqlx::query(
        "INSERT INTO mcp_tokens (user_id, token_hash, created_at) VALUES ($1, $2, $3)
         ON CONFLICT (user_id) DO UPDATE SET token_hash = $2, created_at = $3",
    )
    .bind(u.id)
    .bind(sha256_hex(&token))
    .bind(now())
    .execute(&s.db)
    .await?;
    Ok(Json(McpToken { token }))
}

pub async fn delete_mcp_token(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
) -> ApiResult<Json<Message>> {
    sqlx::query("DELETE FROM mcp_tokens WHERE user_id = $1")
        .bind(u.id)
        .execute(&s.db)
        .await?;
    Ok(message("MCP token revoked"))
}

// ---------- Admin ----------

async fn users_where(
    s: &AppState,
    admin: &User,
    unverified_only: bool,
) -> ApiResult<Json<Vec<UserOut>>> {
    admin.require_admin()?;
    let users: Vec<User> =
        sqlx::query_as("SELECT * FROM users WHERE (NOT $1 OR NOT is_verified) ORDER BY id")
            .bind(unverified_only)
            .fetch_all(&s.db)
            .await?;
    Ok(Json(users.into_iter().map(|u| s.user_out(u)).collect()))
}

pub async fn list(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
) -> ApiResult<Json<Vec<UserOut>>> {
    users_where(&s, &admin, false).await
}

pub async fn unverified(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
) -> ApiResult<Json<Vec<UserOut>>> {
    users_where(&s, &admin, true).await
}

pub async fn verify(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<UserOut>> {
    admin.require_admin()?;
    if find_user(&s, id).await?.is_verified {
        return Err(err(StatusCode::BAD_REQUEST, "User is already verified"));
    }
    sqlx::query("UPDATE users SET is_verified = TRUE WHERE id = $1")
        .bind(id)
        .execute(&s.db)
        .await?;
    Ok(Json(s.user_out(find_user(&s, id).await?)))
}

fn check_role(role: Option<&str>) -> ApiResult<()> {
    if role.is_some_and(|r| r != "user" && r != "admin") {
        return Err(err(StatusCode::BAD_REQUEST, "Invalid role"));
    }
    Ok(())
}

#[derive(Deserialize)]
pub struct AdminCreateUser {
    username: String,
    email: String,
    password: String,
    role: Option<String>,
    is_verified: Option<bool>,
}

/// Admin membuat akun langsung (default: role user, sudah terverifikasi).
pub async fn create(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    JsonIn(req): JsonIn<AdminCreateUser>,
) -> ApiResult<Json<UserOut>> {
    admin.require_admin()?;
    if req.username.trim().is_empty() {
        return Err(err(StatusCode::BAD_REQUEST, "Username is required"));
    }
    if req.password.chars().count() < 6 {
        return Err(err(
            StatusCode::BAD_REQUEST,
            "Password must be at least 6 characters",
        ));
    }
    validate_email(&req.email)?;
    check_role(req.role.as_deref())?;
    ensure_free(&s, Some(&req.email), Some(&req.username), 0).await?;
    let id: i64 = sqlx::query_scalar(
        "INSERT INTO users (email, username, hashed_password, role, is_verified) VALUES ($1, $2, $3, $4, $5) RETURNING id",
    )
    .bind(&req.email)
    .bind(req.username.trim())
    .bind(hash_password(req.password).await)
    .bind(req.role.as_deref().unwrap_or("user"))
    .bind(req.is_verified.unwrap_or(true))
    .fetch_one(&s.db)
    .await?;
    Ok(Json(s.user_out(find_user(&s, id).await?)))
}

#[derive(Deserialize)]
pub struct AdminUpdateUser {
    username: Option<String>,
    email: Option<String>,
    role: Option<String>,
    is_verified: Option<bool>,
}

pub async fn admin_update(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    Path(id): Path<i64>,
    JsonIn(req): JsonIn<AdminUpdateUser>,
) -> ApiResult<Json<UserOut>> {
    admin.require_admin()?;
    let user = find_user(&s, id).await?;
    // String kosong = tidak diubah (sama seperti versi Python).
    let username = req
        .username
        .filter(|v| !v.is_empty() && *v != user.username);
    let email = req.email.filter(|v| !v.is_empty() && *v != user.email);
    if let Some(e) = &email {
        validate_email(e)?;
    }
    ensure_free(&s, None, username.as_deref(), id).await?;
    ensure_free(&s, email.as_deref(), None, id).await?;
    check_role(req.role.as_deref())?;
    sqlx::query(
        "UPDATE users SET username = COALESCE($1, username), email = COALESCE($2, email),
         role = COALESCE($3, role), is_verified = COALESCE($4, is_verified) WHERE id = $5",
    )
    .bind(username)
    .bind(email)
    .bind(req.role)
    .bind(req.is_verified)
    .bind(id)
    .execute(&s.db)
    .await?;
    Ok(Json(s.user_out(find_user(&s, id).await?)))
}
