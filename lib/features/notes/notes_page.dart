import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';
import '../../app/pills.dart';
import '../../app/router.dart';
import '../../app/selection_bar.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/book_repository.dart' show ShelfItem;
import '../bookshelf/book_covers.dart';
import '../tablet/side_panel.dart';
import 'note_detail.dart';
import 'note_export.dart';
import 'note_link_views.dart';
import 'note_links.dart';
import 'note_repository.dart';
import 'note_tiles.dart';
import 'notes_book_card.dart';
import 'notes_grouping.dart';
import 'notes_view.dart';

/// 全部笔记（底部"笔记"）：顶部一排和书架一样——标题旁是笔记数量，右边搜索、筛选
/// （按书 / 类别 / 颜色）、视图（网格 / 列表）。分组的组名点一下折叠 / 展开。
/// 长按一条笔记进入多选，操作按键从底部拉出：生成卡片、导出 Markdown、删除。
class AllNotesPage extends ConsumerStatefulWidget {
  const AllNotesPage({super.key});

  @override
  ConsumerState<AllNotesPage> createState() => _AllNotesPageState();
}

class _AllNotesPageState extends ConsumerState<AllNotesPage> {
  bool _searching = false;
  String _query = '';
  late Stream<List<NoteWithBook>> _stream = _watch();

  /// 多选中时是选中的笔记 id
  Set<String>? _selected;
  late final ShellNavHidden _nav = ref.read(shellNavHiddenProvider.notifier);

  /// 折叠起来的组（组的 key，前面加上分组方式）
  final _collapsed = <String>{};

  /// 按书分组：平时默认收起（一屏是书的列表），这里是点开了的书；
  /// 搜索、只看一本书时默认展开，[_bookClosed] 是点了收起的书（两种情况分开记，互不影响）
  final _bookOpen = <String>{};
  final _bookClosed = <String>{};

  /// 底部"已删除的书"那一组点过展开 / 收起（默认收起；搜索、只看一本书时默认展开）
  var _goneToggled = false;

  /// 平板横屏分栏时：中间一栏选中的那一组（书 / 类别 / 颜色），null 时是第一组
  String? _paneKey;

  /// 分栏时在右边面板里打开着的笔记
  String? _panelNote;

  /// 这一次排版是不是分栏（点笔记时在面板里打开，而不是整页打开）
  var _split = false;

  Stream<List<NoteWithBook>> _watch() =>
      ref.read(noteRepositoryProvider).watchSearch(_query);

  void _setQuery(String q) => setState(() {
    _query = q;
    _stream = _watch();
  });

  void _select(Set<String>? s) {
    setState(() => _selected = s);
    _nav.set(s != null);
  }

  @override
  void dispose() {
    if (_selected != null) unawaited(Future.microtask(() => _nav.set(false)));
    if (_panelNote != null) {
      final open = _panelOpen;
      unawaited(Future.microtask(() => open.set(false)));
    }
    super.dispose();
  }

  void _open(NoteWithBook item) {
    final sel = _selected;
    if (sel != null) {
      setState(() {
        if (!sel.remove(item.note.id)) sel.add(item.note.id);
      });
      return;
    }
    if (_split) {
      setState(() => _panelNote = item.note.id);
      _panelOpen.set(true);
      return;
    }
    unawaited(context.push(AppRoutes.note(item.note.id)));
  }

  void _closePanel() {
    setState(() => _panelNote = null);
    _panelOpen.set(false);
  }

  late final SidePanelOpen _panelOpen = ref.read(
    sidePanelOpenProvider.notifier,
  );

