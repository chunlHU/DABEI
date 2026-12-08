import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/notes/note_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// PDF 笔记的原文誊写：默认两行，长的可以展开、收起；短的不出按钮。
void main() {
  Future<void> show(WidgetTester tester, String text) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          child: TranscriptText(text, style: const TextStyle(fontSize: 14)),
        ),
      ),
    ),
  );

  testWidgets('长的默认两行，点"展开"全显示，再点"收起"', (tester) async {
    await show(tester, List.filled(20, '第一行的原文誊写内容').join('\n'));
    Text body() => tester.widget<Text>(find.byType(Text).first);
    expect(body().maxLines, 2);
    await tester.tap(find.text(S.noteTranscriptMore));
    await tester.pump();
    expect(body().maxLines, isNull);
    await tester.tap(find.text(S.noteTranscriptLess));
    await tester.pump();
    expect(body().maxLines, 2);
  });

  testWidgets('两行放得下就没有按钮', (tester) async {
    await show(tester, '一句短的');
    expect(find.text(S.noteTranscriptMore), findsNothing);
  });
}
