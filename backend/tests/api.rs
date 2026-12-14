//! Test API end-to-end: SQLite in-memory + folder media sementara. Port dari tests/ pytest versi Python.

use std::{collections::HashMap, sync::Arc};

use axum::{
    Router,
    body::Body,
    http::{Request, StatusCode, header},
};
use beatify::{AppState, Config};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use sqlx::PgPool;
use tower::ServiceExt;

const SECRET: &str = "test-secret-key-yang-panjangnya-lebih-dari-32";
const BASE: &str = "https://api.test";

struct T {
    app: Router,
    state: AppState,
    dir: tempfile::TempDir,
}

struct Res {
    status: StatusCode,
    headers: axum::http::HeaderMap,
    body: Vec<u8>,
}

impl Res {
    fn json(&self) -> Value {
        serde_json::from_slice(&self.body).unwrap()
    }
    fn detail(&self) -> String {
        self.json()["detail"].as_str().unwrap().to_string()
    }
}

async fn setup_with(db: PgPool, demo_reset: bool) -> T {
    setup_cfg(db, demo_reset, None).await
}

async fn setup_cfg(db: PgPool, demo_reset: bool, ai_base_url: Option<String>) -> T {
    let dir = tempfile::tempdir().unwrap();
    let cfg = Config {
        secret: SECRET.into(),
        base_url: BASE.into(),
        media_dir: dir.path().join("media"),
        reset_token_in_response: demo_reset,
        ai_base_url,
    };
    // Sebagian besar test mendaftarkan beberapa user: buka pendaftaran
    // (default tertutup; perilaku tertutup diuji di registration_closed_by_default).
    sqlx::query("INSERT INTO settings (key, value) VALUES ('registration_open', 'true')")
        .execute(&db)
        .await
        .unwrap();
    let state = AppState {
        db,
        cfg: Arc::new(cfg),
    };
    T {
        app: beatify::app(state.clone()),
        state,
        dir,
    }
}

async fn setup(db: PgPool) -> T {
    setup_with(db, true).await
}

impl T {
    async fn send(&self, req: Request<Body>) -> Res {
        let res = self.app.clone().oneshot(req).await.unwrap();
        let status = res.status();
        let headers = res.headers().clone();
        let body = res.into_body().collect().await.unwrap().to_bytes().to_vec();
        Res {
            status,
            headers,
            body,
        }
    }

    async fn call(&self, method: &str, uri: &str, auth: Option<&str>, body: Option<Value>) -> Res {
        let mut b = Request::builder().method(method).uri(uri);
        if let Some(t) = auth {
            b = b.header(header::AUTHORIZATION, format!("Bearer {t}"));
        }
        let req = match body {
            Some(v) => b
                .header(header::CONTENT_TYPE, "application/json")
                .body(Body::from(v.to_string())),
            None => b.body(Body::empty()),
        };
        self.send(req.unwrap()).await
    }

    async fn get(&self, uri: &str, auth: Option<&str>) -> Res {
        self.call("GET", uri, auth, None).await
    }

    /// Minta captcha baru; jawabannya dibaca langsung dari database.
    async fn captcha(&self) -> (String, String) {
        let id = self.get("/api/auth/captcha", None).await.json()["captcha_id"]
            .as_str()
            .unwrap()
            .to_string();
        let answer: String = sqlx::query_scalar("SELECT answer FROM captchas WHERE id = $1")
            .bind(&id)
            .fetch_one(&self.state.db)
            .await
            .unwrap();
        (id, answer)
    }

    async fn login_raw(&self, body: String) -> Res {
        let req = Request::post("/api/auth/login")
            .header(header::CONTENT_TYPE, "application/x-www-form-urlencoded")
            .body(Body::from(body))
            .unwrap();
        self.send(req).await
    }

    async fn login(&self, username: &str, password: &str) -> Res {
        let (id, answer) = self.captcha().await;
        self.login_raw(format!(
            "username={username}&password={password}&captcha_id={id}&captcha_answer={answer}"
        ))
        .await
    }

    async fn register(&self, email: &str, username: &str, password: &str) -> Res {
        self.call(
            "POST",
            "/api/auth/register",
            None,
            Some(json!({"email": email, "username": username, "password": password})),
        )
        .await
    }

    async fn user(&self, email: &str, username: &str, password: &str) -> String {
        self.register(email, username, password).await;
        self.login(username, password).await.json()["access_token"]
            .as_str()
            .unwrap()
            .to_string()
    }

    async fn admin(&self) -> String {
        self.user("admin@test.com", "admin", "admin123").await
    }

    /// (admin, user biasa yang belum terverifikasi)
    async fn admin_and_user(&self) -> (String, String) {
        let a = self.admin().await;
        (a, self.user("user@test.com", "user1", "user123").await)
    }

    async fn me(&self, token: &str) -> Value {
        self.get("/api/users/me", Some(token)).await.json()
    }

    async fn multipart(&self, uri: &str, auth: Option<&str>, parts: &[Part<'_>]) -> Res {
        self.multipart_as("POST", uri, auth, parts).await
    }

    async fn multipart_as(
        &self,
        method: &str,
        uri: &str,
        auth: Option<&str>,
        parts: &[Part<'_>],
    ) -> Res {
        let boundary = "XbeatifyX";
        let mut body = Vec::new();
        for p in parts {
            body.extend(
                format!(
                    "--{boundary}\r\nContent-Disposition: form-data; name=\"{}\"",
                    p.name
                )
                .bytes(),
            );
            if let Some(f) = p.file_name {
                body.extend(format!("; filename=\"{f}\"").bytes());
            }
            body.extend(b"\r\n");
            if let Some(ct) = p.content_type {
                body.extend(format!("Content-Type: {ct}\r\n").bytes());
            }
            body.extend(b"\r\n");
            body.extend(p.data);
            body.extend(b"\r\n");
        }
        body.extend(format!("--{boundary}--\r\n").bytes());
        let mut b = Request::builder().method(method).uri(uri).header(
            header::CONTENT_TYPE,
            format!("multipart/form-data; boundary={boundary}"),
        );
        if let Some(t) = auth {
            b = b.header(header::AUTHORIZATION, format!("Bearer {t}"));
        }
        self.send(b.body(Body::from(body)).unwrap()).await
    }

    async fn upload_song(&self, token: &str, title: &str, cover: Option<&[u8]>) -> Res {
        let mp3 = mp3_bytes(10);
        let mut parts = vec![
            Part::text("title", title),
            Part::text("artist", "Artist"),
            Part::text("album", "Album"),
            Part::file("audio_file", "song.mp3", "audio/mpeg", &mp3),
        ];
        if let Some(c) = cover {
            parts.push(Part::file("cover_image", "cover.png", "image/png", c));
        }
        self.multipart("/api/songs/upload", Some(token), &parts)
            .await
    }

    async fn upload_picture(&self, token: &str, content_type: &str, data: &[u8]) -> Res {
        self.multipart(
            "/api/users/me/picture",
            Some(token),
            &[Part::file("file", "a.png", content_type, data)],
        )
        .await
    }

    fn media(&self, name: &str) -> std::path::PathBuf {
        self.dir.path().join("media").join(name)
    }
}

struct Part<'a> {
    name: &'a str,
    file_name: Option<&'a str>,
    content_type: Option<&'a str>,
    data: &'a [u8],
}

impl<'a> Part<'a> {
    fn text(name: &'a str, v: &'a str) -> Self {
        Self {
            name,
            file_name: None,
            content_type: None,
            data: v.as_bytes(),
        }
    }
    fn file(name: &'a str, file_name: &'a str, ct: &'a str, data: &'a [u8]) -> Self {
        Self {
            name,
            file_name: Some(file_name),
            content_type: Some(ct),
            data,
        }
    }
}

/// MP3 sintetis: `frames` frame MPEG-1 Layer III 128 kbps 44.1 kHz (≈26 ms per frame).
fn mp3_bytes(frames: usize) -> Vec<u8> {
    let mut frame = vec![0u8; 417];
    frame[..4].copy_from_slice(&[0xFF, 0xFB, 0x90, 0x64]);
    frame.repeat(frames)
}

fn png(w: u32, h: u32) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb([200, 30, 90]))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

fn png_rgba() -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbaImage::from_pixel(8, 8, image::Rgba([1, 2, 3, 128]))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

fn token_for(sub: Value, exp_offset: i64) -> String {
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs() as i64;
    let claims = json!({"sub": sub, "exp": now + exp_offset});
    let key = jsonwebtoken::EncodingKey::from_secret(SECRET.as_bytes()).unwrap();
    jsonwebtoken::encode(&jsonwebtoken::Header::default(), &claims, &key).unwrap()
}

// ---------- Umum ----------

#[sqlx::test]
async fn root_and_security_headers(db: PgPool) {
    let t = setup(db).await;
    let r = t.get("/", None).await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.json()["message"], "Welcome to Beatify API v2");
    assert_eq!(r.headers["x-content-type-options"], "nosniff");
}

#[sqlx::test]
async fn image_not_found_and_traversal_rejected(db: PgPool) {
    let t = setup(db).await;
    assert_eq!(
        t.get("/api/image/nope.webp", None).await.status,
        StatusCode::NOT_FOUND
    );
    let r = t.get("/api/image/..", None).await;
    assert_eq!(r.status, StatusCode::NOT_FOUND);
    assert_eq!(r.detail(), "Image file not found on server");
    assert_eq!(
        t.get("/api/image/a%2Fb", None).await.status,
        StatusCode::NOT_FOUND
    );
}

#[sqlx::test]
async fn image_served_with_content_type(db: PgPool) {
    let t = setup(db).await;
    std::fs::create_dir_all(t.media("")).unwrap();
    std::fs::write(t.media("x.webp"), b"RIFF").unwrap();
    let r = t.get("/api/image/x.webp", None).await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.headers["content-type"], "image/webp");
    assert_eq!(r.body, b"RIFF");
}

#[sqlx::test]
async fn create_admin_only_once(db: PgPool) {
    let t = setup(db).await;
    assert!(
        beatify::create_admin(&t.state.db, "root", "root@test.com", "pw")
            .await
            .unwrap()
    );
    assert!(
        !beatify::create_admin(&t.state.db, "root2", "r2@test.com", "pw")
            .await
            .unwrap()
    );
    let tok = t.login("root", "pw").await.json()["access_token"]
        .as_str()
        .unwrap()
        .to_string();
    let me = t.me(&tok).await;
    assert_eq!(me["role"], "admin");
    assert_eq!(me["is_verified"], true);
    // Admin sudah ada → user pertama yang register bukan admin lagi.
    let r = t.register("a@test.com", "a", "pw").await;
    assert_eq!(r.json()["role"], "user");
}

#[sqlx::test]
async fn reset_password_cli(db: PgPool) {
    let t = setup(db).await;
    beatify::create_admin(&t.state.db, "root", "root@test.com", "lupa")
        .await
        .unwrap();
    assert!(
        beatify::reset_password(&t.state.db, "root", "baru")
            .await
            .unwrap()
    );
    assert!(
        !beatify::reset_password(&t.state.db, "ghost", "x")
            .await
            .unwrap()
    );
    assert_eq!(
        t.login("root", "lupa").await.status,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(t.login("root", "baru").await.status, StatusCode::OK);
}

#[test]
fn config_from_env() {
    // Satu test untuk semua variabel env supaya tidak balapan dengan test lain.
    unsafe {
        std::env::remove_var("SECRET_KEY");
    }
    assert!(Config::from_env().is_err());
    unsafe {
        std::env::set_var("SECRET_KEY", SECRET);
        std::env::set_var("PUBLIC_BASE_URL", "https://x.test/");
        std::env::set_var("RESET_TOKEN_IN_RESPONSE", "true");
    }
    let c = Config::from_env().unwrap();
    assert_eq!(c.base_url, "https://x.test");
    assert!(c.reset_token_in_response);
    assert_eq!(c.media_dir, std::path::PathBuf::from("media"));
}

#[tokio::test]
async fn connect_runs_migrations() {
    let db = beatify::connect(&std::env::var("DATABASE_URL").unwrap())
        .await
        .unwrap();
    let n: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM _sqlx_migrations")
        .fetch_one(&db)
        .await
        .unwrap();
    assert!(n >= 1);
}

#[sqlx::test]
async fn database_error_is_500_without_leaking(db: PgPool) {
    let t = setup(db).await;
    sqlx::query("DROP TABLE playlist_songs")
        .execute(&t.state.db)
        .await
        .unwrap();
    sqlx::query("DROP TABLE songs CASCADE")
        .execute(&t.state.db)
        .await
        .unwrap();
    let r = t.get("/api/songs", None).await;
    assert_eq!(r.status, StatusCode::INTERNAL_SERVER_ERROR);
    assert_eq!(r.detail(), "Internal server error");
}

// ---------- Auth ----------

#[sqlx::test]
async fn first_user_is_admin_second_is_regular(db: PgPool) {
    let t = setup(db).await;
    let r = t.register("admin@test.com", "admin", "x").await;
    assert_eq!(r.status, StatusCode::OK);
    let j = r.json();
    assert_eq!(
        (j["role"].as_str(), j["is_verified"].as_bool()),
        (Some("admin"), Some(true))
    );
    assert!(j.get("hashed_password").is_none());
    let j = t.register("u@test.com", "u", "x").await.json();
    assert_eq!(
        (j["role"].as_str(), j["is_verified"].as_bool()),
        (Some("user"), Some(false))
    );
    assert_eq!(j["profile_picture_url"], Value::Null);
}

#[sqlx::test]
async fn register_duplicates_and_validation(db: PgPool) {
    let t = setup(db).await;
    t.register("a@test.com", "a", "x").await;
    let r = t.register("a@test.com", "b", "x").await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Email already registered")
    );
    let r = t.register("b@test.com", "a", "x").await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Username already taken")
    );
    for bad in [
        "no-at",
        "@test.com",
        "a@nodot",
        "a@.com",
        "a@b.",
        "a b@test.com",
    ] {
        assert_eq!(
            t.register(bad, "z", "x").await.status,
            StatusCode::UNPROCESSABLE_ENTITY,
            "{bad}"
        );
    }
    let r = t
        .call(
            "POST",
            "/api/auth/register",
            None,
            Some(json!({"email": "c@test.com"})),
        )
        .await;
    assert_eq!(r.status, StatusCode::UNPROCESSABLE_ENTITY);
    assert!(!r.detail().is_empty());
}

