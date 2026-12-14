use axum::{
    Json,
    extract::{FromRequest, FromRequestParts, Multipart, Request, State},
    http::{StatusCode, header, request::Parts},
};
use jsonwebtoken::{Algorithm, DecodingKey, EncodingKey, Header, Validation};
use serde::{Deserialize, Serialize};

use crate::{
    ApiError, ApiResult, AppState, FormIn, JsonIn, Message, User, UserOut, err, message,
    validate_email,
};

pub const TOKEN_TTL_SECS: u64 = 60 * 60 * 24 * 7; // 7 hari
const RESET_TTL_SECS: i64 = 15 * 60;

pub fn now() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs() as i64
}

// bcrypt hanya memakai 72 byte pertama; potong eksplisit. Dijalankan di thread blocking (CPU berat).
fn first_72(p: &str) -> Vec<u8> {
    p.as_bytes()[..p.len().min(72)].to_vec()
}

pub async fn hash_password(p: String) -> String {
    tokio::task::spawn_blocking(move || bcrypt::hash(first_72(&p), bcrypt::DEFAULT_COST).unwrap())
        .await
        .unwrap()
}

pub async fn verify_password(p: String, hash: String) -> bool {
    tokio::task::spawn_blocking(move || bcrypt::verify(first_72(&p), &hash).unwrap_or(false))
        .await
        .unwrap()
}

#[derive(Serialize, Deserialize)]
pub struct Claims {
    pub sub: String,
    pub exp: u64,
}

pub fn create_token(secret: &str, username: &str) -> String {
    let claims = Claims {
        sub: username.to_string(),
        exp: now() as u64 + TOKEN_TTL_SECS,
    };
    jsonwebtoken::encode(
        &Header::default(),
        &claims,
        &EncodingKey::from_secret(secret.as_bytes()).unwrap(),
    )
    .unwrap()
}

/// Awalan token MCP (bukan JWT); token disimpan sebagai SHA-256 hex.
pub const MCP_PREFIX: &str = "bfy_";

