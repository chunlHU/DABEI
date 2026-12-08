import 'package:dabeidushu/features/reader/render/page_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 阅读页里读文件、生成目录、解码图片都是真实的异步 IO：让真实事件循环跑一会儿，再推进界面。
Future<void> waitFor(
  WidgetTester tester,
  Future<bool> Function() done, {
  String? reason,
  int rounds = 200,
}) async {
  for (var i = 0; i < rounds; i++) {
    if (await done()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    // 每次推进一帧的时间：阅读页滑进来的动画走完了才开书
    await tester.pump(const Duration(milliseconds: 16));
  }
  fail(reason ?? '等待超时');
}

/// 当前显示的页（位移为 0 的那个页面槽位）的画笔。覆盖模式下当前页和下一页都在 0，当前页叠在最上面（最后一个）。
PagePainter? currentPainter(WidgetTester tester) {
  PagePainter? found;
  for (final e in find.byType(Transform).evaluate()) {
    final t = e.widget as Transform;
    if (t.key is! ValueKey<String>) continue;
    final v = t.transform.getTranslation();
    // 平移 / 覆盖看水平位移，上下滚动看竖直位移
    if (v.x.abs() > 0.5 || v.y.abs() > 0.5) continue;
    final paint = find.descendant(
      of: find.byWidget(t),
      matching: find.byType(CustomPaint),
    );
    final painter = tester.widget<CustomPaint>(paint.first).painter;
    if (painter is PagePainter) found = painter;
  }
  return found;
}

/// 屏幕上的三个点击区域
({Offset left, Offset middle, Offset right}) tapZones(
  WidgetTester tester,
  Finder reader,
) {
  final size = tester.getSize(reader);
  return (
    left: Offset(size.width * 0.15, size.height / 2),
    middle: Offset(size.width / 2, size.height / 2),
    right: Offset(size.width * 0.85, size.height / 2),
  );
}
