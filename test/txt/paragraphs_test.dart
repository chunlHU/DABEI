import 'package:dabeidushu/features/txt/chapter_indexer.dart';
import 'package:dabeidushu/features/txt/txt_paragraphs.dart';
import 'package:dabeidushu/features/txt/txt_reader.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';

final _labels = IndexLabels(preamble: '开头', section: (n) => '第 $n 节');

/// 按章节读出全书、整理段落，去掉标题，返回全部正文段落
Future<List<TxtParagraph>> _allParagraphs(String name) async {
  final src = await TxtSource.open('${TxtFixtures.dir}/$name.txt');
  final index = scanChapters(src, _labels);
  final tidy = ParagraphTidy();
  final out = <TxtParagraph>[];
  for (final c in index.chapters) {
    final w = await readTxtRange(src, c.start, c.end);
    out.addAll(
      tidy.tidy(w.lines).where((p) => p.offset != c.start || c.title == '开头'),
    );
  }
  return out;
}

void main() {
  for (final name in [
    'hard_wrap_30',
    'hard_wrap_35_noindent',
    'messy_whitespace',
  ]) {
    test('段落整理：$name', () async {
      final exp = TxtFixtures.expected(name);
      final paras = await _allParagraphs(name);
      final samples = [
        for (final s in exp['sample_paragraphs'] as List<dynamic>) '$s',
      ];
      expect(paras.take(samples.length).map((p) => p.text).toList(), samples);
      final count = exp['paragraph_count'] as int;
      // 硬换行时，偶尔有段落最后一行正好写满一行，会和下一段接在一起；允许 2% 的误差
      expect(paras.length, inInclusiveRange((count * 0.98).floor(), count));
    });
  }

  test('普通书不会被误判为硬换行', () async {
    for (final name in [
      'std_chinese_gbk',
      'std_arabic_utf8',
      'ads_injected',
      'english_chapters',
    ]) {
      final src = await TxtSource.open('${TxtFixtures.dir}/$name.txt');
      final w = await readTxtRange(src, src.bomLength, src.length);
      final tidy = ParagraphTidy()..tidy(w.lines);
      expect(tidy.wrapWidth, isNull, reason: name);
    }
  });

  test('段落偏移量是第一行的偏移量；英文硬换行合并时补空格', () {
    final lines = [
      for (final (i, t) in [
        'The quick brown fox jumps over',
        'the lazy dog and keeps running',
        'until the end of the long road.',
        '',
        'Another paragraph starts here and',
        'goes on for another line or two.',
        'Short.',
        'A third paragraph is long enough',
        'to wrap around one more time ok',
        'and ends here.',
      ].indexed)
        TxtLine(i * 40, t),
    ];
    // 英文按单词换行，行长不固定，检测不出来；这里直接指定宽度，只测合并逻辑
    final paras = (ParagraphTidy()..wrapWidth = 30).tidy(lines);
    expect(paras.first.offset, 0);
    expect(
      paras.first.text,
      'The quick brown fox jumps over the lazy dog and keeps running until the end of the long road.',
    );
    expect(paras[1].offset, 160);
  });
}
