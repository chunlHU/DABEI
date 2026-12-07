import 'package:dabeidushu/app/steady_insets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('阅读页开着时系统栏边距定住，系统栏回来了再放开', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.padding = const FakeViewPadding(top: 72, bottom: 48);
    EdgeInsets? seen;
    var builds = 0;
    await tester.pumpWidget(
      SteadyInsetsScope(
        child: Builder(
          builder: (context) {
            builds++;
            seen = MediaQuery.paddingOf(context);
            return const SizedBox();
          },
        ),
      ),
    );
    final dpr = tester.view.devicePixelRatio;
    expect(seen, EdgeInsets.only(top: 72 / dpr, bottom: 48 / dpr));
    final before = seen;

    // 进阅读页：沉浸式全屏，系统栏藏起来
    SteadyInsets.hold();
    await tester.pump();
    tester.view.padding = FakeViewPadding.zero;
    await tester.pump();
    expect(seen, before, reason: '底下的页面不挪');

    // 退出：系统栏还没回来时还定着
    SteadyInsets.release();
    await tester.pump();
    expect(seen, before);
    // 系统栏回来了
    tester.view.padding = const FakeViewPadding(top: 72, bottom: 48);
    await tester.pump();
    expect(seen, before);

    // 放开以后跟着系统走
    tester.view.padding = const FakeViewPadding(top: 72);
    await tester.pump();
    expect(seen, EdgeInsets.only(top: 72 / dpr));
    expect(builds, greaterThan(1));
  });

  testWidgets('系统栏一直没回来：过一会儿也放开', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.padding = const FakeViewPadding(top: 72);
    EdgeInsets? seen;
    await tester.pumpWidget(
      SteadyInsetsScope(
        child: Builder(
          builder: (context) {
            seen = MediaQuery.paddingOf(context);
            return const SizedBox();
          },
        ),
      ),
    );
    SteadyInsets.hold();
    await tester.pump();
    tester.view.padding = FakeViewPadding.zero;
    await tester.pump();
    expect(seen!.top, greaterThan(0));
    SteadyInsets.release();
    await tester.pump();
    expect(seen!.top, greaterThan(0));
    await tester.pump(SteadyInsetsScope.releaseTimeout);
    expect(seen, EdgeInsets.zero);
  });
}
