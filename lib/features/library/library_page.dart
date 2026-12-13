import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/format.dart';
import '../../app/pills.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/providers.dart';
import 'library_catalog.dart';
import 'library_remote.dart';
import 'library_view.dart';

/// 书库：大备读书精排的公版书。最上面是推荐（大卡片，每次打开随机一本，不和上次一样），下面是全部书目（封面网格或列表）；
/// 点开看简介，"加入书架"后直接打开。还没上架的书显示"即将上架"。
/// 除了安装包自带的书，还有官网上的在线书库（library_remote.dart）：打开这一页时到时间了才刷新书目，
/// 下拉可以马上刷新；在线的书点"下载"才下。
/// 右上角和笔记页一样：搜索、筛选（语言、上架状态、分类）、切换视图；搜索或筛选时只列结果。
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  var _searching = false;
  var _query = '';

  /// 上次推荐的那本（存在本机设置里，不同步）；读出来之前先不排推荐，免得刚显示就换一本
  String? _lastFeatured;
  var _lastLoaded = false;

  /// 这次打开书库的推荐顺序（第一本是手机上的大卡片；平板上一排都按这个顺序）
  List<String>? _featuredOrder;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(remoteLibraryProvider.notifier).refreshIfStale());
    unawaited(_loadLast());
  }

  Future<void> _loadLast() async {
    final last = await ref
        .read(bookRepositoryProvider)
        .getSetting(featuredSettingKey);
    if (!mounted) return;
    setState(() {
      _lastFeatured = last;
      _lastLoaded = true;
    });
  }

  /// 推荐的几本：第一次（或可推荐的书变了）随机排一次，第一本避开上次推荐的；这次打开期间不再变
  List<LibraryBook> _featured(List<LibraryBook> all) {
    if (!_lastLoaded || all.isEmpty) return const [];
    final ids = {for (final b in all) b.id};
    var order = _featuredOrder;
    if (order == null ||
        order.length != ids.length ||
        !order.every(ids.contains)) {
      final before = order?.firstOrNull;
      order = featuredOrder(
        [for (final b in all) b.id],
        // 在线书目刷新后多了书：大卡片还是原来那本，不跳
        first: before != null && ids.contains(before) ? before : null,
        avoid: _lastFeatured,
      );
      _featuredOrder = order;
      if (order.first != _lastFeatured) {
        unawaited(
          ref
              .read(bookRepositoryProvider)
              .setSetting(featuredSettingKey, order.first),
        );
      }
    }
    final byId = {for (final b in all) b.id: b};
    return [for (final id in order) byId[id]!];
  }

  Future<void> _refresh() async {
    final ok = await ref.read(remoteLibraryProvider.notifier).refresh();
    if (!ok && mounted) unawaited(showToast(context, S.libraryRefreshFailed));
  }

  void _stopSearch() => setState(() {
    _searching = false;
    _query = '';
  });

  @override
  Widget build(BuildContext context) {
    final books = ref.watch(libraryCatalogProvider).value ?? const [];
    final state = ref.watch(libraryViewProvider);
    final narrowed = _query.trim().isNotEmpty || !state.filter.isNone;
    final shown = [
      for (final b in books)
        if (state.filter.matches(b) && librarySearchMatches(b, _query)) b,
    ];
    final tablet = isTabletLayout(context);
    // 精排推荐：手机上一本大卡片；平板上一排几张卡片，多了左右滑
    final featuredAll = narrowed
        ? const <LibraryBook>[]
        : _featured(books.where((b) => b.available).toList());
    final featured = featuredAll.firstOrNull;
    final pal = context.palette;
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stopSearch();
      },
      child: Scaffold(
        appBar: _searching ? _searchBar() : _normalBar(state, books),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 88),
            children: [
              if (featured != null) ...[
                _SectionLabel(S.libraryFeatured, top: 8),
                if (tablet)
                  _FeaturedRow(books: featuredAll)
                else
                  _FeaturedCard(book: featured),
              ],
              if (books.isNotEmpty) ...[
                _SectionLabel(
                  narrowed ? S.libraryResults(shown.length) : S.libraryAll,
                  top: featured == null ? 8 : 26,
                ),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text(
                        S.libraryNoMatch,
                        style: TextStyle(fontSize: 13.5, color: pal.inkSoft),
                      ),
                    ),
                  )
                else if (state.view == LibraryView.list)
                  for (final b in shown) _ListTile(book: b)
                else
                  LayoutBuilder(
                    builder: (context, c) {
                      const gap = 16.0;
                      // 平板上封面比手机上还小一点，一排多放几本（不把封面放大）
                      final cols = tablet
                          ? gridColumns(c.maxWidth, tile: 104, gap: gap)
                          : (c.maxWidth > 560 ? 5 : 3);
                      final w = (c.maxWidth - gap * (cols - 1)) / cols;
                      return Wrap(
                        spacing: gap,
                        runSpacing: 20,
                        children: [
                          for (final b in shown)
                            SizedBox(
                              width: w,
                              child: _CoverTile(book: b),
                            ),
                        ],
                      );
                    },
                  ),
              ],
              if (!narrowed) ...[
                const SizedBox(height: 28),
                Center(
                  child: Text(
                    S.libraryMore,
                    style: TextStyle(fontSize: 12, color: pal.inkFaint),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _normalBar(
    LibraryViewState state,
    List<LibraryBook> books,
  ) {
    final p = context.palette;
    final filtered = !state.filter.isNone;
    final view = state.view;
    return AppBar(
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(S.libraryTitle),
          const SizedBox(width: 8),
          Text(S.librarySubtitle, style: titleCountStyle(context)),
        ],
      ),
      actions: [
        IconButton(
          tooltip: S.librarySearch,
          onPressed: () => setState(() => _searching = true),
          icon: const Icon(Icons.search_rounded),
        ),
        IconButton(
          tooltip: S.shelfFilter,
          isSelected: filtered,
          onPressed: books.isEmpty
              ? null
              : () => unawaited(_pickFilter(books, state.filter)),
          icon: Icon(
            Icons.filter_list_rounded,
            color: filtered ? p.accent : null,
          ),
        ),
        IconButton(
          tooltip: S.notesSwitchView(
            view == LibraryView.grid ? S.notesViewGrid : S.notesViewList,
          ),
          onPressed: () =>
              unawaited(ref.read(libraryViewProvider.notifier).toggleView()),
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(
              view == LibraryView.grid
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
    leading: BackButton(onPressed: _stopSearch),
    titleSpacing: 0,
    title: TextField(
      autofocus: true,
      decoration: InputDecoration(
        hintText: S.librarySearch,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
      ),
      onChanged: (q) => setState(() => _query = q),
    ),
  );

  Future<void> _pickFilter(
    List<LibraryBook> books,
    LibraryFilter current,
  ) async {
    final f = await showSheet<LibraryFilter>(
      context,
      builder: (_) => _FilterSheet(current: current, books: books),
    );
    if (f == null) return;
    await ref.read(libraryViewProvider.notifier).setFilter(f);
  }
}

/// 筛选：语言、上架状态、分类（书目里出现过的标签）
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.current, required this.books});

  final LibraryFilter current;
  final List<LibraryBook> books;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String? _lang = widget.current.lang;
  late LibraryStatus _status = widget.current.status;
  late String? _tag = widget.current.tag;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tags = {for (final b in widget.books) ...b.tags}.toList();
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Text(
        t,
        style: TextStyle(fontSize: 12, letterSpacing: 0.3, color: p.inkFaint),
      ),
    );
    Widget pills<T>(List<(T, String)> options, T value, ValueChanged<T> on) =>
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (v, name) in options)
              SelectPill(
                label: name,
                selected: v == value,
                dense: true,
                onTap: () => setState(() => on(v)),
              ),
          ],
        );
    return SheetFrame(
      title: S.shelfFilter,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, LibraryFilter.none),
          child: Text(S.libraryFilterReset),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            LibraryFilter(lang: _lang, status: _status, tag: _tag),
          ),
          child: Text(S.confirm),
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            label(S.libraryFilterLang),
            pills<String?>(
              [
                (null, S.filterAll),
                ('zh', S.libraryLangNames[0]),
                ('en', S.libraryLangNames[1]),
              ],
              _lang,
              (v) => _lang = v,
            ),
            const SizedBox(height: 18),
            label(S.libraryFilterStatus),
            pills<LibraryStatus>(
              [
                (LibraryStatus.all, S.filterAll),
                (LibraryStatus.available, S.libraryStatusAvailable),
                (LibraryStatus.soon, S.librarySoon),
              ],
              _status,
              (v) => _status = v,
            ),
            if (tags.isNotEmpty) ...[
              const SizedBox(height: 18),
              label(S.libraryFilterTag),
              pills<String?>(
                [(null, S.filterAll), for (final t in tags) (t, t)],
                _tag,
                (v) => _tag = v,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 列表视图的一行：小封面、书名、作者 · 年代、篇幅、两行简介
class _ListTile extends ConsumerWidget {
  const _ListTile({required this.book});

  final LibraryBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.palette;
    final onShelf = ref.watch(libraryShelfIdProvider(book)) != null;
    final badge = !book.available
        ? S.librarySoon
        : onShelf
        ? S.libraryOnShelf
        : null;
    return InkWell(
      onTap: () => showLibraryBook(context, book),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Opacity(
              opacity: book.available ? 1 : 0.8,
              child: LibraryCover(book: book, width: 58),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: AppWeights.semibold,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          badge,
                          style: TextStyle(fontSize: 11, color: pal.accent),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [book.author, ?book.era, ?book.extent].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: pal.inkFaint),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    book.intro,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: pal.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {this.top = 26});

  final String text;

  /// 和上面一块的间距（页面最上面的一个小一些）
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: top, bottom: 12),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        letterSpacing: 1,
        fontWeight: AppWeights.semibold,
        color: context.palette.inkSoft,
      ),
    ),
  );
}

