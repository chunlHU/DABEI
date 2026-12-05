import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  testWidgets('删掉的书：笔记还在，书名照样显示，收在最下面的"已删除的书"里', (tester) async {
    await app.addBook('a', '星海', author: '林远舟');
    await app.addBook('b', '旧梦', author: '沈溪');
    final notes = NoteRepository(app.db, app.paths);
    for (final id in ['a', 'b', 'b']) {
      await notes.add(
        bookId: id,
        kind: NoteKind.text,
        anchor: const NoteAnchor(
          start: ParaPosition(0, 0, 10),
          end: ParaPosition(0, 4, 10),
        ),
        quote: '原文',
        body: '想法',
      );
    }
    await BookRepository(app.db, app.paths).delete('b', deleteFile: true);

    await app.pump(tester);
    final nav = find.byType(NavigationBar);
    await tester.tap(find.descendant(of: nav, matching: find.text(S.tabNotes)));
    await tester.pumpAndSettle();

    expect(find.text('星海'), findsWidgets); // 书名和封面上各一个
    expect(find.text(S.notesGoneBooks(1)), findsOneWidget);
    expect(find.text(S.notesGoneBooksHint(2)), findsOneWidget);
    expect(find.text('旧梦'), findsNothing, reason: '默认收起');
    expect(
      tester.getTopLeft(find.text(S.notesGoneBooks(1))).dy,
      greaterThan(tester.getTopLeft(find.text('星海').first).dy),
    );

    await tester.tap(find.text(S.notesGoneBooks(1)));
    await tester.pumpAndSettle();
    expect(find.text('旧梦'), findsWidgets);
    expect(find.text('沈溪'), findsWidgets);
    expect(find.text(S.notesBookMissing), findsNothing);
    expect(find.text(S.notesBookRemoved), findsOneWidget);
    // 每本书还能展开看笔记
    final before = find.textContaining('想法').evaluate().length;
    await tester.tap(find.text('旧梦').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('想法').evaluate().length, greaterThan(before));

    await app.unmount(tester);
  });
}