#[sqlx::test]
async fn login_success_and_failures(db: PgPool) {
    let t = setup(db).await;
    t.register("a@test.com", "a", "secret").await;
    let r = t.login("a", "secret").await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.json()["token_type"], "bearer");
    for (u, p) in [("a", "wrong"), ("ghost", "secret")] {
        let r = t.login(u, p).await;
        assert_eq!(r.status, StatusCode::UNAUTHORIZED);
        assert_eq!(r.detail(), "Incorrect username or password");
        assert_eq!(r.headers["www-authenticate"], "Bearer");
    }
    let bad_form = Request::post("/api/auth/login")
        .body(Body::from("x"))
        .unwrap();
    assert_eq!(
        t.send(bad_form).await.status,
        StatusCode::UNPROCESSABLE_ENTITY
    );
}

#[sqlx::test]
async fn login_requires_valid_one_time_captcha(db: PgPool) {
    let t = setup(db).await;
    t.register("a@test.com", "a", "secret").await;
    let detail = |r: Res| (r.status, r.detail());
    let bad = |m: &str| (StatusCode::BAD_REQUEST, m.to_string());

    // Gambar PNG sebagai data URI.
    let c = t.get("/api/auth/captcha", None).await.json();
    let img = c["image"].as_str().unwrap();
    assert!(img.starts_with("data:image/png;base64,iVBORw0KGgo"));

    let r = t.login_raw("username=a&password=secret".into()).await;
    assert_eq!(detail(r), bad("Captcha is required"));

    let (id, answer) = t.captcha().await;
    assert_eq!(answer.len(), 5);
    let r = t
        .login_raw(format!(
            "username=a&password=secret&captcha_id={id}&captcha_answer=XXXXX"
        ))
        .await;
    assert_eq!(detail(r), bad("Invalid or expired captcha"));
    // Sudah terpakai oleh percobaan salah tadi → jawaban benar pun ditolak.
    let r = t
        .login_raw(format!(
            "username=a&password=secret&captcha_id={id}&captcha_answer={answer}"
        ))
        .await;
    assert_eq!(detail(r), bad("Invalid or expired captcha"));

    // Tanpa beda huruf besar/kecil, spasi diabaikan.
    let (id, answer) = t.captcha().await;
    let r = t
        .login_raw(format!(
            "username=a&password=secret&captcha_id={id}&captcha_answer=%20{}%20",
            answer.to_lowercase()
        ))
        .await;
    assert_eq!(r.status, StatusCode::OK);

    // Kedaluwarsa ditolak, dan dibersihkan saat captcha baru diminta.
    let (id, answer) = t.captcha().await;
    sqlx::query("UPDATE captchas SET expires_at = 0 WHERE id = $1")
        .bind(&id)
        .execute(&t.state.db)
        .await
        .unwrap();
    let r = t
        .login_raw(format!(
            "username=a&password=secret&captcha_id={id}&captcha_answer={answer}"
        ))
        .await;
    assert_eq!(detail(r), bad("Invalid or expired captcha"));
    sqlx::query("INSERT INTO captchas (id, answer, expires_at) VALUES ('old', 'X', 0)")
        .execute(&t.state.db)
        .await
        .unwrap();
    t.captcha().await;
    let left: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM captchas WHERE id = 'old'")
        .fetch_one(&t.state.db)
        .await
        .unwrap();
    assert_eq!(left, 0);
}

#[sqlx::test]
async fn login_accepts_multipart_like_flutter_formdata(db: PgPool) {
    let t = setup(db).await;
    t.register("a@test.com", "a", "secret").await;
    let (id, answer) = t.captcha().await;
    let ok = [
        Part::text("username", "a"),
        Part::text("password", "secret"),
        Part::text("captcha_id", &id),
        Part::text("captcha_answer", &answer),
    ];
    let r = t.multipart("/api/auth/login", None, &ok).await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.json()["token_type"], "bearer");
    let (id, answer) = t.captcha().await;
    let wrong = [
        Part::text("username", "a"),
        Part::text("password", "nope"),
        Part::text("captcha_id", &id),
        Part::text("captcha_answer", &answer),
    ];
    assert_eq!(
        t.multipart("/api/auth/login", None, &wrong).await.status,
        StatusCode::UNAUTHORIZED
    );
    let r = t
        .multipart("/api/auth/login", None, &[Part::text("username", "a")])
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::UNPROCESSABLE_ENTITY, "Field required: password")
    );
    let broken = Request::post("/api/auth/login")
        .header(header::CONTENT_TYPE, "multipart/form-data")
        .body(Body::from("x"))
        .unwrap();
    assert_eq!(t.send(broken).await.status, StatusCode::BAD_REQUEST);
}

#[sqlx::test]
async fn long_password_truncated_like_bcrypt(db: PgPool) {
    let t = setup(db).await;
    let long = "p".repeat(100);
    t.register("a@test.com", "a", &long).await;
    assert_eq!(t.login("a", &"p".repeat(72)).await.status, StatusCode::OK);
}

#[sqlx::test]
async fn bad_tokens_are_401(db: PgPool) {
    let t = setup(db).await;
    t.register("a@test.com", "a", "x").await;
    let r = t.get("/api/users/me", None).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::UNAUTHORIZED, "Not authenticated")
    );
    for tok in [
        "garbage".to_string(),
        token_for(Value::Null, 3600),    // sub kosong
        token_for(json!("ghost"), 3600), // user tidak ada
        token_for(json!("a"), -3600),    // kedaluwarsa
    ] {
        let r = t.get("/api/users/me", Some(&tok)).await;
        assert_eq!(
            (r.status, r.detail().as_str()),
            (StatusCode::UNAUTHORIZED, "Could not validate credentials")
        );
    }
    assert_eq!(
        t.get("/api/users/me", Some(&token_for(json!("a"), 3600)))
            .await
            .status,
        StatusCode::OK
    );
}

#[sqlx::test]
async fn forgot_and_reset_password_demo_mode(db: PgPool) {
    let t = setup(db).await;
    t.register("a@test.com", "a", "old").await;
    let r = t
        .call(
            "POST",
            "/api/auth/forgot-password",
            None,
            Some(json!({"email": "ghost@test.com"})),
        )
        .await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.json()["token"], Value::Null);
    let r = t
        .call(
            "POST",
            "/api/auth/forgot-password",
            None,
            Some(json!({"email": "a@test.com"})),
        )
        .await;
    let token = r.json()["token"].as_str().unwrap().to_string();
    assert_eq!(token.len(), 6);
    let r = t
        .call(
            "POST",
            "/api/auth/reset-password",
            None,
            Some(json!({"token": token, "new_password": "new"})),
        )
        .await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.json()["message"], "Password reset successfully");
    assert_eq!(t.login("a", "new").await.status, StatusCode::OK);
    // Token sekali pakai.
    let r = t
        .call(
            "POST",
            "/api/auth/reset-password",
            None,
            Some(json!({"token": token, "new_password": "x"})),
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Invalid or expired token")
    );
    let r = t
        .call(
            "POST",
            "/api/auth/forgot-password",
            None,
            Some(json!({"email": "bad"})),
        )
        .await;
    assert_eq!(r.status, StatusCode::UNPROCESSABLE_ENTITY);
}

#[sqlx::test]
async fn forgot_password_production_hides_token(db: PgPool) {
    let t = setup_with(db, false).await;
    t.register("a@test.com", "a", "old").await;
    let r = t
        .call(
            "POST",
            "/api/auth/forgot-password",
            None,
            Some(json!({"email": "a@test.com"})),
        )
        .await;
    assert_eq!(
        r.json(),
        json!({"message": "If this email exists, a reset token has been sent.", "token": null})
    );
    let token: String = sqlx::query_scalar("SELECT reset_token FROM users")
        .fetch_one(&t.state.db)
        .await
        .unwrap();
    assert_eq!(token.len(), 16);
}

#[sqlx::test]
async fn reset_password_expired_token(db: PgPool) {
    let t = setup(db).await;
    t.register("a@test.com", "a", "old").await;
    sqlx::query("UPDATE users SET reset_token = '123456', reset_token_expiry = 1")
        .execute(&t.state.db)
        .await
        .unwrap();
    let r = t
        .call(
            "POST",
            "/api/auth/reset-password",
            None,
            Some(json!({"token": "123456", "new_password": "n"})),
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Token has expired")
    );
}

// ---------- Users ----------

#[sqlx::test]
async fn me_returns_user(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    let me = t.me(&u).await;
    assert_eq!(
        (
            me["username"].as_str(),
            me["email"].as_str(),
            me["role"].as_str()
        ),
        (Some("user1"), Some("user@test.com"), Some("user"))
    );
    assert_eq!(t.me(&a).await["role"], "admin");
}

#[sqlx::test]
async fn update_profile_rules(db: PgPool) {
    let t = setup(db).await;
    let (_a, u) = t.admin_and_user().await;
    let r = t
        .call(
            "PUT",
            "/api/users/me",
            Some(&u),
            Some(json!({"username": "admin"})),
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Username already taken")
    );
    let r = t
        .call(
            "PUT",
            "/api/users/me",
            Some(&u),
            Some(json!({"username": "user1", "email": "admin@test.com"})),
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Email already registered")
    );
    let r = t
        .call(
            "PUT",
            "/api/users/me",
            Some(&u),
            Some(json!({"username": "user1", "email": "bad"})),
        )
        .await;
    assert_eq!(r.status, StatusCode::UNPROCESSABLE_ENTITY);
    // Email sama dengan milik sendiri: tidak dianggap bentrok.
    let r = t
        .call(
            "PUT",
            "/api/users/me",
            Some(&u),
            Some(json!({"username": "user1", "email": "user@test.com"})),
        )
        .await;
    assert_eq!(r.status, StatusCode::OK);
    let r = t
        .call(
            "PUT",
            "/api/users/me",
            Some(&u),
            Some(json!({"username": "renamed", "email": "new@test.com"})),
        )
        .await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(
        (r.json()["username"].as_str(), r.json()["email"].as_str()),
        (Some("renamed"), Some("new@test.com"))
    );
    let r = t
        .call(
            "PUT",
            "/api/users/me",
            Some(&t.user("z@test.com", "z", "z").await),
            Some(json!({"username": "zz"})),
        )
        .await;
    assert_eq!(r.json()["email"], "z@test.com");
}

#[sqlx::test]
async fn change_password(db: PgPool) {
    let t = setup(db).await;
    let (_a, u) = t.admin_and_user().await;
    let r = t
        .call(
            "PUT",
            "/api/users/me/password",
            Some(&u),
            Some(json!({"current_password": "nope", "new_password": "n"})),
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Current password is incorrect")
    );
    let r = t
        .call(
            "PUT",
            "/api/users/me/password",
            Some(&u),
            Some(json!({"current_password": "user123", "new_password": "n"})),
        )
        .await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(t.login("user1", "n").await.status, StatusCode::OK);
}

#[sqlx::test]
async fn profile_picture_converted_to_webp_and_old_removed(db: PgPool) {
    let t = setup(db).await;
    let (_a, u) = t.admin_and_user().await;
    let r = t.upload_picture(&u, "image/png", &png(2000, 1000)).await;
    assert_eq!(r.status, StatusCode::OK);
    let url = r.json()["profile_picture_url"]
        .as_str()
        .unwrap()
        .to_string();
    let first = url.rsplit('/').next().unwrap().to_string();
    assert!(url.starts_with(&format!("{BASE}/api/image/profile_")) && first.ends_with(".webp"));
    let img = image::open(t.media(&first)).unwrap();
    assert_eq!((img.width(), img.height()), (1024, 512));

    let r = t.upload_picture(&u, "image/png", &png_rgba()).await;
    let second = r.json()["profile_picture_url"]
        .as_str()
        .unwrap()
        .rsplit('/')
        .next()
        .unwrap()
        .to_string();
    assert!(!t.media(&first).exists());
    assert!(image::open(t.media(&second)).unwrap().color().has_alpha());
    let img = t.get(&format!("/api/image/{second}"), None).await;
    assert_eq!(img.headers["content-type"], "image/webp");
}

#[sqlx::test]
async fn profile_picture_rejections(db: PgPool) {
    let t = setup(db).await;
    let (_a, u) = t.admin_and_user().await;
    let r = t.upload_picture(&u, "text/plain", b"hello").await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "File provided is not an image")
    );
    let r = t.upload_picture(&u, "image/png", b"not really a png").await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (
            StatusCode::BAD_REQUEST,
            "File provided is not a valid image"
        )
    );
    let r = t
        .multipart(
            "/api/users/me/picture",
            Some(&u),
            &[Part::text("other", "x")],
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::UNPROCESSABLE_ENTITY, "Field required: file")
    );
    let broken = Request::post("/api/users/me/picture")
        .header(header::AUTHORIZATION, format!("Bearer {u}"))
        .header(header::CONTENT_TYPE, "multipart/form-data; boundary=zz")
        .body(Body::from("--zz\r\nbroken"))
        .unwrap();
    assert_eq!(t.send(broken).await.status, StatusCode::BAD_REQUEST);
    assert_eq!(
        t.multipart("/api/users/me/picture", None, &[]).await.status,
        StatusCode::UNAUTHORIZED
    );
}

// ---------- Admin: user ----------

#[sqlx::test]
async fn admin_endpoints_require_admin(db: PgPool) {
    let t = setup(db).await;
    let (_a, u) = t.admin_and_user().await;
    for (m, uri, body) in [
        ("GET", "/api/admin/users", None),
        (
            "POST",
            "/api/admin/users",
            Some(json!({"username": "n", "email": "n@test.com", "password": "rahasia"})),
        ),
        ("GET", "/api/admin/users/unverified", None),
        ("PUT", "/api/admin/users/1/verify", None),
        ("PUT", "/api/admin/users/1", Some(json!({}))),
        ("GET", "/api/admin/songs", None),
        ("PUT", "/api/admin/songs/1", Some(json!({}))),
        ("DELETE", "/api/admin/songs/1", None),
        ("GET", "/api/admin/ai", None),
        ("PUT", "/api/admin/ai", Some(json!({"provider": "openai"}))),
        ("POST", "/api/admin/ai/analyze", None),
        (
            "PUT",
            "/api/admin/ai/schedule",
            Some(json!({"auto_hours": 1})),
        ),
        ("GET", "/api/admin/ai/users", None),
        ("POST", "/api/admin/ai/users/1/analyze", None),
    ] {
        assert_eq!(
            t.call(m, uri, None, body.clone()).await.status,
            StatusCode::UNAUTHORIZED,
            "{uri}"
        );
        let r = t.call(m, uri, Some(&u), body).await;
        assert_eq!(
            (r.status, r.detail().as_str()),
            (
                StatusCode::FORBIDDEN,
                "The user doesn't have enough privileges"
            ),
            "{uri}"
        );
    }
}

