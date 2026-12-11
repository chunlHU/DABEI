import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/database.dart';
import '../notes/note_image.dart';
import '../notes/note_labels.dart';
import '../notes/note_repository.dart';
import 'engine/pdf_engine.dart';

/// 大纲里的一组：目录里的一项（或"目录之前"、没有目录时的每 10 页），
/// 下面是落在这一节里的笔记和有笔记的小节
class OutlineGroup {
  OutlineGroup({
    this.title,
    this.pages,
    this.level = 1,
    this.tocIndex,
    List<Note>? notes,
    List<OutlineGroup>? children,
  }) : notes = notes ?? [],
       children = children ?? [];

  /// 目录里的标题；null 时按 [pages] 显示"第几–几页"，再没有是"目录之前"
  final String? title;

  /// 没有目录时：从第几页到第几页（从 1 开始）
  final (int, int)? pages;
  final int level;

  /// 是目录里的第几项（"目录之前"、按页分组时是 null）
  final int? tocIndex;
  final List<Note> notes;
  final List<OutlineGroup> children;

  /// 连小节一起一共几张笔记
  int get count => notes.length + children.fold(0, (sum, c) => sum + c.count);
}

/// 没有目录时几页一组
const outlinePagesPerGroup = 10;

/// 按目录给笔记分组：每张笔记归到"开始的页不在它后面"的最后一项（目录按书里的顺序排，
/// 所以就是最深、最近的那一节）。第一项之前的笔记归到"目录之前"。
/// 只留下有笔记的节（小节有笔记时上一级也留着）。没有目录时每 [outlinePagesPerGroup] 页一组。
/// [notes] 不含白板笔记，按在书里的顺序排好
List<OutlineGroup> groupNotesByOutline(
  List<PdfTocEntry> toc,
  List<Note> notes,
) {
  int pageOf(Note n) => n.anchor?.pdf?.page ?? 0;
  if (toc.isEmpty) {
    final byStart = <int, OutlineGroup>{};
    for (final n in notes) {
      final start = pageOf(n) ~/ outlinePagesPerGroup * outlinePagesPerGroup;
      byStart
          .putIfAbsent(
            start,
            () =>
                OutlineGroup(pages: (start + 1, start + outlinePagesPerGroup)),
          )
          .notes
          .add(n);
    }
    return [for (final k in byStart.keys.toList()..sort()) byStart[k]!];
  }

  // 目录排成树：每一项挂在前面最近的、层级比它浅的那一项下面
  final nodes = [
    for (final (i, e) in toc.indexed)
      OutlineGroup(title: e.title, level: e.level, tocIndex: i),
  ];
  final roots = <OutlineGroup>[];
  final stack = <OutlineGroup>[];
  for (final g in nodes) {
    while (stack.isNotEmpty && stack.last.level >= g.level) {
      stack.removeLast();
    }
    (stack.isEmpty ? roots : stack.last.children).add(g);
    stack.add(g);
  }
  final before = OutlineGroup();
  for (final n in notes) {
    final p = pageOf(n);
    final i = toc.lastIndexWhere((e) => e.page <= p);
    (i < 0 ? before : nodes[i]).notes.add(n);
  }

  List<OutlineGroup> prune(List<OutlineGroup> list) {
    final out = <OutlineGroup>[];
    for (final g in list) {
      final kids = prune(g.children);
      g.children
        ..clear()
        ..addAll(kids);
      if (g.count > 0) out.add(g);
    }
    return out;
  }

  return [if (before.notes.isNotEmpty) before, ...prune(roots)];
}

/// 平板 PDF 笔记栏的大纲模式：按目录分组列出这本书的笔记，卡片一样大、排得整齐。
/// 白板笔记单独一组放在最上面。点标题折叠 / 展开，点卡片翻到那一页并打开笔记
class PdfNotesOutline extends ConsumerStatefulWidget {
  const PdfNotesOutline({
    super.key,
    required this.bookId,
    required this.toc,
    required this.page,
    required this.onOpen,
  });

  final String bookId;
  final List<PdfTocEntry> toc;

  /// 现在在第几页：所在的那一节标题用强调色
  final int page;
  final ValueChanged<Note> onOpen;

  @override
  ConsumerState<PdfNotesOutline> createState() => _PdfNotesOutlineState();
}

class _PdfNotesOutlineState extends ConsumerState<PdfNotesOutline> {
  late final _stream = ref
      .read(noteRepositoryProvider)
      .watchBook(widget.bookId);

