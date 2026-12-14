import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/line_icons.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/providers.dart';
import 'ai_client.dart';
import 'ai_config.dart';
import 'ai_data.dart';
import 'ai_dock.dart';
import 'ai_entries.dart';
import 'ai_settings_page.dart';

/// 问答第一次发给某个服务商前问过、同意了的服务商（存本机，一行一个）。
/// 书的问答和书房助手发的东西不一样（书房助手带书架和笔记），分开问。
const aiChatConsentBookKey = 'ai.chatConsent.book';
const aiChatConsentShelfKey = 'ai.chatConsent.shelf';

/// 第一次把内容发给某个服务商前，说清楚发什么、发给谁，用户同意了才发：
/// 用户自己填的服务商也是第三方，App Store 审核规则 5.1.2(i) 要求先取得同意。
/// 同意过的服务商记下来，以后不再问；换了服务商再问一次。
Future<bool> confirmAiChatSend(
  BuildContext context,
  BookRepository repo,
  AiConfig config, {
  required bool shelf,
}) async {
  final key = shelf ? aiChatConsentShelfKey : aiChatConsentBookKey;
  final who = config.host.isEmpty ? config.label : config.host;
  final agreed = (await repo.getSetting(key) ?? '')
      .split('\n')
      .where((l) => l.isNotEmpty)
      .toList();
  if (agreed.contains(who)) return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(S.aiChatConsentTitle),
      content: Text(
        shelf ? S.aiChatConsentShelf(who) : S.aiChatConsentBook(who),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(S.aiChatConsentOk),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  await repo.setSetting(key, [...agreed, who].join('\n'));
  return true;
}

/// 打开一个聊天窗口要的东西
class AiChatRequest {
  const AiChatRequest({
    required this.scope,
    required this.title,
    required this.emptyHint,
    required this.quick,
    required this.quickPrompts,
    required this.system,
    this.subtitle,
    this.bookId,
  });

  /// 不在这本书的阅读页里时，书的对话只能看记录（要读到的内容得在阅读页里取）：
  /// 输入框换成"打开这本书接着问"
  const AiChatRequest.bookHistory({
    required this.scope,
    required String bookTitle,
    required String this.bookId,
  }) : title = '',
       subtitle = '《$bookTitle》',
       emptyHint = '',
       quick = const [],
       quickPrompts = const [],
       system = null;

  /// 聊天记录存在哪一份里（[AiChatStore.bookScope] / [AiChatStore.shelfScope]）
  final String scope;
  final String title;
  final String? subtitle;
  final String emptyHint;

  /// 快捷提问：按钮上的字、实际发出的问题
  final List<String> quick;
  final List<String> quickPrompts;

  /// 按这次的问题准备系统提示（书的已读内容、书架资料）；只能看记录时为 null
  final Future<String> Function(String question)? system;

  /// 书的对话：哪本书
  final String? bookId;

  bool get isShelf => AiChatStore.isShelfScope(scope);
}

/// 底部弹出的聊天窗口，占屏幕约 3/4（不盖住整屏，上面还能看到书页 / 页面）。
/// [book] 是正在读的这本书的对话（在阅读页里打开时）：切换到别的对话后还能切回来接着问。
/// 平板上不弹出，停靠在侧栏旁边或页面右边（[AiDockPane]），开着也能接着翻页面。
///
/// [toggle]：点的是 AI 按键（书架上的小圆按钮、阅读页菜单里的"问这本书"）：
/// 平板上对话框已经开着时再点一下就关掉
///
/// [quote]：阅读时选中文字点了"问 AI"：这段文字作为引用放在输入框上面，随下一个问题一起发出
Future<void> showAiChat(
  BuildContext context,
  AiChatRequest request, {
  AiChatRequest? book,
  bool toggle = false,
  String? quote,
}) {
  hideToast();
  if (isTabletLayout(context)) {
    final c = ProviderScope.containerOf(context, listen: false);
    final dock = c.read(aiDockProvider.notifier);
    if (toggle && c.read(aiDockProvider) != null) {
      dock.close();
    } else {
      dock.open(request, book: book, quote: quote);
    }
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AiChatPanel(request: request, book: book, quote: quote),
  );
}

class AiChatPanel extends ConsumerStatefulWidget {
  const AiChatPanel({
    super.key,
    required this.request,
    this.book,
    this.client,
    this.onClose,
    this.quote,
  });

  final AiChatRequest request;
  final AiChatRequest? book;

  /// 带进来的引用（选中的原文），见 [showAiChat]
  final String? quote;

  /// 停靠在平板侧边时关掉对话框（不为 null 就是停靠的样子：占满一栏的高，右上角有关闭按键）
  final VoidCallback? onClose;

  /// 在书架等处点了"打开这本书接着问"：阅读页打开这本书后自动弹出它的聊天窗口
  static String? pendingBookAsk;

  /// 测试里换成假的
  final AiClient Function(AiConfig config)? client;

  /// 测试里换掉从阅读页、"我的"页打开的聊天窗口用的客户端
  static AiClient Function(AiConfig config)? debugClient;

  @override
  ConsumerState<AiChatPanel> createState() => _AiChatPanelState();
}

class _AiChatPanelState extends ConsumerState<AiChatPanel> {
  late final AiChatStore _store = AiChatStore(ref.read(appPathsProvider));
  late AiChatRequest _request = widget.request;
  late List<AiMessage> _messages = _store.load(_request.scope);
  final _input = TextEditingController();
  final _scroll = ScrollController();
  StreamSubscription<String>? _sub;

  /// 还没发出去的引用：发下一个问题时放在问题前面一起发，发完就清掉
  late String? _quote = _clipQuote(widget.quote);

  /// 引用太长时只带前面一段（选了一大段时不至于把一次的字数都占了）
  static const quoteChars = 600;

  static String? _clipQuote(String? q) {
    final t = q?.trim() ?? '';
    if (t.isEmpty) return null;
    return t.length > quoteChars ? '${t.substring(0, quoteChars)}…' : t;
  }

  /// 带引用的问题：发给模型、存进记录的都是这一条（回头看记录时知道问的是哪段）
  static String withQuote(String? quote, String question) =>
      quote == null ? question : '「$quote」\n$question';

  /// 正在回答的这一次：用哪个模型、发出去多少字（服务商没报用量时按字数估算）
  AiClient? _client;
  String _modelId = '';
  int _sentChars = 0;

  /// 正在生成的回答
  String? _streaming;
  bool _preparing = false;
  String? _error;

  bool get _busy => _preparing || _streaming != null;

  /// 正在问用户同不同意发送（对话框开着时再点快捷提问不重复弹）
  bool _asking = false;

  /// 一次最多带上多少条之前的对话（太多了费钱，也容易超出模型的上下文）
  static const historyMessages = 12;
  static const historyChars = 8000;

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  List<AiMessage> _history() {
    final out = <AiMessage>[];
    var chars = 0;
    for (var i = _messages.length - 1; i >= 0; i--) {
      final m = _messages[i];
      if (out.length >= historyMessages ||
          (out.isNotEmpty && chars + m.content.length > historyChars)) {
        break;
      }
      chars += m.content.length;
      out.insert(0, m);
    }
    // 第一条要是用户的问题（两家接口都要求）
    while (out.isNotEmpty && !out.first.fromUser) {
      out.removeAt(0);
    }
    return out;
  }

  Future<void> _send(String question) async {
    if (question.trim().isEmpty || _busy || _asking) return;
    final config = ref.read(aiConfigProvider);
    _asking = true;
    final bool ok;
    try {
      ok = await confirmAiChatSend(
        context,
        ref.read(bookRepositoryProvider),
        config,
        shelf: _request.isShelf,
      );
    } finally {
      _asking = false;
    }
    // 不同意就什么都不发，输入框里的字和引用留着
    if (!ok || !mounted) return;
    final q = withQuote(_quote, question.trim());
    _input.clear();
    setState(() {
      _quote = null;
      _messages = [..._messages, AiMessage('user', q)];
      _preparing = true;
      _error = null;
    });
    _store.save(_request.scope, _messages);
    _toEnd();
    String system;
    try {
      system = await _request.system!(q);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _preparing = false;
        _error = '$e';
      });
      return;
    }
    if (!mounted) return;
    final client = (widget.client ?? AiChatPanel.debugClient ?? AiClient.new)(
      config,
    );
    final history = _history();
    _client = client;
    _modelId = config.id;
    _sentChars =
        system.length + history.fold(0, (n, m) => n + m.content.length);
    final buf = StringBuffer();
    setState(() {
      _preparing = false;
      _streaming = '';
    });
    _sub = client
        .chat(system: system, messages: history)
        .listen(
          (t) {
            buf.write(t);
            if (!mounted) return;
            setState(() => _streaming = buf.toString());
            _toEnd();
          },
          onError: (Object e) {
            _record(buf.length);
            if (!mounted) return;
            setState(() {
              if (buf.isNotEmpty) {
                _messages = [..._messages, AiMessage('assistant', '$buf')];
                _store.save(_request.scope, _messages);
              }
              _streaming = null;
              _error = e is AiError ? e.message : '$e';
            });
            _toEnd();
          },
          onDone: () {
            _record(buf.length);
            if (!mounted) return;
            _finish(buf.toString());
          },
          cancelOnError: true,
        );
  }

  void _finish(String text) {
    setState(() {
      if (text.trim().isNotEmpty) {
        _messages = [..._messages, AiMessage('assistant', text.trim())];
        _store.save(_request.scope, _messages);
      }
      _streaming = null;
      _sub = null;
    });
  }

  /// 记下这一次的用量（服务商报告的；没报告时按字数估算，约 0.7 个 token 一个字）
  void _record(int answerChars) {
    final client = _client;
    if (client == null) return;
    _client = null;
    final u =
        client.usage ??
        AiUsage(
          requests: 1,
          input: (_sentChars * tokensPerChar).round(),
          output: (answerChars * tokensPerChar).round(),
          estimated: true,
        );
    ref.read(aiSettingsProvider.notifier).addUsage(_modelId, u);
  }

  static const tokensPerChar = 0.7;

  Future<void> _stop() async {
    final partial = _streaming ?? '';
    await _sub?.cancel();
    _record(partial.length);
    if (!mounted) return;
    _finish(partial.isEmpty ? '' : '$partial\n${S.aiStopped}');
  }

  void _retry() {
    // 最后一个问题没有得到回答：拿掉再问一次
    final last = _messages.lastOrNull;
    if (last == null || !last.fromUser) return;
    setState(() => _messages = _messages.sublist(0, _messages.length - 1));
    unawaited(_send(last.content));
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(S.aiClearConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.aiClear),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _sub?.cancel();
    _store.clear(_request.scope);
    setState(() {
      _messages = const [];
      _streaming = null;
      _error = null;
    });
  }

  bool get _docked => widget.onClose != null;

  /// AI 设置页在整个页面那里打开（停靠的对话框只有一栏宽，放设置页太窄）
  void _openSettings() => unawaited(
    ((_docked ? rootNavigatorKey.currentState : null) ?? Navigator.of(context))
        .push(MaterialPageRoute<void>(builder: (_) => const AiSettingsPage())),
  );

  /// 换到另一段对话
  void _switchTo(AiChatRequest r) {
    if (_busy) return;
    setState(() {
      _request = r;
      _messages = _store.load(r.scope);
      _error = null;
      _streaming = null;
    });
    _input.clear();
    _toEnd();
  }

  /// 开一段新的大备读书对话（旧的留着，可以切回去）
  void _newShelfChat() =>
      _switchTo(shelfChatRequest(ref, AiChatStore.newShelfScope()));

  /// 左上角的切换：大备读书的几段对话（含"新对话"）、各本书的对话
  Future<void> _pickChat(BuildContext anchor) async {
    final sessions = _store.sessions();
    final shelf = [
      for (final x in sessions)
        if (x.isShelf) x,
    ].take(8).toList();
    final bookIds = <String>[
      ?widget.book?.bookId,
      for (final x in sessions)
        if (x.bookId case final id? when id != widget.book?.bookId) id,
    ].take(9).toList();
    final db = ref.read(appDatabaseProvider);
    final rows = await (db.select(
      db.books,
    )..where((b) => b.id.isIn(bookIds))).get();
    if (!mounted || !anchor.mounted) return;
    final titles = {for (final b in rows) b.id: b.title};
    final box = anchor.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height), ancestor: overlay);
    final pal = context.palette;
    PopupMenuEntry<String> head(String t) => PopupMenuItem<String>(
      enabled: false,
      height: 32,
      child: Text(
        t,
        style: TextStyle(
          fontSize: 12,
          color: pal.inkFaint,
          fontWeight: AppWeights.semibold,
        ),
      ),
    );
    PopupMenuEntry<String> item(String value, String text, {String? sub}) =>
        CheckedPopupMenuItem<String>(
          value: value,
          checked: value == _request.scope,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (sub != null)
                Text(
                  sub,
                  style: TextStyle(fontSize: 11.5, color: pal.inkFaint),
                ),
            ],
          ),
        );
    const newChat = '\u0000new';
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        at.dx,
        at.dy,
        overlay.size.width - at.dx,
        0,
      ),
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 300),
      items: [
        head(S.aiChatsShelf),
        PopupMenuItem<String>(
          value: newChat,
          child: Row(
            children: [
              Icon(Icons.add_comment_outlined, size: 18, color: pal.accent),
              const SizedBox(width: 10),
              Text(S.aiNewChat, style: TextStyle(color: pal.accent)),
            ],
          ),
        ),
        for (final x in shelf)
          item(
            x.scope,
            x.firstQuestion.replaceAll('\n', ' '),
            sub: S.aiChatTime(x.updated),
          ),
        if (bookIds.any(titles.containsKey)) ...[
          const PopupMenuDivider(),
          head(S.aiChatsBooks),
          for (final id in bookIds)
            if (titles[id] case final t?)
              item(AiChatStore.bookScope(id), '《$t》'),
        ],
      ],
    );
    if (picked == null || !mounted) return;
    if (picked == newChat) return _newShelfChat();
    if (picked == _request.scope) return;
    if (AiChatStore.isShelfScope(picked)) {
      return _switchTo(shelfChatRequest(ref, picked));
    }
    final id = AiChatStore.bookIdOf(picked)!;
    final live = widget.book;
    _switchTo(
      live != null && live.bookId == id
          ? live
          : AiChatRequest.bookHistory(
              scope: picked,
              bookTitle: titles[id] ?? '',
              bookId: id,
            ),
    );
  }

  /// 不在这本书的阅读页里：打开这本书，打开后自动弹出它的聊天窗口
  void _openBook() {
    final id = _request.bookId;
    if (id == null) return;
    AiChatPanel.pendingBookAsk = id;
    if (_docked) {
      // 停靠的对话框在页面导航外面，用 App 的路由打开书；书打开后会换成这本书的对话
      final router = ref.read(routerProvider);
      widget.onClose!();
      unawaited(router.push(AppRoutes.reader(id)));
      return;
    }
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    unawaited(router.push(AppRoutes.reader(id)));
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final mq = MediaQuery.of(context);
    final config = ref.watch(aiConfigProvider);
    final r = _request;
    final body = [
      _header(config),
      Divider(height: hairlineWidth, color: pal.hairline),
      Expanded(
        child: config.ready || r.system == null ? _conversation() : _notSet(),
      ),
      if (r.system == null) _openBookBar() else if (config.ready) _inputBar(),
    ];
    if (_docked) {
      // 停靠：占满一栏的高，顶上让出状态栏，弹出键盘时输入框跟着上来
      return ColoredBox(
        color: pal.surface,
        child: Padding(
          padding: EdgeInsets.only(
            top: mq.padding.top,
            bottom: mq.viewInsets.bottom,
          ),
          child: Column(children: body),
        ),
      );
    }
    // 约 3/4 屏；弹出键盘时整体上移，顶上至少留出状态栏
    final height = (mq.size.height * 0.75).clamp(
      0.0,
      mq.size.height - mq.viewInsets.bottom - mq.padding.top - 8,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: pal.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(children: body),
      ),
    );
  }

  Widget _header(AiConfig config) {
    final pal = context.palette;
    final r = _request;
    final title = r.isShelf ? S.aiShelfTitle : S.aiAskBook;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
      child: Column(
        children: [
          if (!_docked)
            Container(
              width: 32,
              height: 3,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: pal.hairline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          // 停靠在平板侧边时一栏只有约 280 宽：按键紧凑些，给标题留出地方
          IconButtonTheme(
            data: IconButtonThemeData(
              style: _docked
                  ? IconButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(4),
                    )
                  : null,
            ),
            child: Row(
              children: [
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.subtitle == null ? title : '$title · ${r.subtitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (config.ready && r.system != null)
                        _modelSwitch(config),
                    ],
                  ),
                ),
                // 右边：切换对话（里面有"新对话"）、清空、设置
                Builder(
                  builder: (anchor) => IconButton(
                    tooltip: S.aiSwitchChat,
                    onPressed: _busy
                        ? null
                        : () => unawaited(_pickChat(anchor)),
                    icon: LineIcon(LineIconKind.chats, color: pal.accent),
                  ),
                ),
                if (_messages.isNotEmpty)
                  IconButton(
                    tooltip: S.aiClear,
                    onPressed: _clear,
                    icon: LineIcon(LineIconKind.clear, color: pal.inkSoft),
                  ),
                IconButton(
                  tooltip: S.aiSetTitle,
                  onPressed: _openSettings,
                  icon: LineIcon(LineIconKind.settings, color: pal.inkSoft),
                ),
                if (_docked)
                  IconButton(
                    tooltip: S.aiCloseDock,
                    onPressed: widget.onClose,
                    icon: LineIcon(LineIconKind.close, color: pal.inkSoft),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 只能看记录的书的对话：底下是"打开这本书接着问"
  Widget _openBookBar() => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _openBook,
          icon: const Icon(Icons.menu_book_outlined, size: 18),
          label: Text(S.aiOpenBookToAsk),
        ),
      ),
    ),
  );

  /// 当前用的模型（短名字，不挤占右边的按钮），点一下换：
  /// 存了好几个时换默认的那个（下次打开还是它）；同一个服务商的其他常用模型也列出来，
  /// 只存了一个时也能换（换的是这一个的模型名）。最后一项去设置里管理模型。
  /// 换模型的菜单从名字下面弹出，不盖住名字。
  Widget _modelSwitch(AiConfig config) {
    final pal = context.palette;
    final all = [
      for (final m in ref.watch(aiSettingsProvider).chatModels)
        if (m.ready) m,
    ];
    final siblings = [
      for (final name in aiPresetById(config.preset).models)
        if (!all.any((m) => m.preset == config.preset && m.model == name) &&
            name != config.model)
          name,
    ];
    final label = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              config.shortLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: pal.accent),
            ),
          ),
          Icon(Icons.expand_more_rounded, size: 16, color: pal.accent),
        ],
      ),
    );
    Widget item(String title, String? sub, {bool current = false}) => Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  color: current ? pal.accent : pal.ink,
                  fontWeight: current ? AppWeights.semibold : null,
                ),
              ),
              if (sub != null)
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: pal.inkFaint),
                ),
            ],
          ),
        ),
        if (current) Icon(Icons.check_rounded, size: 18, color: pal.accent),
      ],
    );
    return PopupMenuButton<String>(
      tooltip: S.aiSwitchModel,
      enabled: !_busy,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      color: pal.surface,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: pal.hairline, width: hairlineWidth * 1.5),
      ),
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
      onSelected: (v) {
        final settings = ref.read(aiSettingsProvider.notifier);
        if (v == _manageModels) return _openSettings();
        if (v.startsWith(_modelPrefix)) {
          // 同一个服务商的另一个模型：改这一个的模型名
          settings.put(
            config.copyWith(model: v.substring(_modelPrefix.length)),
          );
        } else {
          settings.setDefault(v);
        }
      },
      itemBuilder: (_) => [
        for (final m in all)
          PopupMenuItem<String>(
            value: m.id,
            height: 52,
            child: item(
              m.shortLabel,
              aiPresetById(m.preset).name,
              current: m.id == config.id,
            ),
          ),
        if (siblings.isNotEmpty) ...[
          const PopupMenuDivider(),
          for (final name in siblings)
            PopupMenuItem<String>(
              value: '$_modelPrefix$name',
              height: 44,
              child: item(name, null),
            ),
        ],
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: _manageModels,
          height: 44,
          child: item(S.aiManageModels, null),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: label,
      ),
    );
  }

  static const _modelPrefix = 'model:';
  static const _manageModels = '#manage';

  Widget _notSet() {
    final pal = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_outlined, size: 40, color: pal.inkFaint),
            const SizedBox(height: 14),
            Text(S.aiNotSet, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              S.aiNotSetHint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.6, color: pal.inkSoft),
            ),
            const SizedBox(height: 18),
            FilledButton(onPressed: _openSettings, child: Text(S.aiGoSettings)),
          ],
        ),
      ),
    );
  }

  Widget _conversation() {
    final pal = context.palette;
    final items = <Widget>[
      if (_messages.isEmpty && !_busy)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(
            _request.emptyHint,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.6, color: pal.inkFaint),
          ),
        ),
      for (final m in _messages) _Bubble(message: m),
      if (_preparing) _Status(S.aiPreparing),
      if (_streaming != null)
        _streaming!.isEmpty
            ? _Status(S.aiThinking)
            : _Bubble(message: AiMessage('assistant', _streaming!)),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: pal.inkSoft),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 13, color: pal.inkSoft),
                ),
              ),
              if (_messages.lastOrNull?.fromUser ?? false)
                TextButton(onPressed: _retry, child: Text(S.aiRetry)),
            ],
          ),
        ),
    ];
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      children: items,
    );
  }

  Widget _inputBar() {
    final pal = context.palette;
    final r = _request;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_quote != null) _quoteBar(),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: r.quick.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ActionChip(
                label: Text(r.quick[i], style: const TextStyle(fontSize: 12.5)),
                visualDensity: VisualDensity.compact,
                onPressed: _busy ? null : () => _send(r.quickPrompts[i]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _send,
                    decoration: InputDecoration(
                      hintText: S.aiInputHint,
                      isDense: true,
                      filled: true,
                      fillColor: pal.raised,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide(color: pal.hairline),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide(color: pal.hairline),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                _streaming != null
                    ? IconButton(
                        tooltip: S.aiStop,
                        onPressed: _stop,
                        icon: Icon(
                          Icons.stop_circle_rounded,
                          color: pal.accent,
                        ),
                      )
                    : IconButton(
                        tooltip: S.aiSend,
                        onPressed: _preparing ? null : () => _send(_input.text),
                        icon: Icon(Icons.send_rounded, color: pal.accent),
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _quoteBar() {
    final pal = context.palette;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
      decoration: BoxDecoration(
        color: pal.raised,
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: pal.accent, width: 3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _quote!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: pal.inkSoft, height: 1.4),
            ),
          ),
          IconButton(
            tooltip: S.aiRemoveQuote,
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _quote = null),
            icon: Icon(Icons.close_rounded, size: 18, color: pal.inkFaint),
          ),
        ],
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 1.8,
            color: context.palette.inkFaint,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          text,
          style: TextStyle(fontSize: 13, color: context.palette.inkFaint),
        ),
      ],
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final AiMessage message;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final user = message.fromUser;
    final base = TextStyle(fontSize: 14.5, height: 1.6, color: pal.ink);
    final bubble = Container(
      margin: EdgeInsets.only(
        top: 6,
        bottom: 6,
        left: user ? 48 : 0,
        right: user ? 0 : 12,
      ),
      padding: user
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 9)
          : const EdgeInsets.symmetric(vertical: 4),
      decoration: user
          ? BoxDecoration(
              color: pal.accentWash,
              borderRadius: BorderRadius.circular(16),
            )
          : null,
      child: user
          ? Text(message.content, style: base)
          : Text.rich(aiRichText(message.content, base, pal.accent)),
    );
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () async {
          final toast = Toaster.of(context);
          await Clipboard.setData(ClipboardData(text: message.content));
          unawaited(HapticFeedback.selectionClick());
          unawaited(toast.show(S.aiCopied));
        },
        child: bubble,
      ),
    );
  }
}

