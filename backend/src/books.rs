//! Buku PDF publik: user terverifikasi membagikan PDF, semua orang bisa membaca.

use axum::{
    Json,
    extract::{Multipart, Path, Query, Request, State},
    http::StatusCode,
    response::Response,
};
use serde::Serialize;
use sqlx::FromRow;

use crate::{ApiResult, AppState, Message, auth::CurrentUser, err, media, message, songs::Page};

#[derive(FromRow)]
struct Book {
    id: i64,
    title: String,
    file_path: String,
    owner_id: i64,
    owner_username: String,
}

#[derive(Serialize)]
pub struct BookOut {
    id: i64,
    title: String,
    file_url: String,
    owner_id: i64,
    owner_username: String,
}

macro_rules! select {
    () => {
        "SELECT b.id, b.title, b.file_path, b.owner_id, u.username AS owner_username
         FROM books b JOIN users u ON u.id = b.owner_id "
    };
}

impl AppState {
    fn book_out(&self, b: Book) -> BookOut {
        BookOut {
            file_url: format!("{}/api/books/file/{}", self.cfg.base_url, b.id),
            id: b.id,
            title: b.title,
            owner_id: b.owner_id,
            owner_username: b.owner_username,
        }
    }
}

async fn find_book(s: &AppState, id: i64) -> ApiResult<Book> {
    sqlx::query_as(concat!(select!(), "WHERE b.id = $1"))
        .bind(id)
        .fetch_optional(&s.db)
        .await?
        .ok_or_else(|| err(StatusCode::NOT_FOUND, "Book not found"))
}

pub async fn list(
    State(s): State<AppState>,
    Query(p): Query<Page>,
) -> ApiResult<Json<Vec<BookOut>>> {
    let books: Vec<Book> = sqlx::query_as(concat!(
        select!(),
        "WHERE $1::text IS NULL OR strpos(lower(b.title), $1) > 0
         ORDER BY b.id DESC LIMIT $2 OFFSET $3"
    ))
    .bind(p.q())
    .bind(p.limit())
    .bind(p.skip())
    .fetch_all(&s.db)
    .await?;
    Ok(Json(books.into_iter().map(|b| s.book_out(b)).collect()))
}

pub async fn file(
    State(s): State<AppState>,
    Path(id): Path<i64>,
    req: Request,
) -> ApiResult<Response> {
    let book = find_book(&s, id).await?;
    media::serve_file(req, s.cfg.media_dir.join(book.file_path))
        .await
        .ok_or_else(|| err(StatusCode::NOT_FOUND, "Book file not found on server"))
}

pub async fn upload(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    mp: Multipart,
) -> ApiResult<Json<BookOut>> {
    u.require_verified()?;
    let mut parts = media::read_multipart(mp).await?;
    let title = media::text(media::required(&mut parts, "title")?)?
        .trim()
        .to_string();
    if title.is_empty() {
        return Err(err(StatusCode::UNPROCESSABLE_ENTITY, "Title is required"));
    }
    let pdf = media::required(&mut parts, "pdf_file")?;
    if !pdf.data.starts_with(b"%PDF-") {
        return Err(err(StatusCode::BAD_REQUEST, "Only PDF files are supported"));
    }
    let name = format!("book_{}.pdf", uuid::Uuid::new_v4());
    let path = s.cfg.media_dir.join(&name);
    let saved = tokio::fs::create_dir_all(&s.cfg.media_dir).await.is_ok()
        && tokio::fs::write(&path, &pdf.data).await.is_ok();
    if !saved {
        tracing::error!("simpan pdf gagal: {}", path.display());
        return Err(err(StatusCode::BAD_REQUEST, "Failed to store PDF file"));
    }
    let id: i64 = sqlx::query_scalar(
        "INSERT INTO books (title, file_path, owner_id) VALUES ($1, $2, $3) RETURNING id",
    )
    .bind(title)
    .bind(name)
    .bind(u.id)
    .fetch_one(&s.db)
    .await?;
    Ok(Json(s.book_out(find_book(&s, id).await?)))
}

/// Berhenti membagikan: hanya pemilik atau admin.
pub async fn delete(
    State(s): State<AppState>,
    CurrentUser(u): CurrentUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Message>> {
    let book = find_book(&s, id).await?;
    if book.owner_id != u.id {
        u.require_admin()?;
    }
    sqlx::query("DELETE FROM books WHERE id = $1")
        .bind(id)
        .execute(&s.db)
        .await?;
    media::remove(&s.cfg.media_dir, Some(&book.file_path)).await;
    Ok(message("Book deleted successfully"))
}
