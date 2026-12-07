import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';
import '../../app/pills.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../bookshelf/shelf_sheets.dart' show askName;
import 'note_card.dart';
import 'note_export.dart';
import 'note_labels.dart';
import 'note_link_views.dart';
import 'note_repository.dart';
import 'note_sheet.dart';

/// 一条笔记的详情：完整的笔记卡，下面设类别标签（预设 + 自定义）、颜色标签、关联笔记；
/// 编辑、跳到原文、生成卡片、导出 Markdown。
class NoteDetailPage extends ConsumerStatefulWidget {
  const NoteDetailPage({super.key, required this.noteId, this.onClose});

  final String noteId;

  /// 平板上在笔记页右边的面板里打开（不是单独一页）：左上角是关闭，删掉笔记后关掉面板
  final VoidCallback? onClose;

  @override
  ConsumerState<NoteDetailPage> createState() => _NoteDetailPageState();
}

class _NoteDetailPageState extends ConsumerState<NoteDetailPage> {
  late final NoteRepository _repo = ref.read(noteRepositoryProvider);
  late final Stream<Note?> _note = _repo.watchNote(widget.noteId);
  Book? _book;
  bool _seen = false;

  Future<void> _loadBook(String bookId) async {
    if (_book?.id == bookId || _bookMissing) return;
    final db = ref.read(appDatabaseProvider);
    final b = await (db.select(
      db.books,
    )..where((x) => x.id.equals(bookId))).getSingleOrNull();
    if (mounted) {
      setState(() {
        _book = b;
        _bookMissing = b == null;
      });
    }
  }

  /// 查过了，这本书在数据库里没有
  var _bookMissing = false;

  Future<void> _toggleTag(Note n, String tag) async {
    final tags = [...n.tagList];
    if (!tags.remove(tag)) tags.add(tag);
    await _repo.setTags(n.id, tags);
  }

  /// 设为主类别：挪到第一个（按类别分组时按它分）
  Future<void> _makePrimary(Note n, String tag) async {
    final tags = [...n.tagList];
    if (!tags.remove(tag)) return;
    await _repo.setTags(n.id, [tag, ...tags]);
  }

  Future<void> _newTag(Note n) async {
    final t = await askName(context, S.noteTagNew);
    if (t == null) return;
    await _repo.addCustomTag(t);
    if (!n.tagList.contains(t)) await _repo.setTags(n.id, [...n.tagList, t]);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final custom = ref.watch(noteCustomTagsProvider).value ?? const [];
    return StreamBuilder<Note?>(
      stream: _note,
      builder: (context, snap) {
        final n = snap.data;
        if (n == null) {
          // 删掉了：回到列表
          if (_seen && snap.connectionState == ConnectionState.active) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (widget.onClose case final close?) {
                close();
              } else if (context.canPop()) {
                context.pop();
              }
            });
          }
          return Scaffold(appBar: AppBar());
        }
        _seen = true;
        unawaited(_loadBook(n.bookId));
        final book = _book?.id == n.bookId ? _book : null;
        final NoteWithBook item = (note: n, book: book);
        final canJump = book != null && book.deletedAt == null;
        final tags = n.tagList;
        final allTags = [
          ...presetNoteTags,
          for (final t in custom)
            if (!presetNoteTags.contains(t)) t,
          for (final t in tags)
            if (!presetNoteTags.contains(t) && !custom.contains(t)) t,
        ];
        Widget label(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
          child: Text(
            t,
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 0.3,
              color: p.inkFaint,
            ),
          ),
        );
        return Scaffold(
          appBar: AppBar(
            leading: widget.onClose == null
                ? null
                : IconButton(
                    tooltip: S.close,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: widget.onClose,
                  ),
            title: Text(S.noteDetail),
            actions: [
              IconButton(
                tooltip: S.cardTitle,
                icon: const Icon(Icons.style_outlined),
                onPressed: () => unawaited(showNoteCardSheet(context, [item])),
              ),
              IconButton(
                tooltip: S.mdExport,
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: () => unawaited(exportNotes(context, ref, [item])),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: ListView(
            padding: tabletListPadding(
              context,
              const EdgeInsets.only(top: 4, bottom: 24),
            ),
            children: [
              NoteCard(
                note: n,
                book: book,
                full: true,
                bookLoading: _book?.id != n.bookId && !_bookMissing,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(S.noteTags),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final t in allTags)
                          GestureDetector(
                            onLongPress: tags.contains(t)
                                ? () => unawaited(_makePrimary(n, t))
                                : null,
                            child: SelectPill(
                              label: builtinLabel(t),
                              dense: true,
                              selected: tags.contains(t),
                              // 第一个是主类别（像书的主标签）
                              badge: tags.length > 1 && tags.first == t
                                  ? S.tagsPrimary
                                  : null,
                              onTap: () => unawaited(_toggleTag(n, t)),
                            ),
                          ),
                        SelectPill(
                          label: S.noteTagNew,
                          dense: true,
                          selected: false,
                          leading: Icon(
                            Icons.add_rounded,
                            size: 14,
                            color: p.inkSoft,
                          ),
                          onTap: () => unawaited(_newTag(n)),
                        ),
                      ],
                    ),
                    label(S.noteColor),
                    Wrap(
                      spacing: 14,
                      runSpacing: 10,
                      children: [
                        for (final c in NoteColor.values)
                          _ColorChoice(
                            color: c.color,
                            label: c.label,
                            selected: n.color == c.name,
                            onTap: () => unawaited(
                              _repo.setColor(
                                n.id,
                                n.color == c.name ? null : c.name,
                              ),
                            ),
                          ),
                        _ColorChoice(
                          color: null,
                          label: S.noteColorNone,
                          selected: NoteColor.of(n.color) == null,
                          onTap: () => unawaited(_repo.setColor(n.id, null)),
                        ),
                      ],
                    ),
                    label(S.noteLinks),
                    NoteLinksSection(note: item),
                    const SizedBox(height: 26),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                unawaited(showNoteSheet(context, n)),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: Text(S.noteEdit),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: canJump
                                ? () => context.push(
                                    AppRoutes.reader(book.id, noteId: n.id),
                                  )
                                : null,
                            icon: const Icon(
                              Icons.menu_book_outlined,
                              size: 18,
                            ),
                            label: Text(S.noteJump),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ColorChoice extends StatelessWidget {
  const _ColorChoice({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  /// null = 不要颜色
  final Color? color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 30,
              height: 30,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? (color ?? p.inkSoft) : Colors.transparent,
                  width: 1.5,
                ),
              ),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color ?? p.surface,
                  border: color == null
                      ? Border.all(color: p.hairline, width: 1)
                      : null,
                ),
                child: color == null
                    ? Icon(Icons.block_rounded, size: 14, color: p.inkFaint)
                    : selected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: Colors.white,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  color: selected ? p.ink : p.inkFaint,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
