import 'package:dabeidushu/features/stats/reading_goal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 3, 10, 21, 30);
  DateTime day(int d) => DateTime(2026, 3, d);
  const read = 20 * 60000;

  group('连续阅读', () {
    test('今天读了：从今天往前数', () {
      final s = readingStreak({day(10): read, day(9): read, day(8): read}, now);
      expect(s.current, 3);
      expect(s.longest, 3);
    });

    test('今天还没读：从昨天往前数，不算断', () {
      final s = readingStreak({day(9): read, day(8): read}, now);
      expect(s.current, 2);
    });

    test('昨天也没读：断了，归零；最长的那次还记着', () {
      final s = readingStreak({
        day(8): read,
        day(1): read,
        day(2): read,
        day(3): read,
        day(4): read,
      }, now);
      expect(s.current, 0);
      expect(s.longest, 4);
    });

    test('只读了不到一分钟的那天不算', () {
      final s = readingStreak({
        day(10): read,
        day(9): 30000,
        day(8): read,
      }, now);
      expect(s.current, 1);
    });

    test('跨月也接得上', () {
      final s = readingStreak({
        DateTime(2026, 3, 1): read,
        DateTime(2026, 2, 28): read,
        DateTime(2026, 2, 27): read,
      }, DateTime(2026, 3, 1, 8));
      expect(s.current, 3);
    });

    test('没有记录', () {
      final s = readingStreak({}, now);
      expect((s.current, s.longest), (0, 0));
    });
  });

  test('最近 7 天：最后一个是今天', () {
    expect(recentDays({day(10): read, day(4): read, day(3): read}, now), [
      true,
      false,
      false,
      false,
      false,
      false,
      true,
    ]);
  });
}