#[sqlx::test]
async fn admin_list_and_verify_users(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    t.upload_picture(&u, "image/png", &png(4, 4)).await;
    let all = t.get("/api/admin/users", Some(&a)).await.json();
    assert_eq!(all.as_array().unwrap().len(), 2);
    let unv = t.get("/api/admin/users/unverified", Some(&a)).await.json();
    assert_eq!(unv.as_array().unwrap().len(), 1);
    assert!(
        unv[0]["profile_picture_url"]
            .as_str()
            .unwrap()
            .starts_with(BASE)
    );
    let id = unv[0]["id"].as_i64().unwrap();

    let r = t
        .call(
            "PUT",
            &format!("/api/admin/users/{id}/verify"),
            Some(&a),
            None,
        )
        .await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.json()["is_verified"], true);
    assert!(r.json()["profile_picture_url"].is_string());
    let r = t
        .call(
            "PUT",
            &format!("/api/admin/users/{id}/verify"),
            Some(&a),
            None,
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "User is already verified")
    );
    let r = t
        .call("PUT", "/api/admin/users/999/verify", Some(&a), None)
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::NOT_FOUND, "User not found")
    );
    assert!(
        t.get("/api/admin/users/unverified", Some(&a))
            .await
            .json()
            .as_array()
            .unwrap()
            .is_empty()
    );
}

#[sqlx::test]
async fn admin_update_user(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    let id = t.me(&u).await["id"].as_i64().unwrap();
    let put = |body: Value| {
        let a = a.clone();
        let t = &t;
        async move {
            t.call(
                "PUT",
                &format!("/api/admin/users/{id}"),
                Some(&a),
                Some(body),
            )
            .await
        }
    };
    let r = put(json!({"username": "admin"})).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Username already taken")
    );
    let r = put(json!({"email": "admin@test.com"})).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Email already registered")
    );
    let r = put(json!({"email": "bad"})).await;
    assert_eq!(r.status, StatusCode::UNPROCESSABLE_ENTITY);
    let r = put(json!({"role": "superuser"})).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Invalid role")
    );
    // Kosong / sama dengan nilai sekarang = tidak berubah.
    let r = put(json!({"username": "", "email": "user@test.com"})).await;
    assert_eq!(
        (r.json()["username"].as_str(), r.json()["email"].as_str()),
        (Some("user1"), Some("user@test.com"))
    );
    let r = put(
        json!({"username": "renamed", "email": "r@test.com", "role": "admin", "is_verified": true}),
    )
    .await;
    assert_eq!(r.status, StatusCode::OK);
    let j = r.json();
    assert_eq!(
        (
            j["username"].as_str(),
            j["email"].as_str(),
            j["role"].as_str(),
            j["is_verified"].as_bool()
        ),
        (
            Some("renamed"),
            Some("r@test.com"),
            Some("admin"),
            Some(true)
        )
    );
    let r = t
        .call("PUT", "/api/admin/users/999", Some(&a), Some(json!({})))
        .await;
    assert_eq!(r.status, StatusCode::NOT_FOUND);
}

#[sqlx::test]
async fn admin_create_user(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    let post = |body: Value| {
        let a = a.clone();
        let t = &t;
        async move {
            t.call("POST", "/api/admin/users", Some(&a), Some(body))
                .await
        }
    };
    let ok = json!({"username": " budi ", "email": "budi@test.com", "password": "rahasia"});
    let r = post(ok.clone()).await;
    assert_eq!(r.status, StatusCode::OK);
    let j = r.json();
    assert_eq!(
        (
            j["username"].as_str(),
            j["role"].as_str(),
            j["is_verified"].as_bool()
        ),
        (Some("budi"), Some("user"), Some(true))
    );
    // Akun baru langsung bisa login.
    assert_eq!(t.login("budi", "rahasia").await.status, StatusCode::OK);

    let r = post(json!({"username": "siti", "email": "siti@test.com", "password": "rahasia", "role": "admin", "is_verified": false})).await;
    assert_eq!(
        (r.json()["role"].as_str(), r.json()["is_verified"].as_bool()),
        (Some("admin"), Some(false))
    );

    for (body, status, detail) in [
        (
            json!({"username": "  ", "email": "x@test.com", "password": "rahasia"}),
            StatusCode::BAD_REQUEST,
            "Username is required",
        ),
        (
            json!({"username": "x", "email": "x@test.com", "password": "12345"}),
            StatusCode::BAD_REQUEST,
            "Password must be at least 6 characters",
        ),
        (
            json!({"username": "x", "email": "x@test.com", "password": "rahasia", "role": "root"}),
            StatusCode::BAD_REQUEST,
            "Invalid role",
        ),
        (
            json!({"username": "budi", "email": "x@test.com", "password": "rahasia"}),
            StatusCode::BAD_REQUEST,
            "Username already taken",
        ),
        (
            json!({"username": "x", "email": "budi@test.com", "password": "rahasia"}),
            StatusCode::BAD_REQUEST,
            "Email already registered",
        ),
    ] {
        let r = post(body).await;
        assert_eq!((r.status, r.detail().as_str()), (status, detail));
    }
    assert_eq!(
        post(json!({"username": "x", "email": "bad", "password": "rahasia"}))
            .await
            .status,
        StatusCode::UNPROCESSABLE_ENTITY
    );
}

// ---------- Songs ----------

#[sqlx::test]
async fn list_songs_public_with_pagination(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    assert_eq!(t.get("/api/songs", None).await.json(), json!([]));
    for i in 0..3 {
        t.upload_song(&a, &format!("S{i}"), None).await;
    }
    let all = t.get("/api/songs", None).await.json();
    assert_eq!(all.as_array().unwrap().len(), 3);
    let page = t.get("/api/songs?skip=1&limit=1", None).await.json();
    assert_eq!(page[0]["title"], "S1");
    assert_eq!(page.as_array().unwrap().len(), 1);
}

#[sqlx::test]
async fn upload_permissions(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    assert_eq!(
        t.multipart("/api/songs/upload", None, &[]).await.status,
        StatusCode::UNAUTHORIZED
    );
    let r = t.upload_song(&u, "x", None).await;
    assert_eq!(r.status, StatusCode::FORBIDDEN);
    assert!(r.detail().contains("not verified"));
    let id = t.me(&u).await["id"].as_i64().unwrap();
    t.call(
        "PUT",
        &format!("/api/admin/users/{id}/verify"),
        Some(&a),
        None,
    )
    .await;
    let r = t.upload_song(&u, "mine", None).await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.json()["owner_id"], id);
}

#[sqlx::test]
async fn upload_song_stores_file_duration_and_cover(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    let r = t.upload_song(&a, "Song", Some(&png(32, 32))).await;
    assert_eq!(r.status, StatusCode::OK);
    let j = r.json();
    assert_eq!(
        (
            j["title"].as_str(),
            j["artist"].as_str(),
            j["album"].as_str()
        ),
        (Some("Song"), Some("Artist"), Some("Album"))
    );
    let id = j["id"].as_i64().unwrap();
    assert_eq!(j["file_url"], format!("{BASE}/api/songs/stream/{id}"));
    let cover = j["cover_image_url"].as_str().unwrap();
    assert!(cover.starts_with(&format!("{BASE}/api/image/cover_")) && cover.ends_with(".webp"));

    // Durasi dari frame MP3: 200 frame ≈ 5,2 detik.
    let mp3 = mp3_bytes(200);
    let r = t
        .multipart(
            "/api/songs/upload",
            Some(&a),
            &[
                Part::text("title", "Long"),
                Part::text("artist", "B"),
                Part::file("audio_file", "X.MP3", "audio/mpeg", &mp3),
            ],
        )
        .await;
    assert_eq!(r.json()["duration"], 5);
    assert_eq!(r.json()["album"], Value::Null);
    assert_eq!(r.json()["cover_image_url"], Value::Null);
}

/// Ogg Opus sintetis: header OpusHead (pre-skip 312) lalu halaman akhir dengan granule
/// 312 + 7 detik × 48 kHz.
fn opus_bytes() -> Vec<u8> {
    let mut v = b"OggS\0\x02".to_vec();
    v.extend(0u64.to_le_bytes());
    v.extend(b"OpusHead\x01\x02");
    v.extend(312u16.to_le_bytes());
    v.extend(b"OggS\0\x04");
    v.extend((312u64 + 7 * 48_000).to_le_bytes());
    v
}

#[sqlx::test]
async fn upload_opus_song(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    let up = |name: &'static str, data: Vec<u8>| {
        let t = &t;
        let a = a.clone();
        async move {
            t.multipart(
                "/api/songs/upload",
                Some(&a),
                &[
                    Part::text("title", "O"),
                    Part::text("artist", "B"),
                    Part::text("album", "Album X"),
                    Part::file("audio_file", name, "audio/ogg", &data),
                ],
            )
            .await
        }
    };
    let r = up("Track.OPUS", opus_bytes()).await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(
        (r.json()["duration"].as_i64(), r.json()["album"].as_str()),
        (Some(7), Some("Album X"))
    );
    let id = r.json()["id"].as_i64().unwrap();
    let r = t.get(&format!("/api/songs/stream/{id}"), None).await;
    assert_eq!(r.headers["content-type"], "audio/ogg");
    assert_eq!(r.body, opus_bytes());

    // Bukan Ogg Opus / terpotong: tetap tersimpan, durasi 0.
    assert_eq!(up("a.opus", b"nope".to_vec()).await.json()["duration"], 0);
    let mut cut = opus_bytes();
    cut.truncate(cut.len() - 4);
    assert_eq!(up("b.opus", cut).await.json()["duration"], 0);
    // Tanpa ekstensi ditolak.
    assert_eq!(
        up("noext", opus_bytes()).await.status,
        StatusCode::BAD_REQUEST
    );
}

#[sqlx::test]
async fn upload_song_rejections(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    let r = t
        .multipart(
            "/api/songs/upload",
            Some(&a),
            &[
                Part::text("title", "t"),
                Part::text("artist", "a"),
                Part::file("audio_file", "s.wav", "audio/wav", b"RIFF"),
            ],
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (
            StatusCode::BAD_REQUEST,
            "Only MP3 and Opus files are supported"
        )
    );
    let r = t
        .multipart("/api/songs/upload", Some(&a), &[Part::text("artist", "a")])
        .await;
    assert_eq!(r.detail(), "Field required: title");
    let r = t
        .multipart(
            "/api/songs/upload",
            Some(&a),
            &[Part::text("title", "t"), Part::text("artist", "a")],
        )
        .await;
    assert_eq!(r.detail(), "Field required: audio_file");
    let bad_utf8 = Part {
        name: "title",
        file_name: None,
        content_type: None,
        data: &[0xff, 0xfe],
    };
    let r = t
        .multipart("/api/songs/upload", Some(&a), &[bad_utf8])
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::UNPROCESSABLE_ENTITY, "Invalid text field")
    );
    let mp3 = mp3_bytes(2);
    let r = t
        .multipart(
            "/api/songs/upload",
            Some(&a),
            &[
                Part::text("title", "t"),
                Part::text("artist", "a"),
                Part::file("audio_file", "s.mp3", "audio/mpeg", &mp3),
                Part::file("cover_image", "c.html", "text/html", b"<script>"),
            ],
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Cover image is not a valid image")
    );
    // Cover kosong (field dikirim tanpa isi) dianggap tidak ada.
    let r = t
        .multipart(
            "/api/songs/upload",
            Some(&a),
            &[
                Part::text("title", "t"),
                Part::text("artist", "a"),
                Part::file("audio_file", "s.mp3", "audio/mpeg", &mp3),
                Part::file("cover_image", "", "application/octet-stream", b""),
            ],
        )
        .await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.json()["cover_image_url"], Value::Null);
}

#[sqlx::test]
async fn upload_song_storage_failure(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    // MEDIA_DIR berupa file → folder tak bisa dibuat → 400 tanpa membocorkan path.
    std::fs::write(t.dir.path().join("media"), b"x").unwrap();
    let r = t.upload_song(&a, "x", None).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Failed to store audio file")
    );
}

#[sqlx::test]
async fn stream_song_supports_range(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    let id = t.upload_song(&a, "S", None).await.json()["id"]
        .as_i64()
        .unwrap();
    let r = t.get(&format!("/api/songs/stream/{id}"), None).await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.headers["content-type"], "audio/mpeg");
    assert_eq!(r.body.len(), 4170);
    let req = Request::get(format!("/api/songs/stream/{id}"))
        .header(header::RANGE, "bytes=0-3")
        .body(Body::empty())
        .unwrap();
    let r = t.send(req).await;
    assert_eq!(r.status, StatusCode::PARTIAL_CONTENT);
    assert_eq!(r.body, [0xFF, 0xFB, 0x90, 0x64]);

    let r = t.get("/api/songs/stream/999", None).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::NOT_FOUND, "Song not found")
    );
    sqlx::query("UPDATE songs SET file_path = 'gone.mp3'")
        .execute(&t.state.db)
        .await
        .unwrap();
    let r = t.get(&format!("/api/songs/stream/{id}"), None).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::NOT_FOUND, "Audio file not found on server")
    );
}

// ---------- Playlists ----------

