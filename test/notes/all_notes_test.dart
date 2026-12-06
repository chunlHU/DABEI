import 'dart:io';

import 'package:dabeidushu/app/app.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/features/bookshelf/widgets/book_cover.dart';
import 'package:dabeidushu/features/notes/note_audio.dart';
import 'package:dabeidushu/features/notes/note_links.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/note_tiles.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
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

  testWidgets('全部笔记：列出各本书的笔记和书名，可以搜索；跳到原文打开那本书并定位到笔记处', (tester) async {
    final bytes = TxtFixtures.bytes('std_chinese_gbk');
    await app.addBook('b1', '青石镇旧事', author: '林远');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(bytes);
    await app.addBook('b2', '另一本书');
    final repo = NoteRepository(app.db, app.paths);
    // 笔记放在全书靠后的位置（第一页上看不到）
    final offset = bytes.length * 2 ~/ 3;
    await repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: NoteAnchor(
        start: ParaPosition(offset),
        end: ParaPosition(offset, 4, 20),
      ),
      quote: '远处的灯火',
      body: '伏笔：灯火',
    );
    await repo.add(
      bookId: 'b2',
      kind: NoteKind.voice,
      anchor: const NoteAnchor(
        start: ParaPosition(10),
        end: ParaPosition(10, 3, 9),
      ),
      quote: '另一句原文',
      audioPath: 'notes/x.m4a',
      audioMs: 12000,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          noteAudioProvider.overrideWithValue(FakeNoteAudio()),
        ],
        child: const DabeiApp(),
      ),
    );
    await tester.pumpAndSettle();
    // 底部导航的"笔记"
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('笔记'),
      ),
    );
    await tester.pumpAndSettle();
    // 默认按书分组：每本书一张卡片（封面、书名、作者、共几条、想法几条、读书进度），默认收起
    expect(find.text('2条笔记'), findsOneWidget);
    expect(find.text('青石镇旧事'), findsOneWidget);
    expect(find.text('林远'), findsOneWidget);
    expect(find.text('另一本书'), findsOneWidget);
    expect(
      find.textContaining('共 1 条笔记  想法 1', findRichText: true),
      findsNWidgets(2),
    );
    expect(find.text('未读'), findsNWidgets(2));
    expect(find.byType(BookCover), findsNWidgets(2));
    expect(find.text('伏笔：灯火'), findsNothing);
    // 点书卡在当前页面展开
    await tester.tap(find.text('青石镇旧事'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('另一本书'));
    await tester.pumpAndSettle();
    // 每条原文一行（斜体）、我的随笔、类别、日期
    expect(find.text('伏笔：灯火'), findsOneWidget);
    expect(find.text('远处的灯火'), findsOneWidget);
    final quote = tester.widget<Text>(find.text('远处的灯火'));
    expect(quote.style?.fontStyle, FontStyle.italic);
    expect(quote.maxLines, 1);
    expect(find.text('另一句原文'), findsOneWidget);
    expect(find.text('语音 00:12'), findsOneWidget, reason: '语音笔记显示时长');
    final today = DateTime.now();
    expect(
      find.text(
        '${today.year}/${today.month.toString().padLeft(2, '0')}/'
        '${today.day.toString().padLeft(2, '0')}',
      ),
      findsNWidgets(2),
    );

    // 点书卡收起这本书的笔记，再点展开
    await tester.tap(find.text('青石镇旧事'));
    await tester.pumpAndSettle();
    expect(find.text('伏笔：灯火'), findsNothing);
    expect(find.text('另一句原文'), findsOneWidget);
    await tester.tap(find.text('青石镇旧事'));
    await tester.pumpAndSettle();
    expect(find.text('伏笔：灯火'), findsOneWidget);

    // 长按进入多选：操作按键从底部拉出，底部导航藏起来；顶栏高度不变
    final barTop = tester.getTopLeft(find.byType(AppBar)).dy;
    final firstTop = tester.getTopLeft(find.text('远处的灯火')).dy;
    await tester.longPress(find.text('另一句原文'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 条'), findsOneWidget);
    for (final t in ['生成卡片', '导出', '删除']) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.getTopLeft(find.byType(AppBar)).dy, barTop);
    expect(tester.getTopLeft(find.text('远处的灯火')).dy, firstTop, reason: '不跳');
    await tester.tap(find.byTooltip('退出多选'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);

    // 网格视图：书卡里每排三张小方卡，内容一样（展开的书还是展开的）
    await tester.tap(find.byTooltip('切换视图（现在是列表）'));
    await tester.pumpAndSettle();
    expect(find.byType(NoteGridTile), findsOneWidget);
    expect(find.text('另一句原文'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('伏笔：灯火'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('伏笔：灯火'), findsOneWidget);
    await tester.tap(find.byTooltip('切换视图（现在是网格）'));
    await tester.pumpAndSettle();

    // 搜原文里的字（右上角搜索）
    await tester.tap(find.byTooltip('搜索笔记内容或原文'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '另一句');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(find.text('伏笔：灯火'), findsNothing);
    expect(find.text('语音 00:12'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '伏笔');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(find.text('伏笔：灯火'), findsOneWidget);
    expect(find.text('语音 00:12'), findsNothing);

    // 点开：详情页显示全部内容，设类别和颜色
    await tester.tap(find.text('伏笔：灯火'));
    await tester.pumpAndSettle();
    expect(find.text('我的随笔'), findsOneWidget);
    expect(find.text('青石镇旧事  ·  林远', findRichText: true), findsOneWidget);
    await tester.tap(find.text('想法'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('橘红'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    final saved = (await tester.runAsync(() => repo.watchSearch('伏笔').first))!;
    expect(saved.single.note.tagList, ['想法']);
    expect(saved.single.note.color, 'clay');

    // 跳到原文：打开这本书，第一页就是笔记所在的段落
    await tester.tap(find.text('跳到原文'));
    await tester.pump();
    await waitFor(
      tester,
      () async => currentPainter(tester) != null,
      reason: '书没打开',
    );
    expect(find.byType(TxtReaderView), findsOneWidget);
    final page = currentPainter(tester)!.page;
    expect(page.startOffset, lessThanOrEqualTo(offset));
    final layout = currentPainter(tester)!.layout;
    final last = layout.paragraphs[page.fragments.last.para];
    expect(last.offset, greaterThanOrEqualTo(offset), reason: '笔记所在段落在这一页上');

    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('筛选"只看有关联的"：只列出有关联的笔记；详情里能看到关联', (tester) async {
    await app.addBook('b1', '青石镇旧事');
    final repo = NoteRepository(app.db, app.paths);
    Future<String> add(String quote) => repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: const NoteAnchor(
        start: ParaPosition(10),
        end: ParaPosition(10, 3, 9),
      ),
      quote: quote,
      body: '想法：$quote',
    );
    final a = await add('远处的灯火');
    final b = await add('灯火又亮了');
    await add('没有关联的一句');
    await tester.runAsync(() => NoteLinkRepository(app.db).link(a, [b]));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          noteAudioProvider.overrideWithValue(FakeNoteAudio()),
        ],
        child: const DabeiApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('笔记'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3条笔记'), findsOneWidget);
    await tester.tap(find.byTooltip('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('只看有关联的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(find.text('想法：远处的灯火'), findsOneWidget);
    expect(find.text('想法：灯火又亮了'), findsOneWidget);
    expect(find.text('想法：没有关联的一句'), findsNothing);

    // 详情：链接到 / 被引用
    await tester.tap(find.text('想法：灯火又亮了'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('被引用（1）'), 200);
    expect(find.text('被引用（1）'), findsOneWidget);
    expect(find.text('远处的灯火'), findsOneWidget);

    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });
}