  void _longPress(NoteWithBook item) {
    final sel = _selected;
    if (sel != null) {
      setState(() => sel.add(item.note.id));
    } else {
      _select({item.note.id});
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(notesViewProvider);
    return StreamBuilder<List<NoteWithBook>>(
      stream: _stream,
      builder: (context, snap) {
        final linkedIds = state.filter.linked
            ? ref.watch(linkedNoteIdsProvider).value ?? const <String>{}
            : null;
        final everything = snap.data;
        // 只看有关联的
        final all = linkedIds == null || everything == null
            ? everything
            : [
                for (final n in everything)
                  if (linkedIds.contains(n.note.id)) n,
              ];
        var sections = all == null
            ? const <NoteSection>[]
            : groupNotes(all, state.filter.by);
        final only = state.filter.only;
        if (only != null && sections.any((s) => s.key == only)) {
          sections = sections.where((s) => s.key == only).toList();
        }
        // 显示顺序里的笔记（去重：按类别分组时一条可能在几组里）
        final shown = <String, NoteWithBook>{
          for (final s in sections)
            for (final i in s.items) i.note.id: i,
        };
        return PopScope(
          canPop: _selected == null && !_searching && _panelNote == null,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_panelNote != null) {
              _closePanel();
            } else if (_selected != null) {
              _select(null);
            } else {
              setState(() => _searching = false);
              _setQuery('');
            }
          },
          child: Scaffold(
            appBar: _selected != null
                ? _selectionBar(shown)
                : _searching
                ? _searchBar()
                : _normalBar(
                    state,
                    shown.length,
                    everything == null || everything.isEmpty
                        ? null
                        : () =>
                              unawaited(_pickFilter(everything, state.filter)),
                  ),
            bottomNavigationBar: _selected == null
                ? null
                : _actions([
                    for (final e in shown.entries)
                      if (_selected!.contains(e.key)) e.value,
                  ]),
            body: all == null
                ? const SizedBox.shrink()
                : all.isEmpty
                ? _Empty(
                    text: _query.trim().isNotEmpty
                        ? S.notesNoMatch
                        : state.filter.linked
                        ? S.notesNoLinked
                        : S.notesEmptyAll,
                  )
                : LayoutBuilder(
                    builder: (context, c) {
                      // 平板横屏：中间一栏是书名（或类别、颜色），右边是选中那一组的笔记
                      _split =
                          isTabletLayout(context) &&
                          c.maxWidth >= splitMinWidth &&
                          state.filter.by != NoteGroupBy.none &&
                          sections.isNotEmpty;
                      return _split
                          ? _splitContent(state, sections)
                          : _content(state, sections);
                    },
                  ),
          ),
        );
      },
    );
  }

  PreferredSizeWidget _normalBar(
    NotesViewState state,
    int count,
    VoidCallback? onFilter,
  ) {
    final p = context.palette;
    final view = state.view;
    final filtered = state.filter != NoteFilter.defaults;
    return AppBar(
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(S.tabNotes),
          const SizedBox(width: 8),
          Text(S.notesCount(count), style: titleCountStyle(context)),
        ],
      ),
      actions: [
        IconButton(
          tooltip: S.notesSearch,
          onPressed: () => setState(() => _searching = true),
          icon: const Icon(Icons.search_rounded),
        ),
        IconButton(
          tooltip: S.shelfFilter,
          isSelected: filtered,
          onPressed: onFilter,
          icon: Icon(
            Icons.filter_list_rounded,
            color: filtered ? p.accent : null,
          ),
        ),
        IconButton(
          tooltip: S.notesSwitchView(
            view == NotesView.grid ? S.notesViewGrid : S.notesViewList,
          ),
          onPressed: () =>
              unawaited(ref.read(notesViewProvider.notifier).toggleView()),
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(
              view == NotesView.grid
                  ? Icons.grid_view_rounded
                  : Icons.view_agenda_outlined,
              key: ValueKey(view),
            ),
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  PreferredSizeWidget _searchBar() => AppBar(
    leading: BackButton(
      onPressed: () {
        setState(() => _searching = false);
        _setQuery('');
      },
    ),
    titleSpacing: 0,
    title: TextField(
      autofocus: true,
      decoration: InputDecoration(
        hintText: S.notesSearch,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
      ),
      onChanged: _setQuery,
    ),
  );

  /// 多选时的顶栏：和平时一样高，只换成"已选几条"和全选
  PreferredSizeWidget _selectionBar(Map<String, NoteWithBook> shown) {
    final sel = _selected!;
    final allOn = shown.isNotEmpty && shown.keys.every(sel.contains);
    return AppBar(
      leading: IconButton(
        tooltip: S.exitSelection,
        icon: const Icon(Icons.close_rounded),
        onPressed: () => _select(null),
      ),
      titleSpacing: 0,
      title: Text(S.notesSelected(sel.length)),
      actions: [
        TextButton(
          onPressed: () => setState(
            () => allOn ? sel.removeAll(shown.keys) : sel.addAll(shown.keys),
          ),
          child: Text(allOn ? S.selectNone : S.selectAll),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  /// 多选时从底部拉出的操作栏
  Widget _actions(List<NoteWithBook> chosen) {
    VoidCallback? when(Future<void> Function() f) =>
        chosen.isEmpty ? null : () => unawaited(f());
    return SelectionBar(
      actions: [
        PanelAction(
          Icons.style_outlined,
          S.cardTitle,
          when(() => showNoteCardSheet(context, chosen)),
        ),
        PanelAction(
          Icons.ios_share_rounded,
          S.mdExport,
          when(() => exportNotes(context, ref, chosen)),
        ),
        PanelAction(
          Icons.delete_outline_rounded,
          S.deleteSelected,
          when(() => _delete(chosen)),
        ),
      ],
    );
  }

  Future<void> _delete(List<NoteWithBook> chosen) async {
    // 有关联的笔记列出来
    final ok = await confirmNotesDelete(context, ref, [
      for (final i in chosen) i.note.id,
    ]);
    if (!ok || !mounted) return;
    final repo = ref.read(noteRepositoryProvider);
    for (final i in chosen) {
      await repo.delete(i.note.id);
    }
    if (!mounted) return;
    _select(null);
    unawaited(showToast(context, S.notesDeleted(chosen.length)));
  }

  Future<void> _pickFilter(List<NoteWithBook> all, NoteFilter current) async {
    final f = await showSheet<NoteFilter>(
      context,
      builder: (ctx) => _FilterSheet(current: current, items: all),
    );
    if (f == null) return;
    await ref.read(notesViewProvider.notifier).setFilter(f);
  }

  /// 按书分组：每本书一张卡片（封面、书名、笔记数、进度），点一下在卡片里展开这本书的笔记。
  /// 默认收起，一屏看到的是书的列表；搜索、只看一本书时默认展开。
  Widget _bookContent(NotesViewState state, List<NoteSection> sections) {
    final p = context.palette;
    final grid = state.view == NotesView.grid;
    final sel = _selected;
    final openByDefault =
        _query.trim().isNotEmpty ||
        state.filter.only != null ||
        sections.length == 1;
    Widget bookSliver(NoteSection s) {
      final toggled = openByDefault ? _bookClosed : _bookOpen;
      final open = openByDefault != toggled.contains(s.key);
      const radius = Radius.circular(14);
      final header = Material(
        type: MaterialType.transparency,
        borderRadius: open
            ? const BorderRadius.vertical(top: radius)
            : const BorderRadius.all(radius),
        clipBehavior: Clip.antiAlias,
        child: NotesBookHeader(
          key: ValueKey('book:${s.key}'),
          section: s,
          open: open,
          onToggle: () => setState(() {
            if (!toggled.remove(s.key)) toggled.add(s.key);
          }),
          selecting: sel != null,
          allSelected:
              sel != null && s.items.every((i) => sel.contains(i.note.id)),
          onSelectAll: () => setState(() {
            final ids = [for (final i in s.items) i.note.id];
            if (ids.every(sel!.contains)) {
              sel.removeAll(ids);
            } else {
              sel.addAll(ids);
            }
          }),
          onExport: () =>
              unawaited(showExportBooksSheet(context, ref, bookId: s.key)),
        ),
      );
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 3, 16, 3),
        // 和设置页的折叠卡片一样：白底、细边，展开时边框换成淡绿
        sliver: DecoratedSliver(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: const BorderRadius.all(radius),
            border: Border.all(
              color: open ? p.accentSoft : p.hairline,
              width: open ? 1 : hairlineWidth * 1.5,
            ),
          ),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(child: header),
              if (open) ...[
                SliverToBoxAdapter(
                  child: Container(
                    height: hairlineWidth,
                    margin: const EdgeInsets.symmetric(horizontal: 14),
                    color: p.hairline,
                  ),
                ),
                if (grid)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: _gridColumns(context),
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 0.95,
                      ),
                      itemCount: s.items.length,
                      itemBuilder: (context, i) {
                        final item = s.items[i];
                        return NoteGridTile(
                          key: ValueKey(item.note.id),
                          item: item,
                          showBook: false,
                          selecting: sel != null,
                          selected: sel?.contains(item.note.id) ?? false,
                          onTap: () => _open(item),
                          onLongPress: () => _longPress(item),
                        );
                      },
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
                    sliver: SliverList.builder(
                      itemCount: s.items.length,
                      itemBuilder: (context, i) {
                        final item = s.items[i];
                        return NoteListTile(
                          key: ValueKey(item.note.id),
                          item: item,
                          showBook: false,
                          margin: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                          selecting: sel != null,
                          selected: sel?.contains(item.note.id) ?? false,
                          onTap: () => _open(item),
                          onLongPress: () => _longPress(item),
                        );
                      },
                    ),
                  ),
              ],
            ],
          ),
        ),
      );
    }

    final live = [
      for (final s in sections)
        if (!s.gone) s,
    ];
    final gone = [
      for (final s in sections)
        if (s.gone) s,
    ];
    final goneOpen = _goneToggled != openByDefault;
    return CustomScrollView(
      key: ValueKey((state.view, NoteGroupBy.book)),
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 4)),
        for (final s in live) bookSliver(s),
        // 从书架删掉的书：笔记都还在，书名照样显示，整体收在最下面
        if (gone.isNotEmpty)
          SliverToBoxAdapter(
            child: _GoneHeader(
              count: gone.length,
              notes: gone.fold(0, (n, s) => n + s.items.length),
              open: goneOpen,
              onToggle: () => setState(() => _goneToggled = !_goneToggled),
            ),
          ),
        if (goneOpen)
          for (final s in gone) bookSliver(s),
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
      ],
    );
  }

  /// 平板横屏分栏：中间一栏列出各组（按书分组时是书名和作者），右边是选中那一组的笔记；
  /// 点一条笔记，详情从右边盖上来（只盖住右边一大半），点左边露出来的地方关掉
  Widget _splitContent(NotesViewState state, List<NoteSection> sections) {
    final p = context.palette;
    final by = state.filter.by;
    final books = by == NoteGroupBy.book;
    final shelf = books
        ? ref.watch(shelfByIdProvider)
        : const <String, ShelfItem>{};
    final current =
        sections.where((s) => s.key == _paneKey).firstOrNull ?? sections.first;
    final sel = _selected;
    final grid = state.view == NotesView.grid;
    String label(NoteSection s) =>
        by == NoteGroupBy.book ? s.label : builtinLabel(s.label);
    final list = ListView(
      padding: const EdgeInsets.symmetric(vertical: 6),
      children: [
        for (final s in sections)
          SplitListTile(
            key: ValueKey('pane:${s.key}'),
            title: label(s),
            subtitle: books ? s.sub : null,
            trailing: '${s.items.length}',
            selected: s.key == current.key,
            leading: books
                ? SizedBox(
                    width: 28,
                    height: 40,
                    child: switch (shelf[s.key]) {
                      final item? => ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: ShelfCover(item: item, shadow: false),
                      ),
                      null => Icon(
                        Icons.menu_book_outlined,
                        size: 20,
                        color: p.inkFaint,
                      ),
                    },
                  )
                : null,
            onTap: () {
              setState(() => _paneKey = s.key);
              if (_panelNote != null) _closePanel();
            },
          ),
      ],
    );
    final items = current.items;
    final content = LayoutBuilder(
      builder: (context, c) => CustomScrollView(
        key: ValueKey(('pane', current.key, state.view)),
        slivers: [
          if (grid)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: gridColumns(c.maxWidth - 32, tile: _tile),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.95,
                ),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final item = items[i];
                  return NoteGridTile(
                    key: ValueKey(item.note.id),
                    item: item,
                    showBook: !books,
                    selecting: sel != null,
                    selected: sel?.contains(item.note.id) ?? false,
                    onTap: () => _open(item),
                    onLongPress: () => _longPress(item),
                  );
                },
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 28),
              sliver: SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final item = items[i];
                  return NoteListTile(
                    key: ValueKey(item.note.id),
                    item: item,
                    showBook: !books,
                    selecting: sel != null,
                    selected: sel?.contains(item.note.id) ?? false,
                    onTap: () => _open(item),
                    onLongPress: () => _longPress(item),
                  );
                },
              ),
            ),
        ],
      ),
    );
    final open = _panelNote;
    return SplitPane(
      list: list,
      content: SidePanelHost(
        onClose: _closePanel,
        panel: open == null
            ? null
            : NoteDetailPage(
                key: ValueKey(open),
                noteId: open,
                onClose: _closePanel,
              ),
        child: content,
      ),
    );
  }

  Widget _content(NotesViewState state, List<NoteSection> sections) {
    final by = state.filter.by;
    if (by == NoteGroupBy.book) return _bookContent(state, sections);
    final grid = state.view == NotesView.grid;
    final sel = _selected;
    // 按书分组走 [_bookContent]，这里的笔记都要显示书名
    const showBook = true;
    return CustomScrollView(
      key: ValueKey((state.view, by)),
      slivers: [
        for (final s in sections) ...[
          if (by != NoteGroupBy.none)
            SliverToBoxAdapter(
              child: _SectionHeader(
                section: s,
                by: by,
                collapsed: _collapsed.contains('${by.name}:${s.key}'),
                onToggle: () => setState(() {
                  final k = '${by.name}:${s.key}';
                  if (!_collapsed.remove(k)) _collapsed.add(k);
                }),
                selecting: sel != null,
                allSelected:
                    sel != null &&
                    s.items.every((i) => sel.contains(i.note.id)),
                onSelectAll: () => setState(() {
                  final ids = [for (final i in s.items) i.note.id];
                  if (ids.every(sel!.contains)) {
                    sel.removeAll(ids);
                  } else {
                    sel.addAll(ids);
                  }
                }),
                // 按类别、颜色分组：导出这一组
                onExport: () => unawaited(exportNotes(context, ref, s.items)),
              ),
            ),
          if (by != NoteGroupBy.none &&
              _collapsed.contains('${by.name}:${s.key}'))
            const SliverToBoxAdapter(child: SizedBox.shrink())
          else if (grid)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: _gridColumns(context),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.95,
                ),
                itemCount: s.items.length,
                itemBuilder: (context, i) {
                  final item = s.items[i];
                  return NoteGridTile(
                    key: ValueKey(item.note.id),
                    item: item,
                    showBook: showBook,
                    selecting: sel != null,
                    selected: sel?.contains(item.note.id) ?? false,
                    onTap: () => _open(item),
                    onLongPress: () => _longPress(item),
                  );
                },
              ),
            )
          else
            SliverList.builder(
              itemCount: s.items.length,
              itemBuilder: (context, i) {
                final item = s.items[i];
                return NoteListTile(
                  key: ValueKey(item.note.id),
                  item: item,
                  showBook: showBook,
                  selecting: sel != null,
                  selected: sel?.contains(item.note.id) ?? false,
                  onTap: () => _open(item),
                  onLongPress: () => _longPress(item),
                );
              },
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
      ],
    );
  }
}

