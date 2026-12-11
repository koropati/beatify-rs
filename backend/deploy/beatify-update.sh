#!/usr/bin/env bash
# Deploy pull-based: GitHub Actions melampirkan binary API + build web ke rilis, server ini yang menjemput.
# Tidak ada port/kunci SSH yang dibuka untuk CI. Dijalankan beatify-update.timer (root).
set -euo pipefail
REPO=koropati/beatify-rs
APP=/opt/beatify
API=beatify-x86_64-linux.tar.gz
WEB=beatify-web.tar.gz
HEALTH=http://127.0.0.1:8100/
# Rute ISP ke CDN GitHub bisa sangat lambat (±25 KB/s): lambat tetap jalan, macet (<1 KB/s selama 2 menit) dibatalkan.
get() { curl -fsSL --connect-timeout 20 --speed-limit 1024 --speed-time 120 --retry 3 --retry-delay 10 "$@"; }

# releases/latest tidak memuat pre-release, jadi tag -rc tidak ikut ter-deploy.
# Tag dibaca dari redirect github.com, bukan api.github.com: API tanpa token dibatasi 60/jam per IP
# (dipakai bersama updater lain + semua perangkat di belakang NAT) dan menjawab 403 bila habis.
tag=$(curl -fsS --max-time 30 -o /dev/null -w '%{redirect_url}' https://github.com/$REPO/releases/latest)
tag=${tag##*/}
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Tag rilis tidak valid: $tag"; exit 1; }
[[ $tag == "$(cat $APP/VERSION 2>/dev/null)" ]] && exit 0
[[ $tag == "$(cat $APP/FAILED 2>/dev/null)" ]] && exit 0   # sudah pernah gagal, tunggu rilis berikutnya

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
url=https://github.com/$REPO/releases/download/$tag
# Aset bisa belum ada beberapa menit setelah rilis dibuat (CI masih build) atau unduhan putus:
# exit 75 = coba lagi tick berikutnya, unit tidak ditandai failed (SuccessExitStatus=75).
for f in $API $WEB SHA256SUMS; do
  get -o "$tmp/$f" "$url/$f" || { echo "Aset $tag/$f belum bisa diunduh, coba lagi nanti."; exit 75; }
done
(cd "$tmp" && sha256sum --quiet -c SHA256SUMS)

# Web (statis, disajikan nginx): tukar folder sekaligus.
rm -rf $APP/web.new $APP/web.old && mkdir $APP/web.new
tar -xzf "$tmp/$WEB" -C $APP/web.new
chmod -R u=rwX,go=rX $APP/web.new
[[ -d $APP/web ]] && mv $APP/web $APP/web.old
mv $APP/web.new $APP/web && rm -rf $APP/web.old

# API
tar -xzf "$tmp/$API" -C "$tmp" beatify
[[ -x $APP/beatify ]] && cp -a $APP/beatify $APP/beatify.prev
install -m 0755 "$tmp/beatify" $APP/beatify.new && mv -f $APP/beatify.new $APP/beatify
systemctl restart beatify
for _ in $(seq 20); do
  if curl -fs -o /dev/null "$HEALTH"; then
    echo "$tag" > $APP/VERSION; rm -f $APP/FAILED
    echo "Beatify $tag terpasang."; exit 0
  fi
  sleep 1
done

echo "Beatify $tag gagal start, rollback API ke versi sebelumnya."
journalctl -u beatify -n 30 --no-pager || true
echo "$tag" > $APP/FAILED
if [[ -f $APP/beatify.prev ]]; then mv -f $APP/beatify.prev $APP/beatify; systemctl restart beatify; fi
exit 1
