import 'dart:convert';

import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/stats/reading_stats.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  group('阅读计时', () {
    late DateTime now;
    late List<(int, int, bool, double)> saved;
    late double? percent;
    late ReadingTimer t;

    setUp(() {
      now = DateTime(2026, 11, 18, 21);
      saved = [];
      percent = null;
      t = ReadingTimer(
        (s, ms, l, d) async => saved.add((s, ms, l, d)),
        now: () => now,
        percent: () => percent,
      );
    });

    void pass(Duration d) => now = now.add(d);

    test('一直在翻页：从打开到离开都算', () {
      t.start();
      for (var i = 0; i < 10; i++) {
        pass(const Duration(minutes: 1));
        t.touch();
      }
      pass(const Duration(seconds: 30));
      t.stop();
      expect(
        saved.single.$2,
        const Duration(minutes: 10, seconds: 30).inMilliseconds,
      );
    });

    test('5 分钟没操作：算到最后一次操作，下次操作重新开始', () {
      t.start();
      pass(const Duration(minutes: 2));
      t.touch();
      pass(const Duration(minutes: 20)); // 走开了
      t.touch();
      pass(const Duration(minutes: 3));
      t.stop();
      expect(
        [for (final s in saved) s.$2],
        [
          const Duration(minutes: 2).inMilliseconds,
          const Duration(minutes: 3).inMilliseconds,
        ],
      );
    });

    test('离开时已经很久没操作：只算到最后一次操作', () {
      t.start();
      pass(const Duration(minutes: 4));
      t.touch();
      pass(const Duration(minutes: 30));
      t.stop();
      expect(saved.single.$2, const Duration(minutes: 4).inMilliseconds);
    });

    test('听书时一直计时（没操作也算），单独记一段', () {
      t.start();
      pass(const Duration(minutes: 1));
      t.setListening(true);
      pass(const Duration(minutes: 40));
      t.setListening(false);
      pass(const Duration(minutes: 1));
      t.stop();
      expect(
        [for (final s in saved) (s.$2 ~/ 60000, s.$3)],
        [(1, false), (40, true), (1, false)],
      );
    });

    test('退到后台（stop）之后不再计时', () {
      t.start();
      pass(const Duration(minutes: 1));
      t.stop();
      pass(const Duration(minutes: 10));
      t.stop();
      expect(saved.length, 1);
      expect(t.running, isFalse);
    });

    test('记下往前读了多少进度：往回翻不算，翻回来读到原处也不重复算', () {
      percent = 0.10;
      t.start();
      pass(const Duration(minutes: 1));
      percent = 0.12;
      t.touch();
      pass(const Duration(minutes: 1));
      percent = 0.05; // 往回翻
      t.touch();
      pass(const Duration(minutes: 1));
      percent = 0.12; // 又翻回来
      t.touch();
      pass(const Duration(minutes: 1));
      percent = 0.15;
      t.touch();
      t.stop();
      expect(saved.single.$4, closeTo(0.05, 1e-9));
    });

    test('分成几段时，每段记自己往前读的进度', () {
      percent = 0.2;
      t.start();
      pass(const Duration(minutes: 2));
      percent = 0.25;
      t.touch();
      pass(const Duration(minutes: 30)); // 走开了
      percent = 0.25;
      t.touch();
      pass(const Duration(minutes: 2));
      percent = 0.3;
      t.stop();
      expect(
        [for (final s in saved) s.$4],
        [closeTo(0.05, 1e-9), closeTo(0.05, 1e-9)],
      );
    });

    test('一开始还不知道进度：从第一次知道进度时算起', () {
      t.start();
      pass(const Duration(minutes: 1));
      percent = 0.4;
      t.touch();
      pass(const Duration(minutes: 1));
      percent = 0.42;
      t.stop();
      expect(saved.single.$4, closeTo(0.02, 1e-9));
    });
  });

  group('统计', () {
    ReadingSession s(
      String book,
      DateTime at,
      int minutes, {
      bool listen = false,
      double delta = 0,
    }) => ReadingSession(
      id: '0',
      bookId: book,
      startedAt: at.millisecondsSinceEpoch,
      durationMs: minutes * 60000,
      listening: listen,
      progressDelta: delta,
    );

    test('时长、天数、本数、每本书；字数按进度 × 全书字数', () {
      final now = DateTime(2026, 11, 18, 22);
      final sum = ReadingSummary.of(
        [
          s('a', DateTime(2026, 11, 18, 21), 30, delta: 0.05),
          s('a', DateTime(2026, 11, 18, 7), 10, listen: true, delta: 0.01),
          s('b', DateTime(2026, 11, 15, 21, 30), 20, delta: 0.1),
          s('b', DateTime(2026, 10, 1, 13), 60, delta: 0.2),
        ],
        now,
        charsOf: (id) => id == 'a' ? 400000 : 100000,
      );
      expect(sum.todayMs, 40 * 60000);
      expect(sum.weekMs, 60 * 60000);
      expect(sum.totalMs, 120 * 60000);
      expect(sum.listenMs, 10 * 60000);
      expect(sum.days, 3);
      expect(sum.books, 2);
      expect(sum.firstDay, DateTime(2026, 10, 1));
      // a：0.05 × 40 万 = 2 万（看）+ 0.01 × 40 万 = 4000（听）；b：1 万 + 2 万
      expect(sum.chars, 20000 + 4000 + 10000 + 20000);
      expect(
        [for (final r in sum.perBook) (r.bookId, r.ms, r.chars)],
        [('b', 80 * 60000, 30000), ('a', 40 * 60000, 24000)],
      );
      // 速度只算看书的：5 万字 / 110 分钟
      expect(sum.charsPerHour, (50000 / (110 / 60)).round());
    });

    test('翻目录跳到后面不算读了那么多：每分钟最多算 2000 字', () {
      final sum = ReadingSummary.of(
        [s('a', DateTime(2026, 11, 18, 21), 2, delta: 0.5)],
        DateTime(2026, 11, 18, 22),
        charsOf: (_) => 1000000,
      );
      expect(sum.chars, 4000);
    });

    test('看书不到 10 分钟时不算速度', () {
      final sum = ReadingSummary.of(
        [s('a', DateTime(2026, 11, 18, 21), 8, delta: 0.01)],
        DateTime(2026, 11, 18, 22),
        charsOf: (_) => 100000,
      );
      expect(sum.charsPerHour, isNull);
    });

    ShelfItem book(String id, double? pct, DateTime opened) => ShelfItem(
      book: Book(
        id: id,
        fingerprint: 'fp-$id',
        format: 'txt',
        title: id,
        fileSize: 1000,
        tags: jsonEncode(const <String>[]),
        addedAt: DateTime(2026, 1, 1).millisecondsSinceEpoch,
        lastReadAt: opened.millisecondsSinceEpoch,
        updatedAt: 1,
      ),
      percent: pct,
      coverFile: null,
      missingFile: false,
    );

    test('读完的书：进度 98% 以上，按读完的先后排', () {
      final list = finishedBooks([
        book('a', 0.99, DateTime(2026, 11, 10)),
        book('b', 0.5, DateTime(2026, 11, 11)),
        book('c', 1, DateTime(2026, 11, 1)),
        book('d', null, DateTime(2026, 11, 1)),
      ]);
      expect([for (final i in list) i.book.id], ['c', 'a']);
    });

    test('平均每周、每月读完几本', () {
      final now = DateTime(2026, 11, 28);
      final finished = [
        book('a', 1, DateTime(2026, 11, 10)),
        book('b', 1, DateTime(2026, 11, 20)),
      ];
      // 从 11 月 1 日起 28 天 = 4 周
      final r = finishRate(finished, DateTime(2026, 11, 1), now);
      expect(r.perWeek, closeTo(0.5, 1e-9));
      expect(r.perMonth, closeTo(2, 1e-9)); // 不满一个月按一个月算
      expect(finishRate(const [], null, now).perWeek, 0);
    });

    test('时长的写法', () {
      expect(formatReadingTime(0), '0 分钟');
      expect(formatReadingTime(20000), '不到 1 分钟');
      expect(formatReadingTime(25 * 60000), '25 分钟');
      expect(formatReadingTime(120 * 60000), '2 小时');
      expect(formatReadingTime(192 * 60000), '3 小时 12 分钟');
    });

    test('存进数据库：不到 5 秒的不记；进度变化也存下来', () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final repo = ReadingStatsRepository(db);
      await repo.add('a', startedAt: 1, durationMs: 3000);
      await repo.add(
        'a',
        startedAt: 2,
        durationMs: 60000,
        listening: true,
        progressDelta: 0.03,
      );
      final all = await repo.watchAll().first;
      expect(all.single.durationMs, 60000);
      expect(all.single.listening, isTrue);
      expect(all.single.progressDelta, closeTo(0.03, 1e-9));
    });
  });
}
