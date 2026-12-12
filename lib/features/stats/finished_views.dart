import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/providers.dart';
import '../bookshelf/title_keywords.dart';
import '../bookshelf/widgets/book_cover.dart';

/// 阅读统计里"读完的书"的四种看法：书脊立在书架上、横着叠成一摞、按月份排的封面墙、
/// 封面卡片错开叠成一排（像摊开的一叠卡片）。在大备里读完的和自己录入的纸质书用同一种（一个切换入口）。
enum FinishedView { spines, stack, wall, cards }

/// 选的看法（本地设置，不同步）
class FinishedViewController extends Notifier<FinishedView> {
  static const key = 'stats.finishedView';

  @override
  FinishedView build() {
    unawaited(_load());
    return FinishedView.spines;
  }

  Future<void> _load() async {
    final v = await ref.read(bookRepositoryProvider).getSetting(key);
    for (final x in FinishedView.values) {
      if (v == '"${x.name}"') state = x;
    }
  }

  Future<void> set(FinishedView v) async {
    if (v == state) return;
    state = v;
    await ref.read(bookRepositoryProvider).setSetting(key, '"${v.name}"');
  }
}

final finishedViewProvider =
    NotifierProvider<FinishedViewController, FinishedView>(
      FinishedViewController.new,
    );

/// 一本读完的书（大备里读完的，或者纸质书）：几种看法要的东西
class FinishedBook {
  const FinishedBook({
    required this.id,
    required this.title,
    required this.fileSize,
    required this.finishedAt,
    required this.cover,
    required this.spine,
    required this.tone,
    this.author,
    this.coverFile,
    this.onTap,
  });

  final String id;
  final String title;
  final String? author;

  /// 书的大小（决定书的厚度）；纸质书按一本普通厚度的书
  final int fileSize;

  /// 读完的时间（毫秒）
  final int finishedAt;

  /// 封面（书墙用）、立着的书脊（书脊看法用）
  final Widget cover;
  final Widget spine;

  /// 横放时书脊的颜色；有封面图片时取封面上的一条
  final Color tone;
  final String? coverFile;
  final VoidCallback? onTap;

  DateTime get date => DateTime.fromMillisecondsSinceEpoch(finishedAt);
}

/// 右上角切换看法的三个小图标
class FinishedViewSwitch extends ConsumerWidget {
  const FinishedViewSwitch({super.key});