pub fn sha256_hex(v: &str) -> String {
    use sha2::Digest;
    sha2::Sha256::digest(v.as_bytes())
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

fn unauthorized(msg: &str) -> ApiError {
    err(StatusCode::UNAUTHORIZED, msg)
}

/// User yang login (Bearer JWT, `sub` = username).
pub struct CurrentUser(pub User);

impl FromRequestParts<AppState> for CurrentUser {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, s: &AppState) -> ApiResult<Self> {
        let token = parts
            .headers
            .get(header::AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
            .and_then(|v| v.strip_prefix("Bearer "))
            .ok_or_else(|| unauthorized("Not authenticated"))?;
        let invalid = || unauthorized("Could not validate credentials");
        if token.starts_with(MCP_PREFIX) {
            let user = sqlx::query_as::<_, User>(
                "SELECT u.* FROM users u JOIN mcp_tokens t ON t.user_id = u.id WHERE t.token_hash = $1",
            )
            .bind(sha256_hex(token))
            .fetch_optional(&s.db)
            .await?
            .ok_or_else(invalid)?;
            return Ok(Self(user));
        }
        let key =
            DecodingKey::from_secret(s.cfg.secret.as_bytes()).expect("kunci HMAC selalu valid");
        let data = jsonwebtoken::decode::<Claims>(token, &key, &Validation::new(Algorithm::HS256))
            .map_err(|_| invalid())?;
        let user = sqlx::query_as::<_, User>("SELECT * FROM users WHERE username = $1")
            .bind(&data.claims.sub)
            .fetch_optional(&s.db)
            .await?
            .ok_or_else(invalid)?;
        Ok(Self(user))
    }
}

impl User {
    pub fn require_admin(&self) -> ApiResult<()> {
        (self.role == "admin").then_some(()).ok_or_else(|| {
            err(
                StatusCode::FORBIDDEN,
                "The user doesn't have enough privileges",
            )
        })
    }

    pub fn require_verified(&self) -> ApiResult<()> {
        (self.role == "admin" || self.is_verified)
            .then_some(())
            .ok_or_else(|| {
                err(
                    StatusCode::FORBIDDEN,
                    "User is not verified to upload songs. Wait for admin approval.",
                )
            })
    }
}

pub async fn taken(s: &AppState, column: &str, value: &str, except_id: i64) -> ApiResult<bool> {
    let sql = match column {
        "email" => "SELECT EXISTS(SELECT 1 FROM users WHERE email = $1 AND id != $2)",
        _ => "SELECT EXISTS(SELECT 1 FROM users WHERE username = $1 AND id != $2)",
    };
    Ok(sqlx::query_scalar(sql)
        .bind(value)
        .bind(except_id)
        .fetch_one(&s.db)
        .await?)
}

pub async fn ensure_free(
    s: &AppState,
    email: Option<&str>,
    username: Option<&str>,
    except_id: i64,
) -> ApiResult<()> {
    if let Some(e) = email
        && taken(s, "email", e, except_id).await?
    {
        return Err(err(StatusCode::BAD_REQUEST, "Email already registered"));
    }
    if let Some(u) = username
        && taken(s, "username", u, except_id).await?
    {
        return Err(err(StatusCode::BAD_REQUEST, "Username already taken"));
    }
    Ok(())
}

pub async fn find_user(s: &AppState, id: i64) -> ApiResult<User> {
    sqlx::query_as("SELECT * FROM users WHERE id = $1")
        .bind(id)
        .fetch_optional(&s.db)
        .await?
        .ok_or_else(|| err(StatusCode::NOT_FOUND, "User not found"))
}

#[derive(Deserialize)]
pub struct Register {
    email: String,
    username: String,
    password: String,
}

pub async fn register(
    State(s): State<AppState>,
    JsonIn(req): JsonIn<Register>,
) -> ApiResult<Json<UserOut>> {
    // User pertama otomatis admin + terverifikasi (installer membuat admin lebih dulu).
    let first: bool = sqlx::query_scalar("SELECT NOT EXISTS(SELECT 1 FROM users)")
        .fetch_one(&s.db)
        .await?;
    // Setelah ada user, pendaftaran mandiri hanya bila admin membukanya.
    if !first && !crate::settings::registration_open(&s).await? {
        return Err(err(StatusCode::FORBIDDEN, "Registration is closed"));
    }
    validate_email(&req.email)?;
    ensure_free(&s, Some(&req.email), Some(&req.username), 0).await?;
    let id: i64 = sqlx::query_scalar(
        "INSERT INTO users (email, username, hashed_password, role, is_verified) VALUES ($1, $2, $3, $4, $5) RETURNING id",
    )
    .bind(&req.email)
    .bind(&req.username)
    .bind(hash_password(req.password).await)
    .bind(if first { "admin" } else { "user" })
    .bind(first)
    .fetch_one(&s.db)
    .await?;
    Ok(Json(s.user_out(find_user(&s, id).await?)))
}

#[derive(Deserialize)]
pub struct Login {
    username: String,
    password: String,
    captcha_id: Option<String>,
    captcha_answer: Option<String>,
}

#[derive(Serialize)]
pub struct Token {
    access_token: String,
    token_type: &'static str,
}

/// Seperti OAuth2PasswordRequestForm FastAPI: terima urlencoded maupun multipart
/// (app Flutter mengirim `FormData` = multipart).
async fn login_form(s: &AppState, req: Request) -> ApiResult<Login> {
    let multipart = req
        .headers()
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| v.starts_with("multipart/form-data"));
    if !multipart {
        return Ok(FormIn::<Login>::from_request(req, s).await?.0);
    }
    let mp = Multipart::from_request(req, s)
        .await
        .map_err(|e| err(e.status(), e.body_text()))?;
    let mut parts = crate::media::read_multipart(mp).await?;
    let mut optional = |k| parts.remove(k).map(crate::media::text).transpose();
    Ok(Login {
        captcha_id: optional("captcha_id")?,
        captcha_answer: optional("captcha_answer")?,
        username: crate::media::text(crate::media::required(&mut parts, "username")?)?,
        password: crate::media::text(crate::media::required(&mut parts, "password")?)?,
    })
}

