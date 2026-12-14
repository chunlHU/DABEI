import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/reader/reader_chrome.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 目录分级：层级结构、一键显示到第几级、手动折叠展开。
void main() {
  // 第一部 > 第一章 > 一、二；第一部 > 第二章；第二部 > 第三章
  const levels = [1, 2, 3, 3, 2, 1, 2];
  const titles = ['第一部', '第一章', '一', '二', '第二章', '第二部', '第三章'];

  test('上一级、有没有下一级、第几层（按出现过的层级排）', () {
    final t = TocTree(levels);
    expect(t.parent, [-1, 0, 1, 1, 0, -1, 5]);
    expect(t.hasChildren, [true, true, false, false, false, true, false]);
    expect(t.depths, 3);
    // 层级号不连续（1、3、5）也按 0、1、2 排
    expect(TocTree([1, 3, 5, 3]).depth, [0, 1, 2, 1]);
    expect(TocTree([2, 2, 2]).depths, 1);
  });

  test('显示到第 n 级：更深的折起来', () {
    final t = TocTree(levels);
    expect(t.visible(t.collapsedAt(1)), [0, 5]);
    expect(t.visible(t.collapsedAt(2)), [0, 1, 4, 5, 6]);
    expect(t.visible(t.collapsedAt(3)), [0, 1, 2, 3, 4, 5, 6]);
  });

  test('竖线：每个展开的上一级从它下面一直画到它露出来的最后一个下级', () {
    final t = TocTree(levels);
    final all = t.visible(const {});
    final g = t.guides(all);
    expect(g[0], isEmpty);
    expect(g[1], {0: false});
    expect(g[2], {1: false, 0: false});
    expect(g[3], {1: true, 0: false}, reason: '"二"是第一章的最后一个下级');
    expect(g[4], {0: true});
    expect(g[6], {0: true});
    // 折起第一章后，第一部的线画到第二章为止
    final folded = t.visible({1});
    expect(t.guides(folded)[folded.indexOf(4)], {0: true});
  });

  test('只展开读到的那一支', () {
    final t = TocTree(levels);
    // 读到"二"：第一部、第一章展开，第二部折起
    expect(t.visible(t.onlyBranchOf(3)), [0, 1, 2, 3, 4, 5]);
    // 读到第三章：第一部折起
    expect(t.visible(t.onlyBranchOf(6)), [0, 5, 6]);
    // 读到第一部本身：它展开，但下面的第一章不展开
    expect(t.visible(t.onlyBranchOf(0)), [0, 1, 4, 5]);
  });

  Widget sheet({
    required int current,
    List<TocBookmark> bookmarks = const [],
    TocHere? here,
    void Function(Object?)? onPicked,
    List<TocBookmark>? deleted,
  }) => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async {
              final p = await showTocSheet<Object>(
                context,
                (ctx, h) => TocList<int>(
                  items: [
                    for (var i = 0; i < levels.length; i++)
                      TocItem(titles[i], levels[i], i, page: i * 10 + 1),
                  ],
                  current: current,
                  height: h,
                  bookmarks: bookmarks,
                  here: here,
                  onDeleteBookmark: deleted == null
                      ? null
                      : (b) async => deleted.add(b),
                ),
              );
              onPicked?.call(p);
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );

  testWidgets('打开时只展开读到的那一支；右边是页码；点"1 级"、箭头展开、点一项返回它', (tester) async {
    Object? picked;
    await tester.pumpWidget(sheet(current: 3, onPicked: (p) => picked = p));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('二'), findsOneWidget);
    expect(find.text('第三章'), findsNothing, reason: '第二部不在读到的这一支，折起来');
    expect(find.text('31'), findsOneWidget, reason: '"二"在第 31 页');

    await tester.tap(find.text(S.tocLevel(1)));
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsNothing);
    expect(find.text('第二部'), findsOneWidget);
    final selected = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.selected == true,
    );
    expect(
      find.descendant(of: selected, matching: find.text('第一部')),
      findsOneWidget,
      reason: '读到的"二"折起来了，高亮第一部',
    );

    await tester.tap(find.byTooltip(S.tocExpand).first);
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsOneWidget);
    expect(find.text('一'), findsNothing, reason: '只展开一层');

    await tester.tap(find.text(S.tocAllLevels));
    await tester.pumpAndSettle();
    await tester.tap(find.text('二'));
    await tester.pumpAndSettle();
    expect(picked, 3);
  });

  testWidgets('书签挂在章节下面，跟着章节折叠；点书签返回它；左滑删除', (tester) async {
    Object? picked;
    final deleted = <TocBookmark>[];
    const mark = TocBookmark(
      id: 'b1',
      label: '书签一',
      color: Color(0xFFC2483A),
      under: 6,
      anchor: 60,
      page: 63,
    );
    await tester.pumpWidget(
      sheet(
        current: 6,
        bookmarks: const [mark],
        deleted: deleted,
        onPicked: (p) => picked = p,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('书签一'), findsOneWidget, reason: '读到的第三章展开着，书签默认看得见');

    await tester.tap(find.text(S.tocLevel(1)));
    await tester.pumpAndSettle();
    expect(find.text('书签一'), findsNothing, reason: '第二部折起来，书签也收起来');

    await tester.tap(find.text(S.tocAllLevels));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书签一'));
    await tester.pumpAndSettle();
    expect(picked, same(mark));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('书签一'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('书签一'), findsNothing);
    expect(deleted.single.id, 'b1');
  });

  testWidgets('"当前读到"：点添加书签，书签出现在读到的那一章下面', (tester) async {
    var marked = false;
    await tester.pumpWidget(
      sheet(
        current: 4,
        here: TocHere(
          title: '第二章',
          page: 42,
          marked: false,
          onToggle: () async {
            marked = !marked;
            return [
              if (marked)
                const TocBookmark(
                  id: 'new',
                  label: '新书签',
                  color: Color(0xFF3E8A6E),
                  under: 4,
                  anchor: 41,
                  page: 42,
                ),
            ];
          },
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(S.tocReadingAt), findsOneWidget);
    expect(find.text('第二章 · ${S.tocPageOf(42)}'), findsOneWidget);
    await tester.tap(find.text(S.tocAddBookmark));
    await tester.pumpAndSettle();
    expect(find.text('新书签'), findsOneWidget);
    expect(find.text(S.tocRemoveBookmark), findsOneWidget);
    await tester.tap(find.text(S.tocRemoveBookmark));
    await tester.pumpAndSettle();
    expect(find.text('新书签'), findsNothing);
  });

  testWidgets('滚到中间才浮出"顶部 · 当前 · 底部"', (tester) async {
    final many = [for (var i = 0; i < 80; i++) TocItem('第${i + 1}章', 2, i)];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TocList<int>(items: many, current: 0, height: 600),
        ),
      ),
    );
    await tester.pumpAndSettle();
    double opacity() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.text(S.tocToTop),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(opacity(), 0, reason: '在最上面不显示');
    await tester.drag(find.text('第3章'), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    await tester.tap(find.text(S.tocToTop));
    await tester.pumpAndSettle();
    expect(find.text('第1章'), findsOneWidget);
    expect(opacity(), 0);
  });

  testWidgets('各级目录同样字号、字重；相邻的书签行矮一些、竖线接得上（行高占满）', (tester) async {
    const a = TocBookmark(
      id: 'a',
      label: '书签甲',
      color: Color(0xFFC2483A),
      under: 1,
      anchor: 11,
    );
    const b = TocBookmark(
      id: 'b',
      label: '书签乙',
      color: Color(0xFFC2483A),
      under: 1,
      anchor: 12,
    );
    await tester.pumpWidget(
      sheet(current: 1, bookmarks: const [a, b], deleted: []),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final top = tester.widget<Text>(find.text('第一部')).style!;
    final child = tester.widget<Text>(find.text('第一章')).style!;
    expect(top.fontSize, child.fontSize);
    expect(top.fontWeight, child.fontWeight);

    final ya = tester.getRect(find.text('书签甲'));
    final yb = tester.getRect(find.text('书签乙'));
    expect(yb.center.dy - ya.center.dy, closeTo(36, 0.5));
    // 画竖线的那一层和整行一样高（之前被左滑删除的 Stack 放松成文字的高度，相邻书签之间断开）
    final paint = find.ancestor(
      of: find.text('书签甲'),
      matching: find.byType(CustomPaint),
    );
    expect(paint.evaluate().any((e) => (e.size?.height ?? 0) == 36), isTrue);
  });

  testWidgets('编辑按钮在"目录"那一行右边；只有一层时不为它多占一行', (tester) async {
    var edits = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TocList<int>(
            items: const [TocItem('第一章', 2, 0), TocItem('第二章', 2, 1)],
            current: 0,
            height: 600,
            onEdit: () => edits++,
          ),
        ),
      ),
    );
    expect(find.text(S.tocShowTo), findsNothing, reason: '只有一层，没有"显示到"');
    await tester.tap(find.byTooltip(S.tocEdit));
    expect(edits, 1);
  });
}