#[sqlx::test]
async fn playlists_flow(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    assert_eq!(
        t.get("/api/playlists", None).await.status,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(t.get("/api/playlists", Some(&u)).await.json(), json!([]));

    let p = t
        .call(
            "POST",
            "/api/playlists",
            Some(&u),
            Some(json!({"name": "Fav"})),
        )
        .await
        .json();
    assert_eq!(
        (p["name"].as_str(), p["songs"].clone()),
        (Some("Fav"), json!([]))
    );
    let pid = p["id"].as_i64().unwrap();
    t.call(
        "POST",
        "/api/playlists",
        Some(&u),
        Some(json!({"name": "Two"})),
    )
    .await;
    t.call(
        "POST",
        "/api/playlists",
        Some(&a),
        Some(json!({"name": "Admin's"})),
    )
    .await;

    let s1 = t.upload_song(&a, "A", Some(&png(4, 4))).await.json()["id"]
        .as_i64()
        .unwrap();
    let s2 = t.upload_song(&a, "B", None).await.json()["id"]
        .as_i64()
        .unwrap();
    let add = |pid: i64, sid: i64, tok: String| {
        let t = &t;
        async move {
            t.call(
                "POST",
                &format!("/api/playlists/{pid}/songs/{sid}"),
                Some(&tok),
                None,
            )
            .await
        }
    };
    assert_eq!(add(pid, s2, u.clone()).await.status, StatusCode::OK);
    let r = add(pid, s1, u.clone()).await;
    let titles: Vec<_> = r.json()["songs"]
        .as_array()
        .unwrap()
        .iter()
        .map(|s| s["title"].as_str().unwrap().to_string())
        .collect();
    assert_eq!(titles, ["B", "A"]); // urut sesuai waktu ditambahkan
    assert!(
        r.json()["songs"][1]["cover_image_url"]
            .as_str()
            .unwrap()
            .starts_with(BASE)
    );

    let r = add(pid, s1, u.clone()).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Song already in playlist")
    );
    let r = add(999, s1, u.clone()).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::NOT_FOUND, "Playlist not found")
    );
    assert_eq!(add(pid, 999, u.clone()).await.detail(), "Song not found");
    assert_eq!(add(pid, s1, a.clone()).await.status, StatusCode::NOT_FOUND); // playlist milik orang lain

    let mine = t.get("/api/playlists", Some(&u)).await.json();
    assert_eq!(mine.as_array().unwrap().len(), 2);
    assert_eq!(mine[0]["songs"].as_array().unwrap().len(), 2);
    assert!(
        mine[0]["songs"][0]["file_url"]
            .as_str()
            .unwrap()
            .starts_with(BASE)
    );

    // Nama kosong ditolak saat membuat maupun mengganti nama.
    let r = t
        .call(
            "POST",
            "/api/playlists",
            Some(&u),
            Some(json!({"name": "  "})),
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Playlist name is required")
    );
    let url = format!("/api/playlists/{pid}");
    let r = t
        .call("PUT", &url, Some(&u), Some(json!({"name": ""})))
        .await;
    assert_eq!(r.status, StatusCode::BAD_REQUEST);
    let r = t
        .call("PUT", &url, Some(&u), Some(json!({"name": " Favorit "})))
        .await;
    assert_eq!(
        (
            r.json()["name"].as_str(),
            r.json()["songs"].as_array().unwrap().len()
        ),
        (Some("Favorit"), 2)
    );
    let r = t
        .call("PUT", &url, Some(&a), Some(json!({"name": "x"})))
        .await;
    assert_eq!(r.status, StatusCode::NOT_FOUND);

    // Hapus lagu dari playlist (idempoten).
    let song_url = format!("/api/playlists/{pid}/songs/{s2}");
    let r = t.call("DELETE", &song_url, Some(&u), None).await;
    assert_eq!(r.json()["songs"].as_array().unwrap().len(), 1);
    let r = t.call("DELETE", &song_url, Some(&u), None).await;
    assert_eq!(r.json()["songs"][0]["title"], "A");
    assert_eq!(
        t.call("DELETE", &song_url, Some(&a), None).await.status,
        StatusCode::NOT_FOUND
    );

    // Hapus playlist: hanya pemilik.
    assert_eq!(
        t.call("DELETE", &url, Some(&a), None).await.status,
        StatusCode::NOT_FOUND
    );
    let r = t.call("DELETE", &url, Some(&u), None).await;
    assert_eq!(r.json()["message"], "Playlist deleted successfully");
    assert_eq!(
        t.call("DELETE", &url, Some(&u), None).await.status,
        StatusCode::NOT_FOUND
    );
    let mine = t.get("/api/playlists", Some(&u)).await.json();
    assert_eq!(mine.as_array().unwrap().len(), 1);
}

#[sqlx::test]
async fn artist_profiles_and_genres(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    let mp3 = mp3_bytes(200);
    for (title, artist, genre, cover) in [
        ("S1", "Nadia", " Pop ", true),
        ("S2", "Nadia", "rock", false),
        ("S3", "Raka", "", false),
        ("S4", "Raka", "Pop", false),
    ] {
        let png = png(4, 4);
        let mut parts = vec![
            Part::text("title", title),
            Part::text("artist", artist),
            Part::text("genre", genre),
            Part::file("audio_file", "s.mp3", "audio/mpeg", &mp3),
        ];
        if cover {
            parts.push(Part::file("cover_image", "c.png", "image/png", &png));
        }
        t.multipart("/api/songs/upload", Some(&a), &parts).await;
    }
    // Genre unik, di-trim, urut tanpa beda huruf besar/kecil.
    assert_eq!(
        t.get("/api/genres", None).await.json(),
        json!(["Pop", "rock"])
    );

    // Tanpa profil: foto = cover lagu, backdrop & deskripsi kosong.
    let info = t.get("/api/artists/info?name=%20Nadia", None).await.json();
    assert_eq!(
        (info["name"].as_str(), info["song_count"].as_i64()),
        (Some("Nadia"), Some(2))
    );
    let song_cover = info["cover_image_url"].as_str().unwrap().to_string();
    assert!(song_cover.contains("/api/image/cover_"));
    assert_eq!(
        (info["backdrop_url"].clone(), info["description"].clone()),
        (Value::Null, Value::Null)
    );
    let r = t.get("/api/artists/info?name=Nope", None).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::NOT_FOUND, "Artist not found")
    );

    let edit = |parts: Vec<Part<'static>>, tok: String| {
        let t = &t;
        async move {
            t.multipart_as("PUT", "/api/admin/artists", Some(&tok), &parts)
                .await
        }
    };
    let photo: &'static [u8] = Box::leak(png(2000, 1000).into_boxed_slice());
    let r = edit(vec![Part::text("name", "Nadia")], u.clone()).await;
    assert_eq!(r.status, StatusCode::FORBIDDEN);
    let r = edit(vec![Part::text("name", "Nope")], a.clone()).await;
    assert_eq!(r.status, StatusCode::NOT_FOUND);
    let r = edit(
        vec![
            Part::text("name", "Nadia"),
            Part::file("photo", "p.txt", "text/plain", b"x"),
        ],
        a.clone(),
    )
    .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "File provided is not an image")
    );
    let r = edit(
        vec![
            Part::text("name", "Nadia"),
            Part::file("backdrop", "b.png", "image/png", b"rusak"),
        ],
        a.clone(),
    )
    .await;
    assert_eq!(r.detail(), "File provided is not a valid image");

    // Isi foto, backdrop (resolusi lebih besar dari foto), dan deskripsi.
    let r = edit(
        vec![
            Part::text("name", " Nadia "),
            Part::text("description", "  Penyanyi pop dari Bali. "),
            Part::file("photo", "p.png", "image/png", photo),
            Part::file("backdrop", "b.png", "image/png", photo),
        ],
        a.clone(),
    )
    .await
    .json();
    assert_eq!(r["description"], "Penyanyi pop dari Bali.");
    let photo_url = r["cover_image_url"].as_str().unwrap().to_string();
    let backdrop_url = r["backdrop_url"].as_str().unwrap().to_string();
    assert!(photo_url.contains("/api/image/artist_"));
    assert!(backdrop_url.contains("/api/image/backdrop_"));
    let file = |url: &str| t.media(url.rsplit('/').next().unwrap());
    let dims = |url: &str| image::image_dimensions(file(url)).unwrap();
    assert_eq!(
        (dims(&photo_url), dims(&backdrop_url)),
        ((1024, 512), (1920, 960))
    );

    // Profil ikut tampil di daftar artis & beranda.
    let list = t.get("/api/artists?q=nadia", None).await.json();
    assert_eq!(list[0]["backdrop_url"], backdrop_url.as_str());
    let home = t.get("/api/me/home", Some(&u)).await.json();
    let nadia = home["artists"]
        .as_array()
        .unwrap()
        .iter()
        .find(|x| x["name"] == "Nadia")
        .unwrap();
    assert_eq!(nadia["cover_image_url"], photo_url.as_str());
    let raka = home["artists"]
        .as_array()
        .unwrap()
        .iter()
        .find(|x| x["name"] == "Raka")
        .unwrap();
    assert_eq!(raka["description"], Value::Null);

    // Tanpa field = tidak berubah; foto baru menggantikan (file lama dihapus);
    // deskripsi kosong = dihapus.
    let r = edit(vec![Part::text("name", "Nadia")], a.clone())
        .await
        .json();
    assert_eq!(
        (r["description"].as_str(), r["cover_image_url"].as_str()),
        (Some("Penyanyi pop dari Bali."), Some(photo_url.as_str()))
    );
    let r = edit(
        vec![
            Part::text("name", "Nadia"),
            Part::text("description", " "),
            Part::file("photo", "p.png", "image/png", photo),
        ],
        a.clone(),
    )
    .await
    .json();
    assert_eq!(r["description"], Value::Null);
    assert_ne!(r["cover_image_url"], photo_url.as_str());
    assert!(!file(&photo_url).exists());
    assert_eq!(r["backdrop_url"], backdrop_url.as_str());
    let r = edit(
        vec![
            Part::text("name", "Nadia"),
            Part::file("backdrop", "b.png", "image/png", photo),
        ],
        a.clone(),
    )
    .await
    .json();
    assert!(!file(&backdrop_url).exists());
    assert!(file(r["backdrop_url"].as_str().unwrap()).exists());
}

#[sqlx::test]
async fn liked_songs_flow(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    assert_eq!(
        t.get("/api/me/liked", None).await.status,
        StatusCode::UNAUTHORIZED
    );
    let s1 = t.upload_song(&a, "A", None).await.json()["id"]
        .as_i64()
        .unwrap();
    let s2 = t.upload_song(&a, "B", None).await.json()["id"]
        .as_i64()
        .unwrap();
    let like = |sid: i64, method: &'static str| {
        let (t, u) = (&t, u.clone());
        async move {
            t.call(method, &format!("/api/songs/{sid}/like"), Some(&u), None)
                .await
        }
    };
    assert_eq!(like(s1, "PUT").await.json()["message"], "Song liked");
    like(s2, "PUT").await;
    like(s1, "PUT").await; // idempoten
    assert_eq!(like(999, "PUT").await.status, StatusCode::NOT_FOUND);

    let titles = |v: Value| -> Vec<String> {
        v.as_array()
            .unwrap()
            .iter()
            .map(|s| s["title"].as_str().unwrap().to_string())
            .collect()
    };
    let liked = t.get("/api/me/liked", Some(&u)).await.json();
    assert_eq!(titles(liked.clone()), ["B", "A"]); // terbaru dulu
    assert!(liked[0]["file_url"].as_str().unwrap().starts_with(BASE));
    assert_eq!(t.get("/api/me/liked", Some(&a)).await.json(), json!([]));

    assert_eq!(like(s2, "DELETE").await.json()["message"], "Song unliked");
    like(s2, "DELETE").await; // idempoten
    assert_eq!(titles(t.get("/api/me/liked", Some(&u)).await.json()), ["A"]);

    // Lagu dihapus admin → hilang dari Lagu Disukai.
    t.call("DELETE", &format!("/api/admin/songs/{s1}"), Some(&a), None)
        .await;
    assert_eq!(t.get("/api/me/liked", Some(&u)).await.json(), json!([]));
}

// ---------- Admin: lagu ----------

#[sqlx::test]
async fn admin_update_and_delete_song(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    let song = t.upload_song(&a, "Old", Some(&png(4, 4))).await.json();
    let id = song["id"].as_i64().unwrap();
    assert_eq!(
        t.get("/api/admin/songs", Some(&a))
            .await
            .json()
            .as_array()
            .unwrap()
            .len(),
        1
    );

    let r = t
        .call(
            "PUT",
            &format!("/api/admin/songs/{id}"),
            Some(&a),
            Some(json!({"title": "New"})),
        )
        .await;
    assert_eq!(
        (r.json()["title"].as_str(), r.json()["artist"].as_str()),
        (Some("New"), Some("Artist"))
    );
    let r = t
        .call(
            "PUT",
            &format!("/api/admin/songs/{id}"),
            Some(&a),
            Some(json!({"artist": "X", "album": "Y"})),
        )
        .await;
    assert_eq!(
        (
            r.json()["title"].as_str(),
            r.json()["artist"].as_str(),
            r.json()["album"].as_str()
        ),
        (Some("New"), Some("X"), Some("Y"))
    );
    assert_eq!(
        t.call("PUT", "/api/admin/songs/999", Some(&a), Some(json!({})))
            .await
            .status,
        StatusCode::NOT_FOUND
    );

    let pid = t
        .call(
            "POST",
            "/api/playlists",
            Some(&u),
            Some(json!({"name": "P"})),
        )
        .await
        .json()["id"]
        .as_i64()
        .unwrap();
    t.call(
        "POST",
        &format!("/api/playlists/{pid}/songs/{id}"),
        Some(&u),
        None,
    )
    .await;
    let audio: String = sqlx::query_scalar("SELECT file_path FROM songs")
        .fetch_one(&t.state.db)
        .await
        .unwrap();
    let cover = song["cover_image_url"]
        .as_str()
        .unwrap()
        .rsplit('/')
        .next()
        .unwrap()
        .to_string();
    assert!(t.media(&audio).exists() && t.media(&cover).exists());

    let r = t
        .call("DELETE", &format!("/api/admin/songs/{id}"), Some(&a), None)
        .await;
    assert_eq!(r.json()["message"], "Song deleted successfully");
    assert!(!t.media(&audio).exists() && !t.media(&cover).exists());
    assert_eq!(
        t.get("/api/playlists", Some(&u)).await.json()[0]["songs"],
        json!([])
    );
    assert_eq!(
        t.call("DELETE", &format!("/api/admin/songs/{id}"), Some(&a), None)
            .await
            .status,
        StatusCode::NOT_FOUND
    );
}

// ---------- Riwayat putar & beranda personal ----------

