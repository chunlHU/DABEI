import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../bookshelf/book_covers.dart';
import '../bookshelf/widgets/book_cover.dart';
import '../bookshelf/widgets/cover_designs.dart';
import 'reading_habits.dart';
import 'reading_stats.dart';
import 'year_report.dart';

/// 年度报告的两种样式，都按"一张照片"来做：
/// - 深色书墙：暗房里的一面墙，顶上一束光、四角压暗、带胶片颗粒；读完的书像实物一样立在一层层木架上，
///   最后读完的那本单独打光、地面上有倒影。
/// - 月历书架：午后窗边的一张纸，窗格的影子斜斜落在纸上；一个月一层书架（长图），书的影子朝窗外的反方向投下。
enum ReportStyle { wall, calendar }

/// 报告图片的宽度（逻辑像素）。存图时按 3 倍画，得到 1080 像素宽的图。
const reportWidth = 360.0;

/// 大备印章（和书库书里的是同一张图）
const reportSeal = AssetImage('assets/report/seal.png');

/// 一本书的封面：大备里的书和书架上一样，纸质书用按书固定的一种内置封面
Widget reportCover(ReportBook b) {
  if (b.item case final item?) return ShelfCover(item: item, shadow: false);
  return BookCover(
    title: b.title,
    author: b.author,
    seed: b.id,
    style: randomCoverStyle(b.id),
    shadow: false,
  );
}

/// 时长写成小时（报告上的大数字）："126""3.5"；不到 1 小时写分钟数
({String value, String unit}) _hours(int ms) {
  final m = ms ~/ 60000;
  if (m < 60) return (value: '$m', unit: S.reportMinutes);
  final h = m / 60;
  return (
    value: h >= 100 ? '${h.round()}' : h.toStringAsFixed(1),
    unit: S.reportHours,
  );
}

/// 报告下面几行小字：最常在什么时候读、最长连读几天、读得最多的月份
List<String> _facts(YearReport r) => [
  if (r.favorite case final f?) S.reportFavorite(S.periodNames[f.index]),
  if (r.longestStreak > 1) S.reportStreak(r.longestStreak),
  if (r.bestMonth case final m?) S.reportBestMonth(m),
];

final _cjk = RegExp(r'[㐀-鿿]');

/// 报告上的字：有出版用的字体（思源宋体，见 [YearReportPage]）时全篇都用它，
/// 没下载时标题用 App 的标题字体、其余用系统字体
class _ReportFont extends StatelessWidget {
  const _ReportFont({required this.family, required this.child});

  final String? family;
  final Widget child;

  @override
  Widget build(BuildContext context) => family == null
      ? child
      : DefaultTextStyle.merge(
          style: TextStyle(fontFamily: family),
          child: child,
        );
}

// ---------------------------------------------------------------------------
// 书的实物感：封面 + 右边一溜书页的厚度 + 光泽 + 投影

/// 一本立着的书（照片里的实物）：封面右边露出书页的厚度，封面上一层斜着的光泽，
/// 身后一层软影子、脚下一道贴地的影子。[light] 是光从哪边来（影子投向另一边）。
class _BookObject extends StatelessWidget {
  const _BookObject({
    required this.cover,
    required this.width,
    required this.dark,
    this.light = const Offset(-1, -1),
  });

  final Widget cover;
  final double width;
  final bool dark;

  /// 光的方向（-1, -1 = 左上方来的光）
  final Offset light;

  /// 书页的厚度占封面宽度的多少
  static const thickness = 0.06;

  static double totalWidth(double w) => w * (1 + thickness);

