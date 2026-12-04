import 'dart:convert';
import 'dart:io';

import 'package:lain_ttml_api/service/index_builder.dart';
import 'package:test/test.dart';

void main() {
  late Directory repo;

  setUp(() {
    repo = Directory.systemTemp.createTempSync('index-builder');
    final ncm = Directory('${repo.path}/ncm-lyrics')..createSync();
    File('${ncm.path}/42.ttml').writeAsStringSync(
      '<tt><head><metadata>'
      '<amll:meta key="musicName" value="歌 &amp; 名"/>'
      '<amll:meta key="artists" value="A &amp; B / C"/>'
      '<amll:meta key="album" value="专辑"/>'
      '<amll:meta key="ncmMusicId" value="42"/>'
      '<amll:meta key="appleMusicId" value="am42"/>'
      '<amll:meta key="ttmlAuthorGithubLogin" value="tester"/>'
      '</metadata></head></tt>',
    );
    final qq = Directory('${repo.path}/qq-lyrics')..createSync();
    File('${qq.path}/qqABC.ttml').writeAsStringSync(
      '<tt><head><metadata>'
      '<amll:meta key="musicName" value="Second"/>'
      '<amll:meta key="artists" value="Solo"/>'
      '</metadata></head></tt>',
    );
  });

  test('reads vacant-safe metadata and ids', () async {
    final out = File('${repo.path}/index.gz');
    final result = await buildIndexFromDirectory(
      repo: repo,
      output: out,
      sourceCommit: 'abc123',
    );

    expect(result.entries, 2);
    expect(result.counts['ncm'], 1);
    expect(result.counts['qq'], 1);

    final index =
        jsonDecode(utf8.decode(gzip.decode(out.readAsBytesSync())))
            as Map<String, dynamic>;
    expect(index['sourceCommit'], 'abc123');
    final entries = index['entries'] as List;
    final ncm = entries.cast<Map<String, dynamic>>().firstWhere((e) => e['s'] == 'ncm');
    expect(ncm['i'], '42');
    expect(ncm['n'], '歌 & 名');
    expect(ncm['a'], ['A', 'B', 'C']);
    expect(ncm['al'], '专辑');
    expect(ncm['x'], {'ncm': '42', 'am': 'am42'});
    expect(ncm['u'], 'tester');

    final qq = entries.cast<Map<String, dynamic>>().firstWhere((e) => e['s'] == 'qq');
    expect(qq['i'], 'qqABC');
    // The file name is the source id when no id metadata exists.
    expect(qq['x'], {'qq': 'qqABC'});
  });

  test('an empty directory produces an empty index instead of failing', () async {
    final emptyRepo = Directory.systemTemp.createTempSync('index-builder-empty');
    final out = File('${emptyRepo.path}/index.gz');
    final result = await buildIndexFromDirectory(
      repo: emptyRepo,
      output: out,
    );
    expect(result.entries, 0);
    expect(out.existsSync(), isTrue);
  });
}
