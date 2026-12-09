#!/usr/bin/env bash
# Pasang Beatify API di home server (Debian 13). Sekali saja; aman dijalankan ulang.
#   sudo bash ~/beatify-rs/backend/deploy/beatify-install.sh
# Yang dipasang:
#   - user sistem `beatify`, binary di /opt/beatify, data (SQLite + media) di /var/lib/beatify
#   - /etc/beatify/env (SECRET_KEY acak), service beatify di 127.0.0.1:8100 (sandbox systemd)
#   - beatify-update.timer: tiap 2 menit pasang rilis GitHub terbaru (deploy CI/CD)
#   - admin awal (sandi acak) SEBELUM API dibuka publik
#   - ingress Cloudflare Tunnel beatify-api.satriakode.web.id
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Jalankan dengan sudo."; exit 1; }
SRC="$(cd "$(dirname "$0")" && pwd)"
APP=/opt/beatify
ETC=/etc/beatify
HOST=beatify-api.satriakode.web.id
PORT=8100
CREDS=$ETC/kredensial-awal.txt
say() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

say "1/5 Paket"
DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends curl jq ca-certificates openssl

say "2/5 User, folder, konfigurasi"
id beatify &>/dev/null || useradd --system --home-dir /var/lib/beatify --shell /usr/sbin/nologin beatify
install -d -m 0755 "$APP"
install -d -m 0750 -g beatify "$ETC"
NEW=0
if [[ ! -f $ETC/env ]]; then
  NEW=1
  ( umask 027; cat > "$ETC/env" <<ENV
DATABASE_URL=sqlite:///var/lib/beatify/beatify.db
SECRET_KEY=$(openssl rand -hex 32)
PUBLIC_BASE_URL=https://$HOST
MEDIA_DIR=/var/lib/beatify/media
BIND=127.0.0.1:$PORT
# true = token reset sandi dikirim di respons API (mode demo). false = hanya ke journalctl -u beatify.
RESET_TOKEN_IN_RESPONSE=false
ENV
  )
  chgrp beatify "$ETC/env"
fi

say "3/5 Service + timer update, pasang rilis terbaru"
install -m 0755 "$SRC/beatify-update.sh" /usr/local/sbin/beatify-update
install -m 0644 "$SRC/beatify.service" "$SRC/beatify-update.service" "$SRC/beatify-update.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable -q beatify
rm -f "$APP/FAILED"
/usr/local/sbin/beatify-update
systemctl is-active -q beatify || systemctl restart beatify
systemctl enable -q --now beatify-update.timer

say "4/5 Admin awal"
if [[ $NEW == 1 ]]; then
  PASS="Bt$(openssl rand -hex 8)"
  systemd-run --quiet --wait --pipe --collect -p User=beatify -p EnvironmentFile="$ETC/env" \
    -p StateDirectory=beatify -p WorkingDirectory=/var/lib/beatify \
    -E ADMIN_USERNAME=admin -E ADMIN_EMAIL=admin@satriakode.web.id -E ADMIN_PASSWORD="$PASS" \
    "$APP/beatify" create-admin
  ( umask 077; cat > "$CREDS" <<TXT
Kredensial awal Beatify — $(date -Is). Login di app, ganti sandi, lalu hapus file ini.
API   : https://$HOST
Admin : admin / $PASS
TXT
  )
  unset PASS
fi

say "5/5 Cloudflare Tunnel ingress ($HOST)"
CF=/etc/cloudflared/config.yml
grep -q "hostname: $HOST" "$CF" || \
  sed -i "s|^  - service: http_status:404|  - hostname: $HOST\\n    service: http://localhost:$PORT\\n  - service: http_status:404|" "$CF"
cloudflared tunnel --config "$CF" ingress validate
systemctl restart cloudflared

echo
systemctl --no-pager --lines=0 status beatify | head -3
echo "Versi: $(cat $APP/VERSION)"
[[ -f $CREDS ]] && { echo; cat "$CREDS"; }
echo "Selesai. Cek: curl https://$HOST/"
