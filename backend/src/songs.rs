use axum::{
    Json,
    extract::{Multipart, Path, Query, Request, State},
    http::StatusCode,
    response::Response,
};
use serde::{Deserialize, Serialize};
use sqlx::FromRow;

use crate::{
    ApiError, ApiResult, AppState, JsonIn, Message, auth::CurrentUser, err, media, message,
};

#[derive(FromRow, Clone)]
pub struct Song {
    pub id: i64,
    title: String,
    pub artist: String,
    pub album: Option<String>,
    pub genre: Option<String>,
    pub duration: i64,
    file_path: String,
    pub cover_image_path: Option<String>,
    owner_id: Option<i64>,
}

#[derive(Serialize)]
pub struct SongOut {
    id: i64,
    title: String,
    artist: String,
    album: Option<String>,
    genre: Option<String>,
    duration: i64,
    file_url: String,
    cover_image_url: Option<String>,
    owner_id: Option<i64>,
}

impl AppState {
    pub fn song_out(&self, s: Song) -> SongOut {
        SongOut {
            file_url: format!("{}/api/songs/stream/{}", self.cfg.base_url, s.id),
            cover_image_url: s.cover_image_path.as_deref().map(|c| self.media_url(c)),
            id: s.id,
            title: s.title,
            artist: s.artist,
            album: s.album,
            genre: s.genre,
            duration: s.duration,
            owner_id: s.owner_id,
        }
    }

    fn songs_out(&self, songs: Vec<Song>) -> Json<Vec<SongOut>> {
        Json(songs.into_iter().map(|s| self.song_out(s)).collect())
    }
}

/// Genre lagu (boleh lebih dari satu, dipisah koma), di-trim, tanpa yang kosong.
pub fn split_genres(g: Option<&str>) -> impl Iterator<Item = &str> {
    g.unwrap_or_default()
        .split(',')
        .map(str::trim)
        .filter(|g| !g.is_empty())
}

/// Rapikan input genre: di-trim, duplikat (tanpa beda huruf besar/kecil) dibuang,
/// digabung ", "; kosong = None.
pub fn normalize_genres(g: &str) -> Option<String> {
    let mut seen = std::collections::HashSet::new();
    let v: Vec<&str> = split_genres(Some(g))
        .filter(|x| seen.insert(x.to_lowercase()))
        .collect();
    (!v.is_empty()).then(|| v.join(", "))
}

fn song_not_found() -> ApiError {
    err(StatusCode::NOT_FOUND, "Song not found")
}

pub async fn find_song(s: &AppState, id: i64) -> ApiResult<Song> {
    sqlx::query_as("SELECT * FROM songs WHERE id = $1")
        .bind(id)
        .fetch_optional(&s.db)
        .await?
        .ok_or_else(song_not_found)
}

#[derive(Deserialize)]
pub struct Page {
    skip: Option<i64>,
    limit: Option<i64>,
    /// Kata kunci pencarian (judul, artis, album, genre; tanpa beda huruf besar/kecil).
    q: Option<String>,
}

impl Page {
    pub(crate) fn limit(&self) -> i64 {
        self.limit.unwrap_or(100).clamp(1, 200)
    }
    pub(crate) fn skip(&self) -> i64 {
        self.skip.unwrap_or(0).max(0)
    }
    pub(crate) fn q(&self) -> Option<String> {
        self.q
            .as_deref()
            .map(str::trim)
            .filter(|q| !q.is_empty())
            .map(str::to_lowercase)
    }
}

/// Cocok bila kolom mengandung $1 (strpos: tanpa wildcard LIKE dari input user).
macro_rules! match_q {
    () => {
        "($1::text IS NULL OR strpos(lower(title), $1) > 0 OR strpos(lower(artist), $1) > 0
         OR strpos(lower(coalesce(album, '')), $1) > 0 OR strpos(lower(coalesce(genre, '')), $1) > 0)"
    };
}

