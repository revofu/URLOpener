import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:url_opener/items_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('urlopener_items_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String write(String name, List<int> bytes) {
    final f = File('${dir.path}/$name')..writeAsBytesSync(bytes);
    return f.path;
  }

  test('Uses the first existing external file', () async {
    final user = write('user.csv', utf8.encode('title,port\nUSER,1\n'));
    final app = write('app.csv', utf8.encode('title,port\nAPP,2\n'));
    final r = await loadItems(
      candidates: [
        (ItemsSourceKind.env, '${dir.path}/missing.csv'),
        (ItemsSourceKind.user, user),
        (ItemsSourceKind.appDir, app),
      ],
    );
    expect(r.kind, ItemsSourceKind.user);
    expect(r.path, user);
    expect(r.items.single.title, 'USER');
  });

  test('Falls back to the bundled list when no external file exists', () async {
    final r = await loadItems(
      candidates: [(ItemsSourceKind.user, '${dir.path}/none.csv')],
    );
    expect(r.kind, ItemsSourceKind.bundled);
    expect(r.path, isNull);
    expect(r.items, isNotEmpty);
  });

  test('Accepts UTF-8 files with BOM', () async {
    final p = write('bom.csv', [
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode('title,port\né,1\n'),
    ]);
    final r = await loadItems(candidates: [(ItemsSourceKind.user, p)]);
    expect(r.items.single.title, 'é');
  });

  test('Invalid external file fails with its path', () async {
    final bad = write('bad.csv', utf8.encode('name,port\nA,1\n')); // no title column
    final cp949 = write('cp949.csv', [...utf8.encode('title\n'), 0xB0, 0xA1]);
    for (final p in [bad, cp949]) {
      await expectLater(
        loadItems(candidates: [(ItemsSourceKind.user, p)]),
        throwsA(isA<ItemsLoadException>().having((e) => e.path, 'path', p)),
      );
    }
  });
}
