import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/category_card.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../ai/ai_entries.dart' show TabletAiFab;
import '../bookshelf/book_covers.dart';
import '../bookshelf/shelf_grouping.dart';
import '../bookshelf/shelf_views.dart' show spineOf;
import '../bookshelf/widgets/book_cover.dart';
import '../bookshelf/widgets/cover_designs.dart';
import 'finished_views.dart';
import 'paper_books.dart';
import 'reading_habits.dart';
import 'reading_stats.dart';
import 'year_report_page.dart';

/// 进度条的颜色：比界面的鼠尾草绿稍微饱和一点，免得看着发灰
Color _barColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF5E9A5A)
    : const Color(0xFF4A8048);

/// 阅读统计：和设置页一样，一类一张可以折叠的卡片——
/// 读完的书（书脊立在书架上）、总览（时长、字数、本数、天数，一行四格）、节奏（每周 / 每月读完几本、阅读速度、今天和近 7 天）、
/// 活动（一年里每天读了多久，像日历一样一格一天）、每本书（默认折叠）。只统计这台手机上的记录。
class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  /// 折叠起来的类（按图标记，换界面语言不受影响；每本书默认折叠，其他默认展开）
  final _closed = <IconData>{Icons.menu_book_outlined};

  @override
  Widget build(BuildContext context) => TabletAiFab(child: _page(context));

  Widget _page(BuildContext context) {
    final sum = ref.watch(readingSummaryProvider).value;
    final shelf = ref.watch(shelfProvider).value;
    final books = ref.watch(_allBooksProvider).value ?? const <String, Book>{};
    if (sum == null || shelf == null) {
      return Scaffold(appBar: AppBar(title: Text(S.meStats)));
    }
    final finished = finishedBooks(shelf);
    // 读完的纸质书：算在"读完的书"和总览的"读过"里
    final paper = ref.watch(paperBooksProvider).value ?? const <PaperBook>[];
    final rate = finishRate(finished, sum.firstDay, DateTime.now());
    final byId = {for (final i in shelf) i.book.id: i};
    // 标题下面不写说明
    Widget card(String title, IconData icon, List<Widget> children) =>
        CategoryCard(
          title: title,
          icon: icon,
          open: !_closed.contains(icon),
          onToggle: () => setState(() {
            if (!_closed.remove(icon)) _closed.add(icon);
          }),
          children: children,
        );
    final finishedCard = card(
      S.statsFinishedTitle,
      Icons.auto_stories_outlined,
      [_FinishedShelf(all: shelf, items: finished, paper: paper)],
    );
    final overviewCard = card(S.statsOverview, Icons.insights_rounded, [
      _Tiles(
        cells: [
          (
            S.statsTime,
            formatReadingTimeShort(sum.totalMs),
            sum.listenMs > 0
                ? S.statsListenShort(formatReadingTimeShort(sum.listenMs))
                : null,
          ),
          (
            S.statsChars,
            sum.chars == 0 ? '—' : formatWan(sum.chars),
            sum.chars == 0 ? null : S.statsCharsEstimated,
          ),
          (
            S.statsBooks,
            // 只算在大备里读的（纸质书只在"读完的书"下面那一排）
            S.statsBookCount(sum.books),
            S.statsFinishedCount(finished.length),
          ),
          (
            S.statsDays,
            S.statsDayCount(sum.days),
            sum.firstDay == null
                ? null
                : S.statsSince(_shortDate(sum.firstDay!)),
          ),
        ],
      ),
    ]);
    // 阅读习惯：一天里四个时段各读了多久
    final sessions = ref.watch(readingSessionsProvider).value ?? const [];
    final habitCard = card(S.statsHabits, Icons.schedule_rounded, [
      ReadingHabits(totals: periodTotals(sessions)),
    ]);
    final paceCard = card(S.statsPace, Icons.speed_rounded, [
      _Rows(
        rows: [
          (S.statsPerWeek, S.statsBooksRate(rate.perWeek)),
          (S.statsPerMonth, S.statsBooksRate(rate.perMonth)),
          (
            S.statsSpeed,
            sum.charsPerHour == null
                ? S.statsSpeedUnknown
                : S.statsSpeedValue(formatWan(sum.charsPerHour!)),
          ),
          (S.statsTodayLabel, formatReadingTime(sum.todayMs)),
          (S.statsWeek, formatReadingTime(sum.weekMs)),
        ],
      ),
    ]);
    final activityCard = card(S.statsActivity, Icons.calendar_month_outlined, [
      _Activity(daily: sum.daily, first: sum.firstDay),
    ]);
    final perBookCard = sum.perBook.isEmpty
        ? null
        : card(S.statsEachBook, Icons.menu_book_outlined, [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                children: [
                  for (final r in sum.perBook.take(30))
                    _BookRow(
                      reading: r,
                      book: books[r.bookId],
                      item: byId[r.bookId],
                    ),
                ],
              ),
            ),
          ]);
    return Scaffold(
      appBar: AppBar(
        title: Text(S.meStats),
        actions: [
          IconButton(
            tooltip: S.reportTitle,
            icon: const Icon(Icons.auto_awesome_outlined),
            onPressed: () => unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const YearReportPage()),
              ),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          // 平板横屏：分成左右两列，高的（读完的书、活动）放左边，矮的（总览、节奏、每本书）放右边，
          // 不用从上到下一张张往下翻
          if (isTabletLayout(context) && c.maxWidth >= _twoColumnWidth) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 32),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(children: [finishedCard, activityCard]),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        overviewCard,
                        habitCard,
                        paceCard,
                        ?perBookCard,
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          return ListView(
            padding: tabletListPadding(
              context,
              const EdgeInsets.fromLTRB(0, 4, 0, 32),
            ),
            children: [
              finishedCard,
              overviewCard,
              habitCard,
              paceCard,
              activityCard,
              ?perBookCard,
            ],
          );
        },
      ),
    );
  }
}

