import 'dart:convert';
import 'dart:io';

/// Settings for the index updater, editable from the admin page.
class AdminSettings {
  AdminSettings({
    this.autoRefresh = false,
    this.intervalHours = 24,
    this.source = 'release',
    this.lastRunAt,
    this.lastSource,
    this.lastResult,
    this.lastEntries,
  });

  /// Whether the server refreshes the index on its own schedule.
  bool autoRefresh;

  /// How often, in hours.
  int intervalHours;

  /// `release` (download the prebuilt index asset, cheap) or `amll-db`
  /// (download AMLL TTML DB and rebuild locally, ~300MB).
  String source;

  DateTime? lastRunAt;
  String? lastSource;
  String? lastResult;
  int? lastEntries;

  Map<String, Object?> toJson() => {
    'autoRefresh': autoRefresh,
    'intervalHours': intervalHours,
    'source': source,
    if (lastRunAt != null) 'lastRunAt': lastRunAt!.toIso8601String(),
    if (lastSource != null) 'lastSource': lastSource,
    if (lastResult != null) 'lastResult': lastResult,
    if (lastEntries != null) 'lastEntries': lastEntries,
  };

  factory AdminSettings.fromJson(Map<String, dynamic> json) {
    final rawInterval = json['intervalHours'];
    final interval = rawInterval is int ? rawInterval : 24;
    final source = '${json['source'] ?? 'release'}';
    return AdminSettings(
      autoRefresh: json['autoRefresh'] == true,
      intervalHours: interval.clamp(1, 24 * 30),
      source: source == 'amll-db' ? 'amll-db' : 'release',
      lastRunAt: DateTime.tryParse('${json['lastRunAt'] ?? ''}'),
      lastSource: json['lastSource']?.toString(),
      lastResult: json['lastResult']?.toString(),
      lastEntries: (json['lastEntries'] as num?)?.toInt(),
    );
  }
}

/// Persists [AdminSettings] next to the TTML cache.
class AdminSettingsStore {
  AdminSettingsStore({required this.file});

  final File file;

  AdminSettings settings = AdminSettings();

  Future<void> load() async {
    if (!await file.exists()) {
      return;
    }
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is Map) {
        settings = AdminSettings.fromJson(Map<String, dynamic>.from(raw));
      }
    } catch (_) {
      // A corrupt settings file must not stop the server; defaults apply.
    }
  }

  Future<void> save() async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(settings.toJson()), flush: true);
    await temp.rename(file.path);
  }
}