  @override
  Widget build(BuildContext context) {
    final w = width, h = width * 1.5;
    final t = w * thickness;
    final shadow = Offset(-light.dx, -light.dy);
    return SizedBox(
      width: w + t,
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 身后的软影子（主光投下的）和贴着书的一圈环境影子
          Positioned(
            left: 0,
            top: 0,
            width: w + t,
            height: h,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                boxShadow: [
                  BoxShadow(
                    color: Color(dark ? 0x99000000 : 0x40402A10),
                    blurRadius: w * 0.22,
                    spreadRadius: -w * 0.02,
                    offset: shadow * (w * 0.09),
                  ),
                  BoxShadow(
                    color: Color(dark ? 0x80000000 : 0x2E402A10),
                    blurRadius: w * 0.05,
                    offset: shadow * (w * 0.02),
                  ),
                ],
              ),
            ),
          ),
          // 书页：封面右边一溜米白的页边，上下比封面缩进一点
          Positioned(
            left: w - 1,
            top: t * 0.7,
            width: t + 1,
            height: h - t * 1.4,
            child: const CustomPaint(painter: _PageEdgePainter()),
          ),
          // 封面
          Positioned(
            left: 0,
            top: 0,
            width: w,
            height: h,
            child: ClipRRect(
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(1.5),
                bottomRight: Radius.circular(1.5),
                topLeft: Radius.circular(1),
                bottomLeft: Radius.circular(1),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  cover,
                  // 光泽：迎着光的一角亮一点，另一角暗一点，像拍下来的纸面
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment(light.dx, light.dy),
                        end: Alignment(-light.dx, -light.dy),
                        colors: const [
                          Color(0x2EFFFFFF),
                          Color(0x00FFFFFF),
                          Color(0x00000000),
                          Color(0x24000000),
                        ],
                        stops: const [0, 0.38, 0.6, 1],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 书页的边：米白，一道道细线是一页页纸
class _PageEdgePainter extends CustomPainter {
  const _PageEdgePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFCFC6B3), Color(0xFFF2ECDF), Color(0xFFDCD3C0)],
          stops: [0, 0.45, 1],
        ).createShader(r),
    );
    final line = Paint()
      ..color = const Color(0x1F5A4A30)
      ..strokeWidth = 0.35;
    for (var x = 0.8; x < size.width; x += 0.9) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
  }

  @override
  bool shouldRepaint(_PageEdgePainter old) => false;
}

/// 胶片颗粒：一层细细的亮点、暗点（按年份固定，每次画出来一样）
class _GrainPainter extends CustomPainter {
  const _GrainPainter({required this.seed, required this.dark});

  final int seed;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = Random(seed);
    final n = (size.width * size.height / 70).round();
    final light = Paint()..color = Color(dark ? 0x0FFFFFFF : 0x14FFFFFF);
    final shade = Paint()..color = Color(dark ? 0x1A000000 : 0x0D3A2A10);
    for (var i = 0; i < n; i++) {
      final s = 0.4 + rnd.nextDouble() * 0.7;
      canvas.drawRect(
        Rect.fromLTWH(
          rnd.nextDouble() * size.width,
          rnd.nextDouble() * size.height,
          s,
          s,
        ),
        i.isEven ? light : shade,
      );
    }
  }

  @override
  bool shouldRepaint(_GrainPainter old) => old.seed != seed || old.dark != dark;
}

// ---------------------------------------------------------------------------
// 样式 A：深色书墙

/// 暗房的墙：暖黑的底，顶上一束聚光，四角压暗
class _DarkroomPainter extends CustomPainter {
  const _DarkroomPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF221E19), Color(0xFF171511), Color(0xFF12100D)],
          stops: [0, 0.5, 1],
        ).createShader(r),
    );
    // 顶上的聚光：一个压扁的大光斑
    final spot = Rect.fromCenter(
      center: Offset(size.width * 0.42, -size.width * 0.1),
      width: size.width * 1.9,
      height: size.width * 1.5,
    );
    canvas.drawOval(
      spot,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x38F2CF94), Color(0x12F2CF94), Color(0x00F2CF94)],
          stops: [0, 0.45, 1],
        ).createShader(spot),
    );
    // 暗角
    canvas.drawRect(
      r,
      Paint()
        ..shader =
            const RadialGradient(
              center: Alignment(0, -0.3),
              radius: 1.25,
              colors: [Color(0x00000000), Color(0x00000000), Color(0x8C000000)],
              stops: [0, 0.55, 1],
            ).createShader(
              Rect.fromCenter(
                center: r.center,
                width: size.width * 1.6,
                height: size.height,
              ),
            ),
    );
  }

  @override
  bool shouldRepaint(_DarkroomPainter old) => false;
}

/// 书墙上的一层木架：一道窄窄的暖色木条，上沿一线高光，下面一片软影子
class _Ledge extends StatelessWidget {
  const _Ledge();

  @override
  Widget build(BuildContext context) => Container(
    height: 5,
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF8A6A45), Color(0xFF4A3522), Color(0xFF2C1F14)],
        stops: [0, 0.35, 1],
      ),
      boxShadow: [
        BoxShadow(
          color: Color(0xB3000000),
          blurRadius: 10,
          offset: Offset(0, 6),
        ),
      ],
    ),
  );
}

