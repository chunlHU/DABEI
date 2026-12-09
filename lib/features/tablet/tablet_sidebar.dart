import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';
import '../../app/logo.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/book_repository.dart';
import '../../data/providers.dart';
import '../../data/resource_kind.dart';
import '../bookshelf/library.dart';
import '../bookshelf/shelf_grouping.dart';
import '../bookshelf/shelf_scope.dart';
import '../bookshelf/shelf_view.dart';
import '../notes/note_labels.dart';
import '../notes/note_repository.dart';
import '../notes/notes_grouping.dart';
import '../notes/notes_view.dart';
import '../settings/my_profile.dart';
import 'tablet_prefs.dart';

/// 侧栏展开时多宽
const sidebarWidth = 188.0;

/// 侧栏收起后的一窄条多宽（只剩图标）
const sidebarRailWidth = 64.0;

/// 现在在哪一页（App 内的地址，如 `/notes`、`/booklist/xx`）；还没有页面时是空的
String currentLocation(GoRouter router) {
  final c = router.routerDelegate.currentConfiguration;
  return c.isEmpty ? '' : c.last.matchedLocation;
}

/// 从侧栏换页：先关掉盖在上面的页面（书单、统计、设置……），回到底下那四个页面，
/// 再换到 [location]。底下四个页面（书库、书架、笔记、我的）一直保留着，滚动位置都在。
/// [push] 为 true 时 [location] 是盖在上面的页面，否则是底下四个页面之一
void sidebarGo(GoRouter router, String location, {bool push = false}) {
  if (currentLocation(router) == location) return;
  // go_router 没有 onExit 的页面是同步关掉的，关完再 push 就叠在底下的页面上
  for (var guard = 0; guard < 20 && router.canPop(); guard++) {
    router.pop();
  }
  if (push) {
    unawaited(router.push(location));
  } else {
    router.go(location);
  }
}

/// 侧栏里哪一项是选中的
String sidebarSelection(
  String location,
  ShelfFilter shelf,
  NoteFilter notes, {
  ResourceKind? scope = ResourceKind.book,
}) {
  if (location == AppRoutes.bookshelf) {
    if (scope == null && shelf.by == ShelfGroupBy.status) {
      return 'state:${shelf.only ?? ''}';
    }
    if (scope == null && shelf.by == ShelfGroupBy.tag && shelf.only != null) {
      return 'btag:${shelf.only}';
    }
    return scope == ResourceKind.paper
        ? SidebarItem.papers.name
        : SidebarItem.shelf.name;
  }
  if (location == AppRoutes.notes) {
    if (notes.by == NoteGroupBy.tag && notes.only != null) {
      return 'ntag:${notes.only}';
    }
    return SidebarItem.notes.name;
  }
  if (location.startsWith('/note/')) return SidebarItem.notes.name;
  if (location == AppRoutes.library) return SidebarItem.library.name;
  return 'me';
}

/// 书籍状态这一组：项目 → 书架上的状态（"全部"是按状态分组、全都显示）
const _stateOf = {
  SidebarItem.all: '',
  SidebarItem.reading: ReadState.reading,
  SidebarItem.unread: ReadState.unread,
  SidebarItem.done: ReadState.done,
};

/// 侧栏项目的名字（设置页里列出来勾选时也用）
String sidebarItemLabel(SidebarItem i) => _TabletSidebarState.labelOf(i);

/// 平板的左侧栏：上面是 App 名字和收起按键；中间三组（页面、书籍状态、标签）；
/// 最下面是我的形象，点开是"我的"。收起时只剩一窄条：页面的图标、展开按键、头像。
class TabletSidebar extends ConsumerStatefulWidget {
  const TabletSidebar({
    super.key,
    required this.location,
    required this.open,
    required this.onToggle,
  });

  final String location;
  final bool open;

  /// 顶上的收起 / 展开按键
  final VoidCallback onToggle;

  @override
  ConsumerState<TabletSidebar> createState() => _TabletSidebarState();
}

class _TabletSidebarState extends ConsumerState<TabletSidebar> {
  /// 收起来的标签组（书籍标签、笔记标签），只在这次打开 App 里记着
  final _folded = <SidebarItem>{};

  GoRouter get _router => ref.read(routerProvider);

  static IconData iconOf(SidebarItem i) => switch (i) {
    SidebarItem.library => Icons.local_library_outlined,
    SidebarItem.shelf => Icons.auto_stories_outlined,
    SidebarItem.papers => Icons.article_outlined,
    SidebarItem.notes => Icons.edit_note_outlined,
    SidebarItem.all => Icons.library_books_outlined,
    SidebarItem.reading => Icons.schedule_rounded,
    SidebarItem.unread => Icons.radio_button_unchecked_rounded,
    SidebarItem.done => Icons.check_circle_outline_rounded,
    SidebarItem.bookTags => Icons.tag_rounded,
    SidebarItem.noteTags => Icons.label_outline_rounded,
  };

