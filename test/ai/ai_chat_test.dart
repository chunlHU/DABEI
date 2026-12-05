import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/providers.dart';
import 'package:dabeidushu/features/ai/ai_chat_sheet.dart';
import 'package:dabeidushu/features/ai/ai_client.dart';
import 'package:dabeidushu/features/ai/ai_config.dart';
import 'package:dabeidushu/features/ai/ai_data.dart';
import 'package:dabeidushu/features/ai/ai_settings_page.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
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
  late FakeAiLog log;

  setUp(() {
    app = TestApp();
    log = FakeAiLog();
  });
  tearDown(() async {
    AiChatPanel.debugClient = null;
    await app.close();
  });

  void configure([AiConfig c = fakeAiConfig]) {
    File(p.join(aiDir(app.paths), 'config.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(c.toJson()));
  }

  test('聊天记录：每份单独存，最多留 200 条，可以清空', () {
    final store = AiChatStore(app.paths);
    final scope = AiChatStore.bookScope('b/1');
    store.save(scope, [
      for (var i = 0; i < 205; i++)
        AiMessage(i.isEven ? 'user' : 'assistant', '$i'),
    ]);
    final back = store.load(scope);
    expect(back, hasLength(AiChatStore.maxMessages));
    expect(back.last.content, '204');
    expect(store.load(AiChatStore.shelfScope), isEmpty);
    store.clear(scope);
    expect(store.load(scope), isEmpty);
  });

  test('书房助手的资料：书、标签、笔记、阅读时长；关掉笔记全文时不带内容', () async {
    await app.addBook('a', '三体', author: '刘慈欣', percent: 0.5);
    await NoteRepository(app.db, app.paths).add(
      bookId: 'a',
      kind: NoteKind.text,
      anchor: const NoteAnchor(
        start: ParaPosition(0),
        end: ParaPosition(0, 0, 4),
      ),
      quote: '给岁月以文明',
      body: '很喜欢',
    );
    final c = ProviderContainer(overrides: app.overrides);
    addTearDown(c.dispose);
    final shelf = await c.read(bookRepositoryProvider).watchShelf().first;
    final full = await loadShelfAskInfo(app.db, shelf, includeNotes: true);
    expect(full.books.single.title, '三体');
    expect(full.books.single.notes, 1);
    expect(full.notes.single.body, '很喜欢');
    final hidden = await loadShelfAskInfo(app.db, shelf, includeNotes: false);
    expect(hidden.notes.single.body, isNull);
    expect(hidden.notes.single.quote, isNull);
    expect(hidden.notes.single.book, '三体');
  });

  Future<void> pumpChat(WidgetTester tester, AiChatRequest r) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAiChat(context, r),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  AiChatRequest request() => AiChatRequest(
    scope: AiChatStore.shelfScope,
    title: S.aiShelfTitle,
    emptyHint: S.aiShelfEmpty,
    quick: S.aiShelfQuick,
    quickPrompts: S.aiShelfQuickPrompts,
    system: (q) async => '资料：$q',
  );

  testWidgets('没设置时提示去设置；设置页有教程和权限说明', (tester) async {
    await pumpChat(tester, request());
    expect(find.text(S.aiNotSet), findsOneWidget);
    await tester.tap(find.text(S.aiGoSettings));
    await tester.pumpAndSettle();
    expect(find.text(S.aiGuideTitle), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(S.aiPrivacyTitle),
      300,
      scrollable: find
          .descendant(
            of: find.byType(AiSettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.textContaining('api.deepseek.com'), findsWidgets);
  });

  testWidgets('点快捷提问：逐段显示回答，记录存下来，下次接着问时带上之前的对话', (tester) async {
    configure();
    AiChatPanel.debugClient = (c) =>
        FakeAiClient(c, log, reply: const ['**主题**：', '\n- 科幻', '\n- 历史']);
    await pumpChat(tester, request());
    // 占屏幕约 3/4
    final h = tester.getSize(find.byType(AiChatPanel)).height;
    expect(
      h,
      closeTo(
        tester.view.physicalSize.height / tester.view.devicePixelRatio * 0.75,
        2,
      ),
    );

    await tester.tap(find.text(S.aiShelfQuick.first));
    await tester.pumpAndSettle();
    expect(log.systems.single, '资料：${S.aiShelfQuickPrompts.first}');
    expect(find.textContaining('• 科幻', findRichText: true), findsOneWidget);
    final saved = AiChatStore(app.paths).load(AiChatStore.shelfScope);
    expect(saved.map((m) => m.role), ['user', 'assistant']);

    await tester.enterText(find.byType(TextField), '再说说历史');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(log.messages.last.map((m) => m.content), [
      S.aiShelfQuickPrompts.first,
      '**主题**：\n- 科幻\n- 历史',
      '再说说历史',
    ]);
  });

  testWidgets('设置页：选服务商自动填地址和模型，测试连接，保存后 Key 只在本机文件里', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          home: AiSettingsPage(client: (c) => FakeAiClient(c, log)),
        ),
      ),
    );
    await tester.tap(find.text('Claude'));
    await tester.pump();
    expect(find.text('https://api.anthropic.com'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, S.aiKey), 'sk-ant-1');
    await tester.tap(find.text(S.aiTest));
    await tester.pumpAndSettle();
    expect(find.text(S.aiTestOk('好的。')), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, S.aiSave));
    await tester.pumpAndSettle();
    final saved = AiConfig.fromJson(
      (jsonDecode(
        File(p.join(aiDir(app.paths), 'config.json')).readAsStringSync(),
      ) as Map).cast(),
    );
    expect(saved.api, AiApi.anthropic);
    expect(saved.apiKey, 'sk-ant-1');
    expect(saved.ready, isTrue);
  });

  testWidgets('阅读中提问：只带上读到当前页为止的内容（不剧透）', (tester) async {
    configure();
    AiChatPanel.debugClient = (c) => FakeAiClient(c, log);
    await app.addBook('b1', '青石镇旧事', author: '林远');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final book = await app.db.select(app.db.books).getSingle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(home: TxtReaderView(book: book)),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip(S.aiAskBook));
    await tester.pumpAndSettle();
    expect(find.text('《青石镇旧事》', findRichText: true), findsNothing);
    expect(find.textContaining('《青石镇旧事》'), findsWidgets);
    await tester.tap(find.text(S.aiBookQuick.first));
    await waitFor(tester, () async => log.systems.isNotEmpty);
    await tester.pumpAndSettle();
    final system = log.systems.single;
    expect(system, contains('《青石镇旧事》，作者：林远'));
    expect(system, contains('片刻之后，白露推开了北境的旧书'));
    expect(system, isNot(contains('第二章')));
    expect(system, isNot(contains('第五章 夜雨')));
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });
}
