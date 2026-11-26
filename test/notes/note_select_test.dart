import 'package:dabeidushu/features/notes/marks.dart';
import 'package:dabeidushu/features/notes/note_select.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late List<String> calls;
  late List<Offset> taps;
  late List<(Offset, Offset)> drags;
  late int selected;

  Future<void> pump(WidgetTester tester, {bool clear = false}) async {
    calls = [];
    taps = [];
    drags = [];
    selected = 0;
    await tester.binding.setSurfaceSize(const Size(400, 800));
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
                      onTextNote: () => calls.add('text'),
                      onVoiceNote: () => calls.add('voice'),
                      onExcerpt: () => calls.add('excerpt'),
                      onCopy: () => calls.add('copy'),
                      onMarkAd: () => calls.add('ad'),
                      onListen: () => calls.add('listen'),
                      onTranslate: () => calls.add('translate'),
                      onClear: clear ? () => calls.add('clear') : null,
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

  testWidgets('还没选：顶上提示怎么选，底部只有"取消"；点一下交给阅读页，之后拉出操作栏', (tester) async {
    await pump(tester);
    expect(find.text('点一下选一句，再点一下取消；上下拖动选整段'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('摘录'), findsNothing);
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    expect(taps.single, const Offset(100, 300));
    expect(find.text('已选 10 字 · 点已选的句子可取消'), findsOneWidget);
    // 两行五列：广告、复制、翻译、摘录写字，其余是图标
    // 广告、摘录写字，其余是图标（复制、翻译也改成图标）
    for (final label in ['广告', '摘录']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    for (final label in ['听书', '复制', '翻译', '文字笔记', '语音笔记', '直线', '波浪线', '高亮']) {
      expect(find.text(label), findsNothing, reason: label);
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    expect(find.text('清除划线'), findsNothing, reason: '选中处没有划线时不显示');
  });

  testWidgets('操作面板：两行五列、十格一样大；点划线用第一种颜色、按住用第二种；其他按钮各自回调', (tester) async {
    await pump(tester, clear: true);
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('直线'));
    await tester.longPress(find.bySemanticsLabel('波浪线'));
    await tester.tap(find.bySemanticsLabel('高亮'));
    await tester.longPress(find.bySemanticsLabel('高亮'));
    for (final label in ['文字笔记', '语音笔记', '听书']) {
      await tester.tap(find.bySemanticsLabel(label));
    }
    await tester.tap(find.text('摘录'));
    for (final label in ['复制', '翻译']) {
      await tester.tap(find.bySemanticsLabel(label));
    }
    for (final label in ['广告', '清除划线']) {
      await tester.tap(find.text(label));
    }
    expect(calls, [
      'line-red',
      'wave-blue',
      'highlight-yellow',
      'highlight-mint',
      'text',
      'voice',
      'listen',
      'excerpt',
      'copy',
      'translate',
      'ad',
      'clear',
    ]);
    // 第一行：听书、复制、文字笔记、下划线、高亮；第二行：广告、翻译、语音笔记、波浪线、摘录
    Rect cell(String l) => tester.getRect(find.bySemanticsLabel(l));
    final rows = [
      ['听书', '复制', '文字笔记', '直线', '高亮'],
      ['广告', '翻译', '语音笔记', '波浪线', '摘录'],
    ];
    final size = cell('听书').size;
    for (final (r, row) in rows.indexed) {
      for (var i = 0; i < row.length; i++) {
        final c = cell(row[i]);
        expect(c.size.width, closeTo(size.width, 0.5), reason: row[i]);
        expect(c.size.height, closeTo(size.height, 0.5), reason: row[i]);
        expect(c.center.dy, closeTo(cell(row[0]).center.dy, 0.5));
        if (i > 0) expect(c.left, greaterThan(cell(row[i - 1]).right));
        if (r > 0) {
          final above = cell(rows[r - 1][i]);
          expect(c.top, greaterThan(above.bottom));
          expect(c.center.dx, closeTo(above.center.dx, 0.5));
        }
      }
    }
    expect(800 - cell('听书').top, lessThan(200));
  });

  testWidgets('不支持翻译时"翻译"是灰的', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextSelectOverlay(
            selectedChars: 5,
            onTap: (_) {},
            onDrag: (_, _) {},
            onDragEnd: () {},
            onPage: (_) {},
            onCancel: () {},
            cancelRect: Rect.zero,
            actions: SelectionActions(
              onMark: (_, _) {},
              onTextNote: () {},
              onVoiceNote: () {},
              onExcerpt: () {},
              onCopy: () {},
              onMarkAd: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final opacity = tester.widget<Opacity>(
      find
          .descendant(
            of: find.bySemanticsLabel('翻译'),
            matching: find.byType(Opacity),
          )
          .first,
    );
    expect(opacity.opacity, lessThan(1));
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

  test('颜色：直线、波浪线给红蓝，高亮给黄绿（每种两个）', () {
    expect(MarkColor.lineColors, [MarkColor.red, MarkColor.blue]);
    expect(MarkColor.highlightColors, [MarkColor.yellow, MarkColor.mint]);
    expect(MarkColor.choicesFor(MarkStyle.wave), MarkColor.lineColors);
  });
}
