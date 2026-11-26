import 'package:dabeidushu/features/purify/purifier.dart' show objectCharacter;
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/tts/sentences.dart';
import 'package:flutter/painting.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

List<String> texts(List<Sentence> s) => [for (final x in s) x.text];

void main() {
  test('按句末标点断句，句末的引号算在这一句里', () {
    final s = splitSentences('他说：“走吧！”她点点头。真的吗？？当然……好');
    expect(texts(s), ['他说：“走吧！”', '她点点头。', '真的吗？？', '当然……', '好']);
    // 起止对应显示的文字（高亮用）
    expect(s[1].start, 8);
    expect(s[1].end, 13);
  });

  test('从段落中间开始：这一句前面的部分不读', () {
    final s = splitSentences('甲乙丙丁。戊己庚。', from: 2);
    expect(texts(s), ['丙丁。', '戊己庚。']);
    expect(s.first.start, 2);
  });

  test('太长的一句在逗号处断开，没有逗号就硬切，每句不超过 200 字', () {
    final long = '${'山' * 150}，${'水' * 150}，${'云' * 120}。';
    final s = splitSentences(long);
    expect(s.every((x) => x.end - x.start <= maxSentenceLength), isTrue);
    expect(s.first.text, endsWith('，'));
    expect(texts(s).join(), long);
    final noComma = '风' * 450;
    expect(splitSentences(noComma).map((x) => x.text.length), [200, 200, 50]);
  });

  test('被净化的一截（"广"字标记）和行内图片不读；只有标点的不读', () {
    final s = splitSentences('正文开头$objectCharacter继续。 ……“”');
    expect(texts(s), ['正文开头继续。'], reason: '后面只有标点的一截不读');
    expect(s.single.end, 8, reason: '高亮范围仍按显示的文字算（含占位）');
  });

  test('一章：只读文字块，跳过图片、分隔线、整段隐藏；可以从某一块的某个字开始', () {
    const content = SectionContent(
      index: 3,
      start: 100,
      end: 400,
      blocks: [
        TextBlock(offset: 100, text: '第三章 归来', style: BlockStyle.title),
        TextBlock(offset: 120, text: '雨停了。风还在吹。'),
        ImageBlock(offset: 150, image: ImageRef('a.png', Size(10, 10))),
        HiddenBlock(offset: 160, hidden: HiddenText('加QQ群领福利', 'x')),
        RuleBlock(offset: 170),
        TextBlock(offset: 180, text: '他回来了。'),
      ],
    );
    final all = sentencesOf(content);
    expect(texts(all), ['第三章 归来', '雨停了。', '风还在吹。', '他回来了。']);
    expect([for (final x in all) x.block], [0, 1, 1, 5]);
    expect(all[2].offset, 120);

    final from = sentencesOf(content, fromOffset: 120, fromChar: 4);
    expect(texts(from), ['风还在吹。', '他回来了。']);
  });
}
