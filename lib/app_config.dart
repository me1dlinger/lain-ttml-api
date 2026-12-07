import 'dart:io';

/// Everything the server reads from the environment.
///
/// Defaults are chosen so a plain `docker run -p 8383:8383` works: the bundled
/// index snapshot is used, TTML files are fetched from AMLL TTML DB's raw
/// endpoint on demand and cached, and the API is open.
class AppConfig {
  const AppConfig({
    required this.port,
    required this.bundledIndexPath,
    required this.indexUrl,
    required this.cacheDir,
    required this.rawBase,
    required this.mirrorPrefix,
    required this.githubToken,
    required this.username,
    required this.password,
    required this.publicBaseUrl,
    required this.rateLimitPerMinute,
    required this.ttmlCacheTtl,
    required this.indexRefreshInterval,
    required this.amllDbZipUrl,
    required this.adminSettingsPath,
    this.adminKey = defaultAdminKey,
    this.ttmlFallbackBases = const [],
    required this.requestLogPath,
    this.requestLogEnabled = true,
    this.requestLogRetentionDays = 30,
  });

  /// The key that opens `/admin` and the `/api/admin/*` endpoints.
  ///
  /// It is intentionally a fixed default so a fresh deployment has a working
  /// admin console (the page is local-first, and the key is only useful to
  /// someone who can reach the service). Set `ADMIN_KEY` to change it.
  static const defaultAdminKey = 'lain-ttml-admin';

  static const defaultRawBase =
      'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main';

  factory AppConfig.fromEnv([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    String read(String key, String fallback) {
      final value = env[key]?.trim();
      return value == null || value.isEmpty ? fallback : value;
    }

    int readInt(String key, int fallback) {
      final raw = env[key]?.trim();
      return int.tryParse(raw ?? '') ?? fallback;
    }

    List<String> readList(String key, List<String> fallback) {
      final raw = env[key]?.trim();
      if (raw == null || raw.isEmpty) {
        return fallback;
      }
      if (raw.toLowerCase() == 'none' || raw.toLowerCase() == 'off') {
        return const [];
      }
      return [
        for (final item in raw.split(','))
          if (item.trim().isNotEmpty) item.trim(),
      ];
    }

    final cacheDir = read('CACHE_DIR', 'cache');
    final rawBase = read('AMLL_RAW_BASE', defaultRawBase);
    return AppConfig(
      port: readInt('PORT', 8383),
      bundledIndexPath: read('BUNDLED_INDEX', 'data/amll-index.json.gz'),
      indexUrl: read(
        'INDEX_URL',
        'https://github.com/me1dlinger/lain-ttml-api/releases/latest/download/amll-index.json.gz',
      ),
      cacheDir: cacheDir,
      rawBase: rawBase,
      // Prefix for a mirror (e.g. `https://ghproxy.net/`) that is prepended to
      // the complete upstream URL, for deployments where GitHub raw is slow or
      // blocked. Empty means "fetch GitHub raw directly".
      mirrorPrefix: read('AMLL_MIRROR_PREFIX', ''),
      githubToken: read('GITHUB_TOKEN', ''),
      username: read('API_USERNAME', ''),
      password: read('API_PASSWORD', ''),
      publicBaseUrl: read('PUBLIC_BASE_URL', ''),
      rateLimitPerMinute: readInt('RATE_LIMIT_PER_MINUTE', 120),
      ttmlCacheTtl: Duration(hours: readInt('TTML_CACHE_TTL_HOURS', 168)),
      indexRefreshInterval: Duration(hours: readInt('INDEX_REFRESH_HOURS', 6)),
      amllDbZipUrl: read(
        'AMLL_DB_ZIP_URL',
        'https://codeload.github.com/amll-dev/amll-ttml-db/zip/refs/heads/main',
      ),
      adminSettingsPath: read(
        'ADMIN_SETTINGS',
        '$cacheDir/admin-settings.json',
      ),
      adminKey: read('ADMIN_KEY', defaultAdminKey),
      ttmlFallbackBases: readList(
        'AMLL_FALLBACK_BASES',
        rawBase == defaultRawBase
            ? const ['https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main']
            : const [],
      ),
      requestLogPath: read('REQUEST_LOG_PATH', '$cacheDir/requests.sqlite3'),
      requestLogEnabled: !{
        '0',
        'false',
        'no',
        'off',
      }.contains(read('REQUEST_LOG_ENABLED', 'true').toLowerCase()),
      requestLogRetentionDays: readInt('REQUEST_LOG_RETENTION_DAYS', 30),
    );
  }

  final int port;

  /// The index snapshot shipped with the server; used immediately at startup,
  /// even when [indexUrl] is unreachable.
  final String bundledIndexPath;

  /// Where to refresh the index from. The release asset published by this
  /// repository's `sync-index` workflow by default.
  final String indexUrl;

  final String cacheDir;

  /// AMLL TTML DB raw base, without a trailing slash.
  final String rawBase;

  /// Optional mirror prefix prepended to the complete raw URL.
  final String mirrorPrefix;

  /// Optional GitHub token for the raw request (public data, so usually empty).
  final String githubToken;

  final String username;
  final String password;

  /// The public address clients use. When set, the token is computed against
  /// it; when empty the token is accepted for the origin the request arrived
  /// on (see `TokenAuth`).
  final String publicBaseUrl;

  final int rateLimitPerMinute;
  final Duration ttmlCacheTtl;
  final Duration indexRefreshInterval;

  /// Where a full index rebuild downloads AMLL TTML DB from (~300MB zip).
  final String amllDbZipUrl;

  /// Where the admin page's settings (auto refresh schedule) are persisted.
  final String adminSettingsPath;

  /// Key required by `/admin` and `/api/admin/*`. Defaults to
  /// [defaultAdminKey]; set `ADMIN_KEY` to change it.
  final String adminKey;

  /// Extra raw bases tried in parallel when the primary upstream is slow or
  /// unavailable. Empty disables the fallback.
  final List<String> ttmlFallbackBases;

  /// SQLite database for API request logs.
  final String requestLogPath;

  /// Whether request logging is enabled.
  final bool requestLogEnabled;

  /// How long request log rows are kept. Zero or negative keeps all rows.
  final int requestLogRetentionDays;

  bool get authEnabled => username.isNotEmpty || password.isNotEmpty;

  bool get adminKeyIsDefault => adminKey == defaultAdminKey;
}
