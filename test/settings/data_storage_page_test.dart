import 'package:dabeidushu/app/strings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

// 我的 → 数据与存储
void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  /// 统计空间在后台 isolate 里算：给它一点真实时间
  Future<void> settleReal(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('我的页面有"数据与存储"；里面分开显示各类占用，有导出、备份、恢复', (tester) async {
    await tester.runAsync(() => app.addBook('b1', '青石镇旧事'));
    await app.pump(tester);
    final nav = find.byType(NavigationBar);
    await tester.tap(find.descendant(of: nav, matching: find.text(S.tabMe)));
    await tester.pumpAndSettle();
    await settleReal(tester);
    expect(find.text(S.meDataStorage), findsOneWidget);

    await tester.tap(find.text(S.meDataStorage));
    await tester.pumpAndSettle();
    await settleReal(tester);
    for (final t in [
      S.dataBooks,
      S.dataDatabase,
      S.dataVoice,
      S.dataImages,
      S.dataTotal,
      S.dataWhere,
      S.dataExportNotes,
      S.dataBackup,
      S.dataRestore,
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.textContaining(S.dataBooksCount(1)), findsOneWidget);

    // 还没有笔记
    await tester.tap(find.text(S.dataExportNotes));
    await settleReal(tester);
    expect(find.text(S.dataNoNotes), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // 电脑上测试时不是安卓：备份存不了、恢复不支持，给出提示，不出错
    await tester.tap(find.text(S.dataBackup));
    await settleReal(tester);
    expect(find.text(S.shareUnsupported), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.dataRestore));
    await settleReal(tester);
    expect(find.text(S.restoreUnsupported), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await app.unmount(tester);
  });
}
