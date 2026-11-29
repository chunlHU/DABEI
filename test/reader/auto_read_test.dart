import 'package:dabeidushu/features/reader/page_turn_view.dart';
import 'package:dabeidushu/features/reader/reader_auto_read.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/render/page_curl.dart';
import 'package:dabeidushu/features/reader/render/pager.dart';
import 'package:dabeidushu/features/reader/render/spotlight.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 内存里的书（[sections] 章，每章 30 段）
class _MemSource implements SectionSource {
  _MemSource([this.sections = 3]);

  final int sections;

  @override
  int get sectionCount => sections;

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

double _area(List<Offset> poly) {
  var a = 0.0;
  for (var i = 0; i < poly.length; i++) {
    final p = poly[i], q = poly[(i + 1) % poly.length];
    a += p.dx * q.dy - q.dx * p.dy;
  }
  return a.abs() / 2;
}

void main() {
  group('折页几何', () {
    test('半平面裁剪、镜像', () {
      const square = [
        Offset(0, 0),
        Offset(10, 0),
        Offset(10, 10),
        Offset(0, 10),
      ];
      // 保留 x ≤ 4 的部分
      final left = clipHalfPlane(
        square,
        const Offset(4, 0),
        const Offset(1, 0),
      );
      expect(_area(left), closeTo(40, 1e-9));
      expect(
        clipHalfPlane(square, const Offset(-1, 0), const Offset(1, 0)),
        isEmpty,
      );
      expect(
        reflect(const Offset(7, 3), const Offset(4, 0), const Offset(1, 0)),
        const Offset(1, 3),
      );
    });

    test('从右上角折起：一开始只折起一个小角，中途折过半页，最后整页翻过去', () {
      const size = Size(400, 800);
      expect(CurlFrame.at(size, 0), isNull);
      final page = size.width * size.height;

      final early = CurlFrame.at(size, 0.05)!;
      // 还平铺着的 + 掀起来的 = 整页
      expect(_area(early.remaining) + _area(early.lifted), closeTo(page, 1e-6));
      expect(_area(early.lifted), lessThan(page * 0.02), reason: '只折起一个小角');
      // 掀起来的是右上角
      expect(
        early.lifted.every((p) => p.dx > size.width * 0.8 && p.dy < 200),
        isTrue,
      );
      // 纸背和掀起来的那块一样大（镜像）
      expect(_area(early.flap), closeTo(_area(early.lifted), 1e-6));

      final half = CurlFrame.at(size, 0.5)!;
      expect(_area(half.lifted), greaterThan(page * 0.25));
      expect(_area(half.lifted), lessThan(page * 0.7));

      final done = CurlFrame.at(size, 1)!;
      expect(_area(done.remaining), lessThan(1));
    });
  });

  test('自动滚动的快慢按行算：同样每分钟 30 行，行距大的每秒滚得多', () {
    const t = ReaderTypography(fontSize: 20, lineHeight: 1.5);
    expect(AutoReadPace.scrollSpeed(30, t), closeTo(15, 1e-9));
    const big = ReaderTypography(fontSize: 20, lineHeight: 2);
    expect(AutoReadPace.scrollSpeed(30, big), closeTo(20, 1e-9));
    // 卡了一下（或刚从后台回来）：最多按 0.1 秒算
    expect(AutoReadPace.clampDt(3), 0.1);
    expect(AutoReadPace.clampDt(-1), 0);
  });

  group('PageTurnView 自动阅读', () {
    late BookPager pager;
    late List<int> edges;

    Future<void> rebuildWith(
      WidgetTester tester, {
      required PageTurnMode mode,
      AutoReadMode? auto,
      bool spotlight = false,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PageTurnView(
            key: _key,
            pager: pager,
            mode: mode,
            autoRead: auto,
            spotlight: spotlight,
            header: (r) => '页眉',
            footer: (r) => '${r.index + 1}/${r.pageCount}',
            onCenterTap: () {},
            onEdge: edges.add,
          ),
        ),
      ),
    );

    Future<void> pumpView(
      WidgetTester tester, {
      PageTurnMode mode = PageTurnMode.slide,
      AutoReadMode? auto,
      bool spotlight = false,
      int sections = 3,
    }) async {
      edges = [];
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      pager = BookPager(
        session: _MemSource(sections),
        typography: const ReaderTypography(),
        geometry: PageGeometry.forScreen(const Size(400, 800), EdgeInsets.zero),
      );
      addTearDown(pager.dispose);
      await tester.runAsync(() async {
        await pager.open(0);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await rebuildWith(tester, mode: mode, auto: auto, spotlight: spotlight);
    }

    PageTurnViewState view() => _key.currentState!;

    testWidgets('上下自动滚动：平时是平移也按上下滚动显示，正在读的那段亮着；滚过一页换到下一页', (tester) async {
      await pumpView(tester, auto: AutoReadMode.scroll, spotlight: true);
      expect(find.byType(ShaderMask), findsOneWidget, reason: '聚焦的遮罩');
      final first = pager.current!;
      final h = pager.geometry.body.height;
      var moved = 0.0;
      // 一次滚 20 像素，直到滚过第一页
      while (moved < h + 10) {
        expect(view().autoScroll(20, 1 / 60), AutoStep.moved);
        moved += 20;
        await tester.pump();
      }
      expect(pager.current!.key, isNot(first.key));
      expect(edges, isEmpty);
    });

    testWidgets('上下自动滚动到书的最后：返回 end，不弹"最后一页"', (tester) async {
      await pumpView(
        tester,
        auto: AutoReadMode.scroll,
        spotlight: true,
        sections: 1,
      );
      var step = AutoStep.moved;
      for (var i = 0; i < 2000 && step != AutoStep.end; i++) {
        step = view().autoScroll(40, 1 / 60);
        if (i % 20 == 0) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump();
        }
      }
      expect(step, AutoStep.end);
      expect(pager.atEnd, isTrue);
      expect(edges, isEmpty);
    });

    testWidgets('左右自动翻页：从右上角折过去，折完到下一页；折到一半手动翻页也直接到下一页', (tester) async {
      await pumpView(tester, auto: AutoReadMode.page);
      expect(pager.current!.index, 0);
      expect(
        view().autoTurn(const Duration(milliseconds: 1000)),
        AutoStep.moved,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ClipPath), findsWidgets);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is CurlPainter,
        ),
        findsOneWidget,
        reason: '折到一半：画着纸背',
      );
      expect(view().busy, isTrue);
      expect(pager.current!.index, 0, reason: '还没折完');
      await tester.pumpAndSettle();
      expect(pager.current!.index, 1);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is CurlPainter,
        ),
        findsNothing,
      );

