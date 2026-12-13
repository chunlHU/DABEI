import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../bookshelf/book_covers.dart';
import '../bookshelf/widgets/book_cover.dart';
import '../bookshelf/widgets/cover_designs.dart';
import 'reading_habits.dart';
import 'reading_stats.dart';
import 'year_report.dart';

/// 年度报告的两种样式：深色书墙、浅色月历书架（一个月一层书架，长图）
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

/// 报告下面一行小字：最常在什么时候读、最长连读几天、读得最多的月份
List<String> _facts(YearReport r) => [
  if (r.favorite case final f?) S.reportFavorite(S.periodNames[f.index]),
  if (r.longestStreak > 1) S.reportStreak(r.longestStreak),
  if (r.bestMonth case final m?) S.reportBestMonth(m),
];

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

/// 印章和"大备读书"。印章端正地盖（不歪），和纸书版权页上的章一样
class _Brand extends StatelessWidget {
  const _Brand({
    required this.color,
    required this.font,
    this.sub,
    this.seal = true,
  });

  final Color color;
  final String? font;
  final String? sub;

  /// 带不带印章（月历样式的印章盖在右上角，这里不再盖）
  final bool seal;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (seal) ...[
        const Image(image: reportSeal, width: 34, height: 34),
        const SizedBox(width: 10),
      ],
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            S.appName,
            style: TextStyle(
              fontFamily: font,
              fontSize: 14,
              letterSpacing: 3,
              color: color,
            ),
          ),
          if (sub != null)
            Text(
              sub!,
              style: TextStyle(
                fontSize: 8.5,
                letterSpacing: 2,
                color: color.withValues(alpha: 0.55),
              ),
            ),
        ],
      ),
    ],
  );
}

/// 样式 A：深色书墙。墨色底、细金线框，金色大字的年份，四个数字，读完的书的封面排成一面墙，最下面盖章。
class ReportWall extends StatelessWidget {
  const ReportWall({super.key, required this.report, this.fontFamily});

  final YearReport report;

  /// 出版用的字体（下载好了的思源宋体）；null 用 App 的标题字体和系统字体
  final String? fontFamily;

  static const _bg = Color(0xFF1C1A17);
  static const _gold = Color(0xFFCDAE72);
  static const _cream = Color(0xFFEDE5D6);

