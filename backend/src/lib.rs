//! Beatify API: port Rust dari backend FastAPI (kontrak JSON sama, dipakai flutter_app apa adanya).

mod ai;
pub use ai::auto_tick as ai_auto_tick;
pub mod auth;
mod books;
mod captcha;
mod mcp;
mod media;
mod recommend;
mod settings;
mod songs;
mod users;

use std::{path::PathBuf, sync::Arc, time::Duration};

use axum::{
    Json, Router,
    extract::{
        DefaultBodyLimit, FromRequest, Path, Request, State,
        rejection::{FormRejection, JsonRejection},
    },
    http::{HeaderValue, StatusCode, header},
    response::{IntoResponse, Response},
    routing::{delete, get, post, put},
};
use serde::Serialize;
use serde_json::json;
use sqlx::{FromRow, PgPool, postgres::PgPoolOptions};
use tower_http::{cors::CorsLayer, set_header::SetResponseHeaderLayer};

pub struct Config {
    pub secret: String,
    /// Origin publik tanpa garis miring akhir, dipakai untuk URL media absolut.
    pub base_url: String,
    pub media_dir: PathBuf,
    /// Mode demo: token reset dikembalikan di respons. Produksi: false (token hanya ke log).
    pub reset_token_in_response: bool,
    /// Ganti host semua provider AI (proxy/gateway; dipakai test). None = host resmi.
    pub ai_base_url: Option<String>,
}

impl Config {
    pub fn from_env() -> anyhow::Result<Self> {
        let secret = std::env::var("SECRET_KEY").unwrap_or_default();
        anyhow::ensure!(
            secret.len() >= 32,
            "SECRET_KEY wajib diisi (minimal 32 karakter)"
        );
        let var = |k: &str, d: &str| std::env::var(k).unwrap_or_else(|_| d.to_string());
        Ok(Self {
            secret,
            base_url: var("PUBLIC_BASE_URL", "http://localhost:8000")
                .trim_end_matches('/')
                .to_string(),
            media_dir: var("MEDIA_DIR", "media").into(),
            reset_token_in_response: var("RESET_TOKEN_IN_RESPONSE", "false") == "true",
            ai_base_url: Some(var("AI_BASE_URL", "")).filter(|u| !u.is_empty()),
        })
    }
}

#[derive(Clone)]
pub struct AppState {
    pub db: PgPool,
    pub cfg: Arc<Config>,
}

impl AppState {
    pub(crate) fn media_url(&self, file: &str) -> String {
        format!("{}/api/image/{file}", self.cfg.base_url)
    }
}

pub async fn connect(url: &str) -> anyhow::Result<PgPool> {
    let db = PgPoolOptions::new()
        .max_connections(10)
        .acquire_timeout(Duration::from_secs(5))
        .connect(url)
        .await?;
    // ignore_missing: binary lama tetap bisa start setelah rollback walau migrasi baru sudah jalan.
    sqlx::migrate!().set_ignore_missing(true).run(&db).await?;
    Ok(db)
}

// ---------- Error: selalu {"detail": "..."} seperti FastAPI ----------

#[derive(Debug)]
pub struct ApiError(pub StatusCode, pub String);
pub type ApiResult<T> = Result<T, ApiError>;

pub fn err(status: StatusCode, msg: impl Into<String>) -> ApiError {
    ApiError(status, msg.into())
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let mut res = (self.0, Json(json!({ "detail": self.1 }))).into_response();
        if self.0 == StatusCode::UNAUTHORIZED {
            res.headers_mut()
                .insert(header::WWW_AUTHENTICATE, HeaderValue::from_static("Bearer"));
        }
        res
    }
}

impl From<sqlx::Error> for ApiError {
    fn from(e: sqlx::Error) -> Self {
        tracing::error!("database: {e}");
        err(StatusCode::INTERNAL_SERVER_ERROR, "Internal server error")
    }
}

