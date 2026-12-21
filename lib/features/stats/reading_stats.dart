import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/strings.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../bookshelf/shelf_grouping.dart';

/// 阅读记录与统计。只存本机。
///
/// 计时口径：阅读页开着并且在前台才计时；5 分钟没翻页、没点屏幕就暂停；
/// 听书时一直计时（锁屏听书也算）。
class ReadingStatsRepository {
  ReadingStatsRepository(this.db);

  final AppDatabase db;

  Future<void> add(
    String bookId, {
    required int startedAt,
    required int durationMs,
    bool listening = false,
    double progressDelta = 0,
  }) async {
    if (durationMs < 5000) return; // 不到 5 秒的不记
    await db
        .into(db.readingSessions)
        .insert(
          ReadingSessionsCompanion.insert(
            bookId: bookId,
            startedAt: startedAt,
            durationMs: durationMs,
            listening: Value(listening),
            progressDelta: Value(progressDelta.clamp(0, 1)),
          ),
        );
  }

  /// 一本书一共读了多久（毫秒）
  Stream<int> watchBookMs(String bookId) {
    final sum = db.readingSessions.durationMs.sum();
    final q = db.selectOnly(db.readingSessions)
      ..addColumns([sum])
      ..where(db.readingSessions.bookId.equals(bookId));
    return q.watchSingle().map((r) => r.read(sum) ?? 0);
  }

  Stream<List<ReadingSession>> watchAll() => (db.select(
    db.readingSessions,
  )..orderBy([(s) => OrderingTerm.asc(s.startedAt)])).watch();
}

final readingStatsRepositoryProvider = Provider<ReadingStatsRepository>(
  (ref) => ReadingStatsRepository(ref.watch(appDatabaseProvider)),
);

/// 一本书一共读了多久（毫秒，实时更新；这一次还在计的时间不算，见 [ReadingTimer.pendingMs]）
final bookReadingMsProvider = StreamProvider.family<int, String>(
  (ref, bookId) =>
      ref.watch(readingStatsRepositoryProvider).watchBookMs(bookId),
);

/// 阅读记录（实时更新）
final readingSessionsProvider = StreamProvider<List<ReadingSession>>(
  (ref) => ref.watch(readingStatsRepositoryProvider).watchAll(),
);

/// 阅读统计（实时更新）：字数按书架上每本书的估算字数算。
/// 隐藏书单里的书也算（总时长、字数照算，只是不列出书名）
final readingSummaryProvider = Provider<AsyncValue<ReadingSummary>>((ref) {
  final sessions = ref.watch(readingSessionsProvider);
  final shelf = ref.watch(allShelfProvider).value ?? const <ShelfItem>[];
  final chars = {for (final i in shelf) i.book.id: estimateChars(i.book)};
  return sessions.whenData(
    (list) => ReadingSummary.of(
      list,
      DateTime.now(),
      charsOf: (id) => chars[id] ?? 0,
    ),
  );
});

/// 时长写成"3 小时 12 分钟""25 分钟""不到 1 分钟"
String formatReadingTime(int ms) {
  final m = ms ~/ 60000;
  if (m < 1) return ms <= 0 ? S.timeMinutes(0) : S.timeUnderMinute;
  if (m < 60) return S.timeMinutes(m);
  final h = m ~/ 60, r = m % 60;
  return r == 0 ? S.timeHours('$h') : S.timeHoursMinutes(h, r);
}

/// 短一点的时长（总览的小格子里用）："25 分钟""3.2 小时"
String formatReadingTimeShort(int ms) {
  final m = ms ~/ 60000;
  if (m < 60) return formatReadingTime(ms);
  final h = m / 60;
  final t = (h * 10).round() / 10;
  return S.timeHours('${h >= 100 || t == t.roundToDouble() ? t.round() : t}');
}

/// "活动"日历里一天的颜色深浅（0 = 没读，1–4 越来越深）：10 分钟、30 分钟、1 小时为界
int activityLevel(int ms) {
  final m = ms / 60000;
  if (ms <= 0) return 0;
  if (m < 10) return 1;
  if (m < 30) return 2;
  if (m < 60) return 3;
  return 4;
}

