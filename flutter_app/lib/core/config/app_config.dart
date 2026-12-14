class AppConfig {
  // Override untuk dev: --dart-define=API_BASE_URL=http://127.0.0.1:8000/api
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://beatify-api.satriakode.web.id/api',
  );

  /// Endpoint MCP (untuk AI agent) di origin API yang sama.
  static String get mcpUrl =>
      '${baseUrl.replaceFirst(RegExp(r'/api$'), '')}/mcp';
  static const String _origin = 'https://beatify-api.satriakode.web.id';

  // Defensive fallback: the API returns absolute URLs via PUBLIC_BASE_URL, but
  // rewrite any leftover localhost origin (e.g. dev/misconfigured server) to prod.
  static String fixUrl(String url) =>
      url.replaceFirst(RegExp(r'http://localhost:\d+'), _origin);
}
