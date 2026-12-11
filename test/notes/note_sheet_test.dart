import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/note_audio.dart';
import 'package:dabeidushu/features/notes/note_labels.dart';
import 'package:dabeidushu/features/notes/note_links.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/note_sheet.dart';
import 'package:dabeidushu/features/notes/voice_recorder.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_note_audio.dart';
import '../helpers/test_app.dart';

const _anchor = NoteAnchor(
  start: ParaPosition(1000, 3, 40),
  end: ParaPosition(1000, 12, 40),
);
const _quote = '林远站在青石镇，抬头望';

void main() {
  late TestApp app;
  late FakeNoteAudio audio;
  late NoteRepository repo;

  setUp(() async {
    app = TestApp();
    audio = FakeNoteAudio();
    repo = NoteRepository(app.db, app.paths);
    await app.addBook('b1', '青石镇旧事');
  });
  tearDown(() => app.close());

  /// 一个按钮，点了打开 [open] 弹出的面板
  Future<void> pumpHost(
    WidgetTester tester,
    Future<bool> Function(BuildContext context) open,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          noteAudioProvider.overrideWithValue(audio),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => open(context),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  Future<List<Note>> notes() => app.db.select(app.db.notes).get();

  /// 数据库读写是真实异步：让事件循环跑一下
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('新建文字笔记：显示圈住的原文，打字后保存', (tester) async {
    await pumpHost(
      tester,
      (c) => showNewNoteSheet(c, (
        bookId: 'b1',
        anchor: _anchor,
        quote: _quote,
        kind: NoteKind.text,
      )),
    );
    expect(find.text(_quote), findsOneWidget);
    final save = find.widgetWithText(FilledButton, '保存');
    expect(
      tester.widget<FilledButton>(save).onPressed,
      isNull,
      reason: '没写字不能保存',
    );
    await tester.enterText(find.byType(TextField), '  这里埋了伏笔  ');
    await tester.pump();
    await tester.tap(save);
    await settle(tester);
    final all = await notes();
    expect(all, hasLength(1));
    expect(all.single.body, '这里埋了伏笔');
    expect(all.single.noteKind, NoteKind.text);
    expect(all.single.anchor, _anchor);
    expect(all.single.quote, _quote);
    expect(find.text(_quote), findsNothing, reason: '保存后面板关掉');
    await app.unmount(tester);
  });

  testWidgets('新建语音笔记：先说明再申请麦克风，点一下开始、再点一下结束，保存后有录音文件', (tester) async {
    await pumpHost(
      tester,
      (c) => showNewNoteSheet(c, (
        bookId: 'b1',
        anchor: _anchor,
        quote: _quote,
        kind: NoteKind.voice,
      )),
    );
    expect(find.text('点一下开始录音'), findsOneWidget);
    await tester.tap(find.byTooltip('点一下开始录音'));
    await tester.pumpAndSettle();
    expect(find.text('需要麦克风权限'), findsOneWidget, reason: '申请前先说明用途');
    expect(audio.permissionRequests, 0);
    await tester.tap(find.text('继续'));
    await settle(tester);
    expect(audio.permissionRequests, 1);
    expect(audio.recordingTo, isNotNull);
    expect(find.text('录音中，再点一下结束'), findsOneWidget);
    expect(find.text('00:00 / 05:00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('00:03 / 05:00'), findsOneWidget);
    await tester.tap(find.byTooltip('录音中，再点一下结束'));
    await settle(tester);
    expect(audio.recordingTo, isNull);
    expect(find.text('重录'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await settle(tester);
    final n = (await notes()).single;
    expect(n.noteKind, NoteKind.voice);
    expect(n.audioMs, inInclusiveRange(3000, 4000));
    expect(n.body, isNull);
    expect(File(app.paths.abs(n.audioPath!)).existsSync(), isTrue);
  });

  testWidgets('录满 5 分钟自动停止', (tester) async {
    audio.granted = true;
    await pumpHost(
      tester,
      (c) => showNewNoteSheet(c, (
        bookId: 'b1',
        anchor: _anchor,
        quote: _quote,
        kind: NoteKind.voice,
      )),
    );
    await tester.tap(find.byTooltip('点一下开始录音'));
    await settle(tester);
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await settle(tester);
    expect(audio.recordingTo, isNull);
    expect(find.text('已到 5 分钟，自动停止'), findsOneWidget);
    expect(find.text('重录'), findsOneWidget);
  });

  testWidgets('录了又取消：确认放弃后录音文件删掉，不留笔记', (tester) async {
    audio.granted = true;
    await pumpHost(
      tester,
      (c) => showNewNoteSheet(c, (
        bookId: 'b1',
        anchor: _anchor,
        quote: _quote,
        kind: NoteKind.voice,
      )),
    );
    await tester.tap(find.byTooltip('点一下开始录音'));
    await settle(tester);
    final path = audio.recordingTo!;
    await tester.tap(find.byTooltip('录音中，再点一下结束'));
    await settle(tester);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('放弃这条笔记？'), findsOneWidget);
    await tester.tap(find.text('放弃'));
    await settle(tester);
    expect(await notes(), isEmpty);
    expect(File(path).existsSync(), isFalse);
  });

  testWidgets('不给麦克风权限：提示去系统设置打开', (tester) async {
    audio.allowMic = false;
    await pumpHost(
      tester,
      (c) => showNewNoteSheet(c, (
        bookId: 'b1',
        anchor: _anchor,
        quote: _quote,
        kind: NoteKind.voice,
      )),
    );
    await tester.tap(find.byTooltip('点一下开始录音'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续'));
    await settle(tester);
    expect(audio.recordingTo, isNull);
    expect(find.textContaining('没有麦克风权限'), findsOneWidget);
  });

  testWidgets('文字笔记转语音：系统朗读合成，原来的文字保留；之后可以重新合成；可以删除', (tester) async {
    final id = await repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _anchor,
      quote: _quote,
      body: '伏笔',
    );
    final note = (await repo.byId(id))!;
    await pumpHost(tester, (c) => showNoteSheet(c, note));
    expect(find.text('伏笔'), findsOneWidget);
    await tester.tap(find.text('转成语音'));
    await settle(tester);
    expect(audio.synthesized, ['伏笔']);
    var n = (await repo.byId(id))!;
    expect(n.body, '伏笔');
    expect(n.audioPath, endsWith('.wav'));
    expect(n.audioMs, 1500);
    expect(find.text('重新合成语音'), findsOneWidget);
    expect(find.textContaining('合成语音 00:0'), findsOneWidget);

    await tester.tap(find.byTooltip('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await settle(tester);
    n = (await repo.byId(id))!;
    expect(n.deletedAt, isNotNull);
    await app.unmount(tester);
  });

  testWidgets('打开已有的笔记：类别、颜色、关联笔记都能改，保存后写回', (tester) async {
    final id = await repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _anchor,
      quote: _quote,
      body: '伏笔',
      tags: const ['想法'],
      color: 'rose',
    );
    final other = await repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _anchor,
      quote: _quote,
      body: '呼应',
    );
    final links = NoteLinkRepository(app.db);
    await links.link(id, [other]);
    final note = (await repo.byId(id))!;
    await pumpHost(tester, (c) => showNoteSheet(c, note));
    await settle(tester);
    // 原来的关联读出来了，可以去掉
    expect(find.bySemanticsLabel(S.linkRemove), findsOneWidget);
    await tester.tap(find.textContaining(S.noteAddTags));
    await tester.pumpAndSettle();
    await tester.tap(find.text('疑问'));
    await tester.tap(find.text('想法'));
    await tester.tap(find.text(NoteColor.rose.label));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(NoteColor.slate.label));
    await tester.tap(find.bySemanticsLabel(S.linkRemove));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.noteSave));
    await settle(tester);
    final n = (await repo.byId(id))!;
    expect(n.tagList, ['疑问']);
    expect(n.color, 'slate');
    expect(n.body, '伏笔');
    expect(await links.relatedOf(id), isEmpty);
    await app.unmount(tester);
  });

  testWidgets('从列表打开的笔记可以"跳到原文"', (tester) async {
    final id = await repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _anchor,
      quote: _quote,
      body: '伏笔',
    );
    final note = (await repo.byId(id))!;
    var jumped = 0;
    await pumpHost(
      tester,
      (c) => showNoteSheet(c, note, onJump: () => jumped++),
    );
    await tester.tap(find.text('跳到原文'));
    await tester.pumpAndSettle();
    expect(jumped, 1);
    expect(find.text('伏笔'), findsNothing);
    await app.unmount(tester);
  });

  // 改了没保存就点"跳到原文"，先问一句，不悄悄丢掉
  testWidgets('改了没保存就跳到原文：先问"放弃这条笔记？"，选继续编辑就留下', (tester) async {
    final id = await repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _anchor,
      quote: _quote,
      body: '伏笔',
    );
    final note = (await repo.byId(id))!;
    var jumped = 0;
    await pumpHost(
      tester,
      (c) => showNoteSheet(c, note, onJump: () => jumped++),
    );
    await tester.enterText(find.byType(TextField).first, '伏笔，后面要回收');
    await tester.pump();

    await tester.tap(find.text('跳到原文'));
    await tester.pumpAndSettle();
    expect(find.text('放弃这条笔记？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(jumped, 0, reason: '选了继续编辑，不跳');
    expect(find.text('伏笔，后面要回收'), findsOneWidget);

    await tester.tap(find.text('跳到原文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(jumped, 1);
    expect((await repo.byId(id))!.body, '伏笔', reason: '放弃了，不保存改动');
    await app.unmount(tester);
  });

  // ---------------- 框选后的语音笔记：自动开始录，只有停止键 ----------------
  // 录音时计时器一直在跳，不能用 pumpAndSettle（会一直快进到录满 5 分钟），一步步推进

  const voiceDraft = (
    bookId: 'b1',
    anchor: _anchor,
    quote: _quote,
    kind: NoteKind.voice,
  );

  /// 推进 [d]（数据库读写是真实异步，顺便让事件循环跑一下）
  Future<void> step(WidgetTester tester, [Duration d = Duration.zero]) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(d);
    await tester.pump();
  }

  Future<void> openRecorder(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          noteAudioProvider.overrideWithValue(audio),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showVoiceRecorder(context, voiceDraft),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    // 面板弹出的动画（从下一帧开始）
    await step(tester);
    await step(tester, const Duration(milliseconds: 300));
  }

  testWidgets('语音笔记：第一次先说明再申请权限，然后自动开始录；点停止就保存', (tester) async {
    await openRecorder(tester);
    expect(find.text('需要麦克风权限'), findsOneWidget);
    expect(audio.recordingTo, isNull, reason: '说明之前不录');
    await tester.tap(find.text('继续'));
    await step(tester, const Duration(milliseconds: 300));
    expect(audio.permissionRequests, 1);
    expect(audio.recordingTo, isNotNull, reason: '不用再点，自动开始录');
    expect(find.text(_quote), findsOneWidget);
    await step(tester, const Duration(seconds: 4));
    expect(find.text('00:04'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.stop_rounded));
    await step(tester);
    await step(tester, const Duration(milliseconds: 400));
    expect(audio.recordingTo, isNull);
    final n = (await notes()).single;
    expect(n.noteKind, NoteKind.voice);
    expect(n.quote, _quote);
    expect(n.audioMs, inInclusiveRange(4000, 4500));
    expect(File(app.paths.abs(n.audioPath!)).existsSync(), isTrue);
    expect(find.text('已保存语音笔记'), findsOneWidget);
    expect(find.text(_quote), findsNothing, reason: '面板关掉');
  });

  testWidgets('录音时按返回键：停止并保存（不丢录音）', (tester) async {
    audio.granted = true;
    await openRecorder(tester);
    await step(tester, const Duration(seconds: 2));
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await step(tester);
    await step(tester, const Duration(milliseconds: 400));
    expect((await notes()).single.audioMs, inInclusiveRange(2000, 2600));
  });

  testWidgets('录得太短（误触）：不保存，删掉文件', (tester) async {
    audio.granted = true;
    await openRecorder(tester);
    final path = audio.recordingTo!;
    await tester.tap(find.byIcon(Icons.stop_rounded));
    await step(tester);
    await step(tester, const Duration(milliseconds: 400));
    expect(await notes(), isEmpty);
    expect(File(path).existsSync(), isFalse);
    expect(find.text('录音太短，没有保存'), findsOneWidget);
  });

  testWidgets('录满 5 分钟自动停止并保存', (tester) async {
    audio.granted = true;
    await openRecorder(tester);
    await step(tester, const Duration(minutes: 5));
    await step(tester);
    await step(tester, const Duration(milliseconds: 400));
    expect((await notes()).single.audioMs, 300000);
    expect(audio.recordingTo, isNull);
    expect(find.text('已录满 5 分钟，自动保存'), findsOneWidget);
  });

  testWidgets('不给麦克风权限：提示去系统设置打开，不留笔记', (tester) async {
    audio.allowMic = false;
    await openRecorder(tester);
    await tester.tap(find.text('继续'));
    await step(tester, const Duration(milliseconds: 300));
    expect(find.textContaining('没有麦克风权限'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await settle(tester);
    expect(await notes(), isEmpty);
  });
}