/// 一本书的阅读情况
class BookReading {
  const BookReading(this.bookId, this.ms, this.chars);

  final String bookId;
  final int ms;

  /// 大约读了多少字
  final int chars;
}

/// 统计结果
class ReadingSummary {
  const ReadingSummary({
    required this.totalMs,
    required this.listenMs,
    required this.todayMs,
    required this.weekMs,
    required this.days,
    required this.books,
    required this.chars,
    required this.charsPerHour,
    required this.perBook,
    required this.firstDay,
    this.daily = const {},
  });

  final int totalMs;

  /// 其中听书的时长
  final int listenMs;
  final int todayMs;

  /// 最近 7 天（含今天）
  final int weekMs;

  /// 读过书的天数
  final int days;

  /// 读过的书（本数）
  final int books;

  /// 大约读了多少字（看的和听的都算）
  final int chars;

  /// 看书（不算听书）每小时大约读多少字；看得太少（不到 10 分钟）时为 null
  final int? charsPerHour;

  /// 每本书（时长多到少）
  final List<BookReading> perBook;

  /// 第一次有阅读记录的那天
  final DateTime? firstDay;

  /// 每天读了多久（键是那天的 0 点，本地时间；"活动"日历用）
  final Map<DateTime, int> daily;

  /// 一分钟最多算多少字（翻目录跳到后面不算读了那么多）
  static const maxCharsPerMinute = 2000;

  /// [charsOf] 给出一本书的总字数（估算）。
  static ReadingSummary of(
    List<ReadingSession> sessions,
    DateTime now, {
    int Function(String bookId)? charsOf,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    int dayIndex(DateTime d) =>
        today.difference(DateTime(d.year, d.month, d.day)).inDays;
    var total = 0, todayMs = 0, week = 0, listen = 0;
    var chars = 0, readChars = 0, readMs = 0;
    final perMs = <String, int>{};
    final perChars = <String, int>{};
    final days = <String>{};
    final daily = <DateTime, int>{};
    DateTime? first;
    for (final s in sessions) {
      final t = DateTime.fromMillisecondsSinceEpoch(s.startedAt);
      final ms = s.durationMs;
      total += ms;
      if (s.listening) listen += ms;
      final ago = dayIndex(t);
      if (ago == 0) todayMs += ms;
      if (ago >= 0 && ago < 7) week += ms;
      perMs[s.bookId] = (perMs[s.bookId] ?? 0) + ms;
      days.add('${t.year}-${t.month}-${t.day}');
      final day = DateTime(t.year, t.month, t.day);
      daily[day] = (daily[day] ?? 0) + ms;
      if (first == null || day.isBefore(first)) first = day;
      final cap = ms / 60000 * maxCharsPerMinute;
      final c = (s.progressDelta * (charsOf?.call(s.bookId) ?? 0))
          .clamp(0, cap)
          .round();
      chars += c;
      perChars[s.bookId] = (perChars[s.bookId] ?? 0) + c;
      if (!s.listening) {
        readChars += c;
        readMs += ms;
      }
    }
    final ranked = [
      for (final e in perMs.entries)
        BookReading(e.key, e.value, perChars[e.key] ?? 0),
    ]..sort((a, b) => b.ms.compareTo(a.ms));
    return ReadingSummary(
      totalMs: total,
      listenMs: listen,
      todayMs: todayMs,
      weekMs: week,
      days: days.length,
      books: perMs.length,
      chars: chars,
      charsPerHour: readMs < 10 * 60000 || readChars == 0
          ? null
          : (readChars / (readMs / 3600000)).round(),
      perBook: ranked,
      firstDay: first,
      daily: daily,
    );
  }
}

/// 读完的书（进度 98% 以上），按读完的先后（最后一次打开的时间）排
List<ShelfItem> finishedBooks(List<ShelfItem> shelf) =>
    shelf.where((i) => ReadState.of(i) == ReadState.done).toList()..sort(
      (a, b) => (a.book.lastReadAt ?? a.book.addedAt).compareTo(
        b.book.lastReadAt ?? b.book.addedAt,
      ),
    );

/// 平均每周、每月读完几本：从 [since]（第一次有阅读记录的那天，或最早读完的那本）算到今天，不满一周按一周算
({double perWeek, double perMonth}) finishRate(
  List<ShelfItem> finished,
  DateTime? since,
  DateTime now,
) {
  if (finished.isEmpty) return (perWeek: 0, perMonth: 0);
  var start = since;
  for (final i in finished) {
    final t = DateTime.fromMillisecondsSinceEpoch(
      i.book.lastReadAt ?? i.book.addedAt,
    );
    if (start == null || t.isBefore(start)) start = t;
  }
  final days = max(1, now.difference(start!).inDays + 1);
  final weeks = max(1.0, days / 7);
  final months = max(1.0, days / 30.4);
  return (perWeek: finished.length / weeks, perMonth: finished.length / months);
}

/// 阅读计时：阅读页打开时 [start]，有操作时 [touch]，听书时 [setListening]，退到后台 / 离开时 [stop]。
/// 5 分钟没有操作（又不在听书）就停在最后一次操作的时候，下一次操作重新开始计。
///
/// [percent] 给出现在读到全书的百分之几（0–1，还不知道时 null）：每一段记下这一段往前读了多少（往回翻不算），
/// 算阅读字数用。
class ReadingTimer {
  ReadingTimer(
    this._save, {
    DateTime Function()? now,
    this.idle = const Duration(minutes: 5),
    this.percent,
  }) : _now = now ?? DateTime.now;

