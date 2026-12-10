{{flutter_js}}
{{flutter_build_config}}

// Nama file Flutter web tidak ber-hash, jadi cache Cloudflare/browser bisa
// menyajikan main.dart.js dan assets/ (termasuk font ikon) versi lama setelah
// rilis. CI memberi --web-define=BUILD_ID dan memindahkan main.dart.js + assets/
// ke b/<BUILD_ID>/ sehingga tiap rilis memakai URL baru. Build lokal tanpa
// BUILD_ID tetap memuat dari root.
const buildId = "{{BUILD_ID}}";
const base = buildId.includes("{") ? "" : `b/${buildId}/`;
_flutter.loader.load({ config: { entrypointBaseUrl: base, assetBase: base } });