      // 再折一页，折到一半点右边：这一页直接翻过去，再翻一页
      view().autoTurn(const Duration(milliseconds: 1000));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tapAt(const Offset(360, 400));
      await tester.pumpAndSettle();
      expect(pager.current!.index, 3);
    });

    testWidgets('平时是上下滚动、自动左右翻页时按平移显示；退出后回到上下滚动', (tester) async {
      await pumpView(
        tester,
        mode: PageTurnMode.scroll,
        auto: AutoReadMode.page,
      );
      expect(view().autoScroll(10, 1 / 60), AutoStep.waiting, reason: '不是滚动');
      expect(
        view().autoTurn(const Duration(milliseconds: 200)),
        AutoStep.moved,
      );
      await tester.pumpAndSettle();
      expect(pager.current!.index, 1);
      await rebuildWith(tester, mode: PageTurnMode.scroll);
      await tester.pump();
      expect(
        view().autoTurn(const Duration(milliseconds: 200)),
        AutoStep.waiting,
      );
    });

    testWidgets('从上下滚动换回左右翻页：下一页露出一大半就算翻过去了', (tester) async {
      await pumpView(tester, auto: AutoReadMode.scroll);
      final h = pager.geometry.body.height;
      view().autoScroll(h * 0.7, 1 / 60);
      await tester.pump();
      expect(pager.current!.index, 0);
      view().settleScroll();
      expect(pager.current!.index, 1);
    });
  });

  testWidgets('聚焦：聚焦线落在哪段就亮哪段，一段跨两页时合起来', (tester) async {
    final pager = BookPager(
      session: _MemSource(),
      typography: const ReaderTypography(),
      geometry: PageGeometry.forScreen(const Size(400, 800), EdgeInsets.zero),
    );
    addTearDown(pager.dispose);
    await tester.runAsync(() async {
      await pager.open(0);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    final cur = pager.current!, next = pager.next!;
    final h = pager.geometry.body.height;
    final focus = h * spotlightFocus;
    final band = paragraphBand([(cur, 0), (next, h)], focus)!;
    expect(band.$1, lessThanOrEqualTo(focus + 40));
    expect(band.$2, greaterThan(band.$1));
    // 往下滚了一点：同一段跟着往上走
    final moved = paragraphBand([(cur, -10), (next, h - 10)], focus)!;
    if (moved.$1 <= focus && moved.$2 >= focus && band.$1 <= focus) {
      expect(moved.$1, closeTo(band.$1 - 10, 0.01));
    }
    // 跨页的段：当前页最后一段在下一页还有，合起来的下边在下一页上
    final last = cur.page.fragments.last;
    final firstNext = next.page.fragments.first;
    if (last.para == firstNext.para) {
      final p = cur.layout.paragraphs[last.para];
      final y = last.y + 1;
      final b = paragraphBand([(cur, 0), (next, h)], y)!;
      expect(b.$2, greaterThan(h), reason: '一直延伸到下一页');
      expect(b.$1, closeTo(last.y, 0.01));
      expect(p.text, isNotEmpty);
    }
  });
}

final _key = GlobalKey<PageTurnViewState>();