/// 样式 A：深色书墙。墨色底、细金线框，金色大字的年份，四个数字，读完的书的封面排成一面墙，最下面盖章。
class ReportWall extends StatelessWidget {
  const ReportWall({super.key, required this.report, this.fontFamily});

  final YearReport report;

  /// 出版用的字体（下载好了的思源宋体）；null 用 App 的标题字体和系统字体
  final String? fontFamily;

  static const _gold = Color(0xFFD4B47A);
  static const _cream = Color(0xFFEDE5D6);

  /// 墙上最多放几本（再多的写"还有 N 本"）
  static const maxCovers = 20;

  /// 每层放几本
  static const perShelf = 5;

  static const _pad = 28.0;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final font = fontFamily ?? context.titleFont;
    final time = _hours(r.totalMs);
    final soft = _cream.withValues(alpha: 0.58);
    final faint = _cream.withValues(alpha: 0.32);
    final rule = _gold.withValues(alpha: 0.28);
    // 放不下时最后一格留给"还有 N 本"，所以多出来的时候只放 maxCovers - 1 本
    final cut = r.finished.length > maxCovers ? maxCovers - 1 : maxCovers;
    final shown = r.finished.skip(max(0, r.finished.length - cut)).toList();
    final more = r.finished.length - shown.length;
    final hero = r.finished.lastOrNull;
    final title = S.reportWallTitle;

