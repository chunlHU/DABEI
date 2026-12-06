import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/app/theme.dart';
import 'package:dabeidushu/features/library/library_catalog.dart';
import 'package:dabeidushu/features/library/library_page.dart';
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
  });
}
