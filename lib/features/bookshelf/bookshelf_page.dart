import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/format.dart';
import '../../app/logo.dart';
import '../../app/pills.dart';
import '../../app/router.dart';
import '../../app/selection_bar.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/resource_kind.dart';
import '../reader/reader_system.dart';
import 'book_files.dart';
import 'cover_sheet.dart';
import 'import/import_controller.dart';
import 'import/import_pages.dart';
import 'library.dart';
import 'shelf_grouping.dart';
import 'shelf_prefs.dart';
import 'shelf_scope.dart';
import 'shelf_sheets.dart';
import 'shelf_view.dart';
import 'shelf_views.dart';

/// 书架：顶部一排按键——搜索、筛选、导入、切换视图（网格 ⇄ 列表）。
/// 顶部"书架"后面是书的总数；第一排左边书架语录，右边在读区。长按一本书进入多选，操作按键从底部拉出：
/// 加入书单、标签、重命名、详情、删除。搜索、多选时页面上面的内容都不动。
class BookshelfPage extends ConsumerStatefulWidget {
  const BookshelfPage({super.key});

  @override
  ConsumerState<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends ConsumerState<BookshelfPage> {
  bool _searching = false;
  String _query = '';
  bool _startupMarked = false;

  /// 多选中的书（null = 没在多选）
  Set<String>? _selected;

  /// 折叠起来的组（按"分组方式:组"记，换分组方式后各记各的）
  final _collapsed = <String>{};
  late final ShellNavHidden _nav = ref.read(shellNavHiddenProvider.notifier);

  static const _viewIcons = [
    Icons.grid_view_rounded,
    Icons.view_agenda_outlined,
  ];

  void _select(Set<String>? s) {
    setState(() => _selected = s);
    _nav.set(s != null);
  }

  @override
  void dispose() {
    // 离开书架时还在多选：把底部导航放出来（不能在这一帧里改 provider）
    if (_selected != null) unawaited(Future.microtask(() => _nav.set(false)));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 记下状态栏、手势条高度：阅读页沉浸式全屏时用它算页面，系统栏显示与否页面都不变
    ReaderInsets.observe(MediaQuery.paddingOf(context));
    final shelf = ref.watch(shelfProvider);
    final view = ref.watch(shelfViewProvider);
    // 平板上侧栏"我的书架"只看书籍、"我的文献"只看文献（手机上都看）；两边的筛选各存一份
    final scope = isTabletLayout(context)
        ? ref.watch(shelfKindScopeProvider)
        : null;
    final filter = ref.watch(filtersFor(scope))[view]!;
    final booklists = ref.watch(booklistsProvider).value ?? const [];
    final session = ref.watch(sessionReadsProvider);
    final prefs = ref.watch(shelfPrefsProvider);
    final motto = ref.watch(shelfMottoProvider);
    final imports = ref.watch(importControllerProvider);

    if (shelf is AsyncData && !_startupMarked) {
      _startupMarked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // 一次性修正：早期导入的书名带换行（只取第一行）
        unawaited(ref.read(bookRepositoryProvider).fixMultilineTitles());
      });
    }

    final everything = shelf.value ?? const <ShelfItem>[];
    final all = scope == null
        ? everything
        : [
            for (final i in everything)
              if (ResourceKind.of(i.book) == scope) i,
          ];
    final q = _query.toLowerCase();
    final shown = q.isEmpty
        ? all
        : all
              .where(
                (i) =>
                    i.book.title.toLowerCase().contains(q) ||
                    (i.book.author?.toLowerCase().contains(q) ?? false),
              )
              .toList();
    final sections = applyShelfFilter(shown, filter, booklists: booklists);
    final reading = readingNowItems(prefs.scope, all, session, DateTime.now());
    final visible = {
      for (final s in sections)
        for (final i in s.items) i.book.id,
    };
    final filtered = filter != ShelfFilters.defaults[view];