pub async fn list(
    State(s): State<AppState>,
    Query(p): Query<Page>,
) -> ApiResult<Json<Vec<SongOut>>> {
    let songs = sqlx::query_as(concat!(
        "SELECT * FROM songs WHERE ",
        match_q!(),
        " ORDER BY id LIMIT $2 OFFSET $3"
    ))
    .bind(p.q())
    .bind(p.limit())
    .bind(p.skip())
    .fetch_all(&s.db)
    .await?;
    Ok(s.songs_out(songs))
}

#[derive(FromRow)]
struct AlbumRow {
    name: String,
    artist: String,
    song_count: i64,
    total_seconds: i64,
    cover: Option<String>,
}

#[derive(Serialize)]
pub struct AlbumOut {
    pub(crate) name: String,
    pub(crate) artist: String,
    pub(crate) song_count: i64,
    pub(crate) total_seconds: i64,
    pub(crate) cover_image_url: Option<String>,
}

/// Album = lagu dengan nama album sama (di-trim), urut sesuai lagu pertamanya.
/// Album ikut hasil pencarian bila salah satu lagunya cocok; jumlah lagu, durasi,
/// dan cover tetap dihitung dari seluruh album.
pub async fn albums(
    State(s): State<AppState>,
    Query(p): Query<Page>,
) -> ApiResult<Json<Vec<AlbumOut>>> {
    let rows: Vec<AlbumRow> = sqlx::query_as(concat!(
        "SELECT trim(album) AS name,
                CASE WHEN COUNT(DISTINCT artist) = 1 THEN MIN(artist) ELSE 'Various Artists' END AS artist,
                COUNT(*) AS song_count,
                SUM(duration)::BIGINT AS total_seconds,
                (array_agg(cover_image_path ORDER BY id) FILTER (WHERE cover_image_path IS NOT NULL))[1] AS cover
         FROM songs WHERE trim(coalesce(album, '')) <> ''
         GROUP BY trim(album) HAVING bool_or(",
        match_q!(),
        ") ORDER BY MIN(id) LIMIT $2 OFFSET $3"
    ))
    .bind(p.q())
    .bind(p.limit())
    .bind(p.skip())
    .fetch_all(&s.db)
    .await?;
    Ok(Json(
        rows.into_iter()
            .map(|r| AlbumOut {
                cover_image_url: r.cover.as_deref().map(|c| s.media_url(c)),
                name: r.name,
                artist: r.artist,
                song_count: r.song_count,
                total_seconds: r.total_seconds,
            })
            .collect(),
    ))
}

#[derive(Deserialize)]
pub struct AlbumName {
    name: String,
}

pub async fn album_songs(
    State(s): State<AppState>,
    Query(a): Query<AlbumName>,
) -> ApiResult<Json<Vec<SongOut>>> {
    let songs = sqlx::query_as("SELECT * FROM songs WHERE trim(album) = trim($1) ORDER BY id")
        .bind(a.name)
        .fetch_all(&s.db)
        .await?;
    Ok(s.songs_out(songs))
}

// ---------- Artis ----------

/// Jumlah putar per lagu (semua user), untuk mengurutkan popularitas.
macro_rules! play_counts {
    () => {
        "LEFT JOIN (SELECT song_id, COUNT(*) AS n FROM plays GROUP BY song_id) pc
         ON pc.song_id = songs.id"
    };
}

#[derive(FromRow)]
struct ArtistRow {
    name: String,
    song_count: i64,
    cover: Option<String>,
    photo: Option<String>,
    backdrop: Option<String>,
    description: Option<String>,
}

#[derive(Serialize)]
pub struct ArtistOut {
    pub(crate) name: String,
    pub(crate) song_count: i64,
    /// Foto artis (diisi admin), atau cover lagu pertamanya.
    pub(crate) cover_image_url: Option<String>,
    pub(crate) backdrop_url: Option<String>,
    pub(crate) description: Option<String>,
}

/// Profil artis yang diisi admin.
#[derive(FromRow, Default)]
pub struct ArtistProfile {
    pub name: String,
    pub photo_path: Option<String>,
    pub backdrop_path: Option<String>,
    pub description: Option<String>,
}

impl AppState {
    /// [cover] = cover lagu pertama, dipakai bila admin belum memberi foto.
    pub(crate) fn artist_out(
        &self,
        name: String,
        song_count: i64,
        cover: Option<&str>,
        p: Option<&ArtistProfile>,
    ) -> ArtistOut {
        let p = p.map(|p| {
            (
                p.photo_path.as_deref(),
                p.backdrop_path.as_deref(),
                &p.description,
            )
        });
        let (photo, backdrop, description) = p.unwrap_or((None, None, &None));
        ArtistOut {
            name,
            song_count,
            cover_image_url: photo.or(cover).map(|c| self.media_url(c)),
            backdrop_url: backdrop.map(|b| self.media_url(b)),
            description: description.clone(),
        }
    }
}

pub async fn artist_profiles(s: &AppState) -> ApiResult<Vec<ArtistProfile>> {
    Ok(sqlx::query_as("SELECT * FROM artist_profiles")
        .fetch_all(&s.db)
        .await?)
}

/// Artis = lagu dengan nama artis sama (di-trim), terpopuler (paling sering
/// diputar) dulu. `q` mencari di nama artis; [exact] = satu artis bernama itu.
async fn query_artists(
    s: &AppState,
    q: Option<String>,
    limit: i64,
    skip: i64,
    exact: Option<&str>,
) -> ApiResult<Vec<ArtistOut>> {
    let rows: Vec<ArtistRow> = sqlx::query_as(concat!(
        "SELECT trim(artist) AS name, COUNT(*) AS song_count,
                (array_agg(cover_image_path ORDER BY songs.id) FILTER (WHERE cover_image_path IS NOT NULL))[1] AS cover,
                MAX(ap.photo_path) AS photo, MAX(ap.backdrop_path) AS backdrop,
                MAX(ap.description) AS description
         FROM songs ",
        play_counts!(),
        " LEFT JOIN artist_profiles ap ON ap.name = trim(songs.artist)
         WHERE trim(artist) <> '' AND ($1::text IS NULL OR strpos(lower(artist), $1) > 0)
           AND ($4::text IS NULL OR trim(artist) = trim($4))
         GROUP BY trim(artist)
         ORDER BY COALESCE(SUM(pc.n), 0) DESC, COUNT(*) DESC, trim(artist) LIMIT $2 OFFSET $3"
    ))
    .bind(q)
    .bind(limit)
    .bind(skip)
    .bind(exact)
    .fetch_all(&s.db)
    .await?;
    Ok(rows
        .into_iter()
        .map(|r| {
            let p = ArtistProfile {
                photo_path: r.photo,
                backdrop_path: r.backdrop,
                description: r.description,
                ..Default::default()
            };
            s.artist_out(r.name, r.song_count, r.cover.as_deref(), Some(&p))
        })
        .collect())
}

pub async fn artists(
    State(s): State<AppState>,
    Query(p): Query<Page>,
) -> ApiResult<Json<Vec<ArtistOut>>> {
    Ok(Json(
        query_artists(&s, p.q(), p.limit(), p.skip(), None).await?,
    ))
}

async fn find_artist(s: &AppState, name: &str) -> ApiResult<ArtistOut> {
    query_artists(s, None, 1, 0, Some(name))
        .await?
        .pop()
        .ok_or_else(|| err(StatusCode::NOT_FOUND, "Artist not found"))
}

/// Detail satu artis (foto, backdrop, deskripsi, jumlah lagu).
pub async fn artist_info(
    State(s): State<AppState>,
    Query(a): Query<AlbumName>,
) -> ApiResult<Json<ArtistOut>> {
    Ok(Json(find_artist(&s, &a.name).await?))
}

/// Admin mengubah profil artis (multipart): `name` wajib; `description`
/// (kosong = hapus), `photo`, dan `backdrop` opsional.
pub async fn admin_update_artist(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    mp: Multipart,
) -> ApiResult<Json<ArtistOut>> {
    admin.require_admin()?;
    let mut parts = media::read_multipart(mp).await?;
    let name = media::text(media::required(&mut parts, "name")?)?
        .trim()
        .to_string();
    find_artist(&s, &name).await?;
    let description = parts
        .remove("description")
        .map(media::text)
        .transpose()?
        .map(|d| d.trim().to_string());
    let dir = &s.cfg.media_dir;
    let photo = match parts.remove("photo") {
        Some(p) => Some(media::save_image(dir, p, "artist", 1024).await?),
        None => None,
    };
    let backdrop = match parts.remove("backdrop") {
        Some(p) => Some(media::save_image(dir, p, "backdrop", 1920).await?),
        None => None,
    };
    let old: ArtistProfile = sqlx::query_as("SELECT * FROM artist_profiles WHERE name = $1")
        .bind(&name)
        .fetch_optional(&s.db)
        .await?
        .unwrap_or_default();
    sqlx::query(
        "INSERT INTO artist_profiles (name, photo_path, backdrop_path, description)
         VALUES ($1, $2, $3, NULLIF($4, ''))
         ON CONFLICT (name) DO UPDATE SET
           photo_path = COALESCE($2, artist_profiles.photo_path),
           backdrop_path = COALESCE($3, artist_profiles.backdrop_path),
           description = CASE WHEN $5 THEN NULLIF($4, '') ELSE artist_profiles.description END",
    )
    .bind(&name)
    .bind(&photo)
    .bind(&backdrop)
    .bind(description.as_deref().unwrap_or_default())
    .bind(description.is_some())
    .execute(&s.db)
    .await?;
    // Gambar lama yang diganti dihapus dari disk.
    if photo.is_some() {
        media::remove(dir, old.photo_path.as_deref()).await;
    }
    if backdrop.is_some() {
        media::remove(dir, old.backdrop_path.as_deref()).await;
    }
    Ok(Json(find_artist(&s, &name).await?))
}

/// Genre yang sudah dipakai lagu (untuk pilihan di form upload/edit); lagu
/// multi-genre dipecah per genre.
pub async fn genres(State(s): State<AppState>) -> ApiResult<Json<Vec<String>>> {
    Ok(Json(
        sqlx::query_scalar(
            "SELECT g FROM (SELECT DISTINCT trim(x) AS g FROM songs,
             unnest(string_to_array(genre, ',')) x WHERE trim(x) <> '') y ORDER BY lower(g), g",
        )
        .fetch_all(&s.db)
        .await?,
    ))
}

