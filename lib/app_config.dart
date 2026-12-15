import 'dart:io';

import 'shared/service_info.dart';

/// Everything the server reads from the environment and `config.conf`.
///
/// Precedence, highest first:
///
/// 1. environment variables,
/// 2. the INI file named by `CONFIG_FILE` (default `./config.conf`),
/// 3. the defaults in `shared/service_info.dart` and the constants below.
///
/// Defaults are chosen so a plain `docker run -p 8383:8383` works: the bundled
/// index snapshot is used, TTML files are fetched from AMLL TTML DB's raw
/// endpoint on demand and cached. The API key defaults to
/// `service_info.defaultApiKey`; without it every request is rejected.
class AppConfig {
  const AppConfig({
    required this.port,
    required this.apiKey,
    required this.bundledIndexPath,
    required this.indexUrl,
    required this.cacheDir,
    required this.rawBase,
    required this.mirrorPrefix,
    required this.githubToken,
    required this.rateLimitPerMinute,
    required this.ttmlCacheTtl,
    required this.indexRefreshInterval,
    required this.amllDbZipUrl,
    required this.adminSettingsPath,
    this.ttmlFallbackBases = const [],
    required this.requestLogPath,
    this.requestLogEnabled = true,
    this.requestLogRetentionDays = 30,
  });

  static const defaultRawBase = defaultBaseUrl;

  factory AppConfig.fromEnv([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final file = _readConfigFile(env['CONFIG_FILE']?.trim());

    String read(String envKey, String section, String configKey, String fallback) {
      final fromEnv = env[envKey]?.trim();
      if (fromEnv != null && fromEnv.isNotEmpty) {
        return fromEnv;
      }
      final fromFile = file[section]?[configKey]?.trim();
      if (fromFile != null && fromFile.isNotEmpty) {
        return fromFile;
      }
      return fallback;
    }

    int readInt(
      String envKey,
      String section,
      String configKey,
      int fallback,
    ) {
      return int.tryParse(read(envKey, section, configKey, '$fallback')) ??
          fallback;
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

    // Runtime state (index, TTML cache, logs, console settings) lives in one
    // directory. `DATA_DIR` is the name the other services use; `CACHE_DIR`
    // stays as the older alias.
    final cacheDir = read(
      'DATA_DIR',
      'server',
      'data_dir',
      read('CACHE_DIR', 'server', 'cache_dir', './data'),
    );
    final rawBase = read(
      'AMLL_RAW_BASE',
      'upstream',
      'base_url',
      defaultBaseUrl,
    );
    return AppConfig(
      port: readInt('PORT', 'server', 'port', defaultPort),
      apiKey: read('API_KEY', 'api', 'api_key', defaultApiKey),
      bundledIndexPath: read(
        'BUNDLED_INDEX',
        'index',
        'bundled_path',
        'data/amll-index.json.gz',
      ),
      indexUrl: read(
        'INDEX_URL',
        'index',
        'url',
        'https://github.com/me1dlinger/lain-ttml-api/releases/latest/download/amll-index.json.gz',
      ),
      cacheDir: cacheDir,
      rawBase: rawBase,
      // Prefix for a mirror (e.g. `https://ghproxy.net/`) that is prepended to
      // the complete upstream URL, for deployments where GitHub raw is slow or
      // blocked. Empty means "fetch GitHub raw directly".
      mirrorPrefix: read('AMLL_MIRROR_PREFIX', 'upstream', 'mirror_prefix', ''),
      githubToken: read('GITHUB_TOKEN', 'upstream', 'github_token', ''),
      rateLimitPerMinute: readInt(
        'RATE_LIMIT_PER_MINUTE',
        'api',
        'rate_limit',
        120,
      ),
      ttmlCacheTtl: Duration(
        hours: readInt('TTML_CACHE_TTL_HOURS', 'server', 'ttml_cache_ttl_hours', 168),
      ),
      indexRefreshInterval: Duration(
        hours: readInt('INDEX_REFRESH_HOURS', 'index', 'refresh_hours', 6),
      ),
      amllDbZipUrl: read(
        'AMLL_DB_ZIP_URL',
        'index',
        'amll_db_zip_url',
        'https://codeload.github.com/amll-dev/amll-ttml-db/zip/refs/heads/main',
      ),
      adminSettingsPath: read(
        'ADMIN_SETTINGS',
        'server',
        'admin_settings',
        '$cacheDir/admin-settings.json',
      ),
      ttmlFallbackBases: readList(
        'AMLL_FALLBACK_BASES',
        rawBase == defaultRawBase
            ? const ['https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main']
            : const [],
      ),
      requestLogPath: read(
        'REQUEST_LOG_PATH',
        'log',
        'path',
        '$cacheDir/requests.sqlite3',
      ),
      requestLogEnabled: !{
        '0',
        'false',
        'no',
        'off',
      }.contains(read('REQUEST_LOG_ENABLED', 'log', 'enabled', 'true').toLowerCase()),
      requestLogRetentionDays: readInt(
        'REQUEST_LOG_RETENTION_DAYS',
        'log',
        'retention_days',
        30,
      ),
    );
  }

  final int port;

  /// The single key that opens the API and the console. Set `API_KEY` or
  /// `[api] api_key` to replace [defaultApiKey].
  final String apiKey;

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

  final int rateLimitPerMinute;
  final Duration ttmlCacheTtl;
  final Duration indexRefreshInterval;

  /// Where a full index rebuild downloads AMLL TTML DB from (~300MB zip).
  final String amllDbZipUrl;

  /// Where the admin page's settings (auto refresh schedule) are persisted.
  final String adminSettingsPath;

  /// Extra raw bases tried in parallel when the primary upstream is slow or
  /// unavailable. Empty disables the fallback.
  final List<String> ttmlFallbackBases;

  /// SQLite database for API request logs.
  final String requestLogPath;

  /// Whether request logging is enabled.
  final bool requestLogEnabled;

  /// How long request log rows are kept. Zero or negative keeps all rows.
  final int requestLogRetentionDays;

  bool get authEnabled => apiKey.isNotEmpty;

  bool get apiKeyIsDefault => apiKey == defaultApiKey;
}

/// Parsed `config.conf`, or an empty map when the file is absent.
///
/// The format is deliberately small and line-based, mirroring the INI grammar
/// the kit documents: `[section]` headers, `key = value` pairs, `#`/`;`
/// comments, optional matching quotes around values. Unknown keys are ignored.
Map<String, Map<String, String>> _readConfigFile(String? configuredPath) {
  final path = configuredPath == null || configuredPath.isEmpty
      ? 'config.conf'
      : configuredPath;
  final file = File(path);
  if (!file.existsSync()) {
    return const {};
  }
  final result = <String, Map<String, String>>{};
  var section = 'default';
  for (final rawLine in file.readAsLinesSync()) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) {
      continue;
    }
    if (line.startsWith('[') && line.endsWith(']')) {
      section = line.substring(1, line.length - 1).trim().toLowerCase();
      continue;
    }
    final equals = line.indexOf('=');
    if (equals <= 0) {
      continue;
    }
    final key = line.substring(0, equals).trim().toLowerCase();
    var value = line.substring(equals + 1).trim();
    if (value.length >= 2) {
      final first = value[0];
      final last = value[value.length - 1];
      if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
        value = value.substring(1, value.length - 1);
      }
    }
    result.putIfAbsent(section, () => {})[key] = value;
  }
  return result;
}
