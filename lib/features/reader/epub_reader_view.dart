import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../epub/epub_session.dart';
import '../epub/xhtml_converter.dart';
import '../notes/note_repository.dart';
import '../purify/purified_source.dart';
import '../settings/reader_settings.dart';
import '../tts/listen_controller.dart';
import 'page_turn_view.dart';
import 'reader_ai.dart';
import 'reader_auto_read.dart';
import 'reader_chrome.dart';
import 'reader_host.dart';
import 'reader_listen.dart';
import 'reader_settings_sheet.dart';
import 'render/content.dart';
import 'render/pager.dart';

/// EPUB 阅读页：和 TXT 一样用 Flutter 原生排版，翻页交给 [PageTurnView]。
class EpubReaderView extends ConsumerStatefulWidget {
  const EpubReaderView({super.key, required this.book, this.noteId});

  final Book book;

  /// 打开后跳到这条笔记的位置（从全部笔记跳过来）
  final String? noteId;

  @override
  ConsumerState<EpubReaderView> createState() => _EpubReaderViewState();
}

class _EpubReaderViewState extends ConsumerState<EpubReaderView>
    with
        WidgetsBindingObserver,
        ReaderHost,
        ReaderListen,
        ReaderAutoRead,
        ReaderAi {
  /// 在 initState 里取好（离开阅读页时 dispose 里要保存进度，那时不能再用 ref）
  late final BookRepository _repo;

  EpubSession? _session;
  BookPager? _pager;
  String? _error;
  Timer? _saveTimer;
  ReadingLocation? _lastSaved;

  String get _bookId => widget.book.id;

  @override
  BookPager? get pager => _pager;

  @override
  String get bookId => widget.book.id;

  @override
  PurifiedSource? get purifiedSource => _source;
  PurifiedSource? _source;

  @override
  void startReading() => unawaited(_start());

  @override
  String get bookTitle => widget.book.title;

  @override
  String? get bookAuthor => widget.book.author;

  @override
  double? get readPercent => _percent();

  @override
  ListenBook createListenBook() => _EpubListenBook(this);

  @override
  Future<void> jumpToListen(ListenSpan span) async =>
      _pager?.open(span.section, span.position);

  @override
  String? listenChapterTitle(SectionContent c) =>
      _session?.titleOf(c.index) ?? c.title ?? ReaderListen.headingOf(c);

  static EpubStyleMode _modeOf(ReaderSettings s) =>
      s.epubBookStyle ? EpubStyleMode.book : EpubStyleMode.unified;

  /// 换了 EPUB 排版方式：文字不变，阅读位置不变，重新转换、排版（由 [ReaderHost] 统一重排）。
  @override
  bool settingsChanged(ReaderSettings old, ReaderSettings now) {
    final s = _session;
    if (s == null || _modeOf(now) == s.mode) return false;
    s.setMode(_modeOf(now));
    return true;
  }

  @override
  void initState() {
    super.initState();
    _repo = ref.read(bookRepositoryProvider);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    unawaited(_save());
    disposeAutoRead();
    disposeListen();
    disposeHost();
    _pager
      ?..removeListener(_onPager)
      ..dispose();
    _session?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 切到后台时立刻保存进度（之后进程可能被系统杀掉）
    if (state != AppLifecycleState.resumed) unawaited(_save());
    listenLifecycle(state);
    autoLifecycle(state);
    hostLifecycle(state);
  }

  // ---------------- 打开 ----------------

  Future<void> _start() async {
    try {
      final path = ref.read(appPathsProvider).abs(widget.book.filePath!);
      if (!File(path).existsSync()) {
        setState(() => _error = S.readerFileMissing);
        return;
      }
      final s = await EpubSession.open(path, mode: _modeOf(settings!));
      if (!mounted) return s.dispose();
      final note = await _noteAnchor();
      final loc = note == null
          ? await _repo.loadLocation(_bookId)
          : ReadingLocation(note.start, spine: note.spine);
      var section = 0;
      ParaPosition? pos;
      if (loc != null && loc.isEpub && loc.spine! < s.book.spine.length) {
        section = await s.sectionAt(loc.spine!, loc.pos.offset);
        pos = loc.pos;
      }
      final source = PurifiedSource(s, purifier);
      final pager = BookPager(
        session: source,
        typography: typography!,
        geometry: geometry!,
        sliced: true,
      );
      await pager.open(section, pos);
      if (!mounted) {
        pager.dispose();
        s.dispose();
        return;
      }
      _session = s;
      _pager = pager;
      _source = source;
      pager.addListener(_onPager);
      setState(() {});
      bookOpened();
      if (s.book.fixedLayout) _toast(S.readerFixedLayout, seconds: 4);
      // 打开期间屏幕尺寸、设置或净化规则变了
      final contentChanged =
          !identical(source.purifier, purifier) ||
          settingsChanged(settings!, settings!);
      source.purifier = purifier;
      unawaited(
        pager.update(
          typography: typography,
          geometry: geometry,
          contentChanged: contentChanged,
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = S.readerOpenFailed('$e'));
    }
  }

  /// 从全部笔记跳过来：那条笔记的位置
  Future<NoteAnchor?> _noteAnchor() async {
    final id = widget.noteId;
    if (id == null) return null;
    final a = (await ref.read(noteRepositoryProvider).byId(id))?.anchor;
    return a != null && a.isEpub ? a : null;
  }

  @override
  int? spineOfSection(int section) => _session?.spineOf(section);

  @override
  bool usesBookStyle(ReaderSettings s) => s.epubBookStyle;

  @override
  String? footnoteText(FootnoteRef ref) =>
      _session?.footnoteText(ref) ?? ref.text;

  @override
  Future<String?> chapterTitleAt(ReadingLocation loc) async {
    final s = _session, spine = loc.spine;
    if (s == null || spine == null || spine >= s.book.spine.length) return null;
    return s.titleOf(await s.sectionAt(spine, loc.pos.offset));
  }

  @override
  Future<void> jumpToNote(NoteAnchor anchor) async {
    final s = _session, p = _pager, spine = anchor.spine;
    if (s == null || p == null || spine == null) return;
    if (spine >= s.book.spine.length) return;
    await p.open(await s.sectionAt(spine, anchor.start.offset), anchor.start);
  }

  // ---------------- 位置与进度 ----------------

  void _onPager() {
    if (!mounted) return;
    setState(() {});
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _save);
  }

  @override
  double? percentAt(int section, int offset) =>
      _session?.percentOf(section, offset);

  @override
  String? sectionTitle(int section) => _session?.titleOf(section);

  /// 读到全书的百分之几：算到这一页的末尾（读到最后一页就是 100%）
  @override
  double? get currentPercent {
    final p = _pager, s = _session;
    final end = p?.pageEndOffset;
    if (p == null || s == null || end == null) return null;
    return s.percentOf(p.section, end);
  }

  Future<void> _save() async {
    final p = _pager, s = _session;
    final pos = p?.position;
    if (p == null || s == null || pos == null) return;
    final loc = ReadingLocation(pos, spine: s.spineOf(p.section));
    if (loc == _lastSaved) return;
    _lastSaved = loc;
    await _repo.saveProgress(
      _bookId,
      loc,
      s.percentOf(p.section, p.pageEndOffset ?? pos.offset),
    );
  }

  double _percent() {
    final p = _pager, s = _session;
    final pos = p?.position;
    if (p == null || s == null || pos == null) return 0;
    return s.percentOf(p.section, pos.offset);
  }

  // ---------------- 跳转 ----------------

  Future<void> _jumpToPercent(double v) async {
    final s = _session, p = _pager;
    if (s == null || p == null) return;
    final (section, pos) = await s.locate(v);
    await p.open(section, pos);
  }

  Future<void> _jumpChapter(int dir) async {
    final s = _session, p = _pager;
    if (s == null || p == null) return;
    final spine = s.spineOf(p.section) + dir;
    if (spine < 0 || spine >= s.book.spine.length) {
      _toast(dir > 0 ? S.readerLastPage : S.readerFirstPage);
      return;
    }
    await p.open(s.firstSectionOf(spine));
  }

  Future<void> _showToc() async {
    final s = _session, p = _pager;
    if (s == null || p == null) return;
    final spine = s.spineOf(p.section);
    // 没有目录的书：按章节文件列出
    // 目录有多层时第一层是"卷 / 部"，只有一层时都是"章"
    final nested = s.book.toc.any((e) => e.level > 1);
    final items = s.book.toc.isNotEmpty
        ? [
            for (var i = 0; i < s.book.toc.length; i++)
              TocItem(s.book.toc[i].title, nested ? s.book.toc[i].level : 2, i),
          ]
        : [
            for (var i = 0; i < s.book.spine.length; i++)
              TocItem(S.txtSection(i + 1), 2, -1 - i),
          ];
    var current = 0;
    for (var k = 0; k < items.length; k++) {
      final t = items[k].target;
      final itemSpine = t >= 0 ? s.book.toc[t].spine : -1 - t;
      if (itemSpine <= spine) current = k;
    }
    final level = await loadTocLevel(_repo, _bookId);
    if (!mounted) return;
    final picked = await showTocSheet<int>(
      context,
      (ctx, height) => TocList(
        items: items,
        current: current,
        height: height,
        savedLevel: level,
        onLevel: (n) => unawaited(saveTocLevel(_repo, _bookId, n)),
      ),
    );
    if (picked == null || !mounted) return;
    setMenu(false);
    if (picked >= 0) {
      final (section, pos) = await s.resolve(s.book.toc[picked]);
      await _pager?.open(section, pos);
    } else {
      await _pager?.open(s.firstSectionOf(-1 - picked));
    }
  }

  void _toggleMenu() => setMenu(!menu);

  void _toast(String text, {int seconds = 1}) =>
      showReaderToast(text, duration: Duration(seconds: seconds));

  // ---------------- 界面 ----------------

  @override
  Widget build(BuildContext context) => readerFrame((theme) {
    final pager = _pager, s = _session, st = settings!;
    return [
      if (pager != null && s != null)
        Positioned.fill(
          child: ListenableBuilder(
            listenable: clock,
            builder: (context, _) => PageTurnView(
              key: turnKey,
              pager: pager,
              mode: st.turnMode,
              autoRead: autoReadMode,
              spotlight: autoSpotlight,
              images: s.images,
              header: (r) => s.titleOf(r.section) ?? widget.book.title,
              footer: (r) {
                final pct = s.percentOf(r.section, r.page.startOffset);
                return '${r.index + 1}/${r.pageCount}    '
                    '${(pct * 100).toStringAsFixed(1)}%';
              },
              footerLeft: st.clockBattery ? clock.text : '',
              noteIcon: notePenOnPage,
              menuOpen: menu,
              onDismissMenu: () => setMenu(false),
              onCenterTap: _toggleMenu,
              onEdge: (dir) =>
                  _toast(dir > 0 ? S.readerLastPage : S.readerFirstPage),
              onLongPress: longPressAt,
              onLongPressMove: longPressMove,
              onLongPressEnd: longPressEnd,
              onTapContent: tapContent,
              onTapFirst: dismissAiDock,
              marks: noteMarks,
              highlights: listenHighlights,
              decorations: pageDecorations,
              chapterEndNote: (r) =>
                  chapterEndNote(s.percentOf(r.section, r.page.startOffset)),
            ),
          ),
        ),
      ...noteLayers(theme),
      ...listenLayers(theme),
      ...autoReadLayers(theme),
      if (_error != null) Center(child: Text(_error!)),
      if (menu && s != null) ...[
        Positioned(
          left: 8,
          top: 8 + MediaQuery.paddingOf(context).top,
          child: ReaderBackButton(dark: theme.dark),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: _bottomBar(s, theme)),
      ],
    ];
  });

  Widget _bottomBar(EpubSession s, ReaderTheme theme) {
    final p = _pager;
    return ReaderBottomBar(
      label: p == null ? '' : (s.titleOf(p.section) ?? ''),
      percent: _percent(),
      dragLabel: s.titleAtPercent,
      onJump: (v) => unawaited(_jumpToPercent(v)),
      onToc: _showToc,
      onNotes: () {
        setMenu(false);
        showBookNotes();
      },
      onSettings: () {
        setMenu(false);
        unawaited(
          showReaderSettings(context, theme: theme, epub: true, bookId: bookId),
        );
      },
      onListen: listenMenuAction(),
      listening: listening,
      onAsk: askMenuAction(),
      onAutoRead: autoReadMenuAction(theme),
      autoReading: autoReading,
      onPrevChapter: () => _jumpChapter(-1),
      onNextChapter: () => _jumpChapter(1),
    );
  }
}

/// EPUB 听书的内容来源：一节一节往下读。
class _EpubListenBook implements ListenBook {
  _EpubListenBook(this.view);

  final _EpubReaderViewState view;

  @override
  Future<SectionContent> content(int section) =>
      view._source!.sectionContent(section);

  @override
  Future<ContinueAt?> after(SectionContent c) async {
    final s = view._session;
    if (s == null || c.index + 1 >= s.sectionCount) return null;
    return (section: c.index + 1, from: null);
  }

  @override
  Future<int?> sectionBefore(SectionContent c) async =>
      c.index > 0 ? c.index - 1 : null;

  /// 同一个章节文件（spine）算同一章
  @override
  bool sameChapter(SectionContent a, SectionContent b) =>
      view._session?.spineOf(a.index) == view._session?.spineOf(b.index);
}