  static String labelOf(SidebarItem i) => switch (i) {
    SidebarItem.library => S.sideLibrary,
    SidebarItem.shelf => S.sideShelf,
    SidebarItem.papers => S.sidePapers,
    SidebarItem.notes => S.sideNotes,
    SidebarItem.all => S.sideAll,
    SidebarItem.reading => S.sideReading,
    SidebarItem.unread => S.sideUnread,
    SidebarItem.done => S.sideDone,
    SidebarItem.bookTags => S.sideBookTags,
    SidebarItem.noteTags => S.sideNoteTags,
  };

  // ---------------- 点了以后 ----------------

  ShelfFilters get _shelfFilters => ref.read(shelfFiltersProvider.notifier);
  ShelfView get _view => ref.read(shelfViewProvider);

  void _page(SidebarItem i) {
    switch (i) {
      case SidebarItem.library:
        sidebarGo(_router, AppRoutes.library);
      case SidebarItem.shelf || SidebarItem.papers:
        // 从侧栏的状态、标签过来的筛选回到默认（自己在筛选面板里选的分组方式不动）
        final f = ref.read(shelfFiltersProvider)[_view]!;
        if (f.by == ShelfGroupBy.status ||
            (f.by == ShelfGroupBy.tag && f.only != null)) {
          unawaited(_shelfFilters.set(_view, ShelfFilters.defaults[_view]!));
        }
        ref
            .read(shelfKindScopeProvider.notifier)
            .set(
              i == SidebarItem.papers ? ResourceKind.paper : ResourceKind.book,
            );
        sidebarGo(_router, AppRoutes.bookshelf);
      case SidebarItem.notes:
        final notes = ref.read(notesViewProvider.notifier);
        final f = ref.read(notesViewProvider).filter;
        if (f.by == NoteGroupBy.tag && f.only != null) {
          unawaited(notes.setFilter(NoteFilter.defaults));
        }
        sidebarGo(_router, AppRoutes.notes);
      default:
        break;
    }
  }

  void _state(SidebarItem i) {
    final s = _stateOf[i]!;
    // 书籍状态、标签：书籍和文献都列（和侧栏上的数量一样）
    ref.read(shelfKindScopeProvider.notifier).set(null);
    unawaited(
      _shelfFilters.set(
        _view,
        ShelfFilter.defaultFor(ShelfGroupBy.status, only: s.isEmpty ? null : s),
      ),
    );
    sidebarGo(_router, AppRoutes.bookshelf);
  }

  void _bookTag(String tag) {
    ref.read(shelfKindScopeProvider.notifier).set(null);
    unawaited(
      _shelfFilters.set(
        _view,
        ShelfFilter.defaultFor(ShelfGroupBy.tag, only: tag),
      ),
    );
    sidebarGo(_router, AppRoutes.bookshelf);
  }

  void _noteTag(String tag) {
    unawaited(
      ref
          .read(notesViewProvider.notifier)
          .setFilter(NoteFilter(NoteGroupBy.tag, only: tag)),
    );
    sidebarGo(_router, AppRoutes.notes);
  }

  // ---------------- 长按标签：重命名、删除 ----------------