  /// 折叠起来的组（按在树里的位置记，比如 "0/2"）
  final _folded = <String>{};

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return StreamBuilder<List<Note>>(
      stream: _stream,
      builder: (context, snap) {
        final all = snap.data;
        if (all == null) return const SizedBox.shrink();
        if (all.isEmpty) {
          return Center(
            child: Text(
              S.outlineEmpty,
              style: TextStyle(fontSize: 13, color: p.inkFaint),
            ),
          );
        }
        final boards = [
          for (final n in all)
            if (n.anchor?.board ?? false) n,
        ];
        final groups = [
          if (boards.isNotEmpty)
            OutlineGroup(title: builtinLabel('白板'), notes: boards),
          ...groupNotesByOutline(widget.toc, [
            for (final n in all)
              if (!(n.anchor?.board ?? false)) n,
          ]),
        ];
        final here = widget.toc.lastIndexWhere((e) => e.page <= widget.page);
        final rows = <Widget>[];
        void add(OutlineGroup g, int depth, String key) {
          final folded = _folded.contains(key);
          rows.add(
            _Heading(
              title: _titleOf(g),
              count: g.count,
              depth: depth,
              folded: folded,
              current: g.tocIndex != null && g.tocIndex == here,
              onTap: () => setState(
                () => folded ? _folded.remove(key) : _folded.add(key),
              ),
            ),
          );
          if (folded) return;
          for (final n in g.notes) {
            rows.add(
              Padding(
                padding: EdgeInsets.only(left: 12.0 + 14 * depth, right: 12),
                child: OutlineNoteCard(note: n, onTap: () => widget.onOpen(n)),
              ),
            );
          }
          for (final (i, c) in g.children.indexed) {
            add(c, depth + 1, '$key/$i');
          }
        }

        for (final (i, g) in groups.indexed) {
          add(g, 0, '$i');
        }
        return ListView(
          padding: const EdgeInsets.only(top: 4, bottom: 24),
          children: rows,
        );
      },
    );
  }
}

String _titleOf(OutlineGroup g) {
  if (g.title case final t?) return t;
  if (g.pages case (final a, final b)) return S.outlinePages(a, b);
  return S.outlineBefore;
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.title,
    required this.count,
    required this.depth,
    required this.folded,
    required this.current,
    required this.onTap,
  });

  final String title;
  final int count;
  final int depth;
  final bool folded;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      expanded: !folded,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(6.0 + 14 * depth, 8, 12, 6),
          child: Row(
            children: [
              Icon(
                folded
                    ? Icons.chevron_right_rounded
                    : Icons.expand_more_rounded,
                size: 18,
                color: p.inkFaint,
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: depth == 0 ? 14 : 13,
                    fontWeight: depth == 0 ? FontWeight.w600 : FontWeight.w500,
                    color: current ? p.accent : p.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                S.outlineCount(count),
                style: TextStyle(fontSize: 11, color: p.inkFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 大纲里的笔记卡片：都一样高。左边一道笔记的颜色、原文小图，右边两行字，底下类别和页码
class OutlineNoteCard extends StatelessWidget {
  const OutlineNoteCard({super.key, required this.note, required this.onTap});

  final Note note;
  final VoidCallback onTap;

  static const height = 72.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = NoteColor.of(note.color)?.color ?? p.accent;
    final a = note.anchor;
    final tags = [for (final t in note.tagList) builtinLabel(t)];
    final text = note.hasText ? note.body!.trim() : note.quote.trim();
    final shown = text.isEmpty
        ? (tags.isEmpty ? S.notesOfBook : tags.first)
        : text.replaceAll(RegExp(r'\s+'), ' ');
    final meta = [
      ...tags,
      if (a?.pdf case final pdf? when !a!.board) 'P${pdf.page + 1}',
    ].join(' · ');
    return Semantics(
      button: true,
      label: shown,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: height,
          margin: const EdgeInsets.only(bottom: 6),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: p.paper,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: p.hairline, width: hairlineWidth),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 3, color: color),
              if (noteHasImage(note))
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                  child: Container(
                    width: height - 16,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: p.raised,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: NoteImage(
                      note,
                      maxHeight: height - 16,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      missing: const SizedBox.expand(),
                    ),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Text(
                          shown,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: p.ink,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: p.inkFaint),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
