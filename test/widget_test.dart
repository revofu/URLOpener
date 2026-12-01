import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:url_opener/items_config.dart';
import 'package:url_opener/link_item.dart';
import 'package:url_opener/main.dart';
import 'package:url_opener/url_history.dart';

void main() {
  test('CSV parsing: title,port and empty port handling', () {
    final items = parseLinkItems(
      'title,port\r\n'
      'A,8080\n'
      '"B, comma",\n'
      '\n',
    );
    expect(items.length, 2);
    expect(items[0].port, 8080);
    expect(items[1].title, 'B, comma');
    expect(items[1].port, isNull);
  });

  test('CSV parsing: host column (fixed IP) and legacy format without host column', () {
    final items = parseLinkItems(
      'title,host,port\n'
      'A,,8080\n'
      'ROUTER,192.168.0.1,\n'
      'NAS,10.0.0.5,5000\n',
    );
    expect(items.length, 3);
    expect(items[0].hasFixedHost, isFalse);
    expect(items[1].host, '192.168.0.1');
    expect(items[1].port, isNull);
    expect(items[2].hasFixedHost, isTrue);
    expect(parseLinkItems('title,port\nA,1\n').single.hasFixedHost, isFalse);
  });

  test('Fixed-IP items ignore the input', () {
    const item = LinkItem(title: 'NAS', host: '10.0.0.5', port: 5000);
    expect(item.buildUri('').toString(), 'http://10.0.0.5:5000');
    expect(item.buildUri('other.com').toString(), 'http://10.0.0.5:5000');
    expect(
      const LinkItem(
        title: 'R',
        host: 'http://192.168.0.1/',
      ).buildUri('x').toString(),
      'http://192.168.0.1',
    );
  });

  test('Builds Uri as http:// + input + port', () {
    const item = LinkItem(title: 'A', port: 8080);
    expect(
      item.buildUri('192.168.0.10').toString(),
      'http://192.168.0.10:8080',
    );
    expect(
      item.buildUri(' https://example.com/ ').toString(),
      'http://example.com:8080',
    );
    expect(
      const LinkItem(title: 'B').buildUri('example.com').toString(),
      'http://example.com',
    );
  });

  test('History: dedupe, most recent first, delete', () async {
    SharedPreferences.setMockInitialValues({});
    final h = await UrlHistory.load();
    await h.add('a.com');
    await h.add('b.com');
    await h.add('a.com');
    expect(h.entries, ['a.com', 'b.com']);
    await h.remove('a.com');
    expect(h.entries, ['b.com']);
    await h.clear();
    expect(h.entries, isEmpty);
  });

  testWidgets('Shows list, previews input, restores last history entry', (tester) async {
    SharedPreferences.setMockInitialValues({
      'url_history': ['10.0.0.1', 'old.com'],
    });
    await tester.pumpWidget(
      MyApp(itemsLoader: () => loadItems(candidates: const [])),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(find.text('EXAMPLE1'), findsOneWidget);
    expect(find.text('http://10.0.0.1:3000'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'my.host');
    await tester.pumpAndSettle();
    expect(find.text('http://my.host:3000'), findsOneWidget);

    // Open the sheet via the history button
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('Input History'), findsOneWidget);
    await tester.tap(find.text('old.com').last);
    await tester.pumpAndSettle();
    expect(find.text('http://old.com:3000'), findsOneWidget);
  });
}
