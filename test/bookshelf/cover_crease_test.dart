import 'package:dabeidushu/features/bookshelf/widgets/book_cover.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 书脊折痕只压在内置的默认封面上；图片封面原样显示
void main() {
  Finder crease() => find.byWidgetPredicate(
    (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_SpineCrease',
  );

  Future<void> pump(WidgetTester tester, {String? file}) => tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: 120,
          height: 180,
          child: BookCover(title: '青石镇旧事', author: '林远', coverFile: file),
        ),
      ),
    ),
  );

  testWidgets('默认封面有折痕', (tester) async {
    await pump(tester);
    expect(crease(), findsOneWidget);
  });

  testWidgets('图片封面没有折痕', (tester) async {
    await pump(tester, file: '/nonexistent/cover.jpg');
    expect(crease(), findsNothing);
  });
}
