#!/usr/bin/env bash
# Setel secret GitHub Actions repo ini dari .env.github (format KEY=VALUE per baris).
# Pemakaian: scripts/set-github-secrets.sh [file-env]
set -euo pipefail
cd "$(dirname "$0")/.."
FILE=${1:-.env.github}
[[ -f $FILE ]] || { echo "File $FILE tidak ada; salin dari .env.github.example lalu isi." >&2; exit 1; }
if grep -Eq '^[A-Z_]+=\s*$' "$FILE"; then
  echo "Masih ada nilai kosong di $FILE:" >&2
  grep -E '^[A-Z_]+=\s*$' "$FILE" >&2
  exit 1
fi
gh auth switch -u koropati >/dev/null
gh secret set -R koropati/beatify-rs -f "$FILE"
gh secret list -R koropati/beatify-rs
