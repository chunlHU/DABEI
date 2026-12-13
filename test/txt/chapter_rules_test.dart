import 'package:dabeidushu/features/txt/chapter_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('句号、后引号结尾的"第N章 名称"是标题；没有分隔的同样句子是正文', () {
    for (final t in [
      '第1章 此人不太顺眼。',
      '第12章 “我不看，你走。”',
      '第三章：一切照旧……',
      '卷二 风停了。',
    ]) {
      expect(matchTitle(t), isNotNull, reason: t);
    }
    for (final t in [
      '第二节课结束后，林远一个人去了书院。',
      '第三章讲的是一个关于渡口的故事。',
      '第三回合，两人终于达成了一致',
      '1、先把米淘好。',
    ]) {
      expect(matchTitle(t), isNull, reason: t);
    }
  });

  test('卷的各种写法', () {
    for (final (t, n) in [
      ('第一卷 北雁', 1),
      ('卷一 北雁不归', 1),
      ('卷三', 3),
      ('上卷·我本放逐臣', 1),
      ('下卷·又为乱世雄', 3),
      ('Part 2 The Road', 2),
      ('Volume IV', 4),
    ]) {
      final m = matchTitle(t);
      expect(m?.kind, TitleKind.volume, reason: t);
      expect(m?.number, n, reason: t);
    }
    // 正文里像卷的开头
    for (final t in ['卷二十年前的旧账', '上部分的楼梯', '下卷帘门的时候']) {
      expect(matchTitle(t)?.kind, isNot(TitleKind.volume), reason: t);
    }
  });

  test('番外：后面跟序号或名称才算；"番外完""番外不定期更新"不算', () {
    for (final t in ['番外', '番外二', '番外1 新年', '番外：重逢', '尾声 万古云霄']) {
      expect(matchTitle(t)?.kind, TitleKind.special, reason: t);
    }
    for (final t in ['番外完=w=下一篇文见', '番外不定期更新=w=']) {
      expect(matchTitle(t), isNull, reason: t);
    }
  });

  test('纯数字标题', () {
    for (final (t, n) in [
      ('1', 1),
      ('001', 1),
      ('１２', 12),
      ('3 余温', 3),
      ('4、归途', 4),
      ('（一）', 1),
      ('(12) 夜雨', 12),
      ('二十', 20),
      ('一、关于故园', 1),
    ]) {
      final m = matchTitle(t);
      expect(m?.kind, TitleKind.numbered, reason: t);
      expect(m?.number, n, reason: t);
    }
    expect(matchTitle('2024年的冬天'), isNull);
  });

  test('目录显示名：序号写全，统一一个空格；小节照原样', () {
    for (final (t, level, want) in [
      ('卷一 北雁不归', 1, '第一卷 北雁不归'),
      ('卷三', 1, '第三卷'),
      ('上卷·我本放逐臣', 1, '上卷 我本放逐臣'),
      ('第一卷：残局', 1, '第一卷 残局'),
      ('引子 狂风起于青萍之末', 1, '引子 狂风起于青萍之末'),
      ('第1章  寒风', 2, '第1章 寒风'),
      ('第十二章风起', 2, '第十二章 风起'),
      ('12、名称', 2, '第12章 名称'),
      ('007', 2, '第7章'),
      ('一、关于故园', 2, '第一章 关于故园'),
      ('（一）', 3, '（一）'),
      ('楔子', 2, '楔子'),
      ('Chapter 3 Home', 2, 'Chapter 3 Home'),
    ]) {
      expect(tocDisplayTitle(t, level), want, reason: t);
    }
  });

  test('正文从哪开始：卷、章、楔子引子序章算；文案、前言、内容提要不算', () {
    for (final t in ['第一卷 残局', '卷一', '上卷·名称', '第1章 寒风', '楔子', '引子 风起', '序章']) {
      expect(isStoryStartTitle(t), isTrue, reason: t);
    }
    for (final t in ['文案', '前言', '内容提要', '出版说明', '作者简介', '版权信息']) {
      expect(isStoryStartTitle(t), isFalse, reason: t);
    }
  });
}
