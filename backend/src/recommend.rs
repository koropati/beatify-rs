//! Riwayat putar, statistik, dan beranda personal per user.
//!
//! Rekomendasi = gabungan tiga sinyal (semua dinormalisasi ke 0..1):
//! - collaborative filtering berbasis user: kemiripan cosine antar-user atas bobot
//!   ln(1 + jumlah putar); lagu yang sering diputar user mirip mendapat skor tinggi,
//! - afinitas konten: seberapa sering user memutar artis/genre lagu tersebut,
//! - popularitas global.
//!
//! User baru (belum ada riwayat) otomatis mendapat lagu populer lalu terbaru.
//!
//! Bila admin sudah menjalankan personalisasi AI untuk user ini (lihat `ai.rs`),
//! rekomendasi AI-nya diselang-seling dengan rekomendasi statistik di atas.
//!
//! Mix: mix pribadi dari AI, per artis & genre favorit, campuran dua genre favorit,
//! lintas artis, lalu mix katalog dari AI yang paling cocok dengan selera user.
//! Judul mix selalu unik.

use std::collections::{HashMap, HashSet};

use axum::{
    Json,
    extract::{Path, State},
};
use serde::Serialize;

use crate::{
    ApiResult, AppState, Message,
    auth::{CurrentUser, now},
    message,
    songs::{AlbumOut, ArtistOut, Song, SongOut, artist_profiles, find_song, split_genres},
};

const W_CF: f64 = 0.4;
const W_CONTENT: f64 = 0.45;
const W_POP: f64 = 0.15;
const SECTION_SIZE: usize = 12;
const WEEK: i64 = 7 * 24 * 3600;
/// Mix AI yang tampil di beranda per user.
const AI_MIXES: usize = 8;
/// Lagu per artis di "Mix Lintas Artis".
const PER_ARTIST: usize = 2;

pub async fn record_play(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Message>> {
    find_song(&s, id).await?;
    sqlx::query("INSERT INTO plays (user_id, song_id, played_at) VALUES ($1, $2, $3)")
        .bind(u.id)
        .bind(id)
        .bind(now())
        .execute(&s.db)
        .await?;
    Ok(message("Play recorded"))
}

#[derive(Serialize)]
pub struct Named {
    name: String,
    plays: i64,
}

#[derive(Serialize)]
pub struct Stats {
    total_plays: i64,
    total_seconds: i64,
    top_artists: Vec<Named>,
    top_genres: Vec<Named>,
}

#[derive(Serialize)]
pub struct Section {
    key: &'static str,
    title: String,
    songs: Vec<SongOut>,
}

#[derive(Serialize)]
pub struct Home {
    stats: Stats,
    sections: Vec<Section>,
    /// Artis untukmu: artis favorit dulu, lalu artis dari lagu rekomendasi.
    artists: Vec<ArtistOut>,
    /// Album untukmu: album dari lagu rekomendasi, lalu album yang sering diputar.
    albums: Vec<AlbumOut>,
}

type Weights = HashMap<i64, f64>;

fn weight(count: i64) -> f64 {
    (1.0 + count as f64).ln()
}

fn norm(v: &Weights) -> f64 {
    v.values().map(|w| w * w).sum::<f64>().sqrt()
}

/// Bagi setiap nilai dengan nilai terbesar (0..1); peta kosong/nol tetap nol.
fn normalized(m: HashMap<i64, f64>) -> HashMap<i64, f64> {
    let max = m.values().cloned().fold(0.0, f64::max);
    m.into_iter()
        .map(|(k, v)| (k, if max > 0.0 { v / max } else { 0.0 }))
        .collect()
}

fn genres_of(s: &Song) -> impl Iterator<Item = &str> {
    split_genres(s.genre.as_deref())
}

/// Gabungkan dua daftar bergantian (a1, b1, a2, b2, ...) tanpa duplikat.
fn interleave(a: &[i64], b: &[i64]) -> Vec<i64> {
    let mut seen = HashSet::new();
    (0..a.len().max(b.len()))
        .flat_map(|i| [a.get(i), b.get(i)])
        .flatten()
        .copied()
        .filter(|id| seen.insert(*id))
        .collect()
}

fn ids(songs: &[&Song]) -> Vec<i64> {
    songs.iter().map(|s| s.id).collect()
}

fn trimmed(v: Option<&str>) -> Option<&str> {
    v.map(str::trim).filter(|v| !v.is_empty())
}

/// Kelompokkan lagu per kunci (artis/album, di-trim), lagu urut id.
fn group_by<'a>(
    songs: &'a HashMap<i64, Song>,
    key: impl Fn(&'a Song) -> Option<&'a str>,
) -> HashMap<&'a str, Vec<&'a Song>> {
    let mut m: HashMap<&str, Vec<&Song>> = HashMap::new();
    for s in songs.values() {
        if let Some(k) = key(s) {
            m.entry(k).or_default().push(s);
        }
    }
    for v in m.values_mut() {
        v.sort_by_key(|s| s.id);
    }
    m
}

/// Cover lagu pertama yang punya cover.
fn first_cover<'a>(songs: &[&'a Song]) -> Option<&'a str> {
    songs.iter().find_map(|s| s.cover_image_path.as_deref())
}

