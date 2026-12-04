/// The music sources AMLL TTML DB indexes. Each has its own directory in the
/// database repository and its own id space.
const List<String> amllSources = ['ncm', 'qq', 'am', 'spotify'];

/// The AMLL TTML DB directory that holds the TTML files of [source].
String amllSourceDir(String source) => switch (source) {
  'ncm' => 'ncm-lyrics',
  'qq' => 'qq-lyrics',
  'am' => 'am-lyrics',
  'spotify' => 'spotify-lyrics',
  _ => '$source-lyrics',
};

bool isAmllSource(String source) => amllSources.contains(source);

/// Human readable name of [source], used by the web page and error messages.
String amllSourceLabel(String source) => switch (source) {
  'ncm' => 'NetEase Cloud Music',
  'qq' => 'QQ Music',
  'am' => 'Apple Music',
  'spotify' => 'Spotify',
  _ => source,
};

/// Maps an AMLL `*MusicId` metadata key onto its source name
/// (`ncmMusicId` -> `ncm`), or null for keys that are not ids.
String? amllSourceOfIdKey(String key) {
  final match = RegExp(r'^([a-z]+)MusicId$').firstMatch(key);
  if (match == null) {
    return null;
  }
  final source = match.group(1)!;
  return switch (source) {
    'ncm' => 'ncm',
    'qq' => 'qq',
    // AMLL writes Apple Music ids as `appleMusicId`.
    'apple' || 'am' => 'am',
    'spotify' => 'spotify',
    _ => null,
  };
}
