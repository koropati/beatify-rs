{{flutter_js}}
{{flutter_build_config}}

// File Flutter web tidak ber-hash, jadi cache Cloudflare/browser bisa menyajikan
// versi lama setelah rilis. BUILD_ID (dari --web-define di CI) membuat URL unik
// per build.
for (const build of _flutter.buildConfig.builds) {
  if (build.mainJsPath) build.mainJsPath += "?v={{BUILD_ID}}";
}
_flutter.loader.load();
