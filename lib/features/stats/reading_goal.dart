import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// 每天读多久的目标（分钟）。只存本机（不同步：手机上和平板上读书的习惯可能不一样）。
class ReadingGoalController extends Notifier<int> {
  static const key = 'reading.goalMinutes';

  /// 可以选的几档
  static const choices = [10, 15, 20, 30, 45, 60, 90, 120];
  static const fallback = 30;

  @override
  int build() {
    unawaited(_load());
    return fallback;
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    final m = int.tryParse(raw ?? '');
    if (m == null || !ref.mounted || !choices.contains(m)) return;
    state = m;
  }

  Future<void> set(int minutes) async {
    if (!choices.contains(minutes)) return;
    state = minutes;
    await ref.read(bookRepositoryProvider).setSetting(key, '$minutes');
  }
}

final readingGoalProvider = NotifierProvider<ReadingGoalController, int>(
  ReadingGoalController.new,
);

/// 一天至少读多久才算这天读了（打开看一眼不算）
const streakMinMs = 60000;

/// 连续读了几天：[current] 到今天为止（今天还没读时从昨天往前数，今天读了接上），[longest] 最长的一次。
/// [daily] 是每天读了多久（键是那天的 0 点，见 ReadingSummary.daily）；读了不到 [minMs] 的那天不算
({int current, int longest}) readingStreak(
  Map<DateTime, int> daily,
  DateTime now, {
  int minMs = streakMinMs,
}) {
  final days = <DateTime>{
    for (final e in daily.entries)
      if (e.value >= minMs) DateTime(e.key.year, e.key.month, e.key.day),
  };
  // 按日历往前数（用年月日加减，不用 24 小时：夏令时那天不是 24 小时）
  DateTime back(DateTime d, int n) => DateTime(d.year, d.month, d.day - n);
  final today = DateTime(now.year, now.month, now.day);
  final start = days.contains(today) ? today : back(today, 1);
  var current = 0;
  while (days.contains(back(start, current))) {
    current++;
  }
  var longest = 0;
  for (final d in days) {
    // 只从一段的第一天开始数
    if (days.contains(back(d, 1))) continue;
    var n = 1;
    while (days.contains(DateTime(d.year, d.month, d.day + n))) {
      n++;
    }
    if (n > longest) longest = n;
  }
  return (current: current, longest: longest);
}

/// 最近 [n] 天（从早到晚，最后一天是今天）每天读没读
List<bool> recentDays(Map<DateTime, int> daily, DateTime now, {int n = 7}) {
  final today = DateTime(now.year, now.month, now.day);
  return [
    for (var i = n - 1; i >= 0; i--)
      (daily[DateTime(today.year, today.month, today.day - i)] ?? 0) >=
          streakMinMs,
  ];
}