/// Semua lagu seorang artis, terpopuler dulu.
pub async fn artist_songs(
    State(s): State<AppState>,
    Query(a): Query<AlbumName>,
) -> ApiResult<Json<Vec<SongOut>>> {
    let songs = sqlx::query_as(concat!(
        "SELECT songs.* FROM songs ",
        play_counts!(),
        " WHERE trim(artist) = trim($1) ORDER BY COALESCE(pc.n, 0) DESC, songs.id"
    ))
    .bind(a.name)
    .fetch_all(&s.db)
    .await?;
    Ok(s.songs_out(songs))
}

pub async fn stream(
    State(s): State<AppState>,
    Path(id): Path<i64>,
    req: Request,
) -> ApiResult<Response> {
    let song = find_song(&s, id).await?;
    media::serve_file(req, s.cfg.media_dir.join(song.file_path))
        .await
        .ok_or_else(|| err(StatusCode::NOT_FOUND, "Audio file not found on server"))
}

pub async fn upload(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    mp: Multipart,
) -> ApiResult<Json<SongOut>> {
    u.require_verified()?;
    let mut parts = media::read_multipart(mp).await?;
    let title = media::text(media::required(&mut parts, "title")?)?;
    let artist = media::text(media::required(&mut parts, "artist")?)?;
    let album = parts.remove("album").map(media::text).transpose()?;
    let genre = parts
        .remove("genre")
        .map(media::text)
        .transpose()?
        .and_then(|g| normalize_genres(&g));
    let audio = media::required(&mut parts, "audio_file")?;
    let ext = audio
        .file_name
        .as_deref()
        .and_then(|n| n.rsplit_once('.'))
        .map(|(_, e)| e.to_lowercase())
        .filter(|e| e == "mp3" || e == "opus")
        .ok_or_else(|| {
            err(
                StatusCode::BAD_REQUEST,
                "Only MP3 and Opus files are supported",
            )
        })?;
    let cover = parts.remove("cover_image").filter(|c| !c.data.is_empty());

    let dir = s.cfg.media_dir.clone();
    // Cover dikonversi ke WebP: lebih kecil, dan tidak ada file berekstensi sembarang yang disajikan.
    let (duration, audio_name, cover_name) = tokio::task::spawn_blocking(move || {
        let cover_name = match cover {
            Some(c) => Some(
                media::save_webp(&c.data, &dir, "cover")
                    .ok_or("Cover image is not a valid image")?,
            ),
            None => None,
        };
        let duration = if ext == "opus" {
            opus_duration(&audio.data)
        } else {
            mp3_duration::from_read(&mut std::io::Cursor::new(&audio.data))
                .map_or(0, |d| d.as_secs() as i64)
        };
        let audio_name = format!("song_{}.{ext}", uuid::Uuid::new_v4());
        std::fs::create_dir_all(&dir)
            .and_then(|_| std::fs::write(dir.join(&audio_name), &audio.data))
            .map_err(|e| {
                tracing::error!("simpan audio: {e}");
                "Failed to store audio file"
            })?;
        Ok::<_, &str>((duration, audio_name, cover_name))
    })
    .await
    .unwrap()
    .map_err(|m| err(StatusCode::BAD_REQUEST, m))?;

    let id: i64 = sqlx::query_scalar(
        "INSERT INTO songs (title, artist, album, genre, duration, file_path, cover_image_path, owner_id)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING id",
    )
    .bind(title)
    .bind(artist)
    .bind(album)
    .bind(genre)
    .bind(duration)
    .bind(audio_name)
    .bind(cover_name)
    .bind(u.id)
    .fetch_one(&s.db)
    .await?;
    Ok(Json(s.song_out(find_song(&s, id).await?)))
}