    // 统计像展览的说明牌：上面一行小字，下面一个数
    Widget stat(String label, String value, String unit) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 9.5, letterSpacing: 2, color: soft),
            ),
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      fontFamily: font,
                      fontSize: 28,
                      height: 1,
                      color: _cream,
                    ),
                  ),
                  if (unit.isNotEmpty)
                    TextSpan(
                      text: ' $unit',
                      style: TextStyle(fontSize: 10.5, color: soft),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    Widget vLine() => Container(width: 0.6, height: 54, color: rule);
    Widget hLine() => Container(height: 0.6, color: rule);

    // 书墙：一层五本，下面一道木架
    const wallW = reportWidth - _pad * 2;
    const coverW = (wallW / perShelf - 9) / (1 + _BookObject.thickness);
    final shelves = <Widget>[];
    for (var i = 0; i < shown.length; i += perShelf) {
      final row = shown.sublist(i, min(i + perShelf, shown.length));
      shelves.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var k = 0; k < perShelf; k++)
                    Expanded(
                      child: Center(
                        child: k < row.length
                            ? _BookObject(
                                cover: reportCover(row[k]),
                                width: coverW,
                                dark: true,
                              )
                            : (k == row.length &&
                                  more > 0 &&
                                  i + perShelf >= shown.length)
                            ? _MoreTag(
                                text: S.reportMore(more),
                                color: _gold,
                                width: coverW,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
              const _Ledge(),
            ],
          ),
        ),
      );
    }

    return _ReportFont(
      family: fontFamily,
      child: SizedBox(
        width: reportWidth,
        child: Stack(
          children: [
            const Positioned.fill(
              child: CustomPaint(painter: _DarkroomPainter()),
            ),
            Positioned.fill(
              child: CustomPaint(
                painter: _GrainPainter(seed: r.year, dark: true),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(_pad, 30, _pad, 26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 页眉：左边品牌，右边年份编号，像一组照片的题签
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          S.reportKicker,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            letterSpacing: 2.5,
                            color: faint,
                          ),
                        ),
                      ),
                      Text(
                        'No. ${r.year}',
                        style: TextStyle(
                          fontSize: 9,
                          letterSpacing: 2,
                          color: faint,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  // 金色的大年份，右边竖排的标题
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.bottomLeft,
                          child: ShaderMask(
                            blendMode: BlendMode.srcIn,
                            shaderCallback: (b) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0xFFF3DDAE),
                                Color(0xFFD4B47A),
                                Color(0xFF9C7A45),
                              ],
                            ).createShader(b),
                            child: Text(
                              '${r.year}',
                              style: TextStyle(
                                fontFamily: font,
                                fontSize: 104,
                                height: 0.95,
                                letterSpacing: -1,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(width: 0.8, height: 96, color: rule),
                      const SizedBox(width: 10),
                      if (_cjk.hasMatch(title))
                        Text(
                          title.characters.join('\n'),
                          style: TextStyle(
                            fontFamily: font,
                            fontSize: 16,
                            height: 1.22,
                            color: _cream,
                          ),
                        )
                      else
                        RotatedBox(
                          quarterTurns: 1,
                          child: Text(
                            title,
                            style: TextStyle(
                              fontFamily: font,
                              fontSize: 14,
                              letterSpacing: 2,
                              color: _cream,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  // 说明牌：四个数，细金线隔开
                  hLine(),
                  Row(
                    children: [
                      stat(S.reportTime, time.value, time.unit),
                      vLine(),
                      stat(
                        S.reportFinished,
                        '${r.finished.length}',
                        S.reportBooksUnit,
                      ),
                    ],
                  ),
                  hLine(),
                  Row(
                    children: [
                      stat(S.reportDays, '${r.days}', S.reportDaysUnit),
                      vLine(),
                      stat(
                        S.reportChars,
                        r.chars == 0 ? '—' : formatWan(r.chars),
                        r.chars == 0 ? '' : S.reportCharsUnit,
                      ),
                    ],
                  ),
                  hLine(),
                  const SizedBox(height: 34),
                  if (hero == null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 30),
                      child: Text(
                        S.reportNoFinished,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.9,
                          color: soft,
                        ),
                      ),
                    )
                  else ...[
                    _Hero(book: hero, font: font, cream: _cream, soft: soft),
                    const SizedBox(height: 40),
                    ...shelves,
                  ],
                  const SizedBox(height: 6),
                  for (final f in _facts(r))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '—  $f',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: soft,
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                  hLine(),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Image(image: reportSeal, width: 30, height: 30),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            S.appName,
                            style: TextStyle(
                              fontFamily: font,
                              fontSize: 13,
                              letterSpacing: 3,
                              color: _cream,
                            ),
                          ),
                          Text(
                            'DABEI READING',
                            style: TextStyle(
                              fontSize: 7.5,
                              letterSpacing: 2.5,
                              color: faint,
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        S.reportSignature,
                        style: TextStyle(
                          fontFamily: font,
                          fontSize: 10,
                          letterSpacing: 3,
                          color: _gold.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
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

/// 最后读完的那本：单独打一束光，地面上一道倒影，下面一行题签
class _Hero extends StatelessWidget {
  const _Hero({
    required this.book,
    required this.font,
    required this.cream,
    required this.soft,
  });

  final ReportBook book;
  final String? font;
  final Color cream;
  final Color soft;

  static const _w = 112.0;

  @override
  Widget build(BuildContext context) {
    final cover = reportCover(book);
    const reflection = _w * 0.42;
    return Column(
      children: [
        Text(
          S.reportLastFinished,
          style: TextStyle(fontSize: 9.5, letterSpacing: 3, color: soft),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: reportWidth,
          height: _w * 1.5 + reflection + 6,
          child: Stack(
            alignment: Alignment.topCenter,
            clipBehavior: Clip.none,
            children: [
              // 从上面打下来的一束光
              const Positioned(
                top: -34,
                width: _w * 2.6,
                height: _w * 1.5 + 70,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -0.2),
                      radius: 0.62,
                      colors: [Color(0x2EF6DEAE), Color(0x00F6DEAE)],
                    ),
                  ),
                ),
              ),
              // 倒影：翻过来、越往下越淡
              Positioned(
                top: _w * 1.5 + 4,
                width: _BookObject.totalWidth(_w),
                height: reflection,
                child: ClipRect(
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (b) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x47000000), Color(0x00000000)],
                    ).createShader(b),
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      maxHeight: _w * 1.5,
                      child: Transform.flip(
                        flipY: true,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: SizedBox(
                            width: _w,
                            height: _w * 1.5,
                            child: cover,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _BookObject(cover: cover, width: _w, dark: true),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '《${book.title}》',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: font, fontSize: 15, color: cream),
        ),
        const SizedBox(height: 4),
        Text(
          [
            if (book.author case final a? when a.trim().isNotEmpty) a.trim(),
            S.reportFinishedIn(book.finishedAt.month),
          ].join('  ·  '),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10, letterSpacing: 1, color: soft),
        ),
      ],
    );
  }
}

/// 书墙最后一层的"还有 N 本"：和书一样大的一个细金框
class _MoreTag extends StatelessWidget {
  const _MoreTag({
    required this.text,
    required this.color,
    required this.width,
  });

  final String text;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: width * 1.5,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      border: Border.all(color: color.withValues(alpha: 0.5), width: 0.6),
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 10, height: 1.5, color: color),
    ),
  );
}

// ---------------------------------------------------------------------------
// 样式 B：月历书架

/// 午后窗边的纸：暖白的底，右上方的窗户透进一片光，窗格的影子斜斜落在纸上
class _DaylightPainter extends CustomPainter {
  const _DaylightPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFFF8F2E6), Color(0xFFF1E9DA), Color(0xFFE9DFCD)],
          stops: [0, 0.5, 1],
        ).createShader(r),
    );
    // 窗格的影子：两扇窗、一道横档，斜着投下来，边缘很软
    final w = size.width;
    canvas.save();
    canvas.translate(w * 0.62, -w * 0.15);
    canvas.transform(
      (Matrix4.identity()
            ..setEntry(0, 1, -0.55)
            ..rotateZ(0.18))
          .storage,
    );
    final soft = Paint()
      ..color = const Color(0x123B2A14)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
    final paneW = w * 0.34, paneH = w * 0.72, bar = w * 0.035;
    // 窗外进来的光（几块窗玻璃）比纸亮，窗框是影子：先整片压暗，再把玻璃那几块提亮
    final frame = Rect.fromLTWH(
      -bar,
      -bar,
      paneW * 2 + bar * 3,
      paneH * 2 + bar * 3,
    );
    canvas.drawRect(frame.inflate(bar * 2), soft);
    final glow = Paint()
      ..color = const Color(0x33FFFBF0)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    for (var i = 0; i < 2; i++) {
      for (var j = 0; j < 2; j++) {
        canvas.drawRect(
          Rect.fromLTWH(i * (paneW + bar), j * (paneH + bar), paneW, paneH),
          glow,
        );
      }
    }
    canvas.restore();
    // 越往下离窗越远、光越暗
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0x0F3B2A14)],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_DaylightPainter old) => false;
}