impl From<JsonRejection> for ApiError {
    fn from(e: JsonRejection) -> Self {
        err(StatusCode::UNPROCESSABLE_ENTITY, e.body_text())
    }
}

impl From<FormRejection> for ApiError {
    fn from(e: FormRejection) -> Self {
        err(StatusCode::UNPROCESSABLE_ENTITY, e.body_text())
    }
}

/// Body JSON masuk; error parse jadi 422 {"detail"}.
#[derive(FromRequest)]
#[from_request(via(axum::Json), rejection(ApiError))]
pub struct JsonIn<T>(pub T);

/// Body form-urlencoded masuk (login OAuth2).
#[derive(FromRequest)]
#[from_request(via(axum::Form), rejection(ApiError))]
pub struct FormIn<T>(pub T);

pub fn validate_email(email: &str) -> ApiResult<()> {
    let ok = match email.split_once('@') {
        Some((user, domain)) => {
            !user.is_empty()
                && domain.contains('.')
                && !domain.starts_with('.')
                && !domain.ends_with('.')
                && !email.chars().any(char::is_whitespace)
        }
        None => false,
    };
    ok.then_some(())
        .ok_or_else(|| err(StatusCode::UNPROCESSABLE_ENTITY, "Invalid email address"))
}

// ---------- Model ----------

#[derive(FromRow)]
pub struct User {
    pub id: i64,
    pub email: String,
    pub username: String,
    pub hashed_password: String,
    pub profile_picture: Option<String>,
    pub role: String,
    pub is_verified: bool,
    pub reset_token: Option<String>,
    pub reset_token_expiry: Option<i64>,
}

#[derive(Serialize)]
pub struct UserOut {
    id: i64,
    email: String,
    username: String,
    profile_picture_url: Option<String>,
    role: String,
    is_verified: bool,
}

impl AppState {
    fn user_out(&self, u: User) -> UserOut {
        UserOut {
            profile_picture_url: u.profile_picture.as_deref().map(|p| self.media_url(p)),
            id: u.id,
            email: u.email,
            username: u.username,
            role: u.role,
            is_verified: u.is_verified,
        }
    }
}

#[derive(Serialize)]
pub struct Message {
    message: &'static str,
    token: Option<String>,
}

fn message(message: &'static str) -> Json<Message> {
    Json(Message {
        message,
        token: None,
    })
}

// ---------- Router ----------

