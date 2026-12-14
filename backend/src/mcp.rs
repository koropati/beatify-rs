//! Server MCP (Streamable HTTP, respons JSON biasa). Tiap tool diteruskan ke route API yang
//! sudah ada dengan token pemanggil, jadi hak akses tiap role sama persis dengan aplikasi.

use axum::{
    Json,
    body::Body,
    extract::{Request, State},
    http::{HeaderMap, StatusCode, header},
    response::{IntoResponse, Response},
};
use serde_json::{Map, Value, json};
use tower::ServiceExt;

use crate::{AppState, JsonIn, User, auth::CurrentUser};

struct Tool {
    name: &'static str,
    description: &'static str,
    method: &'static str,
    /// `{arg}` diganti nilai argumen; sisanya jadi query (GET/DELETE) atau body JSON.
    path: &'static str,
    /// Hanya ditampilkan untuk admin (route-nya sendiri tetap mengecek role).
    admin: bool,
    /// Field file multipart; argumen `<field>_url` diunduh server lalu dikirim sebagai file.
    files: &'static [&'static str],
    /// JSON Schema `properties`.
    props: &'static str,
    required: &'static [&'static str],
}

const PAGE: &str = r#"{"q": {"type": "string", "description": "Search keyword"},
  "skip": {"type": "integer"}, "limit": {"type": "integer", "description": "Max 200, default 100"}}"#;
const NAME: &str = r#"{"name": {"type": "string"}}"#;
const ID: &str = r#"{"id": {"type": "integer"}}"#;

macro_rules! tool {
    ($name:literal, $desc:literal, $method:literal, $path:literal, $admin:literal,
     $files:expr, $props:expr, $req:expr) => {
        Tool {
            name: $name,
            description: $desc,
            method: $method,
            path: $path,
            admin: $admin,
            files: $files,
            props: $props,
            required: $req,
        }
    };
}