  Future<void> _manageTag(String tag, {required bool note, int? books}) async {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null) return;
    final toast = Toaster.on(rootNavigatorKey.currentState?.overlay);
    if (note && presetNoteTags.contains(tag)) {
      unawaited(toast.show(S.tagPresetLocked));
      return;
    }
    final action = await showDialog<int>(
      context: ctx,
      builder: (c) => SimpleDialog(
        title: Text(builtinLabel(tag)),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 0),
            child: Text(S.tagRename),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 1),
            child: Text(
              S.tagDelete,
              style: TextStyle(color: Theme.of(c).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (action == null || !ctx.mounted) return;
    String? to;
    if (action == 0) {
      to = await _askName(ctx, tag);
      if (to == null || to == tag) return;
    } else {
      final ok = await showDialog<bool>(
        context: ctx,
        builder: (c) => AlertDialog(
          title: Text(S.tagDeleteTitle(builtinLabel(tag))),
          content: Text(note ? S.tagDeleteNotes : S.tagDeleteBooks(books ?? 0)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(S.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(S.tagDelete),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (note) {
      final n = await ref.read(noteRepositoryProvider).renameTag(tag, to);
      await ref.read(notesViewProvider.notifier).tagRenamed(tag, to);
      unawaited(toast.show(S.tagUpdatedNotes(n)));
    } else {
      final n = await ref.read(libraryRepositoryProvider).renameTag(tag, to);
      await _shelfFilters.tagRenamed(tag, to);
      await ref.read(paperFiltersProvider.notifier).tagRenamed(tag, to);
      unawaited(toast.show(S.tagUpdatedBooks(n)));
    }
  }

  Future<String?> _askName(BuildContext ctx, String tag) async {
    final name = await showDialog<String>(
      context: ctx,
      builder: (_) => _RenameDialog(tag),
    );
    return name == null || name.isEmpty ? null : name;
  }

  // ---------------- 界面 ----------------

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final prefs = ref.watch(tabletPrefsProvider);
    final view = ref.watch(shelfViewProvider);
    final sel = sidebarSelection(
      widget.location,
      ref.watch(shelfFiltersProvider)[view]!,
      ref.watch(notesViewProvider).filter,
      scope: ref.watch(shelfKindScopeProvider),
    );
    final open = widget.open;
    final padTop = MediaQuery.paddingOf(context).top;
    return Material(
      color: pal.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: pal.hairline, width: hairlineWidth),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.only(top: padTop),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _head(open),
              Expanded(
                child: open
                    ? _full(prefs, sel)
                    : _rail(prefs.shown(SidebarGroup.pages), sel),
              ),
              Divider(height: hairlineWidth, color: pal.hairline),
              _me(open, sel == 'me'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _head(bool open) {
    final pal = context.palette;
    final toggle = IconButton(
      tooltip: open ? S.sideCollapse : S.sideExpand,
      onPressed: widget.onToggle,
      icon: Icon(
        open ? Icons.menu_open_rounded : Icons.menu_rounded,
        color: pal.inkSoft,
      ),
    );
    if (!open) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(child: toggle),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 6, 10),
      child: Row(
        children: [
          const LogoMark(size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              S.appName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          toggle,
        ],
      ),
    );
  }

  /// 收起时：只有页面这一组的图标
  Widget _rail(List<SidebarItem> pages, String sel) => ListView(
    padding: const EdgeInsets.symmetric(vertical: 4),
    children: [
      for (final i in pages)
        _RailTile(
          icon: iconOf(i),
          label: labelOf(i),
          selected: sel == i.name,
          onTap: () => _page(i),
        ),
    ],
  );

  Widget _full(TabletPrefs prefs, String sel) {
    final items = ref.watch(shelfProvider).value ?? const <ShelfItem>[];
    final pages = prefs.shown(SidebarGroup.pages);
    final states = prefs.shown(SidebarGroup.states);
    final tags = prefs.shown(SidebarGroup.tags);
    final stateCounts = <String, int>{};
    for (final i in items) {
      final s = ReadState.of(i);
      stateCounts[s] = (stateCounts[s] ?? 0) + 1;
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 16),
      children: [
        for (final i in pages)
          _SideTile(
            icon: iconOf(i),
            label: labelOf(i),
            selected: sel == i.name,
            onTap: () => _page(i),
          ),
        if (states.isNotEmpty) ...[
          _GroupHead(S.sideStates),
          for (final i in states)
            _SideTile(
              icon: iconOf(i),
              label: labelOf(i),
              count: i == SidebarItem.all
                  ? items.length
                  : stateCounts[_stateOf[i]] ?? 0,
              selected: sel == 'state:${_stateOf[i]}',
              onTap: () => _state(i),
            ),
        ],
        if (tags.isNotEmpty) ...[
          _GroupHead(S.sideTags),
          for (final i in tags)
            ...switch (i) {
              SidebarItem.bookTags => _bookTags(items, sel),
              _ => _noteTags(sel),
            },
        ],
      ],
    );
  }

  /// 一组标签：组名（点一下收起 / 展开），下面是用着的标签和数量
  List<Widget> _tagGroup(
    SidebarItem group,
    List<(String, int)> tags,
    String selPrefix,
    String sel,
    void Function(String) onTap,
    void Function(String, int) onLongPress,
  ) {
    final folded = _folded.contains(group);
    return [
      _SideTile(
        icon: iconOf(group),
        label: labelOf(group),
        trailing: Icon(
          folded ? Icons.expand_more_rounded : Icons.expand_less_rounded,
          size: 18,
          color: context.palette.inkFaint,
        ),
        onTap: () => setState(() {
          if (!_folded.remove(group)) _folded.add(group);
        }),
      ),
      if (!folded) ...[
        if (tags.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(44, 2, 8, 8),
            child: Text(
              S.sideNoTags,
              style: TextStyle(fontSize: 12, color: context.palette.inkFaint),
            ),
          ),
        for (final (t, n) in tags)
          _SideTile(
            indent: true,
            label: builtinLabel(t),
            count: n,
            selected: sel == '$selPrefix$t',
            onTap: () => onTap(t),
            onLongPress: () => onLongPress(t, n),
          ),
      ],
    ];
  }

  List<Widget> _bookTags(List<ShelfItem> items, String sel) {
    final tags = [
      for (final s in groupShelf(items, ShelfGroupBy.tag, allTags: true))
        if (s.label != untaggedLabel) (s.label, s.items.length),
    ];
    return _tagGroup(
      SidebarItem.bookTags,
      tags,
      'btag:',
      sel,
      _bookTag,
      (t, n) => unawaited(_manageTag(t, note: false, books: n)),
    );
  }

  List<Widget> _noteTags(String sel) {
    final counts = ref.watch(noteTagCountsProvider).value ?? const {};
    final names = counts.keys.toList()
      ..sort((a, b) {
        final pa = presetNoteTags.indexOf(a), pb = presetNoteTags.indexOf(b);
        if (pa >= 0 && pb >= 0) return pa.compareTo(pb);
        if (pa >= 0) return -1;
        if (pb >= 0) return 1;
        return a.compareTo(b);
      });
    return _tagGroup(
      SidebarItem.noteTags,
      [for (final t in names) (t, counts[t]!)],
      'ntag:',
      sel,
      _noteTag,
      (t, _) => unawaited(_manageTag(t, note: true)),
    );
  }

  /// 最下面：我的形象（头像、昵称），点开"我的"
  Widget _me(bool open, bool selected) {
    final pal = context.palette;
    final me = ref.watch(myProfileProvider);
    void go() => sidebarGo(_router, AppRoutes.me);
    if (!open) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Semantics(
            button: true,
            selected: selected,
            label: S.tabMe,
            child: InkResponse(
              onTap: go,
              radius: 24,
              child: const ProfileAvatar(size: 34),
            ),
          ),
        ),
      );
    }
    return InkWell(
      onTap: go,
      child: Container(
        color: selected ? pal.accentWash : null,
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          12,
          10 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Row(
          children: [
            const ProfileAvatar(size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                me.nickname.isEmpty ? S.tabMe : me.nickname,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14.5, color: pal.ink),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: pal.inkFaint),
          ],
        ),
      ),
    );
  }
}

class _GroupHead extends StatelessWidget {
  const _GroupHead(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 18, 8, 6),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: AppWeights.semibold,
        letterSpacing: 0.5,
        color: context.palette.inkFaint,
      ),
    ),
  );
}