/// 把模型常用的简单 Markdown（标题、粗体、列表）显示成排好的文字；不引入 Markdown 库。
TextSpan aiRichText(String text, TextStyle base, Color strong) {
  final spans = <InlineSpan>[];
  final bold = base.copyWith(fontWeight: AppWeights.semibold);
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    var style = base;
    final h = RegExp(r'^\s{0,3}#{1,6}\s+').firstMatch(line);
    if (h != null) {
      line = line.substring(h.end);
      style = bold.copyWith(color: strong);
    } else {
      final li = RegExp(r'^(\s*)[-*+]\s+').firstMatch(line);
      if (li != null) {
        line = '${li[1]}• ${line.substring(li.end)}';
      }
    }
    if (RegExp(r'^\s*(-{3,}|\*{3,})\s*$').hasMatch(line)) line = '';
    // **粗体**、`代码`
    var at = 0;
    for (final m in RegExp(r'\*\*(.+?)\*\*|`([^`]+)`').allMatches(line)) {
      if (m.start > at) {
        spans.add(TextSpan(text: line.substring(at, m.start), style: style));
      }
      spans.add(
        TextSpan(
          text: m[1] ?? m[2],
          style: m[1] != null ? style.merge(bold) : style,
        ),
      );
      at = m.end;
    }
    if (at < line.length) {
      spans.add(TextSpan(text: line.substring(at), style: style));
    }
    if (i + 1 < lines.length) spans.add(TextSpan(text: '\n', style: base));
  }
  return TextSpan(style: base, children: spans);
}