/// 页面这一栏至少这么宽才分成两列（平板横屏）
const _twoColumnWidth = 900.0;

String _shortDate(DateTime d) =>
    '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 所有书（包括删掉的，每本书的统计里要显示书名）
final _allBooksProvider = StreamProvider.autoDispose<Map<String, Book>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db
      .select(db.books)
      .watch()
      .map((list) => {for (final b in list) b.id: b});
});

/// 读完的书：最上面一行写着在大备读完了几本（只算 App 里读完的），右边切换三种看法（[FinishedView]）：
/// 书脊立在一层书架上（书多了左右滑）、横着叠成一摞、按月份排的封面墙。
/// 下面是读完的纸质书（自己录入的）：默认折叠，点"纸质书 N 本"展开，和上面用同一种看法；
/// 点一本可以改、删，"录入纸质书"加一本。
class _FinishedShelf extends ConsumerStatefulWidget {
  const _FinishedShelf({
    required this.all,
    required this.items,
    required this.paper,
  });

  /// 书架上所有的书（我的藏书）
  final List<ShelfItem> all;
  final List<ShelfItem> items;
  final List<PaperBook> paper;

  static const scale = 0.78;

  /// 书脊之间只留一道细缝，像真书架上挨着放
  static const gap = 1.0;

  /// 纸质书的书脊宽度（没有文件大小，按一本普通厚度的书）
  static const paperBytes = 1 << 20;

  @override
  ConsumerState<_FinishedShelf> createState() => _FinishedShelfState();
}

