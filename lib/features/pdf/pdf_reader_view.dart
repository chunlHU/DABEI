import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/resource_kind.dart';
import '../ai/ai_chat_sheet.dart';
import '../ai/ai_context.dart';
import '../ai/ai_data.dart';
import '../ai/ai_dock.dart';
import '../notes/marks.dart';
import '../notes/note_labels.dart';
import '../notes/note_repository.dart';
import '../notes/note_sheet.dart';
import '../notes/notes_list.dart';
import '../notes/paper_meta_page.dart';
import '../reader/reader_ai.dart' show spoilerGuardOf;
import '../reader/reader_chrome.dart';
import '../reader/reader_route.dart';
import '../reader/reader_system.dart';
import '../settings/reader_settings.dart';
import '../stats/reading_stats.dart';
import 'engine/pdf_engine.dart';
import 'pdf_ink.dart';
import 'pdf_note_store.dart';
import 'pdf_paper_meta.dart';
import 'pdf_prefs.dart';
import 'pdf_settings_sheet.dart';
import 'pdf_side_notes.dart';
import 'pdf_split.dart';
import 'pdf_surface.dart';
import 'pdf_tools.dart';

/// PDF 阅读：原样显示页面（PDFium 渲染），左右翻页或上下连续滚动，双指 / 双击放大。
///
/// - 点屏幕中间呼出底部菜单（和 TXT / EPUB 一样）：页码进度条、目录（PDF 自带的书签，没有就是页面缩略图）、
///   笔记、设置、自动阅读、AI 问答（读文字层里已读的部分）。
/// - 页面底部的编辑工具：框选摘录（框住的一块存成图片笔记）、涂鸦笔、橡皮；涂了的那一页自动生成一条"涂鸦"笔记。
/// - 平板横屏：左边一大半是 PDF，右边是这本书的笔记（左右可以在设置里换）。
/// 记住读到第几页、计入阅读时长。
class PdfReaderView extends ConsumerStatefulWidget {
  const PdfReaderView({super.key, required this.book, this.noteId});

  final Book book;

  /// 从笔记"跳到原文"打开时：翻到这条笔记所在的页并闪一下框
  final String? noteId;

  @override
  ConsumerState<PdfReaderView> createState() => _PdfReaderViewState();
}

