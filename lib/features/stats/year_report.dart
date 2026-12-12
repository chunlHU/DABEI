import 'dart:math';

import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../bookshelf/shelf_grouping.dart';
import 'reading_habits.dart';
import 'reading_stats.dart';

/// 年度报告里的一本读完的书：大备里读完的（[item]）或者纸质书（[paper]）
class ReportBook {
  const ReportBook({
    required this.id,
    required this.title,
    required this.finishedAt,
    this.author,
    this.item,
    this.paper,
  });

  final String id;
  final String title;
  final String? author;
  final DateTime finishedAt;
  final ShelfItem? item;
  final PaperBook? paper;
}

/// 一年的阅读：时长、天数、连续读了几天、字数、读完的书、四个时段、每个月。
/// 只用本机的阅读记录，不联网。
class YearReport {
  const YearReport({
    required this.year,
    required this.totalMs,
    required this.days,
    required this.longestStreak,
    required this.chars,
    required this.booksRead,
    required this.finished,
    required this.periods,
    required this.monthMs,
  });

  final int year;
  final int totalMs;

  /// 读过书的天数
  final int days;

  /// 最长连着读了几天
  final int longestStreak;

  /// 大约读了多少字
  final int chars;

  /// 这一年翻开读过的书（本数）
  final int booksRead;

  /// 这一年读完的书（大备里的和纸质书），按读完的先后
  final List<ReportBook> finished;

  /// 四个时段各读了多久（见 [DayPeriod]）
  final List<int> periods;

  /// 每个月读了多久（12 个，1 月在前）
  final List<int> monthMs;

  DayPeriod? get favorite => favoritePeriod(periods);

  /// 读得最久的月份（1–12）；一点也没读时为 null
  int? get bestMonth {
    var best = -1;
    for (var m = 0; m < 12; m++) {
      if (monthMs[m] > 0 && (best < 0 || monthMs[m] > monthMs[best])) best = m;
    }
    return best < 0 ? null : best + 1;
  }

  /// 某个月（1–12）读完的书
  List<ReportBook> finishedIn(int month) => [
    for (final b in finished)
      if (b.finishedAt.month == month) b,
  ];

  bool get isEmpty => totalMs == 0 && finished.isEmpty;

  static YearReport of(
    int year, {
    required List<ReadingSession> sessions,
    required List<ShelfItem> shelf,
    required List<PaperBook> paper,
  }) {
    bool inYear(DateTime t) => t.year == year;
    final chars = {for (final i in shelf) i.book.id: estimateChars(i.book)};
    var total = 0, charSum = 0;
    final days = <DateTime>{};
    final books = <String>{};
    final months = List<int>.filled(12, 0);
    for (final s in sessions) {
      final t = DateTime.fromMillisecondsSinceEpoch(s.startedAt);
      if (!inYear(t)) continue;
      total += s.durationMs;
      days.add(DateTime(t.year, t.month, t.day));
      books.add(s.bookId);
      months[t.month - 1] += s.durationMs;
      // 和统计页一样：一分钟最多算这么多字（翻目录跳到后面不算读了那么多）
      final cap = s.durationMs / 60000 * ReadingSummary.maxCharsPerMinute;
      charSum += (s.progressDelta * (chars[s.bookId] ?? 0))
          .clamp(0, cap)
          .round();
    }
    final finished = <ReportBook>[
      for (final i in finishedBooks(shelf))
        if (DateTime.fromMillisecondsSinceEpoch(
              i.book.lastReadAt ?? i.book.addedAt,
            )
            case final at when inYear(at))
          ReportBook(
            id: i.book.id,
            title: i.book.title,
            author: i.book.author,
            finishedAt: at,
            item: i,
          ),
      for (final b in paper)
        if (DateTime.fromMillisecondsSinceEpoch(b.finishedAt) case final at
            when inYear(at))
          ReportBook(
            id: b.id,
            title: b.title,
            author: b.author,
            finishedAt: at,
            paper: b,
          ),
    ]..sort((a, b) => a.finishedAt.compareTo(b.finishedAt));
    return YearReport(
      year: year,
      totalMs: total,
      days: days.length,
      longestStreak: longestStreakOf(days),
      chars: charSum,
      booksRead: books.length,
      finished: finished,
      periods: periodTotals(sessions, where: inYear),
      monthMs: months,
    );
  }
}

/// 最长连着读了几天（[days] 是读过书的那些天的 0 点）
int longestStreakOf(Set<DateTime> days) {
  final sorted = days.toList()..sort();
  var best = 0, run = 0;
  DateTime? prev;
  for (final d in sorted) {
    // 按日历算隔了几天（夏令时那天 24 小时不一定正好一天）
    final next = prev == null
        ? null
        : DateTime(prev.year, prev.month, prev.day + 1);
    run = next != null && d == next ? run + 1 : 1;
    best = max(best, run);
    prev = d;
  }
  return best;
}

/// 可以生成报告的年份：有阅读记录或读完了书的年份，加上今年；新的在前
List<int> reportYears({
  required List<ReadingSession> sessions,
  required List<ShelfItem> shelf,
  required List<PaperBook> paper,
  required DateTime now,
}) {
  final years = <int>{now.year};
  for (final s in sessions) {
    years.add(DateTime.fromMillisecondsSinceEpoch(s.startedAt).year);
  }
  for (final i in finishedBooks(shelf)) {
    years.add(
      DateTime.fromMillisecondsSinceEpoch(i.book.lastReadAt ?? i.book.addedAt)
          .year,
    );
  }
  for (final b in paper) {
    years.add(DateTime.fromMillisecondsSinceEpoch(b.finishedAt).year);
  }
  return years.toList()..sort((a, b) => b.compareTo(a));
}
