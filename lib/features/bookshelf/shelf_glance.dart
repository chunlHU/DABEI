import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../stats/reading_goal.dart';
import '../stats/reading_stats.dart';

// 平板横屏时书架第一排右边的两张小卡：今天读了多久（对着每天的目标）、连续读了几天。
// 和在读区一个样子（淡淡的底色、左上角小标题），一眼看完，不用进统计页。

/// 小卡的外框：和在读区一样的底色、圆角、底边
class _GlanceBox extends StatelessWidget {
  const _GlanceBox({required this.title, required this.child, this.onTap});

  final String title;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.accentWash.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.hairline, width: 1.5)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.5,
                    color: p.accent,
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 今天读了多久：一圈进度（对着每天的目标），读够了圈满、写"已完成"。点一下改目标
class TodayGoalCard extends ConsumerWidget {
  const TodayGoalCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final goal = ref.watch(readingGoalProvider);
    final todayMs = ref.watch(readingSummaryProvider).value?.todayMs ?? 0;
    final minutes = todayMs ~/ 60000;
    final done = minutes >= goal;
    final ratio = (todayMs / (goal * 60000)).clamp(0.0, 1.0);
    return _GlanceBox(
      title: S.glanceToday,
      onTap: () => unawaited(_pickGoal(context, ref, goal)),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 64,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: ratio,
                  strokeWidth: 6,
                  strokeCap: StrokeCap.round,
                  backgroundColor: p.hairline,
                  color: p.accent,
                ),
                Center(
                  child: done
                      ? Icon(Icons.check_rounded, color: p.accent, size: 28)
                      : Text(
                          '${(ratio * 100).floor()}%',
                          style: TextStyle(
                            fontSize: 13,
                            color: p.ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$minutes',
                          style: TextStyle(
                            fontFamily: context.titleFont,
                            fontSize: 26,
                            color: p.ink,
                          ),
                        ),
                        TextSpan(
                          text: ' ${S.glanceMinutes}',
                          style: TextStyle(fontSize: 12, color: p.inkSoft),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  done ? S.glanceGoalDone : S.glanceGoal(goal),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: done ? p.accent : p.inkFaint,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickGoal(BuildContext context, WidgetRef ref, int now) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(S.glanceGoalTitle),
        children: [
          for (final m in ReadingGoalController.choices)
            ListTile(
              title: Text(S.glanceGoal(m)),
              trailing: m == now
                  ? Icon(Icons.check_rounded, color: context.palette.accent)
                  : null,
              onTap: () => Navigator.of(context).pop(m),
            ),
        ],
      ),
    );
    if (picked != null) {
      await ref.read(readingGoalProvider.notifier).set(picked);
    }
  }
}

/// 连续读了几天，下面一排最近 7 天（读了的点实心，今天的点带圈）
class StreakCard extends ConsumerWidget {
  const StreakCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final daily =
        ref.watch(readingSummaryProvider).value?.daily ??
        const <DateTime, int>{};
    final now = DateTime.now();
    final streak = readingStreak(daily, now);
    final week = recentDays(daily, now);
    return _GlanceBox(
      title: S.glanceStreak,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${streak.current}',
                    style: TextStyle(
                      fontFamily: context.titleFont,
                      fontSize: 26,
                      color: p.ink,
                    ),
                  ),
                  TextSpan(
                    text: ' ${S.glanceDays}',
                    style: TextStyle(fontSize: 12, color: p.inkSoft),
                  ),
                  if (streak.longest > streak.current)
                    TextSpan(
                      text: '   ${S.glanceLongest(streak.longest)}',
                      style: TextStyle(fontSize: 11, color: p.inkFaint),
                    ),
                ],
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, c) {
              final d = min(16.0, (c.maxWidth - 6 * 4) / 7);
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final (i, read) in week.indexed)
                    Container(
                      width: d,
                      height: d,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: read ? p.accent : p.hairline,
                        border: i == week.length - 1
                            ? Border.all(color: p.accent, width: 1.5)
                            : null,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
