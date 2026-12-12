import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/stats/reading_habits.dart';
import 'package:dabeidushu/features/stats/year_report.dart';
import 'package:flutter_test/flutter_test.dart';

var _n = 0;

ReadingSession _s(DateTime start, Duration d, {String book = 'a'}) =>
    ReadingSession(
      id: '${_n++}',
      bookId: book,
      startedAt: start.millisecondsSinceEpoch,
      durationMs: d.inMilliseconds,
      listening: false,
      progressDelta: 0.1,
    );

ShelfItem _done(String id, DateTime at, {double percent = 1}) => ShelfItem(
  book: Book(
    id: id,
    fingerprint: id,
    format: 'txt',
    title: '书$id',
    fileSize: 300000,
    tags: '[]',
    addedAt: 1,
    updatedAt: 1,
    lastReadAt: at.millisecondsSinceEpoch,
  ),
  percent: percent,
  coverFile: null,
  missingFile: false,
);

PaperBook _paper(String id, DateTime at) => PaperBook(
  id: id,
  title: '纸$id',
  finishedAt: at.millisecondsSinceEpoch,
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  test('阅读习惯：按开始时间分进四个时段，跨过分界的一段按实际时间拆开', () {
    final t = periodTotals([
      // 17:40 读到 18:30：下午 20 分钟、晚间 30 分钟
      _s(DateTime(2026, 3, 1, 17, 40), const Duration(minutes: 50)),
      // 23:50 读到第二天 0:10：晚间 10 分钟、凌晨 10 分钟
      _s(DateTime(2026, 3, 1, 23, 50), const Duration(minutes: 20)),
      _s(DateTime(2026, 3, 2, 7), const Duration(minutes: 15)),
    ]);
    const m = 60000;
    expect(t, [10 * m, 15 * m, 20 * m, 40 * m]);
    expect(favoritePeriod(t), DayPeriod.evening);
    expect(favoritePeriod([0, 0, 0, 0]), isNull);
    // 只算 2025 年的：一段也没有
    expect(
      periodTotals([
        _s(DateTime(2026, 3, 2, 7), const Duration(minutes: 15)),
      ], where: (d) => d.year == 2025),
      [0, 0, 0, 0],
    );
  });

  test('最长连读：按日历天数算，跨月也连得上', () {
    expect(longestStreakOf({}), 0);
    expect(
      longestStreakOf({
        DateTime(2026, 1, 30),
        DateTime(2026, 1, 31),
        DateTime(2026, 2, 1),
        DateTime(2026, 2, 3),
      }),
      3,
    );
  });

  test('年度报告：只算这一年的时长、天数、月份，读完的书（含纸质书）按读完的先后', () {
    final r = YearReport.of(
      2026,
      sessions: [
        _s(DateTime(2025, 12, 31, 22), const Duration(hours: 1)),
        _s(DateTime(2026, 1, 1, 21), const Duration(minutes: 30)),
        _s(DateTime(2026, 1, 2, 21), const Duration(minutes: 30), book: 'b'),
        _s(DateTime(2026, 5, 2, 9), const Duration(hours: 2)),
      ],
      shelf: [
        _done('a', DateTime(2026, 5, 2)),
        _done('b', DateTime(2025, 11, 1)),
        _done('c', DateTime(2026, 6, 1), percent: 0.3),
      ],
      paper: [_paper('p', DateTime(2026, 2, 14))],
    );
    expect(r.totalMs, const Duration(hours: 3).inMilliseconds);
    expect(r.days, 3);
    expect(r.longestStreak, 2);
    expect(r.booksRead, 2);
    expect(r.finished.map((b) => b.id), ['p', 'a'], reason: 'b 是去年读完的，c 没读完');
    expect(r.finishedIn(2).single.paper, isNotNull);
    expect(r.bestMonth, 5);
    expect(r.monthMs[0], const Duration(hours: 1).inMilliseconds);
    expect(r.favorite, DayPeriod.morning);
    expect(r.chars, greaterThan(0));
  });

  test('能生成报告的年份：有记录或读完书的年份加上今年，新的在前', () {
    expect(
      reportYears(
        sessions: [_s(DateTime(2024, 3, 1), const Duration(minutes: 5))],
        shelf: [_done('a', DateTime(2025, 5, 2))],
        paper: const [],
        now: DateTime(2026, 12, 12),
      ),
      [2026, 2025, 2024],
    );
  });
}
