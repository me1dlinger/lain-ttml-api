import 'dart:io';

import 'package:lain_ttml_api/app.dart';
import 'package:lain_ttml_api/app_config.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

Future<void> main(List<String> arguments) async {
  final config = AppConfig.fromEnv();
  final api = LainTtmlApi(config: config);
  await api.start();

  final server = await shelf_io.serve(
    api.handler,
    InternetAddress.anyIPv4,
    config.port,
  );
  stdout.writeln(
    'lain-ttml-api listening on http://${server.address.address}:${server.port}',
  );
  stdout.writeln(
    'index: ${api.store.length} entries (state: ${api.store.state})',
  );
  if (api.auth.enabled) {
    stdout.writeln('api key auth: enabled');
  }
  if (config.apiKeyIsDefault) {
    stdout.writeln(
      'api key: default admin@ttml (set API_KEY to change; /admin is key-gated)',
    );
  }

  Future<void> shutdown() async {
    await server.close(force: true);
    api.dispose();
    exit(0);
  }

  ProcessSignal.sigint.watch().listen((_) => shutdown());
  ProcessSignal.sigterm.watch().listen((_) => shutdown());
}