class _PdfReaderViewState extends ConsumerState<PdfReaderView>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  PdfEngine? _engine;
  PdfImages? _images;
  String? _error;
  int _page = 0;
  bool _menu = false;
  final _decor = PdfDecor();
  final _surfaceKey = GlobalKey();
  final _system = ReaderSystemUi();
  ReadingTimer? _timer;
  Timer? _saveTimer;

  /// 关页面时还要保存页码、涂鸦：先拿好（dispose 里不能再用 ref）
  late final BookRepository _repo;
  late final PdfNoteStore _store;
  late final AiDockController _dock;

  /// PDF 自带的目录
  List<PdfTocEntry> _toc = const [];

  /// 每页的文字层（取过的；没有文字层是 null）
  final _texts = <int, PdfPageText?>{};

  /// 中间点了一下：等一会儿看是不是双击（双击放大），不是再开关菜单
  Timer? _tapWait;
  Offset? _tapAt;

  // ---------------- 编辑工具 ----------------

  PdfTool? _tool;

  /// 设置成折叠时，点小圆钮临时展开
  bool _toolsOpen = false;
  Color _pen = InkPens.colors.first;
  double _penWidth = InkPens.widths[1];

  /// 改了还没存的涂鸦页
  final _dirtyInk = <int>{};
  Timer? _inkTimer;
  Future<void> _inkSaving = Future.value();

  // ---------------- 笔记 ----------------

  StreamSubscription<List<Note>>? _notesSub;
  StreamSubscription<List<TextMark>>? _marksSub;
  List<Note> _notes = const [];
  bool _repaired = false;
  late String? _pendingNote = widget.noteId;
  Timer? _flashTimer;

  // ---------------- 固定宽度 ----------------

  /// 固定的左右范围（这本书的；null 是没固定）
  PdfCrop? _crop;
  bool _zoomHint = false;
  Timer? _zoomHintTimer;

  String get _cropKey => 'pdf.crop.$_bookId';

  Future<PdfCrop?> _loadCrop() async {
    final raw = await _repo.getSetting(_cropKey);
    if (raw == null) return null;
    try {
      return PdfCrop.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  /// 放大缩小过：右上角的按钮出现，最后一次缩放后停 4 秒
  void _onZoomed() {
    _zoomHintTimer?.cancel();
    _zoomHintTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _zoomHint = false);
    });
    if (!_zoomHint) setState(() => _zoomHint = true);
  }

  /// 把现在屏幕上左右看到的范围固定下来：以后缩到最小就是这样（还能再放大）
  void _lockWidth() {
    final s = _surface;
    final r = s?.pageRect(s.current);
    final crop = r == null ? null : PdfCrop.visible(r, s!.viewSize);
    if (crop == null) {
      unawaited(showToast(context, S.pdfFixWidthNeedZoom));
      return;
    }
    setState(() => _crop = crop);
    _onZoomed();
    unawaited(_repo.setSetting(_cropKey, jsonEncode(crop.toJson())));
    unawaited(showToast(context, S.pdfFixWidthDone));
  }

  // ---------------- 双栏切分 ----------------

  /// 这本书怎么切成左右两栏（null 是不切）。按书记在本机，不同步
  PdfSplit? _split;
  List<PdfSlice>? _slices;

  /// 设置面板上"双栏"跟着变
  final _splitOn = ValueNotifier(false);

  /// 现在看的是第几块（切分时一页两块），左下角的小图跟着变
  final _slice = ValueNotifier(0);

  String get _splitKey => 'pdf.split.$_bookId';

  Future<PdfSplit?> _loadSplit() async {
    final raw = await _repo.getSetting(_splitKey);
    if (raw == null) return null;
    try {
      return PdfSplit.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  void _applySplit(PdfSplit? split) {
    final engine = _engine;
    _split = split;
    _slices = split == null || engine == null
        ? null
        : split.slices(engine.pageCount);
    _splitOn.value = split != null;
    // 切换后停在这一页的左栏（surface 按页换算，和这里一致）
    _slice.value = split == null ? _page : 2 * _page;
  }

  /// 打开 / 关掉双栏切分：打开时按文字层找栏间空白（抽十来页，一般不到一秒）
  Future<void> _setSplit(bool on) async {
    final engine = _engine;
    if (engine == null || on == (_split != null)) return;
    if (!on) {
      setState(() => _applySplit(null));
      await _repo.deleteSetting(_splitKey);
      return;
    }
    _splitOn.value = true;
    final samples = <PdfPageText?>[
      for (final i in splitSamplePages(engine.pageCount)) await _pageText(i),
    ];
    if (!mounted) return;
    final split = detectSplit(samples);
    setState(() => _applySplit(split));
    await _repo.setSetting(_splitKey, jsonEncode(split.toJson()));
  }

  void _resetWidth() {
    setState(() => _crop = null);
    _onZoomed();
    unawaited(_repo.deleteSetting(_cropKey));
    unawaited(showToast(context, S.pdfFixWidthResetDone));
  }

  // ---------------- 自动阅读 ----------------

  bool _auto = false;
  Ticker? _ticker;
  Duration _lastTick = Duration.zero;
  Timer? _autoTimer;

  PdfSurface? get _surface => _surfaceKey.currentState as PdfSurface?;

  String get _bookId => widget.book.id;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(bookRepositoryProvider);
    _store = PdfNoteStore(
      db: ref.read(appDatabaseProvider),
      paths: ref.read(appPathsProvider),
      notes: ref.read(noteRepositoryProvider),
      bookId: _bookId,
    );
    _dock = ref.read(aiDockProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  /// 阅读页滑进来以后才进沉浸式全屏（滑动当中切换会卡一下）
  bool _entered = false;
  bool _enterWatched = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_enterWatched) return;
    _enterWatched = true;
    afterReaderEntered(context, () {
      _entered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    });
  }

  Future<void> _open() async {
    final file = widget.book.filePath;
    if (file == null) {
      setState(() => _error = S.pdfErrorBroken);
      return;
    }
    final path = ref.read(appPathsProvider).abs(file);
    final opener = ref.read(pdfEngineOpenerProvider);
    try {
      final engine = await opener(path);
      if (!mounted) {
        unawaited(engine.close());
        return;
      }
      final saved = await _repo.loadPdfPage(_bookId);
      final crop = await _loadCrop();
      final split = await _loadSplit();
      if (!mounted) {
        unawaited(engine.close());
        return;
      }
      setState(() {
        _engine = engine;
        _images = PdfImages(engine);
        _crop = crop;
        _page = (saved ?? 0).clamp(0, max(0, engine.pageCount - 1));
        // 在 _page 之后：左下角的小图按这一页算
        _applySplit(split);
      });
      final stats = ref.read(readingStatsRepositoryProvider);
      _timer = ReadingTimer(
        (start, ms, listening, delta) => stats.add(
          _bookId,
          startedAt: start,
          durationMs: ms,
          listening: listening,
          progressDelta: delta,
        ),
        percent: () => _percent,
      )..start();
      unawaited(
        engine.outline().then((toc) {
          if (mounted) setState(() => _toc = toc);
        }),
      );
      _notesSub = ref
          .read(noteRepositoryProvider)
          .watchBook(_bookId)
          .listen(_onNotes);
      _marksSub = ref
          .read(markRepositoryProvider)
          .watchBook(_bookId)
          .listen((_) => unawaited(_reloadInk()));
    } on PdfOpenError catch (e) {
      if (!mounted) return;
      setState(
        () => _error = switch (e.problem) {
          PdfOpenProblem.password => S.pdfErrorPassword,
          PdfOpenProblem.broken => S.pdfErrorBroken,
        },
      );
    }
  }

  double get _percent {
    final n = _engine?.pageCount ?? 0;
    return n <= 1 ? 1 : (_page + 1) / n;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _timer?.touch();
    } else if (state == AppLifecycleState.paused) {
      _timer?.stop();
      unawaited(_save());
      unawaited(_flushInk());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _splitOn.dispose();
    _slice.dispose();
    _tapWait?.cancel();
    _zoomHintTimer?.cancel();
    _saveTimer?.cancel();
    _flashTimer?.cancel();
    _autoTimer?.cancel();
    _ticker?.dispose();
    unawaited(_save());
    _timer?.stop();
    _system.exit();
    unawaited(_notesSub?.cancel());
    unawaited(_marksSub?.cancel());
    // 没存的涂鸦存好了再关 PDF（存的时候要渲染截图）
    final engine = _engine;
    unawaited(_flushInk().whenComplete(() => engine?.close()));
    _images?.dispose();
    _decor.dispose();
    final dock = _dock, id = _bookId;
    // 不能在拆界面的这一帧里改 provider
    unawaited(Future.microtask(() => dock.closeBook(id)));
    super.dispose();
  }

  Future<void> _save() async {
    final engine = _engine;
    if (engine == null) return;
    await _repo.savePdfPage(_bookId, _page, engine.pageCount);
  }

  void _onPage(int i) {
    if (i == _page) return;
    setState(() => _page = i);
    _timer?.touch();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(_save());
    });
  }

  /// 这一页属于目录里的哪一项
  PdfTocEntry? _chapterOf(int page) {
    PdfTocEntry? hit;
    for (final e in _toc) {
      if (e.page > page) break;
      hit = e;
    }
    return hit;
  }

  Future<PdfPageText?> _pageText(int page) async {
    if (_texts.containsKey(page)) return _texts[page];
    final engine = _engine;
    if (engine == null) return null;
    PdfPageText? t;
    try {
      t = await engine.pageText(page);
    } catch (_) {
      t = null;
    }
    _texts[page] = t;
    return t;
  }

  // ---------------- 翻页、菜单 ----------------

  void _turn(int dir) {
    _timer?.touch();
    final s = _surface;
    if (s == null) return;
    if (!s.turn(dir)) _showEdge(dir);
  }

  void _showEdge(int dir) => unawaited(
    showToast(
      context,
      dir > 0 ? S.readerLastPage : S.readerFirstPage,
      duration: const Duration(seconds: 1),
    ),
  );

  void _setMenu(bool open) {
    if (open == _menu) return;
    setState(() => _menu = open);
    _system.setMenuOpen(open);
  }

  void _jump(int page) {
    final n = _engine?.pageCount ?? 0;
    if (n == 0) return;
    final p = page.clamp(0, n - 1);
    _surface?.jumpTo(p);
    _onPage(p);
  }

  /// 点屏幕：左右翻页模式下左边三分之一上一页、右边下一页（马上翻，不等）；
  /// 点在摘录框上打开那条笔记；中间点一下开关菜单，点两下放大 / 还原。
  void _onTap(TapUpDetails d, double width) {
    _timer?.touch();
    final at = d.localPosition;
    if (_menu) {
      _setMenu(false);
      return;
    }
    final s = _surface;
    if (s == null) return;
    // 摘录框
    if (s.locate(at) case (final page, final pos)) {
      for (final b in _decor.boxes[page] ?? const <PdfBox>[]) {
        if (b.rect.contains(pos)) {
          final note = _notes.where((n) => n.id == b.noteId).firstOrNull;
          if (note != null) {
            unawaited(_openNote(note));
            return;
          }
        }
      }
    }
    final prefs = ref.read(pdfPrefsProvider);
    // 一页一页翻、左右连续时点左右两边翻页
    final paged = !prefs.scroll || prefs.horizontal;
    if (paged && !s.zoomed) {
      if (at.dx < width / 3) return _turn(-1);
      if (at.dx > width * 2 / 3) return _turn(1);
    }
    final first = _tapAt;
    if (_tapWait?.isActive ?? false) {
      _tapWait!.cancel();
      _tapAt = null;
      if (first != null && (first - at).distance < 60) {
        s.toggleZoom(at);
        setState(() {});
        return;
      }
    }
    _tapAt = at;
    _tapWait = Timer(const Duration(milliseconds: 260), () {
      _tapAt = null;
      if (mounted) _setMenu(true);
    });
  }

  // ---------------- 目录 ----------------

  Future<void> _showToc() async {
    _setMenu(false);
    final engine = _engine;
    if (engine == null) return;
    final level = await loadTocLevel(_repo, _bookId);
    if (!mounted) return;
    if (_toc.isEmpty) {
      unawaited(
        showTocSheet<int>(
          context,
          (ctx, height) => _PageGrid(
            engine: engine,
            current: _page,
            onPick: (p) => Navigator.pop(ctx, p),
          ),
        ).then((p) {
          if (p != null && mounted) _jump(p);
        }),
      );
      return;
    }
    final current = _toc.lastIndexWhere((e) => e.page <= _page);
    unawaited(
      showTocSheet<int>(
        context,
        // 左边一窄条页面缩略图（快速翻到某一页），右边是分级目录
        (ctx, height) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              // 横屏时屏幕很宽：缩略图一列最宽 120，不占太多地方
              width: (MediaQuery.sizeOf(ctx).width * 0.21).clamp(76.0, 120.0),
              child: _PageStrip(
                engine: engine,
                current: _page,
                onPick: (p) => Navigator.pop(ctx, p),
              ),
            ),
            VerticalDivider(
              width: hairlineWidth,
              thickness: hairlineWidth,
              color: ctx.palette.hairline,
            ),
            Expanded(
              child: TocList<int>(
                items: [
                  for (final e in _toc) TocItem(e.title, e.level, e.page),
                ],
                current: max(0, current),
                height: height,
                savedLevel: level,
                onLevel: (n) => unawaited(saveTocLevel(_repo, _bookId, n)),
              ),
            ),
          ],
        ),
      ).then((p) {
        if (p != null && mounted) _jump(p);
      }),
    );
  }

  /// 目录里的上一项 / 下一项（没有目录时不显示）
  void _jumpChapter(int dir) {
    if (_toc.isEmpty) return;
    final i = _toc.lastIndexWhere((e) => e.page <= _page);
    if (dir < 0) {
      // 不在这一项的第一页：先回到这一项开头
      final here = i >= 0 ? _toc[i].page : 0;
      if (here < _page) return _jump(here);
      if (i > 0) return _jump(_toc[i - 1].page);
      return _jump(0);
    }
    for (var k = i + 1; k < _toc.length; k++) {
      if (_toc[k].page > _page) return _jump(_toc[k].page);
    }
    _showEdge(1);
  }

  // ---------------- 笔记 ----------------

  void _onNotes(List<Note> notes) {
    if (!mounted) return;
    _notes = notes;
    _decor.boxes.clear();
    for (final n in notes) {
      final a = n.anchor?.pdf;
      if (a == null || n.tagList.contains(doodleNoteTag)) continue;
      (_decor.boxes[a.page] ??= []).add(
        PdfBox(
          n.id,
          a.rect,
          NoteColor.of(n.color)?.color ?? const Color(0xFF2E9C8F),
        ),
      );
    }
    _decor.changed();
    setState(() {});
    if (_pendingNote case final id?) {
      _pendingNote = null;
      final target = notes.where((n) => n.id == id).firstOrNull;
      if (target != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _jumpToNote(target);
        });
      }
    }
    unawaited(_repairOnce());
  }

  /// 打开后补画一次缺的笔记图片（同步来的笔记、另一台手机上改过的涂鸦）
  Future<void> _repairOnce() async {
    final engine = _engine;
    if (_repaired || engine == null) return;
    _repaired = true;
    final ink = await _store.loadInk();
    if (!mounted) return;
    await _store.repairImages(engine, _notes, ink);
  }

  /// 涂鸦（划线表）变了：别处删了涂鸦笔记、同步来了另一台手机的涂鸦。正在改的页不动
  Future<void> _reloadInk() async {
    final ink = await _store.loadInk();
    if (!mounted) return;
    final pages = {..._decor.ink.keys, ...ink.keys};
    for (final p in pages) {
      if (_dirtyInk.contains(p)) continue;
      final strokes = ink[p]?.strokes;
      if (strokes == null) {
        _decor.ink.remove(p);
      } else {
        _decor.ink[p] = [...strokes];
      }
    }
    _decor.changed();
  }

  void _onInkChanged(int page) {
    _dirtyInk.add(page);
    _inkTimer?.cancel();
    _inkTimer = Timer(const Duration(milliseconds: 900), () {
      unawaited(_flushInk());
    });
  }

  /// 存改过的涂鸦（一页一页排队存）
  Future<void> _flushInk() {
    _inkTimer?.cancel();
    final engine = _engine;
    if (_dirtyInk.isEmpty || engine == null) return _inkSaving;
    final pages = {..._dirtyInk};
    final strokes = {
      for (final p in pages) p: [...?_decor.ink[p]],
    };
    _dirtyInk.clear();
    final n = engine.pageCount;
    return _inkSaving = _inkSaving.then((_) async {
      for (final p in pages) {
        try {
          await _store.saveInk(
            engine,
            p,
            strokes[p]!,
            chapter: _chapterOf(p)?.title ?? S.pdfPageN(p + 1),
            percent: n <= 1 ? 1 : (p + 1) / n,
          );
        } catch (_) {
          // 存不了（PDF 已经关了）：下次打开时笔迹还在数据库里的旧样子
        }
      }
    });
  }

  Future<void> _openNote(Note note) async {
    final a = note.anchor?.pdf;
    final hasText = a != null && await _pageText(a.page) != null;
    if (!mounted) return;
    await showNoteSheet(
      context,
      note,
      extractText: hasText && !note.tagList.contains(doodleNoteTag)
          ? () async => (await _pageText(a.page))?.textIn(a.rect)
          : null,
    );
  }

  void _jumpToNote(Note note, {int tries = 0}) {
    final a = note.anchor?.pdf;
    if (a == null) return;
    final surface = _surface;
    if (surface == null) {
      // 页面还没摆出来（刚打开、刚换翻页方式）：等下一帧再跳
      if (tries < 20) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _jumpToNote(note, tries: tries + 1);
        });
      }
      return;
    }
    surface.jumpTo(a.page, focus: a.rect);
    _onPage(a.page);
    if (a.rect != fullPage) _flash(a.page, a.rect);
  }

  /// 框短闪两下：亮、灭、亮、灭（每段 [step]）
  void _flash(int page, Rect rect) {
    const step = Duration(milliseconds: 260);
    _flashTimer?.cancel();
    var tick = 0;
    void show(bool on) {
      _decor.flash = on ? (page, rect) : null;
      _decor.changed();
    }

    show(true);
    _flashTimer = Timer.periodic(step, (t) {
      tick++;
      show(tick.isEven);
      if (tick >= 3) t.cancel();
    });
  }

  void _showNotes() {
    _setMenu(false);
    unawaited(
      showBookNotesSheet(context, bookId: _bookId, onJump: _jumpToNote),
    );
  }

  // ---------------- 编辑工具 ----------------

  void _setTool(PdfTool? t) {
    if (t != null) {
      _stopAuto();
      _setMenu(false);
    }
    if (_tool == PdfTool.select || _tool == PdfTool.lasso || t == null) {
      _decor
        ..selection = null
        ..lasso = null
        ..changed();
    }
    if (t == null) unawaited(_flushInk());
    setState(() {
      _tool = t;
      if (t == null && !ref.read(pdfPrefsProvider).toolsExpanded) {
        _toolsOpen = false;
      }
    });
  }

  /// 框选好了，点了"摘录"：框住的一块存成图片，弹出新建笔记（自动进入编辑）
  Future<void> _excerpt() async {
    final sel = _decor.selection;
    final engine = _engine;
    if (sel == null || engine == null) return;
    final (page, rect) = sel;
    final lasso = _decor.lasso?.$2;
    _decor
      ..selection = null
      ..lasso = null
      ..changed();
    final png = await regionPng(engine, page, rect, lasso: lasso);
    final text = await _pageText(page);
    if (!mounted || png == null) return;
    final n = engine.pageCount;
    final saved = await showNewNoteSheet(
      context,
      (
        bookId: _bookId,
        anchor: NoteAnchor.pdfRegion(
          page,
          rect,
          chapter: _chapterOf(page)?.title ?? S.pdfPageN(page + 1),
          percent: n <= 1 ? 1 : (page + 1) / n,
        ),
        quote: '',
        kind: NoteKind.text,
      ),
      image: png,
      extractText: text == null ? null : () async => _textOf(text, rect, lasso),
    );
    if (!saved || !mounted) return;
    // 存好了：收起框选，回到阅读
    _setTool(null);
    unawaited(showToast(context, S.pdfExcerptSaved));
  }

  /// 框住 / 圈住的字
  static String _textOf(PdfPageText text, Rect rect, List<Offset>? lasso) {
    if (lasso == null || lasso.length < 3) return text.textIn(rect);
    final shape = lassoPath(
      lasso,
      const Rect.fromLTWH(0, 0, 1, 1),
      const Size(1, 1),
    );
    return text.textWhere(shape.contains);
  }

  /// 框选好了，点了"问AI"：框住的字当引用打开"问这本书"；扫描页没有字，就引用第几页
  Future<void> _askSelection() async {
    final sel = _decor.selection;
    if (sel == null) return;
    final (page, rect) = sel;
    final lasso = _decor.lasso?.$2;
    final text = await _pageText(page);
    if (!mounted) return;
    var quote = text == null ? '' : _textOf(text, rect, lasso);
    if (quote.trim().isEmpty) {
      unawaited(showToast(context, S.pdfAskNoText));
      quote = [?_chapterOf(page)?.title, S.pdfPageN(page + 1)].join(' ');
    }
    _setTool(null);
    _ask(quote: quote);
  }

  void _changePrefs(PdfPrefs Function(PdfPrefs) edit) =>
      unawaited(ref.read(pdfPrefsProvider.notifier).change(edit));

  // ---------------- 自动阅读 ----------------

  bool get _autoPaused => _menu || _tool != null;

  void _toggleAuto() {
    _setMenu(false);
    if (_auto) return _stopAuto();
    setState(() => _auto = true);
    _system.setAutoReading(true);
    final prefs = ref.read(pdfPrefsProvider);
    if (prefs.scroll) {
      _lastTick = Duration.zero;
      _ticker ??= createTicker(_onAutoTick);
      unawaited(_ticker!.start());
    } else {
      _autoTimer = Timer.periodic(prefs.pageInterval, (_) {
        if (_autoPaused) return;
        _timer?.touch();
        if (!(_surface?.turn(1) ?? false)) _stopAuto();
      });
    }
  }

  void _onAutoTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (_autoPaused || dt <= 0 || dt > 0.5) return;
    final speed = ref.read(pdfPrefsProvider).scrollPerSecond;
    if (!(_surface?.scrollBy(speed * dt) ?? false)) {
      _stopAuto();
      _showEdge(1);
    }
    // 每秒左右记一下还在读
    if (elapsed.inSeconds !=
        (elapsed - Duration(microseconds: (dt * 1e6).round())).inSeconds) {
      _timer?.touch();
    }
  }

  void _stopAuto() {
    if (!_auto) return;
    _ticker?.stop();
    _autoTimer?.cancel();
    _autoTimer = null;
    _system.setAutoReading(false);
    if (mounted) setState(() => _auto = false);
  }

  // ---------------- AI ----------------

  /// 问这本书：从当前页往前取文字层（扫描版没有文字，只能问书名、目录）；
  /// 这种资源类型关了防剧透时（文献默认关）也往后取
  void _ask({String? quote}) {
    _setMenu(false);
    final title = widget.book.title;
    final r = AiChatRequest(
      scope: AiChatStore.bookScope(_bookId),
      title: S.aiAskBook,
      subtitle: '《$title》',
      bookId: _bookId,
      emptyHint: S.aiBookEmpty,
      quick: S.aiBookQuick,
      quickPrompts: S.aiBookQuickPrompts,
      system: (q) async => bookSystemPrompt(await _collectAsk(), q),
    );
    unawaited(
      showAiChat(context, r, book: r, toggle: quote == null, quote: quote),
    );
  }

  Future<BookAskInfo> _collectAsk() async {
    const maxChars = 400000;
    const maxTime = Duration(seconds: 4);
    final guard = await spoilerGuardOf(ref, _bookId);
    final clock = Stopwatch()..start();
    Future<ReadSection?> section(int p) async {
      final text = (await _pageText(p))?.text.trim() ?? '';
      if (text.isEmpty) return null;
      return ReadSection(
        '${_chapterOf(p)?.title ?? ''} ${S.pdfPageN(p + 1)}'.trim(),
        text,
      );
    }

    final reversed = <ReadSection>[];
    var chars = 0;
    var p = _page;
    for (; p >= 0; p--) {
      if (chars >= maxChars || clock.elapsed > maxTime) break;
      final s = await section(p);
      if (s == null) continue;
      chars += s.text.length;
      reversed.add(s);
    }
    final after = <ReadSection>[];
    var q = _page + 1;
    final n = _engine?.pageCount ?? 0;
    if (!guard) {
      chars = 0;
      clock.reset();
      for (; q < n; q++) {
        if (chars >= maxChars || clock.elapsed > maxTime) break;
        final s = await section(q);
        if (s == null) continue;
        chars += s.text.length;
        after.add(s);
      }
    }
    return BookAskInfo(
      spoilerGuard: guard,
      after: after,
      toEnd: guard || q >= n,
      title: widget.book.title,
      author: widget.book.author,
      percent: _percent,
      chapter: _chapterOf(_page)?.title ?? S.pdfPageN(_page + 1),
      sections: reversed.reversed.toList(),
      fromStart: p < 0,
    );
  }

  // ---------------- 设置 ----------------

  Future<void> _showSettings(ReaderTheme theme, bool sideNotes) async {
    _setMenu(false);
    // 资源类型可能刚在书的详情里改过，按库里最新的算
    final book = await _repo.byId(_bookId) ?? widget.book;
    if (!mounted) return;
    await showPdfSettings(
      context,
      theme: theme,
      bookId: _bookId,
      sideNotes: sideNotes,
      split: _splitOn,
      onSplit: (v) => unawaited(_setSplit(v)),
      onPaperMeta: ResourceKind.of(book) == ResourceKind.paper
          ? _openPaperMeta
          : null,
    );
  }

  Future<void> _openPaperMeta() async {
    final book = await _repo.byId(_bookId) ?? widget.book;
    if (!mounted) return;
    final engine = _engine;
    await showPaperMetaPage(
      context,
      book,
      fromPdf: engine == null ? null : () => readPaperMeta(engine),
    );
  }

  // ---------------- 界面 ----------------

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(bookSettingsProvider(_bookId)).value ??
        const ReaderSettings();
    final prefs = ref.watch(pdfPrefsProvider);
    if (_entered) _system.apply(settings, onVolumeKey: _turn);
    final theme = settings.effectiveTheme(Theme.of(context).brightness);
    final size = MediaQuery.sizeOf(context);
    // 平板上（横竖屏都是）PDF 旁边带笔记栏
    final sideNotes = isTabletLayout(context) && _engine != null;
    final reader = _readerArea(theme, prefs, sideNotes);
    Widget body = reader;
    if (sideNotes) {
      final portrait = size.height > size.width;
      body = PdfNotesSplit(
        reader: reader,
        bookId: _bookId,
        page: _page,
        mode: prefs.notesModeFor(portrait: portrait),
        ratio: prefs.notesRatio,
        left: prefs.notesLeft,
        pageOnly: prefs.notesPageOnly,
        onMode: (m) => _changePrefs(
          (x) => portrait
              ? x.copyWith(notesModePortrait: m)
              : x.copyWith(notesMode: m),
        ),
        onRatio: (r) => _changePrefs((x) => x.copyWith(notesRatio: r)),
        onPageOnly: (v) => _changePrefs((x) => x.copyWith(notesPageOnly: v)),
        onOpen: (n) {
          // 点一下：翻到那一页，再打开这条笔记
          _jumpToNote(n);
          unawaited(_openNote(n));
        },
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyleFor(theme),
      child: PopScope(
        // 用着编辑工具时返回键先收起工具
        canPop: _tool == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _setTool(null);
        },
        child: Scaffold(backgroundColor: theme.background, body: body),
      ),
    );
  }

  Widget _readerArea(ReaderTheme theme, PdfPrefs prefs, bool sideNotes) {
    final engine = _engine, images = _images;
    final pad = MediaQuery.paddingOf(context);
    final tint = prefs.tintPages
        ? tintFilter(theme.background, theme.text)
        : null;
    Widget? surface;
    if (engine != null && images != null) {
      surface = prefs.scroll
          ? PdfScrollSurface(
              key: _surfaceKey,
              engine: engine,
              images: images,
              decor: _decor,
              initialPage: _page,
              interactive: _tool == null,
              onPage: _onPage,
              tint: tint,
              crop: _crop,
              onZoomed: _onZoomed,
              horizontal: prefs.horizontal,
              slices: _slices,
              onSlice: (i) => _slice.value = i,
            )
          : PdfPagedSurface(
              key: _surfaceKey,
              engine: engine,
              images: images,
              decor: _decor,
              initialPage: _page,
              interactive: _tool == null,
              onPage: _onPage,
              tint: tint,
              crop: _crop,
              onZoomed: _onZoomed,
              slices: _slices,
              onSlice: (i) => _slice.value = i,
            );
    }
    final toolsExpanded = prefs.toolsExpanded || _toolsOpen || _tool != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.background,
        image: switch (theme.textureAsset) {
          final asset? => DecorationImage(
            image: AssetImage(asset),
            fit: BoxFit.cover,
          ),
          null => null,
        },
      ),
      child: Stack(
        children: [
          if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.text),
                ),
              ),
            ),
          if (surface != null)
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, box) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _onTap(d, box.maxWidth),
                  child: surface,
                ),
              ),
            ),
          // 用编辑工具时盖一层：一根手指给工具，两根手指缩放拖动
          if (_tool != null && surface != null)
            Positioned.fill(
              child: PdfToolLayer(
                tool: _tool!,
                surface: () => _surface!,
                decor: _decor,
                pen: _pen,
                penWidth: _penWidth,
                onInkChanged: _onInkChanged,
                onSelected: (_, _) => setState(() {}),
              ),
            ),
          if ((_tool == PdfTool.select || _tool == PdfTool.lasso) &&
              _surface != null)
            Positioned.fill(
              child: PdfSelectionActions(
                surface: _surface!,
                decor: _decor,
                onCancel: () => _decor
                  ..selection = null
                  ..lasso = null
                  ..changed(),
                onConfirm: () => unawaited(_excerpt()),
                onAsk: () => unawaited(_askSelection()),
              ),
            ),
          // 缩放过：右上角"固定宽度 / 恢复默认"，停几秒自己收起
          // 切分时不用固定宽度（一栏本来就铺满屏幕宽）
          if (engine != null && _zoomHint && !_menu && _split == null)
            Positioned(
              right: 10 + pad.right,
              top: 8 + pad.top,
              child: _ZoomLockButtons(
                theme: theme,
                locked: _crop != null,
                onLock: _lockWidth,
                onReset: _crop == null ? null : _resetWidth,
              ),
            ),
          // 双栏切分：左下角一个小页面，标出现在看的是哪一栏；点一下换到另一栏
          if (engine != null && _split != null && !_menu)
            Positioned(
              left: 10 + pad.left,
              bottom: 6 + pad.bottom,
              child: ValueListenableBuilder(
                valueListenable: _slice,
                builder: (context, slice, _) => PdfColumnMap(
                  split: _split!,
                  right: slice.isOdd,
                  aspect: engine.pageSizes.isEmpty
                      ? 0.77
                      : engine.pageSizes[_page].width /
                            max(1, engine.pageSizes[_page].height),
                  ink: theme.text,
                  onTap: () => _surface?.jumpToSlice(slice ^ 1),
                ),
              ),
            ),
          // 页码（不呼出菜单时也有，淡淡的）
          if (engine != null && !_menu)
            Positioned(
              right: 16,
              bottom: 6 + pad.bottom,
              child: IgnorePointer(
                child: Text(
                  '${_page + 1} / ${engine.pageCount}',
                  style: TextStyle(fontSize: 11, color: theme.secondary),
                ),
              ),
            ),
          // 编辑工具：右边竖着一列（页码上面）
          if (engine != null && !_menu)
            Positioned(
              right: 12 + pad.right,
              bottom: 28 + pad.bottom,
              child: Align(
                alignment: Alignment.bottomRight,
                child: PdfToolBar(
                  tool: _tool,
                  vertical: prefs.toolsVertical,
                  expanded: toolsExpanded,
                  opacity: prefs.toolOpacity,
                  background: theme.background,
                  foreground: theme.text,
                  pen: _pen,
                  penWidth: _penWidth,
                  onTool: _setTool,
                  onExpand: prefs.toolsExpanded
                      ? null
                      : () => setState(() => _toolsOpen = !_toolsOpen),
                  onPen: (c) => setState(() => _pen = c),
                  onPenWidth: (w) => setState(() => _penWidth = w),
                ),
              ),
            ),
          if (_menu || _error != null)
            Positioned(
              left: 8,
              top: 8 + pad.top,
              child: ReaderBackButton(dark: theme.dark),
            ),
          if (_menu && engine != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ReaderBottomBar(
                label: [
                  ?_chapterOf(_page)?.title,
                  S.pdfPageOf(_page + 1, engine.pageCount),
                ].join('  '),
                percent: engine.pageCount <= 1
                    ? 1
                    : _page / (engine.pageCount - 1),
                dragLabel: (v) => S.pdfPageOf(
                  (v * (engine.pageCount - 1)).round() + 1,
                  engine.pageCount,
                ),
                onJump: engine.pageCount <= 1
                    ? null
                    : (v) => _jump((v * (engine.pageCount - 1)).round()),
                onToc: () => unawaited(_showToc()),
                onNotes: _showNotes,
                onSettings: () => unawaited(_showSettings(theme, sideNotes)),
                onAsk: _ask,
                onAutoRead: _toggleAuto,
                autoReading: _auto,
                onPrevChapter: _toc.isEmpty ? null : () => _jumpChapter(-1),
                onNextChapter: _toc.isEmpty ? null : () => _jumpChapter(1),
              ),
            ),
        ],
      ),
    );
  }
}