/// Durasi Ogg Opus (detik): granule position halaman Ogg terakhir dikurangi pre-skip,
/// selalu pada 48 kHz. 0 bila bukan Ogg Opus yang valid.
fn opus_duration(data: &[u8]) -> i64 {
    let find = |pat: &[u8]| data.windows(pat.len()).position(|w| w == pat);
    let (Some(head), Some(last)) = (
        find(b"OpusHead"),
        data.windows(4).rposition(|w| w == b"OggS"),
    ) else {
        return 0;
    };
    let (Some(pre_skip), Some(granule)) = (
        data.get(head + 10..head + 12),
        data.get(last + 6..last + 14),
    ) else {
        return 0;
    };
    let pre_skip = u16::from_le_bytes([pre_skip[0], pre_skip[1]]) as u64;
    let granule = u64::from_le_bytes(granule.try_into().unwrap());
    (granule.saturating_sub(pre_skip) / 48_000) as i64
}

// ---------- Playlist ----------

#[derive(Serialize)]
pub struct PlaylistOut {
    id: i64,
    name: String,
    owner_id: i64,
    songs: Vec<SongOut>,
}

async fn playlist_out(
    s: &AppState,
    id: i64,
    name: String,
    owner_id: i64,
) -> ApiResult<PlaylistOut> {
    let songs = sqlx::query_as(
        "SELECT songs.* FROM songs JOIN playlist_songs ps ON ps.song_id = songs.id
         WHERE ps.playlist_id = $1 ORDER BY ps.position",
    )
    .bind(id)
    .fetch_all(&s.db)
    .await?;
    Ok(PlaylistOut {
        id,
        name,
        owner_id,
        songs: s.songs_out(songs).0,
    })
}

