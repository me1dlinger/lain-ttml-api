import 'source.dart';

/// One TTML lyric in the AMLL database, as the index stores it.
///
/// The fields are exactly what a client needs to identify a lyric and to show
/// it without downloading the TTML first: the source id it was indexed under,
/// the title / artists / album from the TTML metadata, and every source id the
/// file claims.
class LyricEntry {
  const LyricEntry({
    required this.source,
    required this.sourceId,
    required this.title,
    required this.artists,
    required this.album,
    required this.ids,
    this.author = '',
  });

  /// The AMLL directory the file lives in (`ncm`, `qq`, `am`, `spotify`).
  final String source;

  /// The id inside that directory, i.e. `<id>.ttml`.
  final String sourceId;

  /// `musicName` from the TTML metadata.
  final String title;

  /// `artists` from the TTML metadata, already split.
  final List<String> artists;

  /// `album` from the TTML metadata.
  final String album;

  /// Every `<source>MusicId` the file carries, so a song scraped from one
  /// source can be matched through another.
  final Map<String, String> ids;

  /// The AMLL contributor, for diagnostics.
  final String author;

  String get key => '$source:$sourceId';

  String get artistText => artists.join(' / ');

  /// Repository path of the TTML file inside AMLL TTML DB.
  String get ttmlPath => '${amllSourceDir(source)}/$sourceId.ttml';

  Map<String, Object?> toJson() => {
    's': source,
    'i': sourceId,
    'n': title,
    'a': artists,
    'al': album,
    'x': ids,
    if (author.isNotEmpty) 'u': author,
  };

  factory LyricEntry.fromJson(Map<String, dynamic> json) {
    final ids = <String, String>{};
    final rawIds = json['x'];
    if (rawIds is Map) {
      for (final entry in rawIds.entries) {
        final value = entry.value;
        if (value is String && value.isNotEmpty) {
          ids['${entry.key}'] = value;
        }
      }
    }
    final artists = <String>[];
    final rawArtists = json['a'];
    if (rawArtists is List) {
      for (final value in rawArtists) {
        if (value is String && value.isNotEmpty) {
          artists.add(value);
        }
      }
    }
    return LyricEntry(
      source: '${json['s']}',
      sourceId: '${json['i']}',
      title: '${json['n'] ?? ''}',
      artists: artists,
      album: '${json['al'] ?? ''}',
      ids: ids,
      author: '${json['u'] ?? ''}',
    );
  }

  /// The id this entry would answer to for [source], if the file claims one.
  String? idFor(String source) {
    final id = ids[source];
    if (id != null && id.isNotEmpty) {
      return id;
    }
    return this.source == source ? sourceId : null;
  }
}
