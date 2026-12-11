import 'package:dabeidushu/features/pdf/pdf_board.dart';
import 'package:dabeidushu/features/pdf/pdf_ink.dart';
import 'package:dabeidushu/features/pdf/pdf_note_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 白板：没用过手写笔时手指的用法、往下滑、自动存
void main() {
  setUp(resetBoardStylus);

  testWidgets('没用过手写笔：一根手指写字，两根手指上下滑；停笔一会儿自动存', (tester) async {
    final saved = <List<InkStroke>>[];
    // 已经写到很下面（白板坐标 3 个宽度那么深）：可以往下滑
    const old = InkStroke(
      Color(0xFF222222),
      0.007,
      [Offset(0.2, 0.2), Offset(0.5, 3)],
      [0.5, 0.5],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 600,
            child: PdfBoard(
              load: () async => const BoardInk(
                markId: 'm',
                noteId: 'n',
                strokes: [old],
                updatedAt: 0,
              ),
              save: (s) async => saved.add(s),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final state = tester.state<PdfBoardState>(find.byType(PdfBoard));
    expect(state.strokes, [old]);
    final r = tester.getRect(find.byType(PdfBoard));
    final at = Offset(r.left + 200, r.top + 200);

    // 一根手指：写一笔（越写越快，笔压越来越小）
    final g = await tester.startGesture(at);
    for (var i = 1; i <= 8; i++) {
      await g.moveBy(
        Offset(i * 3.0, 0),
        timeStamp: Duration(milliseconds: 16 * i),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump();
    expect(state.strokes, hasLength(2));
    final q = state.strokes.last.pressures!;
    expect(q.last, lessThan(q.first));
    expect(state.scrollOffset, 0);

    // 两根手指一起往上推：往下滑，不写字
    final a = await tester.startGesture(at);
    final b = await tester.startGesture(at + const Offset(60, 0));
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(0, -40));
      await b.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(state.strokes, hasLength(2));
    expect(state.scrollOffset, greaterThan(150));

    // 滑下去以后写的字记在白板更下面的位置
    final c = await tester.startGesture(at);
    await c.moveBy(const Offset(30, 0));
    await c.up();
    await tester.pump();
    expect(
      state.strokes.last.points.first.dy,
      closeTo((200 + state.scrollOffset) / (400 - 44), 0.05),
    );

    expect(saved, isEmpty);
    await tester.pump(PdfBoard.saveDelay);
    expect(saved.single, hasLength(3));
  });
}
