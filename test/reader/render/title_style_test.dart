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

    test('英文原版书的序号：Letter、Adventure 等也认；序号后面紧跟字母的不拆', () {
      expect(splitTitle('Letter IV'), (numEnd: 9, nameStart: 9));
      expect(splitTitle('Adventure III. A Case of Identity'), (
        numEnd: 13,
        nameStart: 15,
      ));
      expect(splitTitle('Chapter I. Down the Rabbit-Hole'), (
        numEnd: 9,
        nameStart: 11,
      ));
      // "Book Club""Part Lily"：book、part 后面是普通单词，不是罗马数字序号
      expect(splitTitle('Book Club'), isNull);
      expect(splitTitle('Part Lily'), isNull);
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
    test('序号和名称挨着（第192章磨铁实体番）时也分两行：名称在印章下面，字数不变', () {
      for (final style in TitleStyle.values.skip(1)) {
        final l = layoutSection(
          _chapter(['第192章磨铁实体番']),
          ReaderTypography(titleStyle: style),
          _g,
        );
        addTearDown(l.dispose);
        final p = l.paragraphs.first;
        expect(p.text, '第192章磨铁实体番', reason: '段落里记的还是原文');
        expect(p.lineCount, 2, reason: '$style');
        expect(p.lineStarts, [0, 5], reason: '$style');
        if (style != TitleStyle.seal) continue;
        expect(p.decor?.numberEnd, 5);
        final at = p.prefixLength;
        final r = sealGlyphRect(p)!;
        final name = p.painter!
            .getBoxesForSelection(
              TextSelection(baseOffset: at + 5, extentOffset: at + 6),
            )
            .first
            .toRect();
        final four = p.painter!
            .getBoxesForSelection(
              TextSelection(baseOffset: at, extentOffset: at + 4),
            )
            .map((b) => b.toRect())
            .reduce((a, b) => a.expandToInclude(b));
        expect(
          r.width,
          lessThan(four.width * 1.6),
          reason: '印章只包住序号，不跟着后面留的空变宽',
        );
        expect(
          name.top,
          greaterThanOrEqualTo(sealRectAround(r).bottom),
          reason: '名称在印章下面一行',
        );
      }
    });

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

    test('印章：序号盖进印章（记下序号到哪）；整组没有序号时改用竖线；序号和名称分两段时印章盖在序号那段', () {
      LaidOutParagraph first(List<String> titles) {
        final l = layoutSection(
          _chapter(titles),
          const ReaderTypography(titleStyle: TitleStyle.seal),
          _g,
        );
        addTearDown(l.dispose);
        return l.paragraphs.first;
      }

      final both = first(['第十四章 红岸之三']);
      expect(both.decor?.style, TitleStyle.seal);
      expect(both.decor?.numberEnd, 4);
      // 序号那一行被撑高：印章下面留出画细线的地方
      expect(
        both.lineBottoms[0] - both.lineTops[0],
        greaterThan(both.lineBottoms[1] - both.lineTops[1]),
      );
      final named = first(['红岸之三']);
      expect(named.decor?.style, TitleStyle.bar);
      expect(named.decor?.numberEnd, isNull);

      final l = layoutSection(
        _chapter(['14', '红岸之三']),
        const ReaderTypography(titleStyle: TitleStyle.seal),
        _g,
      );
      addTearDown(l.dispose);
      final a = l.paragraphs[0].decor!, b = l.paragraphs[1].decor!;
      expect((a.first, a.last, a.numberEnd), (true, false, 2));
      expect((b.first, b.last, b.numberEnd), (false, true, null));
      expect(b.style, TitleStyle.seal);
    });

    test('每本书固定一种标题样式和配色，两种样式都会出现', () {
      final looks = [for (var i = 0; i < 40; i++) titleLookForBook('book$i')];
      expect(titleLookForBook('book7'), looks[7], reason: '同一本书每次都一样');
      expect(looks.map((l) => l.style).toSet(), {
        TitleStyle.bar,
        TitleStyle.seal,
      });
      expect(looks.map((l) => l.tone).toSet().length, greaterThan(3));
      // 配色深浅跟着背景走
      const light = ReaderTypography(titleTone: 2);
      const dark = ReaderTypography(
        titleTone: 2,
        background: Color(0xFF1B1E1C),
      );
      expect(light.titleColor, titleTones[2].light);
      expect(dark.titleColor, titleTones[2].dark);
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
    test('章节最后一页正文下面放得下时记下顶边；不是章末、没有章末样式时没有', () {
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

      final l = lay(ChapterEnd.seal);
      final mark = l.pages.last.endMark;
      expect(mark, isNotNull);
      final last = l.pages.last.fragments.last;
      final p = l.paragraphs[last.para];
      expect(mark, greaterThan(last.y + p.lineBottoms.last));
      expect(
        mark! + const ReaderTypography().fontSize * chapterEndHeightEm,
        lessThanOrEqualTo(_g.body.height),
      );
      expect(lay(ChapterEnd.none).pages.last.endMark, isNull);
      expect(lay(ChapterEnd.seal, ends: false).pages.last.endMark, isNull);
      // 正文排满了最后一页：章末样式单独放到下一页上部（不省掉，免得翻过去就是下一章、看不出这章完了）
      const em = ReaderTypography();
      var checked = 0;
      for (var body = 150; body < 260 && checked < 3; body++) {
        final plain = lay(ChapterEnd.none, body: body);
        final lastFrag = plain.pages.last.fragments.last;
        final bottom =
            lastFrag.y + plain.paragraphs[lastFrag.para].lineBottoms.last;
        final room =
            bottom +
                em.fontSize * chapterEndGapEm +
                em.fontSize * chapterEndHeightEm <=
            _g.body.height;
        if (room) continue;
        checked++;
        final full = lay(ChapterEnd.seal, body: body);
        expect(full.pages.length, plain.pages.length + 1, reason: '$body 段');
        expect(full.pages.last.fragments, isEmpty);
        expect(full.pages.last.endMark, isNotNull);
        // 这一页的位置记成上一页最后一行：存进度、重新打开都回到有字的那一页
        expect(
          full.pageOf(full.pages.last.startOffset),
          lessThan(full.pages.length - 1),
        );
      }
      expect(checked, greaterThan(0));
    });
  });

  test('标题样式按书挑、章末统一；EPUB 用书籍自带样式时都不画', () {
    const s = ReaderSettings();
    final t = s.typography(Brightness.light, bookStyle: true, bookId: 'b1');
    expect((t.titleStyle, t.chapterEnd), (TitleStyle.classic, ChapterEnd.none));
    final u = s.typography(Brightness.light, bookId: 'b1');
    final look = titleLookForBook('b1');
    expect(
      (u.titleStyle, u.titleTone, u.chapterEnd),
      (look.style, look.tone, ChapterEnd.seal),
    );
    // 以前存过的标题样式不再认
    expect(
      ReaderSettings.fromJson({'titleStyle': 'center'}).toJson(),
      isNot(contains('titleStyle')),
    );
  });
}
