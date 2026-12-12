import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/bookshelf/motto_background.dart';
import 'package:dabeidushu/features/bookshelf/shelf_prefs.dart';
import 'package:dabeidushu/features/bookshelf/shelf_view.dart';
import 'package:dabeidushu/features/bookshelf/shelf_views.dart';
import 'package:dabeidushu/features/bookshelf/widgets/book_cover.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  testWidgets('网格视图：显示书名、阅读进度；没读过显示"未读"', (tester) async {
    await app.addBook('a', '青石镇旧事', author: '林远', percent: 0.426);
    await app.addBook('b', '云岚山记', addedAt: 2);
    await app.pump(tester);

    // 封面下面有书名；没有封面的书用随机的内置封面，封面上也印着书名（竖排的是一个个字，所以至少一处）
    expect(find.text('青石镇旧事'), findsWidgets);
    expect(find.text(S.shelfProgress(42)), findsOneWidget);
    expect(find.text(S.shelfUnread), findsOneWidget);
    await app.unmount(tester);
  });

  testWidgets('顶部"书架"后面是书的总数；第一排：左边书架语录（默认一句话），点开可以改；右边在读区', (tester) async {
    await app.addBook('a', '青石镇旧事');
    await app.addBook('b', '云岚山记', addedAt: 2);
    await app.pump(tester);
    expect(find.text(S.mottoDefault), findsOneWidget);
    expect(
      tester.widget<MottoBackdrop>(find.byType(MottoBackdrop)).background,
      MottoBackground.girl,
      reason: '默认是油画女孩',
    );
    expect(find.text(S.shelfTotal(2)), findsOneWidget);
    expect(find.byType(ReadingNow), findsOneWidget);
    expect(find.text(S.readingScopeTitles[0]), findsOneWidget);

    await tester.tap(find.text(S.mottoDefault));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '慢慢读，不着急');
    // 第一个开关是"显示我的头像"
    await tester.tap(find.byType(Switch).first, warnIfMissed: false);
    // 背景换成"水边风车"（以前的远山、素色、双色都去掉了）
    expect(find.text('远山'), findsNothing);
    expect(find.text('素色'), findsNothing);
    await tester.tap(find.text(S.mottoBgWindmill));
    await tester.pump();
    await tester.tap(find.text(S.confirm));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(find.text('慢慢读，不着急'), findsOneWidget);
    expect(find.byType(AvatarDot), findsNothing);
    expect(
      tester.widget<MottoBackdrop>(find.byType(MottoBackdrop)).background,
      MottoBackground.windmill,
    );
    await app.unmount(tester);

    // 重新打开 App 还在
    await app.pump(tester);
    expect(find.text('慢慢读，不着急'), findsOneWidget);
    await app.unmount(tester);
  });

  testWidgets('按状态分组时组名可以折叠：点一下收起这一组，再点展开', (tester) async {
    await app.addBook('a', '读了一半的书', percent: 0.4);
    await app.addBook('b', '没读过的书', addedAt: 2);
    await app.db
        .into(app.db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: ShelfFilters.key,
            value: '{"grid":{"by":"status","only":null},"list":{"by":"status","only":null}}',
          ),
        );
    await app.pump(tester);
    final header = find.textContaining('在读  1', findRichText: true);
    expect(header, findsOneWidget);
    expect(find.text('读了一半的书'), findsWidgets);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.text('读了一半的书'), findsNothing, reason: '收起来了');
    expect(find.text('没读过的书'), findsWidgets, reason: '别的组不受影响');
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.text('读了一半的书'), findsWidgets);
    await app.unmount(tester);
  });

  testWidgets('打开过的书留在原位，同时按先后往右放进在读区；读完的书不在在读区', (tester) async {
    await app.addBook('a', '先导入的书', addedAt: 1);
    await app.addBook('b', '后导入的书', addedAt: 2);
    await app.addBook('c', '读完的书', addedAt: 0, percent: 0.99);
    await app.pump(tester);
    double x(String t) => tester.getTopLeft(find.text(t).last).dx;
    final before = (x('后导入的书'), x('先导入的书'));
    expect(before.$1, lessThan(before.$2));
    final reading = find.byType(ReadingNow);
    expect(find.text(S.readingScopeEmpty[0]), findsOneWidget);

    for (final t in ['先导入的书', '后导入的书', '读完的书']) {
      await tester.tap(find.text(t).last);
      await tester.pumpAndSettle();
      expect(find.byType(TxtReaderView), findsOneWidget);
      await back(tester);
    }
    expect((x('后导入的书'), x('先导入的书')), before, reason: '位置不变');
    // 最近打开的一本在最右边、露出封面，其余是书脊
    final spines = find.descendant(
      of: reading,
      matching: find.byType(BookSpine),
    );
    final covers = find.descendant(
      of: reading,
      matching: find.byType(BookCover),
    );
    expect(spines, findsOneWidget, reason: '读完的书不放进来');
    expect(covers, findsOneWidget);
    List<String> order() => [
      for (final e in spines.evaluate()) (e.widget as BookSpine).title,
      for (final e in covers.evaluate()) (e.widget as BookCover).title,
    ];
    expect(order(), ['先导入的书', '后导入的书'], reason: '最近打开的在最右边');

    // 从在读区再打开左边那本：它挪到最右边
    await tester.tap(spines.first);
    await tester.pumpAndSettle();
    await back(tester);
    expect(order(), ['后导入的书', '先导入的书']);
    await app.unmount(tester);
  });

  test('今日在读 / 本周在读：按最后打开的时间，读完的不要，最近的在最右边', () {
    // 2026-11-19 是周四
    final now = DateTime(2026, 11, 19, 20);
    ShelfItem b(String id, DateTime opened, {double? percent}) => ShelfItem(
      book: Book(
        id: id,
        fingerprint: 'fp-$id',
        format: 'txt',
        title: id,
        fileSize: 1000,
        tags: '[]',
        addedAt: 1,
        lastReadAt: opened.millisecondsSinceEpoch,
        updatedAt: 1,
      ),
      percent: percent,
      coverFile: null,
      missingFile: false,
    );
    final items = [
      b('mon', DateTime(2026, 11, 16, 9)),
      b('today2', DateTime(2026, 11, 19, 18)),
      b('lastweek', DateTime(2026, 11, 14, 9)),
      b('today1', DateTime(2026, 11, 19, 8)),
      b('done', DateTime(2026, 11, 19, 19), percent: 1),
    ];
    List<String> ids(ReadingScope s, [List<String> session = const []]) => [
      for (final i in readingNowItems(s, items, session, now)) i.book.id,
    ];
    expect(ids(ReadingScope.today), ['today1', 'today2']);
    expect(ids(ReadingScope.week), ['mon', 'today1', 'today2']);
    expect(ids(ReadingScope.session, ['lastweek', 'done', 'today1']), [
      'lastweek',
      'today1',
    ]);
  });

  testWidgets('点"+"弹出导入方式：从本机导入、Wi-Fi 传书（扫描只在安卓上有）', (tester) async {
    await app.pump(tester);
    await tester.tap(find.byTooltip(S.importBooks));
    await tester.pumpAndSettle();
    expect(find.text(S.importFromDevice), findsOneWidget);
    expect(find.text(S.importWifi), findsOneWidget);
    expect(find.text(S.importSmartScan), findsNothing);
    await app.unmount(tester);
  });

  testWidgets('右上角一个按钮切换网格、列表；重新打开 App 后保持；顶部只有一排按键', (tester) async {
    await app.addBook('a', '青石镇旧事', author: '林远');
    await app.pump(tester);
    for (final t in [S.shelfSearch, S.shelfFilter, S.importBooks]) {
      expect(find.byTooltip(t), findsOneWidget);
    }
    expect(find.byTooltip(S.shelfSwitchView('网格')), findsOneWidget);

    await tester.tap(find.byTooltip(S.shelfSwitchView('网格')));
    await tester.pumpAndSettle();
    expect(find.byTooltip(S.shelfSwitchView('列表')), findsOneWidget);
    expect(find.textContaining('林远'), findsOneWidget);
    expect(find.byType(ReadingNow), findsOneWidget);

    await app.unmount(tester);
    await app.pump(tester);
    expect(find.byTooltip(S.shelfSwitchView('列表')), findsOneWidget);
    await tester.tap(find.byTooltip(S.shelfSwitchView('列表')));
    await tester.pumpAndSettle();
    expect(find.byTooltip(S.shelfSwitchView('网格')), findsOneWidget);
    await app.unmount(tester);
  });

  testWidgets('网格每排的高度是列表的两排（设置里可改成一排）：切换视图时每排的细线不动', (tester) async {
    for (var i = 0; i < 12; i++) {
      await app.addBook('b$i', '书$i', addedAt: 20 - i);
    }
    await app.pump(tester);

    /// 每本书书名的位置（去重、排好）：相邻两个就是一排的高度
    List<double> rows() => {
      for (var i = 0; i < 12; i++)
        if (find.text('书$i').evaluate().isNotEmpty)
          tester.getTopLeft(find.text('书$i').last).dy,
    }.toList()..sort();
    final top = tester.getTopLeft(find.byType(ReadingNow)).dy;
    final grid = rows();
    expect(grid[1] - grid[0], closeTo(listRowHeight * 2, 0.01));

    await tester.tap(find.byTooltip(S.shelfSwitchView('网格')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(ReadingNow)).dy, top);
    final list = rows();
    expect(list[1] - list[0], closeTo(listRowHeight, 0.01));

    // 设置成"列表一排"：网格每排和列表一样高
    final c = ProviderScope.containerOf(
      tester.element(find.byType(ReadingNow)),
    );
    await tester.runAsync(
      () => c
          .read(shelfPrefsProvider.notifier)
          .set(const ShelfPrefs(gridRow: GridRow.one)),
    );
    await tester.tap(find.byTooltip(S.shelfSwitchView('列表')));
    await tester.pumpAndSettle();
    expect(find.byType(GridShelf), findsOneWidget);
    // 小封面下面不写书名：看封面的位置
    final covers = {
      for (final e in find.byType(BookCover).evaluate())
        tester.getTopLeft(find.byWidget(e.widget)).dy,
    }.toList()..sort();
    expect(covers[1] - covers[0], closeTo(listRowHeight, 0.01));
    await app.unmount(tester);
  });

  testWidgets('搜索书名或作者，实时过滤；第一排不动', (tester) async {
    await app.addBook('a', '青石镇旧事', author: '林远');
    await app.addBook('b', '云岚山记', author: '苏晚');
    await app.pump(tester);
    final top = tester.getTopLeft(find.byType(ReadingNow)).dy;

    await tester.tap(find.byTooltip(S.shelfSearch));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(ReadingNow)).dy, top, reason: '不跳');
    await tester.enterText(find.byType(TextField), '苏晚');
    await tester.pump();
    expect(find.text('云岚山记'), findsWidgets);
    expect(find.text('青石镇旧事'), findsNothing);

    await tester.enterText(find.byType(TextField), '不存在');
    await tester.pump();
    expect(find.text(S.shelfSearchEmpty), findsOneWidget);
    await app.unmount(tester);
  });

  testWidgets('长按进入多选：操作按键从底部拉出，书不跳；打标签后筛选只看一类', (tester) async {
    await app.addBook('a', '青石镇旧事', addedAt: 2);
    await app.addBook('b', '云岚山记', addedAt: 1);
    await app.pump(tester);
    final top = tester.getTopLeft(find.text('青石镇旧事').last).dy;

    await tester.longPress(find.text('青石镇旧事').last);
    await tester.pumpAndSettle();
    expect(find.text(S.selectedCount(1)), findsOneWidget);
    expect(tester.getTopLeft(find.text('青石镇旧事').last).dy, top, reason: '不跳');
    expect(find.byType(NavigationBar), findsNothing);
    for (final t in [
      S.addToBooklist,
      S.editTags,
      S.bookRename,
      S.coverChange,
      S.shelfMore,
    ]) {
      expect(find.text(t), findsOneWidget);
    }
    // 详情、导出、分享、删除收在"更多"里
    await tester.tap(find.text(S.shelfMore));
    await tester.pumpAndSettle();
    for (final t in [S.bookInfo, S.bookExport, S.bookShare, S.deleteSelected]) {
      expect(find.text(t), findsOneWidget);
    }
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.editTags));
    await tester.pumpAndSettle();
    await tester.tap(find.text('科幻'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.confirm));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    final row = await tester.runAsync(
      () => (app.db.select(
        app.db.books,
      )..where((b) => b.id.equals('a'))).getSingle(),
    );
    expect(row!.tags, '["科幻"]');
    expect(find.byType(NavigationBar), findsOneWidget, reason: '退出多选');

    // 筛选：按标签分类，只看科幻
    await tester.tap(find.byTooltip(S.shelfFilter));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('科幻 1'));
    await tester.tap(find.text(S.confirm));
    await tester.pumpAndSettle();
    expect(find.text('青石镇旧事'), findsWidgets);
    expect(find.text('云岚山记'), findsNothing);
    expect(find.text(S.shelfTotal(2)), findsOneWidget, reason: '总数不变');
    await app.unmount(tester);
  });

  testWidgets('多选只选一本时可以重命名、看详情', (tester) async {
    await app.addBook('a', '青石镇旧事（精校版）', author: '林远');
    await app.pump(tester);
    await tester.longPress(find.text('青石镇旧事（精校版）').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.shelfMore));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.bookInfo));
    await tester.pumpAndSettle();
    expect(find.text(S.bookInfoAdded), findsOneWidget);
    expect(find.text('林远'), findsWidgets);
    // 资源类型默认是书籍，书籍没有"文献信息"；改成文献后才有，并存进库
    expect(find.text(S.resourceKind), findsOneWidget);
    expect(find.text(S.citeAdd), findsNothing);
    await tester.tap(find.text('文献'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(find.text(S.citeAdd), findsOneWidget);
    final kinded = await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    );
    expect(kinded!.kind, 'paper');
    await back(tester);

    await tester.tap(find.text(S.bookRename));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '青石镇旧事');
    await tester.enterText(find.byType(TextField).last, '');
    await tester.tap(find.text(S.confirm));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    final row = await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    );
    expect(row!.title, '青石镇旧事');
    expect(row.author, isNull);
    expect(find.text('青石镇旧事'), findsWidgets);
    await app.unmount(tester);
  });

  testWidgets('多选里新建书单并加入（之前会报错）', (tester) async {
    await app.addBook('a', '青石镇旧事');
    await app.pump(tester);
    await tester.longPress(find.text('青石镇旧事').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.addToBooklist));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.booklistNew));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '想读');
    await tester.tap(find.text(S.confirm));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final lists = await tester.runAsync(
      () => app.db.select(app.db.booklists).get(),
    );
    expect(lists!.single.name, '想读');
    expect(lists.single.books, '["fp-a"]');
    await app.unmount(tester);
  });

  testWidgets('长按多选后删除，可同时删除导入的文件', (tester) async {
    await app.addBook('a', '青石镇旧事');
    final file = File(app.paths.abs('books/a.txt'));
    expect(file.existsSync(), isTrue);
    await app.pump(tester);

    await tester.longPress(find.text('青石镇旧事').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.shelfMore));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.deleteSelected));
    await tester.pumpAndSettle();
    expect(find.text(S.bookDeleteTitle('青石镇旧事')), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, S.bookDelete));
    await tester.pumpAndSettle();

    expect(find.text(S.bookshelfEmptyTitle), findsOneWidget);
    expect(file.existsSync(), isFalse);
    final row = await app.db.select(app.db.books).getSingle();
    expect(row.deletedAt, isNotNull); // 软删除，以后同步给其他设备
    await app.unmount(tester);
  });

  testWidgets('本机没有文件的书显示"本机未导入"，点击给出说明', (tester) async {
    await app.addBook('cloud', '其他设备的书', withFile: false);
    await app.pump(tester);

    expect(find.text(S.shelfNotImported), findsOneWidget);
    await tester.tap(find.text('其他设备的书').last);
    await tester.pump();
    expect(find.text(S.shelfMissingTap), findsOneWidget);
    expect(find.byType(TxtReaderView), findsNothing);
    await app.unmount(tester);
  });

  testWidgets('点封面打开这本书：阅读页从右边滑进来，返回时滑回右边', (tester) async {
    await app.addBook('a', '青石镇旧事', author: '林远', percent: 0.3);
    await app.pump(tester);
    await tester.tap(find.text('青石镇旧事').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    double left() => tester.getTopLeft(find.byType(TxtReaderView)).dx;
    expect(left(), greaterThan(0), reason: '滑进来的半路上');
    await tester.pumpAndSettle();
    expect(left(), 0);

    await tester.binding.handlePopRoute();
    // 退出前先存进度，等一下才开始滑
    var moved = false;
    for (var i = 0; i < 20 && !moved; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      moved = find.byType(TxtReaderView).evaluate().isNotEmpty && left() > 0;
    }
    expect(moved, isTrue, reason: '往右滑出去');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ReadingNow),
        matching: find.byType(BookCover),
      ),
      findsOneWidget,
      reason: '放进在读区（最近打开的露出封面）',
    );
    await app.unmount(tester);
  });

  test('书脊的宽窄高矮：厚书宽，同一本书每次一样高、取封面同一竖条', () {
    expect(
      BookSpine.widthFor(100 << 10),
      lessThan(BookSpine.widthFor(20 << 20)),
    );
    expect(BookSpine.heightFor('星海'), BookSpine.heightFor('星海'));
    expect(BookSpine.stripOf('星海'), BookSpine.stripOf('星海'));
    expect(BookSpine.stripOf('星海').abs(), lessThanOrEqualTo(0.8));
    expect(BookTones.of('星海'), BookTones.of('星海'));
  });

  test('书架视图：网格、列表', () => expect(ShelfView.values, hasLength(2)));
}
