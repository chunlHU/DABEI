import 'dart:convert';
import 'dart:math';

import 'package:dabeidushu/app/format.dart';
import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/app/theme.dart';
import 'package:dabeidushu/features/library/library_catalog.dart';
import 'package:dabeidushu/features/library/library_page.dart';
import 'package:dabeidushu/features/library/library_remote.dart';
import 'package:dabeidushu/features/library/library_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

const _books = [
  LibraryBook(
    id: 'lunyu',
    title: '论语',
    author: '孔子及其弟子',
    cover: 'covers/lunyu.jpg',
    intro: '孔子及其弟子言行的汇编',
    file: 'lunyu.epub',
    tags: ['国学'],
  ),
  LibraryBook(
    id: 'nahan',
    title: '呐喊',
    author: '鲁迅',
    cover: 'covers/nahan.jpg',
    intro: '鲁迅的第一部小说集',
    tags: ['小说'],
  ),
  LibraryBook(
    id: 'alice',
    title: "Alice's Adventures in Wonderland",
    author: 'Lewis Carroll',
    cover: 'covers/nahan.jpg',
    intro: 'Down the rabbit hole',
    tags: ['小说'],
    lang: 'en',
  ),
];

void main() {
  test('筛选：语言、上架状态、分类可以叠加；搜索不分大小写', () {
    expect(
      _books.where(const LibraryFilter(lang: 'en').matches).map((b) => b.id),
      ['alice'],
    );
    expect(
      _books
          .where(const LibraryFilter(status: LibraryStatus.soon).matches)
          .map((b) => b.id),
      ['nahan', 'alice'],
    );
    expect(
      _books
          .where(const LibraryFilter(lang: 'zh', tag: '小说').matches)
          .map((b) => b.id),
      ['nahan'],
    );
    expect(LibraryFilter.none.isNone, isTrue);
    expect(
      _books.where((b) => librarySearchMatches(b, 'carroll')).single.id,
      'alice',
    );
    expect(
      _books.where((b) => librarySearchMatches(b, '国学')).single.id,
      'lunyu',
    );
    expect(_books.where((b) => librarySearchMatches(b, '  ')), hasLength(3));
  });

  test('推荐随机排，第一本避开上次推荐的；只有一本时就是它', () {
    final ids = ['a', 'b', 'c', 'd'];
    final firsts = <String>{};
    for (var seed = 0; seed < 40; seed++) {
      final order = featuredOrder(ids, avoid: 'a', random: Random(seed));
      expect(order.toSet(), ids.toSet());
      expect(order.first, isNot('a'));
      firsts.add(order.first);
    }
    expect(firsts, {'b', 'c', 'd'}, reason: '随机的，不是每次同一本');
    expect(featuredOrder(['a'], avoid: 'a'), ['a']);
    expect(featuredOrder(ids, first: 'c', avoid: 'c').first, 'c');
  });

  group('书库页', () {
    late TestApp app;

    setUp(() => app = TestApp());
    tearDown(() => app.close());

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...app.overrides,
            libraryCatalogProvider.overrideWith((ref) async => _books),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LibraryPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('标题是"公版书库"；搜索只列结果，没有推荐', (tester) async {
      await pump(tester);
      expect(find.text(S.librarySubtitle), findsOneWidget);
      expect(find.text(S.libraryFeatured), findsOneWidget);
      expect(
        await tester.runAsync(
          () async => (await app.db.select(app.db.settings).get())
              .firstWhere((r) => r.key == featuredSettingKey)
              .value,
        ),
        'lunyu',
        reason: '记住这次推荐的，下次避开',
      );
      await tester.tap(find.byTooltip(S.librarySearch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'rabbit');
      await tester.pumpAndSettle();
      expect(find.text(S.libraryFeatured), findsNothing);
      expect(find.text(S.libraryResults(1)), findsOneWidget);
      expect(find.text('Lewis Carroll'), findsOneWidget);
      expect(find.text('鲁迅'), findsNothing);
      await tester.enterText(find.byType(TextField), '找不到的书');
      await tester.pumpAndSettle();
      expect(find.text(S.libraryNoMatch), findsOneWidget);
      await app.unmount(tester);
    });

    testWidgets('筛选英文、切成列表视图，下次打开还是这样', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip(S.shelfFilter));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.libraryLangNames[1]));
      await tester.tap(find.text(S.confirm));
      await tester.pumpAndSettle();
      expect(find.text(S.libraryResults(1)), findsOneWidget);
      expect(find.text('孔子及其弟子'), findsNothing);

      await tester.tap(find.byTooltip(S.notesSwitchView(S.notesViewGrid)));
      await tester.pumpAndSettle();
      // 列表视图：显示简介
      expect(find.text('Down the rabbit hole'), findsOneWidget);

      await app.unmount(tester);
      await pump(tester);
      expect(find.text(S.libraryResults(1)), findsOneWidget);
      expect(find.text('Down the rabbit hole'), findsOneWidget);
      // 清除筛选
      await tester.tap(find.byTooltip(S.shelfFilter));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.libraryFilterReset));
      await tester.pumpAndSettle();
      expect(find.text(S.libraryFeatured), findsOneWidget);
      await app.unmount(tester);
    });

    testWidgets('打开书库时读在线书目：新书接在自带的后面，点开能下载', (tester) async {
      final asked = <String>[];
      final catalog = jsonEncode({
        'books': [
          {
            'id': 'gatsby',
            'title': 'The Great Gatsby',
            'author': 'F. Scott Fitzgerald',
            'lang': 'en',
            'intro': 'In my younger and more vulnerable years',
            'file': 'books/gatsby.epub',
            'size': 815871,
            'sha256': 'a' * 64,
          },
        ],
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...app.overrides,
            libraryFetcherProvider.overrideWithValue((url, max) async {
              asked.add(url);
              return url.endsWith('catalog.json') ? utf8.encode(catalog) : null;
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LibraryPage(),
          ),
        ),
      );
      // 刷新书目要写数据库和文件，给真实的时间走完
      for (
        var i = 0;
        i < 10 && find.text('The Great Gatsby').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(asked, hasLength(1));
      expect(find.text('论语'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('The Great Gatsby').last,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // 没有封面时封面上印着书名，书名一共出现两次
      expect(find.text('The Great Gatsby'), findsNWidgets(2));
      await tester.tap(find.text('The Great Gatsby').last);
      await tester.pumpAndSettle();
      expect(
        find.text(S.libraryDownloadSize(formatBytes(815871))),
        findsOneWidget,
      );
      await app.unmount(tester);
    });
  });
}