#[rustfmt::skip]
const TOOLS: &[Tool] = &[
    tool!("me", "Current user's profile (role, verification).", "GET", "/api/users/me", false, &[], "{}", &[]),
    tool!("update_profile", "Change own username/email.", "PUT", "/api/users/me", false, &[],
        r#"{"username": {"type": "string"}, "email": {"type": "string"}}"#, &["username"]),
    tool!("change_password", "Change own password.", "PUT", "/api/users/me/password", false, &[],
        r#"{"current_password": {"type": "string"}, "new_password": {"type": "string"}}"#,
        &["current_password", "new_password"]),
    tool!("list_songs", "Search/list songs.", "GET", "/api/songs", false, &[], PAGE, &[]),
    tool!("list_albums", "Search/list albums.", "GET", "/api/albums", false, &[], PAGE, &[]),
    tool!("album_songs", "Songs in an album.", "GET", "/api/albums/songs", false, &[], NAME, &["name"]),
    tool!("list_artists", "Search/list artists.", "GET", "/api/artists", false, &[], PAGE, &[]),
    tool!("artist_songs", "Songs by an artist.", "GET", "/api/artists/songs", false, &[], NAME, &["name"]),
    tool!("artist_info", "Artist profile.", "GET", "/api/artists/info", false, &[], NAME, &["name"]),
    tool!("list_genres", "Genres in use.", "GET", "/api/genres", false, &[], "{}", &[]),
    tool!("home_feed", "Personal home feed: stats and recommendations.", "GET", "/api/me/home", false, &[], "{}", &[]),
    tool!("list_playlists", "Own playlists with songs.", "GET", "/api/playlists", false, &[], "{}", &[]),
    tool!("create_playlist", "Create a playlist.", "POST", "/api/playlists", false, &[], NAME, &["name"]),
    tool!("rename_playlist", "Rename a playlist.", "PUT", "/api/playlists/{id}", false, &[],
        r#"{"id": {"type": "integer"}, "name": {"type": "string"}}"#, &["id", "name"]),
    tool!("delete_playlist", "Delete a playlist.", "DELETE", "/api/playlists/{id}", false, &[], ID, &["id"]),
    tool!("add_song_to_playlist", "Add a song to a playlist.", "POST", "/api/playlists/{playlist_id}/songs/{song_id}",
        false, &[], r#"{"playlist_id": {"type": "integer"}, "song_id": {"type": "integer"}}"#, &["playlist_id", "song_id"]),
    tool!("remove_song_from_playlist", "Remove a song from a playlist.", "DELETE", "/api/playlists/{playlist_id}/songs/{song_id}",
        false, &[], r#"{"playlist_id": {"type": "integer"}, "song_id": {"type": "integer"}}"#, &["playlist_id", "song_id"]),
    tool!("list_liked", "Liked songs.", "GET", "/api/me/liked", false, &[], "{}", &[]),
    tool!("like_song", "Like a song.", "PUT", "/api/songs/{id}/like", false, &[], ID, &["id"]),
    tool!("unlike_song", "Unlike a song.", "DELETE", "/api/songs/{id}/like", false, &[], ID, &["id"]),
    tool!("list_books", "Search/list shared PDF books.", "GET", "/api/books", false, &[], PAGE, &[]),
    tool!("delete_book", "Unshare a book (owner or admin).", "DELETE", "/api/books/{id}", false, &[], ID, &["id"]),
    // ---------- Admin ----------
    tool!("upload_song", "Upload one song from URLs (call once per track for album/bulk upload). \
        Audio must be .mp3 or .opus; cover is any image. Genre: comma separated.",
        "POST", "/api/songs/upload", true, &["audio_file", "cover_image"],
        r#"{"title": {"type": "string"}, "artist": {"type": "string"}, "album": {"type": "string"},
            "genre": {"type": "string"}, "audio_file_url": {"type": "string", "description": "http(s) URL of the audio"},
            "cover_image_url": {"type": "string", "description": "http(s) URL of the cover image"}}"#,
        &["title", "artist", "audio_file_url"]),
    tool!("upload_book", "Share a PDF book from a URL.", "POST", "/api/books/upload", true, &["pdf_file"],
        r#"{"title": {"type": "string"}, "pdf_file_url": {"type": "string"}}"#, &["title", "pdf_file_url"]),
    tool!("set_profile_picture", "Set own profile picture from an image URL.", "POST", "/api/users/me/picture", true,
        &["file"], r#"{"file_url": {"type": "string"}}"#, &["file_url"]),
    tool!("admin_list_songs", "All songs (admin view).", "GET", "/api/admin/songs", true, &[], PAGE, &[]),
    tool!("update_song", "Edit song metadata; empty genre clears it.", "PUT", "/api/admin/songs/{id}", true, &[],
        r#"{"id": {"type": "integer"}, "title": {"type": "string"}, "artist": {"type": "string"},
            "album": {"type": "string"}, "genre": {"type": "string"}}"#, &["id"]),
    tool!("delete_song", "Delete a song and its files.", "DELETE", "/api/admin/songs/{id}", true, &[], ID, &["id"]),
    tool!("update_artist", "Edit artist profile; empty description clears it.", "POST", "/api/admin/artists", true,
        &["photo", "backdrop"], r#"{"name": {"type": "string"}, "description": {"type": "string"},
            "photo_url": {"type": "string"}, "backdrop_url": {"type": "string"}}"#, &["name"]),
    tool!("list_users", "All users.", "GET", "/api/admin/users", true, &[], "{}", &[]),
    tool!("list_unverified_users", "Users waiting for verification.", "GET", "/api/admin/users/unverified", true, &[], "{}", &[]),
    tool!("create_user", "Create a user.", "POST", "/api/admin/users", true, &[],
        r#"{"username": {"type": "string"}, "email": {"type": "string"}, "password": {"type": "string"},
            "role": {"type": "string", "enum": ["user", "admin"]}, "is_verified": {"type": "boolean"}}"#,
        &["username", "email", "password"]),
    tool!("update_user", "Edit a user.", "PUT", "/api/admin/users/{id}", true, &[],
        r#"{"id": {"type": "integer"}, "username": {"type": "string"}, "email": {"type": "string"},
            "role": {"type": "string", "enum": ["user", "admin"]}, "is_verified": {"type": "boolean"}}"#, &["id"]),
    tool!("verify_user", "Verify a user (allows uploads).", "PUT", "/api/admin/users/{id}/verify", true, &[], ID, &["id"]),
    tool!("set_user_picture", "Set a user's profile picture from an image URL.", "POST", "/api/admin/users/{id}/picture",
        true, &["file"], r#"{"id": {"type": "integer"}, "file_url": {"type": "string"}}"#, &["id", "file_url"]),
    tool!("get_settings", "App settings.", "GET", "/api/settings", true, &[], "{}", &[]),
    tool!("update_settings", "Open/close self registration.", "PUT", "/api/admin/settings", true, &[],
        r#"{"registration_open": {"type": "boolean"}}"#, &["registration_open"]),
    tool!("ai_config", "AI providers, active provider, analysis status.", "GET", "/api/admin/ai", true, &[], "{}", &[]),
    tool!("update_ai", "Set provider key/model; active=true makes it the active provider.", "PUT", "/api/admin/ai", true, &[],
        r#"{"provider": {"type": "string", "enum": ["deepseek", "anthropic", "openai", "gemini"]},
            "api_key": {"type": "string"}, "model": {"type": "string"}, "active": {"type": "boolean"}}"#, &["provider"]),
    tool!("ai_analyze", "Start AI catalog analysis (mixes, missing genres).", "POST", "/api/admin/ai/analyze", true, &[], "{}", &[]),
    tool!("ai_schedule", "Auto personalization interval in hours (0 = off, max 720).", "PUT", "/api/admin/ai/schedule",
        true, &[], r#"{"auto_hours": {"type": "integer"}}"#, &["auto_hours"]),
    tool!("ai_users", "Per-user AI personalization status.", "GET", "/api/admin/ai/users", true, &[], "{}", &[]),
    tool!("ai_analyze_user", "Run AI personalization for a user.", "POST", "/api/admin/ai/users/{id}/analyze", true, &[], ID, &["id"]),
];

/// Sama dengan batas body upload di router.
const MAX_FETCH: usize = 100 * 1024 * 1024;

pub async fn handle(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    headers: HeaderMap,
    JsonIn(req): JsonIn<Value>,
) -> Response {
    // Notifikasi (tanpa id) tidak dibalas.
    let Some(id) = req.get("id").cloned() else {
        return StatusCode::ACCEPTED.into_response();
    };
    let params = &req["params"];
    let result = match req["method"].as_str().unwrap_or_default() {
        "initialize" => Ok(json!({
            "protocolVersion": params["protocolVersion"].as_str().unwrap_or("2025-06-18"),
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "beatify", "version": env!("CARGO_PKG_VERSION")},
            "instructions": format!(
                "Beatify music server. Your role: {}. Upload tools take http(s) URLs. For local files \
                 POST multipart/form-data to {}/api/songs/upload with header `Authorization: Bearer <this MCP token>` \
                 and fields title, artist, album, genre, audio_file (mp3/opus), cover_image (optional), \
                 e.g. curl -F title=.. -F artist=.. -F audio_file=@track.mp3. Only verified users and admins can upload.",
                u.role, s.cfg.base_url
            ),
        })),
        "ping" => Ok(json!({})),
        "tools/list" => Ok(json!({"tools": list(&u)})),
        "tools/call" => {
            let auth = headers[header::AUTHORIZATION].clone();
            let args = params["arguments"].as_object().cloned().unwrap_or_default();
            Ok(call(
                &s,
                &u,
                auth,
                params["name"].as_str().unwrap_or_default(),
                args,
            )
            .await)
        }
        _ => Err(json!({"code": -32601, "message": "Method not found"})),
    };
    let mut res = json!({"jsonrpc": "2.0", "id": id});
    match result {
        Ok(r) => res["result"] = r,
        Err(e) => res["error"] = e,
    }
    Json(res).into_response()
}

fn list(u: &User) -> Vec<Value> {
    TOOLS
        .iter()
        .filter(|t| !t.admin || u.role == "admin")
        .map(|t| {
            json!({
                "name": t.name,
                "description": t.description,
                "inputSchema": {
                    "type": "object",
                    "properties": serde_json::from_str::<Value>(t.props).expect("props JSON valid"),
                    "required": t.required,
                },
            })
        })
        .collect()
}

fn text(v: &Value) -> String {
    v.as_str().map_or_else(|| v.to_string(), str::to_string)
}

fn tool_error(msg: impl Into<String>) -> Value {
    json!({"content": [{"type": "text", "text": msg.into()}], "isError": true})
}

async fn call(
    s: &AppState,
    u: &User,
    auth: header::HeaderValue,
    name: &str,
    mut args: Map<String, Value>,
) -> Value {
    let Some(tool) = TOOLS.iter().find(|t| t.name == name) else {
        return tool_error(format!("Unknown tool: {name}"));
    };
    let mut path = tool.path.to_string();
    while let Some((start, end)) = path.find('{').zip(path.find('}')) {
        let key = &path[start + 1..end];
        let Some(v) = args.remove(key) else {
            return tool_error(format!("Missing argument: {key}"));
        };
        path.replace_range(start..=end, &text(&v));
    }
    let req = Request::builder()
        .method(tool.method)
        .header(header::AUTHORIZATION, auth);
    let req = if !tool.files.is_empty() {
        // ponytail: unduh URL hanya untuk admin (pemilik server) agar user biasa tidak bisa
        // memakai server untuk mengambil alamat internal (SSRF). Blokir IP privat bila perlu dibuka.
        if u.role != "admin" {
            return tool_error("Upload by URL is admin only; use the HTTP API (see instructions)");
        }
        let boundary = format!("beatify-{}", uuid::Uuid::new_v4().simple());
        let mut body = Vec::new();
        for (k, v) in &args {
            let file = k.strip_suffix("_url").filter(|f| tool.files.contains(f));
            body.extend(format!("--{boundary}\r\nContent-Disposition: form-data; name=\"").bytes());
            match file {
                Some(field) => {
                    let url = text(v);
                    let (data, ct) = match fetch(&url).await {
                        Ok(r) => r,
                        Err(e) => return tool_error(format!("Download {url} failed: {e}")),
                    };
                    let file_name = url
                        .split(['?', '#'])
                        .next()
                        .and_then(|p| p.rsplit('/').next())
                        .unwrap_or_default()
                        .replace(['"', '\r', '\n'], "");
                    body.extend(
                        format!(
                            "{field}\"; filename=\"{file_name}\"\r\nContent-Type: {ct}\r\n\r\n"
                        )
                        .bytes(),
                    );
                    body.extend(data);
                }
                None => {
                    body.extend(format!("{}\"\r\n\r\n{}", k.replace('"', ""), text(v)).bytes());
                }
            }
            body.extend(b"\r\n");
        }
        body.extend(format!("--{boundary}--\r\n").bytes());
        req.uri(path)
            .header(
                header::CONTENT_TYPE,
                format!("multipart/form-data; boundary={boundary}"),
            )
            .body(Body::from(body))
    } else if matches!(tool.method, "GET" | "DELETE") {
        let pairs: Vec<(String, String)> = args.iter().map(|(k, v)| (k.clone(), text(v))).collect();
        let query = serde_urlencoded::to_string(pairs).unwrap_or_default();
        let uri = if query.is_empty() {
            path
        } else {
            format!("{path}?{query}")
        };
        req.uri(uri).body(Body::empty())
    } else {
        req.uri(path)
            .header(header::CONTENT_TYPE, "application/json")
            .body(Body::from(Value::Object(args).to_string()))
    };
    let Ok(res) = crate::app(s.clone()).oneshot(req.unwrap()).await;
    let status = res.status();
    let body = axum::body::to_bytes(res.into_body(), usize::MAX)
        .await
        .unwrap_or_default();
    let body = String::from_utf8_lossy(&body);
    if status.is_success() {
        json!({"content": [{"type": "text", "text": body}], "isError": false})
    } else {
        tool_error(format!("HTTP {}: {body}", status.as_u16()))
    }
}

/// Unduh file (maks [MAX_FETCH]); mengembalikan isi dan Content-Type.
async fn fetch(url: &str) -> Result<(Vec<u8>, String), String> {
    if !url.starts_with("http://") && !url.starts_with("https://") {
        return Err("only http(s) URLs are supported".into());
    }
    let mut res = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(600))
        .build()
        .expect("klien HTTP (TLS) selalu bisa dibuat")
        .get(url)
        .send()
        .await
        .and_then(reqwest::Response::error_for_status)
        .map_err(|e| e.to_string())?;
    let ct = res
        .headers()
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("application/octet-stream")
        .replace(['\r', '\n'], "");
    let mut data = Vec::new();
    while let Some(chunk) = res.chunk().await.map_err(|e| e.to_string())? {
        data.extend_from_slice(&chunk);
        if data.len() > MAX_FETCH {
            return Err("file is larger than 100 MB".into());
        }
    }
    Ok((data, ct))
}