/// 书的封面：圆一点的角、淡淡的投影。图片封面原样显示；还没有封面、印上书名的那种左边画出书脊（暗边、高光、折痕）
class LibraryCover extends StatelessWidget {
  const LibraryCover({super.key, required this.book, this.width});

  final LibraryBook book;
  final double? width;

  /// 自带的书用安装包里的封面，在线的书用存在手机上的封面；还没有封面时印上书名
  Widget _coverImage(BuildContext context) {
    final asset = book.coverAsset;
    if (asset != null) return Image.asset(asset, fit: BoxFit.cover);
    final local = book.localCover;
    if (local != null) {
      return Image.file(
        File(local),
        fit: BoxFit.cover,
        errorBuilder: (context, _, _) => _plainCover(context),
      );
    }
    return _plainCover(context);
  }

  Widget _plainCover(BuildContext context) {
    final pal = context.palette;
    return ColoredBox(
      color: pal.accentWash,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Center(
          child: Text(
            book.title,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: pal.accent,
              fontWeight: AppWeights.semibold,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: AspectRatio(
      aspectRatio: 2 / 3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _coverImage(context),
              // 书脊：最左边一道暗边，接着一道亮光，再是压出来的折痕（暗）和折痕旁的反光，
              // 像精装书封面和书脊之间的那道沟。图片封面（扫描、设计好的封面）自己就是完整的，不再压
              if (book.coverAsset == null && book.localCover == null)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0x47000000),
                        Color(0x33FFFFFF),
                        Color(0x0AFFFFFF),
                        Color(0x4D000000),
                        Color(0x00000000),
                        Color(0x1FFFFFFF),
                        Color(0x00FFFFFF),
                      ],
                      stops: [0, 0.018, 0.05, 0.072, 0.088, 0.1, 0.16],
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

/// 平板上的精排推荐：一排放几张卡片（横屏三张、竖屏两张），多了左右滑；不铺满整个宽
class _FeaturedRow extends StatelessWidget {
  const _FeaturedRow({required this.books});

  final List<LibraryBook> books;

  static const gap = 12.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final perView = c.maxWidth >= 720 ? 3 : 2;
      final w = (c.maxWidth - gap * (perView - 1)) / perView;
      return SizedBox(
        height: _FeaturedCard.coverWidthTablet * 3 / 2 + 32,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: books.length,
          separatorBuilder: (_, _) => const SizedBox(width: gap),
          itemBuilder: (context, i) => SizedBox(
            width: w,
            child: _FeaturedCard(
              book: books[i],
              coverWidth: _FeaturedCard.coverWidthTablet,
            ),
          ),
        ),
      );
    },
  );
}

class _FeaturedCard extends ConsumerWidget {
  const _FeaturedCard({
    required this.book,
    this.coverWidth = _FeaturedCard.coverWidthPhone,
  });

