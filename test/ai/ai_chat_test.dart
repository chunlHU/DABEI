import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/app/tablet.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/providers.dart';
import 'package:dabeidushu/data/resource_kind.dart';
import 'package:dabeidushu/features/ai/ai_chat_sheet.dart';
import 'package:dabeidushu/features/ai/ai_client.dart';
import 'package:dabeidushu/features/ai/ai_config.dart';
import 'package:dabeidushu/features/ai/ai_data.dart';
import 'package:dabeidushu/features/ai/ai_dock.dart';
import 'package:dabeidushu/features/ai/ai_entries.dart';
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

  // 发送前的同意（见下面单独的测试）：其他测试默认已经同意过这两家
  const agreedBoth = 'api.deepseek.com\napi.moonshot.cn';
  setUp(() async {
    app = TestApp();
    log = FakeAiLog();
    final repo = BookRepository(app.db, app.paths);
    await repo.setSetting(aiChatConsentBookKey, agreedBoth);
    await repo.setSetting(aiChatConsentShelfKey, agreedBoth);
  });
  tearDown(() async {
    AiChatPanel.debugClient = null;
    await app.close();
  });

  File configFile() => File(p.join(aiDir(app.paths), 'config.json'));

  void configure([AiSettings? s]) {
    configFile()
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode((s ?? fakeAiSettings()).toJson()));
  }

  AiSettings savedSettings() => AiSettings.fromJson(
    (jsonDecode(configFile().readAsStringSync()) as Map).cast(),
  );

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

  Future<void> pumpChat(
    WidgetTester tester,
    AiChatRequest r, {
    String? quote,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAiChat(context, r, quote: quote),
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
    // 教程和权限说明默认折叠，点标题展开
    expect(find.textContaining('你填写的接口地址'), findsNothing);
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
    await tester.ensureVisible(find.text(S.aiPrivacyTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.aiPrivacyTitle));
    await tester.pumpAndSettle();
    expect(find.textContaining('你填写的接口地址'), findsOneWidget);
  });

  test('对话列表：最近聊过的在前，空的不算；书房助手默认接着上次那段', () {
    final store = AiChatStore(app.paths);
    expect(AiChatStore.isShelfScope(store.latestShelfScope()), isTrue);
    const q = [AiMessage('user', '推荐一本'), AiMessage('assistant', '好')];
    store
      ..save('shelf_1', q)
      ..save('shelf_2', const [AiMessage('user', '第二段')])
      ..save(AiChatStore.bookScope('b1'), q)
      ..save('shelf_3', const []);
    void touch(String scope, int minutes) =>
        File(p.join(store.dir, '$scope.json'))
            .setLastModifiedSync(DateTime(2026, 1, 1, 0, minutes));
    touch('shelf_1', 3);
    touch('shelf_2', 1);
    touch('book_b1', 2);
    final list = store.sessions();
    expect(list.map((x) => x.scope), ['shelf_1', 'book_b1', 'shelf_2']);
    expect(list.first.firstQuestion, '推荐一本');
    expect(list[1].bookId, 'b1');
    expect(store.latestShelfScope(), 'shelf_1');
  });

  testWidgets('书架上的 AI 小圆按钮：打开上次的对话，可以开新对话、切换到书的对话', (tester) async {
    configure();
    AiChatPanel.debugClient = (c) => FakeAiClient(c, log, reply: const ['好的']);
    await app.addBook('a', '三体');
    final store = AiChatStore(app.paths)
      ..save('shelf_1', const [
        AiMessage('user', '上次的问题'),
        AiMessage('assistant', '上次的回答'),
      ])
      ..save(AiChatStore.bookScope('a'), const [
        AiMessage('user', '书里的问题'),
        AiMessage('assistant', '书里的回答'),
      ]);
    File(p.join(store.dir, 'book_a.json')).setLastModifiedSync(DateTime(2026));
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: const MaterialApp(
          home: Scaffold(body: SizedBox(), floatingActionButton: AiFab()),
        ),
      ),
    );
    await tester.tap(find.byType(AiFab));
    await tester.pumpAndSettle();
    expect(find.text('上次的问题'), findsOneWidget);
    // 不再显示"提问时会把相关内容发给……"
    expect(find.textContaining('api.deepseek.com'), findsNothing);

    // 新对话（在切换对话的菜单里）：旧的留着
    await tester.tap(find.byTooltip(S.aiSwitchChat));
    await waitFor(
      tester,
      () async => find.text(S.aiNewChat).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.aiNewChat));
    await tester.pumpAndSettle();
    expect(find.text('上次的问题'), findsNothing);
    await tester.tap(find.text(S.aiShelfQuick.first));
    // 书房助手的资料要从数据库里取（真的异步）
    await waitFor(tester, () async => log.systems.isNotEmpty);
    await tester.pumpAndSettle();
    final shelf = [
      for (final x in store.sessions())
        if (x.isShelf) x.scope,
    ];
    expect(shelf, hasLength(2));
    expect(store.load('shelf_1'), hasLength(2));

    // 切换：大备读书的两段对话和《三体》
    await tester.tap(find.byTooltip(S.aiSwitchChat));
    await waitFor(
      tester,
      () async => find.text(S.aiChatsShelf).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text(S.aiChatsShelf), findsOneWidget);
    expect(find.text(S.aiChatsBooks), findsOneWidget);
    expect(find.text(S.aiShelfQuickPrompts.first), findsWidgets);
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, '上次的问题'),
    );
    await tester.pumpAndSettle();
    expect(find.text('上次的回答'), findsOneWidget);
    await tester.tap(find.byTooltip(S.aiSwitchChat));
    await waitFor(
      tester,
      () async => find.text(S.aiChatsShelf).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, '《三体》'));
    await tester.pumpAndSettle();
    // 不在这本书的阅读页里：只能看记录，底下是"打开这本书接着问"
    expect(find.text('书里的回答'), findsOneWidget);
    expect(find.text(S.aiOpenBookToAsk), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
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
    // 用量：假的客户端不报用量，按字数估算
    final u = savedSettings().active.usage;
    expect(u.requests, 2);
    expect(u.estimated, isTrue);
    expect(u.input, greaterThan(0));
    expect(u.output, greaterThan(0));
  });

  testWidgets('第一次发给某个服务商前先问：不同意什么都不发、问题和引用留着；同意后记住，换服务商再问；书和书房分开问', (
    tester,
  ) async {
    final repo = BookRepository(app.db, app.paths);
    await repo.deleteSetting(aiChatConsentBookKey);
    await repo.deleteSetting(aiChatConsentShelfKey);
    const kimi = AiConfig(
      id: 'm2',
      preset: 'kimi',
      baseUrl: 'https://api.moonshot.cn/v1',
      model: 'moonshot-v1-32k',
      apiKey: 'sk-kimi',
    );
    configure(const AiSettings(models: [fakeAiConfig, kimi], defaultId: 'm1'));
    AiChatPanel.debugClient = (c) => FakeAiClient(c, log);
    await pumpChat(tester, request(), quote: '一段引用');

    Future<void> ask(String q) async {
      await tester.enterText(find.byType(TextField), q);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
    }

    // 不同意：没发，问题和引用都还在
    await ask('第一个问题');
    expect(find.text(S.aiChatConsentTitle), findsOneWidget);
    expect(
      find.textContaining('api.deepseek.com'),
      findsOneWidget,
      reason: '说清楚发给谁',
    );
    expect(find.textContaining(S.aiIncludeNotes), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(log.systems, isEmpty);
    expect(find.text('第一个问题'), findsOneWidget);
    expect(find.text('一段引用'), findsOneWidget);
    expect(AiChatStore(app.paths).load(AiChatStore.shelfScope), isEmpty);

    // 同意：发出去，记下这家
    await ask('第一个问题');
    await tester.tap(find.text(S.aiChatConsentOk));
    await tester.pumpAndSettle();
    expect(log.messages.single.last.content, '「一段引用」\n第一个问题');
    expect(await repo.getSetting(aiChatConsentShelfKey), 'api.deepseek.com');

    // 同一家不再问
    await ask('第二个问题');
    expect(find.text(S.aiChatConsentTitle), findsNothing);
    expect(log.messages, hasLength(2));

    // 换了服务商再问；同意后两家都记着
    await tester.tap(find.text('deepseek-chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('moonshot-v1-32k').last);
    await tester.pumpAndSettle();
    await ask('第三个问题');
    expect(find.textContaining('api.moonshot.cn'), findsOneWidget);
    await tester.tap(find.text(S.aiChatConsentOk));
    await tester.pumpAndSettle();
    expect(log.messages, hasLength(3));
    expect(
      await repo.getSetting(aiChatConsentShelfKey),
      'api.deepseek.com\napi.moonshot.cn',
    );
    // 书的问答还没同意过：书房助手的同意不算数
    expect(await repo.getSetting(aiChatConsentBookKey), isNull);
  });

  testWidgets('书的问答单独问一次，说明里写的是书的内容', (tester) async {
    await BookRepository(app.db, app.paths).deleteSetting(aiChatConsentBookKey);
    configure();
    AiChatPanel.debugClient = (c) => FakeAiClient(c, log);
    await pumpChat(
      tester,
      AiChatRequest(
        scope: AiChatStore.bookScope('b1'),
        title: '问这本书',
        emptyHint: '',
        quick: const ['讲了什么'],
        quickPrompts: const ['这本书讲了什么'],
        system: (q) async => '书：$q',
        bookId: 'b1',
      ),
    );
    await tester.tap(find.text('讲了什么'));
    await tester.pumpAndSettle();
    expect(find.text(S.aiChatConsentBook('api.deepseek.com')), findsOneWidget);
    await tester.tap(find.text(S.aiChatConsentOk));
    await tester.pumpAndSettle();
    expect(log.systems.single, '书：这本书讲了什么');
  });

  testWidgets('选中文字问 AI：引用放在输入框上面，随下一个问题一起发出，发完清掉；可以不带', (tester) async {
    configure();
    AiChatPanel.debugClient = (c) => FakeAiClient(c, log, reply: const ['好']);
    await pumpChat(tester, request(), quote: '  给岁月以文明，而不是给文明以岁月  ');
    expect(find.text('给岁月以文明，而不是给文明以岁月'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '这句什么意思');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(log.messages.last.last.content, '「给岁月以文明，而不是给文明以岁月」\n这句什么意思');
    expect(log.systems.last, '资料：「给岁月以文明，而不是给文明以岁月」\n这句什么意思');
    expect(find.byTooltip(S.aiRemoveQuote), findsNothing, reason: '发完清掉');
    await tester.enterText(find.byType(TextField), '还有呢');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(log.messages.last.last.content, '还有呢');

    // 不带这段引用
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await pumpChat(tester, request(), quote: '一段话');
    await tester.tap(find.byTooltip(S.aiRemoveQuote));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '随便问问');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(log.messages.last.last.content, '随便问问');
  });

  testWidgets('存了两个模型：聊天窗口顶上点一下就能换，换的是默认模型', (tester) async {
    const kimi = AiConfig(
      id: 'm2',
      preset: 'kimi',
      baseUrl: 'https://api.moonshot.cn/v1',
      model: 'moonshot-v1-32k',
      apiKey: 'sk-kimi',
    );
    configure(const AiSettings(models: [fakeAiConfig, kimi], defaultId: 'm1'));
    final used = <String>[];
    AiChatPanel.debugClient = (c) {
      used.add(c.model);
      return FakeAiClient(c, log);
    };
    await pumpChat(tester, request());
    // 顶上只写模型名（短）
    expect(find.text('deepseek-chat'), findsOneWidget);
    await tester.tap(find.text('deepseek-chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('moonshot-v1-32k').last);
    await tester.pumpAndSettle();
    expect(find.text('moonshot-v1-32k'), findsOneWidget);
    expect(savedSettings().defaultId, 'm2');
    await tester.tap(find.text(S.aiShelfQuick.first));
    await tester.pumpAndSettle();
    expect(used, ['moonshot-v1-32k']);
    expect(savedSettings().byId('m2')!.usage.requests, 1);
    expect(savedSettings().byId('m1')!.usage.requests, 0);
  });

  testWidgets('平板停靠的对话框：只存了一个模型也能换成同一服务商的其他模型，还能去管理模型', (tester) async {
    configure();
    debugTabletLayout = true;
    addTearDown(() => debugTabletLayout = false);
    tester.view.physicalSize = const Size(2400, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await app.pump(tester);
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(aiDockProvider.notifier)
        .open(request());
    await tester.pumpAndSettle();
    await tester.tap(find.text('deepseek-chat'));
    await tester.pumpAndSettle();
    expect(find.text(S.aiManageModels), findsOneWidget);
    await tester.tap(find.text('deepseek-reasoner'));
    await tester.pumpAndSettle();
    expect(find.text('deepseek-reasoner'), findsOneWidget);
    expect(savedSettings().models.single.model, 'deepseek-reasoner');

    await tester.tap(find.text('deepseek-reasoner'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.aiManageModels));
    await tester.pumpAndSettle();
    expect(find.byType(AiSettingsPage), findsOneWidget);
    await app.unmount(tester);
  });

  testWidgets('设置页：添加模型（选服务商自动填地址，点选模型，测试连接，保存），列表里设默认、看用量、删除', (tester) async {
    final fetched = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          home: AiSettingsPage(
            client: (c) => FakeAiClient(
              c,
              log,
              models: const ['claude-haiku-5-5', 'claude-opus-5-5', 'x-new'],
              onList: () => fetched.add(c.apiKey),
            ),
          ),
        ),
      ),
    );
    expect(find.text(S.aiNoModels), findsOneWidget);
    await tester.tap(find.text(S.aiAddModel));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claude'));
    await tester.pump();
    // 接口地址自动填好、收起来；点选常用模型
    expect(find.text(S.aiUrlAuto('https://api.anthropic.com')), findsOneWidget);
    expect(find.widgetWithText(TextField, S.aiBaseUrl), findsNothing);
    await tester.tap(find.text('claude-sonnet-5-5'));
    await tester.pump();
    // 没有 Key 时不去拿模型清单
    await tester.tap(find.text(S.aiFetchModels));
    await tester.pump();
    expect(find.text(S.aiFetchNeedKey), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, S.aiKey), 'sk-ant-1');
    await tester.tap(find.text(S.aiFetchModels));
    await tester.pumpAndSettle();
    expect(fetched, ['sk-ant-1']);
    await tester.tap(find.text('x-new'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'x-new'), findsOneWidget);
    await tester.tap(find.text(S.aiTest));
    await tester.pumpAndSettle();
    expect(find.text(S.aiTestOk('好的。')), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, S.aiSave));
    await tester.pumpAndSettle();
    var saved = savedSettings();
    expect(saved.models, hasLength(1));
    expect(saved.active.api, AiApi.anthropic);
    expect(saved.active.model, 'x-new');
    expect(saved.active.apiKey, 'sk-ant-1');
    expect(saved.active.ready, isTrue);
    expect(find.text('Claude · x-new'), findsOneWidget);
    expect(find.text(S.aiDefault), findsOneWidget);

    // 再加一个"其他"：要自己填地址，有说明
    await tester.tap(find.text(S.aiAddModel));
    await tester.pumpAndSettle();
    await tester.tap(find.text('其他'));
    await tester.pump();
    expect(find.text(S.aiCustomUrlHint), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, S.aiBaseUrl),
      'https://llm.example.com/v1',
    );
    await tester.enterText(
      find.widgetWithText(TextField, S.aiModel),
      'my-model',
    );
    await tester.tap(
      find.descendant(of: find.byType(AppBar), matching: find.text(S.aiSave)),
    );
    await tester.pumpAndSettle();
    saved = savedSettings();
    expect(saved.models, hasLength(2));
    expect(saved.active.label, 'llm.example.com · my-model', reason: '新加的设为默认');
    // 点第一个设回默认；用量显示
    await tester.tap(find.text('Claude · x-new'));
    await tester.pumpAndSettle();
    expect(savedSettings().active.model, 'x-new');
    expect(find.text(S.aiNoUsage), findsNWidgets(2));
    // 删除
    await tester.tap(find.byIcon(Icons.more_vert_rounded).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.aiDelete));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, S.aiDelete));
    await tester.pumpAndSettle();
    expect(savedSettings().models.map((m) => m.model), ['x-new']);
  });

  test('旧版只存一个模型的设置文件：读成一个默认模型；没填好的不留', () {
    final old = AiSettings.fromJson({
      'preset': 'kimi',
      'api': 'openai',
      'baseUrl': 'https://api.moonshot.cn/v1',
      'model': 'moonshot-v1-32k',
      'apiKey': 'sk-old',
      'includeNotes': false,
    });
    expect(old.models, hasLength(1));
    expect(old.active.apiKey, 'sk-old');
    expect(old.includeNotes, isFalse);
    expect(
      AiSettings.fromJson({'preset': 'deepseek', 'apiKey': ''}).models,
      isEmpty,
    );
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

  testWidgets('文献默认不防剧透：当前页之后的内容也带上', (tester) async {
    configure();
    AiChatPanel.debugClient = (c) => FakeAiClient(c, log);
    await app.addBook('b1', '青石镇旧事', author: '林远');
    await tester.runAsync(
      () => app.db.customStatement("UPDATE books SET kind = 'paper'"),
    );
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
    await tester.tap(find.text(S.aiBookQuick.first));
    // 往后一章章读到书尾，测试里每读一章要等一轮真实 IO；CI 机器慢，多给些轮数
    await waitFor(tester, () async => log.systems.isNotEmpty, rounds: 1500);
    await tester.pumpAndSettle();
    final system = log.systems.single;
    expect(system, contains('片刻之后，白露推开了北境的旧书'));
    expect(system, contains('第五章 夜雨'));
    expect(system, isNot(contains('不要透露用户还没读到的情节')));
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  test('防剧透设置：默认只对书籍开；按资源类型存取，旧设置文件没有这一项时用默认', () {
    expect(const AiSettings().guardsSpoilers(ResourceKind.book), isTrue);
    expect(const AiSettings().guardsSpoilers(ResourceKind.paper), isFalse);
    final s = const AiSettings().copyWith(spoilerGuard: {'paper'});
    final back = AiSettings.fromJson(
      (jsonDecode(jsonEncode(s.toJson())) as Map).cast(),
    );
    expect(back.spoilerGuard, {'paper'});
    expect(AiSettings.fromJson({'models': []}).spoilerGuard, {'book'});
  });
}
