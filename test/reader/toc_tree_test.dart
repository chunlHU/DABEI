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

  testWidgets('记住的级别：下次打开目录还是显示到那一级', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TocList<int>(
            items: [
              for (var i = 0; i < levels.length; i++)
                TocItem(titles[i], levels[i], i),
            ],
            current: 0,
            height: 600,
            savedLevel: 1,
          ),
        ),
      ),
    );
    expect(find.text('第一部'), findsOneWidget);
    expect(find.text('第一章'), findsNothing);
  });

  testWidgets('点"1 级"只剩第一层；当前章节折起来时高亮它的上一级；点箭头展开；点一项返回它', (tester) async {
    int? picked;
    final chosen = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  picked = await showTocSheet<int>(
                    context,
                    (ctx, h) => TocList<int>(
                      items: [
                        for (var i = 0; i < levels.length; i++)
                          TocItem(titles[i], levels[i], i),
                      ],
                      current: 3,
                      height: h,
                      onLevel: chosen.add,
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('二'), findsOneWidget);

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
    expect(chosen, [1]);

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
}
