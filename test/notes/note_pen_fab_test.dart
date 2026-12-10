import 'package:dabeidushu/features/notes/note_pen_fab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('平板随笔记小圆按钮：点一下开始选文字；拖到左边松手贴左边并记下位置；不挡书页的点击', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var taps = 0, pageTaps = 0;
    (bool, double)? moved;
    var left = false;
    var y = 0.85;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => pageTaps++,
                ),
              ),
              Positioned.fill(
                child: NotePenLayer(
                  onTap: () => taps++,
                  left: left,
                  y: y,
                  onMoved: (l, v) => setState(() {
                    moved = (l, v);
                    left = l;
                    y = v;
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final pen = find.byIcon(Icons.edit_outlined);
    final start = tester.getCenter(pen);
    expect(start.dx, greaterThan(1100), reason: '默认在右边');
    expect(start.dy, greaterThan(500), reason: '默认在下部');
    await tester.tap(pen);
    expect(taps, 1);
    await tester.tapAt(const Offset(600, 400));
    expect(pageTaps, 1, reason: '按钮以外的地方点得到书页');

    await tester.drag(pen, const Offset(-900, -300));
    await tester.pumpAndSettle();
    expect(moved!.$1, isTrue);
    expect(moved!.$2, lessThan(0.85));
    final end = tester.getCenter(pen);
    expect(end.dx, lessThan(100), reason: '松手贴到左边');
    expect(taps, 1, reason: '拖动不算点');
  });
}
