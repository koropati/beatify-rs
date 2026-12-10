//! Captcha gambar untuk login: kode 5 karakter digambar dengan font bitmap 5×7
//! (tanpa dependency font), diberi warna/posisi acak dan garis pengganggu.
//! Jawaban disimpan di database, sekali pakai, kedaluwarsa 5 menit.

use axum::{Json, extract::State};
use image::{ImageFormat, Rgb, RgbImage};
use rand::random_range as rnd;
use serde::Serialize;

use crate::{ApiResult, AppState, auth::now};

const TTL_SECS: i64 = 5 * 60;
const LEN: usize = 5;
// 16:5 (320×100): klien menampilkannya memenuhi kotak captcha dengan rasio sama.
const SCALE: u32 = 7;
const W: u32 = 320;
const H: u32 = 100;

/// Tanpa karakter yang mirip (0/O, 1/I).
const GLYPHS: [(u8, [u8; 7]); 32] = [
    (
        b'A',
        [
            0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001,
        ],
    ),
    (
        b'B',
        [
            0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110,
        ],
    ),
    (
        b'C',
        [
            0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110,
        ],
    ),
    (
        b'D',
        [
            0b11110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11110,
        ],
    ),
    (
        b'E',
        [
            0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111,
        ],
    ),
    (
        b'F',
        [
            0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000,
        ],
    ),
    (
        b'G',
        [
            0b01110, 0b10001, 0b10000, 0b10111, 0b10001, 0b10001, 0b01111,
        ],
    ),
    (
        b'H',
        [
            0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001,
        ],
    ),
    (
        b'J',
        [
            0b00111, 0b00010, 0b00010, 0b00010, 0b00010, 0b10010, 0b01100,
        ],
    ),
    (
        b'K',
        [
            0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001,
        ],
    ),
    (
        b'L',
        [
            0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111,
        ],
    ),
    (
        b'M',
        [
            0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001,
        ],
    ),
    (
        b'N',
        [
            0b10001, 0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001,
        ],
    ),
    (
        b'P',
        [
            0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000,
        ],
    ),
    (
        b'Q',
        [
            0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101,
        ],
    ),
    (
        b'R',
        [
            0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001,
        ],
    ),
    (
        b'S',
        [
            0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110,
        ],
    ),
    (
        b'T',
        [
            0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100,
        ],
    ),
    (
        b'U',
        [
            0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110,
        ],
    ),
    (
        b'V',
        [
            0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100,
        ],
    ),
    (
        b'W',
        [
            0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b10101, 0b01010,
        ],
    ),
    (
        b'X',
        [
            0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001,
        ],
    ),
    (
        b'Y',
        [
            0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100,
        ],
    ),
    (
        b'Z',
        [
            0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111,
        ],
    ),
    (
        b'2',
        [
            0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b01000, 0b11111,
        ],
    ),
    (
        b'3',
        [
            0b11111, 0b00010, 0b00100, 0b00010, 0b00001, 0b10001, 0b01110,
        ],
    ),
    (
        b'4',
        [
            0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010,
        ],
    ),
    (
        b'5',
        [
            0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110,
        ],
    ),
    (
        b'6',
        [
            0b00110, 0b01000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110,
        ],
    ),
    (
        b'7',
        [
            0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000,
        ],
    ),
    (
        b'8',
        [
            0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110,
        ],
    ),
    (
        b'9',
        [
            0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00010, 0b01100,
        ],
    ),
];

#[derive(Serialize)]
pub struct Captcha {
    captcha_id: String,
    /// PNG sebagai data URI, langsung bisa ditampilkan.
    image: String,
}