  static const coverWidthPhone = 104.0;

  /// 平板上一排几张，卡片窄，封面也小一些
  static const coverWidthTablet = 84.0;

  final LibraryBook book;
  final double coverWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.palette;
    return Material(
      color: pal.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showLibraryBook(context, book),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: pal.hairline, width: hairlineWidth),
          ),
          // 右边的字和封面一样高：简介能放几行按剩下的高度算，不超出封面的下边
          child: SizedBox(
            height: coverWidth * 3 / 2,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LibraryCover(book: book, width: coverWidth),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 按钮在右上角，和书名一行
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                book.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 21,
                                  letterSpacing: 2,
                                  fontWeight: AppWeights.semibold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          LibraryBookButton(book: book, compact: true),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [book.author, ?book.era].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: pal.inkSoft),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, c) {
                            const style = TextStyle(fontSize: 13, height: 1.55);
                            final line =
                                MediaQuery.textScalerOf(context).scale(13) *
                                1.55;
                            final lines = (c.maxHeight / line).floor();
                            if (lines < 1) return const SizedBox.shrink();
                            return Text(
                              book.intro,
                              maxLines: lines,
                              overflow: TextOverflow.ellipsis,
                              style: style.copyWith(color: pal.inkSoft),
                            );
                          },
                        ),
                      ),
                    ],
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

