import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../data/database.dart';
import '../../data/hidden_books.dart';
import 'note_card.dart';
import 'note_repository.dart';
import 'note_sheet.dart';
import 'note_tiles.dart';

/// 本书笔记（阅读菜单底部"笔记"）：每条一张信息卡，可以搜索，点一条看笔记，可以跳到原文。
Future<void> showBookNotesSheet(
  BuildContext context, {
  required String bookId,
  required void Function(Note note) onJump,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (ctx) => SizedBox(
    height: MediaQuery.sizeOf(ctx).height * 0.8,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text(
              S.notesOfBook,
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
          ),
          Expanded(
            child: NotesList(
              bookId: bookId,
              showMeta: true,
              onOpen: (item) => unawaited(
                showNoteSheet(
                  ctx,
                  item.note,
                  onJump: () {
                    Navigator.pop(ctx);
                    onJump(item.note);
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

/// 笔记列表 + 搜索框。[bookId] 为 null 时列出所有书的笔记（每条显示书名）。
class NotesList extends ConsumerStatefulWidget {
  const NotesList({
    super.key,
    this.bookId,
    required this.onOpen,
    this.showMeta = false,
    this.where,
    this.emptyText,
    this.grid = false,
    this.searchTrailing,
    this.scope = HiddenScope.visible,
  });

  final String? bookId;

  /// [bookId] 为 null 时列哪些书的笔记：平时不含隐藏书单里的，隐藏书单里只列它们
  final HiddenScope scope;

  /// 只列出其中一部分（PDF 笔记栏的"本页"）；为 null 时全部
  final bool Function(Note note)? where;

  /// 没有笔记（没在搜索）时的说明；为 null 时用默认的
  final String? emptyText;

  /// 卡片底部带上类别、颜色、关联笔记（阅读页里的本书笔记）
  final bool showMeta;
  final void Function(NoteWithBook item) onOpen;

  /// 排成网格小卡（和"我的笔记"网格视图同一种卡），按宽度每排两三张；平板 PDF 笔记栏用
  final bool grid;

  /// 搜索框右边放的东西（PDF 笔记栏里是白板小卡）
  final Widget? searchTrailing;

  /// 网格每排几张：笔记栏窄时两张，宽一些三张
  static int gridColumns(double width) => width >= 330 ? 3 : 2;

  @override
  ConsumerState<NotesList> createState() => _NotesListState();
}

class _NotesListState extends ConsumerState<NotesList> {
  String _query = '';
  late Stream<List<NoteWithBook>> _stream = _watch();

  Stream<List<NoteWithBook>> _watch() => ref
      .read(noteRepositoryProvider)
      .watchSearch(_query, bookId: widget.bookId, scope: widget.scope);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.grid ? 12 : 16,
            8,
            widget.grid ? 12 : 16,
            8,
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: S.notesSearch,
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() {
                    _query = v;
                    _stream = _watch();
                  }),
                ),
              ),
              if (widget.searchTrailing case final t?) ...[
                const SizedBox(width: 8),
                t,
              ],
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<NoteWithBook>>(
            stream: _stream,
            builder: (context, snap) {
              final all = snap.data;
              if (all == null) return const SizedBox.shrink();
              final where = widget.where;
              final items = where == null
                  ? all
                  : [
                      for (final i in all)
                        if (where(i.note)) i,
                    ];
              if (items.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      _query.trim().isNotEmpty
                          ? S.notesNoMatch
                          : widget.emptyText != null
                          ? widget.emptyText!
                          : widget.bookId == null
                          ? S.notesEmptyAll
                          : S.notesEmptyBook,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              }
              if (widget.grid) {
                return LayoutBuilder(
                  builder: (context, c) => GridView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: NotesList.gridColumns(c.maxWidth),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 0.95,
                    ),
                    itemCount: items.length,
                    itemBuilder: (context, i) => NoteGridTile(
                      key: ValueKey(items[i].note.id),
                      item: items[i],
                      showBook: widget.bookId == null,
                      onTap: () => widget.onOpen(items[i]),
                    ),
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.only(top: 4, bottom: 24),
                itemCount: items.length,
                itemBuilder: (context, i) => NoteCard(
                  key: ValueKey(items[i].note.id),
                  note: items[i].note,
                  book: items[i].book,
                  showMeta: widget.showMeta,
                  onTap: () => widget.onOpen(items[i]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