pub async fn playlists(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
) -> ApiResult<Json<Vec<PlaylistOut>>> {
    let rows: Vec<(i64, String)> =
        sqlx::query_as("SELECT id, name FROM playlists WHERE owner_id = $1 ORDER BY id")
            .bind(u.id)
            .fetch_all(&s.db)
            .await?;
    let mut out = Vec::with_capacity(rows.len());
    for (id, name) in rows {
        out.push(playlist_out(&s, id, name, u.id).await?);
    }
    Ok(Json(out))
}

#[derive(Deserialize)]
pub struct CreatePlaylist {
    name: String,
}

impl CreatePlaylist {
    fn name(self) -> ApiResult<String> {
        let name = self.name.trim();
        if name.is_empty() {
            return Err(err(StatusCode::BAD_REQUEST, "Playlist name is required"));
        }
        Ok(name.to_string())
    }
}

/// Nama playlist milik user; 404 bila tidak ada atau milik orang lain.
async fn owned_playlist(s: &AppState, id: i64, user_id: i64) -> ApiResult<String> {
    sqlx::query_scalar("SELECT name FROM playlists WHERE id = $1 AND owner_id = $2")
        .bind(id)
        .bind(user_id)
        .fetch_optional(&s.db)
        .await?
        .ok_or_else(|| err(StatusCode::NOT_FOUND, "Playlist not found"))
}