/// 侧栏里的一行：图标、名字、右边的数量；选中时淡底、强调色字
class _SideTile extends StatelessWidget {
  const _SideTile({
    this.icon,
    required this.label,
    this.count,
    this.trailing,
    this.selected = false,
    this.indent = false,
    required this.onTap,
    this.onLongPress,
  });

  final IconData? icon;
  final String label;
  final int? count;
  final Widget? trailing;
  final bool selected;

  /// 标签：比组名缩进一格，前面画一个 #
  final bool indent;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final color = selected ? pal.accent : pal.ink;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? pal.accentWash : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Semantics(
            selected: selected,
            child: SizedBox(
              height: 42,
              child: Row(
                children: [
                  SizedBox(width: indent ? 40 : 10),
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 20,
                      color: selected ? pal.accent : pal.inkSoft,
                    ),
                    const SizedBox(width: 12),
                  ] else if (indent) ...[
                    Text(
                      '#',
                      style: TextStyle(fontSize: 13, color: pal.inkFaint),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        color: color,
                        fontWeight: selected
                            ? AppWeights.semibold
                            : AppWeights.regular,
                      ),
                    ),
                  ),
                  if (count != null)
                    Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 12,
                        color: selected ? pal.accent : pal.inkFaint,
                      ),
                    ),
                  ?trailing,
                  const SizedBox(width: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 收起时的一个图标（名字放进读屏的标签里）
class _RailTile extends StatelessWidget {
  const _RailTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: selected ? pal.accentWash : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 44,
              child: Icon(icon, color: selected ? pal.accent : pal.inkSoft),
            ),
          ),
        ),
      ),
    );
  }
}

/// 给标签起新名字（输入框跟着对话框一起释放：对话框关掉的动画里还要用它）
class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.tag);

  final String tag;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _ctl = TextEditingController(text: widget.tag);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _ctl.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(S.tagRenameTitle),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _ctl,
          autofocus: true,
          maxLength: 20,
          onSubmitted: (_) => _done(),
        ),
        Text(
          S.tagRenameHint,
          style: TextStyle(fontSize: 12, color: context.palette.inkFaint),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(S.cancel),
      ),
      FilledButton(
        onPressed: _done,
        child: Text(MaterialLocalizations.of(context).okButtonLabel),
      ),
    ],
  );
}
