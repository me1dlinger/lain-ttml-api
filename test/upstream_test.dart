import 'dart:async';
import 'dart:io';

import 'package:lain_ttml_api/service/upstream.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('upstream-test');
  });

  test('downloadToFile resumes a partial file with a Range request', () async {
    final total = List<int>.generate(1000, (index) => index % 251);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    String? range;
    server.listen((request) async {
      range = request.headers.value(HttpHeaders.rangeHeader);
      final response = request.response;
      if (range == 'bytes=400-') {
        response.statusCode = 206;
        response.headers.contentLength = 600;
        response.add(total.sublist(400));
      } else {
        response.statusCode = 200;
        response.headers.contentLength = 1000;
        response.add(total);
      }
      await response.close();
    });

    final target = File('${dir.path}/archive.zip');
    target.writeAsBytesSync(total.sublist(0, 400));
    final progress = <int>[];
    final received = await downloadToFile(
      Uri.parse('http://127.0.0.1:${server.port}/archive.zip'),
      target,
      onProgress: (bytes, totalBytes) {
        progress.add(bytes);
        expect(totalBytes, 1000);
      },
    );

    expect(range, 'bytes=400-');
    expect(received, 1000);
    expect(target.readAsBytesSync(), total);
    expect(progress.first, 400);
    expect(progress.last, 1000);
  });

  test('downloadToFile fails when the stream goes idle', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentLength = 1000;
      request.response.add([1, 2, 3]);
      await request.response.flush();
      // Keep the connection open without sending more bytes.
    });

    final target = File('${dir.path}/stalled.zip');
    await expectLater(
      downloadToFile(
        Uri.parse('http://127.0.0.1:${server.port}/stalled.zip'),
        target,
        idleTimeout: const Duration(seconds: 1),
      ),
      throwsA(
        isA<DownloadTimeoutException>().having(
          (error) => error.message,
          'message',
          '下载在 1 秒内没有新数据',
        ),
      ),
    );
  });

  test('cancelling the token aborts the download', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentLength = 1000;
      request.response.add([1, 2, 3]);
      await request.response.flush();
    });

    final token = DownloadCancelToken();
    final target = File('${dir.path}/cancelled.zip');
    final pending = downloadToFile(
      Uri.parse('http://127.0.0.1:${server.port}/cancelled.zip'),
      target,
      cancelToken: token,
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
    token.cancel();
    await expectLater(pending, throwsA(isA<DownloadCancelledException>()));
  });
}
