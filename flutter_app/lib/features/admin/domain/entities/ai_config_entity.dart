/// Pengaturan analisis AI (admin): provider, provider aktif, status analisis
/// terakhir, dan mix yang dihasilkan.
class AiConfig {
  final String? active;

  /// idle, running, done, error.
  final String status;
  final String? message;
  final List<AiProvider> providers;
  final List<AiMix> mixes;

  /// Interval analisis personal otomatis per user (jam); 0 = mati.
  final int autoHours;

  const AiConfig({
    this.active,
    required this.status,
    this.message,
    required this.providers,
    required this.mixes,
    this.autoHours = 0,
  });

  bool get running => status == 'running';

  factory AiConfig.fromJson(Map<String, dynamic> j) => AiConfig(
    active: j['active'],
    status: j['status'] ?? 'idle',
    message: j['message'],
    providers: [
      for (final p in (j['providers'] as List? ?? const []))
        AiProvider.fromJson(p),
    ],
    mixes: [
      for (final m in (j['mixes'] as List? ?? const []))
        AiMix(m['name'], m['song_count'] ?? 0),
    ],
    autoHours: j['auto_hours'] ?? 0,
  );
}

class AiProvider {
  final String id;
  final String name;
  final bool hasKey;

  /// Akhir API key yang tersimpan (mis. "…1234"); key utuh tidak dikirim server.
  final String? keyHint;
  final String model;
  final String defaultModel;

  const AiProvider({
    required this.id,
    required this.name,
    required this.hasKey,
    this.keyHint,
    required this.model,
    required this.defaultModel,
  });

  factory AiProvider.fromJson(Map<String, dynamic> j) => AiProvider(
    id: j['id'],
    name: j['name'],
    hasKey: j['has_key'] == true,
    keyHint: j['key_hint'],
    model: j['model'] ?? '',
    defaultModel: j['default_model'] ?? '',
  );
}

class AiMix {
  final String name;
  final int songCount;

  const AiMix(this.name, this.songCount);
}

/// Status personalisasi AI seorang user (dilihat admin).
class AiUserStatus {
  final int id;
  final String username;

  /// idle, running, done, error.
  final String state;
  final String? message;

  /// Waktu analisis terakhir yang berhasil.
  final DateTime? analyzedAt;
  final int plays;

  const AiUserStatus({
    required this.id,
    required this.username,
    required this.state,
    this.message,
    this.analyzedAt,
    this.plays = 0,
  });

  bool get running => state == 'running';

  factory AiUserStatus.fromJson(Map<String, dynamic> j) => AiUserStatus(
    id: j['id'],
    username: j['username'],
    state: j['state'] ?? 'idle',
    message: j['message'],
    analyzedAt: j['analyzed_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(j['analyzed_at'] * 1000),
    plays: j['plays'] ?? 0,
  );
}