/// Kunci unik [keys] (urut kemunculan) yang ada di [groups], maksimal satu seksi.
fn pick<'a>(
    keys: impl Iterator<Item = &'a str>,
    groups: &HashMap<&'a str, Vec<&'a Song>>,
) -> Vec<&'a str> {
    let mut seen = HashSet::new();
    keys.filter(|k| groups.contains_key(k) && seen.insert(*k))
        .take(SECTION_SIZE)
        .collect()
}

/// Jumlah putar per kunci (artis/genre), terurut menurun lalu nama.
fn tally<'a>(items: impl Iterator<Item = (&'a str, i64)>) -> Vec<Named> {
    let mut m: HashMap<&str, i64> = HashMap::new();
    for (k, c) in items {
        *m.entry(k).or_default() += c;
    }
    let mut v: Vec<Named> = m
        .into_iter()
        .map(|(name, plays)| Named {
            name: name.to_string(),
            plays,
        })
        .collect();
    v.sort_by(|a, b| b.plays.cmp(&a.plays).then_with(|| a.name.cmp(&b.name)));
    v
}

/// ID lagu rekomendasi untuk [me] (belum pernah ia putar), skor tertinggi dulu.
fn recommend(me: i64, counts: &[(i64, i64, i64)], songs: &HashMap<i64, Song>) -> Vec<i64> {
    let mut users: HashMap<i64, Weights> = HashMap::new();
    let mut pop: HashMap<i64, f64> = HashMap::new();
    for &(user, song, c) in counts {
        users.entry(user).or_default().insert(song, weight(c));
        *pop.entry(song).or_default() += weight(c);
    }
    let mine = users.remove(&me).unwrap_or_default();
    let my_norm = norm(&mine);

    // Collaborative filtering: Σ sim(me, v) · bobot relatif v (0..1) atas lagu yang
    // belum saya putar. Tidak dinormalisasi ke maksimum supaya kemiripan lemah
    // tetap bernilai kecil (dibatasi 1).
    let mut cf: HashMap<i64, f64> = HashMap::new();
    for theirs in users.values() {
        let dot: f64 = mine
            .iter()
            .filter_map(|(s, w)| theirs.get(s).map(|t| w * t))
            .sum();
        if dot == 0.0 {
            continue;
        }
        let sim = dot / (my_norm * norm(theirs));
        let max = theirs.values().cloned().fold(0.0, f64::max);
        for (s, w) in theirs {
            if !mine.contains_key(s) {
                *cf.entry(*s).or_default() += sim * w / max;
            }
        }
    }
    let pop = normalized(pop);

    // Afinitas artis & genre: porsi bobot putar user untuk artis/genre itu.
    let total: f64 = mine.values().sum();
    let mut artist_aff: HashMap<&str, f64> = HashMap::new();
    let mut genre_aff: HashMap<&str, f64> = HashMap::new();
    for (song, w) in mine
        .iter()
        .filter_map(|(s, w)| Some((songs.get(s)?, w / total)))
    {
        *artist_aff.entry(&song.artist).or_default() += w;
        for g in genres_of(song) {
            *genre_aff.entry(g).or_default() += w;
        }
    }

    let mut scored: Vec<(f64, i64)> = songs
        .values()
        .filter(|s| !mine.contains_key(&s.id))
        .map(|s| {
            let content = 0.6 * artist_aff.get(s.artist.as_str()).unwrap_or(&0.0)
                + 0.4
                    * genres_of(s)
                        .filter_map(|g| genre_aff.get(g))
                        .fold(0.0_f64, |a, b| a.max(*b));
            let score = W_CF * cf.get(&s.id).unwrap_or(&0.0).min(1.0)
                + W_CONTENT * content
                + W_POP * pop.get(&s.id).unwrap_or(&0.0);
            (score, s.id)
        })
        .collect();
    // Skor sama (mis. user baru tanpa data) → lagu terbaru dulu.
    scored.sort_by(|a, b| b.0.total_cmp(&a.0).then(b.1.cmp(&a.1)));
    scored.into_iter().map(|(_, id)| id).collect()
}

