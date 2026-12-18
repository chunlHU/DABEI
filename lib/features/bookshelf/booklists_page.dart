import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/category_card.dart';
import '../../app/pills.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/tags.dart';
import '../ai/ai_entries.dart' show TabletAiFab;
import '../tablet/side_panel.dart';
import 'hidden_booklist_page.dart';
import 'hidden_lock.dart';
import 'library.dart';
import 'shelf_sheets.dart' show askName;
import 'shelf_view.dart';
import 'shelf_views.dart' show coverOf, spineOf;
import 'widgets/book_cover.dart' show BookSpine;

// 书单："我的 → 书单"：新建、改名、删除，看书单里的书，加书、移出。
// 书单里存的是书的指纹（以后同步时各台手机上的同一本书指纹相同）。

/// 书单里在书架上的书（按加进书单的顺序）。书架上已经删掉的书不显示：单机版里，
/// 书单里有、书架上没有的书只可能是在这台手机上删掉了，不能当成"在别的手机上"。
List<ShelfItem> booklistItems(Booklist l, List<ShelfItem> shelf) {
  final byFp = {for (final i in shelf) i.book.fingerprint: i};
  return [for (final fp in decodeTags(l.books)) ?byFp[fp]];
}

/// 书单页的两种看法：书脊（立在书架上）、封面
enum BooklistView { cover, spine }

/// 书单页用哪种看法（存在本机）
class BooklistViewController extends Notifier<BooklistView> {
  static const key = 'booklists.view';

  @override
  BooklistView build() {
    unawaited(_load());
    return BooklistView.cover;
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    final v = BooklistView.values.where((x) => x.name == raw).firstOrNull;
    if (v != null) state = v;
  }

  Future<void> toggle() async {
    state = state == BooklistView.cover
        ? BooklistView.spine
        : BooklistView.cover;
    await ref.read(bookRepositoryProvider).setSetting(key, state.name);
  }
}

final booklistViewProvider =
    NotifierProvider<BooklistViewController, BooklistView>(
      BooklistViewController.new,
    );

/// 我的 → 书单：和设置、阅读统计一样，一个书单一张可以折叠的卡片，
/// 展开后是书单里的书（书脊或封面，右上角切换），点书打开，"管理"进去加书、改名、删除。
class BooklistsPage extends ConsumerStatefulWidget {
  const BooklistsPage({super.key});

  @override
  ConsumerState<BooklistsPage> createState() => _BooklistsPageState();
}

class _BooklistsPageState extends ConsumerState<BooklistsPage> {
  /// 展开的书单（按编号记）；只有一个书单时默认展开
  Set<String>? _open;

  /// 平板横屏分栏时中间一栏选中的书单（null 时是第一个）
  String? _paneId;

  Future<void> _create() async {
    final name = await askName(context, S.booklistNew);
    if (name == null) return;
    await ref.read(libraryRepositoryProvider).createBooklist(name);
  }

  @override
  Widget build(BuildContext context) => TabletAiFab(child: _page(context));

