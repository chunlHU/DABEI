import 'dart:async';

import 'package:dabeidushu/app/router.dart';
import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/stats/finished_views.dart';
import 'package:dabeidushu/features/stats/reading_stats.dart';
import 'package:dabeidushu/features/stats/year_report_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());
  tearDown(() => app.close());

  testWidgets('阅读统计：我的藏书、卡片看法、阅读习惯；右上角生成年度报告，两种样式', (tester) async {
    await tester.runAsync(() async {
      await app.addBook('a', '青石镇旧事', percent: 1);
      await app.addBook('b', '云岚山记', percent: 0.2);
      final now = DateTime.now();
      await ReadingStatsRepository(app.db).add(
        'a',
        startedAt: DateTime(
          now.year,
          now.month,
          now.day,
          21,
        ).millisecondsSinceEpoch,
        durationMs: 40 * 60000,
        progressDelta: 0.3,
      );
    });
    await app.pump(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    unawaited(container.read(routerProvider).push(AppRoutes.stats));
    await tester.pumpAndSettle();

    expect(find.text(S.statsFinishedTitle), findsOneWidget);
    expect(
      find.textContaining(S.statsShelfLead),
      findsNothing,
      reason: '我的藏书默认折叠',
    );
    await tester.tap(find.text(S.statsFinishedTitle));
    await tester.pumpAndSettle();
    expect(find.textContaining(S.statsShelfLead), findsOneWidget);
    expect(find.textContaining('万'), findsNothing, reason: '我的藏书只写本数，不写总字数');
    await tester.tap(find.byTooltip(S.finishedViewNames.last));
    await tester.pumpAndSettle();
    expect(find.byType(FinishedCards), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(S.statsHabits),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(S.habitLine(S.periodNames[3])), findsOneWidget);
    expect(find.text(S.periodNames[0]), findsOneWidget);
    expect(find.textContaining('0–6'), findsNothing, reason: '时段不写钟点');

    await tester.tap(find.byTooltip(S.reportTitle));
    await tester.pumpAndSettle();
    expect(find.byType(ReportWall), findsOneWidget);
    // 思源宋体没下载：顶上提示下载，报告先用系统字体
    expect(
      find.textContaining(S.reportFontHint('').split('（').first),
      findsOneWidget,
    );
    expect(
      find
          .descendant(
            of: find.byType(ReportWall),
            matching: find.byType(Transform),
          )
          .evaluate()
          .where((e) {
            final t = (e.widget as Transform).transform;
            return t.getRotation().entry(0, 1) != 0;
          }),
      isEmpty,
      reason: '印章端正，不歪',
    );
    await tester.tap(find.text(S.reportStyleNames[1]));
    await tester.pumpAndSettle();
    expect(find.byType(ReportCalendar), findsOneWidget);
    expect(find.text(S.reportPersonas[3]), findsOneWidget);
    // 一个月一行：十二个月从上到下排
    final months = [
      for (var m = 1; m <= 12; m++)
        tester.getTopLeft(find.byKey(ValueKey('report-month-$m'))),
    ];
    for (var m = 1; m < 12; m++) {
      expect(months[m].dy, greaterThan(months[m - 1].dy));
      expect(months[m].dx, months[0].dx);
    }
    await app.unmount(tester);
  });
}
