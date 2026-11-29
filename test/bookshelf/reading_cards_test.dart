import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/bookshelf/reading_cards.dart';
import 'package:dabeidushu/features/bookshelf/shelf_prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  test('书架设置：在读区样式能存能读；旧数据没有这一项时是书脊', () {
    const p = ShelfPrefs(style: ReadingStyle.cards, gridRow: GridRow.one);
    final back = ShelfPrefs.fromJson(p.toJson());
    expect(back.style, ReadingStyle.cards);
    expect(back.gridRow, GridRow.one);
    final old = ShelfPrefs.fromJson({'scope': 'week', 'gridRow': 'two'});
    expect(old.style, ReadingStyle.spines);
    expect(old.scope, ReadingScope.week);
    expect(ShelfPrefs.fromJson({'style': '不认识'}).style, ReadingStyle.spines);
  });

  test('卡片的位置：最上面的不动，下面的往右错开、缩小，滑走的往左飞出去', () {
    final top = cardPose(0, 200);
    expect((top.dx, top.scale, top.opacity), (0.0, 1.0, 1.0));
    final under = cardPose(1, 200);
    expect(under.dx, greaterThan(0));
    expect(under.scale, lessThan(1));
    expect(cardPose(3, 200).opacity, 0, reason: '第四张起看不见');
    final gone = cardPose(-1, 200);
    expect(gone.dx, lessThan(-200));
    // 连续：拖到一半时在中间
    expect(cardPose(-0.5, 200).dx, closeTo(gone.dx / 2, 1e-9));
  });

  testWidgets('卡片堆叠：最上面是最近读的那本；往左滑换到前一本，点一下打开', (tester) async {
    final app = TestApp();
    addTearDown(app.close);
    ShelfItem item(String id, String title, double? pct) => ShelfItem(
      book: Book(
        id: id,
        fingerprint: 'fp-$id',
        format: 'txt',
        title: title,
        author: '作者$id',
        fileSize: 1000,
        tags: '[]',
        addedAt: 1,
        updatedAt: 1,
      ),
      percent: pct,
      coverFile: null,
      missingFile: false,
    );
    final items = [item('a', '甲书', null), item('b', '乙书', 0.42)];
    ShelfItem? opened;
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 180,
                height: 128,
                child: ReadingCards(
                  items: items,
                  scope: ReadingScope.session,
                  onTap: (it, _) => opened = it,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('乙书'), findsWidgets);
    expect(find.text('已读 42%'), findsOneWidget);
    expect(find.text('本次在读  1/2'), findsOneWidget);
    await tester.tap(find.byType(ReadingCards));
    expect(opened?.book.id, 'b');

    await tester.drag(find.byType(ReadingCards), const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(find.text('本次在读  2/2'), findsOneWidget);
    await tester.tap(find.byType(ReadingCards));
    expect(opened?.book.id, 'a');
    expect(find.text('未读'), findsOneWidget);

    // 最后一本再往左滑：拉不动，还是这本
    await tester.drag(find.byType(ReadingCards), const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(find.text('本次在读  2/2'), findsOneWidget);
    // 往右滑回来
    await tester.drag(find.byType(ReadingCards), const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.text('本次在读  1/2'), findsOneWidget);
    await app.unmount(tester);
  });
}
