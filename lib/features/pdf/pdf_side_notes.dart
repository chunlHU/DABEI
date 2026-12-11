import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/database.dart';
import '../notes/note_image.dart';
import '../notes/note_labels.dart';
import '../notes/note_repository.dart';
import '../notes/notes_list.dart';
import 'engine/pdf_engine.dart';
import 'pdf_notes_outline.dart';
import 'pdf_prefs.dart';

/// 笔记在 PDF 的第几页（不是 PDF 上的笔记时为 null）
int? pdfPageOfNote(Note n) => NoteAnchor.parse(n.locator)?.pdf?.page;

/// 是不是白板笔记（不在哪一页上，"本页"里也一直列在最前面）
bool isBoardNote(Note n) => NoteAnchor.parse(n.locator)?.board ?? false;

/// 笔记栏"本页"里列哪些：这一页的笔记，加上白板笔记
bool _onPage(Note n, int page) => isBoardNote(n) || pdfPageOfNote(n) == page;

/// 平板上 PDF 和笔记栏左右并排。笔记栏三种样子（[PdfNotesMode]）：
/// 展开时中间分隔线靠下约三分之一处有个左右小箭头，按住左右拖改宽度（松手后记住）；
/// 往外滑收起，往里滑展开；折叠时是一窄列小卡片。
/// 默认只列当前页的笔记，翻页时跟着换。
/// 展开时顶上可以换成白板、大纲（[PdfNotesView]），三种用同一份笔记。
class PdfNotesSplit extends StatefulWidget {
  const PdfNotesSplit({
    super.key,
    required this.reader,
    required this.bookId,
    required this.page,
    required this.mode,
    required this.ratio,
    required this.left,
    required this.pageOnly,
    required this.onMode,
    required this.onRatio,
    required this.onPageOnly,
    required this.onOpen,
    this.view = PdfNotesView.cards,
    this.onView,
    this.board,
    this.toc = const [],
  });

  final Widget reader;
  final String bookId;

  /// 现在在第几页（从 0 开始）
  final int page;
  final PdfNotesMode mode;
  final double ratio;

  /// 笔记栏在左边（默认在右边）
  final bool left;
  final bool pageOnly;
  final ValueChanged<PdfNotesMode> onMode;
  final ValueChanged<double> onRatio;
  final ValueChanged<bool> onPageOnly;

  /// 点了一条笔记：翻到那一页并打开它
  final ValueChanged<Note> onOpen;

  /// 展开时显示卡片、白板还是大纲；[onView] 为 null 时只有卡片
  final PdfNotesView view;
  final ValueChanged<PdfNotesView>? onView;

  /// 白板模式里的白板（见 PdfBoard）
  final Widget? board;

  /// 大纲模式按它分组
  final List<PdfTocEntry> toc;

  /// 折叠时那一列的宽度
  static const foldedWidth = 88.0;

  /// 展开时最窄多宽（比例算出来更窄时用它）
  static const minWidth = 240.0;

  /// 展开时笔记栏多宽
  static double openWidth(double total, double ratio) {
    final w =
        total * ratio.clamp(PdfPrefs.minNotesRatio, PdfPrefs.maxNotesRatio);
    return min(max(w, minWidth), total * PdfPrefs.maxNotesRatio);
  }

  @override
  State<PdfNotesSplit> createState() => _PdfNotesSplitState();
}

class _PdfNotesSplitState extends State<PdfNotesSplit> {
  /// 正在拖分隔线：笔记栏现在多宽（可能比最窄还窄，松手时折叠）
  double? _dragWidth;

  /// 横着滑：往外（笔记栏那一边）为正
  double _outward(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    return widget.left ? -v : v;
  }

