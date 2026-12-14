# Beatify (Rust) 🎵

Port dari [beatify](https://github.com/koropati/beatify): aplikasi music streaming Flutter dengan backend
yang ditulis ulang dalam **Rust** (Axum + PostgreSQL). Kontrak API sama persis, jadi `flutter_app/` tidak berubah
selain domain API.

- Web: **https://beatify.satriakode.web.id** (Flutter web)
- API: **https://beatify-api.satriakode.web.id**
- Android/iOS/desktop: build dari `flutter_app/`

| Folder | Isi |
|---|---|
| `backend/src` | `lib.rs` (router, config, error `{"detail"}`), `auth.rs` (JWT HS256 + bcrypt), `users.rs` (profil + admin user), `songs.rs` (lagu, streaming Range, playlist, admin lagu), `media.rs` (multipart, WebP) |
| `backend/migrations` | skema PostgreSQL (dijalankan otomatis saat start) |
| `backend/deploy` | installer home server, unit systemd, updater rilis, site nginx untuk web |
| `flutter_app` | client Flutter (Android, iOS, Web, desktop) |

Beda dari versi Python: cover lagu juga dikonversi ke WebP, URL media di playlist/profil memakai
`PUBLIC_BASE_URL` (bukan hardcode), streaming mendukung HTTP Range (seek), login menahan timing attack,
dan token reset sandi hanya dikirim di respons bila `RESET_TOKEN_IN_RESPONSE=true` (mode demo).

Analisis AI (`ai.rs`): admin mengisi API key DeepSeek/Anthropic/OpenAI/Gemini di tab Pengaturan, memilih
satu yang aktif, lalu menjalankan analisis. AI membuat mix (per penyanyi beserta band lainnya, genre,
campuran genre, tema/mood) untuk beranda dan melengkapi genre yang kosong. Personalisasi per user: AI membaca riwayat dengar
user lalu memilih rekomendasi + mix pribadi yang digabung dengan rekomendasi statistik; dipicu admin per
user atau otomatis sesuai jadwal (server mengecek tiap 10 menit, hanya user aktif — memutar lagu dalam 24 jam terakhir — yang memutar lagu baru). Key disimpan di tabel `settings`;
`AI_BASE_URL` (opsional) mengganti host semua provider, mis. untuk gateway.

## MCP (AI agent)

`POST /mcp` adalah server MCP (Streamable HTTP). Tiap user membuat token pribadi di Profil → **Akses MCP**
(`POST/DELETE /api/users/me/mcp-token`, token `bfy_…` hanya tampil sekali, disimpan sebagai SHA-256), lalu:

```sh
claude mcp add --transport http beatify https://beatify-api.satriakode.web.id/mcp \
  --header "Authorization: Bearer bfy_..."
```

Tool diteruskan ke route API yang sama dengan token pemanggil, jadi hak akses persis seperti di aplikasi;
tool admin (kelola lagu/user/AI, `upload_song` dari URL untuk upload album/bulk) hanya muncul untuk admin.
File lokal di-upload agent lewat `curl -F ... /api/songs/upload` dengan token yang sama (token MCP juga
berlaku di API biasa).

## Dev

```sh
podman run -d --name beatify-pg -e POSTGRES_PASSWORD=test -p 127.0.0.1:55433:5432 postgres:17
export DATABASE_URL=postgres://postgres:test@127.0.0.1:55433/postgres
cd backend
SECRET_KEY=$(openssl rand -hex 32) RESET_TOKEN_IN_RESPONSE=true cargo run   # http://127.0.0.1:8000
cargo llvm-cov --ignore-filename-regex 'src/main.rs'   # test (DB baru per test via #[sqlx::test]) + coverage 100%
```

Admin: user pertama yang register otomatis admin, atau
`ADMIN_USERNAME=.. ADMIN_EMAIL=.. ADMIN_PASSWORD=.. cargo run -- create-admin`.

Flutter: `cd flutter_app && flutter run` (Android/iOS/desktop) atau `flutter run -d chrome` / `flutter build web` (web).

## SonarQube

Push ke `main` dianalisis di https://sonar.satriakode.web.id (project `beatify-rs`, coverage Rust + Flutter
dari CI). Secret GitHub diisi dari file lokal:

```sh
cp .env.github.example .env.github   # isi SONAR_TOKEN (token analisis dari SonarQube)
scripts/set-github-secrets.sh
```

Tanpa secret, job `sonarqube` di CI dilewati.

## Deploy (home server)

Deploy bersifat *pull*: tidak ada SSH/port yang dibuka untuk CI.

1. **Rilis** `vX.Y.Z` di GitHub → workflow `CI` menjalankan test (Rust + Flutter), build binary API dan Flutter web,
   lalu melampirkannya ke rilis beserta `SHA256SUMS`.
2. Di server, `beatify-update.timer` (tiap 2 menit) melihat rilis terbaru, cek SHA-256, pasang API + web ke `/opt/beatify`,
   restart, cek kesehatan; bila API gagal start otomatis rollback ke binary sebelumnya. Pre-release tidak di-deploy.

Pemasangan awal (sekali, setelah ada rilis pertama):

```sh
ssh homeserver-lan
git clone https://github.com/koropati/beatify-rs ~/beatify-rs
sudo bash ~/beatify-rs/backend/deploy/beatify-install.sh
```

| Hal | Lokasi |
|---|---|
| Konfigurasi | `/etc/beatify/env` |
| Database | PostgreSQL `beatify` (peer auth via unix socket) — backup: `sudo -u postgres pg_dump beatify` |
| Media | `/var/lib/beatify/media` — backup folder ini |
| Web statis | `/opt/beatify/web` (nginx `127.0.0.1:8101`) |
| Log | `journalctl -u beatify -f`, `journalctl -u beatify-update` |
| Versi terpasang | `/opt/beatify/VERSION` |
| Deploy manual sekarang | `sudo systemctl start beatify-update` |
| Lupa sandi admin | `sudo bash ~/beatify-rs/backend/deploy/beatify-install.sh --reset-admin` |
| Publik | API `beatify-api.satriakode.web.id` → `127.0.0.1:8100`, web `beatify.satriakode.web.id` → `127.0.0.1:8101` (Cloudflare Tunnel `homelab`) |
