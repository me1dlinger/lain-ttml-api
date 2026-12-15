import 'dart:convert';
import 'dart:io';

import '../model/source.dart';

/// The result of building an index from a directory of AMLL TTML DB files.
class IndexBuildResult {
  const IndexBuildResult({
    required this.entries,
    required this.counts,
    required this.builtAt,
    this.sourceCommit = '',
  });

  final int entries;
  final Map<String, int> counts;
  final DateTime builtAt;
  final String sourceCommit;
}

/// Extracts the AMLL index from a checkout (or freshly unzipped copy) of
/// AMLL TTML DB.
///
/// Only the `<amll:meta>` tags in each TTML head are read; the TTML bodies are
/// not parsed and never stored. Used by `tool/build_index.dart` in CI and by the
/// server's "full rebuild" action in the admin page.
Future<IndexBuildResult> buildIndexFromDirectory({
  required Directory repo,
  required File output,
  String? sourceCommit,
  void Function(int files, int entries)? onProgress,
}) async {
  if (!await repo.exists()) {
    throw ArgumentError('repo not found: ${repo.path}');
  }

  final dirs = <String, String>{
    'ncm-lyrics': 'ncm',
    'qq-lyrics': 'qq',
    'am-lyrics': 'am',
    'spotify-lyrics': 'spotify',
  };
  final entries = <Map<String, Object?>>[];
  final counts = <String, int>{};
  var files = 0;
  var nextReport = 500;

  for (final mapping in dirs.entries) {
    final dir = Directory('${repo.path}/${mapping.key}');
    if (!await dir.exists()) {
      continue;
    }
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.ttml')) {
        continue;
      }
      final sourceId = entity.uri.pathSegments.last.replaceAll('.ttml', '');
      final text = await entity.readAsString();
      final meta = parseAmllMeta(text);
      final ids = <String, String>{};
      for (final item in meta.entries) {
        final source = amllSourceOfIdKey(item.key);
        if (source == null) {
          continue;
        }
        final value = item.value.firstWhere(
          (candidate) => candidate.isNotEmpty,
          orElse: () => '',
        );
        if (value.isNotEmpty) {
          ids.putIfAbsent(source, () => value);
        }
      }
      ids.putIfAbsent(mapping.value, () => sourceId);
      entries.add({
        's': mapping.value,
        'i': sourceId,
        'n': _first(meta['musicName']),
        'a': splitAmllArtists(_first(meta['artists'])),
        'al': _first(meta['album']),
        'x': ids,
        if (_first(meta['ttmlAuthorGithubLogin']).isNotEmpty)
          'u': _first(meta['ttmlAuthorGithubLogin']),
      });
      counts[mapping.value] = (counts[mapping.value] ?? 0) + 1;
      files++;
      if (files >= nextReport) {
        nextReport = files + 500;
        onProgress?.call(files, entries.length);
      }
    }
  }
  onProgress?.call(files, entries.length);

  entries.sort((a, b) {
    final bySource = '${a['s']}'.compareTo('${b['s']}');
    if (bySource != 0) {
      return bySource;
    }
    return '${a['i']}'.compareTo('${b['i']}');
  });

  final builtAt = DateTime.now().toUtc();
  final index = {
    'format': 1,
    'builtAt': builtAt.toIso8601String(),
    'sourceCommit': sourceCommit ?? '',
    'entries': entries,
  };
  await output.parent.create(recursive: true);
  await output.writeAsBytes(gzipEncode(index), flush: true);

  return IndexBuildResult(
    entries: entries.length,
    counts: counts,
    builtAt: builtAt,
    sourceCommit: sourceCommit ?? '',
  );
}

/// Reads the `key="..." value="..."` pairs of every `<amll:meta>` tag.
Map<String, List<String>> parseAmllMeta(String text) {
  final result = <String, List<String>>{};
  final metaTag = RegExp(r'<amll:meta\b[^>]*?/?>');
  final keyPattern = RegExp(r'''key\s*=\s*"([^"]*)"''');
  final valuePattern = RegExp(r'''value\s*=\s*"([^"]*)"''');
  for (final match in metaTag.allMatches(text)) {
    final tag = match.group(0)!;
    final key = keyPattern.firstMatch(tag)?.group(1);
    final value = valuePattern.firstMatch(tag)?.group(1);
    if (key == null || value == null) {
      continue;
    }
    result.putIfAbsent(key, () => <String>[]).add(unescapeAmllValue(value));
  }
  return result;
}

/// AMLL joins several artists with `&` or `/`; each side is one name.
List<String> splitAmllArtists(String value) {
  if (value.trim().isEmpty) {
    return const [];
  }
  return value
      .split(RegExp(r'\s*[&/]\s*'))
      .map((artist) => artist.trim())
      .where((artist) => artist.isNotEmpty)
      .toList();
}

String unescapeAmllValue(String value) => value
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'");

String _first(List<String>? values) {
  if (values == null) {
    return '';
  }
  for (final value in values) {
    if (value.trim().isNotEmpty) {
      return value.trim();
    }
  }
  return '';
}

/// Gzips an index map. Kept here so the builder and the server compress the
/// same way.
List<int> gzipEncode(Map<String, Object?> index) =>
    gzip.encode(utf8.encode(const JsonEncoder().convert(index)));
