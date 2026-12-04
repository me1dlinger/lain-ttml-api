import 'dart:io';

import 'package:args/args.dart';
import 'package:lain_ttml_api/service/index_builder.dart';

/// Builds the searchable index from a checkout of AMLL TTML DB.
///
/// Only the metadata at the top of each TTML is read; the TTML bodies stay on
/// GitHub and are fetched on demand by the server. The result is one gzip file
/// (about a megabyte for ~13k lyrics), which the `sync-index` workflow publishes
/// as a release asset and the repository also bundles for offline startup.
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

  final started = DateTime.now();
  final result = await buildIndexFromDirectory(
    repo: Directory(args['repo'] as String),
    output: File(args['out'] as String),
    sourceCommit: args['commit'] as String?,
  );
  stdout.writeln('entries: ${result.entries}');
  for (final count in result.counts.entries) {
    stdout.writeln('  ${count.key}: ${count.value}');
  }
  final size = await File(args['out'] as String).length();
  stdout.writeln('output: ${args['out']} '
      '(${(size / 1024 / 1024).toStringAsFixed(2)} MiB, '
      'built in ${DateTime.now().difference(started).inSeconds}s)');
}
