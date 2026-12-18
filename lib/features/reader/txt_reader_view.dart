import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../notes/marks.dart';
import '../notes/note_repository.dart';
import '../purify/purified_source.dart';
import '../purify/purify_repository.dart';
import '../settings/reader_settings.dart';
import '../tts/listen_controller.dart';
import '../txt/chapter_indexer.dart';
import '../txt/chapter_rules.dart';
import '../txt/codec/txt_encoding.dart';
import '../txt/txt_index_store.dart';
import '../txt/txt_session.dart';
import 'page_turn_view.dart';
import 'reader_ai.dart';
import 'reader_auto_read.dart';
import 'reader_chrome.dart';
import 'reader_host.dart';
import 'reader_listen.dart';
import 'reader_settings_sheet.dart';
import 'render/content.dart';
import 'render/pager.dart';
import 'toc_pages.dart';

/// TXT 阅读页：Flutter 原生排版。翻页交给 [PageTurnView]。
class TxtReaderView extends ConsumerStatefulWidget {
  const TxtReaderView({super.key, required this.book, this.noteId});

  final Book book;

  /// 打开后跳到这条笔记的位置（从全部笔记跳过来）
  final String? noteId;

  @override
  ConsumerState<TxtReaderView> createState() => _TxtReaderViewState();
}