class _FinishedShelfState extends ConsumerState<_FinishedShelf> {
  /// 纸质书展开了没有（默认折叠，像笔记的分组）
  var _paperOpen = false;
  final _scroll = ScrollController();
  final _paperScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _toEnd(_scroll);
  }

  @override
  void didUpdateWidget(_FinishedShelf old) {
    super.didUpdateWidget(old);
    if (old.items.length != widget.items.length) _toEnd(_scroll);
    if (old.paper.length != widget.paper.length) _toEnd(_paperScroll);
  }

  /// 最近读完的在最右边：一打开就滑到最右
  void _toEnd(ScrollController c) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && c.hasClients) c.jumpTo(c.position.maxScrollExtent);
      });

  @override
  void dispose() {
    _scroll.dispose();
    _paperScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = widget.items;
    final paper = widget.paper;
    final view = ref.watch(finishedViewProvider);
    // 换回书脊看法时，书架滑到最右（最近读完的）
    ref.listen(finishedViewProvider, (_, v) {
      if (v == FinishedView.spines) {
        _toEnd(_scroll);
        _toEnd(_paperScroll);
      }
    });
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _collection(context, widget.all),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: hairlineWidth, color: p.hairline),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: _lead(context, items.length)),
              const FinishedViewSwitch(),
            ],
          ),
          const SizedBox(height: 8),
          _books(context, view, _scroll, [
            for (final i in items) _appBook(i),
          ], empty: S.statsFinishedEmpty),
          // 纸质书：一排，默认折叠
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() {
                    _paperOpen = !_paperOpen;
                    if (_paperOpen) _toEnd(_paperScroll);
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        AnimatedRotation(
                          turns: _paperOpen ? 0 : -0.25,
                          duration: const Duration(milliseconds: 180),
                          child: Icon(
                            Icons.expand_more_rounded,
                            size: 20,
                            color: p.inkFaint,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          S.paperRow(paper.length),
                          style: TextStyle(fontSize: 13, color: p.inkSoft),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => unawaited(editPaperBook(context, ref)),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(S.paperAdd),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          if (_paperOpen)
            _books(context, view, _paperScroll, [
              for (final b in paper) _paperBook(b),
            ], empty: S.paperEmpty),
        ],
      ),
    );
  }

  /// 我的藏书：书架上一共几本、大约多少字（纸质书不算，它们在下面单独一排）
  Widget _collection(BuildContext context, List<ShelfItem> all) {
    final p = context.palette;
    final chars = all.fold(0, (n, i) => n + estimateChars(i.book));
    final big = TextStyle(
      fontFamily: context.titleFont,
      fontSize: 26,
      fontWeight: AppWeights.semibold,
      color: p.ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final small = TextStyle(fontSize: 13, color: p.inkSoft);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: S.statsShelfLead, style: small),
          TextSpan(text: ' ${all.length} ', style: big),
          TextSpan(text: S.statsShelfUnit, style: small),
          if (chars > 0) ...[
            TextSpan(
              text: '   ·   ',
              style: TextStyle(color: p.inkFaint),
            ),
            TextSpan(text: S.statsShelfCharsLead, style: small),
            TextSpan(text: ' ${formatWan(chars)} ', style: big),
            TextSpan(text: S.statsShelfCharsUnit, style: small),
          ],
        ],
      ),
    );
  }

  /// "在大备读完了 N 本"
  Widget _lead(BuildContext context, int n) {
    final p = context.palette;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: S.statsFinishedLead,
            style: TextStyle(fontSize: 13, color: p.inkSoft),
          ),
          TextSpan(
            text: ' $n ',
            style: TextStyle(
              fontFamily: context.titleFont,
              fontSize: 26,
              fontWeight: AppWeights.semibold,
              color: p.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          TextSpan(
            text: S.statsFinishedUnit,
            style: TextStyle(fontSize: 13, color: p.inkSoft),
          ),
        ],
      ),
    );
  }

  /// 大备里读完的一本：封面、书脊的颜色跟书架上一样
  FinishedBook _appBook(ShelfItem i) {
    final c = watchCover(ref, i);
    return FinishedBook(
      id: i.book.id,
      title: i.book.title,
      author: i.book.author,
      fileSize: i.book.fileSize,
      finishedAt: i.book.lastReadAt ?? i.book.addedAt,
      coverFile: c.file,
      tone: c.file == null
          ? coverSpineColor(c.style, i.book.id)
          : BookTones.of(i.book.title),
      cover: ShelfCover(item: i, shadow: false),
      spine: spineOf(i, scale: _FinishedShelf.scale),
      onTap: i.missingFile
          ? null
          : () => unawaited(context.push(AppRoutes.reader(i.book.id))),
    );
  }

  /// 纸质书：用内置封面（按书固定一种），点一下改、删
  FinishedBook _paperBook(PaperBook b) => FinishedBook(
    id: b.id,
    title: b.title,
    author: b.author,
    fileSize: _FinishedShelf.paperBytes,
    finishedAt: b.finishedAt,
    tone: coverSpineColor(randomCoverStyle(b.id), b.id),
    cover: BookCover(
      title: b.title,
      author: b.author,
      seed: b.id,
      style: randomCoverStyle(b.id),
      shadow: false,
    ),
    spine: BookSpine(
      title: b.title,
      author: b.author,
      fileSize: _FinishedShelf.paperBytes,
      scale: _FinishedShelf.scale,
      tone: coverSpineColor(randomCoverStyle(b.id), b.id),
    ),
    onTap: () => unawaited(editPaperBook(context, ref, book: b)),
  );

  /// 按选的看法摆出来
  Widget _books(
    BuildContext context,
    FinishedView view,
    ScrollController scroll,
    List<FinishedBook> books, {
    required String empty,
  }) => switch (view) {
    FinishedView.spines => _plank(
      context,
      scroll,
      books.isEmpty
          ? null
          : [
              for (final b in books)
                Semantics(
                  button: b.onTap != null,
                  label: b.title,
                  child: GestureDetector(onTap: b.onTap, child: b.spine),
                ),
            ],
      empty: empty,
    ),
    FinishedView.stack => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FinishedStack(books: books, empty: empty),
    ),
    FinishedView.wall => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: FinishedWall(books: books, empty: empty),
    ),
    FinishedView.cards => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: FinishedCards(books: books, empty: empty),
    ),
  };

  /// 一层书架：书多了左右滑；没有书时一句说明
  Widget _plank(
    BuildContext context,
    ScrollController scroll,
    List<Widget>? row, {
    required String empty,
  }) {
    final p = context.palette;
    const height = 180 * _FinishedShelf.scale + 8;
    return Container(
      height: height + 12,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.hairline, width: 2)),
      ),
      alignment: Alignment.bottomLeft,
      child: row == null
          ? Center(
              child: Text(
                empty,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.7,
                  color: p.inkFaint,
                ),
              ),
            )
          : SingleChildScrollView(
              controller: scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(left: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final w in row)
                    Padding(
                      padding: const EdgeInsets.only(right: _FinishedShelf.gap),
                      child: w,
                    ),
                ],
              ),
            ),
    );
  }
}

