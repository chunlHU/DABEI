import 'package:dabeidushu/app/toast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late int taps;

  Future<BuildContext> pump(WidgetTester tester) async {
    taps = 0;
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              ctx = context;
              return Stack(
                children: [
                  // 盖在提示下面的按钮（铺满整个页面）：提示以外的地方照常能点
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => taps++,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    return ctx;
  }

  testWidgets('显示在顶部，2 秒后自动消失；点页面其他地方照常能点', (tester) async {
    final ctx = await pump(tester);
    var closed = false;
    showToast(ctx, '已复制').then((_) => closed = true).ignore();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('已复制'), findsOneWidget);
    expect(tester.getRect(find.text('已复制')).top, lessThan(100));
    await tester.tapAt(const Offset(200, 500));
    expect(taps, 1);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('已复制'), findsNothing);
    expect(closed, isTrue);
  });

  testWidgets('带"撤销"的也会自动消失（4 秒）；点撤销立即执行并消失', (tester) async {
    final ctx = await pump(tester);
    var undone = 0;
    showToast(ctx, '已摘录到笔记', action: '撤销', onAction: () => undone++).ignore();
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('已摘录到笔记'), findsOneWidget);
    // 点空白处不影响
    await tester.tapAt(const Offset(200, 600));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('已摘录到笔记'), findsNothing, reason: '不点撤销也要自动消失');
    expect(undone, 0);

    showToast(ctx, '已标为广告', action: '撤销', onAction: () => undone++).ignore();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('已标为广告'), findsNothing);
  });

  testWidgets('新的提示替换旧的；hideToast 收起', (tester) async {
    final ctx = await pump(tester);
    showToast(ctx, '第一条').ignore();
    await tester.pump(const Duration(milliseconds: 100));
    showToast(ctx, '第二条').ignore();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('第一条'), findsNothing);
    expect(find.text('第二条'), findsOneWidget);
    hideToast();
    await tester.pumpAndSettle();
    expect(find.text('第二条'), findsNothing);
  });
}