class _CoverTile extends ConsumerWidget {
  const _CoverTile({required this.book});

  final LibraryBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.palette;
    final onShelf = ref.watch(libraryShelfIdProvider(book)) != null;
    final badge = !book.available
        ? S.librarySoon
        : onShelf
        ? S.libraryOnShelf
        : null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showLibraryBook(context, book),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Opacity(
                opacity: book.available ? 1 : 0.8,
                child: LibraryCover(book: book),
              ),
              if (badge != null)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xCC000000),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            book.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14),
          ),
          Text(
            book.author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: pal.inkFaint),
          ),
        ],
      ),
    );
  }
}

/// 书的详情：封面、简介、这一版的特点、加入书架
Future<void> showLibraryBook(BuildContext context, LibraryBook book) =>
    showSheet<void>(
      context,
      useSafeArea: true,
      builder: (_) => _BookSheet(book: book),
    );

class _BookSheet extends StatelessWidget {
  const _BookSheet({required this.book});

  final LibraryBook book;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                LibraryCover(book: book, width: 96),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        book.title,
                        style: TextStyle(
                          fontSize: 22,
                          letterSpacing: 2,
                          fontWeight: AppWeights.semibold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [book.author, ?book.era].join(' · '),
                        style: TextStyle(fontSize: 13.5, color: pal.inkSoft),
                      ),
                      if (book.extent != null)
                        Text(
                          book.extent!,
                          style: TextStyle(fontSize: 12.5, color: pal.inkFaint),
                        ),
                      if (book.tags.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final t in book.tags)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: pal.accentWash,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  t,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: pal.accent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              book.intro,
              style: const TextStyle(fontSize: 14.5, height: 1.75),
            ),
            if (book.highlights.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                S.libraryEdition,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: AppWeights.semibold,
                  color: pal.inkSoft,
                ),
              ),
              const SizedBox(height: 6),
              for (final h in book.highlights)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '· $h',
                    style: TextStyle(fontSize: 13, color: pal.inkSoft),
                  ),
                ),
            ],
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: LibraryBookButton(book: book, closeSheet: true),
            ),
          ],
        ),
      ),
    );
  }
}

