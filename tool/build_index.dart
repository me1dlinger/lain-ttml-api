import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:lain_ttml_api/model/source.dart';
import 'package:path/path.dart' as p;

/// Builds the searchable index from a checkout of AMLL TTML DB.
///
/// Only the metadata at the top of each TTML is read; the TTML bodies stay on
/// GitHub and are fetched on demand by the server. The result is one gzip file
/// (about a megabyte for ~16k lyrics), which the `sync-index` workflow publishes
/// as a release asset and the repository can also bundle for offline startup.
///
///   dart run tool/build_index.dart --repo /path/to/amll-ttml-db
Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption(
      'repo',
      abbr: 'r',
      help: 'Path to an amll-ttml-db checkout (the directory holding ncm-lyrics/).',
    )
    ..addOption(
      'out',
      abbr: 'o',
      defaultsTo: 'data/amll-index.json.gz',
      help: 'Output path for the gzip index.',
    )
    ..addOption('commit', help: 'AMLL TTML DB commit sha to record.')
    ..addFlag('help', abbr: 'h', negatable: false);
  final args = parser.parse(arguments);
  if ((args['help'] as bool) || args['repo'] == null) {
    stdout.writeln(parser.usage);
    exit(args['repo'] == null && !(args['help'] as bool) ? 64 : 0);
  }

  final repo = Directory(args['repo'] as String);
  if (!repo.existsSync()) {
    stderr.writeln('repo not found: ${repo.path}');
    exit(66);
  }

  final dirs = <String, String>{
    'ncm-lyrics': 'ncm',
    'qq-lyrics': 'qq',
    'am-lyrics': 'am',
    'spotify-lyrics': 'spotify',
  };
  final entries = <Map<String, Object?>>[];
  final counts = <String, int>{};
  final started = DateTime.now();

  for (final mapping in dirs.entries) {
    final dir = Directory(p.join(repo.path, mapping.key));
    if (!dir.existsSync()) {
      continue;
    }
    for (final file in dir.listSync().whereType<File>()) {
      if (!file.path.endsWith('.ttml')) {
        continue;
      }
      final sourceId = p.basenameWithoutExtension(file.path);
      final text = file.readAsStringSync();
      final meta = _parseMeta(text);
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
      final title = _first(meta['musicName']);
      final album = _first(meta['album']);
      final artists = _splitArtists(_first(meta['artists']));
      entries.add({
        's': mapping.value,
        'i': sourceId,
        'n': title,
        'a': artists,
        'al': album,
        'x': ids,
        if (_first(meta['ttmlAuthorGithubLogin']).isNotEmpty)
          'u': _first(meta['ttmlAuthorGithubLogin']),
      });
      counts[mapping.value] = (counts[mapping.value] ?? 0) + 1;
    }
  }

  entries.sort((a, b) {
    final bySource = '${a['s']}'.compareTo('${b['s']}');
    if (bySource != 0) {
      return bySource;
    }
    return '${a['i']}'.compareTo('${b['i']}');
  });

  final index = {
    'format': 1,
    'builtAt': DateTime.now().toUtc().toIso8601String(),
    'sourceCommit': args['commit'] ?? '',
    'entries': entries,
  };
  final encoded = gzip.encode(utf8.encode(jsonEncode(index)));
  final out = File(args['out'] as String);
  out.parent.createSync(recursive: true);
  out.writeAsBytesSync(encoded, flush: true);

  final elapsed = DateTime.now().difference(started);
  stdout.writeln('entries: ${entries.length}');
  for (final count in counts.entries) {
    stdout.writeln('  ${count.key}: ${count.value}');
  }
  stdout.writeln('output: ${out.path} '
      '(${(encoded.length / 1024 / 1024).toStringAsFixed(2)} MiB, '
      'built in ${elapsed.inSeconds}s)');
}

Map<String, List<String>> _parseMeta(String text) {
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
    result.putIfAbsent(key, () => <String>[]).add(_unescape(value));
  }
  return result;
}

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

/// AMLL joins several artists with `&` or `/`; each side is one name.
List<String> _splitArtists(String value) {
  if (value.trim().isEmpty) {
    return const [];
  }
  return value
      .split(RegExp(r'\s*[&/]\s*'))
      .map((artist) => artist.trim())
      .where((artist) => artist.isNotEmpty)
      .toList();
}

String _unescape(String value) => value
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'");