  void _swipe(DragEndDetails d) {
    final v = _outward(d);
    if (v.abs() < 250) return;
    final next = switch (widget.mode) {
      PdfNotesMode.open => v > 0 ? PdfNotesMode.closed : null,
      PdfNotesMode.folded => v > 0 ? PdfNotesMode.closed : PdfNotesMode.open,
      PdfNotesMode.closed => v < 0 ? PdfNotesMode.open : null,
    };
    if (next != null) widget.onMode(next);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final total = box.maxWidth;
      final open = PdfNotesSplit.openWidth(total, widget.ratio);
      final width = switch (widget.mode) {
        PdfNotesMode.open =>
          _dragWidth == null
              ? open
              : _dragWidth!.clamp(PdfNotesSplit.foldedWidth, total * 0.6),
        PdfNotesMode.folded => PdfNotesSplit.foldedWidth,
        PdfNotesMode.closed => 0.0,
      };
      final p = context.palette;
      final side = BorderSide(color: p.hairline, width: hairlineWidth);
      final panel = widget.mode == PdfNotesMode.closed
          ? const SizedBox.shrink()
          : SizedBox(
              width: width,
              child: GestureDetector(
                // 白板上横着写字不能被当成"往外滑收起"
                onHorizontalDragEnd:
                    widget.mode == PdfNotesMode.open &&
                        _view == PdfNotesView.board
                    ? null
                    : _swipe,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.surface,
                    border: Border(
                      left: widget.left ? BorderSide.none : side,
                      right: widget.left ? side : BorderSide.none,
                    ),
                  ),
                  child: SafeArea(
                    left: widget.left,
                    right: !widget.left,
                    child: widget.mode == PdfNotesMode.open
                        ? _openPanel(context)
                        : _FoldedNotes(
                            bookId: widget.bookId,
                            page: widget.page,
                            left: widget.left,
                            pageOnly: widget.pageOnly,
                            onExpand: () => widget.onMode(PdfNotesMode.open),
                            onPageOnly: widget.onPageOnly,
                            onOpen: widget.onOpen,
                          ),
                  ),
                ),
              ),
            );
      final row = Row(
        children: widget.left
            ? [panel, Expanded(child: widget.reader)]
            : [Expanded(child: widget.reader), panel],
      );
      final divider = widget.left ? width : total - width;
      final handleTop = box.maxHeight * 2 / 3 - 22;
      return Stack(
        children: [
          Positioned.fill(child: row),
          if (widget.mode == PdfNotesMode.open)
            Positioned(
              left: divider - 22,
              top: handleTop - 8,
              child: _ResizeHandle(
                onStart: () => setState(() => _dragWidth = open),
                onUpdate: (dx) => setState(
                  () => _dragWidth =
                      (_dragWidth ?? open) + (widget.left ? dx : -dx),
                ),
                onEnd: () {
                  final w = _dragWidth ?? open;
                  setState(() => _dragWidth = null);
                  // 拖到比最窄还窄不少：折叠成一列小卡片
                  if (w < PdfNotesSplit.minWidth - 60) {
                    widget.onMode(PdfNotesMode.folded);
                  } else {
                    widget.onRatio(
                      (w / total).clamp(
                        PdfPrefs.minNotesRatio,
                        PdfPrefs.maxNotesRatio,
                      ),
                    );
                  }
                },
              ),
            ),
          if (widget.mode == PdfNotesMode.closed)
            Positioned(
              left: widget.left ? 0 : null,
              right: widget.left ? null : 0,
              top: handleTop,
              child: _EdgeTab(
                left: widget.left,
                onOpen: () => widget.onMode(PdfNotesMode.open),
              ),
            ),
        ],
      );
    },
  );

  /// 展开时显示的（没有白板时白板模式退回卡片）
  PdfNotesView get _view => switch (widget.view) {
    _ when widget.onView == null => PdfNotesView.cards,
    PdfNotesView.board when widget.board == null => PdfNotesView.cards,
    final v => v,
  };

  Widget _openPanel(BuildContext context) {
    final p = context.palette;
    final view = _view;
    final onView = widget.onView;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(onView == null ? 20 : 12, 10, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: onView == null
                    ? Text(
                        S.notesOfBook,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      )
                    : Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: _ViewSwitch(
                          view: view,
                          board: widget.board != null,
                          onView: onView,
                        ),
                      ),
              ),
              IconButton(
                tooltip: S.pdfNotesFold,
                color: p.inkSoft,
                icon: Icon(
                  widget.left
                      ? Icons.keyboard_double_arrow_left_rounded
                      : Icons.keyboard_double_arrow_right_rounded,
                ),
                onPressed: () => widget.onMode(PdfNotesMode.folded),
              ),
              IconButton(
                tooltip: S.pdfNotesClose,
                color: p.inkSoft,
                icon: const Icon(Icons.close_rounded),
                onPressed: () => widget.onMode(PdfNotesMode.closed),
              ),
            ],
          ),
        ),
        if (view == PdfNotesView.board)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: p.hairline, width: hairlineWidth),
                  ),
                ),
                child: widget.board,
              ),
            ),
          )
        else if (view == PdfNotesView.outline)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: PdfNotesOutline(
                bookId: widget.bookId,
                toc: widget.toc,
                page: widget.page,
                onOpen: widget.onOpen,
              ),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: Row(
              children: [
                for (final (only, label) in [
                  (true, '${S.pdfNotesPage} · ${S.pdfPageN(widget.page + 1)}'),
                  (false, S.pdfNotesAll),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: widget.pageOnly == only,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => widget.onPageOnly(only),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: NotesList(
              bookId: widget.bookId,
              showMeta: true,
              where: widget.pageOnly ? (n) => _onPage(n, widget.page) : null,
              emptyText: widget.pageOnly ? S.pdfNotesPageEmpty : null,
              onOpen: (item) => widget.onOpen(item.note),
            ),
          ),
        ],
      ],
    );
  }
}