class _TxtReaderViewState extends ConsumerState<TxtReaderView>
    with
        WidgetsBindingObserver,
        ReaderHost,
        ReaderListen,
        ReaderAutoRead,
        ReaderAi {
  /// 在 initState 里取好（离开阅读页时 dispose 里要保存进度，那时不能再用 ref）
  late final BookRepository _repo;

  TxtSession? _session;
  BookPager? _pager;
  bool _covering = false;
  String? _error;
  Timer? _saveTimer;
  ParaPosition? _lastSaved;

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
  double? get readPercent {
    final s = _session, pos = _pager?.position;
    return s == null || pos == null ? null : s.percentOf(pos.offset);
  }

  @override
  ListenBook createListenBook() => _TxtListenBook(this);

  @override
  Future<void> jumpToListen(ListenSpan span) => _jumpTo(span.position);

  /// 等目录生成完（听书读完临时首屏时要用正式章节）；生成失败返回 false。
  Future<bool> _waitIndexed() async {
    final s = _session;
    if (s == null) return false;
    final done = Completer<bool>();
    void check() {
      final st = s.status.value;
      if (done.isCompleted) return;
      if (st.ready) {
        done.complete(true);
      } else if (st.stage == IndexStage.failed) {
        done.complete(false);
      }
    }

    s.status.addListener(check);
    check();
    try {
      return await done.future;
    } finally {
      s.status.removeListener(check);
    }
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
    _session?.status.removeListener(_onStatus);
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

  /// 打开这本书。换编码时传入 [encoding] 和当前位置 [keep]。
  Future<void> _start({TxtEncoding? encoding, ParaPosition? keep}) async {
    try {
      final path = ref.read(appPathsProvider).abs(widget.book.filePath!);
      final purifyRepo = ref.read(purifyRepositoryProvider);
      if (!File(path).existsSync()) {
        setState(() => _error = S.readerFileMissing);
        return;
      }
      final enc =
          encoding ??
          (widget.book.encoding == null
              ? null
              : TxtEncoding.fromId(widget.book.encoding!));
      final s = await TxtSession.open(
        bookId: _bookId,
        path: path,
        store: TxtIndexStore(ref.read(appDatabaseProvider)),
        labels: IndexLabels(preamble: S.txtPreamble, section: S.txtSection),
        encoding: enc,
        // 生成目录时识别出的重复广告行存成自动净化规则（阅读页关了也照样存）
        onRepeatedLines: (lines) =>
            unawaited(purifyRepo.replaceAutoRules(widget.book.id, lines)),
      );
      if (!mounted) return s.dispose();
      final firstTime = !s.status.value.ready;
      final note = keep == null ? await _noteAnchor() : null;
      final pos =
          keep ??
          note?.start ??
          await _repo.loadTxtPosition(_bookId) ??
          ParaPosition(s.src.bomLength);
      if (keep != null && firstTime) {
        // 换编码：小书的目录一两秒就能生成好，等一下再排版，免得之后再切换一次
        await s.buildIndex().timeout(
          const Duration(milliseconds: 1500),
          onTimeout: () {},
        );
      }
      final section = await s.prepare(pos.offset);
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
      _pager
        ?..removeListener(_onPager)
        ..dispose();
      _session?.status.removeListener(_onStatus);
      _session?.dispose();
      _session = s;
      _pager = pager;
      _source = source;
      pager.addListener(_onPager);
      s.status.addListener(_onStatus);
      setState(() => _covering = false);
      bookOpened();
      if (!s.status.value.ready) unawaited(s.buildIndex());
      // 打开期间屏幕尺寸或设置变了（分屏、旋转）
      // 打开期间净化规则变了：换上新规则，和尺寸、设置的变化一起重排
      final purifyChanged = !identical(source.purifier, purifier);
      source.purifier = purifier;
      unawaited(
        pager.update(
          typography: typography,
          geometry: geometry,
          contentChanged: purifyChanged,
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
    return a == null || a.isEpub ? null : a;
  }

  /// 目录生成完：不马上重新排版（会让当前页的内容挪动），
  /// 等用到目录 / 进度条 / 跳章、或读到临时首屏的头尾时再换成正式章节。
  void _onStatus() {
    if (mounted) setState(() {});
  }

  /// 确保已经从临时首屏换成正式章节（位置不变）。
  Future<void> _ensureIndexed() async {
    final s = _session, p = _pager;
    if (s == null || p == null || !s.status.value.ready || !s.temporary) return;
    final pos = p.position;
    final section = await s.leaveTemporary(pos?.offset ?? s.src.bomLength);
    await p.reopen(section, pos);
  }

  // ---------------- 位置与进度 ----------------

  void _onPager() {
    if (!mounted) return;
    setState(() {});
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _save);
  }

  @override
  double? percentAt(int section, int offset) => _session?.percentOf(offset);

  /// 读到全书的百分之几：算到这一页的末尾（读到最后一页就是 100%）
  @override
  double? get currentPercent {
    final end = _pager?.pageEndOffset, s = _session;
    return end == null || s == null ? null : s.percentOf(end);
  }

  Future<void> _save() async {
    final pos = _pager?.position, s = _session;
    if (pos == null || s == null || pos == _lastSaved) return;
    _lastSaved = pos;
    await _repo.saveTxtProgress(
      _bookId,
      pos,
      s.percentOf(_pager?.pageEndOffset ?? pos.offset),
    );
  }

  // ---------------- 翻页到头 ----------------

  /// 翻到分页器的头尾：临时首屏读完了换成正式章节（接着翻），真到头了提示。
  void _onEdge(int dir) {
    final p = _pager, s = _session;
    final content = p?.current?.layout.content;
    if (p == null || s == null || content == null) return;
    if (s.temporary) {
      if (dir < 0 && content.start <= s.src.bomLength) {
        _toast(S.readerFirstPage);
      } else if (dir > 0 && content.end >= s.src.length) {
        _toast(S.readerLastPage);
      } else if (s.status.value.ready) {
        turnKey.currentState?.queueTurn(dir);
        unawaited(_ensureIndexed());
      } else {
        _toast(S.readerIndexBuilding);
      }
      return;
    }
    _toast(dir > 0 ? S.readerLastPage : S.readerFirstPage);
  }

  /// 自动阅读到了最后一页：临时首屏（目录还没生成好）后面还有内容，去生成目录、换成正式章节后接着读
  @override
  bool autoReadAtEnd() {
    final s = _session;
    final content = _pager?.current?.layout.content;
    if (s == null || content == null || !s.temporary) return true;
    if (content.end >= s.src.length) return true;
    if (s.status.value.ready) unawaited(_ensureIndexed());
    return false;
  }

  // ---------------- 跳转 ----------------

  /// 拖动进度条松手。
  Future<void> _jumpToPercent(double v) async {
    final s = _session;
    if (s == null) return;
    await _jumpTo(ParaPosition(s.offsetOfPercent(v)));
  }

  @override
  Future<void> jumpToNote(NoteAnchor anchor) async {
    if (!anchor.isEpub) await _jumpTo(anchor.start);
  }

  @override
  Future<String?> chapterTitleAt(ReadingLocation loc) async {
    final s = _session;
    if (s == null || loc.isEpub || !s.status.value.ready || s.temporary) {
      return null;
    }
    var i = await s.sectionAt(loc.pos.offset);
    // 超长章节切出来的后续分块：用这一章的标题
    while (i > 0 && (await s.chapter(i)).isBlock) {
      i--;
    }
    return (await s.chapter(i)).title;
  }

  Future<void> _jumpTo(ParaPosition pos) async {
    final s = _session, p = _pager;
    if (s == null || p == null) return;
    await _ensureIndexed();
    if (s.status.value.ready && !s.temporary) {
      await p.open(await s.sectionAt(pos.offset), pos);
    } else {
      // 目录还没生成好：读这个位置附近的一段作为临时首屏
      await s.prepare(pos.offset);
      await p.reopen(0, pos);
    }
  }

  Future<void> _jumpChapter(int dir) async {
    await _ensureIndexed();
    final s = _session, p = _pager;
    if (s == null || p == null || s.temporary) return;
    final count = s.sectionCount;
    var i = p.section;
    // 回到当前章节的第一块（超长章节会切成几块）
    while (i > 0 && (await s.chapter(i)).isBlock) {
      i--;
    }
    if (dir > 0) {
      i++;
      while (i < count && (await s.chapter(i)).isBlock) {
        i++;
      }
      if (i >= count) return;
    } else {
      if (i == 0) return;
      i--;
      while (i > 0 && (await s.chapter(i)).isBlock) {
        i--;
      }
    }
    await p.open(i);
  }

  Future<void> _changeEncoding(TxtEncoding enc) async {
    final s = _session;
    if (s == null || enc == s.src.encoding) return;
    // 换了编码，段落里的字都变了：先停下听书
    await stopListening();
    if (!mounted) return;
    setState(() => _covering = true);
    setMenu(false);
    await _repo.setEncoding(_bookId, enc.id);
    await TxtIndexStore(ref.read(appDatabaseProvider)).clear(_bookId);
    if (!mounted) return;
    showReaderToast(S.readerEncodingChanged(enc.label));
    await _start(encoding: enc, keep: _pager?.position);
  }

  void _toggleMenu() {
    setMenu(!menu);
    final s = _session;
    // 打开菜单时顺便在后台读出完整目录，拖进度条时可以实时显示章节名
    if (menu && s != null && s.status.value.ready && s.loadedToc == null) {
      unawaited(
        s.toc().then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
  }

  Future<void> _showToc() async {
    unawaited(_ensureIndexed());
    final s = _session, p = _pager;
    if (s == null || p == null) return;
    final picked = await showTocSheet<Object>(
      context,
      (ctx, height) => _TxtToc(
        session: s,
        height: height,
        list: (all) => _tocList(all, height),
      ),
    );
    if (picked == null || !mounted) return;
    setMenu(false);
    if (picked is int) {
      await _pager?.open(picked);
    } else if (picked is TocBookmark && picked.anchor is NoteAnchor) {
      await _jumpTo((picked.anchor as NoteAnchor).start);
    }
  }

  /// 目录列表：卷、章、小节（不显示超长章节切出来的分块），右边估算的页码，挂在章节下面的书签
  Widget _tocList(List<TxtChapter> all, double height) {
    final p = _pager!;
    final section = p.section;
    final perPage = unitsPerPage(
      p.laidOut,
      (l) => l.content.end - l.content.start,
    );
    final est = perPage == null
        ? null
        : PageEstimate([for (final c in all) c.end - c.start], perPage);
    final items = <TocItem<int>>[
      for (var i = 0; i < all.length; i++)
        if (!all[i].isBlock)
          TocItem(
            tocDisplayTitle(all[i].title, all[i].level),
            all[i].level,
            i,
            page: est?.firstPage(i),
          ),
    ];
    // 第 i 节在目录里挂在哪一项下面（超长章节的分块算它那一章）
    int itemOf(int sec) {
      var k = -1;
      for (var j = 0; j < items.length && items[j].target <= sec; j++) {
        k = j;
      }
      return k;
    }

    int sectionOf(int offset) {
      var lo = 0, hi = all.length - 1;
      while (lo < hi) {
        final mid = (lo + hi + 1) >> 1;
        if (all[mid].start <= offset) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      return lo;
    }

    List<TocBookmark> marks(List<TextMark> list) => [
      for (final m in list)
        if (m.anchor case final a?)
          () {
            final sec = sectionOf(a.start.offset);
            return TocBookmark(
              id: m.id,
              label: a.suffix ?? a.chapter ?? '',
              color: bookmarkColorOf(m),
              under: itemOf(sec),
              anchor: a,
              page: est?.pageAt(sec, a.start.offset - all[sec].start),
            );
          }(),
    ];

    final cur = p.current;
    final current = max(0, itemOf(section));
    final repo = ref.read(markRepositoryProvider);
    return TocList<int>(
      items: items,
      current: current,
      height: height,
      bookmarks: marks(bookmarks),
      here: cur == null || items.isEmpty
          ? null
          : TocHere(
              title: items[current].title,
              page: est == null ? null : est.firstPage(section) + cur.index,
              marked: bookmarksOn(cur).isNotEmpty,
              onToggle: () async {
                await toggleBookmarkHere();
                return marks(await repo.watchBookmarks(_bookId).first);
              },
            ),
      onDeleteBookmark: (b) => repo.delete([b.id]),
    );
  }

  void _toast(String text) =>
      showReaderToast(text, duration: const Duration(seconds: 1));

  // ---------------- 界面 ----------------

  @override
  Widget build(BuildContext context) => readerFrame((theme) {
    final pager = _pager, st = settings!;
    return [
      if (pager != null)
        Positioned.fill(
          child: ListenableBuilder(
            listenable: clock,
            builder: (context, _) => PageTurnView(
              key: turnKey,
              pager: pager,
              mode: st.effectiveTurnMode,
              rtl: st.rtl,
              autoRead: autoReadMode,
              spotlight: autoSpotlight,
              header: (r) => r.layout.content.title ?? widget.book.title,
              footer: _footer,
              footerLeft: st.clockBattery ? clock.text : '',
              noteIcon: notePenOnPage,
              menuOpen: menu,
              onDismissMenu: () => setMenu(false),
              onCenterTap: _toggleMenu,
              onEdge: _onEdge,
              onLongPress: longPressAt,
              onLongPressMove: longPressMove,
              onLongPressEnd: longPressEnd,
              onTapContent: tapContent,
              onTapFirst: dismissAiDock,
              marks: noteMarks,
              highlights: listenHighlights,
              decorations: pageDecorations,
              bookmark: bookmarkColorOn,
              chapterEndNote: (r) =>
                  chapterEndNote(_session?.percentOf(r.page.startOffset) ?? 0),
            ),
          ),
        ),
      ...noteLayers(theme),
      ...listenLayers(theme),
      ...autoReadLayers(theme),
      if (_covering)
        Positioned.fill(
          child: ColoredBox(
            color: theme.background,
            child: Center(child: Text(S.readerSwitchingEncoding)),
          ),
        ),
      if (_error != null) Center(child: Text(_error!)),
      if (menu) ...[
        Positioned(
          left: 8,
          right: 8,
          top: 8 + MediaQuery.paddingOf(context).top,
          child: ReaderTopBar(
            title: widget.book.title,
            author: widget.book.author,
            dark: theme.dark,
          ),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: _bottomBar(theme)),
      ],
    ];
  });

  String _footer(PageRef ref) {
    final s = _session;
    if (s == null) return '';
    final pct =
        '${(s.percentOf(ref.page.startOffset) * 100).toStringAsFixed(1)}%';
    return s.temporary ? pct : '${ref.index + 1}/${ref.pageCount}    $pct';
  }

  /// 换编码（TXT）：放在底部菜单里
  Widget? _encodingButton() {
    final s = _session;
    if (s == null) return null;
    return PopupMenuButton<TxtEncoding>(
      tooltip: S.readerEncoding,
      onSelected: _changeEncoding,
      itemBuilder: (_) => [
        PopupMenuItem<TxtEncoding>(
          enabled: false,
          child: Text(S.readerEncodingHint),
        ),
        for (final e in TxtEncoding.values)
          CheckedPopupMenuItem(
            value: e,
            checked: e == s.src.encoding,
            child: Text(e.label),
          ),
      ],
      child: ReaderToolButton(
        onPressed: null,
        icon: Icons.text_format,
        label: S.readerEncodingShort,
      ),
    );
  }

  Widget _bottomBar(ReaderTheme theme) {
    final s = _session, p = _pager;
    final pos = p?.position;
    final toc = s?.loadedToc;
    final building = s == null || !s.status.value.ready;
    return ReaderBottomBar(
      label: p?.current?.layout.content.title ?? '',
      percent: s == null || pos == null ? 0.0 : s.percentOf(pos.offset),
      dragLabel: s == null || toc == null
          ? null
          : (v) =>
                toc[TxtIndex(
                      toc,
                      fallback: false,
                    ).chapterAt(s.offsetOfPercent(v))]
                    .title,
      onJump: s == null ? null : (v) => unawaited(_jumpToPercent(v)),
      onToc: () => unawaited(_showToc()),
      onNotes: () {
        setMenu(false);
        showBookNotes();
      },
      onSettings: () {
        setMenu(false);
        unawaited(showReaderSettings(context, theme: theme, bookId: bookId));
      },
      onListen: listenMenuAction(),
      listening: listening,
      onAsk: askMenuAction(),
      onAutoRead: autoReadMenuAction(theme),
      autoReading: autoReading,
      extra: _encodingButton(),
      onPrevChapter: building ? null : () => _jumpChapter(-1),
      onNextChapter: building ? null : () => _jumpChapter(1),
      rtl: settings?.rtl ?? false,
    );
  }
}

/// TXT 目录：生成中显示进度，生成完显示列表。
class _TxtToc extends StatelessWidget {
  const _TxtToc({
    required this.session,
    required this.height,
    required this.list,
  });

  final TxtSession session;
  final double height;

  /// 目录读出来以后的列表
  final Widget Function(List<TxtChapter> all) list;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<IndexStatus>(
    valueListenable: session.status,
    builder: (context, st, _) {
      if (st.stage == IndexStage.failed) {
        return Center(child: Text(S.readerTocFailed));
      }
      if (!st.ready) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(S.readerTocBuilding((st.progress * 100).floor(), st.found)),
            ],
          ),
        );
      }
      return FutureBuilder<List<TxtChapter>>(
        future: session.toc(),
        builder: (context, snap) {
          final all = snap.data;
          if (all == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return list(all);
        },
      );
    },
  );
}

/// TXT 听书的内容来源：临时首屏读完时等目录生成好、换成正式章节，接着往下读（不重复读）。
class _TxtListenBook implements ListenBook {
  _TxtListenBook(this.view);

  final _TxtReaderViewState view;

  @override
  Future<SectionContent> content(int section) =>
      view._source!.sectionContent(section);

  @override
  Future<ContinueAt?> after(SectionContent c) async {
    final s = view._session;
    if (s == null || c.end >= s.src.length) return null;
    if (s.temporary) {
      if (!await view._waitIndexed()) return null;
      await view._ensureIndexed();
    }
    // 按位置找下一章（临时首屏和正式章节的序号不同，位置是一样的）；从读到的地方接着读
    return (section: await s.sectionAt(c.end), from: c.end);
  }

  @override
  Future<int?> sectionBefore(SectionContent c) async {
    final s = view._session;
    if (s == null || s.temporary || c.start <= s.src.bomLength) return null;
    return s.sectionAt(c.start - 1);
  }

  /// 超长章节切成的几块标题相同
  @override
  bool sameChapter(SectionContent a, SectionContent b) => a.title == b.title;
}
