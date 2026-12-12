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

/// 年度报告的两种样式：深色书墙、浅色月历书架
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

/// 印章和"大备读书"
class _Brand extends StatelessWidget {
  const _Brand({required this.color, this.sub, this.seal = true});

  final Color color;
  final String? sub;

  /// 带不带印章（月历样式的印章盖在右上角，这里不再盖）
  final bool seal;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (seal) ...[
        Transform.rotate(
          angle: -3 * pi / 180,
          child: const Image(image: reportSeal, width: 34, height: 34),
        ),
        const SizedBox(width: 10),
      ],
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            S.appName,
            style: TextStyle(
              fontFamily: context.titleFont,
              fontSize: 14,
              letterSpacing: 3,
              color: color,
            ),
          ),
          if (sub != null)
            Text(
              sub!,
              style: TextStyle(
                fontSize: 9.5,
                letterSpacing: 1,
                color: color.withValues(alpha: 0.6),
              ),
            ),
        ],
      ),
    ],
  );
}

/// 样式 A：深色书墙。墨色底、金色大字的年份，四个数字，读完的书的封面排成一面墙，最下面盖章。
class ReportWall extends StatelessWidget {
  const ReportWall({super.key, required this.report});

  final YearReport report;

  static const _bg = Color(0xFF1C1A17);
  static const _gold = Color(0xFFCDAE72);
  static const _cream = Color(0xFFEDE5D6);

  /// 墙上最多放几本（再多的写"还有 N 本"）
  static const maxCovers = 20;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final font = context.titleFont;
    final time = _hours(r.totalMs);
    final shown = r.finished.reversed.take(maxCovers).toList().reversed;
    final more = r.finished.length - shown.length;
    final soft = _cream.withValues(alpha: 0.62);
    Widget stat(String value, String unit, String label) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontFamily: font,
                    fontSize: 24,
                    fontWeight: AppWeights.semibold,
                    color: _cream,
                  ),
                ),
                TextSpan(
                  text: ' $unit',
                  style: TextStyle(fontSize: 10.5, color: soft),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 10.5, color: soft)),
        ],
      ),
    );
    return Container(
      width: reportWidth,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF25221D), _bg],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(26, 30, 26, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            S.reportKicker,
            style: TextStyle(fontSize: 10, letterSpacing: 3, color: soft),
          ),
          const SizedBox(height: 10),
          Text(
            '${r.year}',
            style: TextStyle(
              fontFamily: font,
              fontSize: 64,
              height: 1,
              fontWeight: AppWeights.semibold,
              letterSpacing: 2,
              color: _gold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            S.reportWallTitle,
            style: TextStyle(
              fontFamily: font,
              fontSize: 22,
              letterSpacing: 6,
              color: _cream,
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              stat(time.value, time.unit, S.reportTime),
              stat('${r.finished.length}', S.reportBooksUnit, S.reportFinished),
            ],
          ),
          const SizedBox(height: 14),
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
          Container(height: 1, color: _gold.withValues(alpha: 0.35)),
          const SizedBox(height: 16),
          if (r.finished.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                S.reportNoFinished,
                style: TextStyle(fontSize: 12.5, height: 1.7, color: soft),
              ),
            )
          else
            Wrap(
              spacing: 7,
              runSpacing: 9,
              children: [
                for (final b in shown)
                  SizedBox(
                    width: 55,
                    height: 55 * 1.5,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x66000000),
                            blurRadius: 6,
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
                      border: Border.all(color: _gold.withValues(alpha: 0.5)),
                    ),
                    child: Text(
                      S.reportMore(more),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11, color: _gold),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 18),
          for (final f in _facts(r))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '·  $f',
                style: TextStyle(fontSize: 11.5, height: 1.5, color: soft),
              ),
            ),
          const SizedBox(height: 18),
          const _Brand(color: _cream, sub: 'DABEI READING'),
        ],
      ),
    );
  }
}

/// 样式 B：浅色月历书架。米色纸、年份和"阅读书单"，阅读性格（最常在什么时候读），
/// 十二个月一格一格，每格一层小书架放这个月读完的书，最下面四个数字和印章。
class ReportCalendar extends StatelessWidget {
  const ReportCalendar({super.key, required this.report});