/// 没有目录（书签）的 PDF：页面缩略图，点一页跳过去
class _PageGrid extends StatefulWidget {
  const _PageGrid({
    required this.engine,
    required this.current,
    required this.onPick,
  });

  final PdfEngine engine;
  final int current;
  final ValueChanged<int> onPick;

  @override
  State<_PageGrid> createState() => _PageGridState();
}

class _PageGridState extends State<_PageGrid> {
  // 缩略图用自己的缓存，不挤掉阅读页正在用的大图
  late final _images = PdfImages(widget.engine);
  final _decor = PdfDecor();

  @override
  void dispose() {
    _images.dispose();
    _decor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            S.pdfNoToc,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final cols = max(3, (box.maxWidth / 140).floor());
              final w = (box.maxWidth - 16 * 2 - 12 * (cols - 1)) / cols;
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                controller: ScrollController(
                  initialScrollOffset: max(
                    0,
                    (widget.current ~/ cols) * (w * 1.45 + 30) - 60,
                  ),
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: w / (w * 1.45 + 22),
                ),
                itemCount: widget.engine.pageCount,
                itemBuilder: (context, i) {
                  final s = fitPage(
                    widget.engine.pageSizes[i],
                    Size(w, w * 1.45),
                  );
                  return GestureDetector(
                    onTap: () => widget.onPick(i),
                    child: Column(
                      children: [
                        Expanded(
                          child: Center(
                            child: Container(
                              width: s.width,
                              height: s.height,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: i == widget.current
                                      ? p.accent
                                      : p.hairline,
                                  width: i == widget.current ? 2 : 1,
                                ),
                              ),
                              child: PdfPageLayer(
                                page: i,
                                images: _images,
                                decor: _decor,
                                scale: 1,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${i + 1}',
                          style: TextStyle(fontSize: 11, color: p.inkSoft),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 目录左边的一窄条缩略图：竖着一页一页，当前页有框，点一页跳过去
class _PageStrip extends StatefulWidget {
  const _PageStrip({
    required this.engine,
    required this.current,
    required this.onPick,
  });

  final PdfEngine engine;
  final int current;
  final ValueChanged<int> onPick;

  @override
  State<_PageStrip> createState() => _PageStripState();
}

class _PageStripState extends State<_PageStrip> {
  // 缩略图用自己的缓存，不挤掉阅读页正在用的大图
  late final _images = PdfImages(widget.engine);
  final _decor = PdfDecor();

  @override
  void dispose() {
    _images.dispose();
    _decor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // 顶上的"缩略图"和右边的"目录"齐平；下面的列表单独裁切，滚上去不会盖住标题
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 4, 8),
          child: Text(
            S.pdfThumbs,
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Expanded(child: ClipRect(child: _list(p))),
      ],
    );
  }

  Widget _list(Palette p) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth - 20;
      final extent = w * 1.42 + 26;
      return ListView.builder(
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        itemExtent: extent,
        controller: ScrollController(
          initialScrollOffset: max(
            0,
            widget.current * extent - box.maxHeight * 0.3,
          ),
        ),
        itemCount: widget.engine.pageCount,
        itemBuilder: (context, i) {
          final s = fitPage(widget.engine.pageSizes[i], Size(w, w * 1.42));
          final here = i == widget.current;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onPick(i),
            child: Semantics(
              button: true,
              label: S.pdfPageN(i + 1),
              child: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: Container(
                        width: s.width,
                        height: s.height,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: here ? p.accent : p.hairline,
                            width: here ? 2 : 1,
                          ),
                        ),
                        child: PdfPageLayer(
                          page: i,
                          images: _images,
                          decor: _decor,
                          scale: 1,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  ExcludeSemantics(
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 11,
                        color: here ? p.accent : p.inkSoft,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// 缩放后右上角的两个小钮：把现在的左右宽度固定成最小缩放、恢复成整页
class _ZoomLockButtons extends StatelessWidget {
  const _ZoomLockButtons({
    required this.theme,
    required this.locked,
    required this.onLock,
    required this.onReset,
  });

  final ReaderTheme theme;
  final bool locked;
  final VoidCallback onLock;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    Widget pill(IconData icon, String label, VoidCallback onTap) => Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(left: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: theme.background.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: theme.text.withValues(alpha: 0.2),
              width: hairlineWidth * 2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: theme.text.withValues(alpha: 0.8)),
              const SizedBox(width: 5),
              ExcludeSemantics(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 12.5, color: theme.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onReset case final reset?)
          pill(Icons.fit_screen_rounded, S.pdfFixWidthReset, reset),
        pill(
          Icons.width_full_rounded,
          locked ? S.pdfFixWidthAgain : S.pdfFixWidth,
          onLock,
        ),
      ],
    );
  }
}

/// 双栏切分时左下角的小页面：两栏的位置，现在看的那一栏涂深；点一下换到另一栏
class PdfColumnMap extends StatelessWidget {
  const PdfColumnMap({
    super.key,
    required this.split,
    required this.right,
    required this.aspect,
    required this.ink,
    required this.onTap,
  });

  final PdfSplit split;

  /// 现在看的是右栏
  final bool right;

  /// 页面的宽高比
  final double aspect;
  final Color ink;
  final VoidCallback onTap;

  static const height = 34.0;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: right ? S.pdfSplitToLeft : S.pdfSplitToRight,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      // 点的范围比小图大一圈，好点
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: CustomPaint(
          size: Size(height * aspect.clamp(0.4, 1.6), height),
          painter: _ColumnMapPainter(split, right, ink),
        ),
      ),
    ),
  );
}

class _ColumnMapPainter extends CustomPainter {
  _ColumnMapPainter(this.split, this.right, this.ink);

  final PdfSplit split;
  final bool right;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final page = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    canvas
      ..drawRRect(page, Paint()..color = ink.withValues(alpha: 0.08))
      ..drawRRect(
        page,
        Paint()
          ..color = ink.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    Rect scaled(Rect r) => Rect.fromLTRB(
      r.left * size.width + 1.5,
      r.top * size.height + 2,
      r.right * size.width - 1.5,
      r.bottom * size.height - 2,
    );
    for (final (region, here) in [
      (split.leftRegion, !right),
      (split.rightRegion, right),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(scaled(region), const Radius.circular(1.5)),
        Paint()..color = ink.withValues(alpha: here ? 0.55 : 0.12),
      );
    }
  }

  @override
  bool shouldRepaint(_ColumnMapPainter old) =>
      old.split != split || old.right != right || old.ink != ink;
}
