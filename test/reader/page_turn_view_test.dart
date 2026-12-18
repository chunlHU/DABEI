import 'package:dabeidushu/features/reader/page_turn_view.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/render/page_curl.dart';
import 'package:dabeidushu/features/reader/render/pager.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 内存里的三章书
class _MemSource implements SectionSource {
  @override
  int get sectionCount => 3;

  @override
  Future<SectionContent> sectionContent(int i) async => SectionContent.txt(
    index: i,
    start: i * 100000,
    end: (i + 1) * 100000,
    paragraphs: [
      (offset: i * 100000, text: '第${i + 1}章'),
      for (var k = 1; k < 30; k++)
        (
          offset: i * 100000 + k * 300,
          text: '第${i + 1}章第$k段。${'正文内容。' * (3 + k % 9)}',
        ),
    ],
    titles: const {0},
  );
}

void main() {
  late BookPager pager;
  late List<int> edges;

  Future<void> pumpView(
    WidgetTester tester,
    PageTurnMode mode, {
    bool rtl = false,
  }) async {
    edges = [];
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    pager = BookPager(
      session: _MemSource(),
      typography: const ReaderTypography(),
      geometry: PageGeometry.forScreen(const Size(400, 800), EdgeInsets.zero),
    );
    addTearDown(pager.dispose);
    await tester.runAsync(() async {
      await pager.open(0);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PageTurnView(
            pager: pager,
            mode: mode,
            rtl: rtl,
            header: (r) => '页眉',
            footer: (r) => '${r.index + 1}/${r.pageCount}',
            onCenterTap: () {},
            onEdge: edges.add,
          ),
        ),
      ),
    );
  }

  /// 某一页图层当前的位移
  Offset slotOffset(WidgetTester tester, PageRef ref, {bool scroll = false}) {
    final key = ValueKey('${ref.key}${scroll ? 's' : ''}');
    final t = tester.widget<Transform>(
      find.byWidgetPredicate((w) => w is Transform && w.key == key),
    );
    final v = t.transform.getTranslation();
    return Offset(v.x, v.y);
  }

  testWidgets('覆盖：往后翻时下一页垫在下面不动，当前页向左滑走', (tester) async {
    await pumpView(tester, PageTurnMode.cover);
    final cur = pager.current!, next = pager.next!;
    await tester.tapAt(const Offset(360, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(slotOffset(tester, next).dx, 0, reason: '下一页不动');
    expect(slotOffset(tester, cur).dx, lessThan(0), reason: '当前页在往左走');
    await tester.pumpAndSettle();
    expect(pager.current!.index, 1);
    // 往回翻：上一页从左边盖过来，当前页不动
    final now = pager.current!, prev = pager.previous!;
    await tester.tapAt(const Offset(40, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(slotOffset(tester, now).dx, 0);
    expect(slotOffset(tester, prev).dx, lessThan(0));
    expect(slotOffset(tester, prev).dx, greaterThan(-400));
    await tester.pumpAndSettle();
    expect(pager.current!.index, 0);
  });

  testWidgets('仿真：往后翻当前页折起、下一页垫在下面；往前翻上一页折回来盖上', (tester) async {
    await pumpView(tester, PageTurnMode.curl);
    final cur = pager.current!, next = pager.next!;
    ClipPath clipOf(PageRef ref) => tester.widget<ClipPath>(
      find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is Transform && w.key == ValueKey(ref.key),
        ),
        matching: find.byType(ClipPath),
      ),
    );
    final g = await tester.startGesture(const Offset(360, 400));
    await g.moveBy(const Offset(-30, 0));
    await g.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(slotOffset(tester, next).dx, 0, reason: '下一页垫在下面');
    expect(slotOffset(tester, cur).dx, 0, reason: '当前页不挪，只是折起来');
    expect(clipOf(cur).clipper, isNotNull, reason: '当前页裁掉折起的一块');
    await g.up();
    await tester.pumpAndSettle();
    expect(pager.current!.index, 1);
    // 点左边往前翻：上一页从折起的样子展平盖回来
    final now = pager.current!, prev = pager.previous!;
    await tester.tapAt(const Offset(40, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(slotOffset(tester, now).dx, 0);
    expect(slotOffset(tester, prev).dx, 0);
    expect(clipOf(prev).clipper, isNotNull);
    await tester.pumpAndSettle();
    expect(pager.current!.index, 0);
  });

  testWidgets('上下滚动：内容跟着手指走，滚过一页换到下一页；点右侧滚一页', (tester) async {
    await pumpView(tester, PageTurnMode.scroll);
    final h = pager.geometry.body.height;
    final first = pager.current!;
    // 拖半页：还是第一页，内容上移半页
    final g = await tester.startGesture(const Offset(200, 600));
    await g.moveBy(const Offset(0, -30)); // 越过拖动阈值
    await g.moveBy(Offset(0, -h / 2));
    await tester.pump();
    expect(pager.current!.key, first.key);
    expect(slotOffset(tester, first, scroll: true).dy, closeTo(-h / 2, 1));
    // 再拖大半页：滚过第一页，当前页变成第二页
    await g.moveBy(Offset(0, -h * 0.6));
    await g.up();
    await tester.pumpAndSettle();
    expect(pager.current!.index, greaterThanOrEqualTo(1));
    // 点右侧：滚动将近一页
    final before = pager.current!.index;
    await tester.tapAt(const Offset(360, 400));
    await tester.pumpAndSettle();
    expect(pager.current!.index, before + 1);
  });

  testWidgets('上下滚动：滚到书的开头再往回拉，停在开头', (tester) async {
    await pumpView(tester, PageTurnMode.scroll);
    final first = pager.current!;
    await tester.dragFrom(const Offset(200, 300), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(pager.current!.key, first.key);
    expect(slotOffset(tester, first, scroll: true).dy, 0);
  });

  testWidgets('拖到一半被系统收走（返回手势）：书页马上回原位，不留半张上一页', (tester) async {
    await pumpView(tester, PageTurnMode.cover);
    await tester.tapAt(const Offset(360, 400));
    await tester.pumpAndSettle();
    final cur = pager.current!, prev = pager.previous!;
    final rest = slotOffset(tester, prev).dx;
    final g = await tester.startGesture(const Offset(100, 400));
    await g.moveBy(const Offset(30, 0));
    await g.moveBy(const Offset(80, 0));
    await tester.pump();
    expect(slotOffset(tester, prev).dx, greaterThan(rest), reason: '上一页拉出来了');
    await g.cancel();
    await tester.pump();
    expect(slotOffset(tester, prev).dx, rest, reason: '马上回去');
    expect(slotOffset(tester, cur).dx, 0);
    await tester.pumpAndSettle();
    expect(pager.current!.key, cur.key, reason: '没有翻页');
  });

  testWidgets('从屏幕边缘（系统手势区）开始拖：书页不跟着动', (tester) async {
    addTearDown(tester.view.resetSystemGestureInsets);
    final dpr = tester.view.devicePixelRatio;
    tester.view.systemGestureInsets = FakeViewPadding(
      left: 24 * dpr,
      right: 24 * dpr,
    );
    await pumpView(tester, PageTurnMode.cover);
    await tester.tapAt(const Offset(360, 400));
    await tester.pumpAndSettle();
    final cur = pager.current!, prev = pager.previous!;
    final rest = slotOffset(tester, prev).dx;
    final g = await tester.startGesture(const Offset(8, 400));
    await g.moveBy(const Offset(30, 0));
    await g.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(slotOffset(tester, prev).dx, rest);
    await g.up();
    await tester.pumpAndSettle();
    expect(pager.current!.key, cur.key);
  });

  testWidgets('排在屏幕外面等着的上一页被裁掉：阅读页整个滑出去时不会跟着露出来', (tester) async {
    await pumpView(tester, PageTurnMode.cover);
    await tester.tapAt(const Offset(360, 400));
    await tester.pumpAndSettle();
    final prev = pager.previous!;
    expect(slotOffset(tester, prev).dx, lessThan(0), reason: '上一页在左边屏幕外');
    final prevSlot = find.byWidgetPredicate(
      (w) => w is Transform && w.key == ValueKey(prev.key),
    );
    final clip = find.ancestor(
      of: prevSlot,
      matching: find.descendant(
        of: find.byType(PageTurnView),
        matching: find.byType(ClipRect),
      ),
    );
    expect(clip, findsWidgets);
    expect(
      tester.getRect(clip.last),
      tester.getRect(find.byType(PageTurnView)),
      reason: '裁到翻页这一层自己的范围',
    );
  });

  group('从右往左读', () {
    testWidgets('平移：点左边翻下一页，页面往右走、下一页从左边进来；点右边往回翻', (tester) async {
      await pumpView(tester, PageTurnMode.slide, rtl: true);
      final cur = pager.current!, next = pager.next!;
      expect(slotOffset(tester, next).dx, lessThan(0), reason: '下一页等在左边');
      await tester.tapAt(const Offset(40, 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(slotOffset(tester, cur).dx, greaterThan(0), reason: '当前页往右走');
      await tester.pumpAndSettle();
      expect(pager.current!.index, 1);
      await tester.tapAt(const Offset(360, 400));
      await tester.pumpAndSettle();
      expect(pager.current!.index, 0);
    });

    testWidgets('往右划翻下一页，往左划翻回去', (tester) async {
      await pumpView(tester, PageTurnMode.cover, rtl: true);
      await tester.dragFrom(const Offset(100, 400), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(pager.current!.index, 1);
      await tester.dragFrom(const Offset(300, 400), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(pager.current!.index, 0);
      // 第一页再点右边：已经是第一页
      await tester.tapAt(const Offset(360, 400));
      await tester.pumpAndSettle();
      expect(edges, [-1]);
    });

    test('仿真从左上角掀起：几何和从右上角掀起左右镜像', () {
      const size = Size(400, 800);
      for (final t in [0.1, 0.4, 0.8]) {
        final ltr = CurlFrame.at(size, t)!;
        final rtl = CurlFrame.at(size, t, fromLeft: true)!;
        expect(rtl.corner, Offset.zero);
        expect(rtl.point.dx, closeTo(400 - ltr.point.dx, 1e-9));
        expect(rtl.point.dy, closeTo(ltr.point.dy, 1e-9));
        double area(List<Offset> poly) {
          var a = 0.0;
          for (var i = 0; i < poly.length; i++) {
            final p = poly[i], q = poly[(i + 1) % poly.length];
            a += p.dx * q.dy - q.dx * p.dy;
          }
          return a.abs() / 2;
        }

        expect(area(rtl.remaining), closeTo(area(ltr.remaining), 1e-6));
        // 掀起的一块在左边
        final xs = [for (final p in rtl.lifted) p.dx];
        expect(xs.reduce((a, b) => a < b ? a : b), closeTo(0, 1e-9));
      }
    });
  });
}
