import 'package:dabeidushu/features/bookshelf/library.dart';
import 'package:dabeidushu/features/bookshelf/widgets/book_cover.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());
  tearDown(() => app.close());

  testWidgets('我的 → 书单：一个书单一张折叠卡片；展开看书（封面 / 书脊切换）；"管理"进去改', (tester) async {
    await app.addBook('a', '青石镇旧事');
    await app.addBook('b', '云岚山记', addedAt: 2);
    final lib = LibraryRepository(app.db);
    await lib.createBooklist('今年想读', books: ['fp-a', 'fp-b']);
    await lib.createBooklist('睡前', books: ['fp-b']);
    await app.pump(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('我的'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('书单'));
    await tester.pumpAndSettle();
    expect(find.text('今年想读'), findsOneWidget);
    expect(find.text('2 本'), findsOneWidget);
    expect(find.text('青石镇旧事'), findsNothing, reason: '默认收起');

    await tester.tap(find.text('今年想读'));
    await tester.pumpAndSettle();
    // 封面：封面上和下面各有一次书名
    expect(find.text('青石镇旧事'), findsWidgets);
    expect(find.byType(BookSpine), findsNothing);

    await tester.tap(find.byTooltip('换成书脊'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BookSpine), findsNWidgets(2));
    expect(find.byTooltip('换成封面'), findsOneWidget);

    await tester.tap(find.text('管理'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('加书'), findsOneWidget, reason: '进了书单详情');
    await app.unmount(tester);
  });
}
