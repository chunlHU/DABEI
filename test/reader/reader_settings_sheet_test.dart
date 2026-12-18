import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/reader/reader_settings_sheet.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

/// 阅读页设置面板左下角的"仅应用到当前书籍"开关
void main() {
  late TestApp app;
  setUp(() => app = TestApp());
  tearDown(() => app.close());

  testWidgets('默认写"应用到所有书籍"；打开后写"仅应用到当前书籍"，下次打开还是开着', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showReaderSettings(
                  context,
                  theme: ReaderTheme.green,
                  bookId: 'b1',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(S.layoutAllBooksShort), findsOneWidget);
    expect(find.text(S.layoutThisBookOnly), findsNothing);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text(S.layoutThisBookOnly), findsOneWidget);

    // 关掉面板再打开
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(S.layoutThisBookOnly), findsOneWidget);
    await app.unmount(tester);
  });

  testWidgets('"应用到所有书籍"右边的阅读方向按钮：点一下换成从右往左，跟着开关只改这本书', (tester) async {
    final c = ProviderContainer(overrides: app.overrides);
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showReaderSettings(
                  context,
                  theme: ReaderTheme.green,
                  bookId: 'b1',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch)); // 仅应用到当前书籍
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.directionLtr));
    await tester.pumpAndSettle();
    expect(find.text(S.directionRtl), findsOneWidget);
    expect(c.read(bookSettingsProvider('b1')).value!.rtl, isTrue);
    expect(c.read(readerSettingsProvider).value!.rtl, isFalse, reason: '全局不变');
    await app.unmount(tester);
  });

  testWidgets('版式选竖排：阅读方向跟着换成从右往左；原来是上下滚动时提示按平移翻页，翻页方式里没有上下滚动', (tester) async {
    final c = ProviderContainer(overrides: app.overrides);
    addTearDown(c.dispose);
    await c
        .read(readerSettingsProvider.notifier)
        .change((s) => s.copyWith(turnMode: PageTurnMode.scroll));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showReaderSettings(
                  context,
                  theme: ReaderTheme.green,
                  bookId: 'b1',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(S.turnScrollShort), findsOneWidget);
    await tester.tap(find.text(S.writingVertical));
    await tester.pump();
    expect(find.text(S.verticalNoScroll), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    final s = c.read(readerSettingsProvider).value!;
    expect(s.vertical, isTrue);
    expect(s.rtl, isTrue);
    expect(find.text(S.directionRtl), findsOneWidget);
    expect(find.text(S.turnScrollShort), findsNothing);
    await app.unmount(tester);
  });
}