/// 样式 B：浅色月历书架。窗边的一张纸，空心大字的年份衬在标题后面，阅读性格像一句引文，
/// 十二个月一个月一层书架（长图），最下面四个数字和落款。
class ReportCalendar extends StatelessWidget {
  const ReportCalendar({super.key, required this.report, this.fontFamily});

  final YearReport report;

  /// 出版用的字体（下载好了的思源宋体）；null 用 App 的标题字体和系统字体
  final String? fontFamily;

  static const _ink = Color(0xFF2E2A25);
  static const _red = Color(0xFFA8382C);

  /// 每个月的书架上最多放几本（再多的写"+N"）
  static const perMonth = 5;

  static const _pad = 26.0;

  /// 窗在右上方：光从右上来，书的影子投向左下
  static const _light = Offset(1, -1);

  @override
  Widget build(BuildContext context) {
    final r = report;
    final font = fontFamily ?? context.titleFont;
    final soft = _ink.withValues(alpha: 0.55);
    final faint = _ink.withValues(alpha: 0.3);
    final line = _ink.withValues(alpha: 0.16);
    final fav = r.favorite;
    final colors = periodColors(Brightness.light);
    final time = _hours(r.totalMs);
    const monthCol = 54.0;
    const coverW = 36.0;

    Widget month(int m) {
      final books = r.finishedIn(m);
      final over = books.length > perMonth;
      final shown = books.take(over ? perMonth - 1 : perMonth).toList();
      final ms = r.monthMs[m - 1];
      final label = Column(
        key: ValueKey('report-month-$m'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            m.toString().padLeft(2, '0'),
            style: TextStyle(
              fontFamily: font,
              fontSize: 24,
              height: 1,
              color: books.isEmpty && ms == 0 ? faint : _ink,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              ms == 0 ? '—' : formatReadingTimeShort(ms),
              style: TextStyle(fontSize: 8.5, letterSpacing: 0.5, color: soft),
            ),
          ),
        ],
      );
      if (books.isEmpty) {
        // 空着的月份：矮一些，只有一道淡淡的虚线，长图的节奏不拖沓
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(width: monthCol, child: label),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: CustomPaint(
                    size: const Size.fromHeight(1),
                    painter: _DashPainter(color: line),
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SizedBox(
              width: monthCol,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: label,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final b in shown)
                          Padding(
                            padding: const EdgeInsets.only(right: 9),
                            child: _BookObject(
                              cover: reportCover(b),
                              width: coverW,
                              dark: false,
                              light: _light,
                            ),
                          ),
                        if (over)
                          Padding(
                            padding: const EdgeInsets.only(left: 2, bottom: 4),
                            child: Text(
                              '+${books.length - shown.length}',
                              style: TextStyle(
                                fontFamily: font,
                                fontSize: 12,
                                color: soft,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // 书架：浅木色的一层板，上沿一线高光，下面一片影子
                  Container(
                    height: 4,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFD9C3A0), Color(0xFFB0916A)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x2E402A10),
                          blurRadius: 6,
                          offset: Offset(-2, 4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget stat(String value, String unit, String label) => Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      fontFamily: font,
                      fontSize: 20,
                      color: _ink,
                    ),
                  ),
                  if (unit.isNotEmpty)
                    TextSpan(
                      text: ' $unit',
                      style: TextStyle(fontSize: 9.5, color: soft),
                    ),
                ],
              ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(fontSize: 9, letterSpacing: 1.5, color: soft),
          ),
        ],
      ),
    );
    Widget divider() => Container(width: 0.6, height: 30, color: line);

    return _ReportFont(
      family: fontFamily,
      child: SizedBox(
        width: reportWidth,
        child: Stack(
          children: [
            const Positioned.fill(
              child: CustomPaint(painter: _DaylightPainter()),
            ),
            Positioned.fill(
              child: CustomPaint(
                painter: _GrainPainter(seed: r.year, dark: false),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(_pad, 30, _pad, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    S.reportKicker,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9,
                      letterSpacing: 2.5,
                      color: _red.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: 6),
                  // 空心的大年份衬在后面，标题和印章压在它的下沿
                  SizedBox(
                    height: 128,
                    child: Stack(
                      children: [
                        Positioned(
                          left: -4,
                          top: 0,
                          child: Text(
                            '${r.year}',
                            style: TextStyle(
                              fontFamily: font,
                              fontSize: 112,
                              height: 1,
                              letterSpacing: -2,
                              foreground: Paint()
                                ..style = PaintingStyle.stroke
                                ..strokeWidth = 0.9
                                ..color = _ink.withValues(alpha: 0.2),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.bottomLeft,
                                  child: Text(
                                    S.reportCalendarTitle,
                                    style: TextStyle(
                                      fontFamily: font,
                                      fontSize: 30,
                                      height: 1.1,
                                      letterSpacing: 8,
                                      color: _ink,
                                    ),
                                  ),
                                ),
                              ),
                              const Image(
                                image: reportSeal,
                                width: 42,
                                height: 42,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 26),
                  // 阅读性格：像一句引文
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '“',
                        style: TextStyle(
                          fontFamily: font,
                          fontSize: 46,
                          height: 0.9,
                          color: fav == null ? line : colors[fav.index],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 6),
                            Text(
                              fav == null
                                  ? S.reportPersonaNone
                                  : S.reportPersonas[fav.index],
                              style: TextStyle(
                                fontFamily: font,
                                fontSize: 18,
                                height: 1.45,
                                color: _ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              S.reportPersonaLabel,
                              style: TextStyle(
                                fontSize: 9.5,
                                letterSpacing: 2,
                                color: soft,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  Container(height: 0.6, color: line),
                  const SizedBox(height: 22),
                  for (var m = 1; m <= 12; m++) month(m),
                  const SizedBox(height: 4),
                  Container(height: 0.6, color: line),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      stat(time.value, time.unit, S.reportTime),
                      divider(),
                      stat(
                        '${r.finished.length}',
                        S.reportBooksUnit,
                        S.reportFinished,
                      ),
                      divider(),
                      stat('${r.days}', S.reportDaysUnit, S.reportDays),
                      divider(),
                      stat(
                        r.chars == 0 ? '—' : formatWan(r.chars),
                        r.chars == 0 ? '' : S.reportCharsUnit,
                        S.reportChars,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(height: 0.6, color: line),
                  const SizedBox(height: 14),
                  for (final f in _facts(r))
                    Text(
                      f,
                      style: TextStyle(fontSize: 11, height: 1.8, color: soft),
                    ),
                  const SizedBox(height: 20),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        S.appName,
                        style: TextStyle(
                          fontFamily: font,
                          fontSize: 13,
                          letterSpacing: 3,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'DABEI READING · ${r.year}',
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: TextStyle(
                            fontSize: 7.5,
                            letterSpacing: 2,
                            color: faint,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        S.reportSignature,
                        style: TextStyle(
                          fontFamily: font,
                          fontSize: 10,
                          letterSpacing: 3,
                          color: _red.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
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

/// 空月份的一道虚线
class _DashPainter extends CustomPainter {
  const _DashPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 0.8;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, 0), Offset(min(x + 2.5, size.width), 0), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}