/// 总览：一行四个小格（名字、数字、一行小字）
class _Tiles extends StatelessWidget {
  const _Tiles({required this.cells});

  final List<(String, String, String?)> cells;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget tile((String, String, String?) c) => Container(
      padding: const EdgeInsets.fromLTRB(9, 9, 6, 9),
      decoration: BoxDecoration(
        color: p.paper,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.hairline, width: hairlineWidth * 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            c.$1,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: p.inkFaint),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              c.$2,
              maxLines: 1,
              style: TextStyle(
                fontSize: 14,
                fontWeight: AppWeights.semibold,
                color: p.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            c.$3 ?? ' ',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9.5, color: p.inkSoft),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, c) in cells.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: tile(c)),
            ],
          ],
        ),
      ),
    );
  }
}

/// 节奏：一行一项（左边名字，右边数字），和设置页展开后的一行一样
class _Rows extends StatelessWidget {
  const _Rows({required this.rows});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        for (final (i, (k, v)) in rows.indexed) ...[
          if (i > 0)
            Divider(
              height: hairlineWidth,
              indent: 20,
              endIndent: 20,
              color: p.hairline,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 11, 20, 11),
            child: Row(
              children: [
                Expanded(
                  child: Text(k, style: Theme.of(context).textTheme.bodyLarge),
                ),
                Text(
                  v,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: AppWeights.semibold,
                    color: p.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// 活动：一年一张，上半年、下半年各一块；一列是一周（周一在上），一格是一天，
/// 读得越久颜色越深。左右箭头换年份，点一格看那天读了多久。
class _Activity extends StatefulWidget {
  const _Activity({required this.daily, required this.first});

  final Map<DateTime, int> daily;
  final DateTime? first;

  @override
  State<_Activity> createState() => _ActivityState();
}

class _ActivityState extends State<_Activity> {
  late int _year = DateTime.now().year;
  DateTime? _picked;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final now = DateTime.now();
    final firstYear = min(widget.first?.year ?? now.year, now.year);
    final total = widget.daily.entries
        .where((e) => e.key.year == _year)
        .fold(0, (a, e) => a + e.value);
    Widget arrow(IconData icon, bool enabled, int delta, String tip) =>
        IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: enabled
              ? () => setState(() {
                  _year += delta;
                  _picked = null;
                })
              : null,
          icon: Icon(icon, size: 20),
        );
    final picked = _picked;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$_year',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: AppWeights.semibold,
                    color: p.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              arrow(
                Icons.chevron_left_rounded,
                _year > firstYear,
                -1,
                S.statsPrevYear,
              ),
              arrow(
                Icons.chevron_right_rounded,
                _year < now.year,
                1,
                S.statsNextYear,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: LayoutBuilder(
              builder: (context, c) => Column(
                children: [
                  _HalfYear(
                    year: _year,
                    firstHalf: true,
                    width: c.maxWidth,
                    daily: widget.daily,
                    today: DateTime(now.year, now.month, now.day),
                    picked: picked,
                    onPick: (d) => setState(() => _picked = d),
                  ),
                  const SizedBox(height: 12),
                  _HalfYear(
                    year: _year,
                    firstHalf: false,
                    width: c.maxWidth,
                    daily: widget.daily,
                    today: DateTime(now.year, now.month, now.day),
                    picked: picked,
                    onPick: (d) => setState(() => _picked = d),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    picked == null
                        ? S.statsYearTotal(_year, formatReadingTime(total))
                        : S.statsDayTotal(
                            picked.month,
                            picked.day,
                            formatReadingTime(widget.daily[picked] ?? 0),
                          ),
                    style: TextStyle(fontSize: 12.5, color: p.inkSoft),
                  ),
                ),
                Text(
                  S.statsLess,
                  style: TextStyle(fontSize: 11, color: p.inkFaint),
                ),
                const SizedBox(width: 4),
                for (var l = 0; l <= 4; l++)
                  Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: _levelColor(context, l),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                const SizedBox(width: 4),
                Text(
                  S.statsMore,
                  style: TextStyle(fontSize: 11, color: p.inkFaint),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一格的颜色：没读是淡淡的格子，读得越久越接近主色
Color _levelColor(BuildContext context, int level) {
  final p = context.palette;
  final empty = Color.alphaBlend(p.ink.withValues(alpha: 0.07), p.surface);
  if (level <= 0) return empty;
  const alphas = [0.0, 0.3, 0.5, 0.72, 1.0];
  return Color.alphaBlend(
    _barColor(context).withValues(alpha: alphas[level]),
    empty,
  );
}

/// 半年：上面一行月份，下面 7 行（周一到周日）× 若干列（周）
class _HalfYear extends StatelessWidget {
  const _HalfYear({
    required this.year,
    required this.firstHalf,
    required this.width,
    required this.daily,
    required this.today,
    required this.picked,
    required this.onPick,
  });

  final int year;
  final bool firstHalf;
  final double width;
  final Map<DateTime, int> daily;
  final DateTime today;
  final DateTime? picked;
  final ValueChanged<DateTime> onPick;

  /// 一年最多 27 列（半年最多跨 27 周），按这个定格子大小，两块对齐
  static const _cols = 27;
  static const _monthRow = 16.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final start = DateTime(year, firstHalf ? 1 : 7, 1);
    final end = DateTime(year, firstHalf ? 7 : 13, 1); // 不含
    final step = width / _cols;
    final cell = step - 2.5;
    // 第一天在第一列的第几行（周一 = 0）
    final lead = start.weekday - 1;
    final days = end.difference(start).inHours ~/ 24 + 1;
    final cols = ((lead + days) / 7).ceil();
    final cells = <Widget>[];
    final months = <Widget>[];
    for (var i = 0; i < days; i++) {
      final d = DateTime(start.year, start.month, start.day + i);
      if (!d.isBefore(end)) break;
      final k = lead + i;
      final col = k ~/ 7, row = k % 7;
      if (d.day == 1) {
        months.add(
          Positioned(
            left: col * step,
            top: 0,
            child: Text(
              S.statsMonth(d.month),
              style: TextStyle(fontSize: 11, color: p.inkSoft),
            ),
          ),
        );
      }
      final future = d.isAfter(today);
      final level = future ? 0 : activityLevel(daily[d] ?? 0);
      final isPicked = picked == d;
      cells.add(
        Positioned(
          left: col * step,
          top: _monthRow + row * step,
          child: GestureDetector(
            onTap: future ? null : () => onPick(d),
            child: Container(
              width: cell,
              height: cell,
              decoration: BoxDecoration(
                color: future
                    ? _levelColor(context, 0).withValues(alpha: 0.45)
                    : _levelColor(context, level),
                borderRadius: BorderRadius.circular(2.5),
                border: isPicked || d == today
                    ? Border.all(color: p.accent, width: 1)
                    : null,
              ),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      width: max(width, cols * step),
      height: _monthRow + 7 * step,
      child: Stack(children: [...months, ...cells]),
    );
  }
}

/// 每本书：书名、读了多久；全书字数、读了多少字、进度（细进度条）
class _BookRow extends StatelessWidget {
  const _BookRow({required this.reading, this.book, this.item});

  final BookReading reading;
  final Book? book;
  final ShelfItem? item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final b = book;
    final gone = b == null || b.deletedAt != null;
    final pct = item?.percent;
    final parts = [
      if (b != null) S.statsBookChars(formatWan(estimateChars(b))),
      if (reading.chars > 0) S.statsReadChars(formatWan(reading.chars)),
      if (pct != null)
        ReadState.of(item!) == ReadState.done
            ? S.bookInfoDone
            : '${(pct * 100).clamp(0, 100).floor()}%',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  gone ? S.statsBookGone : b.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: context.titleFont,
                    fontSize: 14,
                    color: p.ink,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                formatReadingTime(reading.ms),
                style: TextStyle(
                  fontSize: 12.5,
                  color: p.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (parts.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              parts.join(' · '),
              style: TextStyle(fontSize: 11.5, color: p.inkSoft),
            ),
          ],
          if (pct != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: pct.clamp(0, 1),
                minHeight: 3,
                color: _barColor(context),
                backgroundColor: p.hairline,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
