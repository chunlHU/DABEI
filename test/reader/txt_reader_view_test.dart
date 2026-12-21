import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/features/purify/purify_repository.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:dabeidushu/features/txt/txt_index_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fixtures.dart';
import '../helpers/reader_tester.dart';
import '../helpers/test_app.dart';

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  LayoutPage? currentPage(WidgetTester tester) => currentPainter(tester)?.page;

  Future<void> openReader(WidgetTester tester) async {
    final book = await app.db.select(app.db.books).getSingle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(home: TxtReaderView(book: book)),
      ),
    );
    await waitFor(
      tester,
      () async => currentPage(tester) != null,
      reason: '首屏没有显示',
    );
  }

  Future<void> closeReader(WidgetTester tester) async {
    await app.unmount(tester);
    // 等保存进度、后台预读等计时器走完
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }

  Future<(int, int)?> saved() async {
    final pos = await BookRepository(app.db, app.paths).loadTxtPosition('b1');
    return pos == null ? null : (pos.offset, pos.char);
  }

  testWidgets('原生阅读页：点击 / 滑动翻页、呼出菜单、保存进度，重新打开回到同一页', (tester) async {
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final store = TxtIndexStore(app.db);

    await openReader(tester);
    expect(currentPage(tester)!.index, 0);
    // 首次打开：目录在后台生成
    await waitFor(
      tester,
      () async => await store.count('b1') > 0,
      reason: '目录没有生成',
    );

    final size = tester.getSize(find.byType(TxtReaderView));
    final right = Offset(size.width * 0.85, size.height / 2);
    final left = Offset(size.width * 0.15, size.height / 2);
    final middle = Offset(size.width / 2, size.height / 2);

    // 点右侧：下一页
    await tester.tapAt(right);
    await tester.pumpAndSettle();
    final page1 = currentPage(tester)!;
    expect(page1.index, 1);

    // 向左滑：再下一页（页面跟着手指移动，松手后吸附到位）
    await tester.dragFrom(middle, Offset(-size.width * 0.4, 0));
    await tester.pumpAndSettle();
    expect(currentPage(tester)!.index, 2);

    // 滑动距离太短：弹回原页
    await tester.dragFrom(middle, const Offset(-30, 0));
    await tester.pumpAndSettle();
    expect(currentPage(tester)!.index, 2);

    // 点左侧：上一页
    await tester.tapAt(left);
    await tester.pumpAndSettle();
    final back = currentPage(tester)!;
    expect(back.index, 1);
    expect(
      (back.startOffset, back.startChar),
      (page1.startOffset, page1.startChar),
    );

    // 点中间：呼出菜单；再点一下收起
    await tester.tapAt(middle);
    await tester.pump();
    expect(find.text('目录'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    await tester.tapAt(middle);
    await tester.pump();
    expect(find.byType(Slider), findsNothing);

    // 进度在停下 0.5 秒后保存：页首第一个字
    await tester.pump(const Duration(milliseconds: 600));
    await waitFor(
      tester,
      () async => await saved() == (back.startOffset, back.startChar),
      reason: '进度没有保存',
    );
    await closeReader(tester);

    // 重新打开：回到同一页（页首是同一个字）
    await openReader(tester);
    final again = currentPage(tester)!;
    expect(
      (again.startOffset, again.startChar),
      (back.startOffset, back.startChar),
    );
    await closeReader(tester);
  });

  testWidgets('阅读中改设置：字号、主题、翻页方式立即生效，页首还在同一行；离开时恢复系统设置', (tester) async {
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    await openReader(tester);
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width * 0.85, size.height / 2));
    await tester.pumpAndSettle();
    await tester.tapAt(Offset(size.width * 0.85, size.height / 2));
    await tester.pumpAndSettle();
    final before = currentPage(tester)!;

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView)),
    );
    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change(
            (s) => s.copyWith(
              fontSize: 24,
              theme: ReaderTheme.green,
              followSystem: false,
            ),
          ),
    );
    await waitFor(tester, () async {
      final painter = currentPainter(tester);
      return painter != null && painter.layout.typography.fontSize == 24;
    }, reason: '字号没有生效');
    final painter = currentPainter(tester)!;
    expect(painter.layout.typography.background, ReaderTheme.green.background);
    // 字号变了换行位置也变了：新页面从原来页首那个字所在的行开始
    final para = painter.layout.paragraphs.firstWhere(
      (x) => x.offset == before.startOffset,
    );
    expect(painter.page.startOffset, before.startOffset);
    expect(
      para.lineOfChar(before.startChar),
      para.lineOfChar(painter.page.startChar),
    );

    // 改成上下滚动：页面换成只画正文的滚动模式
    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(turnMode: PageTurnMode.scroll)),
    );
    await waitFor(
      tester,
      () async => currentPainter(tester)?.bodyOnly ?? false,
      reason: '没有换成滚动模式',
    );
    await closeReader(tester);
  });

  testWidgets('改成竖排：页首还在同一行，上下滚动换成平移，点左边往后翻；改回横排回到同一处', (tester) async {
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    await openReader(tester);
    final zones = tapZones(tester, find.byType(TxtReaderView));
    await tester.tapAt(zones.right);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView)),
    );
    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(turnMode: PageTurnMode.scroll)),
    );
    await waitFor(
      tester,
      () async => currentPainter(tester)?.bodyOnly ?? false,
      reason: '没有换成滚动模式',
    );
    final before = currentPage(tester)!;

    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(vertical: true, rtl: true)),
    );
    await waitFor(
      tester,
      () async => currentPainter(tester)?.layout.vertical ?? false,
      reason: '没有换成竖排',
    );
    var painter = currentPainter(tester)!;
    expect(painter.bodyOnly, isFalse, reason: '竖排不能上下滚动，按平移翻页');
    expect(painter.page.startOffset, before.startOffset);
    final vPage = painter.page.index;

    // 从右往左读：点左边是下一页
    await tester.tapAt(zones.left);
    await tester.pumpAndSettle();
    painter = currentPainter(tester)!;
    expect(painter.page.index, vPage + 1);
    await tester.tapAt(zones.right);
    await tester.pumpAndSettle();
    painter = currentPainter(tester)!;
    expect(painter.page.index, vPage);

    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(vertical: false, rtl: false)),
    );
    await waitFor(
      tester,
      () async => !(currentPainter(tester)?.layout.vertical ?? true),
      reason: '没有换回横排',
    );
    expect(currentPage(tester)!.startOffset, before.startOffset);
    await closeReader(tester);
  });

  testWidgets('净化：页面上看不到广告；关掉净化显示原文、页首不变；新加的规则立即生效', (tester) async {
    await app.addBook('b1', '广告书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('ads_injected'));
    await openReader(tester);
    String pageText() =>
        currentPainter(tester)!.layout.paragraphs.map((x) => x.text).join('\n');
    // 第一章开头第 7 行就是广告
    expect(pageText(), isNot(contains('一秒记住本站地址')));
    final start = currentPage(tester)!.startOffset;

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView)),
    );
    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(purify: false)),
    );
    await waitFor(
      tester,
      () async => pageText().contains('一秒记住本站地址'),
      reason: '关掉净化后没显示原文',
    );
    expect(currentPage(tester)!.startOffset, start);

    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(purify: true)),
    );
    await waitFor(tester, () async => !pageText().contains('一秒记住本站地址'));
    // 选一句正文加成规则：全章同样的文字消失
    final target = currentPainter(tester)!.layout.paragraphs
        .firstWhere((x) => x.text.length > 20 && !x.isTitle)
        .text
        .substring(0, 12);
    await tester.runAsync(
      () => container
          .read(purifyRepositoryProvider)
          .addText(target, bookId: 'b1'),
    );
    await waitFor(
      tester,
      () async => !pageText().contains(target),
      reason: '新规则没生效',
    );
    await closeReader(tester);
  });

  testWidgets('选中一句点"广告"：直接从页面消失（不用再编辑），撤销后回来；规则管理页能看到、能一键显示原文', (
    tester,
  ) async {
    // 选文字方式用"长按"（右下角小笔模式下长按不再弹菜单）
    await tester.runAsync(
      () => BookRepository(app.db, app.paths).setSetting(
        ReaderSettings.key,
        jsonEncode(
          const ReaderSettings(selectMode: SelectMode.longPress).toJson(),
        ),
      ),
    );
    await app.addBook('b1', '广告书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('ads_injected'));
    await openReader(tester);
    final painter = currentPainter(tester)!;
    final layout = painter.layout;
    final f = painter.page.fragments.firstWhere((f) {
      final x = layout.paragraphs[f.para];
      return !x.isTitle && x.text.length > 70;
    });
    final para = layout.paragraphs[f.para];
    final body = layout.geometry.body;
    String pageText() =>
        currentPainter(tester)!.layout.paragraphs.map((x) => x.text).join('\n');

    await tester.longPressAt(Offset(body.left + 60, body.top + f.y + 10));
    await tester.pumpAndSettle();
    // 长按选中手指处那一句，拉出操作区；点"广告"
    expect(find.text('从这里朗读'), findsNothing, reason: '长按菜单去掉了');
    await tester.tap(find.text('广告'));
    await tester.pumpAndSettle();
    // 这一句直接加成规则
    final (s0, e0) = sentenceRange(para.text, 2);
    final sentence = para.text.substring(s0, e0).trim();
    await waitFor(
      tester,
      () async => !pageText().contains(sentence),
      reason: '标为广告后还在',
    );
    expect(find.text('撤销'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    await waitFor(
      tester,
      () async => pageText().contains(sentence),
      reason: '撤销后没回来',
    );

    // 规则管理页：从阅读设置里进
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    // 快捷面板里没有净化：点"更多设置"，展开"净化"这一类
    await tester.tap(find.text('更多设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('净化'),
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
    await tester.ensureVisible(find.text('净化'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('净化'));
    await tester.pumpAndSettle();
    final entry = find.text('净化规则');
    await tester.scrollUntilVisible(
      entry,
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('内置规则'), findsOneWidget);
    expect(find.text('网址广告（整行）'), findsOneWidget);
    await tester.tap(find.text('净化广告文字').last);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView, skipOffstage: false)),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(container.read(readerSettingsProvider).value!.purify, isFalse);
    // 规则页、更多设置页都返回
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    // 收起设置面板
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    await waitFor(
      tester,
      () async => pageText().contains('一秒记住本站地址'),
      reason: '关掉后没显示原文',
    );
    await closeReader(tester);
  });

  testWidgets('"广"字标记：隐藏的广告处有标记，点开看原文，"这不是广告"后恢复显示', (tester) async {
    await app.addBook('b1', '广告书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('ads_injected'));
    await openReader(tester);
    String pageText() =>
        currentPainter(tester)!.layout.paragraphs.map((x) => x.text).join('\n');
    // 开头几页上有一个整段广告被隐藏（默认显示标记）。章节标题装饰过、占地方，可能在第二页
    for (var i = 0; i < 3; i++) {
      final cur = currentPainter(tester)!;
      if (cur.page.fragments.any(
        (f) => cur.layout.paragraphs[f.para].hidden != null,
      )) {
        break;
      }
      final size = tester.getSize(find.byType(TxtReaderView));
      await tester.tapAt(Offset(size.width * 0.9, size.height / 2));
      await tester.pumpAndSettle();
    }
    final painter = currentPainter(tester)!;
    final layout = painter.layout;
    final f = painter.page.fragments.firstWhere(
      (f) => layout.paragraphs[f.para].hidden != null,
    );
    expect(layout.paragraphs[f.para].hidden!.text, contains('一秒记住本站地址'));
    expect(pageText(), isNot(contains('一秒记住本站地址')));
    final body = layout.geometry.body;
    final d = layout.typography.fontSize * markerEm;
    await tester.tapAt(Offset(body.left + d / 2, body.top + f.y + d / 2));
    await tester.pumpAndSettle();
    expect(find.text('这里隐藏了广告'), findsOneWidget);
    await tester.tap(find.text('这不是广告，恢复显示'));
    await tester.pumpAndSettle();
    await waitFor(
      tester,
      () async => pageText().contains('一秒记住本站地址'),
      reason: '恢复后没显示',
    );
    // 设置成"完全隐藏"：其他广告处不再有标记
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView)),
    );
    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(purifyMarker: false)),
    );
    await waitFor(
      tester,
      () async =>
          currentPainter(tester)!.layout.paragraphs
              .every((x) => x.hidden == null),
      reason: '完全隐藏时还有标记',
    );
    await closeReader(tester);
  });
}