  /// 墙上最多放几本（再多的写"还有 N 本"）
  static const maxCovers = 20;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final font = fontFamily ?? context.titleFont;
    final time = _hours(r.totalMs);
    final shown = r.finished.reversed.take(maxCovers).toList().reversed;
    final more = r.finished.length - shown.length;
    final soft = _cream.withValues(alpha: 0.6);
    final rule = _gold.withValues(alpha: 0.32);
    Widget stat(String value, String unit, String label) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10, letterSpacing: 1.5, color: soft),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontFamily: font,
                    fontSize: 25,
                    height: 1.1,
                    fontWeight: AppWeights.semibold,
                    color: _cream,
                    fontFeatures: const [FontFeature.liningFigures()],
                  ),
                ),
                TextSpan(
                  text: ' $unit',
                  style: TextStyle(fontSize: 10.5, color: soft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return _ReportFont(
      family: fontFamily,
      child: Container(
        width: reportWidth,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF27231E), _bg],
          ),
        ),
        padding: const EdgeInsets.all(10),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: rule, width: 0.6),
          ),
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                S.reportKicker,
                style: TextStyle(fontSize: 9.5, letterSpacing: 3, color: soft),
              ),
              const SizedBox(height: 12),
              Text(
                '${r.year}',
                style: TextStyle(
                  fontFamily: font,
                  fontSize: 66,
                  height: 1,
                  fontWeight: AppWeights.semibold,
                  letterSpacing: 3,
                  color: _gold,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Container(width: 18, height: 1, color: _gold),
                  const SizedBox(width: 10),
                  Text(
                    S.reportWallTitle,
                    style: TextStyle(
                      fontFamily: font,
                      fontSize: 21,
                      letterSpacing: 7,
                      color: _cream,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  stat(time.value, time.unit, S.reportTime),
                  stat(
                    '${r.finished.length}',
                    S.reportBooksUnit,
                    S.reportFinished,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  stat('${r.days}', S.reportDaysUnit, S.reportDays),
                  stat(
                    r.chars == 0 ? '—' : formatWan(r.chars),
                    r.chars == 0 ? '' : S.reportCharsUnit,
                    S.reportChars,
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Container(height: 0.6, color: rule),
              const SizedBox(height: 18),
              if (r.finished.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    S.reportNoFinished,
                    style: TextStyle(fontSize: 12.5, height: 1.8, color: soft),
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 10,
                  children: [
                    for (final b in shown)
                      SizedBox(
                        width: 55,
                        height: 55 * 1.5,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x73000000),
                                blurRadius: 7,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          child: reportCover(b),
                        ),
                      ),
                    if (more > 0)
                      Container(
                        width: 55,
                        height: 55 * 1.5,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: _gold.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          S.reportMore(more),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11, color: _gold),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 20),
              for (final f in _facts(r))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 7, right: 9),
                        child: Container(width: 8, height: 0.8, color: _gold),
                      ),
                      Expanded(
                        child: Text(
                          f,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.5,
                            color: soft,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _Brand(color: _cream, font: font, sub: 'DABEI READING'),
                  const Spacer(),
                  Text(
                    S.reportSignature,
                    style: TextStyle(
                      fontSize: 9.5,
                      letterSpacing: 2,
                      color: _gold.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 样式 B：浅色月历书架。米色纸、细线框，年份和"阅读书单"，阅读性格（最常在什么时候读），
/// 十二个月一个月一行，每行一层书架放这个月读完的书（长图），最下面四个数字和落款。
class ReportCalendar extends StatelessWidget {
  const ReportCalendar({super.key, required this.report, this.fontFamily});

  final YearReport report;

  /// 出版用的字体（下载好了的思源宋体）；null 用 App 的标题字体和系统字体
  final String? fontFamily;

  static const _paper = Color(0xFFF5F0E5);
  static const _ink = Color(0xFF2E2A25);
  static const _red = Color(0xFFA8382C);

  /// 每个月的书架上最多放几本（再多的写"+N"）
  static const perMonth = 9;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final font = fontFamily ?? context.titleFont;
    final soft = _ink.withValues(alpha: 0.55);
    final faint = _ink.withValues(alpha: 0.3);
    final line = _ink.withValues(alpha: 0.14);
    final fav = r.favorite;
    final colors = periodColors(Brightness.light);
    final time = _hours(r.totalMs);

    Widget month(int m) {
      final books = r.finishedIn(m);
      final over = books.length > perMonth;
      final shown = books.take(over ? perMonth - 1 : perMonth).toList();
      final ms = r.monthMs[m - 1];
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // 月份和这个月读了多久：右对齐，竖着排在书架左边
            SizedBox(
              width: 44,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      S.reportMonthShort(m),
                      style: TextStyle(
                        fontFamily: font,
                        fontSize: 13,
                        fontWeight: AppWeights.semibold,
                        color: books.isEmpty && ms == 0 ? faint : _ink,
                      ),
                    ),
                    // 时长写不下时缩小（英文界面、字宽的字体），不挤出这一栏
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        ms == 0 ? '—' : formatReadingTimeShort(ms),
                        style: TextStyle(fontSize: 8.5, color: soft),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 38,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final b in shown)
                          Padding(
                            padding: const EdgeInsets.only(left: 2, right: 2),
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                boxShadow: [
                                  BoxShadow(
                                    color: Color(0x29000000),
                                    blurRadius: 2,
                                    offset: Offset(0.5, 1),
                                  ),
                                ],
                              ),
                              child: SizedBox(
                                width: 24,
                                height: 36,
                                child: reportCover(b),
                              ),
                            ),
                          ),
                        if (over)
                          Padding(
                            padding: const EdgeInsets.only(left: 4, bottom: 2),
                            child: Text(
                              '+${books.length - shown.length}',
                              style: TextStyle(fontSize: 10, color: soft),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // 书架的隔板：上面一道深色、下面一道浅影，空着的月份淡一些
                  Container(
                    height: 2.5,
                    decoration: BoxDecoration(
                      color: _ink.withValues(alpha: books.isEmpty ? 0.18 : 0.6),
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                  Container(
                    height: 3,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    color: _ink.withValues(alpha: books.isEmpty ? 0.03 : 0.07),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontFamily: font,
              fontSize: 18,
              fontWeight: AppWeights.semibold,
              color: _ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 9.5, letterSpacing: 1, color: soft),
          ),
        ],
      ),
    );
    Widget divider() => Container(width: 0.6, height: 26, color: line);

    return _ReportFont(
      family: fontFamily,
      child: Container(
        width: reportWidth,
        color: _paper,
        padding: const EdgeInsets.all(10),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: line, width: 0.6),
          ),
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                S.reportKicker,
                style: TextStyle(
                  fontSize: 9.5,
                  letterSpacing: 3,
                  color: _red.withValues(alpha: 0.85),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${r.year}',
                    style: TextStyle(
                      fontFamily: font,
                      fontSize: 46,
                      height: 1,
                      fontWeight: AppWeights.semibold,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomLeft,
                        child: Text(
                          S.reportCalendarTitle,
                          style: TextStyle(
                            fontFamily: font,
                            fontSize: 20,
                            letterSpacing: 5,
                            color: _ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 印章端正地盖在右上角
                  const Image(image: reportSeal, width: 40, height: 40),
                ],
              ),
              const SizedBox(height: 16),
              // 阅读性格
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: fav == null ? line : colors[fav.index],
                      width: 3,
                    ),
                  ),
                  color: Colors.white.withValues(alpha: 0.45),
                ),
                child: Row(
                  children: [
                    Text(
                      S.reportPersonaLabel,
                      style: TextStyle(
                        fontSize: 10.5,
                        letterSpacing: 1,
                        color: soft,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        fav == null
                            ? S.reportPersonaNone
                            : S.reportPersonas[fav.index],
                        style: TextStyle(
                          fontFamily: font,
                          fontSize: 15,
                          color: _ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              for (var m = 1; m <= 12; m++) month(m),
              const SizedBox(height: 6),
              Container(height: 0.6, color: line),
              const SizedBox(height: 14),
              Row(
                children: [
                  stat('${time.value}${time.unit}', S.reportTime),
                  divider(),
                  stat('${r.finished.length}', S.reportFinished),
                  divider(),
                  stat('${r.days}', S.reportDays),
                  divider(),
                  stat(r.chars == 0 ? '—' : formatWan(r.chars), S.reportChars),
                ],
              ),
              const SizedBox(height: 14),
              Container(height: 0.6, color: line),
              const SizedBox(height: 12),
              for (final f in _facts(r))
                Text(
                  f,
                  style: TextStyle(fontSize: 11, height: 1.7, color: soft),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _Brand(color: _ink, font: font, seal: false),
                  const Spacer(),
                  Text(
                    S.reportSignature,
                    style: TextStyle(
                      fontSize: 9.5,
                      letterSpacing: 2,
                      color: _red.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