  Widget _page(BuildContext context) {
    final lists = ref.watch(booklistsProvider).value;
    final shelf = ref.watch(shelfProvider).value ?? const <ShelfItem>[];
    final view = ref.watch(booklistViewProvider);
    final p = context.palette;
    if (lists != null) {
      _open ??= {if (lists.length == 1) lists.single.id};
    }
    final open = _open ?? const <String>{};
    return Scaffold(
      appBar: AppBar(
        title: Text(S.meBooklists),
        // 右上角：+ 在左、视图切换在右
        actions: [
          IconButton(
            tooltip: S.booklistNew,
            icon: const Icon(Icons.add_rounded),
            onPressed: () => unawaited(_create()),
          ),
          IconButton(
            tooltip: view == BooklistView.cover
                ? S.booklistViewSpine
                : S.booklistViewCover,
            icon: Icon(
              view == BooklistView.cover
                  ? Icons.view_week_outlined
                  : Icons.grid_view_rounded,
            ),
            onPressed: () =>
                unawaited(ref.read(booklistViewProvider.notifier).toggle()),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: lists == null
          ? const SizedBox.shrink()
          : LayoutBuilder(
              builder: (context, c) {
                // 平板横屏：中间一栏是书单的名字，右边是选中那个书单里的书
                if (lists.isNotEmpty &&
                    isTabletLayout(context) &&
                    c.maxWidth >= splitMinWidth) {
                  return _split(lists, shelf, view);
                }
                return ListView(
                  padding: tabletListPadding(
                    context,
                    const EdgeInsets.fromLTRB(0, 4, 0, 32),
                  ),
                  children: [
                    // 隐藏书单固定在最上面，点进去要密码
                    HiddenBooklistCard(onTap: () => unawaited(_openHidden())),
                    if (lists.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(32, 40, 32, 32),
                        child: Column(
                          children: [
                            Text(
                              S.booklistsEmpty,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.7,
                                color: p.inkSoft,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.tonal(
                              onPressed: () => unawaited(_create()),
                              child: Text(S.booklistNew),
                            ),
                          ],
                        ),
                      ),
                    for (final l in lists)
                      _booklistCard(
                        context,
                        l,
                        booklistItems(l, shelf),
                        view,
                        open,
                      ),
                  ],
                );
              },
            ),
    );
  }

  /// 进隐藏书单：还没设密码时先设（设好就是解开的），设过的到那一页再输
  Future<void> _openHidden() async {
    final lock = await ref.read(hiddenLockProvider.future);
    if (!mounted) return;
    if (lock == null && !await setupHiddenPassword(context, ref)) return;
    if (mounted) unawaited(context.push(AppRoutes.hiddenBooklist));
  }

  void _read(ShelfItem i) {
    if (i.missingFile) return;
    unawaited(context.push(AppRoutes.reader(i.book.id)));
  }

  Widget _split(
    List<Booklist> lists,
    List<ShelfItem> shelf,
    BooklistView view,
  ) {
    final p = context.palette;
    final l = lists.where((x) => x.id == _paneId).firstOrNull ?? lists.first;
    final items = booklistItems(l, shelf);
    return SplitPane(
      list: ListView(
        padding: const EdgeInsets.symmetric(vertical: 6),
        children: [
          SplitListTile(
            key: const ValueKey('pane:hidden'),
            title: S.hiddenList,
            selected: false,
            leading: Icon(
              Icons.lock_outline_rounded,
              size: 20,
              color: p.inkFaint,
            ),
            onTap: () => unawaited(_openHidden()),
          ),
          for (final x in lists)
            SplitListTile(
              key: ValueKey('pane:${x.id}'),
              title: x.name,
              trailing: '${booklistItems(x, shelf).length}',
              selected: x.id == l.id,
              leading: Icon(
                Icons.collections_bookmark_outlined,
                size: 20,
                color: x.id == l.id ? p.accent : p.inkFaint,
              ),
              onTap: () => setState(() => _paneId = x.id),
            ),
        ],
      ),
      content: ListView(
        key: ValueKey('booklist:${l.id}'),
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: l.name,
                        style: TextStyle(
                          fontFamily: context.titleFont,
                          fontSize: 18,
                          color: p.ink,
                        ),
                      ),
                      TextSpan(
                        text: '  ${S.shelfCount(items.length)}',
                        style: TextStyle(fontSize: 12, color: p.inkFaint),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton.icon(
                onPressed: () => context.push(AppRoutes.booklist(l.id)),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: Text(S.booklistManage),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            Text(
              S.booklistEmptyShort,
              style: TextStyle(fontSize: 12.5, color: p.inkFaint),
            )
          else if (view == BooklistView.spine)
            _Spines(items: items, onTap: _read)
          else
            _Covers(items: items, onTap: _read, tile: 96),
        ],
      ),
    );
  }

  Widget _booklistCard(
    BuildContext context,
    Booklist l,
    List<ShelfItem> items,
    BooklistView view,
    Set<String> open,
  ) {
    final p = context.palette;
    return CategoryCard(
      title: l.name,
      icon: Icons.collections_bookmark_outlined,
      summary: S.shelfCount(items.length),
      open: open.contains(l.id),
      onToggle: () => setState(() {
        if (!open.remove(l.id)) open.add(l.id);
      }),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    S.booklistEmptyShort,
                    style: TextStyle(fontSize: 12.5, color: p.inkFaint),
                  ),
                )
              : view == BooklistView.spine
              ? _Spines(items: items, onTap: _read)
              : _Covers(items: items, onTap: _read),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () => context.push(AppRoutes.booklist(l.id)),
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: Text(S.booklistManage),
            ),
          ),
        ),
      ],
    );
  }
}