#[sqlx::test]
async fn home_feed_recommends_by_similar_listeners(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    let u1 = t.user("u1@test.com", "u1", "pass123").await;
    let u2 = t.user("u2@test.com", "u2", "pass123").await;
    let u3 = t.user("u3@test.com", "u3", "pass123").await;
    let mp3 = mp3_bytes(200); // ≈5 detik
    let mut ids = HashMap::new();
    let cover = png(4, 4);
    for (title, artist, genre) in [
        ("A1", "X", "Pop"),
        ("A2", "X", " Pop "),
        ("B1", "Y", "Rock"),
        ("B2", "Y", ""),
        ("C1", "Z", "Jazz"),
    ] {
        let r = t
            .multipart(
                "/api/songs/upload",
                Some(&a),
                &[
                    Part::text("title", title),
                    Part::text("artist", artist),
                    Part::text("genre", genre),
                    Part::file("audio_file", "s.mp3", "audio/mpeg", &mp3),
                    // Hanya A1 yang punya cover (cover artis/album = lagu pertama bercover).
                    if title == "A1" {
                        Part::file("cover_image", "c.png", "image/png", &cover)
                    } else {
                        Part::text("x", "")
                    },
                ],
            )
            .await;
        ids.insert(title, r.json()["id"].as_i64().unwrap());
    }
    let all = t.get("/api/songs", None).await.json();
    assert_eq!(all[1]["genre"], "Pop", "genre di-trim");
    assert_eq!(all[3]["genre"], Value::Null, "genre kosong = null");

    assert_eq!(
        t.get("/api/me/home", None).await.status,
        StatusCode::UNAUTHORIZED
    );
    let r = t.call("POST", "/api/songs/999/play", Some(&u1), None).await;
    assert_eq!(r.status, StatusCode::NOT_FOUND);

    // User baru tanpa riwayat & belum ada putaran sama sekali: rekomendasi = terbaru dulu.
    let h = t.get("/api/me/home", Some(&u3)).await.json();
    assert_eq!(h["stats"]["total_plays"], 0);
    assert_eq!(h["sections"].as_array().unwrap().len(), 2);
    assert_eq!(h["sections"][0]["key"], "for_you");
    // Lintas artis: maksimal 2 lagu per artis.
    assert_eq!(h["sections"][1]["title"], "Mix Lintas Artis");
    assert_eq!(h["sections"][1]["songs"].as_array().unwrap().len(), 5);
    assert_eq!(h["sections"][0]["songs"][0]["title"], "C1");
    let names = |v: &Value| -> Vec<String> {
        v.as_array()
            .unwrap()
            .iter()
            .map(|a| a["name"].as_str().unwrap().to_string())
            .collect()
    };
    assert_eq!(names(&h["artists"]), ["Z", "Y", "X"]); // dari lagu terbaru
    assert_eq!(h["albums"], json!([]));

    let play = |tok: &str, song: &str, n: usize| {
        let (t, tok, id) = (&t, tok.to_string(), ids[song]);
        async move {
            for _ in 0..n {
                let r = t
                    .call("POST", &format!("/api/songs/{id}/play"), Some(&tok), None)
                    .await;
                assert_eq!(r.json()["message"], "Play recorded");
            }
        }
    };
    play(&u1, "A1", 3).await;
    play(&u1, "B1", 1).await;
    play(&u2, "A1", 2).await;
    play(&u2, "A2", 2).await;
    play(&u2, "C1", 1).await;
    for (song, album) in [("A1", "Satu"), ("A2", " Satu"), ("C1", "Dua")] {
        t.call(
            "PUT",
            &format!("/api/admin/songs/{}", ids[song]),
            Some(&a),
            Some(json!({"album": album})),
        )
        .await;
    }

    let h = t.get("/api/me/home", Some(&u1)).await.json();
    let st = &h["stats"];
    assert_eq!(
        (st["total_plays"].as_i64(), st["total_seconds"].as_i64()),
        (Some(4), Some(20))
    );
    assert_eq!(
        st["top_artists"],
        json!([{"name": "X", "plays": 3}, {"name": "Y", "plays": 1}])
    );
    assert_eq!(
        st["top_genres"],
        json!([{"name": "Pop", "plays": 3}, {"name": "Rock", "plays": 1}])
    );
    let keys: Vec<&str> = h["sections"]
        .as_array()
        .unwrap()
        .iter()
        .map(|s| s["key"].as_str().unwrap())
        .collect();
    assert_eq!(
        keys,
        [
            "for_you",
            "top",
            "recent",
            "artist_mix",
            "artist_mix",
            "genre_mix",
            "genre_mix",
            "blend_mix",
            "cross_mix",
            "trending"
        ]
    );
    // Artis favorit dulu, lalu artis dari rekomendasi; album dari rekomendasi dulu.
    assert_eq!(names(&h["artists"]), ["X", "Y", "Z"]);
    assert_eq!(h["artists"][0]["song_count"], 2);
    assert!(
        h["artists"][0]["cover_image_url"]
            .as_str()
            .unwrap()
            .starts_with(BASE)
    );
    assert_eq!(h["artists"][1]["cover_image_url"], Value::Null);
    assert!(h["albums"][0]["cover_image_url"].is_string());
    assert_eq!(names(&h["albums"]), ["Satu", "Dua"]);
    assert_eq!(
        (
            h["albums"][0]["artist"].as_str(),
            h["albums"][0]["song_count"].as_i64(),
            h["albums"][0]["total_seconds"].as_i64()
        ),
        (Some("X"), Some(2), Some(10))
    );
    let titles = |i: usize| -> Vec<String> {
        h["sections"][i]["songs"]
            .as_array()
            .unwrap()
            .iter()
            .map(|s| s["title"].as_str().unwrap().to_string())
            .collect()
    };
    // A2: diputar user mirip (u2) + artis & genre favorit → paling atas; yang sudah diputar tidak muncul.
    assert_eq!(titles(0)[0], "A2");
    assert!(!titles(0).contains(&"A1".to_string()) && !titles(0).contains(&"B1".to_string()));
    assert_eq!(titles(1), ["A1", "B1"]);
    assert_eq!(titles(2), ["B1", "A1"]);
    assert_eq!(h["sections"][3]["title"], "Mix X");
    assert_eq!(titles(3), ["A1", "A2"]);
    assert_eq!(h["sections"][4]["title"], "Mix Y");
    assert_eq!(titles(4), ["B1", "B2"]);
    assert_eq!(h["sections"][5]["title"], "Mix Pop");
    assert_eq!(titles(5), ["A2", "A1"]);
    assert_eq!(h["sections"][6]["title"], "Mix Rock");
    assert_eq!(h["sections"][7]["title"], "Mix Pop & Rock");
    assert_eq!(titles(7), ["A2", "B1", "A1"]);
    assert_eq!(h["sections"][8]["title"], "Mix Lintas Artis");
    assert_eq!(titles(9), ["A1", "A2", "B1", "C1"]);

    // User baru kini mendapat lagu populer dulu.
    let h = t.get("/api/me/home", Some(&u3)).await.json();
    assert_eq!(h["sections"][0]["songs"][0]["title"], "A1");

    // Lagu tanpa genre (B2) dihitung untuk artis saja; jumlah seri diurutkan per nama.
    play(&u3, "C1", 1).await;
    play(&u3, "B2", 1).await;
    let h = t.get("/api/me/home", Some(&u3)).await.json();
    assert_eq!(
        h["stats"]["top_artists"],
        json!([{"name": "Y", "plays": 1}, {"name": "Z", "plays": 1}])
    );
    // Mix artis ikut menyertakan lagu artis lain dengan genre serupa.
    let mix_z = h["sections"]
        .as_array()
        .unwrap()
        .iter()
        .find(|s| s["title"] == "Mix Z")
        .unwrap();
    assert_eq!(mix_z["songs"][0]["title"], "C1");
    // Album berisi lebih dari satu artis → Various Artists.
    t.call(
        "PUT",
        &format!("/api/admin/songs/{}", ids["B1"]),
        Some(&a),
        Some(json!({"album": "Satu"})),
    )
    .await;
    let h = t.get("/api/me/home", Some(&u3)).await.json();
    let satu = h["albums"]
        .as_array()
        .unwrap()
        .iter()
        .find(|a| a["name"] == "Satu")
        .unwrap();
    assert_eq!(satu["artist"], "Various Artists");
    assert_eq!(
        h["stats"]["top_genres"],
        json!([{"name": "Jazz", "plays": 1}])
    );

    // Admin bisa mengubah genre.
    let r = t
        .call(
            "PUT",
            &format!("/api/admin/songs/{}", ids["B2"]),
            Some(&a),
            Some(json!({"genre": "Rock"})),
        )
        .await;
    assert_eq!(r.json()["genre"], "Rock");
}

// ---------- Pencarian & album (pagination) ----------

#[sqlx::test]
async fn search_and_albums_paginated(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    let mp3 = mp3_bytes(200); // ≈5 detik
    for (title, artist, album, genre, cover) in [
        ("Ombak", "Nusa", "Pantai", "Pop", false),
        ("Senja 100%", "Nusa", " Pantai ", "", true),
        ("Badai", "Rajawali", "Bara", "Rock", true),
        ("Hujan", "Lain", "Pantai", "Pop", false),
        ("Tunggal", "Solo", "", "Jazz", false),
    ] {
        let png = png(4, 4);
        let mut parts = vec![
            Part::text("title", title),
            Part::text("artist", artist),
            Part::text("album", album),
            Part::text("genre", genre),
            Part::file("audio_file", "s.mp3", "audio/mpeg", &mp3),
        ];
        if cover {
            parts.push(Part::file("cover_image", "c.png", "image/png", &png));
        }
        assert_eq!(
            t.multipart("/api/songs/upload", Some(&a), &parts)
                .await
                .status,
            StatusCode::OK
        );
    }
    let titles = |v: Value| -> Vec<String> {
        v.as_array()
            .unwrap()
            .iter()
            .map(|s| s["title"].as_str().unwrap().to_string())
            .collect()
    };
    let get = |uri: String| {
        let t = &t;
        async move { t.get(&uri, None).await.json() }
    };
    // Cari di judul/artis/album/genre, tanpa beda huruf besar-kecil; % bukan wildcard.
    assert_eq!(
        titles(get("/api/songs?q=NUSA".into()).await),
        ["Ombak", "Senja 100%"]
    );
    assert_eq!(titles(get("/api/songs?q=rock".into()).await), ["Badai"]);
    assert_eq!(
        titles(get("/api/songs?q=pantai".into()).await),
        ["Ombak", "Senja 100%", "Hujan"]
    );
    assert_eq!(
        titles(get("/api/songs?q=100%25".into()).await),
        ["Senja 100%"]
    );
    assert_eq!(titles(get("/api/songs?q=%25".into()).await), ["Senja 100%"]);
    assert_eq!(titles(get("/api/songs?q=%20%20".into()).await).len(), 5);
    // Batas limit 1..200 dan skip >= 0.
    assert_eq!(
        titles(get("/api/songs?limit=0&skip=-5".into()).await),
        ["Ombak"]
    );
    assert_eq!(
        titles(get("/api/songs?limit=2&skip=3&q=a".into()).await),
        ["Hujan", "Tunggal"]
    );
    assert_eq!(titles(get("/api/songs?limit=1000".into()).await).len(), 5);

    let albums = get("/api/albums".into()).await;
    assert_eq!(
        albums.as_array().unwrap().len(),
        2,
        "album kosong tidak dihitung"
    );
    let pantai = &albums[0];
    assert_eq!(
        (
            pantai["name"].as_str(),
            pantai["artist"].as_str(),
            pantai["song_count"].as_i64(),
            pantai["total_seconds"].as_i64()
        ),
        (Some("Pantai"), Some("Various Artists"), Some(3), Some(15))
    );
    assert!(
        pantai["cover_image_url"]
            .as_str()
            .unwrap()
            .contains("/api/image/cover_")
    );
    assert_eq!(albums[1]["artist"], "Rajawali");
    assert_eq!(get("/api/albums?q=rock".into()).await[0]["name"], "Bara");
    assert_eq!(
        get("/api/albums?skip=1&limit=1".into()).await[0]["name"],
        "Bara"
    );
    assert_eq!(get("/api/albums?q=zzz".into()).await, json!([]));
    // Cover album hasil pencarian tetap cover lagu pertama yang punya cover.
    let r = get("/api/albums?q=hujan".into()).await;
    assert_eq!(r[0]["cover_image_url"], pantai["cover_image_url"]);

    assert_eq!(
        titles(get("/api/albums/songs?name=Pantai".into()).await),
        ["Ombak", "Senja 100%", "Hujan"]
    );
    assert_eq!(get("/api/albums/songs?name=Nope".into()).await, json!([]));
    assert_eq!(
        t.get("/api/albums/songs", None).await.status,
        StatusCode::BAD_REQUEST
    );

    // Artis: tanpa riwayat putar → jumlah lagu terbanyak, lalu nama.
    let names = |v: Value| -> Vec<String> {
        v.as_array()
            .unwrap()
            .iter()
            .map(|s| s["name"].as_str().unwrap().to_string())
            .collect()
    };
    let artists = get("/api/artists".into()).await;
    assert_eq!(names(artists.clone()), ["Nusa", "Lain", "Rajawali", "Solo"]);
    assert_eq!(artists[0]["song_count"], 2);
    assert!(
        artists[0]["cover_image_url"]
            .as_str()
            .unwrap()
            .contains("/api/image/cover_")
    );
    assert_eq!(artists[1]["cover_image_url"], Value::Null);
    assert_eq!(
        titles(get("/api/artists/songs?name=%20Nusa".into()).await),
        ["Ombak", "Senja 100%"]
    );
    // Lagu yang sering diputar menaikkan artis & lagunya ke atas.
    let ids: Vec<i64> = get("/api/songs".into())
        .await
        .as_array()
        .unwrap()
        .iter()
        .map(|s| s["id"].as_i64().unwrap())
        .collect();
    for id in [ids[2], ids[2], ids[1]] {
        t.call("POST", &format!("/api/songs/{id}/play"), Some(&a), None)
            .await;
    }
    assert_eq!(
        names(get("/api/artists".into()).await),
        ["Rajawali", "Nusa", "Lain", "Solo"]
    );
    assert_eq!(
        titles(get("/api/artists/songs?name=Nusa".into()).await),
        ["Senja 100%", "Ombak"]
    );
    assert_eq!(names(get("/api/artists?q=RAJA".into()).await), ["Rajawali"]);
    assert_eq!(
        names(get("/api/artists?skip=1&limit=1".into()).await),
        ["Nusa"]
    );
}

#[sqlx::test]
async fn admin_uploads_user_picture(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    let id = t.me(&u).await["id"].as_i64().unwrap();
    let pic = png(8, 8);
    let parts = [Part::file("file", "p.png", "image/png", &pic)];
    let uri = format!("/api/admin/users/{id}/picture");
    assert_eq!(
        t.multipart(&uri, Some(&u), &parts).await.status,
        StatusCode::FORBIDDEN
    );
    let r = t.multipart(&uri, Some(&a), &parts).await;
    assert_eq!(r.status, StatusCode::OK);
    let url = r.json()["profile_picture_url"]
        .as_str()
        .unwrap()
        .to_string();
    assert!(url.contains("/api/image/profile_"));
    assert_eq!(t.me(&u).await["profile_picture_url"], url.as_str());
    let r = t
        .multipart("/api/admin/users/999/picture", Some(&a), &parts)
        .await;
    assert_eq!(r.status, StatusCode::NOT_FOUND);
}

