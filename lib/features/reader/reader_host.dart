import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/book_repository.dart' show ReadingLocation;
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../platform/share_channel.dart';
import '../notes/marks.dart';
import '../notes/note_entry.dart';
import '../notes/note_export.dart' show showNoteCardSheet;
import '../notes/note_labels.dart';
import '../notes/note_pen_fab.dart';
import '../notes/note_repository.dart';
import '../notes/note_select.dart';
import '../notes/note_select_popup.dart';
import '../notes/note_sheet.dart';
import '../notes/notes_list.dart';
import '../notes/voice_recorder.dart';
import '../purify/hidden_sheet.dart';
import '../purify/purified_source.dart';
import '../purify/purifier.dart';
import '../purify/purify_repository.dart';
import '../settings/app_font.dart';
import '../settings/reader_fonts.dart';
import '../settings/reader_settings.dart';
import '../settings/system_weight.dart';
import '../stats/reading_stats.dart';
import '../sync/cloud_sync_controller.dart';
import '../sync/sync_store.dart';
import 'footnote_bubble.dart';
import 'page_turn_view.dart';
import 'reader_route.dart';
import 'reader_selection.dart';
import 'reader_system.dart';
import 'render/cjk_spacing.dart' show isHan;
import 'render/content.dart';
import 'render/layout.dart';
import 'render/page_painter.dart'
    show DecorationKind, PageDecoration, noteIconTapRect;
import 'render/pager.dart';
import 'render/paper_texture.dart';