pub async fn create_playlist(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    JsonIn(req): JsonIn<CreatePlaylist>,
) -> ApiResult<Json<PlaylistOut>> {
    let name = req.name()?;
    let id: i64 =
        sqlx::query_scalar("INSERT INTO playlists (name, owner_id) VALUES ($1, $2) RETURNING id")
            .bind(&name)
            .bind(u.id)
            .fetch_one(&s.db)
            .await?;
    Ok(Json(PlaylistOut {
        id,
        name,
        owner_id: u.id,
        songs: vec![],
    }))
}

pub async fn rename_playlist(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    Path(id): Path<i64>,
    JsonIn(req): JsonIn<CreatePlaylist>,
) -> ApiResult<Json<PlaylistOut>> {
    owned_playlist(&s, id, u.id).await?;
    let name = req.name()?;
    sqlx::query("UPDATE playlists SET name = $1 WHERE id = $2")
        .bind(&name)
        .bind(id)
        .execute(&s.db)
        .await?;
    Ok(Json(playlist_out(&s, id, name, u.id).await?))
}

pub async fn delete_playlist(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Message>> {
    owned_playlist(&s, id, u.id).await?;
    // playlist_songs ikut terhapus (ON DELETE CASCADE).
    sqlx::query("DELETE FROM playlists WHERE id = $1")
        .bind(id)
        .execute(&s.db)
        .await?;
    Ok(message("Playlist deleted successfully"))
}

pub async fn remove_from_playlist(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    Path((playlist_id, song_id)): Path<(i64, i64)>,
) -> ApiResult<Json<PlaylistOut>> {
    let name = owned_playlist(&s, playlist_id, u.id).await?;
    sqlx::query("DELETE FROM playlist_songs WHERE playlist_id = $1 AND song_id = $2")
        .bind(playlist_id)
        .bind(song_id)
        .execute(&s.db)
        .await?;
    Ok(Json(playlist_out(&s, playlist_id, name, u.id).await?))
}

pub async fn add_to_playlist(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    Path((playlist_id, song_id)): Path<(i64, i64)>,
) -> ApiResult<Json<PlaylistOut>> {
    let name = owned_playlist(&s, playlist_id, u.id).await?;
    find_song(&s, song_id).await?;
    let added = sqlx::query(
        "INSERT INTO playlist_songs (playlist_id, song_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
    )
    .bind(playlist_id)
    .bind(song_id)
    .execute(&s.db)
    .await?;
    if added.rows_affected() == 0 {
        return Err(err(StatusCode::BAD_REQUEST, "Song already in playlist"));
    }
    Ok(Json(playlist_out(&s, playlist_id, name, u.id).await?))
}

// ---------- Lagu Disukai ----------

/// Lagu yang disukai user, terbaru disukai lebih dulu.
pub async fn liked(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
) -> ApiResult<Json<Vec<SongOut>>> {
    let songs = sqlx::query_as(
        "SELECT songs.* FROM songs JOIN liked_songs l ON l.song_id = songs.id
         WHERE l.user_id = $1 ORDER BY l.position DESC",
    )
    .bind(u.id)
    .fetch_all(&s.db)
    .await?;
    Ok(s.songs_out(songs))
}

pub async fn like(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Message>> {
    find_song(&s, id).await?;
    sqlx::query(
        "INSERT INTO liked_songs (user_id, song_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
    )
    .bind(u.id)
    .bind(id)
    .execute(&s.db)
    .await?;
    Ok(message("Song liked"))
}

pub async fn unlike(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Message>> {
    sqlx::query("DELETE FROM liked_songs WHERE user_id = $1 AND song_id = $2")
        .bind(u.id)
        .bind(id)
        .execute(&s.db)
        .await?;
    Ok(message("Song unliked"))
}

// ---------- Admin ----------

/// Kelola lagu (admin): terbaru dulu, ber-halaman (`skip`, `limit`, `q`);
/// jumlah total hasil di header `X-Total-Count`.
pub async fn admin_list(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    Query(p): Query<Page>,
) -> ApiResult<([(&'static str, String); 1], Json<Vec<SongOut>>)> {
    admin.require_admin()?;
    let songs = sqlx::query_as(concat!(
        "SELECT * FROM songs WHERE ",
        match_q!(),
        " ORDER BY id DESC LIMIT $2 OFFSET $3"
    ))
    .bind(p.q())
    .bind(p.limit())
    .bind(p.skip())
    .fetch_all(&s.db)
    .await?;
    let total: i64 = sqlx::query_scalar(concat!("SELECT COUNT(*) FROM songs WHERE ", match_q!()))
        .bind(p.q())
        .fetch_one(&s.db)
        .await?;
    Ok(([("x-total-count", total.to_string())], s.songs_out(songs)))
}

#[derive(Deserialize)]
pub struct AdminUpdateSong {
    title: Option<String>,
    artist: Option<String>,
    album: Option<String>,
    /// Satu atau beberapa genre dipisah koma; kosong = hapus genre.
    genre: Option<String>,
}

pub async fn admin_update(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    Path(id): Path<i64>,
    JsonIn(req): JsonIn<AdminUpdateSong>,
) -> ApiResult<Json<SongOut>> {
    admin.require_admin()?;
    find_song(&s, id).await?;
    sqlx::query(
        "UPDATE songs SET title = COALESCE($1, title), artist = COALESCE($2, artist), album = COALESCE($3, album),
         genre = CASE WHEN $6 THEN $4 ELSE genre END WHERE id = $5",
    )
    .bind(req.title)
    .bind(req.artist)
    .bind(req.album)
    .bind(req.genre.as_deref().and_then(normalize_genres))
    .bind(id)
    .bind(req.genre.is_some())
    .execute(&s.db)
    .await?;
    Ok(Json(s.song_out(find_song(&s, id).await?)))
}

pub async fn admin_delete(
    State(s): State<AppState>,
    CurrentUser(admin): CurrentUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Message>> {
    admin.require_admin()?;
    let song = find_song(&s, id).await?;
    // playlist_songs ikut terhapus (ON DELETE CASCADE).
    sqlx::query("DELETE FROM songs WHERE id = $1")
        .bind(id)
        .execute(&s.db)
        .await?;
    media::remove(&s.cfg.media_dir, Some(&song.file_path)).await;
    media::remove(&s.cfg.media_dir, song.cover_image_path.as_deref()).await;
    Ok(message("Song deleted successfully"))
}