  final Future<void> Function(
    int startedAt,
    int durationMs,
    bool listening,
    double progressDelta,
  )
  _save;
  final DateTime Function() _now;
  final Duration idle;
  final double? Function()? percent;

  DateTime? _start;
  DateTime? _last;
  bool _listening = false;
  bool _running = false;

  /// 这一段开始时（或上一次读到最远处）的进度；这一段往前读了多少
  double? _from;
  double _gained = 0;

  bool get running => _running;

  /// 这一段已经计了多久、还没存进记录（章末显示"用时"时加上）
  int get pendingMs {
    final s = _start;
    if (!_running || s == null) return 0;
    return max(0, _effectiveEnd().difference(s).inMilliseconds);
  }

  void start() {
    if (_running) return;
    _running = true;
    _start = _last = _now();
    _from = percent?.call();
    _gained = 0;
  }

  /// 翻页、点屏幕
  void touch() {
    if (!_running) return start();
    final now = _now();
    if (!_listening && now.difference(_last!) > idle) {
      // 中间停了很久：前一段算到最后一次操作，从现在重新开始
      _flush(_last!);
      _start = now;
    }
    _last = now;
    _sample();
  }

  /// 记下往前读了多少：往回翻不算，翻回来再往前读到原来的地方也不重复算
  void _sample() {
    final p = percent?.call();
    if (p == null) return;
    final from = _from;
    if (from == null) {
      _from = p;
    } else if (p > from) {
      _gained += p - from;
      _from = p;
    }
  }

  void setListening(bool on) {
    if (on == _listening) return;
    if (_running) {
      _sample();
      _flush(on ? _effectiveEnd() : _now());
      _start = _last = _now();
    }
    _listening = on;
  }

  /// 退到后台、离开阅读页
  void stop() {
    if (!_running) return;
    _sample();
    _flush(_effectiveEnd());
    _running = false;
    _start = _last = null;
  }

  DateTime _effectiveEnd() {
    final now = _now();
    if (_listening) return now;
    final last = _last!;
    return now.difference(last) > idle ? last : now;
  }

  void _flush(DateTime end) {
    final s = _start;
    if (s == null) return;
    final ms = end.difference(s).inMilliseconds;
    if (ms > 0) {
      unawaited(_save(s.millisecondsSinceEpoch, ms, _listening, _gained));
    }
    _gained = 0;
  }
}