pub fn app(state: AppState) -> Router {
    Router::new()
        .route(
            "/",
            get(|| async { Json(json!({ "message": "Welcome to Beatify API v2" })) }),
        )
        .route("/api/image/{filename}", get(image))
        .route("/api/auth/register", post(auth::register))
        .route("/api/auth/captcha", get(captcha::new))
        .route("/api/settings", get(settings::get))
        .route("/api/admin/settings", put(settings::update))
        .route("/api/admin/ai", get(ai::get).put(ai::update))
        .route("/api/admin/ai/analyze", post(ai::analyze))
        .route("/api/admin/ai/schedule", put(ai::schedule))
        .route("/api/admin/ai/users", get(ai::users))
        .route("/api/admin/ai/users/{id}/analyze", post(ai::analyze_user))
        .route("/api/auth/login", post(auth::login))
        .route("/api/auth/forgot-password", post(auth::forgot_password))
        .route("/api/auth/reset-password", post(auth::reset_password))
        .route("/api/users/me", get(users::me).put(users::update_me))
        .route("/api/users/me/password", put(users::change_password))
        .route("/api/users/me/picture", post(users::upload_picture))
        .route(
            "/api/users/me/mcp-token",
            post(users::create_mcp_token).delete(users::delete_mcp_token),
        )
        .route("/mcp", post(mcp::handle))
        .route("/api/admin/users", get(users::list).post(users::create))
        .route("/api/admin/users/unverified", get(users::unverified))
        .route("/api/admin/users/{id}", put(users::admin_update))
        .route("/api/admin/users/{id}/verify", put(users::verify))
        .route(
            "/api/admin/users/{id}/picture",
            post(users::admin_upload_picture),
        )
        .route("/api/songs", get(songs::list))
        .route("/api/albums", get(songs::albums))
        .route("/api/albums/songs", get(songs::album_songs))
        .route("/api/artists", get(songs::artists))
        .route("/api/artists/songs", get(songs::artist_songs))
        .route("/api/artists/info", get(songs::artist_info))
        .route("/api/admin/artists", put(songs::admin_update_artist))
        .route("/api/genres", get(songs::genres))
        .route("/api/songs/stream/{id}", get(songs::stream))
        .route("/api/songs/upload", post(songs::upload))
        .route("/api/songs/{id}/play", post(recommend::record_play))
        .route("/api/me/home", get(recommend::home))
        .route(
            "/api/playlists",
            get(songs::playlists).post(songs::create_playlist),
        )
        .route(
            "/api/playlists/{id}",
            put(songs::rename_playlist).delete(songs::delete_playlist),
        )
        .route(
            "/api/playlists/{playlist_id}/songs/{song_id}",
            post(songs::add_to_playlist).delete(songs::remove_from_playlist),
        )
        .route("/api/me/liked", get(songs::liked))
        .route(
            "/api/songs/{id}/like",
            put(songs::like).delete(songs::unlike),
        )
        .route("/api/books", get(books::list))
        .route("/api/books/upload", post(books::upload))
        .route("/api/books/file/{id}", get(books::file))
        .route("/api/books/{id}", delete(books::delete))
        .route("/api/admin/songs", get(songs::admin_list))
        .route(
            "/api/admin/songs/{id}",
            put(songs::admin_update).delete(songs::admin_delete),
        )
        // Batas upload lagu; Cloudflare (gratis) sendiri membatasi 100 MB per request.
        .layer(DefaultBodyLimit::max(100 * 1024 * 1024))
        .layer(CorsLayer::permissive())
        .layer(SetResponseHeaderLayer::overriding(
            header::X_CONTENT_TYPE_OPTIONS,
            HeaderValue::from_static("nosniff"),
        ))
        .with_state(state)
}

async fn image(
    State(s): State<AppState>,
    Path(filename): Path<String>,
    req: Request,
) -> ApiResult<Response> {
    let safe =
        !filename.is_empty() && !filename.starts_with('.') && !filename.contains(['/', '\\']);
    let not_found = || err(StatusCode::NOT_FOUND, "Image file not found on server");
    if !safe {
        return Err(not_found());
    }
    media::serve_file(req, s.cfg.media_dir.join(filename))
        .await
        .ok_or_else(not_found)
}

/// Buat admin awal bila belum ada admin. Mengembalikan false bila dilewati.
pub async fn create_admin(
    db: &PgPool,
    username: &str,
    email: &str,
    password: &str,
) -> anyhow::Result<bool> {
    let exists: Option<i64> =
        sqlx::query_scalar("SELECT id FROM users WHERE role = 'admin' LIMIT 1")
            .fetch_optional(db)
            .await?;
    if exists.is_some() {
        return Ok(false);
    }
    sqlx::query("INSERT INTO users (email, username, hashed_password, role, is_verified) VALUES ($1, $2, $3, 'admin', TRUE)")
        .bind(email)
        .bind(username)
        .bind(auth::hash_password(password.to_string()).await)
        .execute(db)
        .await?;
    Ok(true)
}

/// Ganti sandi user (perintah CLI `reset-password`). false bila user tidak ada.
pub async fn reset_password(db: &PgPool, username: &str, password: &str) -> anyhow::Result<bool> {
    let done = sqlx::query("UPDATE users SET hashed_password = $1 WHERE username = $2")
        .bind(auth::hash_password(password.to_string()).await)
        .bind(username)
        .execute(db)
        .await?;
    Ok(done.rows_affected() == 1)
}