pub async fn login(State(s): State<AppState>, req: Request) -> ApiResult<Json<Token>> {
    let req = login_form(&s, req).await?;
    // Captcha dicek lebih dulu (sekali pakai) supaya tebakan password massal butuh
    // menjawab captcha baru tiap percobaan.
    let (Some(id), Some(answer)) = (&req.captcha_id, &req.captcha_answer) else {
        return Err(err(StatusCode::BAD_REQUEST, "Captcha is required"));
    };
    if !crate::captcha::verify(&s, id, answer).await? {
        return Err(err(StatusCode::BAD_REQUEST, "Invalid or expired captcha"));
    }
    let user: Option<User> = sqlx::query_as("SELECT * FROM users WHERE username = $1")
        .bind(&req.username)
        .fetch_optional(&s.db)
        .await?;
    // Tetap jalankan bcrypt walau user tidak ada, supaya waktu respons tidak membocorkan username.
    let hash = user
        .as_ref()
        .map_or_else(|| DUMMY_HASH.clone(), |u| u.hashed_password.clone());
    let ok = verify_password(req.password, hash).await;
    match user {
        Some(u) if ok => Ok(Json(Token {
            access_token: create_token(&s.cfg.secret, &u.username),
            token_type: "bearer",
        })),
        _ => Err(unauthorized("Incorrect username or password")),
    }
}

static DUMMY_HASH: std::sync::LazyLock<String> =
    std::sync::LazyLock::new(|| bcrypt::hash("dummy", bcrypt::DEFAULT_COST).unwrap());

#[derive(Deserialize)]
pub struct ForgotPassword {
    email: String,
}

pub async fn forgot_password(
    State(s): State<AppState>,
    JsonIn(req): JsonIn<ForgotPassword>,
) -> ApiResult<Json<Message>> {
    validate_email(&req.email)?;
    let generic = "If this email exists, a reset token has been sent.";
    let user: Option<User> = sqlx::query_as("SELECT * FROM users WHERE email = $1")
        .bind(&req.email)
        .fetch_optional(&s.db)
        .await?;
    let Some(user) = user else {
        return Ok(message(generic));
    };

    // Demo: 6 digit (diisi otomatis oleh app). Produksi: 64 bit acak agar tak bisa ditebak beruntun.
    let token = if s.cfg.reset_token_in_response {
        format!("{:06}", rand::random_range(0..1_000_000u32))
    } else {
        format!("{:016x}", rand::random::<u64>())
    };
    sqlx::query("UPDATE users SET reset_token = $1, reset_token_expiry = $2 WHERE id = $3")
        .bind(&token)
        .bind(now() + RESET_TTL_SECS)
        .bind(user.id)
        .execute(&s.db)
        .await?;
    if s.cfg.reset_token_in_response {
        return Ok(Json(Message {
            message: "Reset token generated. Check your email.",
            token: Some(token),
        }));
    }
    // ponytail: belum ada pengiriman email; admin meneruskan token dari journal. Tambah SMTP bila user banyak.
    tracing::info!(user_id = user.id, %token, "password reset token");
    Ok(message(generic))
}

#[derive(Deserialize)]
pub struct ResetPassword {
    token: String,
    new_password: String,
}

pub async fn reset_password(
    State(s): State<AppState>,
    JsonIn(req): JsonIn<ResetPassword>,
) -> ApiResult<Json<Message>> {
    let user: Option<User> = sqlx::query_as("SELECT * FROM users WHERE reset_token = $1")
        .bind(&req.token)
        .fetch_optional(&s.db)
        .await?;
    let Some((user, expiry)) = user.and_then(|u| u.reset_token_expiry.map(|e| (u, e))) else {
        return Err(err(StatusCode::BAD_REQUEST, "Invalid or expired token"));
    };
    if expiry < now() {
        return Err(err(StatusCode::BAD_REQUEST, "Token has expired"));
    }
    sqlx::query("UPDATE users SET hashed_password = $1, reset_token = NULL, reset_token_expiry = NULL WHERE id = $2")
        .bind(hash_password(req.new_password).await)
        .bind(user.id)
        .execute(&s.db)
        .await?;
    Ok(message("Password reset successfully"))
}
