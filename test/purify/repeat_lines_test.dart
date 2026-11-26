import 'package:dabeidushu/features/txt/chapter_indexer.dart';
import 'package:dabeidushu/features/txt/txt_reader.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';

final _labels = IndexLabels(preamble: '开头', section: (n) => '第 $n 节');

Future<List<String>> _repeats(String name) async {
  final src = await TxtSource.open('${TxtFixtures.dir}/$name.txt');
  return scanChapters(src, _labels).repeatedLines;
}

void main() {
  test('重复行：每章都有的"求月票"、一半章节有的"本书首发"识别出来；高频短对话"嗯。""是。"不算', () async {
    final lines = await _repeats('ads_repeat');
    final exp = TxtFixtures.expected('ads_repeat');
    final ads = {
      for (final a in (exp['ads'] as List).cast<Map<String, dynamic>>())
        a['text'] as String,
    };
    expect(lines.toSet(), ads);
    final keep = {
      for (final k in (exp['keep'] as List).cast<Map<String, dynamic>>())
        k['text'] as String,
    };
    expect(lines.toSet().intersection(keep), isEmpty);
  });

  test('注入广告的样本：识别出的重复行全是标注过的广告', () async {
    final lines = await _repeats('ads_injected');
    final ads = {
      for (final a
          in (TxtFixtures.expected('ads_injected')['ads'] as List)
              .cast<Map<String, dynamic>>())
        a['text'] as String,
    };
    expect(lines, isNotEmpty);
    expect(lines.toSet().difference(ads), isEmpty);
  });

  test('其他样本：不产生重复行规则（不误删正文）', () async {
    for (final name in TxtFixtures.names()) {
      const skip = {'ads_repeat', 'ads_injected', 'empty_file'};
      if (skip.contains(name)) continue;
      expect(await _repeats(name), isEmpty, reason: name);
    }
  });
}