/// 加入书架 / 继续阅读 / 即将上架
class LibraryBookButton extends ConsumerStatefulWidget {
  const LibraryBookButton({
    super.key,
    required this.book,
    this.compact = false,
    this.closeSheet = false,
  });

  final LibraryBook book;
  final bool compact;

  /// 在详情面板里：打开书之前先收起面板
  final bool closeSheet;

  @override
  ConsumerState<LibraryBookButton> createState() => _LibraryBookButtonState();
}

class _LibraryBookButtonState extends ConsumerState<LibraryBookButton> {
  bool _adding = false;

  /// 在线的书：下载、核对、放进书架；详情面板还开着就直接打开
  Future<void> _download() async {
    final book = widget.book;
    try {
      final id = await ref.read(libraryDownloadsProvider.notifier).start(book);
      if (id == null || !mounted) return;
      unawaited(showToast(context, S.libraryAdded(book.title)));
      await _open(id);
    } on LibraryChecksumError {
      if (mounted) unawaited(showToast(context, S.libraryChecksumFailed));
    } catch (e) {
      if (mounted) unawaited(showToast(context, S.libraryDownloadFailed));
    }
  }

  Future<void> _open(String id) async {
    final router = GoRouter.of(context);
    if (widget.closeSheet) Navigator.of(context).pop();
    await router.push(AppRoutes.reader(id));
  }

  Future<void> _add() async {
    setState(() => _adding = true);
    try {
      final id = await ref.read(libraryAdderProvider)(widget.book);
      if (!mounted) return;
      unawaited(showToast(context, S.libraryAdded(widget.book.title)));
      await _open(id);
    } catch (e) {
      if (mounted) unawaited(showToast(context, S.libraryAddFailed));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final id = ref.watch(libraryShelfIdProvider(book));
    final style = widget.compact
        ? FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 16),
          )
        : null;
    if (!book.available) {
      return FilledButton(
        style: style,
        onPressed: null,
        child: Text(S.librarySoon),
      );
    }
    if (id != null) {
      return FilledButton.tonal(
        style: style,
        onPressed: () => unawaited(_open(id)),
        child: Text(S.libraryRead),
      );
    }
    if (book.remote) {
      final progress = ref.watch(libraryDownloadsProvider)[book.id];
      if (progress != null) {
        return FilledButton(
          style: style,
          onPressed: null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  value: progress > 0 ? progress.clamp(0, 1) : null,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                S.libraryDownloading((progress * 100).floor().clamp(0, 100)),
              ),
            ],
          ),
        );
      }
      return FilledButton(
        style: style,
        onPressed: () => unawaited(_download()),
        child: Text(
          widget.compact
              ? S.libraryDownload
              : S.libraryDownloadSize(formatBytes(book.size ?? 0)),
        ),
      );
    }
    return FilledButton(
      style: style,
      onPressed: _adding ? null : () => unawaited(_add()),
      child: _adding
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(S.libraryAdd),
    );
  }
}

/// 本机设置里记着上次推荐的书
const featuredSettingKey = 'library.featured.last';

/// 推荐的顺序：随机打乱；[first] 不为空时排第一，否则第一本避开 [avoid]（只有一本时没得避）
List<String> featuredOrder(
  List<String> ids, {
  String? first,
  String? avoid,
  Random? random,
}) {
  final rnd = random ?? Random();
  final order = [...ids]..shuffle(rnd);
  final lead =
      first ?? (order.length > 1 && order.first == avoid ? order[1] : null);
  if (lead != null && order.remove(lead)) order.insert(0, lead);
  return order;
}
