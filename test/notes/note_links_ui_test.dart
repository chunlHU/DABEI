import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dabeidushu/features/notes/note_audio.dart';
import 'package:dabeidushu/features/notes/note_export.dart';
import 'package:dabeidushu/features/notes/note_link_views.dart';
import 'package:dabeidushu/features/notes/note_links.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/note_sheet.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_note_audio.dart';
import '../helpers/test_app.dart';

// 双链笔记的界面：新建笔记时 @ 关联、详情里的关联、删除提醒、导出选书

const _anchor = NoteAnchor(
  start: ParaPosition(1000, 3, 40),
  end: ParaPosition(1000, 12, 40),
);

void main() {
  late TestApp app;
  late NoteRepository repo;
  late NoteLinkRepository links;

  setUp(() async {
    app = TestApp();
    repo = NoteRepository(app.db, app.paths);
    links = NoteLinkRepository(app.db);
    await app.addBook('b1', '青石镇旧事');
    await app.addBook('b2', '另一本书');
  });
  tearDown(() => app.close());

  Future<String> addNote(String bookId, String quote, {String? body}) =>
      repo.add(
        bookId: bookId,
        kind: NoteKind.text,
        anchor: _anchor,
        quote: quote,
        body: body,
      );

  /// 数据库读写是真实异步：让事件循环跑一下
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
  }

  /// 一个按钮，点了执行 [open]
  Future<void> pumpHost(
    WidgetTester tester,
    Future<void> Function(BuildContext context, WidgetRef ref) open, {
    Widget? body,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          noteAudioProvider.overrideWithValue(FakeNoteAudio()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Column(
                children: [
                  TextButton(
                    onPressed: () => open(context, ref),
                    child: const Text('打开'),
                  ),
                  ?body,
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('新建文字笔记：输入框下面选标签、颜色、@ 关联笔记（这本书 / 其他书），保存后都存上', (tester) async {
    final here = await addNote('b1', '远处的灯火', body: '伏笔');
    final there = await addNote('b2', '另一句原文');
    await pumpHost(
      tester,
      (c, _) => showNewNoteSheet(c, (
        bookId: 'b1',
        anchor: _anchor,
        quote: '林远站在青石镇',
        kind: NoteKind.text,
      )),
    );
    await tester.tap(find.text('打开'));
    await settle(tester);

    // 类别默认展开，最后有"自定义"
    expect(find.text('自定义'), findsOneWidget);
    await tester.tap(find.text('心得'));
    await tester.pumpAndSettle();
    expect(find.text('标签 1'), findsOneWidget);

    // 颜色默认玫红，按钮上显示当前颜色
    await tester.tap(find.text('玫红'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('松石'));
    await tester.pumpAndSettle();
    expect(find.text('松石'), findsOneWidget, reason: '按钮上显示选中的颜色');

    await tester.tap(find.text('关联笔记'));
    await settle(tester);
    expect(find.text('选择要关联的笔记'), findsOneWidget);
    expect(find.text('这本书'), findsOneWidget);
    expect(find.text('其他书'), findsOneWidget);
    expect(find.text('远处的灯火'), findsOneWidget);
    expect(find.text('另一句原文'), findsOneWidget);
    // 搜索
    await tester.enterText(find.byType(TextField).last, '灯火');
    await tester.pumpAndSettle();
    expect(find.text('另一句原文'), findsNothing);
    await tester.tap(find.text('远处的灯火'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('另一句原文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定（2）'));
    await tester.pumpAndSettle();
    expect(find.text('@青石镇旧事 · 远处的灯火'), findsOneWidget);
    expect(find.text('@另一本书 · 另一句原文'), findsOneWidget);
    // 小块上的 × 可以去掉
    await tester.tap(find.bySemanticsLabel('去掉这条关联').last);
    await tester.pumpAndSettle();
    expect(find.text('@另一本书 · 另一句原文'), findsNothing);

    await tester.enterText(find.byType(TextField), '和开头呼应');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await settle(tester);
    final n = (await (app.db.select(
      app.db.notes,
    )..where((x) => x.body.equals('和开头呼应'))).get()).single;
    expect(n.tagList, ['心得']);
    expect(n.color, 'sage');
    final rel = (await tester.runAsync(
      () => links.watchRelations(n.id).first,
    ))!;
    expect([for (final x in rel.outgoing) x.note.id], [here]);
    expect(
      (await tester.runAsync(() => links.watchRelations(there).first))!
          .incoming,
      isEmpty,
    );
    await app.unmount(tester);
  });

  testWidgets('详情里的关联：链接到、被引用都列出来；长按可以取消关联', (tester) async {
    final a = await addNote('b1', '远处的灯火', body: '伏笔');
    final b = await addNote('b1', '灯火又亮了');
    final c = await addNote('b2', '另一句原文');
    await tester.runAsync(() async {
      await links.link(a, [b]);
      await links.link(c, [a]);
    });
    final item = (await tester.runAsync(() => repo.watchSearch('').first))!
        .firstWhere((n) => n.note.id == a);
    await pumpHost(
      tester,
      (_, _) async {},
      body: Expanded(child: NoteLinksSection(note: item)),
    );
    await settle(tester);
    expect(find.text('链接到（1）'), findsOneWidget);
    expect(find.text('被引用（1）'), findsOneWidget);
    expect(find.text('灯火又亮了'), findsOneWidget);
    expect(find.text('另一句原文'), findsOneWidget);

    await tester.longPress(find.text('灯火又亮了'));
    await tester.pumpAndSettle();
    expect(find.text('取消关联？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '取消关联'));
    await settle(tester);
    expect(find.text('灯火又亮了'), findsNothing);
    expect(find.text('被引用（1）'), findsOneWidget);
    expect(await tester.runAsync(links.activeLinks), hasLength(1));
    await app.unmount(tester);
  });

  testWidgets('删除笔记前：提醒有哪几条笔记和它有关联', (tester) async {
    final a = await addNote('b1', '远处的灯火');
    final b = await addNote('b1', '灯火又亮了');
    final c = await addNote('b2', '另一句原文');
    final d = await addNote('b2', '没有关联的');
    await tester.runAsync(() async {
      await links.link(a, [b]);
      await links.link(c, [a]);
    });
    bool? result;
    var ids = [a];
    await pumpHost(tester, (context, ref) async {
      result = await confirmNotesDelete(context, ref, ids);
    });
    await tester.tap(find.text('打开'));
    await settle(tester);
    expect(find.text('删除这条笔记？'), findsOneWidget);
    expect(find.text('它和下面 2 条笔记有关联，删除后这些关联会一起取消：'), findsOneWidget);
    expect(find.textContaining('灯火又亮了'), findsOneWidget);
    expect(find.textContaining('另一句原文'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(result, isTrue);

    // 一起删的不算；没关联的不提
    ids = [a, b, d];
    await tester.tap(find.text('打开'));
    await settle(tester);
    expect(find.text('它和下面 1 条笔记有关联，删除后这些关联会一起取消：'), findsOneWidget);
    expect(find.textContaining('另一句原文'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    ids = [d];
    await tester.tap(find.text('打开'));
    await settle(tester);
    expect(find.textContaining('有关联'), findsNothing);
    await app.unmount(tester);
  });

  testWidgets('导出整本：弹出书的列表，默认选这本，可以加选、全选；关联的笔记没导出时先提醒；导出的压缩包里有书和笔记', (
    tester,
  ) async {
    final a = await addNote('b1', '远处的灯火', body: '伏笔');
    final b = await addNote('b2', '另一句原文');
    await repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '一句摘录',
      tags: const ['摘录'],
    );
    await tester.runAsync(() => links.link(a, [b]));
    final tmp = Directory.systemTemp;
    final before = tmp
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.zip'))
        .map((f) => f.path)
        .toSet();
    await pumpHost(
      tester,
      (context, ref) => showExportBooksSheet(context, ref, bookId: 'b1'),
    );
    await tester.tap(find.text('打开'));
    await settle(tester);
    expect(find.text('导出笔记'), findsOneWidget);
    expect(find.text('已选 1 本书 · 2 条笔记'), findsOneWidget);
    await tester.tap(find.text('全选所有书'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 本书 · 3 条笔记'), findsOneWidget);
    await tester.tap(find.text('全不选'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.tap(find.text('《青石镇旧事》'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await settle(tester);
    // 只导出这本：关联到另一本书的那条没导出，提醒
    expect(find.text('有 1 条关联的笔记不在这次导出里'), findsOneWidget);
    expect(find.textContaining('另一句原文'), findsOneWidget);
    await tester.tap(find.text('仍然导出'));
    await settle(tester);
    await settle(tester);

    final made = tmp
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.zip') && !before.contains(f.path))
        .toList();
    expect(made, hasLength(1));
    expect(made.single.path, contains('大备读书笔记-青石镇旧事-'));
    final names = _zipNames(made.single.readAsBytesSync());
    made.single.deleteSync();
    expect(names, hasLength(3), reason: '两条笔记（含摘录）+ 一本书');
    expect(names, contains('大备读书笔记/书/青石镇旧事.md'));
    expect(
      names.where((n) => n.startsWith('大备读书笔记/笔记/青石镇旧事 · 一句摘录')),
      hasLength(1),
    );
    await app.unmount(tester);
  });
}

/// zip 中央目录里的文件名
List<String> _zipNames(List<int> zip) {
  final bytes = zip is Uint8List ? zip : Uint8List.fromList(zip);
  final data = ByteData.sublistView(bytes);
  final end = bytes.length - 22;
  final count = data.getUint16(end + 10, Endian.little);
  var at = data.getUint32(end + 16, Endian.little);
  final out = <String>[];
  for (var i = 0; i < count; i++) {
    final nameLen = data.getUint16(at + 28, Endian.little);
    final extra = data.getUint16(at + 30, Endian.little);
    final comment = data.getUint16(at + 32, Endian.little);
    out.add(utf8.decode(bytes.sublist(at + 46, at + 46 + nameLen)));
    at += 46 + nameLen + extra + comment;
  }
  return out;
}