  static const _icons = [
    Icons.view_week_outlined,
    Icons.layers_outlined,
    Icons.grid_view_rounded,
    Icons.style_outlined,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final now = ref.watch(finishedViewProvider);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.accentWash,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final v in FinishedView.values)
            Semantics(
              button: true,
              selected: v == now,
              label: S.finishedViewNames[v.index],
              child: Tooltip(
                message: S.finishedViewNames[v.index],
                child: GestureDetector(
                  onTap: () =>
                      unawaited(ref.read(finishedViewProvider.notifier).set(v)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 34,
                    height: 28,
                    decoration: BoxDecoration(
                      color: v == now ? p.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      _icons[v.index],
                      size: 17,
                      color: v == now ? p.accent : p.inkSoft,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- 书堆 ----------------

/// 书堆：书横着一本本往上叠，最近读完的在最上面；左边是高度刻度，换年份的地方标出年份。
/// 书的厚薄按书的大小（和书脊视图一样），长短按书名固定，左右随手错开一点，像真的一摞书。
/// 太高时在框里上下滑（一打开看到的是最上面、最近读完的几本）。
class FinishedStack extends StatelessWidget {
  const FinishedStack({super.key, required this.books, required this.empty});

  /// 按读完的先后排（最早的在前）
  final List<FinishedBook> books;
  final String empty;

  /// 框的最大高度
  static const maxHeight = 380.0;

  /// 每厘米多少像素（书的厚度：最薄的书约 2 厘米、最厚的约 3 厘米）
  static const pxPerCm = 7.5;

  /// 书横放时的厚度和长度
  static double thickness(FinishedBook b) =>
      BookSpine.widthFor(b.fileSize) * 0.5;
  static double length(FinishedBook b) => BookSpine.heightFor(b.title) * 0.92;

  /// 叠起来多高（厘米）
  static double heightCm(List<FinishedBook> books) =>
      books.fold(0.0, (h, b) => h + thickness(b)) / pxPerCm;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (books.isEmpty) return _Empty(empty);
    final top = books.reversed.toList();
    final height = top.fold(0.0, (h, b) => h + thickness(b));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          S.finishedStackHeight(_formatHeight(heightCm(books))),
          style: TextStyle(fontSize: 12, color: p.inkFaint),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            child: SizedBox(
              height: height + 8,
              child: Stack(
                children: [
                  // 刻度和年份
                  Positioned(
                    left: 0,
                    top: 8,
                    bottom: 0,
                    width: 52,
                    child: CustomPaint(
                      painter: _RulerPainter(
                        heightPx: height,
                        line: p.hairline,
                        ink: p.inkFaint,
                        style: DefaultTextStyle.of(context).style,
                      ),
                    ),
                  ),
                  ..._years(context, top),
                  // 书：从上往下摆（最上面是最近读完的），整摞落在底线上
                  Positioned(
                    left: 56,
                    right: 0,
                    top: 8,
                    bottom: 0,
                    child: LayoutBuilder(
                      builder: (context, c) => Column(
                        children: [
                          for (final b in top)
                            _LyingBook(
                              book: b,
                              thickness: thickness(b),
                              length: min(length(b), c.maxWidth - 24),
                              room: c.maxWidth,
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
        Container(height: 2, color: p.hairline),
      ],
    );
  }

  /// 每一年最近读完的那本的上沿：一个年份小标签和一道虚线
  List<Widget> _years(BuildContext context, List<FinishedBook> top) {
    final p = context.palette;
    final out = <Widget>[];
    var y = 8.0;
    int? year;
    for (final b in top) {
      if (b.date.year != year) {
        year = b.date.year;
        out.add(
          Positioned(
            left: 0,
            top: y - 1,
            right: 0,
            child: IgnorePointer(
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: p.hairline),
                    ),
                    child: Text(
                      '$year',
                      style: TextStyle(
                        fontSize: 10,
                        color: p.inkSoft,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    child: CustomPaint(
                      size: const Size.fromHeight(1),
                      painter: _DashPainter(p.inkFaint.withValues(alpha: 0.4)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      y += thickness(b);
    }
    return out;
  }
}

String _formatHeight(double cm) => cm >= 100
    ? S.finishedHeightM((cm / 100).toStringAsFixed(2))
    : S.finishedHeightCm(cm.round());

/// 横放的一本书：书脊朝外，书名横着写在左边，作者在右边；上亮下暗看着是立体的
class _LyingBook extends StatelessWidget {
  const _LyingBook({
    required this.book,
    required this.thickness,
    required this.length,
    required this.room,
  });

  final FinishedBook book;
  final double thickness;
  final double length;

  /// 一层能放多宽：书在这里面左右随手错开一点
  final double room;

  @override
  Widget build(BuildContext context) {
    final b = book;
    final hash = BookTones.hashOf('${b.id}#stack');
    final slack = max(0.0, room - length);
    final dx = slack / 2 + ((hash % 1000) / 1000 - 0.5) * min(slack, 28);
    final base = b.tone;
    final light = base.computeLuminance() > 0.45;
    final fg = light ? const Color(0xE6202020) : const Color(0xF2FFFFFF);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 3;
    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(base, Colors.white, 0.14)!,
            base,
            Color.lerp(base, Colors.black, 0.22)!,
          ],
          stops: const [0, 0.45, 1],
        ),
      ),
    );
    if (b.coverFile case final f?) {
      // 有封面图片：取封面上的一横条做书脊，再压一层底色让字看得清
      body = Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            File(f),
            fit: BoxFit.cover,
            alignment: Alignment(0, BookSpine.stripOf(b.title)),
            cacheWidth: (length * dpr).round(),
            errorBuilder: (_, _, _) => body,
          ),
          ColoredBox(color: base.withValues(alpha: 0.35)),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x26FFFFFF),
                  Color(0x00000000),
                  Color(0x33000000),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final size = (thickness * 0.5).clamp(8.0, 11.5);
    return Padding(
      padding: EdgeInsets.only(left: dx),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          button: b.onTap != null,
          label: b.title,
          child: GestureDetector(
            onTap: b.onTap,
            child: Container(
              width: length,
              height: thickness - 0.6,
              margin: const EdgeInsets.only(bottom: 0.6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x22000000),
                    blurRadius: 1.5,
                    offset: Offset(0, 0.8),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  body,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            spineTitle(b.title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: size,
                              height: 1,
                              letterSpacing: 0.5,
                              fontWeight: AppWeights.semibold,
                              color: fg,
                            ),
                          ),
                        ),
                        if (b.author case final a? when a.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(
                              a.trim().characters.take(6).join(),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: size * 0.82,
                                height: 1,
                                color: fg.withValues(alpha: 0.75),
                              ),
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
      ),
    );
  }
}

/// 左边的高度刻度：从底下往上，每厘米一小格，每 10 厘米一长格并写上数
class _RulerPainter extends CustomPainter {
  const _RulerPainter({
    required this.heightPx,
    required this.line,
    required this.ink,
    required this.style,
  });

  final double heightPx;
  final Color line;
  final Color ink;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width - 6;
    final paint = Paint()
      ..color = line
      ..strokeWidth = 1;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    final cms = (heightPx / FinishedStack.pxPerCm).floor();
    for (var cm = 0; cm <= cms; cm++) {
      final y = size.height - cm * FinishedStack.pxPerCm;
      final long = cm % 10 == 0;
      if (!long && cm % 2 != 0) continue;
      canvas.drawLine(Offset(x - (long ? 8 : 4), y), Offset(x, y), paint);
      if (long && cm > 0) {
        final tp = TextPainter(
          text: TextSpan(
            text: cm >= 100 ? '${(cm / 100).toStringAsFixed(1)}m' : '${cm}cm',
            style: style.copyWith(fontSize: 9, color: ink, height: 1),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - 10 - tp.width, y - tp.height / 2));
        tp.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.heightPx != heightPx || old.line != line || old.ink != ink;
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = 4.0; x < size.width; x += 6) {
      canvas.drawLine(
        Offset(x, 0.5),
        Offset(min(x + 3, size.width), 0.5),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

// ---------------- 书墙 ----------------

/// 书墙：按读完的月份一行一行排封面，最近的月份在最上面；左边写着几月、哪一年
class FinishedWall extends StatelessWidget {
  const FinishedWall({super.key, required this.books, required this.empty});

  /// 按读完的先后排（最早的在前）
  final List<FinishedBook> books;
  final String empty;

  static const coverWidth = 36.0;

  /// 按月份分好，最近的月份在前；每个月里先读完的在前
  static List<(DateTime, List<FinishedBook>)> byMonth(
    List<FinishedBook> books,
  ) {
    final months = <DateTime, List<FinishedBook>>{};
    for (final b in books) {
      (months[DateTime(b.date.year, b.date.month)] ??= []).add(b);
    }
    final keys = months.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final k in keys) (k, months[k]!)];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (books.isEmpty) return _Empty(empty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (m, list) in byMonth(books))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 44,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        S.finishedMonth(m.month),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: AppWeights.semibold,
                          color: p.ink,
                        ),
                      ),
                      Text(
                        '${m.year}',
                        style: TextStyle(
                          fontSize: 10,
                          color: p.inkFaint,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final b in list)
                        Semantics(
                          button: b.onTap != null,
                          label: b.title,
                          child: GestureDetector(
                            onTap: b.onTap,
                            child: SizedBox(
                              width: coverWidth,
                              height: coverWidth * 3 / 2,
                              child: b.cover,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------- 卡片堆叠 ----------------

/// 卡片堆叠：封面像一叠卡片错开摊成一排，后读完的压在上面、在右边，每张轻轻歪一点；
/// 书多了左右滑，一打开在最右边（最近读完的）。点一张打开那本书（纸质书是修改）。
class FinishedCards extends StatefulWidget {
  const FinishedCards({super.key, required this.books, required this.empty});

  /// 按读完的先后排（最早的在前）
  final List<FinishedBook> books;
  final String empty;

  static const coverWidth = 78.0;
  static const coverHeight = coverWidth * 3 / 2;

  /// 相邻两张错开多少（露出前一张的这么宽）
  static const step = 30.0;

  /// 第 [i] 张歪多少（弧度）：几种角度轮着来，看着像随手摊开的，但每次打开都一样
  static double tilt(int i) => const [-0.05, 0.02, -0.015, 0.045, -0.03][i % 5];

  @override
  State<FinishedCards> createState() => _FinishedCardsState();
}

class _FinishedCardsState extends State<FinishedCards> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _toEnd();
  }

  @override
  void didUpdateWidget(FinishedCards old) {
    super.didUpdateWidget(old);
    if (old.books.length != widget.books.length) _toEnd();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final books = widget.books;
    if (books.isEmpty) return _Empty(widget.empty);
    const w = FinishedCards.coverWidth, h = FinishedCards.coverHeight;
    const pad = 12.0;
    final width = FinishedCards.step * (books.length - 1) + w + pad * 2;
    return SizedBox(
      height: h + pad * 2,
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: width,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (i, b) in books.indexed)
                Positioned(
                  left: pad + i * FinishedCards.step,
                  top: pad,
                  width: w,
                  height: h,
                  child: Transform.rotate(
                    angle: FinishedCards.tilt(i),
                    child: Semantics(
                      button: b.onTap != null,
                      label: b.title,
                      child: GestureDetector(
                        onTap: b.onTap,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(3),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 6,
                                offset: Offset(-2, 2),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: b.cover,
                          ),
                        ),
                      ),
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

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.7,
          color: context.palette.inkFaint,
        ),
      ),
    ),
  );
}