fn render(code: &[u8]) -> Vec<u8> {
    let mut img = RgbImage::from_pixel(W, H, Rgb([241, 245, 249]));
    let line = |img: &mut RgbImage| {
        let (x0, y0) = (rnd(0..W) as f32, rnd(0..H) as f32);
        let (x1, y1) = (rnd(0..W) as f32, rnd(0..H) as f32);
        let c = Rgb([rnd(90..200), rnd(90..200), rnd(90..200)]);
        for i in 0..=400 {
            let t = i as f32 / 400.0;
            let (x, y) = ((x0 + (x1 - x0) * t) as u32, (y0 + (y1 - y0) * t) as u32);
            img.put_pixel(x.min(W - 1), y.min(H - 1), c);
        }
    };
    for _ in 0..6 {
        line(&mut img);
    }
    for (i, ch) in code.iter().enumerate() {
        let rows = GLYPHS
            .iter()
            .find(|(c, _)| c == ch)
            .map(|(_, r)| r)
            .unwrap();
        let color = Rgb([rnd(10..90), rnd(10..90), rnd(60..140)]);
        let x0 = 18 + i as u32 * 58 + rnd(0..8);
        let y0 = 12 + rnd(0..30);
        let slant = rnd(-2i32..=2);
        for (ry, bits) in rows.iter().enumerate() {
            for rx in 0..5u32 {
                if bits & (0b10000 >> rx) == 0 {
                    continue;
                }
                let shift = slant * 2 * (3 - ry as i32);
                for dy in 0..SCALE {
                    for dx in 0..SCALE {
                        let x = (x0 + rx * SCALE + dx) as i32 + shift;
                        let y = y0 + ry as u32 * SCALE + dy;
                        img.put_pixel(x.clamp(0, W as i32 - 1) as u32, y.min(H - 1), color);
                    }
                }
            }
        }
    }
    for _ in 0..4 {
        line(&mut img);
    }
    for _ in 0..900 {
        let (x, y) = (rnd(0..W), rnd(0..H));
        img.put_pixel(x, y, Rgb([rnd(0..255), rnd(0..255), rnd(0..255)]));
    }
    let mut png = std::io::Cursor::new(Vec::new());
    img.write_to(&mut png, ImageFormat::Png).unwrap();
    png.into_inner()
}

fn base64(data: &[u8]) -> String {
    const A: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(data.len().div_ceil(3) * 4);
    for chunk in data.chunks(3) {
        let b = [
            chunk[0],
            *chunk.get(1).unwrap_or(&0),
            *chunk.get(2).unwrap_or(&0),
        ];
        let n = u32::from_be_bytes([0, b[0], b[1], b[2]]);
        for i in 0..4 {
            out.push(if i <= chunk.len() {
                A[(n >> (18 - 6 * i) & 63) as usize] as char
            } else {
                '='
            });
        }
    }
    out
}

// ponytail: siapa pun bisa meminta captcha; baris kedaluwarsa dibersihkan setiap
// permintaan. Tambah rate limit per IP bila tabel ini dibanjiri.
pub async fn new(State(s): State<AppState>) -> ApiResult<Json<Captcha>> {
    let code: Vec<u8> = (0..LEN).map(|_| GLYPHS[rnd(0..GLYPHS.len())].0).collect();
    let id = uuid::Uuid::new_v4().to_string();
    sqlx::query("DELETE FROM captchas WHERE expires_at <= $1")
        .bind(now())
        .execute(&s.db)
        .await?;
    sqlx::query("INSERT INTO captchas (id, answer, expires_at) VALUES ($1, $2, $3)")
        .bind(&id)
        .bind(String::from_utf8(code.clone()).unwrap())
        .bind(now() + TTL_SECS)
        .execute(&s.db)
        .await?;
    let png = tokio::task::spawn_blocking(move || render(&code))
        .await
        .unwrap();
    Ok(Json(Captcha {
        captcha_id: id,
        image: format!("data:image/png;base64,{}", base64(&png)),
    }))
}

/// Pakai captcha (sekali saja): true bila jawaban cocok (tanpa beda huruf besar/kecil)
/// dan belum kedaluwarsa.
pub async fn verify(s: &AppState, id: &str, answer: &str) -> ApiResult<bool> {
    let stored: Option<String> = sqlx::query_scalar(
        "DELETE FROM captchas WHERE id = $1 AND expires_at > $2 RETURNING answer",
    )
    .bind(id)
    .bind(now())
    .fetch_optional(&s.db)
    .await?;
    Ok(stored.is_some_and(|a| a.eq_ignore_ascii_case(answer.trim())))
}

#[cfg(test)]
mod tests {
    use super::base64;

    #[test]
    fn base64_matches_rfc4648() {
        for (raw, enc) in [
            ("", ""),
            ("f", "Zg=="),
            ("fo", "Zm8="),
            ("foo", "Zm9v"),
            ("foobar", "Zm9vYmFy"),
        ] {
            assert_eq!(base64(raw.as_bytes()), enc);
        }
    }
}