#[sqlx::test]
async fn registration_closed_by_default(db: PgPool) {
    let t = setup(db).await;
    sqlx::query("DELETE FROM settings")
        .execute(&t.state.db)
        .await
        .unwrap();
    assert_eq!(
        t.get("/api/settings", None).await.json(),
        json!({"registration_open": false})
    );
    // User pertama tetap bisa daftar (jadi admin) walau pendaftaran tertutup.
    let a = t.admin().await;
    let r = t.register("x@test.com", "x", "pass123").await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::FORBIDDEN, "Registration is closed")
    );

    let open = json!({"registration_open": true});
    let r = t
        .call("PUT", "/api/admin/settings", None, Some(open.clone()))
        .await;
    assert_eq!(r.status, StatusCode::UNAUTHORIZED);
    let r = t
        .call("PUT", "/api/admin/settings", Some(&a), Some(open.clone()))
        .await;
    assert_eq!(r.json(), open);
    assert_eq!(t.get("/api/settings", None).await.json(), open);
    assert_eq!(
        t.register("x@test.com", "x", "pass123").await.status,
        StatusCode::OK
    );
    // User biasa tidak boleh mengubah pengaturan; admin bisa menutup lagi.
    let x = t.user("x2@test.com", "x2", "pass123").await;
    let r = t
        .call("PUT", "/api/admin/settings", Some(&x), Some(open))
        .await;
    assert_eq!(r.status, StatusCode::FORBIDDEN);
    let closed = json!({"registration_open": false});
    let r = t
        .call("PUT", "/api/admin/settings", Some(&a), Some(closed.clone()))
        .await;
    assert_eq!(r.json(), closed);
    assert_eq!(
        t.register("z@test.com", "z", "pass123").await.status,
        StatusCode::FORBIDDEN
    );
}

// ---------- Buku publik ----------

const PDF: &[u8] = b"%PDF-1.4\n%%EOF\n";

impl T {
    async fn upload_book(&self, token: &str, title: &str, data: &[u8]) -> Res {
        self.multipart(
            "/api/books/upload",
            Some(token),
            &[
                Part::text("title", title),
                Part::file("pdf_file", "b.pdf", "application/pdf", data),
            ],
        )
        .await
    }
}

#[sqlx::test]
async fn books_share_list_read_and_search(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    assert_eq!(t.get("/api/books", None).await.json(), json!([]));
    assert_eq!(
        t.multipart("/api/books/upload", None, &[]).await.status,
        StatusCode::UNAUTHORIZED
    );
    // User belum terverifikasi tidak boleh membagikan.
    assert_eq!(
        t.upload_book(&u, "x", PDF).await.status,
        StatusCode::FORBIDDEN
    );

    let r = t.upload_book(&a, "  Belajar Rust  ", PDF).await;
    assert_eq!(r.status, StatusCode::OK);
    let j = r.json();
    let id = j["id"].as_i64().unwrap();
    assert_eq!(j["title"], "Belajar Rust");
    assert_eq!(j["owner_username"], "admin");
    assert_eq!(j["file_url"], format!("{BASE}/api/books/file/{id}"));
    t.upload_book(&a, "Kumpulan Puisi", PDF).await;

    // Daftar publik: tanpa login, terbaru dulu, bisa dicari & dipaginasi.
    let all = t.get("/api/books", None).await.json();
    assert_eq!(all[0]["title"], "Kumpulan Puisi");
    assert_eq!(all.as_array().unwrap().len(), 2);
    let found = t.get("/api/books?q=rust", None).await.json();
    assert_eq!(found.as_array().unwrap().len(), 1);
    let page = t.get("/api/books?skip=1&limit=1", None).await.json();
    assert_eq!(page[0]["title"], "Belajar Rust");

    let r = t.get(&format!("/api/books/file/{id}"), None).await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(r.headers["content-type"], "application/pdf");
    assert_eq!(r.body, PDF);
    let r = t.get("/api/books/file/999", None).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::NOT_FOUND, "Book not found")
    );
    sqlx::query("UPDATE books SET file_path = 'gone.pdf'")
        .execute(&t.state.db)
        .await
        .unwrap();
    let r = t.get(&format!("/api/books/file/{id}"), None).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::NOT_FOUND, "Book file not found on server")
    );
}

#[sqlx::test]
async fn book_upload_rejections(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    let r = t.upload_book(&a, "   ", PDF).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::UNPROCESSABLE_ENTITY, "Title is required")
    );
    let r = t.upload_book(&a, "x", b"bukan pdf").await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Only PDF files are supported")
    );
    let r = t
        .multipart("/api/books/upload", Some(&a), &[Part::text("title", "x")])
        .await;
    assert_eq!(r.detail(), "Field required: pdf_file");
    std::fs::write(t.dir.path().join("media"), b"x").unwrap();
    let r = t.upload_book(&a, "x", PDF).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Failed to store PDF file")
    );
}

#[sqlx::test]
async fn book_delete_by_owner_or_admin(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    let uid = t.me(&u).await["id"].as_i64().unwrap();
    t.call(
        "PUT",
        &format!("/api/admin/users/{uid}/verify"),
        Some(&a),
        None,
    )
    .await;
    let other = t.user("o@test.com", "other", "other123").await;

    let mine = t.upload_book(&u, "Milik user", PDF).await.json()["id"]
        .as_i64()
        .unwrap();
    let file = t
        .dir
        .path()
        .join("media")
        .read_dir()
        .unwrap()
        .next()
        .unwrap()
        .unwrap()
        .path();
    let url = format!("/api/books/{mine}");
    assert_eq!(
        t.call("DELETE", &url, None, None).await.status,
        StatusCode::UNAUTHORIZED
    );
    // Bukan pemilik & bukan admin.
    assert_eq!(
        t.call("DELETE", &url, Some(&other), None).await.status,
        StatusCode::FORBIDDEN
    );
    let r = t.call("DELETE", &url, Some(&u), None).await;
    assert_eq!(r.json()["message"], "Book deleted successfully");
    assert!(!file.exists());
    assert_eq!(
        t.call("DELETE", &url, Some(&u), None).await.status,
        StatusCode::NOT_FOUND
    );

    // Admin boleh menghapus buku siapa pun (moderasi).
    let id = t.upload_book(&u, "Lagi", PDF).await.json()["id"]
        .as_i64()
        .unwrap();
    let r = t
        .call("DELETE", &format!("/api/books/{id}"), Some(&a), None)
        .await;
    assert_eq!(r.status, StatusCode::OK);
    assert_eq!(t.get("/api/books", None).await.json(), json!([]));
}

// ---------- Multi-genre ----------

#[sqlx::test]
async fn songs_can_have_multiple_genres(db: PgPool) {
    let t = setup(db).await;
    let (a, u) = t.admin_and_user().await;
    let mp3 = mp3_bytes(200);
    let mut ids = vec![];
    for (title, genre) in [("S1", " Indie, Pop ,indie,, "), ("S2", "Pop")] {
        let r = t
            .multipart(
                "/api/songs/upload",
                Some(&a),
                &[
                    Part::text("title", title),
                    Part::text("artist", "A"),
                    Part::text("genre", genre),
                    Part::file("audio_file", "s.mp3", "audio/mpeg", &mp3),
                ],
            )
            .await;
        ids.push(r.json()["id"].as_i64().unwrap());
    }
    let all = t.get("/api/songs", None).await.json();
    assert_eq!(all[0]["genre"], "Indie, Pop", "di-trim, duplikat dibuang");
    assert_eq!(
        t.get("/api/genres", None).await.json(),
        json!(["Indie", "Pop"])
    );

    // Statistik & mix menghitung setiap genre lagu.
    t.call(
        "POST",
        &format!("/api/songs/{}/play", ids[0]),
        Some(&u),
        None,
    )
    .await;
    let h = t.get("/api/me/home", Some(&u)).await.json();
    assert_eq!(
        h["stats"]["top_genres"],
        json!([{"name": "Indie", "plays": 1}, {"name": "Pop", "plays": 1}])
    );
    let titles: Vec<&str> = h["sections"]
        .as_array()
        .unwrap()
        .iter()
        .map(|s| s["title"].as_str().unwrap())
        .collect();
    assert!(titles.contains(&"Mix Indie & Pop"), "{titles:?}");

    // Admin mengganti genre (beberapa sekaligus) dan menghapusnya dengan "".
    let url = format!("/api/admin/songs/{}", ids[1]);
    let r = t
        .call("PUT", &url, Some(&a), Some(json!({"genre": "Rock,  Jazz"})))
        .await;
    assert_eq!(r.json()["genre"], "Rock, Jazz");
    let r = t
        .call("PUT", &url, Some(&a), Some(json!({"title": "S2b"})))
        .await;
    assert_eq!(r.json()["genre"], "Rock, Jazz", "genre tidak ikut berubah");
    let r = t
        .call("PUT", &url, Some(&a), Some(json!({"genre": " "})))
        .await;
    assert_eq!(r.json()["genre"], Value::Null);
}

// ---------- AI: pengaturan provider & analisis ----------

/// Provider AI tiruan untuk keempat format API. Perilaku ditentukan API key:
/// "bad" → 401, "html" → bukan JSON, "refuse" → ditolak, "empty" → tanpa teks,
/// selain itu → teks [Mock::reply] dalam format provider tersebut.
#[derive(Clone, Default)]
struct Mock {
    reply: Arc<std::sync::Mutex<String>>,
    requests: Arc<std::sync::Mutex<Vec<(String, axum::http::HeaderMap, Value)>>>,
}

impl Mock {
    async fn start() -> (Self, String) {
        use axum::{
            extract::{Request as Req, State as St},
            response::IntoResponse,
        };
        async fn handle(St(m): St<Mock>, req: Req) -> axum::response::Response {
            let path = req.uri().path().to_string();
            let headers = req.headers().clone();
            let bytes = req.into_body().collect().await.unwrap().to_bytes();
            let body: Value = serde_json::from_slice(&bytes).unwrap();
            m.requests
                .lock()
                .unwrap()
                .push((path.clone(), headers.clone(), body));
            let h = |k: &str| headers.get(k).map(|v| v.to_str().unwrap().to_string());
            let key = h("x-api-key")
                .or(h("x-goog-api-key"))
                .or(h("authorization").map(|v| v.trim_start_matches("Bearer ").to_string()))
                .unwrap();
            let text = m.reply.lock().unwrap().clone();
            match key.as_str() {
                "bad" => (
                    StatusCode::UNAUTHORIZED,
                    axum::Json(json!({"error": {"message": "invalid key"}})),
                )
                    .into_response(),
                "html" => (StatusCode::BAD_GATEWAY, "<html>oops</html>").into_response(),
                "refuse" => axum::Json(json!({"stop_reason": "refusal", "content": []}))
                    .into_response(),
                "empty" => axum::Json(json!({})).into_response(),
                _ if path.starts_with("/v1/messages") => axum::Json(json!({
                    "stop_reason": "end_turn",
                    "content": [{"type": "thinking", "thinking": ""}, {"type": "text", "text": text}],
                }))
                .into_response(),
                _ if path.starts_with("/v1beta/") => axum::Json(json!({
                    "candidates": [{"content": {"parts": [{"text": text}]}}],
                }))
                .into_response(),
                _ => axum::Json(json!({"choices": [{"message": {"content": text}}]}))
                    .into_response(),
            }
        }
        let m = Mock::default();
        let app = Router::new().fallback(handle).with_state(m.clone());
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let url = format!("http://{}/", listener.local_addr().unwrap());
        tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
        (m, url)
    }

    fn set(&self, reply: &str) {
        *self.reply.lock().unwrap() = reply.to_string();
    }

    fn last(&self) -> (String, axum::http::HeaderMap, Value) {
        self.requests.lock().unwrap().last().unwrap().clone()
    }
}

impl T {
    async fn ai_put(&self, admin: &str, body: Value) -> Res {
        self.call("PUT", "/api/admin/ai", Some(admin), Some(body))
            .await
    }

    /// Jalankan analisis lalu tunggu selesai; mengembalikan konfigurasi akhir.
    async fn ai_run(&self, admin: &str) -> Value {
        let r = self
            .call("POST", "/api/admin/ai/analyze", Some(admin), None)
            .await;
        assert_eq!(r.status, StatusCode::OK, "{}", r.json());
        for _ in 0..200 {
            let c = self.get("/api/admin/ai", Some(admin)).await.json();
            if c["status"] != "running" {
                return c;
            }
            tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        }
        panic!("analisis AI tidak selesai");
    }
}

