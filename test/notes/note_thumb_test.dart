import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/app/theme.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/note_image.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

// PDF 摘录笔记：誊写过以后原图缩成小图，点开看大图
void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  Note pdfNote(String quote) => Note(
    id: 'n1',
    bookId: 'b1',
    kind: 'text',
    locator: jsonEncode(
      NoteAnchor.pdfRegion(0, const Rect.fromLTWH(0.1, 0.1, 0.5, 0.1)).toJson(),
    ),
    quote: quote,
    tags: '["摘录"]',
    createdAt: 1,
    updatedAt: 1,
  );

  test('有誊写的 PDF 摘录才缩成小图', () {
    expect(noteImageAsThumb(pdfNote('框住的字')), isTrue);
    expect(noteImageAsThumb(pdfNote('  ')), isFalse);
  });

  testWidgets('点小图弹出大图，点一下关掉', (tester) async {
    final note = pdfNote('框住的字');
    final png = File('assets/fonts/names/song.png').readAsBytesSync();
    File(app.paths.abs(NoteRepository.imagePathFor(note.id)))
      ..createSync(recursive: true)
      ..writeAsBytesSync(png);
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          theme: ThemeData(extensions: [Palette.light]),
          home: Scaffold(body: Center(child: NoteThumb(note))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NoteImage), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(S.noteImagePreview));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byType(NoteImage), findsNWidgets(2));
    // 铺满整个屏幕
    expect(
      tester.getSize(find.byType(InteractiveViewer)),
      tester.view.physicalSize / tester.view.devicePixelRatio,
    );
    await tester.tapAt(const Offset(5, 300));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });
}