/// 卡片 / 白板 / 大纲：笔记栏顶上的三段切换
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({
    required this.view,
    required this.board,
    required this.onView,
  });

  final PdfNotesView view;
  final bool board;
  final ValueChanged<PdfNotesView> onView;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = [
      (PdfNotesView.cards, S.pdfNotesViewCards),
      if (board) (PdfNotesView.board, S.pdfNotesViewBoard),
      (PdfNotesView.outline, S.pdfNotesViewOutline),
    ];
    return Semantics(
      label: S.pdfNotesView,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: p.raised,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (v, label) in items)
              Semantics(
                button: true,
                selected: v == view,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onView(v),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: v == view ? p.surface : null,
                      borderRadius: BorderRadius.circular(7),
                      boxShadow: v == view
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 2,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: v == view
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: v == view ? p.ink : p.inkSoft,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 分隔线上的左右小箭头：按住左右拖
class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
  });

  final VoidCallback onStart;
  final ValueChanged<double> onUpdate;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: S.pdfNotesResize,
      child: Tooltip(
        message: S.pdfNotesResize,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) => onStart(),
            onHorizontalDragUpdate: (d) => onUpdate(d.delta.dx),
            onHorizontalDragEnd: (_) => onEnd(),
            onHorizontalDragCancel: onEnd,
            // 看得见的小钮 28×44，按得到的范围再大一圈
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Container(
                width: 28,
                height: 44,
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.hairline),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final icon in [
                      Icons.chevron_left_rounded,
                      Icons.chevron_right_rounded,
                    ])
                      SizedBox(
                        width: 11,
                        child: OverflowBox(
                          maxWidth: 16,
                          child: Icon(icon, size: 16, color: p.inkSoft),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 收起后贴在屏幕边上的小把手：点一下或往里滑展开
class _EdgeTab extends StatelessWidget {
  const _EdgeTab({required this.left, required this.onOpen});

  final bool left;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    const r = Radius.circular(12);
    return Semantics(
      button: true,
      label: S.pdfNotesExpand,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (left ? v > 150 : v < -150) onOpen();
        },
        child: Container(
          width: 22,
          height: 56,
          decoration: BoxDecoration(
            color: p.surface.withValues(alpha: 0.92),
            borderRadius: left
                ? const BorderRadius.only(topRight: r, bottomRight: r)
                : const BorderRadius.only(topLeft: r, bottomLeft: r),
            border: Border.all(color: p.hairline),
          ),
          child: Icon(
            left ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
            size: 18,
            color: p.inkSoft,
          ),
        ),
      ),
    );
  }
}

/// 折叠后的一窄列：每条笔记一张小卡片（颜色、页码、开头几个字或摘录图）
class _FoldedNotes extends ConsumerStatefulWidget {
  const _FoldedNotes({
    required this.bookId,
    required this.page,
    required this.left,
    required this.pageOnly,
    required this.onExpand,
    required this.onPageOnly,
    required this.onOpen,
  });

  final String bookId;
  final int page;
  final bool left;
  final bool pageOnly;
  final VoidCallback onExpand;
  final ValueChanged<bool> onPageOnly;
  final ValueChanged<Note> onOpen;

  @override
  ConsumerState<_FoldedNotes> createState() => _FoldedNotesState();
}

class _FoldedNotesState extends ConsumerState<_FoldedNotes> {
  late final _stream = ref
      .read(noteRepositoryProvider)
      .watchSearch('', bookId: widget.bookId);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        IconButton(
          tooltip: S.pdfNotesExpand,
          color: p.inkSoft,
          icon: Icon(
            widget.left
                ? Icons.keyboard_double_arrow_right_rounded
                : Icons.keyboard_double_arrow_left_rounded,
          ),
          onPressed: widget.onExpand,
        ),
        // 本页 / 全部：点一下换
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onPageOnly(!widget.pageOnly),
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: p.accentSoft.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              widget.pageOnly ? S.pdfNotesPage : S.pdfNotesAll,
              style: TextStyle(fontSize: 11, color: p.ink),
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<NoteWithBook>>(
            stream: _stream,
            builder: (context, snap) {
              final notes = [
                for (final i in snap.data ?? const <NoteWithBook>[])
                  if (!widget.pageOnly || _onPage(i.note, widget.page)) i.note,
              ];
              if (notes.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    widget.pageOnly ? S.pdfNotesPageEmpty : S.notesEmptyAll,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: p.inkFaint),
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                itemCount: notes.length,
                itemBuilder: (context, i) => _MiniCard(
                  note: notes[i],
                  onTap: () => widget.onOpen(notes[i]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MiniCard extends StatelessWidget {
  const _MiniCard({required this.note, required this.onTap});

  final Note note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = NoteColor.of(note.color)?.color ?? p.accent;
    final page = pdfPageOfNote(note);
    final text = (note.body?.trim().isNotEmpty ?? false)
        ? note.body!.trim()
        : note.quote.trim();
    return Semantics(
      button: true,
      label: text.isEmpty ? S.notesOfBook : text,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: p.paper,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: p.hairline, width: hairlineWidth),
          ),
          // 左边一道笔记的颜色
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 3, color: color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(5, 5, 5, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (page != null)
                          Text(
                            'P${page + 1}',
                            style: TextStyle(fontSize: 10, color: p.inkFaint),
                          ),
                        const SizedBox(height: 2),
                        if (text.isEmpty && page != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: NoteImage(note, maxHeight: 64),
                          )
                        else
                          ExcludeSemantics(
                            child: Text(
                              text.replaceAll(RegExp(r'\s+'), ' '),
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.3,
                                color: p.ink,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
