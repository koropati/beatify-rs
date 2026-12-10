# Beatify (Rust) — Claude Rules

## Unit Test (WAJIB)

- Setiap fitur baru / perubahan kode backend atau Flutter **wajib** disertai update/tambah test, dan test harus hijau sebelum commit.
  - Backend (butuh PostgreSQL, set `DATABASE_URL` ke server yang boleh `CREATE DATABASE`): `cd backend && cargo llvm-cov --ignore-filename-regex 'src/main.rs'` — coverage baris **100%** (gate CI `--fail-under-lines 100`).
  - Flutter: `cd flutter_app && flutter test --coverage` — 100% untuk layer logika (`domain/`, `data/`, `presentation/providers/`, `core/network/`). UI murni dan pembungkus plugin platform dikecualikan.
- Juga lulus: `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo audit`.

## Kontrak API

`flutter_app` memakai API apa adanya: jaga nama field JSON, status code, dan error `{"detail": "..."}` tetap sama.

## Git / Commit (WAJIB)

- **JANGAN** menambahkan trailer `Co-Authored-By: Claude` atau atribusi Claude/AI apa pun di commit.
- Commit atas nama user (git config yang ada). Claude boleh commit dan push ke `main` tanpa minta izin tiap kali.
- `.claude/` jangan ikut di-commit.

## Rilis

- Format `vX.Y.Z`; ikuti aturan penomoran global (X dikunci, fitur → Y, perbaikan → Z).
- Rilis (bukan pre-release) otomatis ter-deploy (API + Flutter web) ke home server lewat `beatify-update.timer` (lihat README).