/// 组标题（按类别、颜色分组）：点一下折叠 / 展开这一组（右边一个小箭头），右边可以导出这一组
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.section,
    required this.by,
    required this.collapsed,
    required this.onToggle,
    required this.selecting,
    required this.allSelected,
    required this.onSelectAll,
    required this.onExport,
  });

  final NoteSection section;
  final NoteGroupBy by;
  final bool collapsed;
  final VoidCallback onToggle;
  final bool selecting;
  final bool allSelected;
  final VoidCallback onSelectAll;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      expanded: !collapsed,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 8, 2),
          child: SizedBox(
            height: 36,
            child: Row(
              children: [
                AnimatedRotation(
                  turns: collapsed ? -0.25 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    Icons.expand_more_rounded,
                    size: 18,
                    color: p.inkFaint,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: builtinLabel(section.label),
                          style: TextStyle(
                            fontFamily: context.titleFont,
                            fontSize: 14,
                            letterSpacing: 0.5,
                            color: p.ink,
                          ),
                        ),
                        if (section.sub != null)
                          TextSpan(
                            text: '  ${section.sub}',
                            style: TextStyle(fontSize: 11.5, color: p.inkFaint),
                          ),
                        TextSpan(
                          text: '  ${section.items.length}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.inkFaint,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (selecting)
                  TextButton(
                    onPressed: onSelectAll,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(
                      allSelected ? S.notesUnselectGroup : S.notesSelectGroup,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  )
                else
                  IconButton(
                    tooltip: S.mdExportGroup,
                    visualDensity: VisualDensity.compact,
                    onPressed: onExport,
                    icon: Icon(
                      Icons.ios_share_rounded,
                      size: 17,
                      color: p.inkFaint,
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

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.current, required this.items});

  final NoteFilter current;
  final List<NoteWithBook> items;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late NoteGroupBy _by = widget.current.by;
  late String? _only = widget.current.only;
  late bool _linked = widget.current.linked;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final groups = _by == NoteGroupBy.none
        ? const <NoteSection>[]
        : groupNotes(widget.items, _by);
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Text(
        t,
        style: TextStyle(fontSize: 12, letterSpacing: 0.3, color: p.inkFaint),
      ),
    );
    return SheetFrame(
      title: S.shelfFilter,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.cancel),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            NoteFilter(_by, only: _only, linked: _linked),
          ),
          child: Text(S.confirm),
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            label(S.noteLinks),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SelectPill(
                  label: S.filterAll,
                  selected: !_linked,
                  onTap: () => setState(() => _linked = false),
                ),
                SelectPill(
                  label: S.filterLinkedOnly,
                  selected: _linked,
                  onTap: () => setState(() => _linked = true),
                ),
              ],
            ),
            const SizedBox(height: 18),
            label(S.filterGroupBy),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in NoteGroupBy.values)
                  SelectPill(
                    label: S.noteGroupNames[g.index],
                    selected: g == _by,
                    onTap: () => setState(() {
                      _by = g;
                      _only = null;
                    }),
                  ),
              ],
            ),
            if (groups.isNotEmpty) ...[
              const SizedBox(height: 18),
              label(S.filterOnly),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SelectPill(
                    label: S.filterAll,
                    selected: _only == null,
                    dense: true,
                    onTap: () => setState(() => _only = null),
                  ),
                  for (final g in groups)
                    SelectPill(
                      label: '${builtinLabel(g.label)} ${g.items.length}',
                      selected: _only == g.key,
                      dense: true,
                      onTap: () => setState(() => _only = g.key),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 按书分组时最下面的"已删除的书"：点一下展开 / 收起这些书（每本书还是一张能展开的卡片）
class _GoneHeader extends StatelessWidget {
  const _GoneHeader({
    required this.count,
    required this.notes,
    required this.open,
    required this.onToggle,
  });

  final int count;
  final int notes;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 8, 8),
            child: Row(
              children: [
                Icon(Icons.inventory_2_outlined, size: 17, color: p.inkFaint),
                const SizedBox(width: 8),
                Text(
                  S.notesGoneBooks(count),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: AppWeights.semibold,
                    color: p.inkSoft,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    S.notesGoneBooksHint(notes),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: p.inkFaint),
                  ),
                ),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    Icons.expand_more_rounded,
                    size: 20,
                    color: p.inkFaint,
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

class _Empty extends StatelessWidget {
  const _Empty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13.5,
          height: 1.7,
          color: context.palette.inkSoft,
        ),
      ),
    ),
  );
}

/// 平板上一张小方卡大约多宽（比手机上的小一点）
const _tile = 128.0;

/// 网格视图每排几张小方卡：手机上三张；平板上卡片比手机上还小一点，一排多放几张
int _gridColumns(BuildContext context) => isTabletLayout(context)
    ? gridColumns(MediaQuery.sizeOf(context).width - 32, tile: _tile)
    : 3;