#[sqlx::test]
async fn ai_settings_and_catalog_analysis(db: PgPool) {
    let (mock, url) = Mock::start().await;
    let t = setup_cfg(db, true, Some(url)).await;
    let (a, u) = t.admin_and_user().await;

    let c = t.get("/api/admin/ai", Some(&a)).await.json();
    assert_eq!(
        (
            c["active"].clone(),
            c["status"].as_str(),
            c["mixes"].clone()
        ),
        (Value::Null, Some("idle"), json!([]))
    );
    let ids: Vec<&str> = c["providers"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| p["id"].as_str().unwrap())
        .collect();
    assert_eq!(ids, ["deepseek", "anthropic", "openai", "gemini"]);
    assert_eq!(c["providers"][1]["model"], "claude-opus-5-5");
    assert_eq!(c["providers"][1]["has_key"], false);

    // Validasi.
    let r = t
        .call("POST", "/api/admin/ai/analyze", Some(&a), None)
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "No active AI provider")
    );
    let r = t.ai_put(&a, json!({"provider": "grok"})).await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "Unknown AI provider")
    );
    let r = t
        .ai_put(&a, json!({"provider": "openai", "active": true}))
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "API key is required")
    );

    // Simpan key + aktifkan; key tidak pernah dikirim balik utuh.
    let r = t
        .ai_put(
            &a,
            json!({"provider": "openai", "api_key": " sk-test-1234 ", "model": "gpt-x", "active": true}),
        )
        .await
        .json();
    assert_eq!(r["active"], "openai");
    let openai = &r["providers"][2];
    assert_eq!(
        (
            openai["has_key"].clone(),
            openai["key_hint"].clone(),
            openai["model"].clone()
        ),
        (json!(true), json!("…1234"), json!("gpt-x"))
    );
    assert!(!r.to_string().contains("sk-test"));
    let r = t
        .ai_put(&a, json!({"provider": "openai", "model": ""}))
        .await
        .json();
    assert_eq!(
        r["providers"][2]["model"], "gpt-5-mini",
        "kosong = model default"
    );

    // Belum ada lagu.
    let c = t.ai_run(&a).await;
    assert_eq!(
        (c["status"].as_str(), c["message"].as_str()),
        (Some("error"), Some("Belum ada lagu untuk dianalisis"))
    );

    let mp3 = mp3_bytes(200);
    let mut song = HashMap::new();
    for (title, artist, genre) in [
        ("Secukupnya", "Hindia", "Indie"),
        ("Tarot", ".Feast", "Rock"),
        ("Hati-Hati di Jalan", "Tulus", "Pop"),
        ("Gajah", "Tulus", ""),
        ("Ribuan Memori", "Lomba Sihir", ""),
    ] {
        let r = t
            .multipart(
                "/api/songs/upload",
                Some(&a),
                &[
                    Part::text("title", title),
                    Part::text("artist", artist),
                    Part::text("genre", genre),
                    Part::file("audio_file", "s.mp3", "audio/mpeg", &mp3),
                ],
            )
            .await;
        song.insert(title, r.json()["id"].as_i64().unwrap());
    }
    let id = |t: &str| song[t];
    let plan = json!({
        "mixes": [
            // Nama tanpa awalan "Mix " dilengkapi; id asing & duplikat dibuang.
            {"name": "Baskara Putra", "song_ids": [id("Secukupnya"), id("Tarot"), id("Ribuan Memori"), id("Tarot"), 9999]},
            {"name": "mix baskara putra", "song_ids": [id("Secukupnya"), id("Tarot"), id("Gajah")]},
            {"name": "Mix Lagu Cinta", "song_ids": [id("Hati-Hati di Jalan"), id("Gajah"), id("Secukupnya")]},
            {"name": "Mix Kurang", "song_ids": [id("Gajah"), 9999]},
            {"name": "  ", "song_ids": [id("Secukupnya"), id("Tarot"), id("Gajah")]},
            {"name": "Mix Pop", "song_ids": [id("Hati-Hati di Jalan"), id("Gajah"), id("Tarot")]},
        ],
        "genres": {
            id("Gajah").to_string(): ["Pop", "pop", "Ballad"],
            id("Tarot").to_string(): ["Metal"],
            "abc": ["Jazz"],
            id("Ribuan Memori").to_string(): [],
        }
    });
    mock.set(&format!("Berikut hasilnya:\n```json\n{plan}\n```"));
    let c = t.ai_run(&a).await;
    assert_eq!(
        (c["status"].as_str(), c["message"].as_str()),
        (Some("done"), Some("3 mix dibuat, 1 lagu mendapat genre"))
    );
    assert_eq!(
        c["mixes"],
        json!([
            {"name": "Mix Baskara Putra", "song_count": 3},
            {"name": "Mix Lagu Cinta", "song_count": 3},
            {"name": "Mix Pop", "song_count": 3},
        ])
    );
    let (path, headers, body) = mock.last();
    assert_eq!(path, "/v1/chat/completions");
    assert_eq!(headers["authorization"], "Bearer sk-test-1234");
    assert_eq!(body["model"], "gpt-5-mini");
    assert!(
        body["messages"][1]["content"]
            .as_str()
            .unwrap()
            .contains("|Tarot|.Feast||Rock")
    );
    // Genre kosong diisi AI; genre isian admin (Tarot) tidak ditimpa.
    let songs = t.get("/api/songs", None).await.json();
    assert_eq!(songs[3]["genre"], "Pop, Ballad");
    assert_eq!(songs[1]["genre"], "Rock");

    // Beranda: mix AI paling cocok dulu; "Mix Pop" AI kalah dari mix genre favorit.
    for title in ["Hati-Hati di Jalan", "Gajah"] {
        t.call(
            "POST",
            &format!("/api/songs/{}/play", id(title)),
            Some(&u),
            None,
        )
        .await;
    }
    let h = t.get("/api/me/home", Some(&u)).await.json();
    let mixes: Vec<(&str, &str)> = h["sections"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|s| s["key"].as_str().unwrap().ends_with("_mix"))
        .map(|s| (s["key"].as_str().unwrap(), s["title"].as_str().unwrap()))
        .collect();
    let ai: Vec<&str> = mixes
        .iter()
        .filter(|m| m.0 == "ai_mix")
        .map(|m| m.1)
        .collect();
    assert_eq!(ai, ["Mix Lagu Cinta", "Mix Baskara Putra"]);
    assert!(mixes.contains(&("genre_mix", "Mix Pop")));

    // Satu analisis sekaligus; status "running" yang basi dianggap gagal.
    sqlx::query("UPDATE settings SET value = 'running' WHERE key = 'ai_state'")
        .execute(&t.state.db)
        .await
        .unwrap();
    let r = t
        .call("POST", "/api/admin/ai/analyze", Some(&a), None)
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::CONFLICT, "Analysis already running")
    );
    sqlx::query("UPDATE settings SET value = '0' WHERE key = 'ai_started'")
        .execute(&t.state.db)
        .await
        .unwrap();
    let c = t.get("/api/admin/ai", Some(&a)).await.json();
    assert_eq!(
        (c["status"].as_str(), c["message"].as_str()),
        (
            Some("error"),
            Some("Analisis terhenti sebelum selesai; jalankan lagi.")
        )
    );

    // Kegagalan dari AI/provider dilaporkan ke admin; mix lama tetap.
    let fails = [
        (
            "openai",
            "bad",
            "Provider AI menolak (401 Unauthorized): invalid key",
        ),
        ("openai", "html", "Respons provider AI tidak bisa dibaca"),
        ("anthropic", "refuse", "AI menolak permintaan analisis"),
        ("gemini", "empty", "Respons AI tidak berisi teks"),
    ];
    for (provider, key, msg) in fails {
        t.ai_put(
            &a,
            json!({"provider": provider, "api_key": key, "active": true}),
        )
        .await;
        let c = t.ai_run(&a).await;
        assert_eq!(c["status"], "error");
        assert!(c["message"].as_str().unwrap().starts_with(msg), "{c}");
        assert_eq!(c["mixes"].as_array().unwrap().len(), 3);
    }
    t.ai_put(
        &a,
        json!({"provider": "deepseek", "api_key": "k", "active": true}),
    )
    .await;
    mock.set("maaf, tidak bisa");
    let c = t.ai_run(&a).await;
    assert!(
        c["message"]
            .as_str()
            .unwrap()
            .starts_with("Respons AI bukan JSON yang valid")
    );
    mock.set(r#"{"mixes": [{"name": "Mix Kosong", "song_ids": []}]}"#);
    assert_eq!(
        t.ai_run(&a).await["message"],
        "AI tidak menghasilkan mix yang valid"
    );

    // Format tiap provider.
    let one = json!({"mixes": [{"name": "Mix Indie", "song_ids": [id("Secukupnya"), id("Tarot"), id("Gajah")]}]});
    mock.set(&one.to_string());
    assert_eq!(
        t.ai_run(&a).await["mixes"],
        json!([{"name": "Mix Indie", "song_count": 3}])
    );
    assert_eq!(mock.last().0, "/v1/chat/completions");

    t.ai_put(
        &a,
        json!({"provider": "gemini", "api_key": "g-key", "active": true}),
    )
    .await;
    assert_eq!(t.ai_run(&a).await["status"], "done");
    let (path, headers, body) = mock.last();
    assert_eq!(path, "/v1beta/models/gemini-2.5-flash:generateContent");
    assert_eq!(headers["x-goog-api-key"], "g-key");
    assert_eq!(
        body["generationConfig"]["responseMimeType"],
        "application/json"
    );

    t.ai_put(
        &a,
        json!({"provider": "anthropic", "api_key": "a-key", "active": true}),
    )
    .await;
    assert_eq!(t.ai_run(&a).await["status"], "done");
    let (path, headers, body) = mock.last();
    assert_eq!(path, "/v1/messages");
    assert_eq!(
        (
            headers["x-api-key"].to_str().unwrap(),
            headers["anthropic-version"].to_str().unwrap()
        ),
        ("a-key", "2023-06-01")
    );
    assert_eq!(headers["anthropic-beta"], "server-side-fallback-2026-07-01");
    assert_eq!(
        (body["model"].as_str(), body["fallbacks"].as_str()),
        (Some("claude-opus-5-5"), Some("default"))
    );
    // Model pilihan admin: tanpa fitur khusus model default.
    t.ai_put(
        &a,
        json!({"provider": "anthropic", "model": "claude-haiku-4-5"}),
    )
    .await;
    assert_eq!(t.ai_run(&a).await["status"], "done");
    let (_, headers, body) = mock.last();
    assert!(headers.get("anthropic-beta").is_none() && body.get("fallbacks").is_none());
    assert_eq!(body["model"], "claude-haiku-4-5");

    // Nonaktifkan: lewat active=false, atau dengan menghapus key provider aktif.
    let r = t
        .ai_put(&a, json!({"provider": "anthropic", "active": false}))
        .await
        .json();
    assert_eq!(r["active"], Value::Null);
    t.ai_put(&a, json!({"provider": "gemini", "active": true}))
        .await;
    t.ai_put(&a, json!({"provider": "openai", "api_key": ""}))
        .await;
    let r = t
        .ai_put(&a, json!({"provider": "gemini", "api_key": ""}))
        .await
        .json();
    assert_eq!(
        (r["active"].clone(), r["providers"][3]["has_key"].clone()),
        (Value::Null, json!(false))
    );
}

#[sqlx::test]
async fn ai_provider_unreachable(db: PgPool) {
    let t = setup_cfg(db, true, Some("http://127.0.0.1:1".into())).await;
    let a = t.admin().await;
    t.upload_song(&a, "S", None).await;
    t.ai_put(
        &a,
        json!({"provider": "deepseek", "api_key": "k", "active": true}),
    )
    .await;
    let c = t.ai_run(&a).await;
    assert!(
        c["message"]
            .as_str()
            .unwrap()
            .starts_with("Gagal menghubungi provider AI"),
        "{c}"
    );
}

impl T {
    async fn ai_user(&self, admin: &str, id: i64) -> Value {
        self.get("/api/admin/ai/users", Some(admin))
            .await
            .json()
            .as_array()
            .unwrap()
            .iter()
            .find(|u| u["id"] == id)
            .unwrap()
            .clone()
    }

    /// Analisis personal seorang user lalu tunggu selesai.
    async fn ai_run_user(&self, admin: &str, id: i64) -> Value {
        let r = self
            .call(
                "POST",
                &format!("/api/admin/ai/users/{id}/analyze"),
                Some(admin),
                None,
            )
            .await;
        assert_eq!(r.status, StatusCode::OK, "{}", r.json());
        for _ in 0..200 {
            let u = self.ai_user(admin, id).await;
            if u["state"] != "running" {
                return u;
            }
            tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        }
        panic!("analisis AI user tidak selesai");
    }

    async fn user_id(&self, token: &str) -> i64 {
        self.get("/api/users/me", Some(token)).await.json()["id"]
            .as_i64()
            .unwrap()
    }
}

#[sqlx::test]
async fn ai_personalization_per_user(db: PgPool) {
    let (mock, url) = Mock::start().await;
    let t = setup_cfg(db, true, Some(url)).await;
    let (a, u) = t.admin_and_user().await;
    let v = t.user("v@test.com", "v", "pass123").await;
    let (uid, vid) = (t.user_id(&u).await, t.user_id(&v).await);
    let mut song = vec![];
    for title in ["S1", "S2", "S3", "S4", "S5"] {
        song.push(
            t.upload_song(&a, title, None).await.json()["id"]
                .as_i64()
                .unwrap(),
        );
    }

    let list = t.get("/api/admin/ai/users", Some(&a)).await.json();
    assert_eq!(list.as_array().unwrap().len(), 3);
    let st = t.ai_user(&a, uid).await;
    assert_eq!(
        (
            st["username"].as_str(),
            st["state"].as_str(),
            st["plays"].as_i64()
        ),
        (Some("user1"), Some("idle"), Some(0))
    );
    assert_eq!(st["analyzed_at"], Value::Null);

    let r = t
        .call("POST", "/api/admin/ai/users/9999/analyze", Some(&a), None)
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::NOT_FOUND, "User not found")
    );
    let r = t
        .call(
            "POST",
            &format!("/api/admin/ai/users/{uid}/analyze"),
            Some(&a),
            None,
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::BAD_REQUEST, "No active AI provider")
    );
    t.ai_put(
        &a,
        json!({"provider": "openai", "api_key": "k", "active": true}),
    )
    .await;

    // User tanpa riwayat dengar.
    let st = t.ai_run_user(&a, vid).await;
    assert_eq!(
        (st["state"].as_str(), st["message"].as_str()),
        (Some("error"), Some("User belum punya riwayat dengar"))
    );

    for _ in 0..2 {
        t.call(
            "POST",
            &format!("/api/songs/{}/play", song[0]),
            Some(&u),
            None,
        )
        .await;
    }
    t.call(
        "PUT",
        &format!("/api/songs/{}/like", song[1]),
        Some(&u),
        None,
    )
    .await;
    mock.set(
        &json!({
            "recommended": [song[0], song[2], song[3], 9999, song[2]],
            "mixes": [
                {"name": "Galau Malam", "song_ids": [song[0], song[1], song[2]]},
                {"name": "Mix Kurang", "song_ids": [song[0]]},
            ]
        })
        .to_string(),
    );
    let st = t.ai_run_user(&a, uid).await;
    assert_eq!(
        (
            st["state"].as_str(),
            st["message"].as_str(),
            st["plays"].as_i64()
        ),
        (
            Some("done"),
            Some("1 mix pribadi, 3 lagu rekomendasi"),
            Some(2)
        )
    );
    assert!(st["analyzed_at"].as_i64().unwrap() > 0);
    let prompt = mock.last().2["messages"][1]["content"]
        .as_str()
        .unwrap()
        .to_string();
    assert!(prompt.contains(&format!("Sering diputar (id×jumlah): {}×2", song[0])));
    assert!(prompt.contains(&format!("Disukai: {}", song[1])));
    assert!(prompt.contains(&format!("Baru diputar: {}", song[0])));
    assert!(prompt.contains("|S5|Artist|Album|"));

    // Beranda: AI & statistik bergantian (yang sudah diputar dibuang); mix pribadi dulu.
    let h = t.get("/api/me/home", Some(&u)).await.json();
    let titles = |sec: &Value| -> Vec<String> {
        sec["songs"]
            .as_array()
            .unwrap()
            .iter()
            .map(|s| s["title"].as_str().unwrap().to_string())
            .collect()
    };
    assert_eq!(h["sections"][0]["key"], "for_you");
    assert_eq!(titles(&h["sections"][0])[0], "S3");
    assert_eq!(titles(&h["sections"][0])[2], "S4");
    let first_mix = h["sections"]
        .as_array()
        .unwrap()
        .iter()
        .find(|s| s["key"].as_str().unwrap().ends_with("_mix"))
        .unwrap();
    assert_eq!(
        (first_mix["key"].as_str(), first_mix["title"].as_str()),
        (Some("personal_mix"), Some("Mix Galau Malam"))
    );
    assert_eq!(titles(first_mix), ["S1", "S2", "S3"]);
    // User lain tidak melihat hasil personal user ini.
    let hv = t.get("/api/me/home", Some(&v)).await.json();
    assert!(!hv.to_string().contains("Mix Galau Malam"));

    // Hasil kosong ditolak; hasil lama tetap.
    mock.set(r#"{"recommended": [9999], "mixes": []}"#);
    let st = t.ai_run_user(&a, uid).await;
    assert_eq!(
        st["message"],
        "AI tidak menghasilkan rekomendasi yang valid"
    );
    assert!(
        t.get("/api/me/home", Some(&u))
            .await
            .json()
            .to_string()
            .contains("Mix Galau Malam")
    );

    // Satu analisis per user sekaligus; "running" basi dilaporkan error.
    sqlx::query("UPDATE user_ai SET state = 'running', started_at = $2 WHERE user_id = $1")
        .bind(uid)
        .bind(i64::MAX / 2)
        .execute(&t.state.db)
        .await
        .unwrap();
    let r = t
        .call(
            "POST",
            &format!("/api/admin/ai/users/{uid}/analyze"),
            Some(&a),
            None,
        )
        .await;
    assert_eq!(
        (r.status, r.detail().as_str()),
        (StatusCode::CONFLICT, "Analysis already running")
    );
    sqlx::query("UPDATE user_ai SET started_at = 0 WHERE user_id = $1")
        .bind(uid)
        .execute(&t.state.db)
        .await
        .unwrap();
    let st = t.ai_user(&a, uid).await;
    assert_eq!(
        (st["state"].as_str(), st["message"].as_str()),
        (
            Some("error"),
            Some("Analisis terhenti sebelum selesai; jalankan lagi.")
        )
    );

    // Jadwal otomatis.
    for bad in [-1, 721] {
        let r = t
            .call(
                "PUT",
                "/api/admin/ai/schedule",
                Some(&a),
                Some(json!({"auto_hours": bad})),
            )
            .await;
        assert_eq!(
            (r.status, r.detail().as_str()),
            (
                StatusCode::BAD_REQUEST,
                "auto_hours must be between 0 and 720"
            )
        );
    }
    assert_eq!(beatify::ai_auto_tick(&t.state).await.unwrap(), 0, "mati");
    let r = t
        .call(
            "PUT",
            "/api/admin/ai/schedule",
            Some(&a),
            Some(json!({"auto_hours": 6})),
        )
        .await;
    assert_eq!(r.json()["auto_hours"], 6);
    assert_eq!(
        t.get("/api/admin/ai", Some(&a)).await.json()["auto_hours"],
        6
    );
    // u: punya putaran setelah analisis terakhir (analyzed_at direset) & lama tidak dicoba.
    // v: tidak pernah memutar lagu → dilewati.
    sqlx::query("UPDATE user_ai SET analyzed_at = 0 WHERE user_id = $1")
        .bind(uid)
        .execute(&t.state.db)
        .await
        .unwrap();
    // Putaran terakhir > 24 jam lalu → user tidak aktif, dilewati.
    sqlx::query("UPDATE plays SET played_at = played_at - 2 * 86400")
        .execute(&t.state.db)
        .await
        .unwrap();
    assert_eq!(
        beatify::ai_auto_tick(&t.state).await.unwrap(),
        0,
        "tidak aktif"
    );
    sqlx::query("UPDATE plays SET played_at = played_at + 2 * 86400")
        .execute(&t.state.db)
        .await
        .unwrap();
    mock.set(&json!({"recommended": [song[4]]}).to_string());
    assert_eq!(beatify::ai_auto_tick(&t.state).await.unwrap(), 1);
    let st = t.ai_user(&a, uid).await;
    assert_eq!(st["message"], "0 mix pribadi, 1 lagu rekomendasi");
    assert_eq!(
        beatify::ai_auto_tick(&t.state).await.unwrap(),
        0,
        "baru saja dicoba"
    );
    t.ai_put(&a, json!({"provider": "openai", "active": false}))
        .await;
    sqlx::query("UPDATE user_ai SET started_at = 0, analyzed_at = 0")
        .execute(&t.state.db)
        .await
        .unwrap();
    assert_eq!(
        beatify::ai_auto_tick(&t.state).await.unwrap(),
        0,
        "tanpa provider aktif"
    );
}

