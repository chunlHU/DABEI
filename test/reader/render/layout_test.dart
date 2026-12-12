import 'dart:math';

import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

const _geometry = PageGeometry(
  size: Size(390, 840),
  body: Rect.fromLTRB(24, 60, 366, 800),
);
const _t = ReaderTypography();

SectionContent _content({
  int paragraphs = 40,
  bool title = true,
  String? heading,
}) {
  final paras = <({int offset, String text})>[];
  var offset = 1000;
  if (title) {
    paras.add((offset: offset, text: '第十二章 风起青石镇'));
    offset += 30;
  }
  for (var i = 0; i < paragraphs; i++) {
    // 段落长短不一，有的一行、有的跨好几行
    final text = '第${i + 1}段。${'林远站在青石镇，抬头望向远处的灯火。' * (1 + i % 7)}';
    paras.add((offset: offset, text: text));
    offset += text.length * 3 + 1;
  }
  return SectionContent.txt(
    index: 12,
    start: 1000,
    end: offset,
    paragraphs: paras,
    titles: title ? const {0} : const {},
    heading: heading,
  );
}

/// 每一段的每一行恰好出现一次，顺序不变。
void _expectCoversAll(SectionLayout layout) {
  final seen = <String>[];
  for (final page in layout.pages) {
    for (final f in page.fragments) {
      for (var line = f.firstLine; line <= f.lastLine; line++) {
        seen.add('${f.para}:$line');
      }
    }
  }
  expect(seen, [
    for (var k = 0; k < layout.paragraphs.length; k++)
      for (var line = 0; line < layout.paragraphs[k].lineCount; line++)
        '$k:$line',
  ]);
}

