import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/database.dart';
import 'reading_stats.dart';

/// 一天里的四个时段：凌晨 0–6、上午 6–12、下午 12–18、晚间 18–24（本地时间）
enum DayPeriod { night, morning, afternoon, evening }

/// 每个时段一共读了多久（毫秒，按 [DayPeriod] 的顺序）。
/// 一段阅读跨过时段的分界（比如 17:40 读到 18:30）时按实际时间拆开算。
/// [where] 只算其中一部分（年度报告只算那一年的）。
List<int> periodTotals(
  Iterable<ReadingSession> sessions, {
  bool Function(DateTime start)? where,
}) {
  final out = List<int>.filled(DayPeriod.values.length, 0);
  for (final s in sessions) {
    var t = DateTime.fromMillisecondsSinceEpoch(s.startedAt);
    if (where != null && !where(t)) continue;
    final end = t.add(Duration(milliseconds: s.durationMs));
    while (t.isBefore(end)) {
      final k = t.hour ~/ 6;
      // 这个时段在哪儿结束：下一个整 6 点（按日历算，夏令时那天也对）
      final next = k == 3
          ? DateTime(t.year, t.month, t.day + 1)
          : DateTime(t.year, t.month, t.day, (k + 1) * 6);
      final stop = next.isBefore(end) ? next : end;
      out[k] += stop.difference(t).inMilliseconds;
      t = stop;
    }
  }
  return out;
}

/// 读得最多的时段；一点也没读时为 null
DayPeriod? favoritePeriod(List<int> totals) {
  var best = -1;
  for (var k = 0; k < totals.length; k++) {
    if (totals[k] > 0 && (best < 0 || totals[k] > totals[best])) best = k;
  }
  return best < 0 ? null : DayPeriod.values[best];
}

/// 四个时段的颜色：从深夜的靛蓝到傍晚的赭石，深浅模式各一套
List<Color> periodColors(Brightness b) => b == Brightness.dark
    ? const [
        Color(0xFF7D8DB5),
        Color(0xFFB9A46A),
        Color(0xFFC98A62),
        Color(0xFF9A7BA8),
      ]
    : const [
        Color(0xFF41507A),
        Color(0xFFC6A458),
        Color(0xFFC0764A),
        Color(0xFF7E5A8C),
      ];

/// 阅读习惯：左边一个圆环（四个时段各占多少），右边四行（时段、时长、百分比），下面一句"最常在……读书"
class ReadingHabits extends StatelessWidget {
  const ReadingHabits({super.key, required this.totals});

  final List<int> totals;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final colors = periodColors(Theme.of(context).brightness);
    final sum = totals.fold(0, (a, b) => a + b);
    final fav = favoritePeriod(totals);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox.square(
                dimension: 108,
                child: CustomPaint(
                  painter: PeriodRingPainter(
                    totals: totals,
                    colors: colors,
                    track: p.hairline,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          fav == null ? '—' : S.periodNames[fav.index],
                          style: TextStyle(
                            fontFamily: context.titleFont,
                            fontSize: 17,
                            fontWeight: AppWeights.semibold,
                            color: p.ink,
                          ),
                        ),
                        Text(
                          S.habitMost,
                          style: TextStyle(fontSize: 10.5, color: p.inkFaint),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  children: [
                    for (final d in DayPeriod.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: colors[d.index],
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            // 名字一行、钟点一行：窄屏上也不折断
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    S.periodNames[d.index],
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: p.inkSoft,
                                    ),
                                  ),
                                  Text(
                                    S.periodRanges[d.index],
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: p.inkFaint,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              formatReadingTimeShort(totals[d.index]),
                              style: TextStyle(fontSize: 12.5, color: p.ink),
                            ),
                            SizedBox(
                              width: 42,
                              child: Text(
                                sum == 0
                                    ? '—'
                                    : '${(totals[d.index] * 100 / sum).round()}%',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.inkFaint,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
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
          ),
          const SizedBox(height: 10),
          Text(
            fav == null ? S.habitEmpty : S.habitLine(S.periodNames[fav.index]),
            style: TextStyle(fontSize: 12.5, height: 1.6, color: p.inkSoft),
          ),
        ],
      ),
    );
  }
}

/// 圆环：从 12 点钟方向顺时针，每个时段一段弧，段与段之间留一道小缝；没有记录时只画底环
class PeriodRingPainter extends CustomPainter {
  PeriodRingPainter({
    required this.totals,
    required this.colors,
    required this.track,
    this.thickness = 12,
  });

  final List<int> totals;
  final List<Color> colors;
  final Color track;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final r = min(size.width, size.height) / 2 - thickness / 2;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: r);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.butt;
    canvas.drawCircle(rect.center, r, pen..color = track);
    final sum = totals.fold(0, (a, b) => a + b);
    if (sum <= 0) return;
    final parts = totals.where((t) => t > 0).length;
    // 只有一段时整圈画满，不留缝
    final gap = parts > 1 ? 0.05 : 0.0;
    var start = -pi / 2;
    for (var k = 0; k < totals.length; k++) {
      if (totals[k] <= 0) continue;
      final sweep = totals[k] / sum * 2 * pi;
      final draw = max(0.0, sweep - gap);
      canvas.drawArc(
        rect,
        start + gap / 2,
        draw,
        false,
        pen..color = colors[k],
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(PeriodRingPainter old) =>
      old.totals.join(',') != totals.join(',') ||
      old.colors != colors ||
      old.track != track;
}
