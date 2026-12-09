import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/app/tablet.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/features/ai/ai_chat_sheet.dart';
import 'package:dabeidushu/features/ai/ai_config.dart';
import 'package:dabeidushu/features/ai/ai_dock.dart';
import 'package:dabeidushu/features/ai/ai_entries.dart';
import 'package:dabeidushu/features/bookshelf/bookshelf_page.dart';
import 'package:dabeidushu/features/bookshelf/library.dart';
import 'package:dabeidushu/features/bookshelf/shelf_grouping.dart';
import 'package:dabeidushu/features/bookshelf/shelf_view.dart';
import 'package:dabeidushu/features/library/library_page.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/notes_page.dart';
import 'package:dabeidushu/features/reader/page_turn_view.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
import 'package:dabeidushu/features/settings/settings_pages.dart';
import 'package:dabeidushu/features/tablet/tablet_prefs.dart';
import 'package:dabeidushu/features/tablet/tablet_sidebar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_ai.dart';
import '../helpers/fixtures.dart';
import '../helpers/reader_tester.dart';
import '../helpers/test_app.dart';

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() async {
    debugTabletLayout = false;
    await app.close();
  });

  /// 横放的 10 英寸平板
  void tablet(WidgetTester tester) {
    debugTabletLayout = null;
    tester.view
      ..physicalSize = const Size(2560, 1600)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Finder side(String text) => find.descendant(
    of: find.byType(TabletSidebar),
    matching: find.text(text),
  );

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> addBooks() async {
    await app.addBook('a', '三体', percent: 0.5, addedAt: 3);
    await app.addBook('b', '活着', addedAt: 2);
    await app.addBook('c', '围城', percent: 1, addedAt: 1);
    final lib = LibraryRepository(app.db);
    await lib.setTags('a', ['科幻', '小说']);
    await lib.setTags('b', ['小说']);
  }

  testWidgets('平板：左边侧栏，没有底部导航；侧栏换页；我的书架只列书籍，我的文献只列文献', (tester) async {
    tablet(tester);
    await addBooks();
    await app.addBook('d', '量子纠缠综述', format: 'pdf', addedAt: 4);
    await BookRepository(app.db, app.paths).setKind(['d'], 'paper');
    await app.pump(tester);

    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(TabletSidebar), findsOneWidget);
    for (final t in [
      S.sideLibrary,
      S.sideShelf,
      S.sidePapers,
      S.sideNotes,
      S.sideStates,
      S.sideBookTags,
      S.sideNoteTags,
    ]) {
      expect(side(t), findsOneWidget, reason: t);
    }
    // 侧栏和页面并排：书架在侧栏右边
    expect(
      tester.getTopLeft(find.byType(BookshelfPage)).dx,
      greaterThanOrEqualTo(sidebarWidth),
    );

    // 书籍状态：在读
    await tap(tester, side(S.sideReading));
    expect(find.text('三体'), findsWidgets);
    expect(find.text('活着'), findsNothing);
    // 书籍标签：小说（不管是不是主标签）
    await tap(tester, side('小说'));
    expect(find.text('三体'), findsWidgets);
    expect(find.text('活着'), findsWidgets);
    expect(find.text('围城'), findsNothing);
    // 书籍状态"全部"：书籍、文献都列
    await tap(tester, side(S.sideAll));
    expect(find.text('量子纠缠综述'), findsWidgets);
    // 我的书架：从侧栏过来的筛选回到全部，只列书籍
    await tap(tester, side(S.sideShelf));
    expect(find.text('围城'), findsWidgets);
    expect(find.text('量子纠缠综述'), findsNothing);
    // 我的文献：只列文献
    await tap(tester, side(S.sidePapers));
    expect(find.text('量子纠缠综述'), findsWidgets);
    expect(find.text('三体'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text(S.sidePapers),
      ),
      findsOneWidget,
    );

    // 我的文献换分类方式，我的书架不跟着变（各存一份）
    final c = ProviderScope.containerOf(
      tester.element(find.byType(BookshelfPage)),
    );
    final view = c.read(shelfViewProvider);
    await tester.runAsync(
      () => c
          .read(paperFiltersProvider.notifier)
          .set(view, ShelfFilter.defaultFor(ShelfGroupBy.author)),
    );
    await tester.pumpAndSettle();
    expect(c.read(shelfFiltersProvider)[view], ShelfFilters.defaults[view]);
    await tap(tester, side(S.sideShelf));
    expect(find.text('三体'), findsWidgets);
    expect(c.read(paperFiltersProvider)[view]!.by, ShelfGroupBy.author);
    await tester.runAsync(
      () => c
          .read(shelfFiltersProvider.notifier)
          .set(view, ShelfFilter.defaultFor(ShelfGroupBy.size)),
    );
    await tap(tester, side(S.sidePapers));
    expect(c.read(paperFiltersProvider)[view]!.by, ShelfGroupBy.author);
    expect(find.text('量子纠缠综述'), findsWidgets);

    await tap(tester, side(S.sideNotes));
    expect(find.byType(AllNotesPage), findsOneWidget);
    await tap(tester, side(S.sideLibrary));
    expect(find.byType(LibraryPage), findsOneWidget);

    // 最下面"我的"：设置里有平板布局
    await tap(tester, side(S.tabMe));
    expect(find.byType(MePage), findsOneWidget);
    await tap(tester, find.text(S.settingsTitle));
    expect(find.text(S.catTablet), findsOneWidget);

    // 收起：只剩图标，页面变宽；再展开
    await tap(tester, find.byTooltip(S.sideCollapse));
    expect(side(S.sideReading), findsNothing);
    expect(tester.getSize(find.byType(TabletSidebar)).width, sidebarRailWidth);
    await tap(tester, find.byTooltip(S.sideExpand));
    expect(side(S.sideReading), findsOneWidget);

    await app.unmount(tester);
  });

  testWidgets('平板设置：去掉侧栏里的一项、换顺序，侧栏马上跟着变', (tester) async {
    tablet(tester);
    await app.pump(tester);
    await tap(tester, side(S.tabMe));
    await tap(tester, find.text(S.settingsTitle));
    await tap(tester, find.text(S.catTablet));
    // 设置页右栏里的勾选框（侧栏里也有"公版书库"）
    final box = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.widgetWithText(CheckboxListTile, S.sideLibrary),
    );
    await tester.ensureVisible(box);
    await tester.pumpAndSettle();
    await tap(tester, box);
    expect(side(S.sideLibrary), findsNothing);
    await tap(tester, box);
    expect(side(S.sideLibrary), findsOneWidget);

    final c = ProviderScope.containerOf(
      tester.element(find.byType(SettingsPage)),
    );
    await c.read(tabletPrefsProvider.notifier).move(SidebarGroup.pages, 3, 0);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(side(S.sideNotes)).dy,
      lessThan(tester.getTopLeft(side(S.sideLibrary)).dy),
    );
    await app.unmount(tester);
  });

  testWidgets('平板：长按侧栏里的书籍标签可以改名，书上的标签跟着改', (tester) async {
    tablet(tester);
    await addBooks();
    await app.pump(tester);
    await tester.longPress(side('科幻'));
    await tester.pumpAndSettle();
    await tap(tester, find.text(S.tagRename));
    await tester.enterText(find.byType(TextField), '硬科幻');
    await tap(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      ),
    );
    expect(side('硬科幻'), findsOneWidget);
    expect(side('科幻'), findsNothing);
    final a = await (app.db.select(
      app.db.books,
    )..where((b) => b.id.equals('a'))).getSingle();
    expect(a.tagList, ['硬科幻', '小说']);

    // 删除：书还在，标签没了
    await tester.longPress(side('小说'));
    await tester.pumpAndSettle();
    await tap(tester, find.text(S.tagDelete));
    expect(find.text(S.tagDeleteBooks(2)), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, S.tagDelete));
    expect(side('小说'), findsNothing);
    expect(find.text('活着'), findsWidgets);
    await app.unmount(tester);
  });

  testWidgets('平板：AI 对话框不从底部弹出，停在两栏中间；可以换到右边、关掉', (tester) async {
    tablet(tester);
    File(p.join(aiDir(app.paths), 'config.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(fakeAiSettings().toJson()));
    await app.addBook('a', '三体');
    await app.pump(tester);

    await tap(tester, find.byType(AiFab));
    expect(find.byType(AiChatPanel), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    final panel = tester.getRect(find.byType(AiChatPanel));
    final page = tester.getRect(find.byType(BookshelfPage));
    expect(panel.left, greaterThanOrEqualTo(sidebarWidth - 1));
    expect(panel.right, lessThanOrEqualTo(page.left + 1));
    expect(panel.height, 800, reason: '占满整个高');

    // 开着对话框也能换页面
    await tap(tester, side(S.sideNotes));
    expect(find.byType(AiChatPanel), findsOneWidget);

    await tap(tester, find.byTooltip(S.aiCloseDock));
    expect(find.byType(AiChatPanel), findsNothing);

    final c = ProviderScope.containerOf(tester.element(find.byType(AiFab)));
    await c.read(tabletPrefsProvider.notifier).setAiDock(AiDockSide.right);
    await tap(tester, find.byType(AiFab));
    final right = tester.getRect(find.byType(AiChatPanel));
    expect(right.right, 1280);
    expect(
      right.left,
      greaterThanOrEqualTo(tester.getRect(find.byType(AllNotesPage)).right - 1),
    );
    await app.unmount(tester);
  });

  testWidgets('竖着拿平板开着 AI 对话框：侧栏先收成窄条，页面那一栏变窄也不出现底部导航', (tester) async {
    debugTabletLayout = null;
    tester.view
      ..physicalSize = const Size(1600, 2560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    File(p.join(aiDir(app.paths), 'config.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(fakeAiSettings().toJson()));
    await app.pump(tester);
    expect(side(S.sideReading), findsOneWidget, reason: '没开对话框时侧栏展开');
    await tap(tester, find.byType(AiFab));
    expect(find.byType(AiChatPanel), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(side(S.sideReading), findsNothing, reason: '收成窄条');
    expect(tester.getSize(find.byType(BookshelfPage)).width, greaterThan(400));
    // 点展开：关掉对话框，侧栏回来
    await tap(tester, find.byTooltip(S.sideExpand));
    expect(find.byType(AiChatPanel), findsNothing);
    expect(side(S.sideReading), findsOneWidget);
    await app.unmount(tester);
  });

  testWidgets('平板：阅读页盖住侧栏，横屏两页并排；开着 AI 对话框时书页让出位置，点书页关掉对话框', (tester) async {
    tablet(tester);
    File(p.join(aiDir(app.paths), 'config.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(fakeAiSettings().toJson()));
    await app.addBook('a', '青石镇旧事', percent: 0.3);
    File(app.paths.abs(p.join(AppPaths.booksDir, 'a.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    await app.pump(tester);
    await tap(tester, find.byType(AiFab));
    await tester.tap(find.text('青石镇旧事').last);
    await tester.pumpAndSettle();
    expect(find.byType(TxtReaderView), findsOneWidget);
    await waitFor(
      tester,
      () async => currentPainter(tester) != null,
      reason: '首屏没有显示',
    );
    expect(
      find.byType(TabletSidebar).hitTestable(),
      findsNothing,
      reason: '侧栏被盖住',
    );
    expect(find.byType(AiChatPanel), findsOneWidget);
    final dockW = aiDockWidth(1280);
    expect(tester.getTopLeft(find.byType(AiChatPanel)).dx, 0);
    expect(
      tester.getTopLeft(find.byType(TxtReaderView)).dx,
      closeTo(dockW, 0.5),
    );
    expect(
      tester.getSize(find.byType(TxtReaderView)).width,
      closeTo(1280 - dockW, 0.5),
      reason: '书页和对话框不重叠：书页让出对话框的位置',
    );
    PageGeometry geometry() => tester
        .state<PageTurnViewState>(find.byType(PageTurnView))
        .widget
        .pager
        .geometry;
    expect(geometry().spread, isTrue, reason: '剩下的地方还够两页并排');
    expect(geometry().size.width, closeTo((1280 - dockW) / 2, 0.5));

    // 点一下书页：先关掉对话框，书页回到整个屏幕宽
    await tester.tapAt(const Offset(640, 400));
    await tester.pumpAndSettle();
    expect(find.byType(AiChatPanel), findsNothing);
    expect(tester.getRect(find.byType(TxtReaderView)).left, 0);
    expect(tester.getSize(find.byType(TxtReaderView)).width, 1280);
    expect(geometry().spread, isTrue);
    expect(geometry().size.width, 640);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TxtReaderView), findsNothing);
    expect(find.byType(TabletSidebar).hitTestable(), findsWidgets);
    await app.unmount(tester);
  });

  testWidgets('平板：阅读页滑进滑出都盖在侧栏上面，侧栏和底下的书架不动、书页宽度不变', (tester) async {
    tablet(tester);
    await app.addBook('a', '青石镇旧事', percent: 0.3);
    File(app.paths.abs(p.join(AppPaths.booksDir, 'a.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    await app.pump(tester);
    final sidebar = tester.getRect(find.byType(TabletSidebar));
    final shelf = tester.getRect(find.byType(BookshelfPage));
    // 底下的侧栏和书架一直待在原处、大小不变
    void stays() {
      expect(tester.getRect(find.byType(TabletSidebar)), sidebar);
      expect(tester.getRect(find.byType(BookshelfPage)), shelf);
    }

    await tester.tap(find.text('青石镇旧事').last);
    await tester.pump();
    var over = false;
    for (var i = 0; i < 30 && !over; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      stays();
      // 书页按整个宽度排，从右边滑过来，滑到侧栏上面
      expect(tester.getSize(find.byType(TxtReaderView)).width, 1280);
      final left = tester.getTopLeft(find.byType(TxtReaderView)).dx;
      over = left > 0 && left < sidebar.right;
    }
    expect(over, isTrue, reason: '滑进来当中盖在侧栏上面');
    await tester.pumpAndSettle();
    await waitFor(tester, () async => currentPainter(tester) != null);
    expect(tester.getRect(find.byType(TxtReaderView)).left, 0);
    expect(tester.getSize(find.byType(TxtReaderView)).width, 1280);
    final page = currentPainter(tester);

    await tester.binding.handlePopRoute();
    var leaving = false;
    // 退出一开始走得快：一小步一小步看
    for (var i = 0; i < 40 && !leaving; i++) {
      await tester.pump(const Duration(milliseconds: 2));
      if (find.byType(TxtReaderView).evaluate().isEmpty) break;
      final left = tester.getTopLeft(find.byType(TxtReaderView)).dx;
      leaving = left > 0 && left < sidebar.right;
    }
    expect(leaving, isTrue, reason: '滑出去当中也盖在侧栏上面');
    // 退出当中：底下不动，书页不重排（还是同一页、同样宽）
    stays();
    expect(tester.getSize(find.byType(TxtReaderView)).width, 1280);
    expect(identical(currentPainter(tester), page), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(TxtReaderView), findsNothing);
    await app.unmount(tester);
  });

  testWidgets('平板：再点一下 AI 按钮关掉对话框；往边上滑也能关掉', (tester) async {
    tablet(tester);
    File(p.join(aiDir(app.paths), 'config.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(fakeAiSettings().toJson()));
    await app.pump(tester);
    await tap(tester, find.byType(AiFab));
    expect(find.byType(AiChatPanel), findsOneWidget);
    await tap(tester, find.byType(AiFab));
    expect(find.byType(AiChatPanel), findsNothing, reason: '再点一下是关掉');

    // 停在中间：往左（侧栏那边）滑关掉；往右滑不关
    await tap(tester, find.byType(AiFab));
    final panel = find.byType(AiChatPanel);
    await tester.drag(panel, const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(panel, findsOneWidget);
    await tester.drag(panel, const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);

    // 停在右边：往右滑关掉
    final c = ProviderScope.containerOf(tester.element(find.byType(AiFab)));
    await c.read(tabletPrefsProvider.notifier).setAiDock(AiDockSide.right);
    await tap(tester, find.byType(AiFab));
    await tester.drag(panel, const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    await app.unmount(tester);
  });

  testWidgets('手机上照旧：底部导航、AI 从底部弹出，没有侧栏', (tester) async {
    debugTabletLayout = null;
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await app.pump(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(TabletSidebar), findsNothing);
    await app.unmount(tester);
  });

  test('标签改名、删除：改到所有书和笔记上，自己加的标签列表跟着改', () async {
    await addBooks();
    final lib = LibraryRepository(app.db);
    expect(await lib.renameTag('小说', '长篇'), 2);
    Future<List<String>> tagsOf(String id) async => (await (app.db.select(
      app.db.books,
    )..where((b) => b.id.equals(id))).getSingle()).tagList;
    expect(await tagsOf('a'), ['科幻', '长篇']);
    expect(await tagsOf('b'), ['长篇']);
    expect(await lib.customTags(), ['长篇']);
    expect(await lib.renameTag('科幻', null), 1);
    expect(await tagsOf('a'), ['长篇']);
    await lib.renameTag('长篇', null);
    expect(await lib.customTags(), isEmpty);

    final notes = NoteRepository(app.db, app.paths);
    const anchor = NoteAnchor(
      start: ParaPosition(0),
      end: ParaPosition(0, 0, 2),
    );
    final id = await notes.add(
      bookId: 'a',
      kind: NoteKind.text,
      anchor: anchor,
      quote: '原文',
      body: '想法',
      tags: const ['金句', '想法'],
    );
    await notes.add(
      bookId: 'b',
      kind: NoteKind.text,
      anchor: anchor,
      quote: '原文',
      body: '另一条',
      tags: const ['想法'],
    );
    expect(await notes.watchTagCounts().first, {'金句': 1, '想法': 1});
    expect(await notes.renameTag('金句', '名句'), 1);
    final n = await (app.db.select(
      app.db.notes,
    )..where((x) => x.id.equals(id))).getSingle();
    expect(n.tagList, ['名句', '想法']);
    expect(await notes.customTags(), ['名句']);
  });
}