void main() {
  test('分页覆盖全部文字：每一段的每一行恰好出现一次，顺序不变', () {
    final layout = layoutSection(_content(), _t, _geometry);
    addTearDown(layout.dispose);
    expect(layout.pageCount, greaterThan(3));
    final seen = <String>[];
    for (final page in layout.pages) {
      for (final f in page.fragments) {
        for (var line = f.firstLine; line <= f.lastLine; line++) {
          seen.add('${f.para}:$line');
        }
      }
    }
    final expected = [
      for (var k = 0; k < layout.paragraphs.length; k++)
        for (var line = 0; line < layout.paragraphs[k].lineCount; line++)
          '$k:$line',
    ];
    expect(seen, expected);
  });

  test('每页的内容都放得下正文区域', () {
    final layout = layoutSection(_content(), _t, _geometry);
    addTearDown(layout.dispose);
    for (final page in layout.pages) {
      for (final f in page.fragments) {
        final p = layout.paragraphs[f.para];
        final bottom =
            f.y + p.lineBottoms[f.lastLine] - p.lineTops[f.firstLine];
        expect(bottom, lessThanOrEqualTo(_geometry.body.height + 0.5));
      }
    }
  });

  test('记住每一页的页首位置，再按这个位置找回来，一定是同一页（精确还原阅读位置）', () {
    final layout = layoutSection(_content(), _t, _geometry);
    addTearDown(layout.dispose);
    for (final page in layout.pages) {
      expect(
        layout.pageOf(page.startOffset, page.startChar),
        page.index,
        reason: '第 ${page.index} 页',
      );
    }
  });

  test('有页从段落中间开始（段落跨页），这种页的位置也能精确还原', () {
    final layout = layoutSection(_content(), _t, _geometry);
    addTearDown(layout.dispose);
    final midParagraph = layout.pages.where((p) => p.startChar > 0).toList();
    expect(midParagraph, isNotEmpty);
    for (final page in midParagraph) {
      // 只按段落找会回到上一页
      expect(layout.pageOf(page.startOffset), lessThan(page.index));
      expect(layout.pageOf(page.startOffset, page.startChar), page.index);
    }
  });

  test('段落字数变了（换编码）按比例换算到对应的页', () {
    final layout = layoutSection(_content(), _t, _geometry);
    addTearDown(layout.dispose);
    final page = layout.pages.firstWhere((p) => p.startChar > 0);
    final p = layout.paragraphs.firstWhere((x) => x.offset == page.startOffset);
    expect(
      layout.pageOf(page.startOffset, page.startChar * 2, p.text.length * 2),
      page.index,
    );
  });

  test('标题不会孤零零地留在页底', () {
    final content = SectionContent.txt(
      index: 0,
      start: 0,
      end: 99999,
      paragraphs: [
        for (var i = 0; i < 60; i++)
          (
            offset: i * 100,
            text: i % 9 == 8 ? '第${i ~/ 9}章 标题' : '正文${'内容' * (5 + i % 11)}',
          ),
      ],
      titles: {
        for (var i = 0; i < 60; i++)
          if (i % 9 == 8) i,
      },
    );
    final layout = layoutSection(content, _t, _geometry);
    addTearDown(layout.dispose);
    for (final page in layout.pages.take(layout.pageCount - 1)) {
      final last = layout.paragraphs[page.fragments.last.para];
      expect(last.isTitle, isFalse, reason: '第 ${page.index} 页最后是标题');
    }
  });

  test('原文没有标题行时补一个标题，标题不对应原文位置', () {
    final layout = layoutSection(
      _content(title: false, heading: '第 3 节'),
      _t,
      _geometry,
    );
    addTearDown(layout.dispose);
    expect(layout.paragraphs.first.generated, isTrue);
    expect(layout.paragraphs.first.text, '第 3 节');
    // 第一页的位置记为第一段正文的开头
    expect(layout.pages.first.startOffset, 1000);
    expect(layout.pages.first.startChar, 0);
  });

  test('首行缩进两个字：位置按原文计算，不算缩进', () {
    final layout = layoutSection(
      _content(paragraphs: 1, title: false),
      _t,
      _geometry,
    );
    addTearDown(layout.dispose);
    final p = layout.paragraphs.single;
    expect(p.indent, 2);
    expect(p.charOfLine(0), 0);
    expect(p.lineOfChar(0), 0);
  });

  test('整段西文的首行缩进短一些（约 1.2 个字宽），中文段落仍是两个字', () {
    const t = ReaderTypography(letterSpacing: 0);
    final layout = layoutSection(
      SectionContent(
        index: 0,
        start: 0,
        end: 400,
        blocks: [
          const TextBlock(
            offset: 0,
            text:
                'It is a truth universally acknowledged, that a single man '
                'in possession of a good fortune, must be in want of a wife.',
          ),
          TextBlock(offset: 200, text: '林远站在青石镇，抬头望向远处的灯火。' * 3),
        ],
      ),
      t,
      _geometry,
    );
    addTearDown(layout.dispose);
    double x(LaidOutParagraph p) => p.painter!
        .getOffsetForCaret(TextPosition(offset: p.prefixLength), Rect.zero)
        .dx;
    expect(x(layout.paragraphs[0]), closeTo(1.2 * t.fontSize, 0.5));
    expect(x(layout.paragraphs[1]), closeTo(2 * t.fontSize, 0.5));
  });

  test('首行缩进在两端对齐时也看得见（以前段首的全角空格被压成 0 宽）', () {
    for (final justify in [true, false]) {
      final t = ReaderTypography(justify: justify, letterSpacing: 0);
      final layout = layoutSection(
        _content(paragraphs: 3, title: false),
        t,
        _geometry,
      );
      addTearDown(layout.dispose);
      for (final p in layout.paragraphs) {
        final x = p.painter!
            .getOffsetForCaret(TextPosition(offset: p.prefixLength), Rect.zero)
            .dx;
        expect(x, closeTo(2 * t.fontSize, 0.5), reason: 'justify=$justify');
        // 第二行顶格
        final second = p.painter!
            .getOffsetForCaret(TextPosition(offset: p.lineStarts[1]), Rect.zero)
            .dx;
        expect(second, closeTo(0, 0.5));
      }
    }
  });

  test('行首、行尾的字不加中西文间距：每一行左边都对齐，右边不超出', () {
    // 每段开头"第N段"：第和数字之间本来要留空，放在行首就不留（否则整行右移）
    final layout = layoutSection(
      _content(paragraphs: 12, title: false),
      const ReaderTypography(indent: 0, letterSpacing: 0),
      _geometry,
    );
    addTearDown(layout.dispose);
    final width = _geometry.body.width;
    for (final p in layout.paragraphs) {
      for (final m in p.painter!.computeLineMetrics()) {
        expect(m.left, closeTo(0, 0.5));
        expect(m.left + m.width, lessThanOrEqualTo(width + 0.5));
      }
    }
  });

  test('标题折行时两行差不多长（不会最后一行只剩一两个字）', () {
    const title = '第十二章 风起青石镇，少年林远背着行囊走出了家门';
    final content = SectionContent.txt(
      index: 1,
      start: 0,
      end: 100,
      paragraphs: [(offset: 0, text: title)],
      titles: const {0},
    );
    final layout = layoutSection(content, _t, _geometry);
    addTearDown(layout.dispose);
    final p = layout.paragraphs.single;
    final lines = p.painter!.computeLineMetrics();
    expect(lines.length, 2);
    expect(
      (lines[0].width - lines[1].width).abs(),
      lessThan(_t.fontSize * _t.titleScale * 2.5),
    );
    expect(p.width, lessThan(_geometry.body.width));
  });

  test('一页只有一张图时上下居中', () {
    const content = SectionContent(
      index: 1,
      start: 0,
      end: 3,
      blocks: [ImageBlock(offset: 0, image: ImageRef('a.png', Size(300, 200)))],
    );
    final layout = layoutSection(content, _t, _geometry);
    addTearDown(layout.dispose);
    final f = layout.pages.single.fragments.single;
    expect(f.y, closeTo((_geometry.body.height - 200) / 2, 0.5));
  });

  test('空章节也有一页', () {
    final layout = layoutSection(
      const SectionContent(index: 0, start: 0, end: 0, blocks: []),
      _t,
      _geometry,
    );
    addTearDown(layout.dispose);
    expect(layout.pageCount, 1);
  });
  test('按打开位置分页：位置不在原来的页首时，在那一行换页，页面从那个字开始', () {
    final plain = layoutSection(_content(), _t, _geometry);
    addTearDown(plain.dispose);
    // 找一个不在页首的行：某一页中间一段的第 2 行
    final page = plain.pages[2];
    final f = page.fragments.firstWhere((f) => f.lastLine > f.firstLine);
    final para = plain.paragraphs[f.para];
    final char = para.charOfLine(f.firstLine + 1);
    final anchor = ParaPosition(para.offset, char, para.text.length);
    expect(plain.startsPageAt(anchor.offset, anchor.char, anchor.len), isFalse);

    final anchored = layoutSection(_content(), _t, _geometry, anchor: anchor);
    addTearDown(anchored.dispose);
    expect(
      anchored.startsPageAt(anchor.offset, anchor.char, anchor.len),
      isTrue,
    );
    final target = anchored.pages[anchored.pageOf(anchor.offset, char)];
    expect((target.startOffset, target.startChar), (para.offset, char));
    // 后面照常分页，全书的字一个不少
    _expectCoversAll(anchored);
    // 打开位置之前的页和原来一样，只是换页处那一页没排满
    for (var i = 0; i < target.index - 1; i++) {
      expect(anchored.pages[i].startOffset, plain.pages[i].startOffset);
      expect(anchored.pages[i].startChar, plain.pages[i].startChar);
    }
  });

  test('打开位置已经是页首：分页和不指定位置时完全一样', () {
    final plain = layoutSection(_content(), _t, _geometry);
    addTearDown(plain.dispose);
    for (final page in plain.pages) {
      final anchored = layoutSection(
        _content(),
        _t,
        _geometry,
        anchor: ParaPosition(page.startOffset, page.startChar),
      );
      expect(
        [for (final p in anchored.pages) (p.startOffset, p.startChar)],
        [for (final p in plain.pages) (p.startOffset, p.startChar)],
        reason: '第 ${page.index} 页',
      );
      anchored.dispose();
    }
  });

  test('打开位置在补出来的标题之后：标题不会单独占一页', () {
    final content = _content(title: false, heading: '第 3 节');
    final first = content.textBlocks.firstWhere((b) => !b.generated);
    final layout = layoutSection(
      content,
      _t,
      _geometry,
      anchor: ParaPosition(first.offset),
    );
    addTearDown(layout.dispose);
    final page0 = layout.pages.first;
    expect(layout.paragraphs[page0.fragments.first.para].generated, isTrue);
    expect(page0.fragments.length, greaterThan(1));
    expect(page0.startOffset, first.offset);
  });

  test('图片：太宽缩到页宽、比一页还高缩到一页；分隔线占一行；行内小图跟字一样高', () {
    const content = SectionContent(
      index: 0,
      start: 0,
      end: 100,
      blocks: [
        TextBlock(offset: 0, text: '开头'),
        ImageBlock(offset: 3, image: ImageRef('wide', Size(1200, 600))),
        ImageBlock(offset: 5, image: ImageRef('tall', Size(400, 4000))),
        RuleBlock(offset: 7),
        TextBlock(
          offset: 9,
          text: '生僻字\uFFFC在这里',
          runs: [
            StyledRun(3, 4, RunStyle(), image: ImageRef('zi', Size(40, 40))),
          ],
        ),
      ],
    );
    final layout = layoutSection(content, _t, _geometry);
    addTearDown(layout.dispose);
    final body = _geometry.body;
    final wide = layout.paragraphs[1].imageSize!;
    expect(wide.width, closeTo(body.width, 0.01));
    expect(wide.height, closeTo(body.width / 2, 0.01));
    final tall = layout.paragraphs[2].imageSize!;
    expect(tall.height, closeTo(body.height, 0.01));
    expect(layout.paragraphs[3].isRule, isTrue);
    final inline = layout.paragraphs[4];
    expect(inline.inlineImages.single.key, 'zi');
    // 第一个占位是首行缩进，图片是最后一个
    expect(inline.inlines, hasLength(2));
    final box = inline.painter!.inlinePlaceholderBoxes!.last;
    expect(box.bottom - box.top, closeTo(_t.fontSize * 1.2, 0.01));
    // 每页都放得下；高图单独一页
    _expectCoversAll(layout);
    final tallPage = layout.pages.firstWhere(
      (pg) => pg.fragments.any((f) => f.para == 2),
    );
    expect(tallPage.fragments, hasLength(1));
  });

  test('段前段后间距取较大的（和网页一样）；小标题前面留出空白', () {
    const content = SectionContent(
      index: 0,
      start: 0,
      end: 100,
      blocks: [
        TextBlock(offset: 0, text: '正文一'),
        TextBlock(
          offset: 4,
          text: '小标题',
          style: BlockStyle(role: BlockRole.heading, before: 2),
        ),
        TextBlock(offset: 8, text: '正文二', style: BlockStyle(after: 3)),
        TextBlock(offset: 12, text: '正文三', style: BlockStyle(before: 1)),
      ],
    );
    final layout = layoutSection(content, _t, _geometry);
    addTearDown(layout.dispose);
    final f = layout.pages.single.fragments;
    double bottom(int k) {
      final p = layout.paragraphs[k];
      return f[k].y + p.lineBottoms.last - p.lineTops.first;
    }

    expect(f[1].y - bottom(0), closeTo(2 * _t.fontSize, 0.01));
    expect(f[3].y - bottom(2), closeTo(3 * _t.fontSize, 0.01));
  });

  testWidgets('分片排版：结果和一次排完完全一样；翻页动画进行时暂停', (tester) async {
    final content = _content(paragraphs: 120);
    final whole = layoutSection(content, _t, _geometry);
    addTearDown(whole.dispose);
    // 模拟翻页动画：有动画帧回调时，空闲任务不执行
    var animating = true;
    void tick(Duration _) {
      if (animating) SchedulerBinding.instance.scheduleFrameCallback(tick);
    }

    SchedulerBinding.instance.scheduleFrameCallback(tick);
    SectionLayout? sliced;
    var cpu = -1;
    final f = layoutSectionSliced(
      content,
      _t,
      _geometry,
      slice: const Duration(microseconds: 300),
      cpuMs: (ms) => cpu = ms,
    ).then((l) => sliced = l);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(sliced, isNull, reason: '动画进行中不排版');
    animating = false;
    // 动画结束后（最后一帧画完）开始排，片与片之间让出主线程
    for (var i = 0; i < 2000 && sliced == null; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    await f;
    addTearDown(sliced!.dispose);
    expect(cpu, greaterThanOrEqualTo(0));
    expect(
      [
        for (final p in sliced!.pages)
          (p.startOffset, p.startChar, p.fragments.length),
      ],
      [
        for (final p in whole.pages)
          (p.startOffset, p.startChar, p.fragments.length),
      ],
    );
  });

  test('按坐标找段落：点在一行字上返回段落和第几个字，点在空白处返回 null', () {
    final layout = layoutSection(_content(), _t, _geometry);
    addTearDown(layout.dispose);
    final page = layout.pages[1];
    final f = page.fragments.firstWhere(
      (f) => !layout.paragraphs[f.para].isTitle,
    );
    final p = layout.paragraphs[f.para];
    final body = _geometry.body;
    // 这段第一行的开头附近
    final y =
        body.top +
        f.y +
        (p.lineBottoms[f.firstLine] - p.lineTops[f.firstLine]) / 2;
    final hit = layout.hitTest(
      page,
      Offset(body.left + p.left + _t.fontSize * 2.5, y),
    )!;
    expect(hit.$1, f.para);
    expect(
      hit.$2,
      inInclusiveRange(
        p.charOfLine(f.firstLine),
        p.charOfLine(f.firstLine) + 4, // 两端对齐时字间距会拉开
      ),
    );
    expect(layout.hitTest(page, Offset(body.left, body.bottom + 20)), isNull);
  });

  test('"广"字标记：整段标记占一行高、点它附近能找到；段内标记也能找到', () {
    const content = SectionContent(
      index: 0,
      start: 0,
      end: 100,
      blocks: [
        TextBlock(offset: 0, text: '正文。'),
        HiddenBlock(
          offset: 5,
          hidden: HiddenText('天才一秒记住本站', 'builtin:promo-line'),
        ),
        TextBlock(
          offset: 20,
          text: '前面\uFFFC后面',
          runs: [StyledRun(2, 3, RunStyle(), hidden: HiddenText('广告一截', 'x'))],
        ),
      ],
    );
    final layout = layoutSection(content, _t, _geometry);
    addTearDown(layout.dispose);
    final page = layout.pages.single;
    final body = _geometry.body;
    final f = page.fragments.firstWhere(
      (f) => layout.paragraphs[f.para].hidden != null,
    );
    final d = _t.fontSize * markerEm;
    expect(layout.paragraphs[f.para].lineBottoms.single, closeTo(d, 0.01));
    final hit = layout.markerAt(
      page,
      Offset(body.left + d / 2, body.top + f.y + d / 2),
    );
    expect(hit?.text, '天才一秒记住本站');
    // 段内标记
    final g = page.fragments.firstWhere(
      (f) => layout.paragraphs[f.para].text.contains('后面'),
    );
    final p = layout.paragraphs[g.para];
    final box = p.painter!.inlinePlaceholderBoxes!.last;
    final center =
        box.toRect().center +
        Offset(body.left + p.left, body.top + g.y - p.lineTops[g.firstLine]);
    expect(layout.markerAt(page, center)?.text, '广告一截');
    expect(
      layout.markerAt(page, Offset(body.right - 5, body.bottom - 5)),
      isNull,
    );
  });

  test('注释标记：第一个字换成圆圈，其余的字不占地方；下标和原文一致；点圆圈附近能找到', () {
    const note = FootnoteRef('a.xhtml#n1', '注释内容');
    const content = SectionContent(
      index: 0,
      start: 0,
      end: 100,
      blocks: [
        TextBlock(
          offset: 0,
          text: '城门[12]开着',
          runs: [StyledRun(2, 6, RunStyle(), note: note)],
        ),
      ],
    );
    final layout = layoutSection(content, _t, _geometry);
    addTearDown(layout.dispose);
    final page = layout.pages.single;
    final body = _geometry.body;
    final f = page.fragments.single;
    final p = layout.paragraphs[f.para];
    expect(p.inlines.whereType<FootnoteRef>().single, note);
    final box = p.painter!.inlinePlaceholderBoxes!.last.toRect();
    expect(box.height, closeTo(_t.fontSize * footnoteMarkEm, 0.01));
    final origin = Offset(
      body.left + p.left,
      body.top + f.y - p.lineTops[f.firstLine],
    );
    // "开"紧跟在圆圈后面："12]"三个字不占地方
    final open = p.painter!.getOffsetForCaret(
      TextPosition(offset: p.prefixLength + 6),
      Rect.zero,
    );
    expect(open.dx, closeTo(box.right, 1.5));
    final hit = layout.footnoteAt(page, box.center + origin);
    expect(hit?.$1, note);
    expect(hit?.$2.center, box.center + origin);
    expect(
      layout.footnoteAt(page, Offset(body.right - 5, body.bottom - 5)),
      isNull,
    );
  });

  test('圈住的文字：从第一行左边到最后一行右边；可以跨段；圈在空白处没有文字', () {
    final layout = layoutSection(_content(), _t, _geometry);
    addTearDown(layout.dispose);
    final page = layout.pages[1];
    final body = _geometry.body;
    // 找一段在这一页上至少有 3 行的
    final f = page.fragments.firstWhere(
      (f) =>
          f.lastLine - f.firstLine >= 2 && !layout.paragraphs[f.para].isTitle,
    );
    final p = layout.paragraphs[f.para];
    double lineMid(int line) =>
        body.top +
        f.y +
        (p.lineTops[line] + p.lineBottoms[line]) / 2 -
        p.lineTops[f.firstLine];
    // 圈住第 2、3 行（相对这一页）的中间部分
    final l1 = f.firstLine + 1, l2 = f.firstLine + 2;
    final r = Rect.fromLTRB(
      body.left + 60,
      lineMid(l1) - 4,
      body.left + 200,
      lineMid(l2) + 4,
    );
    final sel = layout.textIn(page, r)!;
    expect(sel.start.$1, f.para);
    expect(sel.end.$1, f.para);
    expect(
      sel.start.$2,
      inInclusiveRange(p.charOfLine(l1), p.charOfLine(l1 + 1)),
    );
    expect(
      sel.end.$2,
      inInclusiveRange(
        p.charOfLine(l2),
        l2 + 1 < p.lineCount ? p.charOfLine(l2 + 1) : p.text.length,
      ),
    );
    expect(sel.end.$2, greaterThan(sel.start.$2));

    // 圈住整页：从第一段到最后一段
    final all = layout.textIn(page, body)!;
    expect(all.start.$1, page.fragments.first.para);
    expect(all.end.$1, page.fragments.last.para);
    expect(
      layout.textIn(page, Rect.fromLTWH(body.left, body.bottom + 5, 100, 20)),
      isNull,
    );
  });

  test('圈很小时取手指附近的一句', () {
    final layout = layoutSection(_content(), _t, _geometry);
    addTearDown(layout.dispose);
    final page = layout.pages[1];
    final f = page.fragments.firstWhere(
      (f) => !layout.paragraphs[f.para].isTitle,
    );
    final p = layout.paragraphs[f.para];
    final body = _geometry.body;
    final sel = layout.sentenceAt(
      page,
      Offset(body.left + 80, body.top + f.y + 8),
    )!;
    final text = p.text.substring(sel.start.$2, sel.end.$2);
    expect(text, endsWith('。'));
    expect(
      text.contains('。') && text.indexOf('。') == text.length - 1,
      isTrue,
      reason: '只有一句',
    );
    expect(sentenceRange('甲。乙丙！？丁', 3), (2, 6));
    expect(sentenceRange('没有句号', 1), (0, 4));
  });

  test('框选高亮：框住的字在这一页上的方框，从起点那一行到终点那一行；不在这一页的不画', () {
    final layout = layoutSection(_content(), _t, _geometry);
    addTearDown(layout.dispose);
    final page = layout.pages[1];
    final body = _geometry.body;
    final f = page.fragments.firstWhere(
      (f) =>
          f.lastLine - f.firstLine >= 2 && !layout.paragraphs[f.para].isTitle,
    );
    final p = layout.paragraphs[f.para];
    final r = Rect.fromLTRB(
      body.left + 60,
      body.top + f.y + 2,
      body.left + 200,
      body.top +
          f.y +
          p.lineBottoms[f.firstLine + 1] -
          p.lineTops[f.firstLine] -
          2,
    );
    final range = layout.textIn(page, r)!;
    final boxes = layout.selectionBoxes(page, range);
    expect(boxes, isNotEmpty);
    final all = boxes.reduce((a, b) => a.expandToInclude(b));
    // 方框贴着字（不含行距），在第一行顶和第二行底之间
    final top = body.top + f.y;
    final bottom =
        top + p.lineBottoms[f.firstLine + 1] - p.lineTops[f.firstLine];
    final lineH = p.lineBottoms[f.firstLine] - p.lineTops[f.firstLine];
    expect(all.top, inInclusiveRange(top - 1, top + lineH / 2));
    expect(all.bottom, inInclusiveRange(bottom - lineH / 2, bottom + 1));
    expect(all.left, greaterThanOrEqualTo(body.left - 1));
    expect(all.right, lessThanOrEqualTo(body.right + 1));
    // 第一行从框的左边开始，第二行到框的右边为止
    final firstLine = boxes.where((b) => b.top < top + lineH / 2);
    expect(
      firstLine.map((b) => b.left).reduce(min),
      closeTo(body.left + 60, _t.fontSize),
    );
    expect(layout.selectionBoxes(layout.pages[0], range), isEmpty);
  });

  test('行距很小时，选中的上下两行方框不叠在一起（半透明高亮不会叠出深色的条）', () {
    const tight = ReaderTypography(lineHeight: 1.3);
    final layout = layoutSection(_content(), tight, _geometry);
    addTearDown(layout.dispose);
    final page = layout.pages[1];
    final f = page.fragments.firstWhere(
      (f) =>
          f.lastLine - f.firstLine >= 3 && !layout.paragraphs[f.para].isTitle,
    );
    final p = layout.paragraphs[f.para];
    final range = (
      start: (f.para, p.charOfLine(f.firstLine)),
      end: (f.para, p.charOfLine(f.firstLine + 3)),
    );
    final boxes = layout.selectionBoxes(page, range);
    expect(boxes.length, greaterThanOrEqualTo(3));
    for (final a in boxes) {
      for (final b in boxes) {
        if (identical(a, b) || (a.center.dy - b.center.dy).abs() < 1) continue;
        expect(
          a.bottom <= b.top - 1 || b.bottom <= a.top - 1,
          isTrue,
          reason: '$a 和 $b 上下叠着',
        );
      }
    }
  });

  test('居中的短段落真的居中（以前一行字的段落画在左边）', () {
    const content = SectionContent(
      index: 0,
      start: 0,
      end: 10,
      blocks: [
        TextBlock(
          offset: 0,
          text: '终',
          style: BlockStyle(align: TextAlign.center, indent: 0),
        ),
      ],
    );
    final layout = layoutSection(content, _t, _geometry);
    addTearDown(layout.dispose);
    final p = layout.paragraphs.single;
    final m = p.painter!.computeLineMetrics().single;
    final mid = m.left + m.width / 2;
    expect(mid, closeTo(_geometry.body.width / 2, 1));
  });

  test('扉页、结尾页（centerPage）整页上下居中', () {
    const s = BlockStyle(align: TextAlign.center, indent: 0, centerPage: true);
    const content = SectionContent(
      index: 0,
      start: 0,
      end: 10,
      blocks: [
        TextBlock(offset: 0, text: '终', style: s),
        TextBlock(offset: 2, text: '大备读书', style: s),
      ],
    );
    final layout = layoutSection(content, _t, _geometry);
    addTearDown(layout.dispose);
    final page = layout.pages.single;
    final first = page.fragments.first;
    final last = page.fragments.last;
    final top = first.y;
    final lp = layout.paragraphs[last.para];
    final bottom = last.y + lp.lineBottoms.last - lp.lineTops.first;
    // 上下留白差不多（段前段后的空白会让它稍有偏差）
    final body = _geometry.body.height;
    expect(top, greaterThan(body / 4));
    expect((top - (body - bottom)).abs(), lessThan(_t.fontSize * 3));
  });

  group('英文字体、英文字号', () {
    List<TextSpan> spans(SectionLayout layout) {
      final out = <TextSpan>[];
      for (final p in layout.paragraphs) {
        p.painter?.text?.visitChildren((s) {
          if (s is TextSpan && s.text != null) out.add(s);
          return true;
        });
      }
      return out;
    }

    SectionLayout lay(ReaderTypography t) {
      final layout = layoutSection(
        SectionContent.txt(
          index: 0,
          start: 0,
          end: 40,
          paragraphs: const [
            (offset: 0, text: '他用Flutter写了3个App，说“Hello, world.”。'),
          ],
          titles: const {},
        ),
        t,
        _geometry,
      );
      addTearDown(layout.dispose);
      return layout;
    }

    test('没换英文字体、没调字号：和原来一样，不单独排', () {
      expect(_t.splitsLatin, isFalse);
      final all = spans(lay(_t));
      expect(all.where((s) => s.style?.fontFamily != null), isEmpty);
    });

    test('英文用英文字体、按比例的字号；汉字照旧；缺字时用正文字体补', () {
      const t = ReaderTypography(
        fontFamily: 'Body',
        latinFamily: 'Latin',
        latinScale: 1.1,
      );
      final all = spans(lay(t));
      final latin = all.where((s) => s.style?.fontFamily == 'Latin').toList();
      expect(latin.map((s) => s.text).join(), 'Flutter3AppHello, world.');
      for (final s in latin) {
        expect(s.style!.fontSize, closeTo(t.fontSize * 1.1, 0.001));
        expect(s.style!.fontFamilyFallback, ['Body']);
      }
      final rest = all.where((s) => s.style?.fontFamily != 'Latin');
      expect(rest.map((s) => s.text).join(), '他用写了个，说“”。');
    });

    test('只调字号（英文跟着正文字体）：英文字号变，字体不变', () {
      const t = ReaderTypography(fontFamily: 'Body', latinScale: 0.9);
      final all = spans(lay(t));
      final scaled = all.where((s) => s.style?.fontSize != null).toList();
      expect(scaled.map((s) => s.text).join(), 'Flutter3AppHello, world.');
      for (final s in scaled) {
        expect(s.style!.fontFamily, 'Body');
      }
    });
  });
}
