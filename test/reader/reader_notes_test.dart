import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/tablet.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/marks.dart';
import 'package:dabeidushu/features/notes/note_audio.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/note_select_popup.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/render/page_painter.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:dabeidushu/features/txt/txt_index_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_note_audio.dart';
import '../helpers/fixtures.dart';
import '../helpers/reader_tester.dart';
import '../helpers/test_app.dart';

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  /// 数据库查询放在真实事件循环里跑（假时钟下可能等不到结果）
  Future<List<Note>> notesNow(WidgetTester tester) async =>
      await tester.runAsync(
        () => (app.db.select(
          app.db.notes,
        )..where((n) => n.deletedAt.isNull())).get(),
      ) ??
      [];

  /// 打开测试书，翻到第二页（上面是整页正文）
  Future<void> openOnSecondPage(WidgetTester tester) async {
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final book = await app.db.select(app.db.books).getSingle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          noteAudioProvider.overrideWithValue(FakeNoteAudio()),
        ],
        child: MaterialApp(home: TxtReaderView(book: book)),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    await waitFor(
      tester,
      () async => await TxtIndexStore(app.db).count('b1') > 0,
      reason: '目录没有生成',
    );
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width * 0.85, size.height / 2));
    await tester.pumpAndSettle();
  }

  /// 当前页上完整显示的正文段落（不要页首接着上一页的、页尾接到下一页的）
  List<PageFragment> wholeParas(WidgetTester tester) {
    final painter = currentPainter(tester)!;
    final l = painter.layout;
    final frags = painter.page.fragments;
    return [
      for (final (i, f) in frags.indexed)
        if (i > 0 &&
            i < frags.length - 1 &&
            !l.paragraphs[f.para].isTitle &&
            l.paragraphs[f.para].painter != null &&
            l.paragraphs[f.para].text.trim().isNotEmpty)
          f,
    ];
  }

  /// 这一段第 [line] 行的竖直中点（页面坐标）
  double lineMid(SectionLayout l, PageFragment f, int line) {
    final para = l.paragraphs[f.para];
    return l.geometry.body.top +
        f.y +
        (para.lineTops[line] + para.lineBottoms[line]) / 2 -
        para.lineTops[f.firstLine];
  }

  /// 第 [char] 个字在页面上的位置
  Offset charAt(SectionLayout l, PageFragment f, int char) {
    final para = l.paragraphs[f.para];
    final c = para.painter!.getOffsetForCaret(
      TextPosition(offset: char + para.prefixLength),
      Rect.zero,
    );
    final line = para.lineOfChar(char);
    return Offset(
      l.geometry.body.left + para.left + c.dx + 4,
      lineMid(l, f, line),
    );
  }

  List<PageDecoration> decos(WidgetTester tester, DecorationKind kind) => [
    for (final d in currentPainter(tester)!.decorations)
      if (d.kind == kind) d,
  ];

  testWidgets(
    '选文字：点右下角小笔后点一下选一句，再点另一句加上、再点一下取消，上下拖动选几段；记文字笔记；页边出现标记，点开看笔记；笔记列表跳回原文',
    (tester) async {
      await openOnSecondPage(tester);
      final size = tester.getSize(find.byType(TxtReaderView));
      final layout = currentPainter(tester)!.layout;
      final body = layout.geometry.body;
      final paras = wholeParas(tester);
      final f1 = paras.firstWhere((f) {
        final t = layout.paragraphs[f.para].text;
        return sentenceRange(t, 0).$2 < t.length - 2;
      });
      final f2 = paras[paras.indexOf(f1) + 1];
      final p1 = layout.paragraphs[f1.para], p2 = layout.paragraphs[f2.para];
      expect(layout.paragraphs.indexOf(p2), layout.paragraphs.indexOf(p1) + 1);

      expect(decos(tester, DecorationKind.veil), isEmpty);
      await tester.tap(find.byTooltip('随笔记'));
      await tester.pump();
      expect(find.text('点一下选一句，再点一下取消；上下拖动选整段'), findsOneWidget);
      // 整页蒙一层（像截图），还没选时没有留空的地方
      expect(decos(tester, DecorationKind.veil).single.rects, isEmpty);

      // 点第一句：选中这一句，页面上画出选中的底色
      final (s1, e1) = sentenceRange(p1.text, 0);
      await tester.tapAt(
        Offset(body.left + 30, lineMid(layout, f1, f1.firstLine)),
      );
      await tester.pumpAndSettle();
      expect(find.text('已选 ${e1 - s1} 字 · 点已选的句子可取消'), findsOneWidget);
      expect(decos(tester, DecorationKind.selection), isNotEmpty);
      // 选中的字那里不蒙
      expect(
        decos(tester, DecorationKind.veil).single.rects,
        decos(tester, DecorationKind.selection).single.rects,
      );
      expect(find.bySemanticsLabel('写想法'), findsOneWidget);

      // 点第二句：加上；再点一下：取消这一句
      final (s2, e2) = sentenceRange(p1.text, e1);
      await tester.tapAt(charAt(layout, f1, s2 + 1));
      await tester.pumpAndSettle();
      expect(
        find.text('已选 ${e1 - s1 + e2 - s2} 字 · 点已选的句子可取消'),
        findsOneWidget,
      );
      await tester.tapAt(charAt(layout, f1, s2 + 1));
      await tester.pumpAndSettle();
      expect(find.text('已选 ${e1 - s1} 字 · 点已选的句子可取消'), findsOneWidget);

      // 从第一段往下拖到第二段：两段整段选上（第一段补齐）
      final from = Offset(body.left + 60, lineMid(layout, f1, f1.firstLine));
      final to = Offset(body.left + 80, lineMid(layout, f2, f2.firstLine));
      final drag = await tester.startGesture(from);
      await drag.moveTo(from + const Offset(0, 30));
      await drag.moveTo(to);
      await tester.pump();
      // 拖动中：框里不蒙（左右铺满），操作栏收起
      final veil = decos(tester, DecorationKind.veil).single.rects;
      expect(
        veil.any(
          (r) =>
              r.left < body.left &&
              r.right > body.right &&
              (r.top - from.dy).abs() < 1 &&
              (r.bottom - to.dy).abs() < 1,
        ),
        isTrue,
        reason: '拖动的框那里应该不蒙',
      );
      expect(find.bySemanticsLabel('写想法'), findsNothing);
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        find.text('已选 ${p1.text.length + p2.text.length} 字 · 点已选的句子可取消'),
        findsOneWidget,
      );

      await tester.tap(find.bySemanticsLabel('写想法'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      await tester.enterText(find.byType(TextField), '这里埋了伏笔');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await waitFor(tester, () async => (await notesNow(tester)).isNotEmpty);
      final n = (await notesNow(tester)).single;
      final a = n.anchor!;
      expect(a.isEpub, isFalse);
      expect(a.start, ParaPosition(p1.offset, 0, p1.text.length));
      expect(a.end, ParaPosition(p2.offset, p2.text.length, p2.text.length));
      expect(n.quote, '${p1.text.trim()}\n${p2.text.trim()}');
      expect(
        decos(tester, DecorationKind.selection),
        isEmpty,
        reason: '记完笔记退出选文字',
      );
      expect(decos(tester, DecorationKind.veil), isEmpty);

      final f = f2;
      // 记了笔记的字底下画小点：每行一个框，最后一行就是选中的最后一行，都在正文里
      await waitFor(
        tester,
        () async => currentPainter(tester)!.marks.isNotEmpty,
      );
      final marks = currentPainter(tester)!.marks;
      expect(marks.last.center.dy, closeTo(lineMid(layout, f, f.lastLine), 2));
      expect(marks.every((r) => r.right <= body.right + 1), isTrue);

      // 点记了笔记的字：打开这条笔记（不是翻页）
      final pageBefore = currentPainter(tester)!.page.startOffset;
      await tester.tapAt(marks.last.center);
      await tester.pumpAndSettle();
      expect(find.text('这里埋了伏笔'), findsOneWidget);
      expect(currentPainter(tester)!.page.startOffset, pageBefore);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      // 往后翻几页，再从菜单打开本书笔记（信息卡）→ 点开 → 跳到原文
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(Offset(size.width * 0.8, size.height * 0.3));
        await tester.pumpAndSettle();
      }
      expect(currentPainter(tester)!.page.startOffset, isNot(pageBefore));
      await tester.tapAt(Offset(size.width / 2, size.height / 2));
      await tester.pumpAndSettle();
      await tester.tap(find.text('笔记'));
      await tester.pumpAndSettle();
      expect(find.text('本书笔记'), findsOneWidget);
      expect(find.text('测试书'), findsOneWidget, reason: '卡片上有书名');
      await tester.tap(find.text('这里埋了伏笔'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('跳到原文'));
      await tester.pumpAndSettle();
      await waitFor(
        tester,
        () async => currentPainter(tester)!.page.fragments.any(
          (x) =>
              currentPainter(tester)!.layout.paragraphs[x.para].offset ==
              a.start.offset,
        ),
        reason: '没有跳回笔记所在的页',
      );
      expect(currentPainter(tester)!.marks, isNotEmpty);

      await app.unmount(tester);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  Future<List<TextMark>> marksNow(WidgetTester tester) async =>
      await tester.runAsync(
        () => (app.db.select(
          app.db.marks,
        )..where((m) => m.deletedAt.isNull())).get(),
      ) ??
      [];

  testWidgets('选中后直接点颜色划线、高亮（画在页面上），同一处换颜色、清除；摘录成"摘录"类别的笔记，可以跨页选；标为广告直接隐藏', (
    tester,
  ) async {
    await openOnSecondPage(tester);
    final layout = currentPainter(tester)!.layout;
    final body = layout.geometry.body;
    final f1 = wholeParas(tester).first;
    final p1 = layout.paragraphs[f1.para];
    final tapP1 = Offset(body.left + 30, lineMid(layout, f1, f1.firstLine));
    // 点一下选中第一句
    final (_, e1) = sentenceRange(p1.text, 0);

    Future<void> select() async {
      await tester.tap(find.byTooltip('随笔记'));
      await tester.pump();
      await tester.tapAt(tapP1);
      await tester.pumpAndSettle();
    }

    // 点"划线"：用上一次的样式（默认红色直线）划上，选区留着，上面出一排样式和颜色
    await select();
    expect(find.text('删除划线'), findsNothing);
    await tester.tap(find.text('划线'));
    await tester.pumpAndSettle();
    await waitFor(tester, () async => (await marksNow(tester)).length == 1);
    final line = (await marksNow(tester)).single;
    expect((line.style, line.color), ('line', 'red'));
    expect(line.anchor!.start, ParaPosition(p1.offset, 0, p1.text.length));
    expect(line.anchor!.end.char, e1);
    expect(find.text('复制'), findsOneWidget, reason: '划完菜单还在');
    // 换成高亮：刚划的直线换掉，不会两样都留着；再换个颜色
    await tester.tap(find.bySemanticsLabel('高亮'));
    await tester.pumpAndSettle();
    await waitFor(
      tester,
      () async =>
          (await marksNow(tester))
              .map((m) => (m.style, m.color))
              .toList()
              .toString() ==
          [('highlight', 'yellow')].toString(),
    );
    await tester.tap(find.bySemanticsLabel('浅绿'));
    await tester.pumpAndSettle();
    await waitFor(
      tester,
      () async =>
          (await marksNow(tester))
              .map((m) => (m.style, m.color))
              .toList()
              .toString() ==
          [('highlight', 'mint')].toString(),
    );
    await waitFor(
      tester,
      () async => decos(tester, DecorationKind.highlight).isNotEmpty,
      reason: '高亮没画出来',
    );
    // 划线自动进笔记的"划线"类别，固定的湖蓝色；换样式、颜色还是那一条
    await waitFor(tester, () async => (await notesNow(tester)).length == 1);
    final mn = (await notesNow(tester)).single;
    expect(mn.tags, '["划线"]');
    expect(mn.color, 'slate');
    expect(mn.quote, p1.text.substring(0, e1).trim());
    expect((await marksNow(tester)).single.noteId, mn.id);
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView)),
    );
    expect(
      container.read(readerSettingsProvider).value!.lastMark,
      'highlight:mint',
    );

    // 下次点"划线"直接用上一次的（浅绿高亮）；在上面换成直线：只换掉这次划的，原来的高亮还在
    await select();
    await tester.tap(find.text('划线'));
    await tester.pumpAndSettle();
    await waitFor(tester, () async => (await marksNow(tester)).length == 1);
    expect((await marksNow(tester)).single.color, 'mint');
    await tester.tap(find.bySemanticsLabel('直线'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('蓝'));
    await tester.pumpAndSettle();
    await waitFor(
      tester,
      () async =>
          {for (final m in await marksNow(tester)) (m.style, m.color)}
              .containsAll({('highlight', 'mint'), ('line', 'blue')}),
    );
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pumpAndSettle();
    expect((await marksNow(tester)).length, 2);
    await waitFor(
      tester,
      () async =>
          decos(tester, DecorationKind.highlight).isNotEmpty &&
          decos(tester, DecorationKind.line).isNotEmpty,
    );
    expect((await notesNow(tester)).map((n) => n.id), [mn.id]);
    expect((await marksNow(tester)).every((m) => m.noteId == mn.id), isTrue);

    // 阅读时点在划线上：选中那条划线、浮出菜单，"划线"换成"删除划线"
    await tester.tapAt(tapP1);
    await tester.pumpAndSettle();
    expect(find.text('删除划线'), findsOneWidget);
    expect(find.text('划线'), findsNothing);
    expect(decos(tester, DecorationKind.selection), isNotEmpty);
    await tester.tap(find.text('删除划线'));
    await tester.pumpAndSettle();
    await waitFor(tester, () async => (await marksNow(tester)).isEmpty);
    // 划线清掉了：那条"划线"笔记也去掉
    await waitFor(tester, () async => (await notesNow(tester)).isEmpty);

    // 摘录，跨页选：选这一段，点右边的小箭头翻到下一页，再选一段
    final before = currentPainter(tester)!.page.startOffset;
    await select();
    await tester.tap(find.bySemanticsLabel('下一页'));
    await tester.pumpAndSettle();
    expect(currentPainter(tester)!.page.startOffset, isNot(before));
    final l2 = currentPainter(tester)!.layout;
    final g = wholeParas(tester).first;
    final q = l2.paragraphs[g.para];
    final (_, qe) = sentenceRange(q.text, 0);
    await tester.tapAt(
      Offset(l2.geometry.body.left + 30, lineMid(l2, g, g.firstLine)),
    );
    await tester.pumpAndSettle();
    expect(find.text('已选 ${e1 + qe} 字 · 点已选的句子可取消'), findsOneWidget);
    await tester.tap(find.text('摘录'));
    await tester.pumpAndSettle();
    await waitFor(tester, () async => (await notesNow(tester)).isNotEmpty);
    final ex = (await notesNow(tester)).single;
    expect(ex.tags, '["摘录"]');
    expect(ex.color, 'ochre');
    expect(
      ex.quote,
      '${p1.text.substring(0, e1).trim()}\n${q.text.substring(0, qe).trim()}',
    );
    expect(find.text('已摘录到笔记（摘录类别）'), findsOneWidget);

    // 标为广告：不用再编辑，这段直接隐藏；可以撤销
    String pageText() =>
        currentPainter(tester)!.layout.paragraphs.map((x) => x.text).join('\n');
    await tester.tap(find.byTooltip('随笔记'));
    await tester.pump();
    await tester.tapAt(
      Offset(l2.geometry.body.left + 30, lineMid(l2, g, g.firstLine)),
    );
    await tester.pumpAndSettle();
    if (find.text('广告').evaluate().isEmpty) {
      await tester.tap(find.bySemanticsLabel('更多'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('广告'));
    await tester.pumpAndSettle();
    final ad = q.text.substring(0, qe).trim();
    await waitFor(
      tester,
      () async => !pageText().contains(ad),
      reason: '标为广告后还在',
    );
    final rules = await tester.runAsync(
      () => app.db.select(app.db.purifyRules).get(),
    );
    expect(rules!.single.pattern, ad);
    expect(rules.single.bookId, 'b1');
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    await waitFor(tester, () async => pageText().contains(ad));

    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('点按选文字：点过"划线"以后再点页面，收起选区，不再接着选下一句', (tester) async {
    await openOnSecondPage(tester);
    final layout = currentPainter(tester)!.layout;
    final body = layout.geometry.body;
    final paras = wholeParas(tester);
    final f1 = paras.first, f2 = paras.last;
    await tester.tap(find.byTooltip('随笔记'));
    await tester.pump();
    await tester.tapAt(
      Offset(body.left + 30, lineMid(layout, f1, f1.firstLine)),
    );
    await tester.pumpAndSettle();
    // 没划线之前：点别的句子是接着选
    await tester.tapAt(
      Offset(body.left + 30, lineMid(layout, f2, f2.firstLine)),
    );
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsOneWidget);
    await tester.tap(find.text('划线'));
    await tester.pumpAndSettle();
    await waitFor(tester, () async => (await marksNow(tester)).isNotEmpty);
    expect(find.text('复制'), findsOneWidget, reason: '划完菜单还在，可以换样式');
    // 划过线以后点页面（点在字上也一样）：退出选文字
    await tester.tapAt(
      Offset(body.left + 30, lineMid(layout, f2, f2.lastLine)),
    );
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsNothing);
    expect(decos(tester, DecorationKind.selection), isEmpty);
    expect(decos(tester, DecorationKind.veil), isEmpty);

    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('平板横屏两页并排：浮动菜单放在最后点选的那一页上，不在屏幕正中', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    debugTabletLayout = true;
    addTearDown(() => debugTabletLayout = false);
    await openOnSecondPage(tester);
    final g = currentPainter(tester)!.layout.geometry;
    expect(g.spread, isTrue, reason: '够宽时两页并排');
    final w = tester.getSize(find.byType(TxtReaderView)).width;
    double menuX() => tester.getCenter(find.byType(SelectionMenu)).dx;
    await tester.tap(find.byTooltip('随笔记'));
    await tester.pump();
    // 右页上点一句
    await tester.tapAt(Offset(w * 0.75, g.body.top + g.body.height * 0.3));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionMenu), findsOneWidget);
    expect(menuX(), greaterThan(w / 2 + 100));
    // 再到左页点一句：菜单跟过去（以最后点的为准）
    await tester.tapAt(Offset(w * 0.25, g.body.top + g.body.height * 0.6));
    await tester.pumpAndSettle();
    expect(menuX(), lessThan(w / 2 - 100));

    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('以前划的线（没有对应笔记）：翻到那里时自动补一条"划线"笔记；删掉这条笔记，书里的划线也去掉', (tester) async {
    await openOnSecondPage(tester);
    final layout = currentPainter(tester)!.layout;
    final f1 = wholeParas(tester).first;
    final p1 = layout.paragraphs[f1.para];
    final len = p1.text.length;
    // 两截：同一次划的（时间、样式、颜色都一样）。在界面的 zone 里写（补笔记也在那里写数据库，放在 runAsync 里会互相等）
    unawaited(() async {
      for (final (id, s, e) in [('m1', 0, 4), ('m2', 6, 10)]) {
        await app.db
            .into(app.db.marks)
            .insert(
              MarksCompanion.insert(
                id: id,
                bookId: 'b1',
                locator: jsonEncode(
                  NoteAnchor(
                    start: ParaPosition(p1.offset, s, len),
                    end: ParaPosition(p1.offset, e, len),
                  ).toJson(),
                ),
                style: 'line',
                color: 'red',
                createdAt: 1000,
                updatedAt: 1000,
              ),
            );
      }
    }());
    await waitFor(tester, () async => (await notesNow(tester)).length == 1);
    final n = (await notesNow(tester)).single;
    expect(n.tags, '["划线"]');
    expect(n.quote, '${p1.text.substring(0, 4)}\n${p1.text.substring(6, 10)}');
    expect(n.createdAt, 1000, reason: '时间用划线的时间');
    await waitFor(
      tester,
      () async => (await marksNow(tester)).every((m) => m.noteId == n.id),
    );

    // 在笔记页删掉这条：书里的两截划线一起去掉
    unawaited(NoteRepository(app.db, app.paths).delete(n.id));
    await waitFor(tester, () async => (await marksNow(tester)).isEmpty);
    await waitFor(
      tester,
      () async => decos(tester, DecorationKind.line).isEmpty,
    );

    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('选文字方式改成"长按"：没有右下角小笔，长按文字选中一句，接着可以点选；按返回退出', (tester) async {
    await openOnSecondPage(tester);
    expect(find.byTooltip('随笔记'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView)),
    );
    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(selectMode: SelectMode.longPress)),
    );
    await waitFor(tester, () async => find.byTooltip('随笔记').evaluate().isEmpty);
    expect(currentPainter(tester)!.noteIcon, isFalse);

    final layout = currentPainter(tester)!.layout;
    final paras = wholeParas(tester);
    final f1 = paras.first, f2 = paras[1];
    final p1 = layout.paragraphs[f1.para], p2 = layout.paragraphs[f2.para];
    final (s, e) = sentenceRange(p1.text, 1);
    await tester.longPressAt(charAt(layout, f1, 1));
    await tester.pumpAndSettle();
    expect(find.text('从这里朗读'), findsNothing, reason: '不再弹旧菜单');
    expect(find.text('已选 ${e - s} 字 · 点已选的句子可取消'), findsOneWidget);
    expect(find.bySemanticsLabel('复制'), findsOneWidget);
    expect(find.bySemanticsLabel('写想法'), findsOneWidget);

    // 接着点另一段：加上那一句
    final (_, e2) = sentenceRange(p2.text, 0);
    await tester.tapAt(
      Offset(layout.geometry.body.left + 30, lineMid(layout, f2, f2.firstLine)),
    );
    await tester.pumpAndSettle();
    expect(find.text('已选 ${e - s + e2} 字 · 点已选的句子可取消'), findsOneWidget);
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('复制'), findsNothing);
    expect(decos(tester, DecorationKind.selection), isEmpty);

    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('选文字方式"长按拖选"：长按选词、接着拖到下一段，松手弹出浮动菜单（不蒙整页）；拖柄调整；划线；点别处取消', (
    tester,
  ) async {
    await openOnSecondPage(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView)),
    );
    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(selectMode: SelectMode.drag)),
    );
    await waitFor(tester, () async => find.byTooltip('随笔记').evaluate().isEmpty);

    final layout = currentPainter(tester)!.layout;
    final paras = wholeParas(tester);
    final f1 = paras.first, f2 = paras[1];
    final p1 = layout.paragraphs[f1.para], p2 = layout.paragraphs[f2.para];
    final (ws, we) = layout.wordAt(f1.para, 2);
    expect(ws <= 2 && we > 2, isTrue);

    // 长按第一段第 2 个字，不松手拖到第二段第 5 个字前面
    final g = await tester.startGesture(charAt(layout, f1, 2));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.bySemanticsLabel('复制'), findsNothing, reason: '手指还按着时不弹菜单');
    await g.moveTo(charAt(layout, f2, 5) - const Offset(4, 0));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();

    expect(decos(tester, DecorationKind.veil), isEmpty, reason: '不蒙整页');
    expect(decos(tester, DecorationKind.selection), isNotEmpty);
    expect(find.bySemanticsLabel('复制'), findsOneWidget);
    expect(find.bySemanticsLabel('写想法'), findsOneWidget);
    expect(find.bySemanticsLabel('选区起点'), findsOneWidget);
    expect(find.bySemanticsLabel('选区终点'), findsOneWidget);

    // 复制：长按的词开头一直到第二段第 5 个字（不含）
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.bySemanticsLabel('复制'));
    await tester.pumpAndSettle();
    expect(
      copied,
      '${p1.text.substring(ws).trim()}\n${p2.text.substring(0, 5).trim()}',
    );
    expect(decos(tester, DecorationKind.selection), isEmpty);

    // 再选一次（只长按一个词），把终点拖柄往后拖到这一段第 8 个字后面，再划线
    final g2 = await tester.startGesture(charAt(layout, f2, 1));
    await tester.pump(const Duration(milliseconds: 700));
    await g2.up();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('划线'), findsOneWidget);
    final (s2, _) = layout.wordAt(f2.para, 1);
    // 拖柄跟着手指走同样的距离：从原来的终点（这个词后面）拖到第 8 个字后面
    final we2 = layout.wordAt(f2.para, 1).$2;
    await tester.dragFrom(
      tester.getCenter(find.bySemanticsLabel('选区终点')),
      charAt(layout, f2, 8) - charAt(layout, f2, we2),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('划线'));
    await tester.pumpAndSettle();
    await waitFor(tester, () async => (await marksNow(tester)).length == 1);
    final m = (await marksNow(tester)).single;
    expect(m.markStyle, MarkStyle.line);
    expect(m.anchor!.start.char, s2);
    expect(m.anchor!.end.char, 8);

    // 再选一次，点别处取消
    final g3 = await tester.startGesture(charAt(layout, f1, 3));
    await tester.pump(const Duration(milliseconds: 700));
    await g3.up();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('复制'), findsOneWidget);
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width / 2, size.height - 6));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('复制'), findsNothing);
    expect(decos(tester, DecorationKind.selection), isEmpty);

    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('弹出键盘（写文字笔记）时阅读页不跟着缩、不重新排版', (tester) async {
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final book = await app.db.select(app.db.books).getSingle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          noteAudioProvider.overrideWithValue(FakeNoteAudio()),
        ],
        child: MaterialApp(home: TxtReaderView(book: book)),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    await tester.pumpAndSettle();
    final before = currentPainter(tester)!.layout;

    // 键盘升起的过程：底部的遮挡一帧帧变大
    addTearDown(tester.view.resetViewInsets);
    for (var h = 30.0; h <= 300; h += 30) {
      tester.view.viewInsets = FakeViewPadding(
        bottom: h * tester.view.devicePixelRatio,
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      identical(currentPainter(tester)!.layout, before),
      isTrue,
      reason: '键盘每动一帧都重新分页，会很卡',
    );

    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });
}
