import '../model/lyric_entry.dart';
import 'index_store.dart';

/// One search result.
class SearchHit {
  const SearchHit(this.entry, this.score, this.reason);

  final LyricEntry entry;
  final double score;

  /// Why this matched (`title-exact`, `source-id`, ...), useful in the UI and
  /// when debugging a wrong result.
  final String reason;

  Map<String, Object?> toJson({bool includeIds = true}) => {
    'ttmlId': entry.sourceId,
    'source': entry.source,
    'sourceLabel': entry.sourceLabel,
    'title': entry.title,
    'artists': entry.artists,
    'album': entry.album,
    'ttmlPath': entry.ttmlPath,
    if (includeIds) 'ids': entry.ids,
    'score': double.parse(score.toStringAsFixed(2)),
    'match': reason,
  };
}

extension on LyricEntry {
  String get sourceLabel => _labels[source] ?? source;
}

const _labels = {
  'ncm': 'NetEase Cloud Music',
  'qq': 'QQ Music',
  'am': 'Apple Music',
  'spotify': 'Spotify',
};

/// A page of search results plus the total that matched.
class SearchResult {
  const SearchResult({required this.items, required this.total});

  final List<SearchHit> items;
  final int total;
}

/// Queries the AMLL index.
///
/// The database is only ~16k entries, so a request filters the whole list.
/// Matching is deliberately simple and explainable: an exact source id wins,
/// then an exact title, then prefix/containment on title and artist, and the
/// free-text query is also matched against `artist - title`.
class SearchService {
  SearchService(this.store);

  final IndexStore store;

  SearchResult search({
    String? query,
    String? title,
    String? artist,
    String? album,
    String? source,
    String? sourceId,
    int limit = 20,
    int offset = 0,
  }) {
    final q = _norm(query);
    final t = _norm(title);
    final ar = _norm(artist);
    final al = _norm(album);
    final sid = sourceId?.trim();
    final hits = <SearchHit>[];

    for (final entry in store.entries) {
      if (source != null && source.isNotEmpty && entry.source != source) {
        continue;
      }
      double best = 0;
      String reason = '';
      if (sid != null && sid.isNotEmpty) {
        final direct = entry.idFor(source ?? entry.source);
        if (direct == sid) {
          best = 1000;
          reason = 'source-id';
        } else if (entry.ids.values.contains(sid)) {
          best = 900;
          reason = 'source-id-other';
        }
      }
      if (best == 0 && t.isNotEmpty) {
        final match = _titleMatch(_norm(entry.title), t);
        if (match == null) {
          // A requested title is a filter: an artist-only hit is not what the
          // caller asked for.
          continue;
        }
        best = match.$1;
        reason = match.$2;
      }
      if (ar.isNotEmpty) {
        final artistHit = _artistMatch(_norm(entry.artistText), ar);
        if (artistHit != null) {
          best += artistHit.$1;
          reason = reason.isEmpty ? artistHit.$2 : '$reason+${artistHit.$2}';
        } else if (best > 0 && best < 900) {
          // A title match with the wrong artist is still a candidate, but a
          // much weaker one.
          best *= 0.4;
        }
      }
      if (al.isNotEmpty && _norm(entry.album).contains(al)) {
        best += 12;
      }
      if (best == 0 && q.isNotEmpty) {
        final haystack = '${_norm(entry.title)} '
            '${_norm(entry.artistText)} '
            '${_norm(entry.album)}';
        if (haystack.contains(q)) {
          best = 50;
          reason = 'query';
        } else {
          final tokens = q.split(' ').where((token) => token.isNotEmpty);
          if (tokens.isNotEmpty) {
            final matched = tokens
                .where((token) => haystack.contains(token))
                .length;
            if (matched == tokens.length) {
              best = 30;
              reason = 'query-tokens';
            }
          }
        }
      }
      if (best > 0) {
        hits.add(SearchHit(entry, best, reason));
      }
    }

    hits.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) {
        return byScore;
      }
      return a.entry.title.compareTo(b.entry.title);
    });
    final total = hits.length;
    if (offset >= hits.length) {
      return SearchResult(items: const [], total: total);
    }
    return SearchResult(
      items: hits.sublist(offset, (offset + limit).clamp(0, hits.length)),
      total: total,
    );
  }

  /// The single best match, or null.
  SearchHit? resolve({
    String? query,
    String? title,
    String? artist,
    String? album,
    String? source,
    String? sourceId,
  }) {
    final result = search(
      query: query,
      title: title,
      artist: artist,
      album: album,
      source: source,
      sourceId: sourceId,
      limit: 1,
    );
    return result.items.isEmpty ? null : result.items.first;
  }

  (double, String)? _titleMatch(String title, String query) {
    if (title.isEmpty) {
      return null;
    }
    if (title == query) {
      return (120, 'title-exact');
    }
    if (title.startsWith(query)) {
      return (100, 'title-prefix');
    }
    if (title.contains(query)) {
      final ratio = query.length / title.length;
      return (60 + 30 * ratio, 'title-contains');
    }
    return null;
  }

  (double, String)? _artistMatch(String artist, String query) {
    if (artist.isEmpty) {
      return null;
    }
    if (artist == query) {
      return (40, 'artist-exact');
    }
    if (artist.contains(query) || query.contains(artist)) {
      return (22, 'artist-contains');
    }
    return null;
  }

  String _norm(String? value) {
    if (value == null) {
      return '';
    }
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[\u3000\s]+'), ' ')
        .trim();
  }
}
