import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/features/reader/reader_auto_read.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
import 'package:dabeidushu/features/settings/app_color_mode.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fixtures.dart';
import '../helpers/reader_tester.dart';
import '../helpers/test_app.dart';

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  Future<void> openReader(WidgetTester tester, {bool dark = false}) async {
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final book = await app.db.select(app.db.books).getSingle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          darkTheme: ThemeData(brightness: Brightness.dark),
          home: TxtReaderView(book: book),
        ),
      ),
    );
    await waitFor(
      tester,
      () async => currentPainter(tester) != null,
      reason: '首屏没有显示',
    );
  }

  Future<void> closeReader(WidgetTester tester) async {
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }

  /// 滚动的页面里最靠上那一页的竖直位移
  double scrollTop(WidgetTester tester) {
    var top = double.infinity;
    for (final e in find.byType(Transform).evaluate()) {
      final t = e.widget as Transform;
      final k = t.key;
      if (k is! ValueKey<String> || !k.value.endsWith('s')) continue;
      final y = t.transform.getTranslation().y;
      if (y <= 0 && y.abs() < top.abs()) top = y;
    }
    return top;
  }

  testWidgets('自动阅读：底部菜单右上角开始，上下慢慢滚；右上角小圆钮打开面板，可以换方式、退出', (tester) async {
    await openReader(tester);
    final zones = tapZones(tester, find.byType(TxtReaderView));
    await tester.tapAt(zones.middle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // 底部菜单滑上来
    await tester.tap(find.byTooltip('自动阅读'));
    await tester.pump();
    expect(find.byType(AutoReadButton), findsOneWidget);
    expect(find.byType(Slider), findsNothing, reason: '菜单收起了');
    expect(find.byType(ShaderMask), findsOneWidget, reason: '聚焦正在读的那段');

    // 走两秒：默认每分钟 24 行，内容往上滚了
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(scrollTop(tester), lessThan(-5));

    // 点右上角的小圆钮：面板，自动阅读停着
    await tester.tap(find.byType(AutoReadButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('自动阅读中'), findsOneWidget);
    final paused = scrollTop(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(scrollTop(tester), paused, reason: '面板开着时不走');

    // 换成左右翻页
    await tester.tap(find.text('左右翻页'));
    await tester.pump();
    await waitFor(
      tester,
      () async => find.text('每页 30 秒').evaluate().isNotEmpty,
      reason: '没有换成左右翻页',
    );
    await tester.tap(find.text('退出自动阅读'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AutoReadButton), findsNothing);
    await closeReader(tester);
  });

  testWidgets('背景图主题：页面画上纸纹', (tester) async {
    await openReader(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView)),
    );
    await tester.runAsync(
      () => container
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(theme: ReaderTheme.rice)),
    );
    await waitFor(
      tester,
      () async => currentPainter(tester)?.layout.typography.texture != null,
      reason: '纸纹没有画上',
    );
    expect(
      currentPainter(tester)!.layout.typography.background,
      ReaderTheme.rice.background,
    );

    await closeReader(tester);
  });

  testWidgets('夜晚模式下照样能换背景：改的是夜间阅读主题，白天的不动', (tester) async {
    await openReader(tester, dark: true);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TxtReaderView)),
    );
    await tester.runAsync(
      () =>
          container.read(appColorModeProvider.notifier).set(AppColorMode.dark),
    );
    expect(
      currentPainter(tester)!.layout.typography.background,
      ReaderTheme.night.background,
    );
    final zones = tapZones(tester, find.byType(TxtReaderView));
    await tester.tapAt(zones.middle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final walnut = find.byTooltip('胡桃');
    await tester.ensureVisible(walnut);
    await tester.pump();
    await tester.tap(walnut);
    await waitFor(
      tester,
      () async =>
          currentPainter(tester)?.layout.typography.texture != null &&
          currentPainter(tester)?.layout.typography.background ==
              ReaderTheme.walnut.background,
      reason: '夜晚换背景没有生效',
    );
    final s = container.read(readerSettingsProvider).value!;
    expect(s.darkTheme, ReaderTheme.walnut);
    expect(s.theme, ReaderTheme.white, reason: '白天的背景不动');
    await closeReader(tester);
  });
}
