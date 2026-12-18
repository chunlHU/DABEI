import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/notes/marks.dart';
import 'package:dabeidushu/features/notes/note_select.dart';
import 'package:dabeidushu/features/notes/note_select_popup.dart';
import 'package:dabeidushu/features/reader/reader_host.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late List<String> calls;
  late List<Offset> taps;
  late List<(Offset, Offset)> drags;
  late int selected;

  Future<void> pump(
    WidgetTester tester, {
    bool clear = false,
    bool editing = false,
    double width = 400,
    Rect? bounds = const Rect.fromLTWH(20, 400, 360, 60),
    bool vertical = false,
  }) async {
    calls = [];
    taps = [];
    drags = [];
    selected = 0;
    await tester.binding.setSurfaceSize(Size(width, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Stack(
              children: [
                const Positioned.fill(child: ColoredBox(color: Colors.white)),
                Positioned.fill(
                  child: TextSelectOverlay(
                    selectedChars: selected,
                    selectionBounds: bounds,
                    vertical: vertical,
                    onTap: (p) => setState(() {
                      taps.add(p);
                      selected += 10;
                    }),
                    onDrag: (a, b) => drags.add((a, b)),
                    onDragEnd: () => setState(() {
                      calls.add('dragEnd');
                      selected += 30;
                    }),
                    onPage: (dir) => calls.add('page$dir'),
                    onCancel: () => calls.add('cancel'),
                    cancelRect: const Rect.fromLTWH(158, 760, 84, 24),
                    actions: SelectionActions(
                      onMark: (s, c) => calls.add('${s.name}-${c.name}'),
                      lastMark: (MarkStyle.wave, MarkColor.blue),
                      onTextNote: () => calls.add('text'),
                      onVoiceNote: () => calls.add('voice'),
                      onExcerpt: () => calls.add('excerpt'),
                      onCopy: () => calls.add('copy'),
                      onMarkAd: () => calls.add('ad'),
                      onAsk: () => calls.add('ask'),
                      onTranslate: () => calls.add('translate'),
                      onClear: clear ? () => calls.add('clear') : null,
                      editingMark: editing,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  const all = ['复制', '划线', '写想法', '说一句', '摘录', '问AI', '翻译', '广告'];

  testWidgets('还没选：顶上提示怎么选，底部只有"取消"；点一下交给阅读页，之后在选区上方浮出菜单', (tester) async {
    await pump(tester);
    expect(find.text('点一下选一句，再点一下取消；上下拖动选整段'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('摘录'), findsNothing);
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    expect(taps.single, const Offset(100, 300));
    expect(find.text('已选 10 字 · 点已选的句子可取消'), findsOneWidget);
    // 手机宽度放不下一行：前面几个加一个小箭头
    expect(find.text('复制'), findsOneWidget);
    expect(find.text('广告'), findsNothing);
    expect(find.bySemanticsLabel('更多'), findsOneWidget);
    // 浮在选区（400–460）上方
    expect(tester.getRect(find.text('复制')).bottom, lessThan(400));
  });

  testWidgets('平板宽度：一行全放下，没有小箭头', (tester) async {
    await pump(tester, width: 900);
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    final rects = [for (final l in all) tester.getRect(find.text(l))];
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].center.dy, closeTo(rects[0].center.dy, 0.5));
      expect(rects[i].left, greaterThan(rects[i - 1].left));
    }
    expect(find.bySemanticsLabel('更多'), findsNothing);
  });

  testWidgets('菜单各项：小箭头翻到其余几个；各自回调', (tester) async {
    await pump(tester);
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    for (final l in ['复制', '写想法', '说一句', '摘录', '问AI']) {
      await tester.tap(find.text(l));
    }
    await tester.tap(find.bySemanticsLabel('更多'));
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsNothing);
    for (final l in ['翻译', '广告']) {
      await tester.tap(find.text(l));
    }
    expect(calls, [
      'copy',
      'text',
      'voice',
      'excerpt',
      'ask',
      'translate',
      'ad',
    ]);
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsOneWidget);
  });

  testWidgets('点"划线"：先用上一次的样式颜色划上，上面出一排样式和颜色，点了就换', (tester) async {
    await pump(tester);
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('划线'));
    await tester.pumpAndSettle();
    expect(calls, ['wave-blue']);
    for (final l in ['直线', '波浪线', '高亮', '红', '蓝', '绿']) {
      expect(find.bySemanticsLabel(l), findsOneWidget, reason: l);
    }
    // 上面那一排在菜单上方
    expect(
      tester.getRect(find.bySemanticsLabel('直线')).bottom,
      lessThan(tester.getRect(find.text('复制')).top),
    );
    await tester.tap(find.bySemanticsLabel('绿'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('直线'));
    await tester.pumpAndSettle();
    // 换到高亮：颜色换成高亮的第一个
    await tester.tap(find.bySemanticsLabel('高亮'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('粉'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('粉'));
    // 点已经选着的不重复划
    await tester.tap(find.bySemanticsLabel('粉'));
    expect(calls, [
      'wave-blue',
      'wave-green',
      'line-green',
      'highlight-yellow',
      'highlight-pink',
    ]);
  });

  testWidgets('点的是已有的划线："划线"换成"删除划线"', (tester) async {
    await pump(tester, clear: true, editing: true);
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    expect(find.text('划线'), findsNothing);
    await tester.tap(find.text('删除划线'));
    expect(calls, ['clear']);
  });

  testWidgets('选区上方放不下：放在选区下方；不知道选区在哪：放在屏幕下部', (tester) async {
    await pump(tester, bounds: const Rect.fromLTWH(20, 90, 360, 40));
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('复制')).top, greaterThan(130));
    await pump(tester, bounds: null);
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('复制')).top, greaterThan(650));
  });

  testWidgets('上下拖动：拖动中交给阅读页预览、不弹操作栏；松手后算数', (tester) async {
    await pump(tester);
    final g = await tester.startGesture(const Offset(60, 200));
    await g.moveTo(const Offset(80, 260));
    await g.moveTo(const Offset(90, 420));
    await tester.pump();
    expect(drags.last, (const Offset(60, 200), const Offset(90, 420)));
    expect(find.text('摘录'), findsNothing);
    await g.up();
    await tester.pumpAndSettle();
    expect(calls, ['dragEnd']);
    expect(find.text('摘录'), findsOneWidget);
  });

  testWidgets('右边两个淡淡的小箭头翻页（跨页接着选）；点"取消"或按返回键退出', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('下一页'));
    await tester.tap(find.bySemanticsLabel('上一页'));
    expect(calls, ['page1', 'page-1']);
    expect(taps, isEmpty, reason: '点箭头不算点文字');
    await tester.tap(find.text('取消'));
    expect(calls.last, 'cancel');
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pump();
    expect(calls.where((c) => c == 'cancel').length, 2);
  });

  test('颜色：直线、波浪线给红蓝绿，高亮给黄、浅绿、粉', () {
    expect(MarkColor.lineColors, [
      MarkColor.red,
      MarkColor.blue,
      MarkColor.green,
    ]);
    expect(MarkColor.highlightColors, [
      MarkColor.yellow,
      MarkColor.mint,
      MarkColor.pink,
    ]);
    expect(MarkColor.choicesFor(MarkStyle.wave), MarkColor.lineColors);
  });

  test('上一次划线：存在阅读设置里，认不出、颜色不配样式时退回默认', () {
    expect(const ReaderSettings().lastMark, 'line:red');
    final back = ReaderSettings.fromJson(
      const ReaderSettings(lastMark: 'highlight:pink').toJson(),
    );
    expect(back.lastMark, 'highlight:pink');
    expect(ReaderHost.parseLastMark('highlight:pink'), (
      MarkStyle.highlight,
      MarkColor.pink,
    ));
    expect(ReaderHost.parseLastMark('wave:blue'), (
      MarkStyle.wave,
      MarkColor.blue,
    ));
    // 高亮不用红色：换成高亮的第一个颜色
    expect(ReaderHost.parseLastMark('highlight:red'), (
      MarkStyle.highlight,
      MarkColor.yellow,
    ));
    expect(ReaderHost.parseLastMark('zigzag'), (MarkStyle.line, MarkColor.red));
    expect(ReaderHost.parseLastMark(null), (MarkStyle.line, MarkColor.red));
  });

  testWidgets('竖排：提示左右拖动选整段，左右拖动交给阅读页', (tester) async {
    await pump(tester, vertical: true);
    expect(find.text(S.selectHintVertical), findsOneWidget);
    final g = await tester.startGesture(const Offset(300, 300));
    await g.moveTo(const Offset(250, 305));
    await g.moveTo(const Offset(120, 310));
    await tester.pump();
    expect(drags.last, (const Offset(300, 300), const Offset(120, 310)));
    await g.up();
    await tester.pumpAndSettle();
    expect(calls, ['dragEnd']);
  });

  testWidgets('长按拖选的竖排选区：两头是横条，拖柄拖动时对准横条中间', (tester) async {
    final moves = <Offset>[];
    final which = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SpanSelectOverlay(
            start: const Rect.fromLTRB(300, 120, 330, 120),
            end: const Rect.fromLTRB(200, 400, 230, 400),
            dragging: false,
            actions: SelectionActions(
              onMark: (_, _) {},
              lastMark: (MarkStyle.line, MarkColor.blue),
              onTextNote: () {},
              onVoiceNote: () {},
              onExcerpt: () {},
              onCopy: () {},
              onMarkAd: () {},
              onAsk: () {},
              onTranslate: () {},
            ),
            onCancel: () {},
            onLongPressStart: (_) {},
            onLongPressMove: (_) {},
            onLongPressEnd: () {},
            onHandleStart: which.add,
            onHandleMove: moves.add,
            onHandleEnd: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final start = find.bySemanticsLabel(S.popHandleStart);
    final end = find.bySemanticsLabel(S.popHandleEnd);
    expect(start, findsOneWidget);
    expect(end, findsOneWidget);
    // 起点的拖柄在横条右上，终点的在左下
    expect(tester.getCenter(start).dy, lessThan(120));
    expect(tester.getCenter(start).dx, greaterThan(315));
    expect(tester.getCenter(end).dy, greaterThan(400));
    expect(tester.getCenter(end).dx, lessThan(215));
    final g = await tester.startGesture(tester.getCenter(start));
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, 10));
    await g.up();
    expect(which, [0]);
    expect(moves.last.dx, closeTo(315, 1));
    expect(moves.last.dy, closeTo(120 + 50, 1));
  });
}
