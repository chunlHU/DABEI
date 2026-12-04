import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/features/reader/epub_reader_view.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:dabeidushu/features/tts/listen_audio.dart';
import 'package:dabeidushu/features/tts/speech_text.dart';
import 'package:dabeidushu/features/tts/tts_engine.dart';
import 'package:dabeidushu/features/txt/txt_index_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/epub_builder.dart';
import '../helpers/fake_tts.dart';
import '../helpers/fixtures.dart';
import '../helpers/reader_tester.dart';
import '../helpers/test_app.dart';

void main() {
  late TestApp app;
  late FakeTtsEngine engine;
  late FakeListenMedia media;

  setUp(() {
    app = TestApp();
    engine = FakeTtsEngine();
    media = FakeListenMedia();
  });
  tearDown(() => app.close());

  Future<Size> open(WidgetTester tester) async {
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final book = await app.db.select(app.db.books).getSingle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          ttsEngineProvider.overrideWithValue(engine),
          listenMediaProvider.overrideWithValue(media),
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
    return tester.getSize(find.byType(TxtReaderView));
  }

  Future<void> close(WidgetTester tester) async {
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  }

  /// 读完正在读的这一句，等下一句开始
  Future<void> done(WidgetTester tester) async {
    final n = engine.spoken.length;
    engine.finish();
    await waitFor(tester, () async => engine.spoken.length > n);
    await tester.pumpAndSettle();
  }

  testWidgets('听书：从当前页第一句读起，正在读的一句高亮，读到下一页自动翻页；自己翻走了不打扰，可以回到朗读处', (
    tester,
  ) async {
    final size = await open(tester);
    final first = currentPainter(tester)!;
    final para = first.layout.paragraphs.firstWhere(
      (x) => x.offset == first.page.startOffset && !x.generated,
    );

    // 菜单 → 顶栏耳机
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('听书'));
    await tester.pumpAndSettle();
    // 第一次听书：先引导设置后台运行
    expect(find.text('锁屏后继续听书'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await waitFor(tester, () async => engine.spoken.isNotEmpty);
    await tester.pumpAndSettle();
    expect(media.attached, 1);
    // 读的是预处理过的文字（书名号、引号等不读）
    expect(
      speechText(para.text),
      startsWith(engine.spoken.first.substring(0, 2)),
    );
    expect(currentPainter(tester)!.highlights, isNotEmpty, reason: '正在读的一句高亮');
    final hl = currentPainter(tester)!.highlights.first;
    expect(hl.top, greaterThanOrEqualTo(first.layout.geometry.body.top - 4));

    // 一句句读下去，直到翻到下一页
    final startIndex = currentPainter(tester)!.page.index;
    for (
      var i = 0;
      i < 80 && currentPainter(tester)!.page.index == startIndex;
      i++
    ) {
      await done(tester);
    }
    expect(
      currentPainter(tester)!.page.index,
      startIndex + 1,
      reason: '读到下一页自动翻页',
    );
    expect(currentPainter(tester)!.highlights, isNotEmpty);

    // 自己往回翻一页：接着读，但不把页面翻回去
    await tester.tapAt(Offset(size.width * 0.15, size.height * 0.3));
    await tester.pumpAndSettle();
    final browsing = currentPainter(tester)!.page.index;
    await done(tester);
    await done(tester);
    expect(currentPainter(tester)!.page.index, browsing);
    expect(currentPainter(tester)!.highlights, isEmpty);

    // 点屏幕中间：只有阅读菜单，不出听书面板
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pumpAndSettle();
    expect(find.textContaining('正在朗读'), findsNothing);
    expect(find.bySemanticsLabel('听书面板'), findsNothing, reason: '菜单开着时不显示耳机图标');
    await tester.tapAt(Offset(size.width / 2, size.height * 0.3));
    await tester.pumpAndSettle();

    // 右侧的耳机图标 → 听书面板：暂停、回到朗读处
    expect(find.bySemanticsLabel('听书面板'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('听书面板'));
    await tester.pumpAndSettle();
    expect(find.textContaining('正在朗读'), findsOneWidget);
    for (final row in ['语速', '声音', '定时']) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
    await tester.tap(find.bySemanticsLabel('暂停'));
    await tester.pump();
    expect(engine.speaking, isFalse);
    expect(find.textContaining('已暂停'), findsOneWidget);
    await tester.tap(find.text('回到朗读处'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已暂停'), findsNothing, reason: '面板收起');
    await waitFor(
      tester,
      () async => currentPainter(tester)!.highlights.isNotEmpty,
      reason: '回到朗读处后能看到高亮',
    );

    // 退出听书：高亮消失，耳机图标也没了
    await tester.tap(find.bySemanticsLabel('听书面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('退出听书'));
    await tester.pumpAndSettle();
    expect(currentPainter(tester)!.highlights, isEmpty);
    expect(find.bySemanticsLabel('听书面板'), findsNothing);
    expect(media.detached, greaterThan(0));
    await close(tester);
  });

  testWidgets('选中一句点"听书"：从这一句开头读起（长按菜单去掉了）', (tester) async {
    // 后台运行引导已经看过；选文字方式用"长按"
    await tester.runAsync(() async {
      final repo = BookRepository(app.db, app.paths);
      await repo.setSetting('tts.backgroundGuide', '1');
      await repo.setSetting(
        ReaderSettings.key,
        jsonEncode(
          const ReaderSettings(selectMode: SelectMode.longPress).toJson(),
        ),
      );
    });
    await open(tester);
    final painter = currentPainter(tester)!;
    final layout = painter.layout, page = painter.page;
    final body = layout.geometry.body;
    final f = page.fragments.firstWhere(
      (f) =>
          f.lastLine - f.firstLine >= 2 && !layout.paragraphs[f.para].isTitle,
    );
    final para = layout.paragraphs[f.para];
    final line = f.firstLine + 1;
    final y =
        body.top +
        f.y +
        (para.lineTops[line] + para.lineBottoms[line]) / 2 -
        para.lineTops[f.firstLine];
    await tester.longPressAt(Offset(body.left + 100, y));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('听书'));
    await waitFor(tester, () async => engine.spoken.isNotEmpty);
    final spoken = engine.spoken.first;
    // 读的是预处理过的文字：找第一句里不带标点的三个字
    final key = RegExp(r'[\u4e00-\u9fff]{3}').firstMatch(spoken)![0]!;
    final at = para.text.indexOf(key);
    expect(at, greaterThanOrEqualTo(0));
    // 从一句的开头读起：前面一个字是句末标点，或者就是段首
    expect(at == 0 || '。！？!?；;…”’」』）)'.contains(para.text[at - 1]), isTrue);
    await close(tester);
  });

  testWidgets('手机没有中文语音：弹出各品牌的设置引导，不开始读', (tester) async {
    engine.chinese = false;
    final size = await open(tester);
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('听书'));
    await tester.pumpAndSettle();
    expect(find.text('没有可用的中文语音'), findsOneWidget);
    expect(find.textContaining('小米 / 红米'), findsOneWidget);
    expect(find.text('打开语音设置'), findsOneWidget);
    expect(engine.spoken, isEmpty);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    await close(tester);
  });

  testWidgets('EPUB 听书：读完一章自动进入下一章，页面跟过去，通知栏换章节名', (tester) async {
    await tester.runAsync(
      () => BookRepository(
        app.db,
        app.paths,
      ).setSetting('tts.backgroundGuide', '1'),
    );
    await app.addBook(
      'e1',
      '测试 EPUB',
      format: 'epub',
      content: buildEpub(
        chapters: {
          'c1.xhtml': '<h1>第一章</h1><p>甲乙丙丁。</p><p>戊己庚辛。</p>',
          'c2.xhtml': '<h1>第二章</h1><p>子丑寅卯。</p>',
        },
      ),
    );
    final book = await app.db.select(app.db.books).getSingle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          ttsEngineProvider.overrideWithValue(engine),
          listenMediaProvider.overrideWithValue(media),
        ],
        child: MaterialApp(home: EpubReaderView(book: book)),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    final size = tester.getSize(find.byType(EpubReaderView));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('听书'));
    await waitFor(tester, () async => engine.spoken.isNotEmpty);
    await tester.pumpAndSettle();
    expect(engine.spoken.first, '第一章');
    expect(currentPainter(tester)!.highlights, isNotEmpty);
    await done(tester);
    await done(tester);
    expect(engine.spoken.last, '戊己庚辛。');
    await done(tester);
    expect(engine.spoken.last, '第二章');
    await waitFor(
      tester,
      () async => currentPainter(tester)!.layout.content.index == 1,
      reason: '页面跟到第二章',
    );
    expect(currentPainter(tester)!.highlights, isNotEmpty);
    expect(media.chapters, containsAllInOrder(['第一章', '第二章']));
    await close(tester);
  });
}