// ponytail: semua riwayat putar dimuat ke memori per request; cukup untuk server
// rumahan. Bila data besar, hitung matriks kemiripan berkala dan simpan di tabel.
pub async fn home(State(s): State<AppState>, CurrentUser(u): CurrentUser) -> ApiResult<Json<Home>> {
    let songs: HashMap<i64, Song> = sqlx::query_as::<_, Song>("SELECT * FROM songs")
        .fetch_all(&s.db)
        .await?
        .into_iter()
        .map(|s| (s.id, s))
        .collect();
    let counts: Vec<(i64, i64, i64)> =
        sqlx::query_as("SELECT user_id, song_id, COUNT(*) FROM plays GROUP BY user_id, song_id")
            .fetch_all(&s.db)
            .await?;
    let recent: Vec<i64> = sqlx::query_scalar(
        "SELECT song_id FROM plays WHERE user_id = $1 GROUP BY song_id ORDER BY MAX(id) DESC LIMIT $2",
    )
    .bind(u.id)
    .bind(SECTION_SIZE as i64)
    .fetch_all(&s.db)
    .await?;
    let trending: Vec<i64> = sqlx::query_scalar(
        "SELECT song_id FROM plays WHERE played_at > $1 GROUP BY song_id ORDER BY COUNT(*) DESC, song_id LIMIT $2",
    )
    .bind(now() - WEEK)
    .bind(SECTION_SIZE as i64)
    .fetch_all(&s.db)
    .await?;

    let mut mine: Vec<(i64, i64)> = counts
        .iter()
        .filter(|(user, ..)| *user == u.id)
        .map(|&(_, song, c)| (song, c))
        .collect();
    mine.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let played = || {
        mine.iter()
            .filter_map(|(id, c)| songs.get(id).map(|s| (s, *c)))
    };
    let stats = Stats {
        total_plays: mine.iter().map(|(_, c)| c).sum(),
        total_seconds: played().map(|(s, c)| s.duration * c).sum(),
        top_artists: tally(played().map(|(s, c)| (s.artist.as_str(), c))),
        top_genres: tally(played().flat_map(|(s, c)| genres_of(s).map(move |g| (g, c)))),
    };

    let out = |ids: &mut dyn Iterator<Item = i64>| -> Vec<SongOut> {
        ids.filter_map(|id| songs.get(&id))
            .take(SECTION_SIZE)
            .map(|song| s.song_out(song.clone()))
            .collect()
    };
    let played_ids: HashSet<i64> = mine.iter().map(|(id, _)| *id).collect();
    // Rekomendasi AI pribadi (yang belum diputar) bergantian dengan rekomendasi statistik.
    let ai_rec: Vec<i64> = sqlx::query_scalar("SELECT recommended FROM user_ai WHERE user_id = $1")
        .bind(u.id)
        .fetch_optional(&s.db)
        .await?
        .unwrap_or_default();
    let ai_rec: Vec<i64> = ai_rec
        .into_iter()
        .filter(|id| !played_ids.contains(id))
        .collect();
    let rec = interleave(&ai_rec, &recommend(u.id, &counts, &songs));
    // Urutan minat: lagu rekomendasi (belum diputar), lalu yang sering diputar.
    let ranked: Vec<&Song> = rec
        .iter()
        .chain(mine.iter().map(|(id, _)| id))
        .filter_map(|id| songs.get(id))
        .collect();
    let by_artist = group_by(&songs, |s| trimmed(Some(&s.artist)));
    let profiles = artist_profiles(&s).await?;
    let by_album = group_by(&songs, |s| trimmed(s.album.as_deref()));

    let artists = pick(
        stats
            .top_artists
            .iter()
            .map(|n| n.name.trim())
            .chain(ranked.iter().map(|s| s.artist.trim())),
        &by_artist,
    )
    .into_iter()
    .map(|name| {
        let g = &by_artist[name];
        let profile = profiles.iter().find(|p| p.name == name);
        s.artist_out(name.to_string(), g.len() as i64, first_cover(g), profile)
    })
    .collect();
    let albums = pick(
        ranked.iter().filter_map(|s| trimmed(s.album.as_deref())),
        &by_album,
    )
    .into_iter()
    .map(|name| {
        let g = &by_album[name];
        let various = g.iter().any(|s| s.artist.trim() != g[0].artist.trim());
        AlbumOut {
            name: name.to_string(),
            artist: if various {
                "Various Artists".into()
            } else {
                g[0].artist.trim().to_string()
            },
            song_count: g.len() as i64,
            total_seconds: g.iter().map(|s| s.duration).sum(),
            cover_image_url: first_cover(g).map(|c| s.media_url(c)),
        }
    })
    .collect();

    let mut sections = vec![
        Section {
            key: "for_you",
            title: "Rekomendasi untukmu".into(),
            songs: out(&mut rec.iter().copied()),
        },
        Section {
            key: "top",
            title: "Sering kamu putar".into(),
            songs: out(&mut mine.iter().map(|(id, _)| *id)),
        },
        Section {
            key: "recent",
            title: "Baru saja diputar".into(),
            songs: out(&mut recent.into_iter()),
        },
    ];
    // Mix pribadi dari AI dulu.
    let personal: Vec<(String, Vec<i64>)> =
        sqlx::query_as("SELECT name, song_ids FROM user_ai_mixes WHERE user_id = $1 ORDER BY id")
            .bind(u.id)
            .fetch_all(&s.db)
            .await?;
    for (name, ids) in personal {
        sections.push(Section {
            key: "personal_mix",
            title: name,
            songs: out(&mut ids.into_iter()),
        });
    }
    // Mix per artis favorit: lagu artis itu lalu lagu lain dengan genre serupa.
    for fav in stats.top_artists.iter().take(2) {
        let name = fav.name.trim();
        let own = &by_artist[name];
        let genres: HashSet<&str> = own.iter().flat_map(|s| genres_of(s)).collect();
        let related = ranked
            .iter()
            .filter(|s| s.artist.trim() != name && genres_of(s).any(|g| genres.contains(g)));
        sections.push(Section {
            key: "artist_mix",
            title: format!("Mix {name}"),
            songs: out(&mut own.iter().chain(related).map(|s| s.id)),
        });
    }
    // Mix per genre favorit (terbaru dulu), lalu campuran dua genre teratas.
    let newest: Vec<&Song> = {
        let mut v: Vec<&Song> = songs.values().collect();
        v.sort_unstable_by_key(|s| std::cmp::Reverse(s.id));
        v
    };
    let of_genre = |g: &str| -> Vec<&Song> {
        newest
            .iter()
            .copied()
            .filter(|s| genres_of(s).any(|x| x == g))
            .collect()
    };
    let top_genres: Vec<&str> = stats
        .top_genres
        .iter()
        .take(2)
        .map(|n| n.name.as_str())
        .collect();
    for g in &top_genres {
        sections.push(Section {
            key: "genre_mix",
            title: format!("Mix {g}"),
            songs: out(&mut of_genre(g).iter().map(|s| s.id)),
        });
    }
    if let [a, b] = top_genres[..] {
        sections.push(Section {
            key: "blend_mix",
            title: format!("Mix {a} & {b}"),
            songs: out(&mut interleave(&ids(&of_genre(a)), &ids(&of_genre(b))).into_iter()),
        });
    }
    // Lintas artis: lagu rekomendasi, maksimal PER_ARTIST lagu per artis.
    let mut per_artist: HashMap<&str, usize> = HashMap::new();
    let cross: Vec<i64> = ranked
        .iter()
        .filter(|s| {
            let n = per_artist.entry(s.artist.trim()).or_default();
            *n += 1;
            *n <= PER_ARTIST
        })
        .map(|s| s.id)
        .collect();
    if per_artist.len() >= 3 {
        sections.push(Section {
            key: "cross_mix",
            title: "Mix Lintas Artis".into(),
            songs: out(&mut cross.into_iter()),
        });
    }
    // Mix AI, yang paling cocok dulu: lagu yang pernah diputar (×2), artis/genre favorit.
    let mut ai: Vec<(String, Vec<i64>)> =
        sqlx::query_as("SELECT name, song_ids FROM ai_mixes ORDER BY id")
            .fetch_all(&s.db)
            .await?;
    let fav_artists: HashSet<&str> = stats
        .top_artists
        .iter()
        .take(5)
        .map(|n| n.name.trim())
        .collect();
    let fav_genres: HashSet<&str> = stats
        .top_genres
        .iter()
        .take(5)
        .map(|n| n.name.as_str())
        .collect();
    let fit = |ids: &[i64]| -> usize {
        ids.iter()
            .filter_map(|id| songs.get(id))
            .map(|s| {
                2 * played_ids.contains(&s.id) as usize
                    + fav_artists.contains(s.artist.trim()) as usize
                    + genres_of(s).any(|g| fav_genres.contains(g)) as usize
            })
            .sum()
    };
    ai.sort_by_cached_key(|(_, ids)| std::cmp::Reverse(fit(ids)));
    for (name, ids) in ai.into_iter().take(AI_MIXES) {
        sections.push(Section {
            key: "ai_mix",
            title: name,
            songs: out(&mut ids.into_iter()),
        });
    }
    sections.push(Section {
        key: "trending",
        title: "Populer minggu ini".into(),
        songs: out(&mut trending.into_iter()),
    });
    // Judul unik (mis. mix AI "Mix Pop" kalah dari mix genre favorit yang sama).
    let mut titles = HashSet::new();
    sections.retain(|sec| !sec.songs.is_empty() && titles.insert(sec.title.to_lowercase()));
    Ok(Json(Home {
        stats,
        sections,
        artists,
        albums,
    }))
}