#[sqlx::test]
async fn admin_songs_paginated(db: PgPool) {
    let t = setup(db).await;
    let a = t.admin().await;
    for title in ["Satu", "Dua", "Tiga"] {
        t.upload_song(&a, title, None).await;
    }
    let titles = |r: &Res| -> Vec<String> {
        r.json()
            .as_array()
            .unwrap()
            .iter()
            .map(|s| s["title"].as_str().unwrap().to_string())
            .collect()
    };
    // Terbaru dulu; total di header.
    let r = t.get("/api/admin/songs?limit=2", Some(&a)).await;
    assert_eq!(titles(&r), ["Tiga", "Dua"]);
    assert_eq!(r.headers["x-total-count"], "3");
    let r = t.get("/api/admin/songs?limit=2&skip=2", Some(&a)).await;
    assert_eq!(titles(&r), ["Satu"]);
    let r = t.get("/api/admin/songs?q=TIG", Some(&a)).await;
    assert_eq!(titles(&r), ["Tiga"]);
    assert_eq!(r.headers["x-total-count"], "1");
}

// ---------- MCP ----------

impl T {
    async fn rpc(&self, token: &str, method: &str, params: Value) -> Value {
        let body = json!({"jsonrpc": "2.0", "id": 1, "method": method, "params": params});
        let res = self.call("POST", "/mcp", Some(token), Some(body)).await;
        assert_eq!(res.status, StatusCode::OK);
        res.json()
    }

    /// Panggil tool; (isError, teks hasil).
    async fn tool(&self, token: &str, name: &str, args: Value) -> (bool, String) {
        let r = self
            .rpc(
                token,
                "tools/call",
                json!({"name": name, "arguments": args}),
            )
            .await;
        let r = &r["result"];
        (
            r["isError"].as_bool().unwrap(),
            r["content"][0]["text"].as_str().unwrap().to_string(),
        )
    }

    async fn mcp_token(&self, jwt: &str) -> String {
        let res = self
            .call("POST", "/api/users/me/mcp-token", Some(jwt), None)
            .await;
        assert_eq!(res.status, StatusCode::OK);
        res.json()["token"].as_str().unwrap().to_string()
    }
}

#[sqlx::test]
async fn mcp_token_create_rotate_revoke(db: PgPool) {
    let t = setup(db).await;
    let (_, user) = t.admin_and_user().await;
    let first = t.mcp_token(&user).await;
    assert!(first.starts_with("bfy_") && first.len() == 68);
    assert_eq!(t.me(&first).await["username"], "user1");

    // Token baru menggantikan yang lama.
    let second = t.mcp_token(&user).await;
    assert_eq!(
        t.get("/api/users/me", Some(&first)).await.status,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(t.me(&second).await["username"], "user1");

    let res = t
        .call("DELETE", "/api/users/me/mcp-token", Some(&user), None)
        .await;
    assert_eq!(res.json()["message"], "MCP token revoked");
    let res = t.get("/api/users/me", Some(&second)).await;
    assert_eq!(res.status, StatusCode::UNAUTHORIZED);
    assert_eq!(res.detail(), "Could not validate credentials");
}

#[sqlx::test]
async fn mcp_protocol_and_role_filtered_tools(db: PgPool) {
    let t = setup(db).await;
    let (admin, user) = t.admin_and_user().await;
    let (admin, user) = (t.mcp_token(&admin).await, t.mcp_token(&user).await);

    let init = t
        .rpc(
            &user,
            "initialize",
            json!({"protocolVersion": "2025-03-26"}),
        )
        .await;
    assert_eq!(init["id"], 1);
    assert_eq!(init["result"]["protocolVersion"], "2025-03-26");
    assert_eq!(init["result"]["serverInfo"]["name"], "beatify");
    let instructions = init["result"]["instructions"].as_str().unwrap();
    assert!(instructions.contains("Your role: user"));
    assert!(instructions.contains("https://api.test/api/songs/upload"));
    let init = t.rpc(&user, "initialize", json!({})).await;
    assert_eq!(init["result"]["protocolVersion"], "2025-06-18");

    assert_eq!(t.rpc(&user, "ping", json!({})).await["result"], json!({}));
    assert_eq!(
        t.rpc(&user, "nope", json!({})).await["error"]["code"],
        -32601
    );

    // Notifikasi tidak dibalas.
    let note = json!({"jsonrpc": "2.0", "method": "notifications/initialized"});
    let res = t.call("POST", "/mcp", Some(&user), Some(note)).await;
    assert_eq!(res.status, StatusCode::ACCEPTED);
    assert!(res.body.is_empty());

    let res = t.call("POST", "/mcp", None, Some(json!({}))).await;
    assert_eq!(res.status, StatusCode::UNAUTHORIZED);

    let names = |v: Value| -> Vec<String> {
        v["result"]["tools"]
            .as_array()
            .unwrap()
            .iter()
            .map(|t| t["name"].as_str().unwrap().to_string())
            .collect()
    };
    let user_tools = names(t.rpc(&user, "tools/list", json!({})).await);
    let admin_tools = names(t.rpc(&admin, "tools/list", json!({})).await);
    assert!(user_tools.contains(&"list_songs".to_string()));
    assert!(!user_tools.contains(&"upload_song".to_string()));
    assert!(admin_tools.contains(&"upload_song".to_string()));
    assert!(admin_tools.len() > user_tools.len());
    let list = t.rpc(&admin, "tools/list", json!({})).await;
    let upload = list["result"]["tools"]
        .as_array()
        .unwrap()
        .iter()
        .find(|t| t["name"] == "upload_song")
        .unwrap()
        .clone();
    assert_eq!(
        upload["inputSchema"]["required"],
        json!(["title", "artist", "audio_file_url"])
    );
    assert_eq!(
        upload["inputSchema"]["properties"]["genre"]["type"],
        "string"
    );
}

#[sqlx::test]
async fn mcp_tools_forward_to_api_with_caller_rights(db: PgPool) {
    let t = setup(db).await;
    let (admin_jwt, user_jwt) = t.admin_and_user().await;
    t.upload_song(&admin_jwt, "Hello", None).await;
    let user = t.mcp_token(&user_jwt).await;

    let (err, songs) = t.tool(&user, "list_songs", json!({})).await;
    assert!(!err);
    assert!(songs.contains("\"Hello\""));
    let (_, songs) = t
        .tool(&user, "list_songs", json!({"q": "zzz", "limit": 5}))
        .await;
    assert_eq!(songs, "[]");

    let (err, playlist) = t
        .tool(&user, "create_playlist", json!({"name": "Mix"}))
        .await;
    assert!(!err);
    let id = serde_json::from_str::<Value>(&playlist).unwrap()["id"].clone();
    let (err, renamed) = t
        .tool(&user, "rename_playlist", json!({"id": id, "name": "Mix 2"}))
        .await;
    assert!(!err, "{renamed}");
    assert!(renamed.contains("Mix 2"));

    // Hak akses tetap dicek oleh route asli.
    let (err, text) = t.tool(&user, "list_users", json!({})).await;
    assert!(err);
    assert!(text.starts_with("HTTP 403:"));
    let (err, text) = t.tool(&user, "rename_playlist", json!({"name": "x"})).await;
    assert!(err);
    assert_eq!(text, "Missing argument: id");
    let (err, text) = t.tool(&user, "nope", json!({})).await;
    assert!(err);
    assert_eq!(text, "Unknown tool: nope");
    let (err, text) = t
        .tool(
            &user,
            "upload_song",
            json!({"title": "a", "artist": "b", "audio_file_url": "http://x/a.mp3"}),
        )
        .await;
    assert!(err);
    assert!(text.contains("admin only"));
}

async fn file_server() -> String {
    use axum::routing::get;
    let mp3 = mp3_bytes(40);
    let app = Router::new()
        .route("/files/track.mp3", get(move || async move { mp3 }))
        .route(
            "/cover.png",
            get(|| async { ([(header::CONTENT_TYPE, "image/png")], png(4, 4)) }),
        )
        .route(
            "/big.mp3",
            get(|| async { vec![0u8; 100 * 1024 * 1024 + 1] }),
        );
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("http://{}", listener.local_addr().unwrap());
    tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
    url
}

#[sqlx::test]
async fn mcp_admin_uploads_song_from_urls(db: PgPool) {
    let t = setup(db).await;
    let admin = t.admin().await;
    let admin = t.mcp_token(&admin).await;
    let files = file_server().await;

    let (err, song) = t
        .tool(
            &admin,
            "upload_song",
            json!({
                "title": "Track 1", "artist": "Band", "album": "Debut", "genre": "Rock",
                "audio_file_url": format!("{files}/files/track.mp3?dl=1"),
                "cover_image_url": format!("{files}/cover.png"),
            }),
        )
        .await;
    assert!(!err, "{song}");
    let song: Value = serde_json::from_str(&song).unwrap();
    assert_eq!(song["album"], "Debut");
    assert_eq!(song["duration"], 1);
    assert!(
        song["file_url"]
            .as_str()
            .unwrap()
            .contains("/api/songs/stream/")
    );
    assert!(song["cover_image_url"].as_str().unwrap().ends_with(".webp"));

    let upload = |url: String| json!({"title": "x", "artist": "y", "audio_file_url": url});
    let (err, text) = t
        .tool(&admin, "upload_song", upload("ftp://x/a.mp3".into()))
        .await;
    assert!(err);
    assert!(text.ends_with("only http(s) URLs are supported"));
    let (err, text) = t
        .tool(
            &admin,
            "upload_song",
            upload(format!("{files}/missing.mp3")),
        )
        .await;
    assert!(err);
    assert!(text.contains("404"));
    let (err, text) = t
        .tool(&admin, "upload_song", upload(format!("{files}/big.mp3")))
        .await;
    assert!(err);
    assert!(text.ends_with("file is larger than 100 MB"));
    // Koneksi putus di tengah unduhan.
    let raw = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let cut = format!("http://{}/a.mp3", raw.local_addr().unwrap());
    tokio::spawn(async move {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let (mut sock, _) = raw.accept().await.unwrap();
        let _ = sock.read(&mut [0u8; 4096]).await;
        let head = "HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\nshort";
        sock.write_all(head.as_bytes()).await.unwrap();
    });
    let (err, text) = t.tool(&admin, "upload_song", upload(cut)).await;
    assert!(err);
    assert!(text.starts_with("Download"), "{text}");
    // Error dari route upload diteruskan apa adanya.
    let (err, text) = t
        .tool(&admin, "upload_song", json!({"title": "x", "artist": "y"}))
        .await;
    assert!(err);
    assert!(text.contains("Field required: audio_file"));
}
