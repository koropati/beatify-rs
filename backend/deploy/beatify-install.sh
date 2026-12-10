#!/usr/bin/env bash
# Pasang / perbarui Beatify (API + web) di home server (Debian 13). Aman dijalankan ulang.
#   sudo bash ~/beatify-rs/backend/deploy/beatify-install.sh                 (pasang / update)
#   sudo bash ~/beatify-rs/backend/deploy/beatify-install.sh --reset-admin   (+ sandi admin baru)
# Yang dipasang:
#   - PostgreSQL: role + database `beatify` (login peer lewat unix socket, tanpa password)
#   - user sistem `beatify`, binary + web di /opt/beatify, media di /var/lib/beatify
#   - /etc/beatify/env (SECRET_KEY acak), service beatify di 127.0.0.1:8100 (sandbox systemd)
#   - nginx: web Flutter di 127.0.0.1:8101
#   - beatify-update.timer: tiap 2 menit pasang rilis GitHub terbaru (deploy CI/CD)
#   - admin awal (sandi acak) SEBELUM API dibuka publik
#   - ingress Cloudflare Tunnel: beatify-api.satriakode.web.id dan beatify.satriakode.web.id
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Jalankan dengan sudo."; exit 1; }
SRC="$(cd "$(dirname "$0")" && pwd)"
APP=/opt/beatify
ETC=/etc/beatify
API_HOST=beatify-api.satriakode.web.id
WEB_HOST=beatify.satriakode.web.id
PORT=8100
WEB_PORT=8101
DB_URL='postgres://beatify@localhost/beatify?host=/var/run/postgresql'
CREDS=$ETC/kredensial-awal.txt
say() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

say "1/7 Paket"
DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends \
  curl jq ca-certificates openssl postgresql nginx

say "2/7 User sistem + PostgreSQL"
id beatify &>/dev/null || useradd --system --home-dir /var/lib/beatify --shell /usr/sbin/nologin beatify
runuser -u postgres -- psql -q -v ON_ERROR_STOP=1 <<'SQL'
SELECT 'CREATE ROLE beatify LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'beatify') \gexec
SELECT 'CREATE DATABASE beatify OWNER beatify' WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'beatify') \gexec
SQL

say "3/7 Konfigurasi"
install -d -m 0755 "$APP"
install -d -m 0750 -g beatify "$ETC"
if [[ ! -f $ETC/env ]]; then
  ( umask 027; cat > "$ETC/env" <<ENV
DATABASE_URL=$DB_URL
SECRET_KEY=$(openssl rand -hex 32)
PUBLIC_BASE_URL=https://$API_HOST
MEDIA_DIR=/var/lib/beatify/media
BIND=127.0.0.1:$PORT
# true = token reset sandi dikirim di respons API (mode demo). false = hanya ke journalctl -u beatify.
RESET_TOKEN_IN_RESPONSE=false
ENV
  )
  chgrp beatify "$ETC/env"
elif grep -q '^DATABASE_URL=sqlite' "$ETC/env"; then
  # Pindah dari v0.1.0 (SQLite): file lama dibiarkan di /var/lib/beatify/beatify.db sebagai cadangan.
  sed -i "s|^DATABASE_URL=sqlite.*|DATABASE_URL=$DB_URL|" "$ETC/env"
  echo "DATABASE_URL dipindah ke PostgreSQL."
fi

say "4/7 Service + timer update, pasang rilis terbaru"
install -m 0755 "$SRC/beatify-update.sh" /usr/local/sbin/beatify-update
install -m 0644 "$SRC/beatify.service" "$SRC/beatify-update.service" "$SRC/beatify-update.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable -q beatify
rm -f "$APP/FAILED"
/usr/local/sbin/beatify-update
systemctl restart beatify   # selalu, agar env/unit baru terpakai walau versi tidak berubah
for _ in $(seq 20); do curl -fs -o /dev/null "http://127.0.0.1:$PORT/" && break; sleep 1; done
curl -fsS -o /dev/null "http://127.0.0.1:$PORT/" || { journalctl -u beatify -n 40 --no-pager; exit 1; }
systemctl enable -q --now beatify-update.timer

say "5/7 Admin awal (hanya bila belum ada admin; --reset-admin = buat sandi admin baru)"
PASS="Bt$(openssl rand -hex 8)"
CMD=create-admin
[[ " $* " == *" --reset-admin "* ]] && CMD=reset-password
OUT=$(systemd-run --quiet --wait --pipe --collect -p User=beatify -p EnvironmentFile="$ETC/env" \
  -p StateDirectory=beatify -p WorkingDirectory=/var/lib/beatify \
  -E ADMIN_USERNAME=admin -E ADMIN_EMAIL=admin@satriakode.web.id -E ADMIN_PASSWORD="$PASS" \
  "$APP/beatify" "$CMD")
echo "$OUT"
if grep -qxE 'Admin dibuat\.|Sandi diganti\.' <<<"$OUT"; then
  ( umask 077; cat > "$CREDS" <<TXT
Kredensial admin Beatify — $(date -Is). Login, ganti sandi, lalu hapus file ini.
Web   : https://$WEB_HOST
API   : https://$API_HOST
Admin : admin / $PASS
TXT
  )
else
  # Admin sudah ada: file kredensial lama (bila ada) mungkin tidak berlaku lagi.
  echo "Lupa sandi admin? Jalankan ulang dengan --reset-admin."
fi
unset PASS

say "6/7 nginx (web di 127.0.0.1:$WEB_PORT)"
install -m 0644 "$SRC/beatify-web.nginx" /etc/nginx/sites-available/beatify-web
ln -sf /etc/nginx/sites-available/beatify-web /etc/nginx/sites-enabled/beatify-web
nginx -t -q && systemctl reload nginx

say "7/7 Cloudflare Tunnel ingress"
CF=/etc/cloudflared/config.yml
add_ingress() {  # host service
  grep -q "hostname: $1\$" "$CF" || \
    sed -i "s|^  - service: http_status:404|  - hostname: $1\\n    service: $2\\n  - service: http_status:404|" "$CF"
}
add_ingress "$API_HOST" "http://localhost:$PORT"
add_ingress "$WEB_HOST" "http://localhost:$WEB_PORT"
cloudflared tunnel --config "$CF" ingress validate
systemctl restart cloudflared

echo
echo "Versi: $(cat $APP/VERSION)"
[[ -f $CREDS ]] && { echo; cat "$CREDS"; }
echo "Selesai. Cek: https://$WEB_HOST dan https://$API_HOST/"
