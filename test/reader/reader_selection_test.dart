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

  test('长按拖选：一节里连续的字（跨段、跳过图片），跨两节时前一节到末尾、后一节从开头', () {
    final paras = <({int offset, String text})?>[
      (offset: 0, text: '甲乙丙丁戊'),
      null, // 图片
      (offset: 20, text: '一二三四五'),
      (offset: 40, text: '   '),
      (offset: 50, text: '子丑寅卯'),
    ];
    final s = ReaderSelection()..addSpan(0, paras, 0, 3, 4, 2);
    expect(s.rangesOf(0, 0), [(3, 5)]);
    expect(s.rangesOf(0, 20), [(0, 5)]);
    expect(s.rangesOf(0, 40), isEmpty, reason: '只有空白的段不算');
    expect(s.rangesOf(0, 50), [(0, 2)]);
    expect(s.text, '丁戊\n一二三四五\n子丑');

    // 同一段里
    final one = ReaderSelection()..addSpan(0, paras, 2, 1, 2, 3);
    expect(one.text, '二三');

    // 跨两节
    final next = <({int offset, String text})?>[(offset: 0, text: '下一章开头')];
    final two = ReaderSelection()
      ..addSpan(0, paras, 4, 2, 1 << 30, 0)
      ..addSpan(1, next, -1, 0, 0, 3);
    expect(two.text, '寅卯\n下一章');
  });
}
