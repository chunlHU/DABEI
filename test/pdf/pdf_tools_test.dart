import 'package:dabeidushu/app/sheet_parts.dart';
import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/pdf/pdf_ink.dart';
import 'package:dabeidushu/features/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// PDF 编辑工具栏的摆放、设置面板里的名字不折行
void main() {
  Widget bar({required bool vertical, PdfTool? tool}) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomRight,
        child: PdfToolBar(
          tool: tool,
          vertical: vertical,
          expanded: true,
          opacity: 1,
          background: Colors.white,
          foreground: Colors.black,
          pen: InkPens.colors.first,
          penWidth: InkPens.widths.first,
          onTool: (_) {},
          onExpand: null,
          onPen: (_) {},
          onPenWidth: (_) {},
        ),
      ),
    ),
  );

  testWidgets('竖向：工具上下排成一列；横向：左右排成一行，套索在框选后面', (tester) async {
    await tester.pumpWidget(bar(vertical: true));
    final select = find.bySemanticsLabel(S.pdfToolSelect);
    final lasso = find.bySemanticsLabel(S.pdfToolLasso);
    final pen = find.bySemanticsLabel(S.pdfToolPen);
    expect(tester.getCenter(select).dx, tester.getCenter(lasso).dx);
    expect(
      tester.getCenter(lasso).dy,
      greaterThan(tester.getCenter(select).dy),
    );
    expect(tester.getCenter(pen).dy, greaterThan(tester.getCenter(lasso).dy));

    await tester.pumpWidget(bar(vertical: false));
    expect(tester.getCenter(select).dy, tester.getCenter(lasso).dy);
    expect(
      tester.getCenter(lasso).dx,
      greaterThan(tester.getCenter(select).dx),
    );
    expect(tester.getCenter(pen).dx, greaterThan(tester.getCenter(lasso).dx));
  });

  testWidgets('横向用涂鸦笔：颜色、粗细横着一排，在按钮上面', (tester) async {
    await tester.pumpWidget(bar(vertical: false, tool: PdfTool.pen));
    final pen = tester.getRect(find.bySemanticsLabel(S.pdfToolPen));
    final palette = tester.getRect(find.byType(Flex).last);
    expect(palette.bottom, lessThanOrEqualTo(pen.top));
    expect(palette.width, greaterThan(palette.height));
  });

  testWidgets('设置面板的名字一行放下：长名字不折成两行', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: Column(
              children: [
                SheetRow(labelWidth: 84, label: '自动阅读速度', child: SizedBox()),
                SheetRow(label: '工具透明度', child: SizedBox()),
              ],
            ),
          ),
        ),
      ),
    );
    for (final label in ['自动阅读速度', '工具透明度']) {
      final size = tester.getSize(find.text(label));
      // 13 号字一行高不过 20；折行了会翻倍
      expect(size.height, lessThan(22), reason: label);
    }
  });
}