  final YearReport report;

  static const _paper = Color(0xFFF5F0E5);
  static const _ink = Color(0xFF2E2A25);
  static const _red = Color(0xFFA8382C);

  /// 每个月的书架上最多放几本
  static const perMonth = 4;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final font = context.titleFont;
    final soft = _ink.withValues(alpha: 0.55);
    final line = _ink.withValues(alpha: 0.14);
    final fav = r.favorite;
    final colors = periodColors(Brightness.light);
    final time = _hours(r.totalMs);
    Widget month(int m) {
      final books = r.finishedIn(m);
      final shown = books.take(perMonth).toList();
      return Container(
        padding: const EdgeInsets.fromLTRB(8, 7, 8, 0),
        decoration: BoxDecoration(
          border: Border.all(color: line, width: 0.8),
          borderRadius: BorderRadius.circular(6),
          color: Colors.white.withValues(alpha: 0.35),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  S.reportMonthShort(m),
                  style: TextStyle(
                    fontFamily: font,
                    fontSize: 13,
                    fontWeight: AppWeights.semibold,
                    color: _ink,
                  ),
                ),
                const SizedBox(width: 4),
                // 时长写不下时缩小（英文界面、字宽的字体），不挤出格子
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      r.monthMs[m - 1] == 0
                          ? ''
                          : formatReadingTimeShort(r.monthMs[m - 1]),
                      style: TextStyle(fontSize: 8.5, color: soft),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            SizedBox(
              height: 40,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final b in shown)
                    Padding(
                      padding: const EdgeInsets.only(right: 3),
                      child: SizedBox(
                        width: 24,
                        height: 36,
                        child: reportCover(b),
                      ),
                    ),
                  if (books.length > perMonth)
                    Text(
                      '+${books.length - perMonth}',
                      style: TextStyle(fontSize: 9, color: soft),
                    ),
                ],
              ),
            ),
            // 书架的隔板
            Container(height: 2, color: _ink.withValues(alpha: 0.5)),
            const SizedBox(height: 6),
          ],
        ),
      );
    }

    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontFamily: font,
              fontSize: 18,
              fontWeight: AppWeights.semibold,
              color: _ink,
            ),
          ),
          Text(label, style: TextStyle(fontSize: 9.5, color: soft)),
        ],
      ),
    );

    return Container(
      width: reportWidth,
      color: _paper,
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${r.year}',
                style: TextStyle(
                  fontFamily: font,
                  fontSize: 44,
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
                        letterSpacing: 4,
                        color: _ink,
                      ),
                    ),
                  ),
                ),
              ),
              Transform.rotate(
                angle: 4 * pi / 180,
                child: const Image(image: reportSeal, width: 40, height: 40),
              ),
            ],
          ),
          const SizedBox(height: 14),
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
              color: Colors.white.withValues(alpha: 0.4),
            ),
            child: Row(
              children: [
                Text(
                  S.reportPersonaLabel,
                  style: TextStyle(fontSize: 10.5, color: soft),
                ),
                const SizedBox(width: 10),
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
          const SizedBox(height: 14),
          for (var row = 0; row < 4; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  for (var col = 0; col < 3; col++) ...[
                    if (col > 0) const SizedBox(width: 7),
                    Expanded(child: month(row * 3 + col + 1)),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              stat('${time.value}${time.unit}', S.reportTime),
              stat('${r.finished.length}', S.reportFinished),
              stat('${r.days}', S.reportDays),
              stat(r.chars == 0 ? '—' : formatWan(r.chars), S.reportChars),
            ],
          ),
          const SizedBox(height: 14),
          for (final f in _facts(r))
            Text(f, style: TextStyle(fontSize: 11, height: 1.6, color: soft)),
          const SizedBox(height: 14),
          Row(
            children: [
              const _Brand(color: _ink, seal: false),
              const Spacer(),
              Text(
                S.reportSignature,
                style: TextStyle(
                  fontSize: 9.5,
                  letterSpacing: 1,
                  color: _red.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
