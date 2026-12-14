import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/reader/reader_chrome.dart';
import 'package:dabeidushu/features/reader/toc_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 目录编辑：改过的目录存本机，目录变了不再套用；编辑页改名、调层级、隐藏、恢复原始。
void main() {
  const source = ['白鹿原', '第一章', '第二章'];
  const rows = [
    TocEditRow('白鹿原', 1, hidden: true),
    TocEditRow('第一章 白嘉轩', 2),
    TocEditRow('第二章', 3),
  ];

  test('存了再读出来一样；原目录变了（标题、项数）就不套用', () {
    final raw = const TocEdit(rows).encode(source);
    expect(TocEdit.decode(raw, source)?.rows, rows);
    expect(TocEdit.decode(raw, ['白鹿原', '第一章', '第三章']), isNull);
    expect(TocEdit.decode(raw, [...source, '附录']), isNull);
    expect(TocEdit.decode('不是 JSON', source), isNull);
    expect(TocEdit.decode(null, source), isNull);
    expect(TocEdit.keyOf('b1'), 'toc.edit.b1');
  });

  Widget editor({
    required void Function(List<TocEditRow>) onSave,
    VoidCallback? onCancel,
  }) => MaterialApp(
    home: Scaffold(
      body: SizedBox(
        height: 600,
        child: TocEditor(
          rows: const [
            TocEditRow('序', 2),
            TocEditRow('第一章', 2),
            TocEditRow('一', 3),
          ],
          original: const [
            TocEditRow('序', 2),
            TocEditRow('第一章', 2),
            TocEditRow('一', 3),
          ],
          onSave: onSave,
          onCancel: onCancel ?? () {},
        ),
      ),
    ),
  );

  testWidgets('改名、调层级、隐藏后保存；没改时保存按钮不能点', (tester) async {
    List<TocEditRow>? saved;
    await tester.pumpWidget(editor(onSave: (r) => saved = r));
    FilledButton save() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, S.tocEditSave),
    );
    expect(save().onPressed, isNull);

    await tester.tap(find.text('第一章'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '第一章 开篇');
    await tester.tap(find.text(S.confirm));
    await tester.pumpAndSettle();
    expect(find.text('第一章 开篇'), findsOneWidget);

    // "一"往上一级、"序"藏起来
    await tester.tap(find.byTooltip(S.tocEditLevelUp).at(2));
    await tester.tap(find.byTooltip(S.tocEditHide).first);
    await tester.pumpAndSettle();
    expect(save().onPressed, isNotNull);
    await tester.tap(find.text(S.tocEditSave));
    expect(saved, const [
      TocEditRow('序', 2, hidden: true),
      TocEditRow('第一章 开篇', 2),
      TocEditRow('一', 2),
    ]);
  });

  testWidgets('恢复原始回到自动整理的样子；取消不保存', (tester) async {
    var cancelled = false;
    List<TocEditRow>? saved;
    await tester.pumpWidget(
      editor(onSave: (r) => saved = r, onCancel: () => cancelled = true),
    );
    await tester.tap(find.byTooltip(S.tocEditHide).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.tocEditRestore));
    await tester.pumpAndSettle();
    expect(find.byTooltip(S.tocEditShow), findsNothing);
    await tester.tap(find.text(S.cancel));
    expect(cancelled, isTrue);
    expect(saved, isNull);
  });

  testWidgets('编辑页也有"显示到"和分级竖线：点"1 级"折起小节，层级改了跟着重新折', (tester) async {
    await tester.pumpWidget(editor(onSave: (_) {}));
    expect(find.text(S.tocShowTo), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter is TocGuides),
      findsNWidgets(3),
    );
    await tester.tap(find.text(S.tocLevel(1)));
    await tester.pumpAndSettle();
    expect(find.text('一'), findsNothing);
    expect(find.text('第一章'), findsOneWidget);
    await tester.tap(find.text(S.tocAllLevels));
    await tester.pumpAndSettle();
    expect(find.text('一'), findsOneWidget);
  });
}
