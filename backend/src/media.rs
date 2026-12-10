use std::{collections::HashMap, path::Path, path::PathBuf};

use axum::{
    body::Bytes,
    extract::{Multipart, Request},
    http::StatusCode,
    response::{IntoResponse, Response},
};
use tower::ServiceExt;
use tower_http::services::ServeFile;

use crate::{ApiResult, err};

/// Kirim file dengan dukungan Range (seek audio) dan Content-Type dari ekstensi.
/// None bila file tidak ada.
pub async fn serve_file(req: Request, path: PathBuf) -> Option<Response> {
    if !tokio::fs::metadata(&path).await.is_ok_and(|m| m.is_file()) {
        return None;
    }
    let Ok(res) = ServeFile::new(path).oneshot(req).await;
    Some(res.into_response())
}

pub struct Part {
    pub file_name: Option<String>,
    pub content_type: Option<String>,
    pub data: Bytes,
}

pub async fn read_multipart(mut mp: Multipart) -> ApiResult<HashMap<String, Part>> {
    let bad = |e: axum::extract::multipart::MultipartError| err(e.status(), e.body_text());
    let mut parts = HashMap::new();
    while let Some(field) = mp.next_field().await.map_err(bad)? {
        let name = field.name().unwrap_or_default().to_string();
        let file_name = field.file_name().map(str::to_string);
        let content_type = field.content_type().map(str::to_string);
        let data = field.bytes().await.map_err(bad)?;
        parts.insert(
            name,
            Part {
                file_name,
                content_type,
                data,
            },
        );
    }
    Ok(parts)
}

pub fn required(parts: &mut HashMap<String, Part>, name: &str) -> ApiResult<Part> {
    parts.remove(name).ok_or_else(|| {
        err(
            StatusCode::UNPROCESSABLE_ENTITY,
            format!("Field required: {name}"),
        )
    })
}

pub fn text(part: Part) -> ApiResult<String> {
    String::from_utf8(part.data.to_vec())
        .map_err(|_| err(StatusCode::UNPROCESSABLE_ENTITY, "Invalid text field"))
}

/// Ubah gambar apa pun jadi WebP terkompresi (sisi terpanjang maks 1024 px, kualitas 80).
/// Mengembalikan nama file relatif terhadap `dir`, atau None bila bukan gambar valid.
pub fn save_webp(raw: &[u8], dir: &Path, prefix: &str) -> Option<String> {
    save_webp_max(raw, dir, prefix, 1024)
}

/// Seperti [save_webp] dengan batas sisi terpanjang [max] px (mis. backdrop lebar).
pub fn save_webp_max(raw: &[u8], dir: &Path, prefix: &str, max: u32) -> Option<String> {
    let mut img = image::load_from_memory(raw).ok()?;
    if img.width() > max || img.height() > max {
        img = img.thumbnail(max, max);
    }
    let (w, h) = (img.width(), img.height());
    let encoded = if img.color().has_alpha() {
        webp::Encoder::from_rgba(img.to_rgba8().as_raw(), w, h).encode(80.0)
    } else {
        webp::Encoder::from_rgb(img.to_rgb8().as_raw(), w, h).encode(80.0)
    };
    let name = format!("{prefix}_{}.webp", uuid::Uuid::new_v4());
    std::fs::create_dir_all(dir).ok()?;
    std::fs::write(dir.join(&name), &*encoded).ok()?;
    Some(name)
}

/// Simpan unggahan gambar sebagai WebP (sisi terpanjang maks [max] px).
/// 400 bila bukan gambar atau gambar rusak.
pub async fn save_image(
    dir: &Path,
    part: Part,
    prefix: &'static str,
    max: u32,
) -> ApiResult<String> {
    if !part
        .content_type
        .as_deref()
        .unwrap_or_default()
        .starts_with("image/")
    {
        return Err(err(
            StatusCode::BAD_REQUEST,
            "File provided is not an image",
        ));
    }
    let dir = dir.to_path_buf();
    tokio::task::spawn_blocking(move || save_webp_max(&part.data, &dir, prefix, max))
        .await
        .unwrap()
        .ok_or_else(|| {
            err(
                StatusCode::BAD_REQUEST,
                "File provided is not a valid image",
            )
        })
}

/// Hapus file media lama; diam saja bila sudah tidak ada.
pub async fn remove(dir: &Path, name: Option<&str>) {
    if let Some(name) = name {
        let _ = tokio::fs::remove_file(dir.join(name)).await;
    }
}
