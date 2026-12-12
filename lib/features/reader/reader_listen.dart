import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../data/providers.dart';
import '../settings/app_font.dart';
import '../settings/reader_settings.dart';
import '../tts/listen_audio.dart';
import '../tts/listen_controller.dart';
import '../tts/listen_guides.dart';
import '../tts/listen_panel.dart';
import '../tts/tts_engine.dart';
import 'reader_host.dart';
import 'render/content.dart';
import 'render/layout.dart';
import 'render/pager.dart';

/// 阅读页的听书部分：从当前页或长按处开始读，正在读的一句高亮，
/// 读到下一页自动翻页、换章；菜单里有听书面板；锁屏、切到后台也接着读（翻页等回来再跟上）。
mixin ReaderListen<T extends ConsumerStatefulWidget> on ReaderHost<T> {
  ListenController? _listen;

  /// 开始听书时取好（离开阅读页时 dispose 里要用，那时不能再用 ref）
  ListenMedia? _media;
  TtsEngine? _engine;

  /// 正在听书（含暂停）
  bool get listening => _listen?.active ?? false;

  @override
  bool get timerListening => listening && (_listen?.playing ?? false);

  /// 书名、作者（通知栏显示）
  @override
  String get bookTitle;
  String? get bookAuthor;

  /// 听书要用的书籍内容（TXT / EPUB 各自实现：怎么找下一章）
  ListenBook createListenBook();

  /// 跳到正在读的那一句（不在当前页和下一页时）
  Future<void> jumpToListen(ListenSpan span);

  /// 章节名（通知栏、听书面板）
  String? listenChapterTitle(SectionContent c) => c.title ?? headingOf(c);

  /// 这一章开头的标题（没有目录、章节名时用）
  static String? headingOf(SectionContent c) {
    for (final b in c.blocks) {
      if (b is! TextBlock) continue;
      return b.style.role == BlockRole.title ? b.text : null;
    }
    return null;
  }

  /// 正在跟着翻页的那一页：用户自己翻走了就不再自动翻，翻回来再接着跟
  String? _followKey;
  ListenSpan? _lastSpan;
  int? _lastSection;
  bool _foreground = true;
  bool _jumpOnResume = false;
  List<TtsVoice>? _voices;
  List<TtsEngineInfo>? _engines;

  // ---------------- 开始、退出 ----------------

  @override
  Future<void> startListening({
    required PageRef page,
    required int offset,
    int char = 0,
  }) async {
    final engine = ref.read(ttsEngineProvider);
    _engine = engine;
    if (!await engine.hasChinese()) {
      if (!mounted) return;
      await showNoChineseGuide(context);
      return;
    }
    await _backgroundGuideOnce();
    if (!mounted) return;
    // 直接读最新的设置（刚改过朗读设置时，阅读页可能还没来得及按新设置重建）
    final s =
        ref.read(readerSettingsProvider).value ??
        settings ??
        const ReaderSettings();
    final c = _listen ??= ListenController(engine, createListenBook())
      ..addListener(_onListen);
    await c.setEngine(s.ttsEngine);
    await c.setRate(s.ttsRate);
    final voice = s.ttsVoice == null
        ? null
        : TtsVoice(s.ttsVoice!, s.ttsVoiceLocale ?? 'zh-CN');
    await c.setVoice(voice);
    _followKey = page.key;
    _lastSpan = null;
    _lastSection = null;
    setMenu(false);
    final ListenMedia media = ref.read(listenMediaProvider);
    _media = media;
    await media.attach(c, book: bookTitle, author: bookAuthor);
    await c.start(section: page.section, offset: offset, char: char);
    unawaited(_loadVoices());
  }

  /// 从当前页第一个字开始听（菜单里的"听书"）。
  @override
  Future<void> startListeningHere() async {
    final cur = pager?.current;
    if (cur == null) return;
    await startListening(
      page: cur,
      offset: cur.page.startOffset,
      char: cur.page.startChar,
    );
  }

  Future<void> stopListening() async {
    final c = _listen;
    if (c == null) return;
    await c.stop();
    await _media?.detach(c);
    // 不听了：释放引擎占用的资源（再听时重新准备）
    await _engine?.release();
  }

  /// 离开阅读页时调用。
  void disposeListen() {
    final c = _listen;
    if (c == null) return;
    _listen = null;
    c.removeListener(_onListen);
    unawaited(_media?.detach(c));
    c.dispose();
    unawaited(_engine?.release());
  }

  /// 换引擎并记住（所有书共用）。
  Future<void> _useEngine(String? id) async {
    final c = _listen;
    unawaited(
      ref
          .read(readerSettingsProvider.notifier)
          .change(
            (s) => id == null
                ? s.copyWith(clearTtsEngine: true, clearTtsVoice: true)
                : s.copyWith(ttsEngine: id, clearTtsVoice: true),
          ),
    );
    if (c == null) return;
    await c.setEngine(id);
    if (!mounted) return;
    setState(() => _voices = null);
    await _loadVoices();
  }

  /// 切到后台不翻页（看不见，动画也不走），回来时直接跳到正在读的那一页。
  void listenLifecycle(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && _jumpOnResume) {
      _jumpOnResume = false;
      final s = _listen?.span;
      if (s != null && listening) unawaited(_jumpTo(s));
    }
  }

  Future<void> _backgroundGuideOnce() async {
    // iOS 有后台播放权限（Info.plist 的 audio），锁屏后照样朗读，不用像安卓那样去设置里放行
    if (Platform.isIOS) return;
    const key = 'tts.backgroundGuide';
    final repo = ref.read(bookRepositoryProvider);
    if (await repo.getSetting(key) != null || !mounted) return;
    await repo.setSetting(key, '1');
    if (mounted) await showBackgroundGuide(context);
  }

  Future<void> _loadVoices() async {
    final engine = ref.read(ttsEngineProvider);
    final v = await engine.chineseVoices();
    final e = await engine.engines();
    if (mounted) {
      setState(() {
        _voices = v;
        _engines = e;
      });
    }
  }

  // ---------------- 跟着读的位置走 ----------------

  void _onListen() {
    if (!mounted) return;
    readingTimer?.setListening(timerListening);
    setState(() {}); // 高亮、面板
    final c = _listen;
    if (c == null) return;
    if (!c.active) {
      _lastSpan = null;
      unawaited(_media?.detach(c));
      return;
    }
    final content = c.content;
    if (content != null && content.index != _lastSection) {
      _lastSection = content.index;
      _media?.setChapter(
        book: bookTitle,
        author: bookAuthor,
        chapter: listenChapterTitle(content),
      );
    }
    final s = c.span;
    if (s == null || s == _lastSpan) return;
    _lastSpan = s;
    _follow(s);
  }

  void _follow(ListenSpan s) {
    final p = pager;
    final cur = p?.current;
    if (p == null || cur == null) return;
    // 两页并排时读到右页上也还在这一屏
    if (p.visible.any((r) => _isOn(r, s))) {
      _followKey = cur.key;
      return;
    }
    if (!_foreground) {
      _jumpOnResume = true;
      return;
    }
    // 用户自己翻到别处看了：不打扰（面板里可以"回到朗读处"）
    if (_followKey != null && _followKey != cur.key) return;
    final next = p.next;
    if (next != null && [next, ?p.rightOf(next)].any((r) => _isOn(r, s))) {
      _followKey = next.key;
      turnKey.currentState?.turn(1);
      return;
    }
    unawaited(_jumpTo(s));
  }

  Future<void> _jumpTo(ListenSpan s) async {
    _followKey = null;
    await jumpToListen(s);
    final p = pager, cur = p?.current;
    if (cur != null && p!.visible.any((r) => _isOn(r, s))) {
      _followKey = cur.key;
    }
  }

  /// "回到朗读处"
  Future<void> backToListen() async {
    final s = _listen?.span;
    setMenu(false);
    if (s != null) await _jumpTo(s);
  }

  /// 这一句在不在 [r] 这一页上（按这一句的开头算）。
  bool _isOn(PageRef r, ListenSpan s) {
    final at = _paragraphOf(r.layout, s);
    if (at == null) return false;
    final (k, start, _) = at;
    final line = r.layout.paragraphs[k].lineOfChar(start);
    for (final f in r.page.fragments) {
      if (f.para == k && line >= f.firstLine && line <= f.lastLine) return true;
    }
    return false;
  }

  /// 这一句在这一章排版里是第几段、段内起止（段落字数变了时按比例换算）。
  (int, int, int)? _paragraphOf(SectionLayout l, ListenSpan s) {
    if (spineOfSection(l.content.index) != spineOfSection(s.section)) {
      return null;
    }
    if (s.offset < l.content.start || s.offset >= l.content.end) return null;
    for (var k = 0; k < l.paragraphs.length; k++) {
      final p = l.paragraphs[k];
      if (p.offset != s.offset || p.generated || p.painter == null) continue;
      final n = p.text.length;
      if (s.length == n || s.length == 0) return (k, s.start, s.end);
      return (k, s.start * n ~/ s.length, (s.end * n / s.length).ceil());
    }
    return null;
  }

  /// 每一页上要高亮的地方（正在读的那一句）。
  List<Rect> listenHighlights(PageRef page) {
    final s = _listen?.span;
    if (s == null || !listening) return const [];
    final at = _paragraphOf(page.layout, s);
    if (at == null) return const [];
    final (k, a, b) = at;
    return page.layout.selectionBoxes(page.page, (start: (k, a), end: (k, b)));
  }

  // ---------------- 界面 ----------------

  /// 底部菜单里的"听书"按钮（在听时不可再点）。
  VoidCallback? listenMenuAction() =>
      listening ? null : () => unawaited(startListeningHere());

  /// 听书时页面右侧的耳机小圆圈：点一下拉出听书面板；菜单、选文字时不显示。
  List<Widget> listenLayers(ReaderTheme theme) {
    final c = _listen;
    if (c == null || !c.active || menu || selectingNote) return const [];
    final size = MediaQuery.sizeOf(context);
    return [
      Positioned(
        right: 10,
        top: size.height * 0.62,
        child: ListenButton(
          controller: c,
          onTap: () => unawaited(showListenSheet(theme)),
        ),
      ),
    ];
  }

  /// 听书面板：和阅读设置面板一样从底部拉出，背景不变暗；点面板外面收起。
  Future<void> showListenSheet(ReaderTheme theme) {
    final c = _listen;
    if (c == null) return Future.value();
    final font = ref.read(uiFontFamilyProvider);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      barrierColor: Colors.transparent,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Theme(
        data: theme.dark
            ? AppTheme.dark(fontFamily: font)
            : AppTheme.light(fontFamily: font),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => ListenSheet(
            controller: c,
            chapter: () {
              final content = c.content;
              return content == null ? null : listenChapterTitle(content);
            },
            voices: _voices,
            engines: _engines,
            onEngine: (id) async {
              await _useEngine(id);
              if (ctx.mounted) setSheet(() {});
            },
            onRate: (r) {
              unawaited(c.setRate(r));
              unawaited(
                ref
                    .read(readerSettingsProvider.notifier)
                    .change((s) => s.copyWith(ttsRate: r)),
              );
            },
            onVoice: (v) {
              unawaited(c.setVoice(v));
              unawaited(
                ref
                    .read(readerSettingsProvider.notifier)
                    .change(
                      (s) => v == null
                          ? s.copyWith(clearTtsVoice: true)
                          : s.copyWith(ttsVoice: (v.name, v.locale)),
                    ),
              );
            },
            onBack: () {
              Navigator.pop(ctx);
              unawaited(backToListen());
            },
            onExit: () {
              Navigator.pop(ctx);
              unawaited(stopListening());
            },
          ),
        ),
      ),
    );
  }
}
