import 'package:dabeidushu/features/reader/reader_chrome.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 呼出菜单时顶上的书名、作者卡片
void main() {
  Future<void> pump(WidgetTester tester, String title, String? author) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: ReaderTopBar(title: title, author: author, dark: false),
            ),
          ),
        ),
      );

  testWidgets('书名和作者都写出来，卡片在正中；没有作者只写书名', (tester) async {
    await pump(tester, '青石镇旧事', '林远');
    await tester.pumpAndSettle();
    expect(find.text('青石镇旧事'), findsOneWidget);
    expect(find.text('林远'), findsOneWidget);
    expect(find.byType(ReaderBackButton), findsOneWidget);
    final screen = tester.getSize(find.byType(Scaffold)).width;
    expect(
      tester.getCenter(find.text('青石镇旧事')).dx,
      moreOrLessEquals(screen / 2, epsilon: 1),
    );

    await pump(tester, '无名之书', '  ');
    await tester.pumpAndSettle();
    expect(find.text('无名之书'), findsOneWidget);
    expect(find.text('  '), findsNothing);
  });

  testWidgets('书名很长时省略，不挤掉返回按钮', (tester) async {
    await pump(tester, '很长的书名' * 20, '作者');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final back = tester.getRect(find.byType(ReaderBackButton));
    final title = tester.getRect(find.text('很长的书名' * 20));
    expect(title.left, greaterThan(back.right));
  });
}
