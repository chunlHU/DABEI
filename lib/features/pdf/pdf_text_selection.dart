import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/toast.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../platform/share_channel.dart';
import '../notes/marks.dart';
import '../notes/note_export.dart' show showNoteCardSheet;
import '../notes/note_labels.dart';
import '../notes/note_repository.dart';
import '../notes/note_select.dart';
import '../notes/note_select_popup.dart';
import '../notes/note_sheet.dart';
import '../notes/voice_recorder.dart';
import '../reader/reader_host.dart'
    show excerptColor, excerptTag, maxCopyChars, maxQuoteChars;
import '../settings/reader_settings.dart';
import 'engine/pdf_engine.dart';
import 'pdf_note_store.dart' show inkMarkStyle;
import 'pdf_reader_view.dart';
import 'pdf_surface.dart';
import 'pdf_text_select.dart';

/// PDF 上长按选字（只在有文字层的页上）：和 TXT / EPUB 的"长按拖选"一样——
///
/// - 长按一个词选中它（中文按系统分词），手指不松开接着拖，逐字扩大；一次只在一页里选
/// - 松手后两头各一个拖柄，可以微调；点空白处取消
/// - 浮动菜单：复制、划线（直线 / 波浪线 / 高亮，换颜色）、写想法、说一句、摘录、问 AI、翻译（没有"标为广告"）
/// - 划线和笔记按文字层里字的范围存（[NoteAnchor.pdfText]），沿着每一行画，放大时跟着放大
/// - 点已有的划线：选中那一条，可以删除；点笔记的小圆点打开那条笔记
///
/// 选区显示着时一根手指拖动、两根手指缩放照常（拖柄、菜单跟着页面走）。
/// 扫描版（没有文字层）的页上长按提示用框选摘录。
mixin PdfTextSelection on ConsumerState<PdfReaderView> {
  // ---------------- 阅读页提供 ----------------

  PdfSurface? get textSurface;
  PdfDecor get textDecor;
  String get textBookId;
  int get textPageCount;

  /// 第几页的文字层（取过的直接给；扫描页是 null）
  Future<PdfPageText?> textOfPage(int page);

  /// 这一页属于目录里的哪一项（存笔记时的章节名）
  String? chapterTitleOf(int page);

  /// 问 AI：打开"问这本书"，带上这段引用
  void askWithQuote(String quote);

  /// 打开一条笔记
  void openTextNote(String noteId);

  // ---------------- 选区 ----------------

  /// 现在选中的字（null：没在选）
  PdfTextSpan? textSpan;
  PdfPageText? _spanText;

  /// 长按时选中的那个词：手指接着拖时从它开始扩大
  (int, int)? _word;

  /// 手指还按着（长按拖动、拖柄）：先不弹菜单
  bool _spanDragging = false;

  /// 正在拖的拖柄（0 起点、1 终点）
  int? _handle;

  /// 点的是已有的划线：菜单里"划线"换成"删除划线"
  bool _editingMark = false;

  /// 文字层还没取到时按下的长按：取到后从这里开始（这一层的坐标）
  Offset? _pressAt;
  int _pressSerial = 0;

  bool get selectingText => textSpan != null;

  /// 长按：选中手指下面的词
  Future<void> textLongPressStart(Offset local) async {
    final s = textSurface;
    final hit = s?.locate(local);
    if (s == null || hit == null) return;
    final (page, pos) = hit;
    if (pos.dx < 0 || pos.dx > 1 || pos.dy < 0 || pos.dy > 1) return;
    final serial = ++_pressSerial;
    _pressAt = local;
    final text = await textOfPage(page);
    if (!mounted || serial != _pressSerial || _pressAt == null) return;
    if (text == null) {
      _pressAt = null;
      unawaited(showToast(context, S.pdfSelectScanned));
      return;
    }
    final i = text.charAt(pos);
    if (i == null) {
      _pressAt = null;
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    hideToast();
    _clearMarkEditing();
    final w = text.wordAt(i);
    _word = w;
    _spanText = text;
    _spanDragging = true;
    _handle = null;
    _editingMark = false;
    _setSpan((page: page, start: w.$1, end: w.$2));
    // 等文字层的时候手指已经挪过了：跟上
    final now = _pressAt;
    if (now != null && now != local) textLongPressMove(now);
  }

  void textLongPressMove(Offset local) {
    if (_pressAt != null) _pressAt = local;
    final sp = textSpan, w = _word;
    if (sp == null || w == null || !_spanDragging || _handle != null) return;
    final j = _charNear(sp.page, local);
    if (j == null) return;
    final (a, b) = extendSpan(w, j);
    _setSpan((page: sp.page, start: a, end: b));
  }

  void textLongPressEnd() {
    _pressAt = null;
    if (textSpan == null || _handle != null) return;
    _spanDragging = false;
    setState(() {});
  }

  /// [local] 对准的是 [page] 上的哪个字（不在那一页上时取最近的）
  int? _charNear(int page, Offset local) {
    final r = textSurface?.pageRect(page);
    final t = _spanText;
    if (r == null || r.isEmpty || t == null) return null;
    return t.nearestChar(viewToPage(local, r));
  }

  void _setSpan(PdfTextSpan sp) {
    textSpan = sp;
    final t = _spanText;
    textDecor
      ..textSelection = t == null
          ? null
          : (sp.page, t.rectsOf(sp.start, sp.end))
      ..changed();
    setState(() {});
  }

  /// 收起选区。这次选中时划过线的：被盖掉的旧划线的空"划线"笔记这时再去掉
  void clearTextSelection() {
    _pressAt = null;
    _pressSerial++;
    if (textSpan == null) return;
    textSpan = null;
    _spanText = null;
    _word = null;
    _spanDragging = false;
    _handle = null;
    _editingMark = false;
    _clearMarkEditing();
    textDecor
      ..textSelection = null
      ..changed();
    if (mounted) setState(() {});
  }

  /// 点了一下：在划线上就选中那一条（可以删除），在笔记的小圆点上就打开笔记。
  /// 返回 true 表示这一下用掉了
  bool textTap(Offset local) {
    final s = textSurface;
    final hit = s?.locate(local);
    if (s == null || hit == null) return false;
    final (page, pos) = hit;
    final r = s.pageRect(page);
    if (r == null || r.isEmpty) return false;
    // 小圆点很小：手指周围 16 点内都算
    final slop = 16 / r.width;
    for (final n in textDecor.textNotes[page] ?? const <PdfTextNote>[]) {
      final dot = n.dot;
      if (dot == null) continue;
      final d = Offset(
        (dot.dx - pos.dx),
        (dot.dy - pos.dy) * r.height / r.width,
      );
      if (d.distance <= slop) {
        openTextNote(n.noteId);
        return true;
      }
    }
    for (final m in _pdfMarks) {
      final a = m.anchor;
      final t = a?.pdfText;
      if (a == null || t == null || a.pdf?.page != page) continue;
      final rects = textDecor.marks[page]
          ?.where((x) => x.id == m.id)
          .firstOrNull
          ?.rects;
      if (rects == null || !rects.any((x) => x.inflate(0.004).contains(pos))) {
        continue;
      }
      unawaited(_selectMark(page, t.start, t.end));
      return true;
    }
    return false;
  }

  Future<void> _selectMark(int page, int start, int end) async {
    final text = await textOfPage(page);
    if (!mounted || text == null) return;
    _spanText = text;
    _word = (start, end);
    _spanDragging = false;
    _handle = null;
    _editingMark = true;
    _clearMarkEditing();
    _setSpan((page: page, start: start, end: end));
  }

  // ---------------- 划线、笔记显示在页面上 ----------------

  List<TextMark> _pdfMarks = const [];
  List<Note> _textNotes = const [];
  int _decorGen = 0;

  /// 划线表变了（这本书的划线、涂鸦都在里面）
  void onTextMarks(List<TextMark> all) {
    _pdfMarks = [
      for (final m in all)
        if (m.style != inkMarkStyle && m.anchor?.pdfText != null) m,
    ];
    unawaited(_refreshTextDecor());
  }

  /// 笔记变了：长按选字记的笔记在最后一行末尾画小圆点
  void onTextNotes(List<Note> notes) {
    _textNotes = [
      for (final n in notes)
        if (n.anchor?.pdfText != null &&
            // 划线自动生成的"划线"笔记没写想法时不画（划线本身就看得见）
            !(n.tagList.contains(markNoteTag) && !n.hasText))
          n,
    ];
    unawaited(_refreshTextDecor());
  }

  Future<void> _refreshTextDecor() async {
    final gen = ++_decorGen;
    final pages = <int>{
      for (final m in _pdfMarks) ?m.anchor?.pdf?.page,
      for (final n in _textNotes) ?n.anchor?.pdf?.page,
    };
    final texts = <int, PdfPageText?>{
      for (final p in pages) p: await textOfPage(p),
    };
    if (!mounted || gen != _decorGen) return;
    List<Rect> rectsOf(NoteAnchor a) {
      final t = a.pdfText!, pdf = a.pdf!;
      final rects = texts[pdf.page]?.rectsOf(t.start, t.end) ?? const [];
      return rects.isEmpty ? [pdf.rect] : rects;
    }

    textDecor.marks.clear();
    for (final m in _pdfMarks) {
      final a = m.anchor!;
      (textDecor.marks[a.pdf!.page] ??= []).add(
        PdfTextMark(m.id, rectsOf(a), m.markStyle, m.markColor.color),
      );
    }
    textDecor.textNotes.clear();
    for (final n in _textNotes) {
      final a = n.anchor!;
      (textDecor.textNotes[a.pdf!.page] ??= []).add(
        PdfTextNote(
          n.id,
          rectsOf(a),
          NoteColor.of(n.color)?.color ?? const Color(0xFF2E9C8F),
        ),
      );
    }
    textDecor.changed();
  }

  // ---------------- 菜单 ----------------

  String get _selectedText {
    final sp = textSpan, t = _spanText;
    if (sp == null || t == null) return '';
    return t.textOf(sp.start, sp.end);
  }

  NoteAnchor? _anchorOf(PdfTextSpan sp, PdfPageText t) {
    final bounds = t.boundsOf(sp.start, sp.end);
    if (bounds == null) return null;
    final n = textPageCount;
    return NoteAnchor.pdfText(
      sp.page,
      sp.start,
      sp.end,
      bounds,
      chapter: chapterTitleOf(sp.page) ?? S.pdfPageN(sp.page + 1),
      percent: n <= 1 ? 1 : (sp.page + 1) / n,
    );
  }

  NoteDraft? _draft(NoteKind kind) {
    final sp = textSpan, t = _spanText;
    if (sp == null || t == null) return null;
    final anchor = _anchorOf(sp, t);
    if (anchor == null) return null;
    final text = t.textOf(sp.start, sp.end);
    return (
      bookId: textBookId,
      anchor: anchor,
      quote: text.length > maxQuoteChars
          ? '${text.substring(0, maxQuoteChars)}……'
          : text,
      kind: kind,
    );
  }

  /// 选中的地方原来就有的划线
  List<TextMark> _overlapping(PdfTextSpan sp, [List<TextMark>? from]) => [
    for (final m in from ?? _pdfMarks)
      if (m.anchor case final a?
          when a.pdf?.page == sp.page &&
              a.pdfText != null &&
              a.pdfText!.start < sp.end &&
              a.pdfText!.end > sp.start)
        m,
  ];

  SelectionActions textSelectionActions() {
    final sp = textSpan;
    return SelectionActions(
      onMark: (style, color) => unawaited(_applyMark(style, color)),
      lastMark: lastMarkOf(ref.read(readerSettingsProvider).value?.lastMark),
      onTextNote: () => unawaited(_noteFromSelection(NoteKind.text)),
      onVoiceNote: () => unawaited(_noteFromSelection(NoteKind.voice)),
      onExcerpt: () => unawaited(_excerpt()),
      onCopy: () {
        final text = _selectedText;
        clearTextSelection();
        unawaited(_copy(text));
      },
      onAsk: () {
        final text = _selectedText.trim();
        clearTextSelection();
        if (text.isNotEmpty) askWithQuote(text);
      },
      onTranslate: SharePlatform.translateSupported
          ? () {
              final text = _selectedText;
              clearTextSelection();
              unawaited(_translate(text));
            }
          : null,
      onClear: sp == null || _overlapping(sp).isEmpty
          ? null
          : () => unawaited(_clearMarks()),
      editingMark: _editingMark,
    );
  }

  Future<void> _copy(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final cut = clean.length > maxCopyChars;
    final toaster = Toaster.of(context);
    await Clipboard.setData(
      ClipboardData(text: cut ? clean.substring(0, maxCopyChars) : clean),
    );
    unawaited(toaster.show(cut ? S.copiedTrimmed(maxCopyChars) : S.copied));
  }

  Future<void> _translate(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final cut = clean.length > maxCopyChars
        ? clean.substring(0, maxCopyChars)
        : clean;
    final toaster = Toaster.of(context);
    final ok = await SharePlatform.translate(cut, title: S.translateChooser);
    if (ok) return;
    await Clipboard.setData(ClipboardData(text: cut));
    unawaited(toaster.show(S.translateNone));
  }

  Future<void> _noteFromSelection(NoteKind kind) async {
    final draft = _draft(kind);
    clearTextSelection();
    if (draft == null) return;
    if (kind == NoteKind.voice) {
      await showVoiceRecorder(context, draft);
      return;
    }
    final saved = await showNewNoteSheet(context, draft);
    if (!saved || !mounted) return;
    unawaited(showToast(context, S.noteSaved));
  }

  Future<void> _excerpt() async {
    final draft = _draft(NoteKind.text);
    clearTextSelection();
    if (draft == null) return;
    final id = await ref
        .read(noteRepositoryProvider)
        .add(
          bookId: textBookId,
          kind: NoteKind.text,
          anchor: draft.anchor,
          quote: draft.quote,
          tags: const [excerptTag],
          color: excerptColor.name,
        );
    if (!mounted) return;
    unawaited(
      showToast(
        context,
        S.excerptSaved,
        action: S.excerptShare,
        onAction: () => unawaited(_shareExcerpt(id)),
      ),
    );
  }

  Future<void> _shareExcerpt(String noteId) async {
    final note = await ref.read(noteRepositoryProvider).byId(noteId);
    if (note == null || !mounted) return;
    final book = await ref.read(bookRepositoryProvider).byId(textBookId);
    if (!mounted) return;
    await showNoteCardSheet(context, [(note: note, book: book)]);
  }

  // ---------------- 划线 ----------------

  /// 这次选中后第一次划线之前，选区里原来的划线（换样式、颜色时先恢复成这样再划）
  List<_MarkPart>? _markSnapshot;

  /// 这次选中划过线：收起选区时去掉被盖掉的空"划线"笔记
  bool _markedThisSelection = false;

  void _clearMarkEditing() {
    if (_markedThisSelection) {
      _markedThisSelection = false;
      unawaited(
        ref
            .read(markRepositoryProvider)
            .dropEmptyMarkNotes(textBookId, ref.read(noteRepositoryProvider)),
      );
    }
    _markSnapshot = null;
  }

  /// 划直线、波浪线、高亮（和 TXT / EPUB 一样）：同一类（直线和波浪线算一类）原来的划线，
  /// 选中的地方换成新的，没选中的地方留着；同时记一条"划线"笔记。选区留着，可以接着换样式、颜色
  Future<void> _applyMark(MarkStyle style, MarkColor color) async {
    final sp = textSpan, t = _spanText;
    final draft = _draft(NoteKind.text);
    if (sp == null || t == null || draft == null) return;
    _markedThisSelection = true;
    final mark = '${style.name}:${color.name}';
    if (ref.read(readerSettingsProvider).value?.lastMark != mark) {
      unawaited(
        ref
            .read(readerSettingsProvider.notifier)
            .change((s) => s.copyWith(lastMark: mark)),
      );
    }
    bool under(MarkStyle s) => s != MarkStyle.highlight;
    final marks = ref.read(markRepositoryProvider);
    await _inTransaction(() async {
      var fresh = await _listPdfMarks();
      final before = _markSnapshot;
      if (before == null) {
        _markSnapshot = [
          for (final m in _overlapping(sp, fresh)) ?_partIn(m, sp),
        ];
      } else {
        // 换样式、颜色：先恢复成第一次划之前的样子
        await _cut(sp, t, (_) => true, fresh);
        for (final p in before) {
          await marks.add(
            textBookId,
            [?_anchorOf((page: sp.page, start: p.start, end: p.end), t)],
            p.style,
            p.color,
            noteId: p.noteId,
            createdAt: p.createdAt,
          );
        }
        fresh = await _listPdfMarks();
      }
      await _cut(sp, t, (m) => under(m.markStyle) == under(style), fresh);
      final noteId = await _markNoteFor(draft);
      await marks.add(textBookId, [draft.anchor], style, color, noteId: noteId);
    });
  }

  Future<List<TextMark>> _listPdfMarks() async => [
    for (final m in await ref.read(markRepositoryProvider).listBook(textBookId))
      if (m.style != inkMarkStyle && m.anchor?.pdfText != null) m,
  ];

  /// 划线 [m] 在选区里面的那一截
  static _MarkPart? _partIn(TextMark m, PdfTextSpan sp) {
    final t = m.anchor?.pdfText;
    if (t == null) return null;
    final s = max(t.start, sp.start), e = min(t.end, sp.end);
    if (e <= s) return null;
    return _MarkPart(s, e, m.markStyle, m.markColor, m.noteId, m.createdAt);
  }

  /// 选区里的划线剪掉（[which] 说剪哪些）：选区外面的那几截留着
  Future<void> _cut(
    PdfTextSpan sp,
    PdfPageText t,
    bool Function(TextMark) which,
    List<TextMark> from,
  ) async {
    final marks = ref.read(markRepositoryProvider);
    for (final m in _overlapping(sp, from)) {
      if (!which(m)) continue;
      final r = m.anchor!.pdfText!;
      await marks.delete([m.id]);
      for (final (a, b) in cutRange((r.start, r.end), (sp.start, sp.end))) {
        final anchor = _anchorOf((page: sp.page, start: a, end: b), t);
        if (anchor == null) continue;
        await marks.add(
          textBookId,
          [anchor],
          m.markStyle,
          m.markColor,
          noteId: m.noteId,
          createdAt: m.createdAt,
        );
      }
    }
  }

  /// 这次划线的"划线"笔记：同一段字已经有一条就用它，没有就新建
  Future<String?> _markNoteFor(NoteDraft draft) async {
    final notes = ref.read(noteRepositoryProvider);
    final same = (await notes.watchBook(textBookId).first)
        .where(
          (n) => n.tagList.contains(markNoteTag) && n.anchor == draft.anchor,
        )
        .firstOrNull;
    if (same != null) return same.id;
    return notes.add(
      bookId: textBookId,
      kind: NoteKind.text,
      anchor: draft.anchor,
      quote: draft.quote,
      tags: const [markNoteTag],
      color: markNoteColor.name,
    );
  }

  /// 清除选中的地方的划线（整条清掉了的、没写想法的"划线"笔记一起去掉）
  Future<void> _clearMarks() async {
    final sp = textSpan, t = _spanText;
    clearTextSelection();
    if (sp == null || t == null) return;
    final toaster = Toaster.of(context);
    final ok = await _inTransaction(() async {
      await _cut(sp, t, (_) => true, await _listPdfMarks());
      await ref
          .read(markRepositoryProvider)
          .dropEmptyMarkNotes(textBookId, ref.read(noteRepositoryProvider));
    });
    if (ok) unawaited(toaster.show(S.marksCleared));
  }

  Future<bool> _inTransaction(Future<void> Function() body) async {
    final toaster = Toaster.of(context);
    try {
      await ref.read(appDatabaseProvider).transaction(body);
      return true;
    } catch (_) {
      unawaited(toaster.show(S.markSaveFailed));
      return false;
    }
  }

  // ---------------- 拖柄、菜单 ----------------

  /// 选区的拖柄和浮动菜单（跟着页面的缩放、拖动走）
  Widget textSelectionLayer() {
    final s = textSurface;
    if (s == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([s.moved, textDecor]),
      builder: (context, _) {
        final sp = textSpan, t = _spanText;
        final r = sp == null ? null : s.pageRect(sp.page);
        if (sp == null || t == null || r == null || r.isEmpty) {
          return const SizedBox.shrink();
        }
        final carets = t.caretsOf(sp.start, sp.end);
        if (carets == null) return const SizedBox.shrink();
        final view = Offset.zero & s.viewSize;
        Rect? onScreen(Rect c) {
          final v = pageToView(c, r);
          return view.inflate(1).overlaps(v.inflate(1)) ? v : null;
        }

        return SpanSelectOverlay(
          start: onScreen(carets.$1),
          end: onScreen(carets.$2),
          dragging: _spanDragging,
          passThrough: true,
          actions: textSelectionActions(),
          onCancel: clearTextSelection,
          onLongPressStart: (p) => unawaited(textLongPressStart(p)),
          onLongPressMove: textLongPressMove,
          onLongPressEnd: textLongPressEnd,
          onHandleStart: (which) {
            _handle = which;
            _spanDragging = true;
            if (_markSnapshot != null || _markedThisSelection) {
              // 改了范围：接下来的划线从头算
              _clearMarkEditing();
            }
            _editingMark = false;
            setState(() {});
          },
          onHandleMove: (p) {
            final which = _handle;
            final cur = textSpan;
            if (which == null || cur == null) return;
            final j = _charNear(cur.page, p);
            if (j == null) return;
            final (a, b) = dragHandle((cur.start, cur.end), which, j);
            _setSpan((page: cur.page, start: a, end: b));
          },
          onHandleEnd: () {
            _handle = null;
            _spanDragging = false;
            setState(() {});
          },
        );
      },
    );
  }
}

/// 一条划线在选区里的一截（换样式时恢复用）
class _MarkPart {
  const _MarkPart(
    this.start,
    this.end,
    this.style,
    this.color,
    this.noteId,
    this.createdAt,
  );

  final int start;
  final int end;
  final MarkStyle style;
  final MarkColor color;
  final String? noteId;
  final int createdAt;
}
