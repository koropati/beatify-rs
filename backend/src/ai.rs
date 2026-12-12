//! Analisis katalog lagu oleh AI. Admin menyimpan API key per provider
//! (DeepSeek, Anthropic, OpenAI, Gemini), memilih satu yang aktif, lalu memicu
//! analisis: AI mengelompokkan lagu menjadi mix bernama unik (per penyanyi termasuk
//! band/proyek lainnya, per genre, campuran genre, tema/mood) dan melengkapi genre
//! lagu yang masih kosong. Mix dipakai beranda semua user.
//!
//! Personalisasi per user: AI membaca riwayat dengar seorang user (sering diputar,
//! disukai, baru diputar) dan memilih rekomendasi + mix pribadi; beranda menggabungkan
//! hasil ini dengan rekomendasi statistik. Dipicu admin per user, atau otomatis
//! ([auto_tick]) tiap `ai_auto_hours` jam untuk user aktif yang memutar lagu baru sejak
//! analisis terakhirnya.
//!
//! Analisis berjalan di latar belakang (bisa lebih dari batas 100 detik Cloudflare);
//! status katalog disimpan di tabel settings, status per user di tabel user_ai.

use std::{collections::HashSet, time::Duration};

use anyhow::Context;
use axum::{
    Json,
    extract::{Path, State},
    http::StatusCode,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sqlx::FromRow;

use crate::{
    ApiResult, AppState, JsonIn,
    auth::{CurrentUser, now},
    err, settings,
    songs::normalize_genres,
};

/// (id, nama, model default). Model bisa diganti admin.
const PROVIDERS: [(&str, &str, &str); 4] = [
    ("deepseek", "DeepSeek", "deepseek-chat"),
    ("anthropic", "Anthropic", ANTHROPIC_MODEL),
    ("openai", "OpenAI", "gpt-5-mini"),
    ("gemini", "Gemini", "gemini-2.5-flash"),
];
const ANTHROPIC_MODEL: &str = "claude-opus-5-5";
/// Analisis yang "berjalan" lebih lama dari ini dianggap mati (mis. server restart).
const STALE: i64 = 20 * 60;
// ponytail: katalog dikirim utuh dalam satu prompt; di atas ini perlu dipecah per batch.
const MAX_SONGS: i64 = 1500;
const MAX_MIXES: usize = 30;
const MAX_MIX_SONGS: usize = 50;
const MAX_USER_MIXES: usize = 6;
const MAX_RECOMMENDED: usize = 50;
/// User yang dianalisis otomatis per putaran jadwal (berurutan, satu per satu).
const AUTO_BATCH: i64 = 20;
/// User dianggap aktif bila memutar lagu dalam 24 jam terakhir; yang tidak aktif
/// dilewati jadwal otomatis dan ikut lagi begitu memutar lagu.
const ACTIVE_SECS: i64 = 24 * 3600;
/// Jadwal otomatis maksimal 30 hari.
const MAX_AUTO_HOURS: i64 = 720;

const PROMPT: &str = r#"Kamu kurator musik untuk aplikasi streaming. Kamu menerima katalog lagu, satu baris per lagu: id|judul|artis|album|genre.

Balas HANYA dengan JSON:
{"mixes": [{"name": "Mix ...", "song_ids": [1, 2, 3]}], "genres": {"<id>": ["Genre"]}}

Aturan mix:
- Nama unik, diawali "Mix ", singkat, mis. "Mix Indie", "Mix Baskara Putra", "Mix Lagu Cinta", "Mix Galau", "Mix Pop & Rock".
- Buat beragam jenis: per penyanyi (gabungkan semua band/proyeknya, mis. Baskara Putra = Hindia, .Feast, Lomba Sihir), per genre, campuran dua genre, dan lintas artis per tema atau mood (cinta, patah hati, semangat, santai, dll.).
- Pakai pengetahuanmu tentang artis, lirik, dan judul; jangan memasukkan lagu yang tidak kamu yakini cocok.
- Tiap mix 3-50 lagu, hanya id dari katalog. Satu lagu boleh masuk beberapa mix. Maksimal 30 mix.

Aturan genres: hanya untuk lagu yang kolom genrenya kosong, 1-3 genre per lagu; lewati bila tidak yakin."#;

const USER_PROMPT: &str = r#"Kamu kurator musik pribadi untuk satu user aplikasi streaming. Kamu menerima profil dengarnya (id lagu yang sering diputar beserta jumlahnya, yang disukai, dan yang baru diputar) serta katalog lagu, satu baris per lagu: id|judul|artis|album|genre.

Balas HANYA dengan JSON:
{"recommended": [1, 2, 3], "mixes": [{"name": "Mix ...", "song_ids": [1, 2, 3]}]}

- recommended: 10-30 lagu yang belum ia putar tetapi paling cocok dengan seleranya (artis, band lain sang penyanyi, genre, tema, mood), paling cocok dulu.
- mixes: 2-6 mix pribadi bernama unik diawali "Mix " yang menggambarkan seleranya, mis. "Mix Galau Malam", "Mix Indie Santai", "Mix Semangat Pagi". Tiap mix 3-50 lagu; boleh mencampur lagu favoritnya dengan temuan baru.
- Hanya id dari katalog; jangan memasukkan lagu yang tidak kamu yakini cocok."#;

#[derive(Serialize)]
pub struct ProviderOut {
    id: &'static str,
    name: &'static str,
    has_key: bool,
    /// Empat karakter terakhir API key; key utuh tidak pernah dikirim balik.
    key_hint: Option<String>,
    model: String,
    default_model: &'static str,
}

#[derive(Serialize, FromRow)]
pub struct MixOut {
    name: String,
    song_count: i64,
}

#[derive(Serialize)]
pub struct AiOut {
    active: Option<String>,
    /// idle, running, done, error.
    status: String,
    message: Option<String>,
    providers: Vec<ProviderOut>,
    mixes: Vec<MixOut>,
    /// Interval analisis otomatis per user (jam); 0 = mati.
    auto_hours: i64,
}

fn key_of(id: &str) -> String {
    format!("ai_key_{id}")
}

fn model_key(id: &str) -> String {
    format!("ai_model_{id}")
}

async fn clear(s: &AppState, key: &str) -> ApiResult<()> {
    sqlx::query("DELETE FROM settings WHERE key = $1")
        .bind(key)
        .execute(&s.db)
        .await?;
    Ok(())
}

/// Simpan nilai (di-trim); kosong = hapus.
async fn set_or_clear(s: &AppState, key: &str, value: &str) -> ApiResult<()> {
    match value.trim() {
        "" => clear(s, key).await,
        v => settings::write(s, key, v).await,
    }
}

async fn model(s: &AppState, id: &str, default: &str) -> ApiResult<String> {
    Ok(settings::read(s, &model_key(id))
        .await?
        .unwrap_or_else(|| default.to_string()))
}

async fn status(s: &AppState) -> ApiResult<String> {
    let state = settings::read(s, "ai_state").await?;
    let started: i64 = settings::read(s, "ai_started")
        .await?
        .and_then(|v| v.parse().ok())
        .unwrap_or(0);
    Ok(match state.as_deref() {
        Some("running") if now() - started > STALE => "error".into(),
        Some(v) => v.into(),
        None => "idle".into(),
    })
}

async fn config(s: &AppState) -> ApiResult<AiOut> {
    let mut providers = Vec::new();
    for (id, name, default_model) in PROVIDERS {
        let key = settings::read(s, &key_of(id)).await?;
        providers.push(ProviderOut {
            id,
            name,
            has_key: key.is_some(),
            key_hint: key.map(|k| {
                let start = k.char_indices().rev().nth(3).map_or(0, |(i, _)| i);
                format!("…{}", &k[start..])
            }),
            model: model(s, id, default_model).await?,
            default_model,
        });
    }
    let status = status(s).await?;
    let message = match status.as_str() {
        "error" if settings::read(s, "ai_state").await?.as_deref() == Some("running") => {
            Some("Analisis terhenti sebelum selesai; jalankan lagi.".into())
        }
        _ => settings::read(s, "ai_message").await?,
    };
    Ok(AiOut {
        active: settings::read(s, "ai_active").await?,
        status,
        message,
        providers,
        mixes: sqlx::query_as(
            "SELECT name, cardinality(song_ids)::BIGINT AS song_count FROM ai_mixes ORDER BY id",
        )
        .fetch_all(&s.db)
        .await?,
        auto_hours: auto_hours(s).await?,
    })
}

async fn auto_hours(s: &AppState) -> ApiResult<i64> {
    Ok(settings::read(s, "ai_auto_hours")
        .await?
        .and_then(|v| v.parse().ok())
        .unwrap_or(0))
}

/// Provider aktif beserta key & modelnya.
struct Cred {
    provider: String,
    key: String,
    model: String,
}

async fn active(s: &AppState) -> ApiResult<Option<Cred>> {
    let Some(provider) = settings::read(s, "ai_active").await? else {
        return Ok(None);
    };
    let default = PROVIDERS
        .iter()
        .find(|p| p.0 == provider)
        .map_or("", |p| p.2);
    Ok(Some(Cred {
        key: settings::read(s, &key_of(&provider))
            .await?
            .unwrap_or_default(),
        model: model(s, &provider, default).await?,
        provider,
    }))
}

async fn require_active(s: &AppState) -> ApiResult<Cred> {
    active(s)
        .await?
        .ok_or_else(|| err(StatusCode::BAD_REQUEST, "No active AI provider"))
}

pub async fn get(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
) -> ApiResult<Json<AiOut>> {
    admin.require_admin()?;
    Ok(Json(config(&s).await?))
}

#[derive(Deserialize)]
pub struct UpdateAi {
    provider: String,
    /// Kosong = hapus key (provider ikut nonaktif bila sedang aktif).
    api_key: Option<String>,
    /// Kosong = kembali ke model default.
    model: Option<String>,
    /// true = jadikan provider aktif (wajib punya key); false = nonaktifkan.
    active: Option<bool>,
}

/// Admin menyimpan API key/model provider dan memilih provider aktif.
pub async fn update(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    JsonIn(req): JsonIn<UpdateAi>,
) -> ApiResult<Json<AiOut>> {
    admin.require_admin()?;
    let id = PROVIDERS
        .iter()
        .map(|p| p.0)
        .find(|id| *id == req.provider)
        .ok_or_else(|| err(StatusCode::BAD_REQUEST, "Unknown AI provider"))?;
    if let Some(k) = &req.api_key {
        set_or_clear(&s, &key_of(id), k).await?;
    }
    if let Some(m) = &req.model {
        set_or_clear(&s, &model_key(id), m).await?;
    }
    let has_key = settings::read(&s, &key_of(id)).await?.is_some();
    let is_active = settings::read(&s, "ai_active").await?.as_deref() == Some(id);
    match req.active {
        Some(true) if !has_key => return Err(err(StatusCode::BAD_REQUEST, "API key is required")),
        Some(true) => settings::write(&s, "ai_active", id).await?,
        _ if is_active && (req.active == Some(false) || !has_key) => clear(&s, "ai_active").await?,
        _ => {}
    }
    Ok(Json(config(&s).await?))
}

/// Mulai analisis katalog dengan provider aktif (di latar belakang).
pub async fn analyze(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
) -> ApiResult<Json<AiOut>> {
    admin.require_admin()?;
    let cred = require_active(&s).await?;
    if status(&s).await? == "running" {
        return Err(err(StatusCode::CONFLICT, "Analysis already running"));
    }
    settings::write(&s, "ai_state", "running").await?;
    settings::write(&s, "ai_started", &now().to_string()).await?;
    clear(&s, "ai_message").await?;
    tokio::spawn(run(s.clone(), cred));
    Ok(Json(config(&s).await?))
}

async fn run(s: AppState, cred: Cred) {
    let (state, message) = outcome(analyze_catalog(&s, &cred).await);
    // Gagal menulis status = DB mati; status "running" lalu kedaluwarsa sendiri (STALE).
    let _ = settings::write(&s, "ai_message", &message).await;
    let _ = settings::write(&s, "ai_state", state).await;
}

fn outcome(r: anyhow::Result<String>) -> (&'static str, String) {
    match r {
        Ok(m) => ("done", m),
        Err(e) => {
            tracing::warn!("analisis AI: {e:#}");
            ("error", format!("{e:#}"))
        }
    }
}

#[derive(Deserialize)]
pub struct Schedule {
    auto_hours: i64,
}

/// Admin mengatur interval analisis otomatis per user (0 = mati).
pub async fn schedule(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    JsonIn(req): JsonIn<Schedule>,
) -> ApiResult<Json<AiOut>> {
    admin.require_admin()?;
    if !(0..=MAX_AUTO_HOURS).contains(&req.auto_hours) {
        return Err(err(
            StatusCode::BAD_REQUEST,
            "auto_hours must be between 0 and 720",
        ));
    }
    settings::write(&s, "ai_auto_hours", &req.auto_hours.to_string()).await?;
    Ok(Json(config(&s).await?))
}

// ---------- Per user ----------

#[derive(Serialize, FromRow)]
pub struct UserAiOut {
    id: i64,
    username: String,
    /// idle, running, done, error.
    state: String,
    message: Option<String>,
    /// Unix detik analisis terakhir yang berhasil.
    analyzed_at: Option<i64>,
    plays: i64,
}

async fn user_status(s: &AppState, user: Option<i64>) -> ApiResult<Vec<UserAiOut>> {
    // "running" yang basi (server restart di tengah analisis) dilaporkan sebagai error.
    Ok(sqlx::query_as(
        "SELECT u.id, u.username,
                CASE WHEN a.state = 'running' AND a.started_at < $1 THEN 'error'
                     ELSE COALESCE(a.state, 'idle') END AS state,
                CASE WHEN a.state = 'running' AND a.started_at < $1
                     THEN 'Analisis terhenti sebelum selesai; jalankan lagi.'
                     ELSE a.message END AS message,
                a.analyzed_at,
                (SELECT COUNT(*) FROM plays p WHERE p.user_id = u.id) AS plays
         FROM users u LEFT JOIN user_ai a ON a.user_id = u.id
         WHERE $2::BIGINT IS NULL OR u.id = $2 ORDER BY u.id",
    )
    .bind(now() - STALE)
    .bind(user)
    .fetch_all(&s.db)
    .await?)
}

/// Status personalisasi AI semua user.
pub async fn users(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
) -> ApiResult<Json<Vec<UserAiOut>>> {
    admin.require_admin()?;
    Ok(Json(user_status(&s, None).await?))
}

/// Admin memicu analisis personal seorang user (di latar belakang).
pub async fn analyze_user(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<UserAiOut>> {
    admin.require_admin()?;
    let status = user_status(&s, Some(id))
        .await?
        .pop()
        .ok_or_else(|| err(StatusCode::NOT_FOUND, "User not found"))?;
    let cred = require_active(&s).await?;
    if status.state == "running" {
        return Err(err(StatusCode::CONFLICT, "Analysis already running"));
    }
    start_user(&s, id).await?;
    let s2 = s.clone();
    tokio::spawn(async move { run_user(&s2, id, &cred).await });
    Ok(Json(user_status(&s, Some(id)).await?.remove(0)))
}

async fn start_user(s: &AppState, id: i64) -> Result<(), sqlx::Error> {
    sqlx::query(
        "INSERT INTO user_ai (user_id, state, started_at) VALUES ($1, 'running', $2)
         ON CONFLICT (user_id) DO UPDATE SET state = 'running', message = NULL, started_at = $2",
    )
    .bind(id)
    .bind(now())
    .execute(&s.db)
    .await?;
    Ok(())
}

async fn run_user(s: &AppState, id: i64, cred: &Cred) {
    let (state, message) = outcome(personalize(s, id, cred).await);
    // Gagal menulis status = DB mati; status "running" lalu kedaluwarsa sendiri (STALE).
    let _ = sqlx::query(
        "UPDATE user_ai SET state = $2, message = $3,
         analyzed_at = CASE WHEN $2 = 'done' THEN $4 ELSE analyzed_at END WHERE user_id = $1",
    )
    .bind(id)
    .bind(state)
    .bind(message)
    .bind(now())
    .execute(&s.db)
    .await;
}

/// Satu putaran jadwal: analisis ulang user aktif (memutar lagu dalam [ACTIVE_SECS])
/// yang memutar lagu baru sejak analisis terakhirnya dan belum dicoba selama
/// `ai_auto_hours` jam. Dipanggil berkala oleh
/// server; mengembalikan jumlah user yang dianalisis.
pub async fn auto_tick(s: &AppState) -> ApiResult<usize> {
    let hours = auto_hours(s).await?;
    let cred = active(s).await?;
    let (Some(cred), true) = (cred, hours > 0) else {
        return Ok(0);
    };
    let due: Vec<i64> = sqlx::query_scalar(
        "SELECT u.id FROM users u LEFT JOIN user_ai a ON a.user_id = u.id
         WHERE COALESCE(a.started_at, 0) < $1
           AND EXISTS (SELECT 1 FROM plays p WHERE p.user_id = u.id
                       AND p.played_at > GREATEST(COALESCE(a.analyzed_at, 0), $3))
         ORDER BY COALESCE(a.started_at, 0), u.id LIMIT $2",
    )
    .bind(now() - hours * 3600)
    .bind(AUTO_BATCH)
    .bind(now() - ACTIVE_SECS)
    .fetch_all(&s.db)
    .await?;
    for &id in &due {
        start_user(s, id).await?;
        run_user(s, id, &cred).await;
    }
    Ok(due.len())
}

#[derive(Deserialize)]
struct UserPlan {
    #[serde(default)]
    recommended: Vec<i64>,
    #[serde(default)]
    mixes: Vec<MixPlan>,
}

fn ids_text(ids: &[i64]) -> String {
    let v: Vec<String> = ids.iter().map(i64::to_string).collect();
    v.join(", ")
}

async fn personalize(s: &AppState, user: i64, cred: &Cred) -> anyhow::Result<String> {
    let played: Vec<(i64, i64)> = sqlx::query_as(
        "SELECT song_id, COUNT(*) FROM plays WHERE user_id = $1
         GROUP BY song_id ORDER BY COUNT(*) DESC, song_id LIMIT 50",
    )
    .bind(user)
    .fetch_all(&s.db)
    .await?;
    let liked: Vec<i64> = sqlx::query_scalar(
        "SELECT song_id FROM liked_songs WHERE user_id = $1 ORDER BY position DESC LIMIT 50",
    )
    .bind(user)
    .fetch_all(&s.db)
    .await?;
    anyhow::ensure!(
        !played.is_empty() || !liked.is_empty(),
        "User belum punya riwayat dengar"
    );
    let recent: Vec<i64> = sqlx::query_scalar(
        "SELECT song_id FROM plays WHERE user_id = $1
         GROUP BY song_id ORDER BY MAX(id) DESC LIMIT 20",
    )
    .bind(user)
    .fetch_all(&s.db)
    .await?;
    let (known, catalog) = catalog(s).await?;
    let top: Vec<String> = played.iter().map(|(id, n)| format!("{id}×{n}")).collect();
    let profile = format!(
        "Sering diputar (id×jumlah): {}\nDisukai: {}\nBaru diputar: {}\n\n{catalog}",
        top.join(", "),
        ids_text(&liked),
        ids_text(&recent),
    );
    let text = complete(s.cfg.ai_base_url.as_deref(), cred, USER_PROMPT, &profile).await?;
    let plan: UserPlan = parse_json(&text)?;
    let mixes = valid_mixes(plan.mixes, &known, MAX_USER_MIXES);
    let mut seen = HashSet::new();
    let recommended: Vec<i64> = plan
        .recommended
        .into_iter()
        .filter(|id| known.contains(id) && seen.insert(*id))
        .take(MAX_RECOMMENDED)
        .collect();
    anyhow::ensure!(
        !mixes.is_empty() || !recommended.is_empty(),
        "AI tidak menghasilkan rekomendasi yang valid"
    );

    let mut tx = s.db.begin().await?;
    sqlx::query("DELETE FROM user_ai_mixes WHERE user_id = $1")
        .bind(user)
        .execute(&mut *tx)
        .await?;
    for (name, ids) in &mixes {
        sqlx::query("INSERT INTO user_ai_mixes (user_id, name, song_ids) VALUES ($1, $2, $3)")
            .bind(user)
            .bind(name)
            .bind(ids)
            .execute(&mut *tx)
            .await?;
    }
    sqlx::query("UPDATE user_ai SET recommended = $2 WHERE user_id = $1")
        .bind(user)
        .bind(&recommended)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(format!(
        "{} mix pribadi, {} lagu rekomendasi",
        mixes.len(),
        recommended.len()
    ))
}

// ---------- Katalog ----------

#[derive(FromRow)]
struct Row {
    id: i64,
    title: String,
    artist: String,
    album: Option<String>,
    genre: Option<String>,
}

/// Id lagu + teks katalog untuk prompt (satu baris per lagu).
async fn catalog(s: &AppState) -> anyhow::Result<(HashSet<i64>, String)> {
    let songs: Vec<Row> =
        sqlx::query_as("SELECT id, title, artist, album, genre FROM songs ORDER BY id LIMIT $1")
            .bind(MAX_SONGS)
            .fetch_all(&s.db)
            .await?;
    anyhow::ensure!(!songs.is_empty(), "Belum ada lagu untuk dianalisis");
    let lines: Vec<String> = songs
        .iter()
        .map(|r| {
            let opt = |v: &Option<String>| v.clone().unwrap_or_default();
            format!(
                "{}|{}|{}|{}|{}",
                r.id,
                r.title,
                r.artist,
                opt(&r.album),
                opt(&r.genre)
            )
        })
        .collect();
    Ok((
        songs.iter().map(|r| r.id).collect(),
        format!(
            "Katalog (id|judul|artis|album|genre):\n{}",
            lines.join("\n")
        ),
    ))
}

#[derive(Deserialize)]
struct Plan {
    #[serde(default)]
    mixes: Vec<MixPlan>,
    #[serde(default)]
    genres: std::collections::HashMap<String, Vec<String>>,
}

#[derive(Deserialize)]
struct MixPlan {
    name: String,
    song_ids: Vec<i64>,
}

/// JSON pertama..terakhir di teks (AI kadang membungkusnya dengan ```json).
fn parse_json<T: serde::de::DeserializeOwned>(text: &str) -> anyhow::Result<T> {
    let json = text
        .find('{')
        .zip(text.rfind('}'))
        .filter(|(a, b)| a < b)
        .map_or(text, |(a, b)| &text[a..=b]);
    serde_json::from_str(json).context("Respons AI bukan JSON yang valid")
}

/// Mix dari AI yang layak: nama diawali "Mix " dan unik, minimal 3 lagu yang ada
/// di katalog (tanpa duplikat), maksimal [max] mix.
fn valid_mixes(plan: Vec<MixPlan>, known: &HashSet<i64>, max: usize) -> Vec<(String, Vec<i64>)> {
    let mut names = HashSet::new();
    plan.into_iter()
        .filter_map(|m| {
            let base = m.name.trim();
            let name = if base.to_lowercase().starts_with("mix ") {
                base.to_string()
            } else {
                format!("Mix {base}")
            };
            let mut seen = HashSet::new();
            let ids: Vec<i64> = m
                .song_ids
                .into_iter()
                .filter(|id| known.contains(id) && seen.insert(*id))
                .take(MAX_MIX_SONGS)
                .collect();
            (!base.is_empty() && ids.len() >= 3 && names.insert(name.to_lowercase()))
                .then_some((name, ids))
        })
        .take(max)
        .collect()
}

async fn analyze_catalog(s: &AppState, cred: &Cred) -> anyhow::Result<String> {
    let (known, catalog) = catalog(s).await?;
    let text = complete(s.cfg.ai_base_url.as_deref(), cred, PROMPT, &catalog).await?;
    let plan: Plan = parse_json(&text)?;
    let mixes = valid_mixes(plan.mixes, &known, MAX_MIXES);
    anyhow::ensure!(!mixes.is_empty(), "AI tidak menghasilkan mix yang valid");

    let mut tx = s.db.begin().await?;
    sqlx::query("DELETE FROM ai_mixes")
        .execute(&mut *tx)
        .await?;
    for (name, ids) in &mixes {
        sqlx::query("INSERT INTO ai_mixes (name, song_ids) VALUES ($1, $2)")
            .bind(name)
            .bind(ids)
            .execute(&mut *tx)
            .await?;
    }
    // Genre dari AI hanya mengisi yang kosong; genre isian admin tidak ditimpa.
    let mut filled = 0;
    for (id, genres) in plan.genres {
        let (Ok(id), Some(genre)) = (id.parse::<i64>(), normalize_genres(&genres.join(","))) else {
            continue;
        };
        filled += sqlx::query(
            "UPDATE songs SET genre = $1 WHERE id = $2 AND trim(coalesce(genre, '')) = ''",
        )
        .bind(genre)
        .bind(id)
        .execute(&mut *tx)
        .await?
        .rows_affected();
    }
    tx.commit().await?;
    Ok(format!(
        "{} mix dibuat, {filled} lagu mendapat genre",
        mixes.len()
    ))
}

/// Satu permintaan ke provider; mengembalikan teks jawaban AI.
async fn complete(
    base: Option<&str>,
    cred: &Cred,
    system: &str,
    user: &str,
) -> anyhow::Result<String> {
    let (provider, key, model) = (cred.provider.as_str(), &cred.key, &cred.model);
    let host = base
        .unwrap_or(match provider {
            "deepseek" => "https://api.deepseek.com",
            "anthropic" => "https://api.anthropic.com",
            "gemini" => "https://generativelanguage.googleapis.com",
            _ => "https://api.openai.com",
        })
        .trim_end_matches('/');
    let http = reqwest::Client::builder()
        .timeout(Duration::from_secs(600))
        .build()?;
    let req = match provider {
        "anthropic" => {
            let mut body = json!({
                "model": model,
                "max_tokens": 16000,
                "system": system,
                "messages": [{"role": "user", "content": user}],
            });
            let mut req = http
                .post(format!("{host}/v1/messages"))
                .header("x-api-key", key)
                .header("anthropic-version", "2023-06-01");
            // Fitur ini hanya untuk model default; model lain (pilihan admin) bisa menolaknya.
            if model == ANTHROPIC_MODEL {
                body["output_config"] = json!({"effort": "medium"});
                body["fallbacks"] = json!("default");
                req = req.header("anthropic-beta", "server-side-fallback-2026-07-01");
            }
            req.json(&body)
        }
        "gemini" => http
            .post(format!("{host}/v1beta/models/{model}:generateContent"))
            .header("x-goog-api-key", key)
            .json(&json!({
                "systemInstruction": {"parts": [{"text": system}]},
                "contents": [{"role": "user", "parts": [{"text": user}]}],
                "generationConfig": {"responseMimeType": "application/json"},
            })),
        // DeepSeek & OpenAI: format chat completions yang sama.
        _ => http
            .post(format!("{host}/v1/chat/completions"))
            .bearer_auth(key)
            .json(&json!({
                "model": model,
                "messages": [
                    {"role": "system", "content": system},
                    {"role": "user", "content": user},
                ],
                "response_format": {"type": "json_object"},
            })),
    };
    let res = req.send().await.context("Gagal menghubungi provider AI")?;
    let status = res.status();
    let body: Value = res
        .json()
        .await
        .context("Respons provider AI tidak bisa dibaca")?;
    anyhow::ensure!(
        status.is_success(),
        "Provider AI menolak ({status}): {}",
        body["error"]["message"]
            .as_str()
            .unwrap_or("tanpa keterangan")
    );
    anyhow::ensure!(
        body["stop_reason"] != "refusal",
        "AI menolak permintaan analisis"
    );
    let text = match provider {
        "anthropic" => body["content"]
            .as_array()
            .and_then(|c| c.iter().find(|b| b["type"] == "text"))
            .and_then(|b| b["text"].as_str()),
        "gemini" => body["candidates"][0]["content"]["parts"][0]["text"].as_str(),
        _ => body["choices"][0]["message"]["content"].as_str(),
    };
    text.map(str::to_string)
        .context("Respons AI tidak berisi teks")
}
