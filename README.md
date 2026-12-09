# Beatify (Rust) 🎵

Port dari [beatify](https://github.com/koropati/beatify): aplikasi music streaming Flutter dengan backend
yang ditulis ulang dalam **Rust** (Axum + SQLite). Kontrak API sama persis, jadi `flutter_app/` tidak berubah
selain domain API: `https://beatify-api.satriakode.web.id`.

| Folder | Isi |
|---|---|
| `backend/src` | `lib.rs` (router, config, error `{"detail"}`), `auth.rs` (JWT HS256 + bcrypt), `users.rs` (profil + admin user), `songs.rs` (lagu, streaming Range, playlist, admin lagu), `media.rs` (multipart, WebP) |
| `backend/migrations` | skema SQLite (dijalankan otomatis saat start) |
| `backend/deploy` | installer home server, unit systemd, updater rilis |
| `flutter_app` | client Flutter (Android, iOS, Web, desktop) |

Beda dari versi Python: cover lagu juga dikonversi ke WebP, URL media di playlist/profil memakai
`PUBLIC_BASE_URL` (bukan hardcode), streaming mendukung HTTP Range (seek), login menahan timing attack,
dan token reset sandi hanya dikirim di respons bila `RESET_TOKEN_IN_RESPONSE=true` (mode demo).

## Dev

```sh
cd backend
SECRET_KEY=$(openssl rand -hex 32) RESET_TOKEN_IN_RESPONSE=true cargo run   # http://127.0.0.1:8000
cargo llvm-cov --ignore-filename-regex 'src/main.rs'                       # test + coverage (target 100%)
```

Admin: user pertama yang register otomatis admin, atau
`ADMIN_USERNAME=.. ADMIN_EMAIL=.. ADMIN_PASSWORD=.. cargo run -- create-admin`.

Flutter: lihat `flutter_app/README.md` (`flutter pub get && flutter run`).

## Deploy (home server)

Deploy bersifat *pull*: tidak ada SSH/port yang dibuka untuk CI.

1. **Rilis** `vX.Y.Z` di GitHub → workflow `Backend` menjalankan test, build binary, melampirkannya ke rilis.
2. Di server, `beatify-update.timer` (tiap 2 menit) melihat rilis terbaru, cek SHA-256, pasang ke `/opt/beatify`,
   restart, cek kesehatan; bila gagal otomatis rollback ke binary sebelumnya. Pre-release tidak di-deploy.

Pemasangan awal (sekali, setelah ada rilis pertama):

```sh
ssh homeserver-lan
git clone https://github.com/koropati/beatify-rs ~/beatify-rs
sudo bash ~/beatify-rs/backend/deploy/beatify-install.sh
```

| Hal | Lokasi |
|---|---|
| Konfigurasi | `/etc/beatify/env` |
| Data (SQLite + media) | `/var/lib/beatify` — backup folder ini |
| Log | `journalctl -u beatify -f`, `journalctl -u beatify-update` |
| Versi terpasang | `/opt/beatify/VERSION` |
| Deploy manual sekarang | `sudo systemctl start beatify-update` |
| Publik | `https://beatify-api.satriakode.web.id` (Cloudflare Tunnel `homelab` → `127.0.0.1:8100`) |
