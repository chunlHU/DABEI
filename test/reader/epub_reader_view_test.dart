import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/features/reader/epub_reader_view.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/epub_builder.dart';
import '../helpers/reader_tester.dart';
import '../helpers/test_app.dart';

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  Future<void> openReader(WidgetTester tester) async {
    final book = await app.db.select(app.db.books).getSingle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(home: EpubReaderView(book: book)),
      ),
    );
    await waitFor(
      tester,
      () async => currentPainter(tester) != null,
      reason: '首屏没有显示',
    );
  }

  Future<void> closeReader(WidgetTester tester) async {
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }

  Future<ReadingLocation?> saved() =>
      BookRepository(app.db, app.paths).loadLocation('e1');

  (int, int) pageStart(WidgetTester tester) {
    final page = currentPainter(tester)!.page;
    return (page.startOffset, page.startChar);
  }

  testWidgets('EPUB 阅读页：翻页跨章、图片、保存进度，重开回到同一页，切换排版方式位置不变，目录跳转', (tester) async {
    await app.addBook(
      'e1',
      '测试 EPUB',
      format: 'epub',
      content: buildEpub(
        chapters: {
          for (var i = 1; i <= 3; i++)
            'c$i.xhtml':
                '<h1>第$i章</h1>'
                '${i == 2 ? '<p><img src="../img/pic.png"/></p>' : ''}'
                '${'<p class="t">${'这是第$i章的正文内容。' * 15}</p>' * 6}',
        },
        toc: [for (var i = 1; i <= 3; i++) ('第$i章', 'text/c$i.xhtml')],
        css: 'p.t { text-indent: 4em }',
        extra: {'img/pic.png': tinyPng},
      ),
    );

    await openReader(tester);
    expect(currentPainter(tester)!.header, '第1章');
    final zones = tapZones(tester, find.byType(EpubReaderView));

    // 一直往后翻，跨过章节边界进入第 2 章（中间不需要等）
    var turns = 0;
    while (currentPainter(tester)!.header == '第1章') {
      await tester.tapAt(zones.right);
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      expect(++turns, lessThan(30));
    }
    expect(currentPainter(tester)!.header, '第2章');
    expect(currentPainter(tester)!.page.index, 0);
    // 第 2 章开头的图片解码后画出来
    await waitFor(
      tester,
      () async => currentPainter(tester)!.imageVersion > 0,
      reason: '图片没有解码',
    );

    // 向左滑：下一页
    await tester.dragFrom(zones.middle, const Offset(-200, 0));
    await tester.pumpAndSettle();
    final here = pageStart(tester);
    await tester.pump(const Duration(milliseconds: 600));
    await waitFor(tester, () async {
      final loc = await saved();
      return loc != null &&
          loc.spine == 1 &&
          (loc.pos.offset, loc.pos.char) == here;
    }, reason: '进度没有保存');
    await closeReader(tester);

    // 重新打开：同一章同一页
    await openReader(tester);
    expect(currentPainter(tester)!.header, '第2章');
    expect(pageStart(tester), here);

    // 切换成"使用书籍自带样式"（缩进 4 个字，换行位置变了）：
    // 重新排版后，新页面的第一行就是原来页首那个字所在的行
    await tester.tapAt(zones.middle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更多设置'));
    await tester.pumpAndSettle();
    final option = find.text('书籍自带');
    await tester.scrollUntilVisible(
      option,
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    // 点面板外面收起面板
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    await waitFor(tester, () async {
      final p = currentPainter(tester);
      return p != null && p.layout.paragraphs.any((x) => x.indent == 4);
    }, reason: '没有按书籍样式重新排版');
    final painter = currentPainter(tester)!;
    final (offset, char) = here;
    expect(painter.page.startOffset, offset);
    final para = painter.layout.paragraphs.firstWhere(
      (x) => x.offset == offset,
    );
    expect(para.lineOfChar(char), para.lineOfChar(painter.page.startChar));

    // 目录：跳到第 3 章
    await tester.tapAt(zones.middle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第3章').last);
    await tester.pumpAndSettle();
    await waitFor(tester, () async => currentPainter(tester)?.header == '第3章');
    expect(currentPainter(tester)!.page.index, 0);
    await closeReader(tester);
  });

  testWidgets('注释：正文里的注释号显示成"注"字圆圈，点开浮出注释（书末注释也能读到），点空白处收起', (tester) async {
    await app.addBook(
      'e1',
      '注释书',
      format: 'epub',
      content: buildEpub(
        chapters: {
          'c1.xhtml':
              '<h1>第一章</h1>'
              '<p>城门开着<a epub:type="noteref" href="#n1">[1]</a>，'
              '远处是山<a class="duokan-footnote" href="notes.xhtml#m1">'
              '<img src="../img/note.png"/></a>。</p>'
              '<aside epub:type="footnote" id="n1"><p>城门：旧时的北门。</p></aside>',
          'notes.xhtml': '<p id="m1"><a href="c1.xhtml">[1]</a>远山：书末的注释。</p>',
        },
        extra: {'img/note.png': tinyPng},
      ),
    );
    await openReader(tester);

    // 第一页上的两个注释标记（页面坐标 → 屏幕坐标）
    Offset markAt(int i) {
      final painter = currentPainter(tester)!;
      final rects = <Rect>[];
      final body = painter.layout.geometry.body;
      for (final f in painter.page.fragments) {
        final p = painter.layout.paragraphs[f.para];
        final boxes = p.painter?.inlinePlaceholderBoxes ?? const [];
        for (var k = 0; k < boxes.length && k < p.inlines.length; k++) {
          if (p.inlines[k] is! FootnoteRef) continue;
          rects.add(
            boxes[k].toRect().shift(
              Offset(
                body.left + p.left,
                body.top + f.y - p.lineTops[f.firstLine],
              ),
            ),
          );
        }
      }
      expect(rects, hasLength(2));
      final box = tester.renderObject<RenderBox>(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && identical(w.painter, painter),
        ),
      );
      return box.localToGlobal(rects[i].center);
    }

    await tester.tapAt(markAt(0));
    await tester.pumpAndSettle();
    expect(find.text('城门：旧时的北门。'), findsOneWidget);
    // 点空白处收起，菜单不出来
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('城门：旧时的北门。'), findsNothing);

    await tester.tapAt(markAt(1));
    await tester.pumpAndSettle();
    expect(find.text('远山：书末的注释。'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await closeReader(tester);
  });
}
