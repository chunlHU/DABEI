import 'package:dabeidushu/features/reader/reader_selection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const para = '第一句。第二句！第三句？';

  test('点一下没选中的字：选中那一句', () {
    final s = ReaderSelection()..toggleAt(0, 100, para, 5);
    expect(s.rangesOf(0, 100), [(4, 8)]);
    expect(s.text, '第二句！');
    expect(s.length, 4);
  });

  test('再点已选中的句子：取消这一句；接着点别的句子，连在一起的合并', () {
    final s = ReaderSelection()
      ..toggleAt(0, 100, para, 0)
      ..toggleAt(0, 100, para, 9);
    expect(s.rangesOf(0, 100), [(0, 4), (8, 12)]);
    expect(s.text, '第一句。……第三句？');
    s.toggleAt(0, 100, para, 5);
    expect(s.rangesOf(0, 100), [(0, para.length)]);
    // 整段选上后点第二句：剩第一句和第三句
    s.toggleAt(0, 100, para, 5);
    expect(s.rangesOf(0, 100), [(0, 4), (8, 12)]);
    s
      ..toggleAt(0, 100, para, 1)
      ..toggleAt(0, 100, para, 9);
    expect(s.isEmpty, isTrue);
  });

  test('可以选几段、跨章节；文字按章节和段落顺序，段与段之间换行', () {
    final s = ReaderSelection()
      ..addParagraph(1, 50, '后一章的一段。')
      ..addParagraph(0, 300, '第二段。')
      ..addParagraph(0, 100, '第一段。');
    expect(
      [for (final p in s.pieces) (p.section, p.offset)],
      [(0, 100), (0, 300), (1, 50)],
    );
    expect(s.text, '第一段。\n第二段。\n后一章的一段。');
    expect(s.contains(0, 300, 1), isTrue);
    expect(s.contains(0, 200, 1), isFalse);
  });

  test('长按选一句；和已选的连在一起时合并', () {
    final s = ReaderSelection()
      ..addSentence(0, 100, para, 1)
      ..addSentence(0, 100, para, 5);
    expect(s.rangesOf(0, 100), [(0, 8)]);
  });

  test('复制一份互不影响（拖动时预览用）', () {
    final s = ReaderSelection()..addParagraph(0, 100, para);
    final c = s.copy()..removeSentence(0, 100, 0);
    expect(s.rangesOf(0, 100), [(0, para.length)]);
    expect(c.rangesOf(0, 100), [(4, para.length)]);
  });
}
