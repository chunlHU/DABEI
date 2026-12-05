import 'dart:convert';

import 'package:dabeidushu/app/theme.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/card_styles.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/note_share_card.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

NoteWithBook _note(String quote, String? body) => (
  note: Note(
    id: 'n1',
    bookId: 'b1',
    kind: 'text',
    locator: jsonEncode({'t': 'txt', 'o': 0, 'c': 0, 'eo': 0, 'ec': 2}),
    quote: quote,
    body: body,
    tags: jsonEncode(const <String>[]),
    createdAt: DateTime(2026, 12, 5).millisecondsSinceEpoch,
    updatedAt: DateTime(2026, 12, 5).millisecondsSinceEpoch,
  ),
  book: null,
);

void main() {
  late TestApp app;
  setUp(() => app = TestApp());
  tearDown(() => app.close());

  for (final (name, quote, body) in [
    ('短', '城门开着。', '短短的一句随笔。'),
    (
      '中',
      '城门开着的时候没人想走。',
      '看来，守在小门旁没意思了，于是，她回到桌子旁边，希望能再找到一把钥匙，或者找到一本教人怎样像望远镜一样缩小的书。',
    ),
    ('长', '城门开着的时候没人想走，关上了，人人都想出去。' * 6, '道理是对的，可是写成段子以后就有点油了。' * 12),
  ]) {
    testWidgets('AI 定制卡片高度固定（高宽 4:3），字多时缩小字号不溢出：$name', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: NoteShareCard(
                  item: _note(quote, body),
                  style: const NoteCardStyle(template: CardTemplate.ai),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final size = tester.getSize(find.byType(NoteShareCard));
      expect(size.width, 360);
      expect(size.height, closeTo(360 * aiCardAspect, 0.5));
      // 大字的字号：短的用最大号，长的缩小
      final main = tester.widget<Text>(
        find.textContaining(body.substring(0, 6)),
      );
      if (name != '长') {
        expect(main.style!.fontSize, 18);
      } else {
        expect(main.style!.fontSize, lessThan(18));
      }
      // 字多时折成多行，不是一行加省略号（Text 只给省略号不给行数时会只剩一行）
      final para = tester.renderObject<RenderParagraph>(
        find.textContaining(body.substring(0, 6)),
      );
      final lines = para.text.toPlainText().length > 20 ? 2 : 1;
      expect(
        para.size.height,
        greaterThan(main.style!.fontSize! * 1.75 * (lines - 0.5)),
      );
      await tester.pumpWidget(const SizedBox());
    });
  }
}
