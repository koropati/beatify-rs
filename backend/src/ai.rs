//! Analisis katalog lagu oleh AI. Admin menyimpan API key per provider
//! (DeepSeek, Anthropic, OpenAI, Gemini), memilih satu yang aktif, lalu memicu
//! analisis: AI mengelompokkan lagu menjadi mix bernama unik (per penyanyi termasuk
//! band/proyek lainnya, per genre, campuran genre, tema/mood) dan melengkapi genre
//! lagu yang masih kosong. Mix dipakai beranda semua user.
//!
//! Analisis berjalan di latar belakang (bisa lebih dari batas 100 detik Cloudflare);
//! statusnya disimpan di tabel settings dan dibaca admin lewat GET.

use std::{collections::HashSet, time::Duration};

use anyhow::Context;
use axum::{Json, extract::State, http::StatusCode};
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

const PROMPT: &str = r#"Kamu kurator musik untuk aplikasi streaming. Kamu menerima katalog lagu, satu baris per lagu: id|judul|artis|album|genre.

Balas HANYA dengan JSON:
{"mixes": [{"name": "Mix ...", "song_ids": [1, 2, 3]}], "genres": {"<id>": ["Genre"]}}

Aturan mix:
- Nama unik, diawali "Mix ", singkat, mis. "Mix Indie", "Mix Baskara Putra", "Mix Lagu Cinta", "Mix Galau", "Mix Pop & Rock".
- Buat beragam jenis: per penyanyi (gabungkan semua band/proyeknya, mis. Baskara Putra = Hindia, .Feast, Lomba Sihir), per genre, campuran dua genre, dan lintas artis per tema atau mood (cinta, patah hati, semangat, santai, dll.).
- Pakai pengetahuanmu tentang artis, lirik, dan judul; jangan memasukkan lagu yang tidak kamu yakini cocok.
- Tiap mix 3-50 lagu, hanya id dari katalog. Satu lagu boleh masuk beberapa mix. Maksimal 30 mix.

Aturan genres: hanya untuk lagu yang kolom genrenya kosong, 1-3 genre per lagu; lewati bila tidak yakin."#;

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
    })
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
    let id = settings::read(&s, "ai_active")
        .await?
        .ok_or_else(|| err(StatusCode::BAD_REQUEST, "No active AI provider"))?;
    if status(&s).await? == "running" {
        return Err(err(StatusCode::CONFLICT, "Analysis already running"));
    }
    let default = PROVIDERS.iter().find(|p| p.0 == id).map_or("", |p| p.2);
    let key = settings::read(&s, &key_of(&id)).await?.unwrap_or_default();
    let model = model(&s, &id, default).await?;
    settings::write(&s, "ai_state", "running").await?;
    settings::write(&s, "ai_started", &now().to_string()).await?;
    clear(&s, "ai_message").await?;
    tokio::spawn(run(s.clone(), id, key, model));
    Ok(Json(config(&s).await?))
}

async fn run(s: AppState, provider: String, key: String, model: String) {
    let (state, message) = match analyze_catalog(&s, &provider, &key, &model).await {
        Ok(m) => ("done", m),
        Err(e) => {
            tracing::warn!("analisis AI: {e:#}");
            ("error", format!("{e:#}"))
        }
    };
    // Gagal menulis status = DB mati; status "running" lalu kedaluwarsa sendiri (STALE).
    let _ = settings::write(&s, "ai_message", &message).await;
    let _ = settings::write(&s, "ai_state", state).await;
}

#[derive(FromRow)]
struct Row {
    id: i64,
    title: String,
    artist: String,
    album: Option<String>,
    genre: Option<String>,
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
fn parse_plan(text: &str) -> anyhow::Result<Plan> {
    let json = text
        .find('{')
        .zip(text.rfind('}'))
        .filter(|(a, b)| a < b)
        .map_or(text, |(a, b)| &text[a..=b]);
    serde_json::from_str(json).context("Respons AI bukan JSON yang valid")
}

async fn analyze_catalog(
    s: &AppState,
    provider: &str,
    key: &str,
    model: &str,
) -> anyhow::Result<String> {
    let songs: Vec<Row> =
        sqlx::query_as("SELECT id, title, artist, album, genre FROM songs ORDER BY id LIMIT $1")
            .bind(MAX_SONGS)
            .fetch_all(&s.db)
            .await?;
    anyhow::ensure!(!songs.is_empty(), "Belum ada lagu untuk dianalisis");
    let catalog: Vec<String> = songs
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
    let base = s.cfg.ai_base_url.as_deref();
    let text = complete(base, provider, key, model, &catalog.join("\n")).await?;
    let plan = parse_plan(&text)?;

    let known: HashSet<i64> = songs.iter().map(|r| r.id).collect();
    let mut names = HashSet::new();
    let mixes: Vec<(String, Vec<i64>)> = plan
        .mixes
        .into_iter()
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
        .take(MAX_MIXES)
        .collect();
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
    provider: &str,
    key: &str,
    model: &str,
    catalog: &str,
) -> anyhow::Result<String> {
    let host = base
        .unwrap_or(match provider {
            "deepseek" => "https://api.deepseek.com",
            "anthropic" => "https://api.anthropic.com",
            "gemini" => "https://generativelanguage.googleapis.com",
            _ => "https://api.openai.com",
        })
        .trim_end_matches('/');
    let user = format!("Katalog (id|judul|artis|album|genre):\n{catalog}");
    let http = reqwest::Client::builder()
        .timeout(Duration::from_secs(600))
        .build()?;
    let req = match provider {
        "anthropic" => {
            let mut body = json!({
                "model": model,
                "max_tokens": 16000,
                "system": PROMPT,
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
                "systemInstruction": {"parts": [{"text": PROMPT}]},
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
                    {"role": "system", "content": PROMPT},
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