    return PopScope(
      canPop: _selected == null && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selected != null) {
          _select(null);
        } else {
          setState(() {
            _searching = false;
            _query = '';
          });
        }
      },
      child: Scaffold(
        appBar: _selected != null
            ? _selectionBar(visible)
            : _searching
            ? _searchBar()
            : _normalBar(view, filtered, all.length, scope, () {
                unawaited(_pickFilter(view, filter, shown, booklists));
              }),
        bottomNavigationBar: _selected == null
            ? null
            : _actions([
                for (final i in all)
                  if (_selected!.contains(i.book.id)) i,
              ]),
        body: Stack(
          children: [
            Positioned.fill(
              child: switch (shelf) {
                AsyncData() when everything.isEmpty => const _EmptyShelf(),
                // 换视图直接换，不做淡入淡出：淡入淡出时新旧两层叠在一起，语录、在读区看起来在闪
                AsyncData() => KeyedSubtree(
                  key: ValueKey((view, prefs.gridRow)),
                  child: Builder(
                    builder: (_) => _content(
                      view,
                      ShelfViewArgs(
                        sections: sections,
                        reading: reading,
                        scope: prefs.scope,
                        motto: motto,
                        gridRow: prefs.gridRow,
                        readingStyle: prefs.style,
                        selected: _selected,
                        onTap: _tap,
                        onLongPress: _longPress,
                        onEditMotto: () => unawaited(_editMotto(motto)),
                        collapsed: _collapsed,
                        onToggleSection: (k) => setState(() {
                          if (!_collapsed.remove(k)) _collapsed.add(k);
                        }),
                        // 平板上从侧栏只看某个状态、标签、书单的书：不放语录、在读区
                        firstRow:
                            !(isTabletLayout(context) &&
                                (filter.only != null ||
                                    scope == ResourceKind.paper)),
                        emptyText: visible.isEmpty
                            ? (_query.isNotEmpty
                                  ? S.shelfSearchEmpty
                                  : all.isEmpty && scope == ResourceKind.paper
                                  ? S.shelfNoPapers
                                  : all.isEmpty && scope == ResourceKind.book
                                  ? S.shelfNoBooks
                                  : S.shelfFilterEmpty)
                            : null,
                      ),
                    ),
                  ),
                ),
                AsyncError() => Center(child: Text(S.bookshelfLoadFailed)),
                _ => const SizedBox.shrink(),
              },
            ),
            // 导入进度浮在底部，不把书往下挤
            if (imports.busy)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _ImportProgress(tasks: imports.tasks),
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(ShelfView view, ShelfViewArgs args) => switch (view) {
    ShelfView.grid => GridShelf(args: args),
    ShelfView.list => ListShelf(args: args),
  };

  PreferredSizeWidget _normalBar(
    ShelfView view,
    bool filtered,
    int total,
    ResourceKind? scope,
    VoidCallback onFilter,
  ) {
    final p = context.palette;
    return AppBar(
      // "书架"后面跟着书的总数（和笔记页的条数一样的位置）
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(scope == ResourceKind.paper ? S.sidePapers : S.bookshelfTitle),
          if (total > 0) ...[
            const SizedBox(width: 8),
            Text(S.shelfTotal(total), style: titleCountStyle(context)),
          ],
        ],
      ),
      // 右上角依次：导入（+）、搜索、筛选、视图
      actions: [
        IconButton(
          tooltip: S.importBooks,
          onPressed: () => showImportMenu(context, ref),
          icon: const Icon(Icons.add_rounded),
        ),
        IconButton(
          tooltip: S.shelfSearch,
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
          tooltip: S.shelfSwitchView(S.shelfViewNames[view.index]),
          onPressed: () =>
              unawaited(ref.read(shelfViewProvider.notifier).cycle()),
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(_viewIcons[view.index], key: ValueKey(view)),
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  PreferredSizeWidget _searchBar() => AppBar(
    leading: BackButton(
      onPressed: () => setState(() {
        _searching = false;
        _query = '';
      }),
    ),
    titleSpacing: 0,
    title: TextField(
      autofocus: true,
      decoration: InputDecoration(
        hintText: S.shelfSearchHint,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
      ),
      onChanged: (v) => setState(() => _query = v.trim()),
    ),
  );

  /// 多选时的顶栏：和平时一样高，只换成"已选几本"和全选
  PreferredSizeWidget _selectionBar(Set<String> visible) {
    final sel = _selected!;
    final allOn = visible.isNotEmpty && visible.every(sel.contains);
    return AppBar(
      leading: IconButton(
        tooltip: S.exitSelection,
        icon: const Icon(Icons.close_rounded),
        onPressed: () => _select(null),
      ),
      titleSpacing: 0,
      title: Text(S.selectedCount(sel.length)),
      actions: [
        TextButton(
          onPressed: () => setState(
            () => allOn ? sel.removeAll(visible) : sel.addAll(visible),
          ),
          child: Text(allOn ? S.selectNone : S.selectAll),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  /// 多选时从底部拉出的操作栏
  Widget _actions(List<ShelfItem> chosen) {
    final one = chosen.length == 1 ? chosen.single : null;
    VoidCallback? when(bool ok, Future<void> Function() f) =>
        ok ? () => unawaited(f()) : null;
    return SelectionBar(
      actions: [
        PanelAction(
          Icons.playlist_add_rounded,
          S.addToBooklist,
          when(chosen.isNotEmpty, () async {
            await showBooklistSheet(context, [for (final i in chosen) i.book]);
            if (mounted) _select(null);
          }),
        ),
        PanelAction(
          Icons.sell_outlined,
          S.editTags,
          when(chosen.isNotEmpty, () async {
            await showTagSheet(context, [for (final i in chosen) i.book]);
            if (mounted) _select(null);
          }),
        ),
        PanelAction(
          Icons.drive_file_rename_outline_rounded,
          S.bookRename,
          when(one != null, () async {
            final done = await renameBook(context, ref, one!.book);
            if (done && mounted) _select(null);
          }),
        ),
        PanelAction(
          Icons.image_outlined,
          S.coverChange,
          when(one != null, () async {
            await showCoverSheet(context, one!);
            if (mounted) _select(null);
          }),
        ),
        PanelAction(
          Icons.more_horiz_rounded,
          S.shelfMore,
          when(chosen.isNotEmpty, () => _more(chosen)),
        ),
      ],
    );
  }

  /// "更多"：书籍信息、删除、导出、分享
  Future<void> _more(List<ShelfItem> chosen) async {
    final one = chosen.length == 1 ? chosen.single : null;
    final action = await showSheet<_More>(
      context,
      builder: (context) => SheetFrame(
        title: S.selectedCount(chosen.length),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (a, icon, label) in [
              (_More.info, Icons.info_outline_rounded, S.bookInfo),
              (_More.export, Icons.drive_folder_upload_outlined, S.bookExport),
              (_More.share, Icons.ios_share_rounded, S.bookShare),
              (_More.delete, Icons.delete_outline_rounded, S.deleteSelected),
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon),
                title: Text(label),
                subtitle: a == _More.info && one == null
                    ? Text(S.shelfMoreOneOnly)
                    : null,
                enabled: a != _More.info || one != null,
                onTap: () => Navigator.pop(context, a),
              ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _More.info:
        await showBookInfoSheet(context, ref, one!);
      case _More.delete:
        final n = await confirmDeleteBooks(context, ref, chosen);
        if (!mounted || n == 0) return;
        _select(null);
        unawaited(
          showToast(
            context,
            n == 1 ? S.bookDeleted(chosen.single.book.title) : S.deletedMany(n),
          ),
        );
      case _More.export:
      case _More.share:
        await _sendFiles(chosen, share: action == _More.share);
    }
  }

  /// 导出到文件夹 / 用系统分享发出去。本机没有文件的书（纸质书、别的设备同步来的）跳过。
  Future<void> _sendFiles(List<ShelfItem> chosen, {required bool share}) async {
    final (:files, :skipped) = bookFilesOf(chosen, ref.read(appPathsProvider));
    if (files.isEmpty) {
      unawaited(showToast(context, S.bookFilesNone));
      return;
    }
    try {
      if (share) {
        if (files.length > 1) unawaited(showToast(context, S.bookSharePacking));
        await shareBookFiles(
          files,
          zipName: S.bookShareZipName(files.length),
          title: S.bookShare,
        );
        if (skipped > 0 && mounted) {
          unawaited(showToast(context, S.bookFilesSkipped(skipped)));
        }
      } else {
        final n = await exportBookFiles(files);
        if (n == null || !mounted) return;
        unawaited(
          showToast(
            context,
            n == 0 ? S.bookExportFailed : S.bookExported(n, skipped),
          ),
        );
        if (n > 0) _select(null);
      }
    } on Object {
      if (mounted) {
        unawaited(
          showToast(context, share ? S.bookShareFailed : S.bookExportFailed),
        );
      }
    }
  }

  Future<void> _pickFilter(
    ShelfView view,
    ShelfFilter current,
    List<ShelfItem> items,
    List<Booklist> booklists,
  ) async {
    final f = await showShelfFilterSheet(
      context,
      current: current,
      items: items,
      booklists: booklists,
    );
    if (f == null || !mounted) return;
    final scope = isTabletLayout(context)
        ? ref.read(shelfKindScopeProvider)
        : null;
    await ref.read(filtersFor(scope).notifier).set(view, f);
  }

  Future<void> _editMotto(ShelfMotto current) async {
    if (_selected != null) return;
    final m = await showMottoSheet(context, current);
    if (m != null) await ref.read(shelfMottoProvider.notifier).set(m);
  }

  void _tap(ShelfItem item) {
    final sel = _selected;
    if (sel != null) {
      setState(() {
        if (!sel.remove(item.book.id)) sel.add(item.book.id);
      });
      return;
    }
    _open(item);
  }

  void _longPress(ShelfItem item) {
    final sel = _selected;
    if (sel != null) {
      setState(() => sel.add(item.book.id));
    } else {
      _select({item.book.id});
    }
  }

  /// 打开一本书
  void _open(ShelfItem item) {
    if (item.missingFile) {
      unawaited(showToast(context, S.shelfMissingTap));
      return;
    }
    unawaited(context.push(AppRoutes.reader(item.book.id)));
  }
}

enum _More { info, export, share, delete }

/// 导入进度（大文件导入时显示进度，不卡界面）。浮在书架底部。
class _ImportProgress extends StatelessWidget {
  const _ImportProgress({required this.tasks});

  final List<ImportTask> tasks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = context.palette;
    return Material(
      color: p.surface,
      shape: Border(
        top: BorderSide(color: p.hairline, width: hairlineWidth),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${S.importing}（${tasks.where((t) => t.status == ImportTaskStatus.done || t.status == ImportTaskStatus.failed).length}/${tasks.length}）',
              style: theme.textTheme.labelMedium,
            ),
            for (final t
                in tasks
                    .where(
                      (t) =>
                          t.status == ImportTaskStatus.copying ||
                          t.status == ImportTaskStatus.waiting,
                    )
                    .take(3)) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  if (t.total > 0)
                    Text(
                      '${formatBytes(t.copied)} / ${formatBytes(t.total)}',
                      style: theme.textTheme.labelSmall,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: t.status == ImportTaskStatus.waiting ? 0 : t.progress,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyShelf extends ConsumerWidget {
  const _EmptyShelf();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LogoMark(size: 88, plain: true),
            const SizedBox(height: 20),
            Text(
              S.bookshelfEmptyTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              S.bookshelfEmptyHint,
              style: TextStyle(fontSize: 13.5, height: 1.6, color: p.inkSoft),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: () => showImportMenu(context, ref),
              child: Text(S.importBooks),
            ),
          ],
        ),
      ),
    );
  }
}