/// TXT 和 EPUB 阅读页共用的部分：读阅读设置，算出排版参数和页面尺寸，设置变了就重新排版（位置不变），
/// 同步屏幕常亮、音量键、沉浸式全屏，按主题画外框。
mixin ReaderHost<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final readerSystem = ReaderSystemUi();
  final clock = ReaderClock();
  final turnKey = GlobalKey<PageTurnViewState>();

  /// 当前生效的设置、排版参数、页面尺寸（第一次构建后才有）
  ReaderSettings? settings;
  ReaderTypography? typography;
  PageGeometry? geometry;
  bool menu = false;

  /// 当前的净化规则（打开书时用，之后变了会重新排版）
  Purifier? purifier;
  String? _purifySig;

  BookPager? get pager;

  /// 这本书的 id（读净化规则用）
  String get bookId;

  /// 书名（判断是不是英文书；听书通知栏也用它）
  String get bookTitle;

  /// 英文书：书名里没有汉字、假名、韩文。正文选"系统字体"时，英文书用 Inter；
  /// 中文书仍然完全用系统字体，已调好的中文排版（行高、字重、标点）不受影响。
  late final bool latinBook = isLatinTitle(bookTitle);

  /// 包着净化的章节来源（打开书时由阅读页创建）
  PurifiedSource? get purifiedSource;

  /// 第一次知道页面尺寸和排版参数：打开书。
  void startReading();

  /// 跳到笔记所在的位置（从本书笔记列表点"跳到原文"）。
  Future<void> jumpToNote(NoteAnchor anchor);

  /// 笔记位置里的章节序号：EPUB 返回这一页属于第几章（spine），TXT 返回 null。
  int? noteSpineOf(PageRef page) => spineOfSection(page.section);

  /// EPUB：第 [section] 节属于第几章（spine）；TXT 返回 null（段落位置是全书唯一的字节偏移）。
  int? spineOfSection(int section) => null;

  /// 第 [section] 节里段落位置 [offset] 在全书的位置（0–1，记笔记时存快照）；TXT / EPUB 阅读页里覆盖
  double? percentAt(int section, int offset) => null;

  /// 第 [section] 节的章节名（记笔记时存快照）；默认从排好的几页里找
  String? sectionTitle(int section) {
    final p = pager;
    if (p == null) return null;
    for (final r in [p.current, p.previous, p.next]) {
      if (r != null && r.section == section) return r.layout.content.title;
    }
    return null;
  }

  /// 正在上下滚动着自动阅读（这时不两页并排）；自动阅读那里覆盖
  bool get scrollingPages => false;

  /// 设置变了（排版参数、净化由这里统一处理，阅读页处理其他的，例如 EPUB 排版方式）。
  /// 返回 true 表示内容本身变了，需要重新读取、排版。
  bool settingsChanged(ReaderSettings old, ReaderSettings now) => false;

  void setMenu(bool open) {
    readingTimer?.touch();
    if (open == menu) return;
    setState(() => menu = open);
    readerSystem.setMenuOpen(open);
  }

  // ---------------- 长按 ----------------

  /// 长按页面。选文字方式是"长按点选"时：选中手指处那一句，拉出操作栏（可以接着点选、拖动）；
  /// "长按拖选"时：选中手指处那个词，手指不松开接着拖（见 [longPressMove]）；
  /// 默认（右下角小笔）时长按什么也不做：朗读、标为广告、复制等都在选文字后的操作区里，
  /// 长按再弹一个菜单只会重复。
  Future<void> longPressAt(PageRef page, Offset point, Offset global) async {
    final mode = settings?.selectMode;
    if (mode == SelectMode.drag) {
      _spanBegin(page, point);
      return;
    }
    if (mode != SelectMode.longPress) return;
    final hit = page.layout.hitTest(page.page, point);
    if (hit == null) return;
    final (k, char) = hit;
    final para = page.layout.paragraphs[k];
    if (para.text.trim().isEmpty) return;
    unawaited(HapticFeedback.selectionClick());
    final sel = ReaderSelection()
      ..addSentence(page.section, para.offset, para.text, char);
    if (sel.isEmpty) return;
    _remember(page.section, para);
    _selection = sel;
    _preview = null;
    _startSelecting();
  }

  // ---------------- 长按拖选 ----------------

  /// 选文字方式是"长按拖选"时正在选（和 [selectingNote] 一起为 true）
  bool _span = false;

  /// 长按时选中的那个词（拖动时它一直在选区里）、选区的两头（[_lo] 在前）
  _SpanEnd? _wordLo, _wordHi, _lo, _hi;

  /// 手指还按着（长按后拖动，或者拖着拖柄）：先不弹菜单
  bool _spanDragging = false;

  /// 正在拖哪个拖柄（0 起点、1 终点）
  int? _handle;

  static int _cmpEnd(_SpanEnd a, _SpanEnd b) {
    if (a.page.section != b.page.section) {
      return a.page.section.compareTo(b.page.section);
    }
    if (a.para != b.para) return a.para.compareTo(b.para);
    return a.pos.compareTo(b.pos);
  }

  /// 长按：选中手指压着的那个词
  void _spanBegin(PageRef page, Offset point) {
    final hit = page.layout.charAt(page.page, point);
    if (hit == null) return;
    final (k, char) = hit;
    final para = page.layout.paragraphs[k];
    if (para.text.trim().isEmpty) return;
    final (s, e) = page.layout.wordAt(k, char);
    if (e <= s) return;
    unawaited(HapticFeedback.selectionClick());
    hideToast();
    _wordLo = _lo = (page: page, para: k, pos: s);
    _wordHi = _hi = (page: page, para: k, pos: e);
    _spanDragging = true;
    _handle = null;
    _span = true;
    selectingNote = true;
    _applySpan();
  }

  /// 长按后手指接着移动：选区从长按的那个词一直到手指处
  void longPressMove(Offset local) {
    if (!_span || !_spanDragging || _handle != null) return;
    final at = _spanEndAt(local);
    final lo = _wordLo, hi = _wordHi;
    if (at == null || lo == null || hi == null) return;
    if (_cmpEnd(at, lo) < 0) {
      _lo = at;
      _hi = hi;
    } else {
      _lo = lo;
      _hi = _cmpEnd(at, hi) > 0 ? at : hi;
    }
    _applySpan();
  }

  void longPressEnd() {
    if (!_span || !_spanDragging || _handle != null) return;
    _spanDragging = false;
    _selectionChanged();
  }

  /// 这一层坐标里的点对着哪一段的哪两个字之间；空白处返回 null
  _SpanEnd? _spanEndAt(Offset local) {
    final hit = turnKey.currentState?.pagePointAt(local);
    if (hit == null) return null;
    final (page, point) = hit;
    final at = page.layout.hitTest(page.page, point);
    if (at == null) return null;
    return (page: page, para: at.$1, pos: at.$2);
  }

  /// 在选区外再长按：从那里重新选
  void _spanRestart(Offset local) {
    final hit = turnKey.currentState?.pagePointAt(local);
    if (hit == null) return;
    _spanBegin(hit.$1, hit.$2);
  }

  void _handleStart(int which) {
    _handle = which;
    _spanDragging = true;
    _selectionChanged();
  }

  /// 拖拖柄：拖过了另一头就换成拖另一头（选区不会变成空的）
  void _handleMove(Offset local) {
    final which = _handle, lo = _lo, hi = _hi;
    final at = _spanEndAt(local);
    if (which == null || at == null || lo == null || hi == null) return;
    final other = which == 0 ? hi : lo;
    final c = _cmpEnd(at, other);
    if (c == 0) return;
    if (c < 0) {
      _lo = at;
      _hi = other;
      _handle = 0;
    } else {
      _lo = other;
      _hi = at;
      _handle = 1;
    }
    _applySpan();
  }

  void _handleEnd() {
    _handle = null;
    _spanDragging = false;
    _selectionChanged();
  }

  /// 两头之间的字换成选中的文字（可以跨段；上下滚动时可以跨两节）
  void _applySpan() {
    final lo = _lo, hi = _hi;
    if (lo == null || hi == null) return;
    final sel = ReaderSelection();
    void add(PageRef page, int from, int fromChar, int to, int toChar) {
      final paras = page.layout.paragraphs;
      final list = [
        for (final p in paras)
          p.painter == null || p.generated
              ? null
              : (offset: p.offset, text: p.text),
      ];
      sel.addSpan(page.section, list, from, fromChar, to, toChar);
      for (var k = max(0, from); k <= min(paras.length - 1, to); k++) {
        _remember(page.section, paras[k]);
      }
    }

    if (lo.page.section == hi.page.section) {
      add(lo.page, lo.para, lo.pos, hi.para, hi.pos);
    } else {
      add(lo.page, lo.para, lo.pos, 1 << 30, 0);
      add(hi.page, -1, 0, hi.para, hi.pos);
    }
    _selection = sel;
    _selectionChanged();
  }

  /// 选区一头那一行的竖条（这一层的坐标）：起点在第一个字的左边，终点在最后一个字的右边。
  /// 竖排时是横条（高度为 0）：起点在第一个字的上边，终点在最后一个字的下边
  Rect? _caretOf(_SpanEnd e, {required bool start}) {
    final layout = e.page.layout;
    final len = layout.paragraphs[e.para].text.length;
    final (s, t) = start
        ? (e.pos, min(len, e.pos + 1))
        : (max(0, e.pos - 1), e.pos);
    final boxes = layout.selectionBoxes(e.page.page, (
      start: (e.para, s),
      end: (e.para, t),
    ));
    if (boxes.isEmpty) return null;
    final b = start ? boxes.first : boxes.last;
    final view = turnKey.currentState;
    if (layout.vertical) {
      final y = start ? b.top : b.bottom;
      final a = view?.layerPointOf(e.page, Offset(b.left, y));
      final z = view?.layerPointOf(e.page, Offset(b.right, y));
      if (a == null || z == null) return null;
      return Rect.fromLTRB(min(a.dx, z.dx), a.dy, max(a.dx, z.dx), a.dy);
    }
    final x = start ? b.left : b.right;
    final top = view?.layerPointOf(e.page, Offset(x, b.top));
    if (top == null) return null;
    return Rect.fromLTWH(top.dx, top.dy, 0, b.height);
  }

  /// 从 [page] 的段落位置 [offset] 第 [char] 个字开始听书（由 [ReaderListen] 实现）。
  Future<void> startListening({
    required PageRef page,
    required int offset,
    int char = 0,
  });

  /// 把几段文字标为广告（这本书的净化规则，全书同样的文字立即隐藏），可以撤销。
  Future<void> _markAds(Iterable<String> texts) async {
    final repo = ref.read(purifyRepositoryProvider);
    final ids = <String>[];
    for (final t in {
      for (final t in texts) t.replaceAll(objectCharacter, '').trim(),
    }) {
      if (t.isEmpty) continue;
      final id = await repo.addText(t, bookId: bookId);
      if (id != null) ids.add(id);
    }
    if (ids.isEmpty || !mounted) return;
    // 净化开关关着时，新规则看不出效果：顺便打开
    if (settings?.purify == false) {
      await ref
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(purify: true));
    }
    if (!mounted) return;
    showReaderToast(
      S.markAdDone(ids.length),
      action: S.purifyUndo,
      onAction: () => unawaited(Future.wait(ids.map(repo.delete))),
    );
  }

  /// 复制（最多 [maxCopyChars] 字）
  Future<void> _copy(String text) async {
    final clean = text.replaceAll(objectCharacter, '').trim();
    if (clean.isEmpty) return;
    final cut = clean.length > maxCopyChars;
    await Clipboard.setData(
      ClipboardData(text: cut ? clean.substring(0, maxCopyChars) : clean),
    );
    if (!mounted) return;
    showReaderToast(cut ? S.copiedTrimmed(maxCopyChars) : S.copied);
  }

  /// 翻译：交给手机里的翻译应用；没有时复制下来，提示粘贴到翻译软件里
  Future<void> _translate(String text) async {
    final clean = text.replaceAll(objectCharacter, '').trim();
    if (clean.isEmpty) return;
    final cut = clean.length > maxCopyChars
        ? clean.substring(0, maxCopyChars)
        : clean;
    final ok = await SharePlatform.translate(cut, title: S.translateChooser);
    if (ok || !mounted) return;
    await Clipboard.setData(ClipboardData(text: cut));
    if (!mounted) return;
    showReaderToast(S.translateNone);
  }

  /// 阅读页的提示：显示在顶部，到时间自动消失（带"撤销"的 4 秒）
  void showReaderToast(
    String text, {
    String? action,
    VoidCallback? onAction,
    Duration? duration,
  }) => unawaited(
    showToast(
      context,
      text,
      action: action,
      onAction: onAction,
      duration: duration,
    ),
  );

  /// 点页面：点在笔记标记上时打开笔记；
  /// 点在"广"字标记上时弹出原文，可以"这不是广告，恢复显示"。
  bool tapContent(PageRef page, Offset point) {
    final note = page.layout.footnoteAt(page.page, point);
    if (note != null) {
      _showFootnote(page, note.$1, note.$2);
      return true;
    }
    // 点在记了笔记的字上：打开那条笔记（几条叠在一起时打开本书笔记）
    final hits = {
      for (final (n, r) in _notesOn(page))
        if (r.inflate(2).contains(point)) n.id: n,
    }.values.toList();
    if (hits.length == 1) {
      unawaited(showNoteSheet(context, hits.single));
      return true;
    }
    if (hits.length > 1) {
      showBookNotes();
      return true;
    }
    if (_selectMark(page, point)) return true;
    final hidden = page.layout.markerAt(page.page, point);
    if (hidden == null) return false;
    unawaited(_showHidden(hidden));
    return true;
  }

  /// 点在一条划线上：选中这条划线（一次划的几段一起），浮出和选文字一样的菜单，"划线"换成"删除划线"
  bool _selectMark(PageRef page, Offset point) {
    if (_marksByPara.isEmpty) return false;
    final hit = page.layout.charAt(page.page, point);
    if (hit == null) return false;
    final (k, char) = hit;
    final para = page.layout.paragraphs[k];
    if (para.generated) return false;
    final spine = noteSpineOf(page);
    final tapped = (_marksByPara[(spine, para.offset)] ?? const <TextMark>[])
        .where((m) {
          final (s, e) = markRange(m.anchor!, para.text.length);
          return s <= char && char < e;
        })
        .firstOrNull;
    if (tapped == null) return false;
    // 一次划的几段：同一时间、同样式、同颜色、同一章
    final group = [
      for (final m in _textMarks)
        if (m.anchor case final a?
            when a.spine == spine &&
                m.createdAt == tapped.createdAt &&
                m.style == tapped.style &&
                m.color == tapped.color)
          m,
    ];
    final paras = page.layout.paragraphs;
    int? indexOf(int offset) {
      final i = paras.indexWhere((p) => !p.generated && p.offset == offset);
      return i < 0 ? null : i;
    }

    _SpanEnd? lo, hi;
    for (final m in group) {
      final a = m.anchor!;
      final i = indexOf(a.start.offset);
      if (i == null) continue;
      final (s, e) = markRange(a, paras[i].text.length);
      final from = (page: page, para: i, pos: s);
      final to = (page: page, para: i, pos: e);
      if (lo == null || _cmpEnd(from, lo) < 0) lo = from;
      if (hi == null || _cmpEnd(to, hi) > 0) hi = to;
    }
    if (lo == null || hi == null || _cmpEnd(lo, hi) >= 0) return false;
    unawaited(HapticFeedback.selectionClick());
    hideToast();
    _wordLo = _lo = lo;
    _wordHi = _hi = hi;
    _spanDragging = false;
    _handle = null;
    _span = true;
    _editingMark = true;
    final at = turnKey.currentState?.layerPointOf(page, point);
    _spanAnchor = at == null
        ? null
        : Rect.fromCenter(center: at, width: 0, height: 24);
    selectingNote = true;
    _applySpan();
    return true;
  }

  /// 点划线选中时，两头都不在这一屏上：菜单对着点的地方放
  Rect? _spanAnchor;

  /// 正文按书籍自带的样式显示（EPUB 阅读页覆盖）：这时章节标题、章末不加装饰
  bool usesBookStyle(ReaderSettings s) => false;

  /// 注释的内容（EPUB 阅读页覆盖：书末注释要去别的文件里读）
  String? footnoteText(FootnoteRef ref) => ref.text;

  /// 点了注释标记：在它旁边浮出注释（[rect] 是标记在页面上的位置）
  void _showFootnote(PageRef page, FootnoteRef ref, Rect rect) {
    final view = turnKey.currentState;
    final box = turnKey.currentContext?.findRenderObject() as RenderBox?;
    final a = view?.layerPointOf(page, rect.topLeft);
    final b = view?.layerPointOf(page, rect.bottomRight);
    final anchor = box != null && a != null && b != null
        ? Rect.fromPoints(box.localToGlobal(a), box.localToGlobal(b))
        : rect;
    String? text;
    try {
      text = footnoteText(ref);
    } on Object {
      text = null;
    }
    unawaited(
      showFootnoteBubble(
        context,
        anchor: anchor,
        text: text ?? S.footnoteMissing,
      ),
    );
  }

  Future<void> _showHidden(HiddenText hidden) async {
    final restore = await showHiddenSheet(context, hidden);
    if (restore != true || !mounted) return;
    await ref
        .read(purifyRepositoryProvider)
        .allowTexts(hidden.text.split('\n'), bookId: bookId);
    if (!mounted) return;
    showReaderToast(S.hiddenRestored);
  }

  // ---------------- 笔记 ----------------

  /// 这本书的笔记（实时更新）
  List<Note> _notes = const [];

  /// 每一页上记了笔记的字（按页缓存，笔记变了清空）
  final _noteMarkCache = <String, List<(Note, Rect)>>{};

  /// 这一页记了笔记的字（页面坐标，一行一个框）：底下画一排小点
  List<Rect> noteMarks(PageRef page) => [
    for (final (_, r) in _notesOn(page)) r,
  ];

  List<(Note, Rect)> _notesOn(PageRef page) {
    if (_notes.isEmpty) return const [];
    if (_noteMarkCache.length > 64) _noteMarkCache.clear();
    return _noteMarkCache.putIfAbsent(page.key, () {
      final layout = page.layout;
      final spine = noteSpineOf(page);
      final notes = [
        for (final n in _notes)
          // 划线自动记的笔记（没写想法）不另画：划线本身就看得见
          if (n.hasText || !n.tagList.contains(markNoteTag))
            if (n.anchor case final a? when a.spine == spine) (n, a),
      ];
      if (notes.isEmpty) return const [];
      final out = <(Note, Rect)>[];
      final seen = <int>{};
      for (final f in page.page.fragments) {
        if (!seen.add(f.para)) continue;
        final p = layout.paragraphs[f.para];
        if (p.painter == null || p.generated) continue;
        final len = p.text.length;
        for (final (n, a) in notes) {
          if (p.offset < a.start.offset || p.offset > a.end.offset) continue;
          final s = p.offset == a.start.offset
              ? scaledChar(a.start.char, a.start.len, len)
              : 0;
          final e = p.offset == a.end.offset
              ? scaledChar(a.end.char, a.end.len, len)
              : len;
          if (e <= s) continue;
          for (final r in layout.selectionBoxes(page.page, (
            start: (f.para, s),
            end: (f.para, e),
          ))) {
            out.add((n, r));
          }
        }
      }
      return out;
    });
  }

  // ---------------- 选文字 ----------------

  /// 正在选文字（点了右下角的随笔记图标；或选文字方式是"长按"时长按了文字）
  bool selectingNote = false;

  /// 选中的文字；拖动中显示 [_preview]（松手后才算数）
  ReaderSelection _selection = ReaderSelection();
  ReaderSelection? _preview;

  /// 选区是点了一条已有的划线得来的：菜单里"划线"换成"删除划线"
  bool _editingMark = false;

  /// 选过的段落里哪些是标题（标为广告时跳过）
  final _titleParas = <(int, int)>{};

  /// 这本书的划线、波浪线、高亮，按（章节 spine，段落位置）分好
  List<TextMark> _textMarks = const [];
  Map<(int?, int), List<TextMark>> _marksByPara = const {};

  // ---------------- 书签 ----------------

  /// 这本书的书签（按加的先后）
  List<TextMark> _bookmarks = const [];
  List<TextMark> get bookmarks => _bookmarks;

  /// 每一页的书签颜色（按页缓存；书签变了清空）
  final _bookmarkCache = <String, Color?>{};

  /// 书签 [a] 在不在这一页上：同一章、页首位置落在这一页的几行里
  bool bookmarkOnPage(NoteAnchor a, PageRef ref) {
    if (a.spine != noteSpineOf(ref)) return false;
    final l = ref.layout;
    final pos = a.start;
    if (pos.offset < l.content.start || pos.offset >= l.content.end) {
      // TXT 的一节里段落位置是字节偏移，节的范围就是 [start, end)；EPUB 是本章的字符偏移
      return false;
    }
    if (locateLine(l.paragraphs, pos.offset, pos.char, pos.len) == null) {
      return false;
    }
    return l.pageOf(pos.offset, pos.char, pos.len) == ref.index;
  }

  /// 这一页有书签时书签的颜色（有几个时取最早加的那个）
  Color? bookmarkColorOn(PageRef ref) {
    if (_bookmarks.isEmpty) return null;
    if (_bookmarkCache.length > 64) _bookmarkCache.clear();
    return _bookmarkCache.putIfAbsent(ref.key, () {
      for (final m in _bookmarks) {
        final a = m.anchor;
        if (a != null && bookmarkOnPage(a, ref)) return bookmarkColorOf(m);
      }
      return null;
    });
  }

  /// 这一页上的书签
  List<TextMark> bookmarksOn(PageRef ref) => [
    for (final m in _bookmarks)
      if (m.anchor case final a? when bookmarkOnPage(a, ref)) m,
  ];

  /// 这一页开头的位置（加书签用）：页首那段的位置、第几个字，带上这一页开头的一句和章节名
  NoteAnchor? pageStartAnchor(PageRef ref) {
    final l = ref.layout;
    final page = ref.page;
    final paras = l.paragraphs;
    final k = paras.indexWhere(
      (p) => !p.generated && p.offset == page.startOffset,
    );
    final len = k < 0 ? 0 : paras[k].text.length;
    final pos = ParaPosition(page.startOffset, page.startChar, len);
    // 这一页开头的一句（不够长时接上后面几段）
    final words = StringBuffer();
    if (k >= 0) {
      words.write(paras[k].text.substring(page.startChar.clamp(0, len)));
      for (var j = k + 1; j < paras.length && words.length < 30; j++) {
        if (!paras[j].generated) words.write(' ${paras[j].text}');
      }
    }
    var label = words.toString().replaceAll(RegExp(r'[\s　￼]+'), ' ').trim();
    if (label.length > NoteAnchor.contextChars) {
      label = label.substring(0, NoteAnchor.contextChars);
    }
    final spine = noteSpineOf(ref);
    return NoteAnchor(
      start: pos,
      end: pos,
      spine: spine,
      suffix: label.isEmpty ? null : label,
      chapter: l.content.title,
      percent: percentAt(ref.section, page.startOffset),
    );
  }

  /// 当前这一页加书签；已经有了就移除。返回现在这一页有没有书签
  Future<bool> toggleBookmarkHere() async {
    final ref = pager?.current;
    if (ref == null) return false;
    final repo = this.ref.read(markRepositoryProvider);
    final here = bookmarksOn(ref);
    if (here.isNotEmpty) {
      await repo.delete([for (final m in here) m.id]);
      showReaderToast(S.bookmarkRemoved);
      return false;
    }
    final a = pageStartAnchor(ref);
    if (a == null) return false;
    await repo.addBookmark(
      bookId,
      a,
      avoidColor: _bookmarks.isEmpty ? null : _bookmarks.last.color,
    );
    showReaderToast(S.bookmarkAdded);
    return true;
  }

  /// 每一页的装饰（按页缓存；选中的字、划线变了清空）
  final _decoCache = <String, List<PageDecoration>>{};

  void _selectionChanged() {
    _decoCache.clear();
    setState(() {});
  }

  void _remember(int section, LaidOutParagraph p) {
    if (p.isTitle) _titleParas.add((section, p.offset));
  }

  /// 拖动中的框（页面坐标，按页记；上下滚动时可能跨两页）：页面上这里不蒙
  Map<String, Rect> _dragBands = const {};

  /// 选文字时蒙层的颜色（深色主题深一点）
  bool _veilDark = false;

  /// 进入选文字：底部还停着的提示条（比如"已清除划线"）先收起，免得盖住操作栏
  void _startSelecting() {
    hideToast();
    selectingNote = true;
    _selectionChanged();
  }

  void _endSelecting() {
    // 选区里划过线（可能换过样式）：没有划线了的"划线"笔记现在去掉
    if (_markSnapshot != null) {
      _markSnapshot = null;
      final marks = ref.read(markRepositoryProvider);
      final notes = ref.read(noteRepositoryProvider);
      unawaited(
        ref
            .read(appDatabaseProvider)
            .transaction(() => marks.dropEmptyMarkNotes(bookId, notes)),
      );
    }
    _editingMark = false;
    _markedThisSelection = false;
    _lastPick = null;
    _selection = ReaderSelection();
    _preview = null;
    _dragBands = const {};
    _titleParas.clear();
    selectingNote = false;
    _span = false;
    _spanDragging = false;
    _handle = null;
    _wordLo = _wordHi = _lo = _hi = null;
    _spanAnchor = null;
    _selectionChanged();
  }

  /// 这一页要画的选中、划线、波浪线、高亮、选文字时的蒙层（页面坐标）
  List<PageDecoration> pageDecorations(PageRef page) {
    final sel = selectingNote ? (_preview ?? _selection) : null;
    if (_marksByPara.isEmpty && sel == null) return const [];
    if (_decoCache.length > 64) _decoCache.clear();
    return _decoCache.putIfAbsent(page.key, () {
      final layout = page.layout;
      final spine = noteSpineOf(page);
      final groups = <(DecorationKind, Color), List<Rect>>{};
      void add(DecorationKind kind, Color color, int k, int s, int e) {
        if (e <= s) return;
        final boxes = layout.selectionBoxes(page.page, (
          start: (k, s),
          end: (k, e),
        ));
        if (boxes.isNotEmpty) (groups[(kind, color)] ??= []).addAll(boxes);
      }

      final seen = <int>{};
      for (final f in page.page.fragments) {
        if (!seen.add(f.para)) continue;
        final p = layout.paragraphs[f.para];
        if (p.painter == null || p.generated) continue;
        for (final m in _marksByPara[(spine, p.offset)] ?? const <TextMark>[]) {
          final (s, e) = markRange(m.anchor!, p.text.length);
          add(_kindOf(m.markStyle), m.markColor.color, f.para, s, e);
        }
        if (sel == null) continue;
        for (final (s, e) in sel.rangesOf(page.section, p.offset)) {
          add(DecorationKind.selection, NoteColors.green, f.para, s, e);
        }
      }
      // 选文字时整页蒙一层，选中的字和拖动的框里不蒙（长按拖选不蒙，像多数阅读 App）
      if (sel != null && !_span) {
        groups[(DecorationKind.veil, veilColor(dark: _veilDark))] = [
          ...?groups[(DecorationKind.selection, NoteColors.green)],
          ?_dragBands[page.key],
        ];
      }
      // 先画高亮，再画选中（盖在高亮上面看得出），再画线，最后蒙层
      final keys = groups.keys.toList()
        ..sort((a, b) => _paintOrder(a.$1).compareTo(_paintOrder(b.$1)));
      return [for (final k in keys) PageDecoration(k.$1, k.$2, groups[k]!)];
    });
  }

  static int _paintOrder(DecorationKind k) => switch (k) {
    DecorationKind.highlight => 0,
    DecorationKind.selection => 1,
    DecorationKind.line => 2,
    DecorationKind.wave => 3,
    DecorationKind.veil => 4,
  };

  static DecorationKind _kindOf(MarkStyle s) => switch (s) {
    MarkStyle.line => DecorationKind.line,
    MarkStyle.wave => DecorationKind.wave,
    MarkStyle.highlight => DecorationKind.highlight,
  };

  /// 随笔记入口和选文字层，放在翻页区域上面、菜单下面。
  /// 不显示时什么都不放：放一个空的非定位子组件会让 Stack 缩成 0×0，点不到页面。
  List<Widget> noteLayers(ReaderTheme theme) {
    final s = settings, g = geometry;
    if (s == null || g == null || pager == null) return const [];
    if (_veilDark != theme.dark) {
      _veilDark = theme.dark;
      _decoCache.clear();
    }
    if (selectingNote) {
      final pieces = _markPieces();
      final actions = _selectionActions(pieces);
      if (_span) {
        final lo = _lo, hi = _hi;
        return [
          Positioned.fill(
            child: SpanSelectOverlay(
              start: lo == null ? null : _caretOf(lo, start: true),
              end: hi == null ? null : _caretOf(hi, start: false),
              dragging: _spanDragging,
              actions: actions,
              onCancel: _endSelecting,
              onLongPressStart: _spanRestart,
              onLongPressMove: longPressMove,
              onLongPressEnd: longPressEnd,
              onHandleStart: _handleStart,
              onHandleMove: _handleMove,
              onHandleEnd: _handleEnd,
              anchor: _spanAnchor,
            ),
          ),
        ];
      }
      final bounds = _preview == null ? _selectionBounds() : null;
      return [
        Positioned.fill(
          child: TextSelectOverlay(
            selectedChars: (_preview ?? _selection).length,
            vertical: pager?.current?.layout.vertical ?? false,
            onTap: _selectTap,
            onDrag: _selectDrag,
            onDragEnd: _selectDragEnd,
            onPage: (dir) => turnKey.currentState?.turn(dir),
            onCancel: _endSelecting,
            // 两页并排时取消按键放在两页中间
            cancelRect: NoteEntryTarget.cancelRectIn(
              g.spread ? Size(g.size.width * 2, g.size.height) : g.size,
              g.body.bottom,
            ),
            dark: theme.dark,
            actions: actions,
            selectionBounds: bounds?.rect,
            selectionCenterX: bounds?.centerX,
          ),
        ),
      ];
    }
    if (!showNoteIcon || menu) return const [];
    // 平板：浮在书页上的小圆按钮，可以拖动
    if (isTabletLayout(context)) {
      return [
        Positioned.fill(
          child: NotePenLayer(
            onTap: _startSelecting,
            left: s.penLeft,
            y: s.penY,
            dark: theme.dark,
            onMoved: (left, y) => unawaited(
              ref
                  .read(readerSettingsProvider.notifier)
                  .change((s) => s.copyWith(penLeft: left, penY: y)),
            ),
          ),
        ),
      ];
    }
    // 手机：小笔画在页面上（跟着翻页），这里只放透明的点击区域。
    // 两页并排时只画在右页上（右边空着时画在左页上）
    final cur = pager?.current;
    final onRight = cur != null && pager!.rightOf(cur) != null;
    return [
      Positioned.fromRect(
        rect: noteIconTapRect(g.body).translate(onRight ? g.size.width : 0, 0),
        child: NoteEntryTarget(onTap: _startSelecting),
      ),
    ];
  }

  /// 选中文字后能做的事（三种选文字方式的浮动菜单共用）
  SelectionActions _selectionActions(
    List<({int? spine, int offset, int start, int end, int len})> pieces,
  ) => SelectionActions(
    onMark: (style, color) => unawaited(_applyMark(style, color, keep: true)),
    lastMark: parseLastMark(settings?.lastMark),
    onTextNote: () => unawaited(_noteFromSelection(NoteKind.text)),
    onVoiceNote: () => unawaited(_noteFromSelection(NoteKind.voice)),
    onExcerpt: () => unawaited(_excerpt()),
    onAsk: () {
      final text = _selection.text.replaceAll(objectCharacter, '').trim();
      _endSelecting();
      if (text.isNotEmpty) askAbout(text);
    },
    onCopy: () {
      final text = _selection.text;
      _endSelecting();
      unawaited(_copy(text));
    },
    onTranslate: SharePlatform.translateSupported
        ? () {
            final text = _selection.text;
            _endSelecting();
            unawaited(_translate(text));
          }
        : null,
    onMarkAd: () {
      final texts = [
        for (final p in _selection.pieces)
          if (!_titleParas.contains((p.section, p.offset))) p.text,
      ];
      _endSelecting();
      unawaited(_markAds(texts));
    },
    onClear: marksOverlapping(_textMarks, pieces).isEmpty
        ? null
        : () => unawaited(_clearMarks()),
    editingMark: _editingMark,
  );

  /// 设置里存的"上一次划线"（样式:颜色）；认不出时用红色直线
  static (MarkStyle, MarkColor) parseLastMark(String? v) {
    final parts = (v ?? '').split(':');
    final style = MarkStyle.values
        .where((s) => s.name == parts.first)
        .firstOrNull;
    if (style == null || parts.length != 2) {
      return (MarkStyle.line, MarkColor.red);
    }
    final color = MarkColor.of(parts[1]);
    final choices = MarkColor.choicesFor(style);
    return (style, choices.contains(color) ? color : choices.first);
  }

  /// 选中文字点了"问 AI"（由 [ReaderAi] 实现）：打开问这本书，带上这段引用
  void askAbout(String quote);

  /// 选中的字在这一屏上占的范围（选文字层的坐标）：浮动菜单放在它旁边
  /// 浮动菜单对着的地方（这一层的坐标）：最后一次点选、拖选的那几个字（还选着时），
  /// 没有就是整个选区；和它所在那一页的左右中线（两页并排时菜单放在那一页上）
  ({Rect rect, double centerX})? _selectionBounds() {
    final view = turnKey.currentState, p = pager;
    final cur = p?.current;
    if (view == null || p == null || cur == null || _selection.isEmpty) {
      return null;
    }
    ({Rect rect, double centerX})? collect(
      bool Function(int section, int offset, int s, int e) wanted,
    ) {
      Rect? out;
      double? centerX;
      for (final page in {cur, ?p.rightOf(cur), ?p.next}) {
        final layout = page.layout;
        final seen = <int>{};
        for (final f in page.page.fragments) {
          if (!seen.add(f.para)) continue;
          final para = layout.paragraphs[f.para];
          if (para.painter == null || para.generated) continue;
          for (final (s, e) in _selection.rangesOf(page.section, para.offset)) {
            if (!wanted(page.section, para.offset, s, e)) continue;
            for (final b in layout.selectionBoxes(page.page, (
              start: (f.para, s),
              end: (f.para, e),
            ))) {
              final a = view.layerPointOf(page, b.topLeft);
              final z = view.layerPointOf(page, b.bottomRight);
              if (a == null || z == null) continue;
              final r = Rect.fromPoints(a, z);
              out = out == null ? r : out.expandToInclude(r);
              // 最后放进来的那一页说了算（最后点的字在后面那一页上）
              centerX = view
                  .layerPointOf(page, Offset(layout.geometry.size.width / 2, 0))
                  ?.dx;
            }
          }
        }
      }
      if (out == null) return null;
      return (rect: out, centerX: centerX ?? out.center.dx);
    }

    final last = _lastPick;
    if (last != null) {
      final hit = collect(
        (section, offset, s, e) =>
            section == last.section &&
            last.offsets.contains(offset) &&
            (last.range == null || (s < last.range!.$2 && e > last.range!.$1)),
      );
      if (hit != null) return hit;
    }
    return collect((_, _, _, _) => true);
  }

  /// 显示随笔记入口：开着"显示随笔记图标"、选文字方式是"右下角点按"时
  bool get showNoteIcon {
    final s = settings;
    return s != null && s.noteBall && s.selectMode == SelectMode.tap;
  }

  /// 小笔画在页面右下角（手机）；平板上换成浮着的小圆按钮（见 [noteLayers]）
  bool get notePenOnPage => showNoteIcon && !isTabletLayout(context);

  /// 点了一下：点在没选中的字上选整段，点在选中的字上取消那一句
  void _selectTap(Offset local) {
    if (_markedThisSelection) {
      _endSelecting();
      return;
    }
    final hit = turnKey.currentState?.pagePointAt(local);
    if (hit == null) return;
    final (page, point) = hit;
    final at = page.layout.hitTest(page.page, point);
    if (at == null) return;
    final (k, char) = at;
    final p = page.layout.paragraphs[k];
    if (p.text.trim().isEmpty) return;
    _remember(page.section, p);
    _selection.toggleAt(page.section, p.offset, p.text, char);
    // 浮动菜单跟着最后点的那一句（跨段、跨页选时也一样）；点掉了的不算
    _lastPick = _selection.contains(page.section, p.offset, char)
        ? (
            section: page.section,
            offsets: {p.offset},
            range: sentenceRange(p.text, char),
          )
        : null;
    _selectionChanged();
  }

  /// 最后一次点选、拖选的地方：哪一节、哪几段（点选时还有那一句在段里的范围）。
  /// 浮动菜单放在它旁边，而不是整个选区的中间——两页并排、选了几处时菜单不会跑到屏幕正中
  ({int section, Set<int> offsets, (int, int)? range})? _lastPick;

  /// 这次选中以后点过"划线"：再点页面就是看完了，收起选区（不再接着选下一句）
  bool _markedThisSelection = false;

  /// 拖动中：从 [from] 拖到 [to]（这一层的坐标）上下经过的段落整段选上（左右铺满），松手后才算数
  void _selectDrag(Offset from, Offset to) {
    final view = turnKey.currentState;
    if (view == null) return;
    if (pager?.current?.layout.vertical ?? false) {
      return _selectDragAcross(view, from, to);
    }
    final top = view.pagePointAt(Offset(from.dx, min(from.dy, to.dy)));
    final bottom = view.pagePointAt(Offset(from.dx, max(from.dy, to.dy)));
    if (top == null || bottom == null) return;
    final next = _selection.copy();
    final dragged = <int>{};
    void addOn(PageRef page, double y1, double y2) {
      for (final k in page.layout.paragraphsIn(page.page, y1, y2)) {
        final p = page.layout.paragraphs[k];
        _remember(page.section, p);
        next.addParagraph(page.section, p.offset, p.text);
        if (page.section == bottom.$1.section) dragged.add(p.offset);
      }
    }

    // 拖动的框（左右铺满，和选文字层画的框一样宽）
    Rect band(PageRef page, double y1, double y2) {
      final w = page.layout.geometry.size.width;
      return Rect.fromLTRB(
        TextSelectOverlay.bandInset,
        y1,
        w - TextSelectOverlay.bandInset,
        y2,
      );
    }

    if (top.$1.key == bottom.$1.key) {
      addOn(top.$1, top.$2.dy, bottom.$2.dy);
      _dragBands = {top.$1.key: band(top.$1, top.$2.dy, bottom.$2.dy)};
    } else {
      // 上下滚动时拖过了两页
      addOn(top.$1, top.$2.dy, double.infinity);
      addOn(bottom.$1, double.negativeInfinity, bottom.$2.dy);
      _dragBands = {
        top.$1.key: band(top.$1, top.$2.dy, top.$1.layout.geometry.size.height),
        bottom.$1.key: band(bottom.$1, 0, bottom.$2.dy),
      };
    }
    _preview = next;
    _lastPick = dragged.isEmpty
        ? null
        : (section: bottom.$1.section, offsets: dragged, range: null);
    _selectionChanged();
  }

  /// 竖排：左右拖过的段落整段选上（上下铺满）。两页并排时可以从一页拖到另一页
  void _selectDragAcross(PageTurnViewState view, Offset from, Offset to) {
    final a = view.pagePointAt(Offset(min(from.dx, to.dx), from.dy));
    final b = view.pagePointAt(Offset(max(from.dx, to.dx), from.dy));
    if (a == null || b == null) return;
    final next = _selection.copy();
    final dragged = <int>{};
    void addOn(PageRef page, double x1, double x2) {
      for (final k in page.layout.paragraphsIn(page.page, x1, x2)) {
        final p = page.layout.paragraphs[k];
        _remember(page.section, p);
        next.addParagraph(page.section, p.offset, p.text);
        if (page.section == b.$1.section) dragged.add(p.offset);
      }
    }

    Rect band(PageRef page, double x1, double x2) {
      final h = page.layout.geometry.size.height;
      return Rect.fromLTRB(
        x1,
        TextSelectOverlay.bandInset,
        x2,
        h - TextSelectOverlay.bandInset,
      );
    }

    if (a.$1.key == b.$1.key) {
      addOn(a.$1, a.$2.dx, b.$2.dx);
      _dragBands = {a.$1.key: band(a.$1, a.$2.dx, b.$2.dx)};
    } else {
      final w = a.$1.layout.geometry.size.width;
      addOn(a.$1, a.$2.dx, double.infinity);
      addOn(b.$1, double.negativeInfinity, b.$2.dx);
      _dragBands = {
        a.$1.key: band(a.$1, a.$2.dx, w),
        b.$1.key: band(b.$1, 0, b.$2.dx),
      };
    }
    _preview = next;
    _lastPick = dragged.isEmpty
        ? null
        : (section: b.$1.section, offsets: dragged, range: null);
    _selectionChanged();
  }

  void _selectDragEnd() {
    if (_preview case final p?) _selection = p;
    _preview = null;
    _dragBands = const {};
    _selectionChanged();
  }

  /// 选中的几截，带上章节序号（spine）：和划线比较、存划线用
  List<({int? spine, int offset, int start, int end, int len})> _markPieces() =>
      [
        for (final p in _selection.pieces)
          (
            spine: spineOfSection(p.section),
            offset: p.offset,
            start: p.start,
            end: p.end,
            len: p.len,
          ),
      ];

  /// 划直线、波浪线、高亮。同一类（直线和波浪线算一类）原来的划线：选中的地方换成新的，没选中的地方留着。
  /// 划的同时自动记一条"划线"类别的笔记；同一段文字已经有了就用原来那条（换颜色、换样式不会多出一条）。
  ///
  /// [keep]：浮动菜单里点的"划线"：选区留着，菜单上面换样式、颜色时再调一次。
  /// 第一次划之前记下选区里原来的划线（[_markSnapshot]），之后每次换都先恢复成原来的样子再划，
  /// 所以换样式只换掉这次划的：高亮过的字再划直线、换成波浪线，高亮还在。
  Future<void> _applyMark(
    MarkStyle style,
    MarkColor color, {
    bool keep = false,
  }) async {
    final pieces = _markPieces();
    final draft = _draftOf(NoteKind.text);
    if (!keep) _endSelecting();
    if (keep && pieces.isNotEmpty) _markedThisSelection = true;
    if (pieces.isEmpty) return;
    final mark = '${style.name}:${color.name}';
    if (settings?.lastMark != mark) {
      unawaited(
        ref
            .read(readerSettingsProvider.notifier)
            .change((s) => s.copyWith(lastMark: mark)),
      );
    }
    bool under(MarkStyle s) => s != MarkStyle.highlight;
    final marks = ref.read(markRepositoryProvider);
    // 剪掉旧划线、写新划线、建"划线"笔记放在一个事务里：中途出错就全部不改，
    // 不会出现旧划线没了、新的又没写上
    await _inTransaction(() async {
      var fresh = await marks.listBook(bookId);
      if (keep) {
        final before = _markSnapshot;
        if (before == null) {
          _markSnapshot = _insideOf(marksOverlapping(fresh, pieces), pieces);
        } else {
          // 换样式、颜色：先恢复成第一次划之前的样子
          await _cutMarks(pieces, (_) => true, from: fresh);
          for (final m in before) {
            await marks.add(
              bookId,
              [m.anchor],
              m.style,
              m.color,
              noteId: m.noteId,
              createdAt: m.createdAt,
            );
          }
          fresh = await marks.listBook(bookId);
        }
      }
      await _cutMarks(
        pieces,
        (m) => under(m.markStyle) == under(style),
        from: fresh,
      );
      final noteId = await _markNoteFor(draft);
      await marks.add(
        bookId,
        [
          for (final p in pieces)
            NoteAnchor(
              spine: p.spine,
              start: ParaPosition(p.offset, p.start, p.len),
              end: ParaPosition(p.offset, p.end, p.len),
            ),
        ],
        style,
        color,
        noteId: noteId,
      );
      // 被新划线整个盖掉的旧划线，它们的"划线"笔记（没写想法的）去掉；
      // 选区还留着时（还可能换回去）等选区收起再去掉
      if (!keep) {
        await marks.dropEmptyMarkNotes(
          bookId,
          ref.read(noteRepositoryProvider),
        );
      }
    });
  }

  /// 选区里原来的划线在选区里面的那几截（样式、颜色、笔记、时间照旧）
  static List<
    ({
      NoteAnchor anchor,
      MarkStyle style,
      MarkColor color,
      String? noteId,
      int createdAt,
    })
  >
  _insideOf(
    List<TextMark> old,
    List<({int? spine, int offset, int start, int end, int len})> pieces,
  ) => [
    for (final m in old)
      for (final p in pieces)
        if (p.spine == m.anchor!.spine && p.offset == m.anchor!.start.offset)
          if (markRange(m.anchor!, p.len) case (final s, final e)
              when max(s, p.start) < min(e, p.end))
            (
              anchor: NoteAnchor(
                spine: p.spine,
                start: ParaPosition(p.offset, max(s, p.start), p.len),
                end: ParaPosition(p.offset, min(e, p.end), p.len),
              ),
              style: m.markStyle,
              color: m.markColor,
              noteId: m.noteId,
              createdAt: m.createdAt,
            ),
  ];

  /// 这次选中后第一次划线之前，选区里原来的划线（见 [_applyMark]）
  List<
    ({
      NoteAnchor anchor,
      MarkStyle style,
      MarkColor color,
      String? noteId,
      int createdAt,
    })
  >?
  _markSnapshot;

  /// 划线的几步一起做；失败时什么都不改，提示再试一次
  Future<bool> _inTransaction(Future<void> Function() body) async {
    try {
      await ref.read(appDatabaseProvider).transaction(body);
      return true;
    } catch (_) {
      if (mounted) showReaderToast(S.markSaveFailed);
      return false;
    }
  }

  /// 这次划线对应的"划线"笔记：同一段文字（位置完全一样）已经有一条就用它，没有就新建（类别"划线"、固定的颜色）
  Future<String?> _markNoteFor(NoteDraft? draft) async {
    if (draft == null) return null;
    final same = _notes
        .where(
          (n) => n.tagList.contains(markNoteTag) && n.anchor == draft.anchor,
        )
        .firstOrNull;
    if (same != null) return same.id;
    return ref
        .read(noteRepositoryProvider)
        .add(
          bookId: bookId,
          kind: NoteKind.text,
          anchor: draft.anchor,
          quote: draft.quote,
          tags: const [markNoteTag],
          color: markNoteColor.name,
        );
  }

  /// 清除选中的地方的划线、波浪线、高亮（划线整个清掉了的，它的"划线"笔记也去掉；自己写了想法的留着）
  Future<void> _clearMarks() async {
    final pieces = _markPieces();
    _endSelecting();
    final ok = await _inTransaction(() async {
      await _cutMarks(pieces, (_) => true);
      await ref
          .read(markRepositoryProvider)
          .dropEmptyMarkNotes(bookId, ref.read(noteRepositoryProvider));
    });
    if (ok && mounted) showReaderToast(S.marksCleared);
  }

  /// 早期版本划的线还没有"划线"笔记：翻到那里（段落排好了、知道原文）时补上。
  /// 一次划线的几截（同一时间、同样式、同颜色、同一章）合成一条笔记。
  bool _backfilling = false;
  Future<void> _backfillMarkNotes() async {
    if (_backfilling || !mounted) return;
    final orphans = [
      for (final m in _textMarks)
        if (m.noteId == null && m.anchor != null) m,
    ];
    final p = pager;
    if (orphans.isEmpty || p == null) return;
    final refs = [p.current, p.previous, p.next].nonNulls.toList();
    String? textOf(int? spine, int offset) {
      for (final r in refs) {
        if (spineOfSection(r.section) != spine) continue;
        for (final para in r.layout.paragraphs) {
          if (!para.generated && para.offset == offset) return para.text;
        }
      }
      return null;
    }

    final groups = <(int, String, String, int?), List<TextMark>>{};
    for (final m in orphans) {
      (groups[(m.createdAt, m.style, m.color, m.anchor!.spine)] ??= []).add(m);
    }
    _backfilling = true;
    try {
      final notes = ref.read(noteRepositoryProvider);
      final marks = ref.read(markRepositoryProvider);
      for (final g in groups.values) {
        g.sort((a, b) {
          final x = a.anchor!, y = b.anchor!;
          return x.start.offset != y.start.offset
              ? x.start.offset.compareTo(y.start.offset)
              : x.start.char.compareTo(y.start.char);
        });
        final parts = <String>[];
        for (final m in g) {
          final a = m.anchor!;
          final text = textOf(a.spine, a.start.offset);
          if (text == null) break;
          final (st, en) = markRange(a, text.length);
          parts.add(text.substring(st, max(st, en)));
        }
        if (parts.length != g.length) continue; // 还没翻到这里
        final first = g.first.anchor!, last = g.last.anchor!;
        final anchor = NoteAnchor(
          spine: first.spine,
          start: first.start,
          end: last.end,
        );
        final quote = parts.join('\n').replaceAll(objectCharacter, '').trim();
        if (quote.isEmpty) continue;
        final same = _notes
            .where((n) => n.tagList.contains(markNoteTag) && n.anchor == anchor)
            .firstOrNull;
        final id =
            same?.id ??
            await notes.add(
              bookId: bookId,
              kind: NoteKind.text,
              anchor: anchor,
              quote: quote.length > maxQuoteChars
                  ? '${quote.substring(0, maxQuoteChars)}……'
                  : quote,
              tags: const [markNoteTag],
              color: markNoteColor.name,
              createdAt: g.first.createdAt,
            );
        await marks.attach(g.map((m) => m.id), id);
        if (!mounted) return;
      }
    } finally {
      _backfilling = false;
    }
  }

  /// 去掉 [pieces] 范围里（[which] 那几类的）划线；一条划线超出选中范围的部分另存一条留着
  Future<void> _cutMarks(
    List<({int? spine, int offset, int start, int end, int len})> pieces,
    bool Function(TextMark m) which, {
    List<TextMark>? from,
  }) async {
    final repo = ref.read(markRepositoryProvider);
    final old = marksOverlapping(
      (from ?? _textMarks).where(which).toList(),
      pieces,
    );
    if (old.isEmpty) return;
    await repo.delete(old.map((m) => m.id));
    for (final m in old) {
      final a = m.anchor!;
      final same = [
        for (final p in pieces)
          if (p.spine == a.spine && p.offset == a.start.offset) p,
      ];
      final len = same.first.len;
      final rest = subtractRanges(markRange(a, len), [
        for (final p in same) (p.start, p.end),
      ]);
      if (rest.isEmpty) continue;
      await repo.add(
        bookId,
        [
          for (final (s, e) in rest)
            NoteAnchor(
              spine: a.spine,
              start: ParaPosition(a.start.offset, s, len),
              end: ParaPosition(a.start.offset, e, len),
            ),
        ],
        m.markStyle,
        m.markColor,
        // 剩下的几截还是原来那次划线：对应的笔记、时间不变
        noteId: m.noteId,
        createdAt: m.createdAt,
      );
    }
  }

  /// 选中的文字做成笔记草稿：位置从选中的第一截到同一章里的最后一截；原文最多 [maxQuoteChars] 字
  NoteDraft? _draftOf(NoteKind kind) {
    final pieces = _selection.pieces;
    if (pieces.isEmpty) return null;
    final first = pieces.first;
    final spine = spineOfSection(first.section);
    final last = pieces.lastWhere((p) => spineOfSection(p.section) == spine);
    final text = _selection.text;
    // 原文前后的上下文、章节名、位置（书的文件变了时靠原文重新找到位置；导出时显示章节和百分比）
    String clean(String t) => t.replaceAll(objectCharacter, '');
    final firstText = _selection.paragraphText(first.section, first.offset);
    final lastText = _selection.paragraphText(last.section, last.offset);
    const n = NoteAnchor.contextChars;
    return (
      bookId: bookId,
      anchor: NoteAnchor(
        spine: spine,
        start: ParaPosition(first.offset, first.start, first.len),
        end: ParaPosition(last.offset, last.end, last.len),
        prefix: firstText == null
            ? null
            : clean(firstText.substring(max(0, first.start - n), first.start)),
        suffix: lastText == null
            ? null
            : clean(
                lastText.substring(
                  last.end,
                  min(lastText.length, last.end + n),
                ),
              ),
        chapter: sectionTitle(first.section)?.trim(),
        percent: percentAt(first.section, first.offset),
      ),
      quote: text.length > maxQuoteChars
          ? '${text.substring(0, maxQuoteChars)}……'
          : text,
      kind: kind,
    );
  }

  /// 文字笔记弹出输入框；语音笔记直接开始录
  Future<void> _noteFromSelection(NoteKind kind) async {
    final draft = _draftOf(kind);
    _endSelecting();
    if (draft == null) return;
    if (kind == NoteKind.voice) {
      await showVoiceRecorder(context, draft);
      return;
    }
    final saved = await showNewNoteSheet(context, draft);
    if (!saved || !mounted) return;
    showReaderToast(S.noteSaved);
  }

  /// 摘录：直接存成"摘录"类别、明黄色的笔记
  Future<void> _excerpt() async {
    final draft = _draftOf(NoteKind.text);
    _endSelecting();
    if (draft == null) return;
    final repo = ref.read(noteRepositoryProvider);
    final id = await repo.add(
      bookId: bookId,
      kind: NoteKind.text,
      anchor: draft.anchor,
      quote: draft.quote,
      tags: const [excerptTag],
      color: excerptColor.name,
    );
    if (!mounted) return;
    showReaderToast(
      S.excerptSaved,
      action: S.excerptShare,
      onAction: () => unawaited(_shareExcerpt(id)),
    );
  }

  /// 摘录后点了提示里的"分享卡片"：直接打开这条摘录的书摘卡片
  Future<void> _shareExcerpt(String noteId) async {
    final note = await ref.read(noteRepositoryProvider).byId(noteId);
    if (note == null || !mounted) return;
    final book = await ref.read(bookRepositoryProvider).byId(bookId);
    if (!mounted) return;
    await showNoteCardSheet(context, [(note: note, book: book)]);
  }

  /// 从当前页第一个字开始听（由 [ReaderListen] 实现）
  Future<void> startListeningHere();

  /// 本书笔记（阅读菜单底部的"笔记"）。
  void showBookNotes() => unawaited(
    showBookNotesSheet(
      context,
      bookId: bookId,
      onJump: (note) {
        final a = note.anchor;
        if (a != null) unawaited(jumpToNote(a));
      },
    ),
  );

  // ---------------- 其他设备的进度 ----------------

  StreamSubscription<RemoteProgress?>? _remoteSub;
  RemoteProgress? _remote;
  int? _remoteShown;
  SyncStore? _syncStore;
  CloudSyncController? _cloud;

  // ---------------- 阅读计时（阅读统计） ----------------

  ReadingTimer? readingTimer;
  BookPager? _timedPager;

  /// 这本书以前一共读了多久（毫秒）
  int _bookReadMs = 0;

  /// 章末印章旁边那行字：读到这一章末尾时全书的进度 [percent]（0–1）、一共用了多久、有几条笔记
  String chapterEndNote(double percent) => S.chapterEndStats(
    '${(percent * 100).toStringAsFixed(1)}%',
    formatReadingTime(_bookReadMs + (readingTimer?.pendingMs ?? 0)),
    _notes.length,
  );

  /// 正在听书（听书时一直计时）；ReaderListen 里覆盖
  bool get timerListening => false;

  /// 现在读到全书的百分之几（0–1；还没打开好时 null），算阅读字数用；TXT / EPUB 阅读页里覆盖
  double? get currentPercent => null;

  void _touchTimer() {
    readingTimer?.touch();
    if (_textMarks.any((m) => m.noteId == null)) {
      unawaited(_backfillMarkNotes());
    }
  }

  /// 切到后台：不在听书就停止计时；回到前台接着计时。
  void hostLifecycle(AppLifecycleState state) {
    final t = readingTimer;
    if (t == null) return;
    if (state == AppLifecycleState.resumed) {
      t.touch();
    } else if (state == AppLifecycleState.paused && !timerListening) {
      t.stop();
    }
  }

  /// 书打开了（阅读页打开成功后调用）：开始留意其他设备的进度、开始计时。
  void bookOpened() {
    final stats = ref.read(readingStatsRepositoryProvider);
    final id = bookId;
    readingTimer ??= ReadingTimer(
      (start, ms, listening, delta) => stats.add(
        id,
        startedAt: start,
        durationMs: ms,
        listening: listening,
        progressDelta: delta,
      ),
      percent: () => currentPercent,
    )..start();
    final p = pager;
    if (!identical(p, _timedPager)) {
      _timedPager?.removeListener(_touchTimer);
      _timedPager = p?..addListener(_touchTimer);
    }
    // 其他设备的进度：只有开着同步时才会有（没开同步时这里一直是空的）
    if (_remoteSub == null) {
      final store = ref.read(syncStoreProvider);
      _syncStore = store;
      _cloud = ref.read(cloudSyncProvider.notifier);
      _remoteSub = store.watchRemoteProgress(bookId).listen((r) {
        _remote = r;
        unawaited(_promptRemote());
      });
    }
    unawaited(_promptRemote());
  }

  /// [loc] 所在的章节名（提示"其他设备读到了第几章"用）；不知道时返回 null。
  Future<String?> chapterTitleAt(ReadingLocation loc) async => null;

  /// 其他设备读到了更后面（或别的地方）：提示"是否跳转"，不直接跳。
  /// 跳不跳都只提示这一次。
  Future<void> _promptRemote() async {
    final r = _remote;
    if (r == null || !mounted || pager?.position == null) return;
    if (_remoteShown == r.updatedAt) return;
    _remoteShown = r.updatedAt;
    String? title;
    try {
      title = await chapterTitleAt(r.location);
    } catch (_) {
      title = null;
    }
    if (!mounted) return;
    final loc = r.location;
    await showToast(
      context,
      S.remoteProgress(S.remoteProgressWhere(title, (r.percent * 100).round())),
      duration: const Duration(seconds: 10),
      action: S.remoteProgressJump,
      onAction: () => unawaited(
        jumpToNote(NoteAnchor(start: loc.pos, end: loc.pos, spine: loc.spine)),
      ),
    );
    await _syncStore?.clearRemoteProgress(bookId);
  }

  // ---------------- 进场 ----------------

  bool _entered = false;
  bool _enterWatched = false;

  /// 阅读页滑进来的动画走完了没有（没走完时登记一下，走完了重画）
  bool _readerEntered() {
    if (_entered) return true;
    if (!_enterWatched) {
      _enterWatched = true;
      var now = true;
      afterReaderEntered(context, () {
        _entered = true;
        if (!now && mounted) setState(() {});
      });
      now = false;
    }
    return _entered;
  }

  // ---------------- 正文字体 ----------------

  bool _waitingFont = false;
  bool _waitingLatin = false;

  /// 设置里选的字体：加载好了返回字体族名；下载好但没加载时开始加载（加载完重画）；没下载返回 null（用系统字体）。
  String? _fontFamily(ReaderSettings s) => _loadedFamily(
    readerFontOf(s.fontId),
    () => _waitingFont,
    (v) => _waitingFont = v,
  );

  /// 设置里选的英文字体（同上；null = 英文跟着正文字体）
  String? _latinFamily(ReaderSettings s) => _loadedFamily(
    readerFontOf(s.latinFontId),
    () => _waitingLatin,
    (v) => _waitingLatin = v,
  );

  String? _loadedFamily(
    ReaderFont? font,
    bool Function() waiting,
    void Function(bool) setWaiting,
  ) {
    if (font == null) return null;
    final store = ref.read(fontStoreProvider);
    if (store.isLoaded(font)) return font.family;
    if (!store.isReady(font)) return null;
    if (!waiting()) {
      setWaiting(true);
      unawaited(
        store.ensureLoaded(font).whenComplete(() {
          setWaiting(false);
          if (mounted) setState(() {});
        }),
      );
    }
    return null;
  }

  // ---------------- 背景图 ----------------

  bool _waitingPaper = false;

  /// 主题的背景图：解码好了直接返回；没解码时开始解码（好了重画），先返回 null（用纯色）。
  ui.Image? _paper(ReaderTheme theme) {
    final asset = theme.textureAsset;
    if (asset == null) return null;
    final done = PaperTextures.get(asset);
    if (done != null) return done;
    if (!_waitingPaper) {
      _waitingPaper = true;
      unawaited(
        PaperTextures.load(asset).whenComplete(() {
          _waitingPaper = false;
          if (mounted) setState(() {});
        }),
      );
    }
    return null;
  }

  void disposeHost() {
    readingTimer?.stop();
    _timedPager?.removeListener(_touchTimer);
    readerSystem.exit();
    clock.dispose();
    unawaited(_remoteSub?.cancel());
    // 离开阅读页：把刚才的进度、笔记传上去（等进度先存好）
    _cloud?.syncSoon();
  }

  /// 阅读页外框：主题背景、状态栏图标颜色、菜单配色；[children] 是叠在一起的各层。
  Widget readerFrame(List<Widget> Function(ReaderTheme theme) children) {
    // 这本书实际用的设置：全局设置 + 这本书单独调过的排版
    final s = ref.watch(bookSettingsProvider(bookId)).value;
    final rules = ref.watch(purifyRulesProvider(bookId)).value;
    if (s == null || rules == null) {
      // 设置、净化规则还在读取（几毫秒）：先画空白背景，不开书，免得用默认设置排一遍再重排
      return const ColoredBox(color: Color(0xFFFBFAF7));
    }
    final notes = ref.watch(bookNotesProvider(bookId)).value ?? const [];
    _bookReadMs = ref.watch(bookReadingMsProvider(bookId)).value ?? 0;
    if (!identical(notes, _notes)) {
      _notes = notes;
      _noteMarkCache.clear();
    }
    final bookmarks =
        ref.watch(bookBookmarksProvider(bookId)).value ?? const [];
    if (!identical(bookmarks, _bookmarks)) {
      _bookmarks = bookmarks;
      _bookmarkCache.clear();
    }
    final marks = ref.watch(bookMarksProvider(bookId)).value ?? const [];
    if (!identical(marks, _textMarks)) {
      _textMarks = marks;
      if (marks.any((m) => m.noteId == null)) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => unawaited(_backfillMarkNotes()),
        );
      }
      _marksByPara = {
        for (final m in marks)
          if (m.anchor case final a?) (a.spine, a.start.offset): <TextMark>[],
      };
      for (final m in marks) {
        if (m.anchor case final a?) {
          _marksByPara[(a.spine, a.start.offset)]!.add(m);
        }
      }
      _decoCache.clear();
    }
    final sig = '${s.purify}|${s.purifyMarker}|${rules.signature}';
    final purifyChanged = sig != _purifySig;
    if (purifyChanged) {
      _purifySig = sig;
      purifier = rules.purifier(enabled: s.purify, showMarkers: s.purifyMarker);
    }
    // 跟着 App 的颜色模式（白天 / 夜晚 / 跟随系统）
    final brightness = Theme.of(context).brightness;
    final theme = s.effectiveTheme(brightness);
    final family = _fontFamily(s);
    final latinFamily = _latinFamily(s);
    final paper = _paper(theme);
    if (geometry == null && !_readerEntered()) {
      // 阅读页还在滑进来：先只画一张纸，滑完了再排版、开书、进沉浸式全屏（放在滑动当中会卡一下）
      return ColoredBox(color: theme.background);
    }
    if (geometry == null &&
        ((family == null && _waitingFont) ||
            (latinFamily == null && _waitingLatin) ||
            (paper == null && _waitingPaper))) {
      // 选了下载好的字体但还没加载进来、背景图还没解码好（几十毫秒）：先画空白，好了再开书，
      // 免得先排一遍再重排
      return ColoredBox(color: theme.background);
    }
    final uiFont = ref.watch(uiFontFamilyProvider);
    final t = s.typography(
      brightness,
      // 系统字体时英文书用 Inter，中文书用系统字体
      fontFamily: family ?? (latinBook ? latinFontFamily : null),
      latinFamily: latinFamily,
      uiFontFamily: uiFont,
      systemWeight: ref.watch(systemWeightProvider).effective,
      texture: paper,
      bookStyle: usesBookStyle(s),
      bookId: bookId,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyleFor(theme),
      child: Theme(
        // 菜单、面板等书正文以外的字都用界面字体
        data: theme.dark
            ? AppTheme.dark(fontFamily: uiFont)
            : AppTheme.light(fontFamily: uiFont),
        child: Scaffold(
          // 弹出键盘（写文字笔记）时页面不跟着缩：缩了会改变页面尺寸，键盘动画的每一帧都重新分页，非常卡。
          // 笔记面板自己按键盘高度往上让。
          resizeToAvoidBottomInset: false,
          backgroundColor: theme.background,
          body: LayoutBuilder(
            builder: (context, c) {
              final size = Size(c.maxWidth, c.maxHeight);
              final g = PageGeometry.forScreen(
                size,
                ReaderInsets.stable(MediaQuery.paddingOf(context)),
                side: s.margin,
                // 一行最多约 42 个字（手机上碰不到；平板横屏时两边留白）
                maxBodyWidth: s.fontSize * 42,
                // 平板横屏左右两页并排（手机横屏不并排：手机布局一律不变）
                spread:
                    s.twoPages &&
                    s.turnMode != PageTurnMode.scroll &&
                    !scrollingPages &&
                    isTabletLayout(context) &&
                    PageGeometry.canSpread(size),
              );
              // 换成背景图主题、图还在解码（几十毫秒）：先保持原来的样子，解码好了一次换上，不用重排两遍
              if (paper != null || !_waitingPaper) {
                _sync(s, t, g, purifyChanged: purifyChanged);
              }
              return Stack(children: children(theme));
            },
          ),
        ),
      ),
    );
  }

  void _sync(
    ReaderSettings s,
    ReaderTypography t,
    PageGeometry g, {
    required bool purifyChanged,
  }) {
    final old = settings;
    final layoutChanged = t != typography || g != geometry;
    if (!layoutChanged && !purifyChanged && s == old) return;
    final p = purifier;
    final first = geometry == null;
    settings = s;
    typography = t;
    geometry = g;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      readerSystem.apply(
        s,
        onVolumeKey: (dir) {
          if (!menu) turnKey.currentState?.turn(dir);
        },
      );
      if (first) {
        startReading();
        return;
      }
      // 排版参数、净化规则、阅读页自己的设置合在一次重排里（分开调用的话后一次会把前一次作废）
      var contentChanged = old != null && old != s && settingsChanged(old, s);
      if (purifyChanged) {
        purifiedSource?.purifier = p;
        contentChanged = true;
      }
      if (layoutChanged || contentChanged) {
        unawaited(
          pager?.update(
            typography: t,
            geometry: g,
            contentChanged: contentChanged,
          ),
        );
      }
    });
  }
}

/// 长按拖选的一头：哪一页、这一页那一节排版里的第几段（下标）、段里第几个字前面
typedef _SpanEnd = ({PageRef page, int para, int pos});

/// 笔记原文最多多少字（可以选几段，原文太长时截断，免得导出的笔记变成整章摘抄）
const maxQuoteChars = 1000;

/// 选文字时整页蒙层的颜色（和第一版框选一样）
Color veilColor({required bool dark}) => Color(dark ? 0x59000000 : 0x38000000);

/// 一次最多复制多少字
const maxCopyChars = 2000;

/// 摘录笔记的类别和颜色
const excerptTag = excerptNoteTag;
const excerptColor = NoteColor.ochre;

/// 书名里没有汉字、假名、韩文：当成英文（西文）书
bool isLatinTitle(String title) => !title.runes.any(
  (c) =>
      isHan(c) || (c >= 0xAC00 && c <= 0xD7AF) || (c >= 0x1100 && c <= 0x11FF),
);
