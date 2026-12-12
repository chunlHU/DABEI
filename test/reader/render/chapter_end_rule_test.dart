import 'package:dabeidushu/features/reader/render/chapter_end_rule.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:flutter/painting.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

/// 章末只画在一章正文的结尾：封面、扉页、目录、插图页、版权页不画
void main() {
  TextBlock p(String text, {BlockStyle style = BlockStyle.body}) =>
      TextBlock(offset: 0, text: text, style: style);
  final prose = '子曰：“学而时习之，不亦说乎？有朋自远方来，不亦乐乎？人不知而不愠，不亦君子乎？”' * 2;

  test('有一段正文：画', () {
    expect(
      wantsChapterEnd([p('学而', style: BlockStyle.title), p(prose)]),
      isTrue,
    );
  });

  test('封面、插图页（只有图片）、整本是图片的 MOBI：不画', () {
    const img = ImageBlock(offset: 0, image: ImageRef('a.jpg', Size(10, 10)));
    expect(wantsChapterEnd([img]), isFalse);
    expect(wantsChapterEnd([img, p('￼')]), isFalse);
    expect(wantsChapterEnd([img, p('图一　远山')]), isFalse);
  });

  test('扉页（整页居中）、几行字的献词页：不画', () {
    const center = BlockStyle(centerPage: true);
    expect(
      wantsChapterEnd([
        p('大备读书　·　公版书库', style: center),
        p('论语', style: center),
        p('孔子及其弟子', style: center),
      ]),
      isFalse,
    );
    expect(wantsChapterEnd([p('献给我的母亲')]), isFalse);
  });

  test('目录页：大部分段落是目录里的章节名', () {
    final titles = ['学而第一', '为政第二', '八佾第三', '里仁第四', '公冶长第五'];
    expect(
      wantsChapterEnd([
        p('目录'),
        for (final t in titles) p(t),
      ], tocTitles: titles),
      isFalse,
    );
    // 带页码、点线的目录行也认得出
    expect(
      wantsChapterEnd([
        p('目　录'),
        for (final (i, t) in titles.indexed) p('$t……${i * 12 + 1}'),
      ], tocTitles: titles),
      isFalse,
    );
    // 正文里提到一个章节名不算
    expect(
      wantsChapterEnd([
        p('学而第一', style: BlockStyle.title),
        p(prose),
      ], tocTitles: titles),
      isTrue,
    );
  });

  test('版权页：不画', () {
    expect(
      wantsChapterEnd([
        p('图书在版编目（CIP）数据'),
        p(
          '书名　出版社　2020 年 5 月第 1 版　印数 1-5000 册　定价 39.00 元　'
          '版权所有，侵权必究。ISBN 978-7-0000-0000-0',
        ),
      ]),
      isFalse,
    );
  });

  test('英文正文里的 principal、participate 不算版权页（CIP 只认单独的大写词）', () {
    const english =
        'The principal object of his visit was to participate in the '
        'festivities, and he was not at all disposed to anticipate trouble. ';
    expect(
      wantsChapterEnd([
        p('Chapter I', style: BlockStyle.title),
        p(english * 3),
      ]),
      isTrue,
    );
    expect(
      wantsChapterEnd([p('Library of Congress CIP data'), p(english * 3)]),
      isFalse,
    );
  });
}