/// 封面：一排四本，下面一行书名
class _Covers extends StatelessWidget {
  const _Covers({required this.items, required this.onTap, this.tile = 72});

  final List<ShelfItem> items;
  final void Function(ShelfItem) onTap;

  /// 一本大约多宽
  final double tile;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 12.0;
        final cols = max(3, ((c.maxWidth + gap) / (tile + gap)).floor());
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: 12,
          children: [
            for (final i in items)
              GestureDetector(
                onTap: () => onTap(i),
                child: SizedBox(
                  width: w,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: w, height: w / 0.7, child: coverOf(i)),
                      const SizedBox(height: 5),
                      Text(
                        i.book.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: context.titleFont,
                          fontSize: 12,
                          color: p.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 书脊：立在一层层书架上（放不下换一层）
class _Spines extends StatelessWidget {
  const _Spines({required this.items, required this.onTap});

  final List<ShelfItem> items;
  final void Function(ShelfItem) onTap;

  static const _scale = 0.62;
  static const _gap = 3.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(
      builder: (context, c) {
        final rows = <List<ShelfItem>>[];
        var row = <ShelfItem>[];
        var used = 0.0;
        for (final i in items) {
          final w = BookSpine.widthFor(i.book.fileSize) * _scale + _gap;
          if (row.isNotEmpty && used + w > c.maxWidth) {
            rows.add(row);
            row = [];
            used = 0;
          }
          row.add(i);
          used += w;
        }
        if (row.isNotEmpty) rows.add(row);
        return Column(
          children: [
            for (final r in rows)
              Container(
                height: 180 * _scale + 10,
                margin: const EdgeInsets.only(bottom: 8),
                alignment: Alignment.bottomLeft,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: p.hairline, width: 2),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final i in r)
                      Padding(
                        padding: const EdgeInsets.only(right: _gap),
                        child: GestureDetector(
                          onTap: () => onTap(i),
                          child: spineOf(i, scale: _scale),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 一个书单：里面的书（点开阅读，右边移出），加书、改名、删除。
class BooklistPage extends ConsumerWidget {
  const BooklistPage({super.key, required this.id});

  final String id;

  Future<void> _rename(BuildContext context, WidgetRef ref, Booklist l) async {
    final name = await askName(context, S.booklistRename, initial: l.name);
    if (name == null) return;
    await ref.read(libraryRepositoryProvider).renameBooklist(l.id, name);
    await ref.read(shelfFiltersProvider.notifier).booklistRenamed(l.name, name);
    await ref.read(paperFiltersProvider.notifier).booklistRenamed(l.name, name);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Booklist l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.booklistDeleteTitle(l.name)),
        content: Text(S.booklistDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.deleteSelected),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(libraryRepositoryProvider).deleteBooklist(l.id);
    await ref.read(shelfFiltersProvider.notifier).booklistRenamed(l.name, null);
    await ref.read(paperFiltersProvider.notifier).booklistRenamed(l.name, null);
    if (context.mounted) context.pop();
  }

  Future<void> _add(
    BuildContext context,
    WidgetRef ref,
    Booklist l,
    List<ShelfItem> shelf,
  ) async {
    final inList = decodeTags(l.books).toSet();
    final candidates = [
      for (final i in shelf)
        if (!inList.contains(i.book.fingerprint)) i,
    ];
    final picked = await showSheet<Set<String>>(
      context,
      useSafeArea: true,
      builder: (ctx) => PickBooksSheet(items: candidates),
    );
    if (picked == null || picked.isEmpty) return;
    await ref.read(libraryRepositoryProvider).addToBooklist(l.id, [
      for (final i in candidates)
        if (picked.contains(i.book.id)) i.book.fingerprint,
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(booklistsProvider).value;
    final shelf = ref.watch(shelfProvider).value;
    final l = lists?.where((x) => x.id == id).firstOrNull;
    final p = context.palette;
    // 书单、书架都读出来以后再显示（书架还没读出来时不能当成书单是空的）
    if (l == null || shelf == null) return Scaffold(appBar: AppBar());
    final books = booklistItems(l, shelf);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.name),
        actions: [
          IconButton(
            tooltip: S.booklistAddBooks,
            icon: const Icon(Icons.playlist_add_rounded),
            onPressed: () => unawaited(_add(context, ref, l, shelf)),
          ),
          PopupMenuButton<int>(
            onSelected: (v) => unawaited(
              v == 0 ? _rename(context, ref, l) : _delete(context, ref, l),
            ),
            itemBuilder: (_) => [
              PopupMenuItem(value: 0, child: Text(S.booklistRename)),
              PopupMenuItem(value: 1, child: Text(S.booklistDelete)),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: books.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  S.booklistEmpty,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.7,
                    color: p.inkSoft,
                  ),
                ),
              ),
            )
          : ListView(
              padding: tabletListPadding(
                context,
                const EdgeInsets.fromLTRB(0, 4, 0, 32),
              ),
              children: [
                for (final (i, b) in books.indexed) ...[
                  if (i > 0) const Divider(height: hairlineWidth, indent: 82),
                  BooklistBookTile(
                    item: b,
                    removeTooltip: S.booklistRemove,
                    onRemove: () => unawaited(
                      ref.read(libraryRepositoryProvider).removeFromBooklist(
                        l.id,
                        [b.book.fingerprint],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

/// 书单里的一本书：封面、书名、作者和进度，点开阅读，右边移出（隐藏书单也用）
class BooklistBookTile extends StatelessWidget {
  const BooklistBookTile({
    super.key,
    required this.item,
    required this.removeTooltip,
    required this.onRemove,
  });

  final ShelfItem item;
  final String removeTooltip;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final b = item;
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
      leading: SizedBox(
        width: 42,
        height: 60,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: coverOf(b),
        ),
      ),
      title: Text(
        b.book.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: context.titleFont),
      ),
      subtitle: Text(
        [
          if ((b.book.author ?? '').trim().isNotEmpty) b.book.author!.trim(),
          if (b.percent case final pct?) '${(pct * 100).floor()}%',
        ].join(' · '),
      ),
      trailing: IconButton(
        tooltip: removeTooltip,
        icon: Icon(
          Icons.remove_circle_outline_rounded,
          size: 20,
          color: p.inkFaint,
        ),
        onPressed: onRemove,
      ),
      onTap: () {
        if (b.missingFile) {
          unawaited(showToast(context, S.shelfMissingTap));
          return;
        }
        unawaited(context.push(AppRoutes.reader(b.book.id)));
      },
    );
  }
}

/// 选几本书加进书单（隐藏书单也用）
class PickBooksSheet extends StatefulWidget {
  const PickBooksSheet({super.key, required this.items});

  final List<ShelfItem> items;

  @override
  State<PickBooksSheet> createState() => PickBooksSheetState();
}

class PickBooksSheetState extends State<PickBooksSheet> {
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    S.booklistAddBooks,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                FilledButton(
                  onPressed: _picked.isEmpty
                      ? null
                      : () => Navigator.pop(context, _picked),
                  child: Text(
                    _picked.isEmpty
                        ? S.confirm
                        : '${S.confirm}（${_picked.length}）',
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: widget.items.isEmpty
                ? Center(
                    child: Text(
                      S.booklistAllIn,
                      style: TextStyle(fontSize: 13, color: p.inkSoft),
                    ),
                  )
                : ListView.builder(
                    itemCount: widget.items.length,
                    itemBuilder: (context, i) {
                      final b = widget.items[i].book;
                      return CheckboxListTile(
                        value: _picked.contains(b.id),
                        onChanged: (v) => setState(() {
                          if (v ?? false) {
                            _picked.add(b.id);
                          } else {
                            _picked.remove(b.id);
                          }
                        }),
                        title: Text(
                          b.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: (b.author ?? '').trim().isEmpty
                            ? null
                            : Text(b.author!.trim()),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
