import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/render/title_style.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';

const _g = PageGeometry(
  size: Size(393, 800),
  body: Rect.fromLTWH(24, 40, 345, 700),
);

SectionContent _chapter(List<String> titles, {int body = 3}) => SectionContent(
  index: 0,
  start: 0,
  end: 1000,
  blocks: [
    for (final (i, t) in titles.indexed)
      TextBlock(offset: i * 20, text: t, style: BlockStyle.title),
    for (var i = 0; i < body; i++)
      TextBlock(offset: 100 + i * 50, text: '正文第$i段，内容不长。'),
  ],
);

void main() {
  group('拆标题', () {
    test('序号和名称', () {
      expect(splitTitle('第十四章 红岸之三'), (numEnd: 4, nameStart: 5));
      expect(splitTitle('14 红岸之三'), (numEnd: 2, nameStart: 3));
      expect(splitTitle('第一章：风起'), (numEnd: 3, nameStart: 4));
      expect(splitTitle('Chapter 3 The Sea'), (numEnd: 9, nameStart: 10));
      // 挨着的：分不开行，但认得出序号
      expect(splitTitle('第一章风起'), (numEnd: 3, nameStart: 3));
      // 只有序号
      expect(splitTitle('第十四章'), (numEnd: 4, nameStart: 4));
      expect(splitTitle('楔子'), (numEnd: 2, nameStart: 2));
      // 没有序号
      expect(splitTitle('红岸之三'), isNull);
      expect(splitTitle('2023年的夏天'), isNull);
    });

    test('序号里的数', () {
      expect(titleNumberValue('第十四章'), 14);
      expect(titleNumberValue('第一百零三回'), 103);
      expect(titleNumberValue('第二〇二章'), 202);
      expect(titleNumberValue('Chapter 7'), 7);
      expect(titleNumberValue('第１２章'), 12);
      expect(titleNumberValue('楔子'), isNull);
      expect(chineseNumber('十'), 10);
      expect(chineseNumber('两千零五'), 2005);
      expect(chineseNumber('三万二千'), 32000);
    });
  });

  group('标题样式', () {
    test('默认样式不改标题；其他样式把序号、名称分两行，字数和阅读位置不变', () {
      final plain = layoutSection(
        _chapter(['第十四章 红岸之三']),
        const ReaderTypography(),
        _g,
      );
      addTearDown(plain.dispose);
      expect(plain.paragraphs.first.decor, isNull);
      expect(plain.paragraphs.first.lineCount, 1);

      for (final style in TitleStyle.values.skip(1)) {
        final l = layoutSection(
          _chapter(['第十四章 红岸之三']),
          ReaderTypography(titleStyle: style),
          _g,
        );
        addTearDown(l.dispose);
        final p = l.paragraphs.first;
        expect(p.decor?.style, style);
        expect(p.decor!.first && p.decor!.last, isTrue);
        expect(p.text, '第十四章 红岸之三', reason: '段落里记的还是原文');
        expect(p.lineCount, 2, reason: '$style');
        expect(p.lineStarts, [0, 5]);
        expect(p.lineOfChar(6), 1);
        expect(p.charOfLine(1), 5);
        // 正文照常
        expect(l.paragraphs[1].decor, isNull);
      }
    });

    test('大序号：右上角的数字从序号算出来；分成两段的标题（"14"一段、名称一段）一起装饰', () {
      final l = layoutSection(
        _chapter(['14', '红岸之三']),
        const ReaderTypography(titleStyle: TitleStyle.numeral),
        _g,
      );
      addTearDown(l.dispose);
      final a = l.paragraphs[0].decor!, b = l.paragraphs[1].decor!;
      expect((a.first, a.last, a.numeral), (true, false, '14'));
      expect((b.first, b.last), (false, true));
    });

    test('不在章节开头的标题、带注释的标题不装饰', () {
      final l = layoutSection(
        const SectionContent(
          index: 0,
          start: 0,
          end: 100,
          blocks: [
            TextBlock(
              offset: 0,
              text: '第一章[1]',
              style: BlockStyle.title,
              runs: [StyledRun(3, 6, RunStyle(), note: FootnoteRef('a#n'))],
            ),
            TextBlock(offset: 10, text: '正文。'),
            TextBlock(offset: 20, text: '小节', style: BlockStyle.title),
          ],
        ),
        const ReaderTypography(titleStyle: TitleStyle.bar),
        _g,
      );
      addTearDown(l.dispose);
      expect(l.paragraphs.map((p) => p.decor), everyElement(isNull));
    });
  });

  group('章末样式', () {
    test('章节最后一页正文下面放得下时记下位置；不是章末、没选样式时没有', () {
      SectionLayout lay(ChapterEnd end, {bool ends = true, int body = 3}) {
        final c = _chapter(['第一章'], body: body);
        final l = layoutSection(
          SectionContent(
            index: 0,
            start: 0,
            end: 1000,
            blocks: c.blocks,
            endsChapter: ends,
          ),
          ReaderTypography(chapterEnd: end),
          _g,
        );
        addTearDown(l.dispose);
        return l;
      }

      final l = lay(ChapterEnd.flower);
      final mark = l.pages.last.endMark;
      expect(mark, isNotNull);
      final last = l.pages.last.fragments.last;
      final p = l.paragraphs[last.para];
      expect(mark, greaterThan(last.y + p.lineBottoms.last));
      expect(lay(ChapterEnd.none).pages.last.endMark, isNull);
      expect(lay(ChapterEnd.flower, ends: false).pages.last.endMark, isNull);
      // 正文排满了最后一页：放不下就不画（不为它多出一页）
      final full = lay(ChapterEnd.flower, body: 200);
      final pages = lay(ChapterEnd.none, body: 200).pages.length;
      expect(full.pages.length, pages);
    });
  });

  test('阅读设置里存标题样式、章末样式；EPUB 用书籍自带样式时不生效', () {
    const s = ReaderSettings(
      titleStyle: TitleStyle.center,
      chapterEnd: ChapterEnd.dots,
    );
    final back = ReaderSettings.fromJson(s.toJson());
    expect(back.titleStyle, TitleStyle.center);
    expect(back.chapterEnd, ChapterEnd.dots);
    expect(
      ReaderSettings.fromJson({'titleStyle': 'nope'}).titleStyle,
      TitleStyle.classic,
    );
    final t = s.typography(Brightness.light, bookStyle: true);
    expect((t.titleStyle, t.chapterEnd), (TitleStyle.classic, ChapterEnd.none));
    final u = s.typography(Brightness.light);
    expect((u.titleStyle, u.chapterEnd), (TitleStyle.center, ChapterEnd.dots));
  });
}
