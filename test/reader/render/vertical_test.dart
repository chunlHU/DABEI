import 'dart:ui' as ui;

import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/render/page_painter.dart';
import 'package:dabeidushu/features/reader/render/vertical.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = Size(390, 844);
  final g = PageGeometry.forScreen(
    size,
    const EdgeInsets.only(top: 44, bottom: 34),
  );

  SectionContent chapter() => SectionContent.txt(
    index: 0,
    start: 0,
    end: 5000,
    paragraphs: [
      (offset: 0, text: '第一章 山中'),
      (offset: 10, text: '“你来了。”他说，声音很轻，桌上放着一本 iPhone 15 的说明书。'),
      for (var i = 0; i < 12; i++)
        (offset: 100 + i * 200, text: '这是第$i段，山高水长，风清月白，人在旅途，心向远方。' * 3),
    ],
    titles: {0},
  );

  group('哪些字立着画', () {
    test('汉字、全角标点立着；英文、数字、括号、破折号跟着转', () {
      final m = uprightMask('山a1，「—…（');
      expect(m, [true, false, false, true, false, false, false, false]);
    });

    test('弯引号用在中文里立着画（换成直角引号）；英文单词里的撇号跟着英文', () {
      expect(uprightMask('“好”'), [true, true, true]);
      expect(uprightMask('don’t'), [false, false, false, false, false]);
    });

    test('扩展区汉字（代理对）两半都立着', () {
      final m = uprightMask('𠀀a');
      expect(m, [true, true, false]);
    });
  });

  group('竖排排版', () {
    test('按转过来的正文区域分页：每页的列从右往左排，一列从上往下', () {
      final layout = layoutSection(
        chapter(),
        const ReaderTypography(vertical: true),
        g,
      );
      expect(layout.vertical, isTrue);
      expect(layout.geometry, g, reason: '页面的几何还是原来的');
      expect(layout.pageCount, greaterThan(1));
      final page = layout.pages.first;
      // 第 2 段的第 1、2 个字：同一列，后一个在下面
      final a = layout.selectionBoxes(page, (start: (1, 1), end: (1, 2)));
      final b = layout.selectionBoxes(page, (start: (1, 2), end: (1, 3)));
      expect(a.single.center.dx, closeTo(b.single.center.dx, 0.5));
      expect(b.single.top, greaterThanOrEqualTo(a.single.bottom - 0.5));
      // 竖排的字框是竖的一列
      final run = layout.selectionBoxes(page, (start: (1, 0), end: (1, 8)));
      expect(run.first.height, greaterThan(run.first.width));
      // 标题在最右边，下一段在它左边
      final title = layout.selectionBoxes(page, (start: (0, 0), end: (0, 1)));
      expect(title.single.left, greaterThan(a.single.right));
      // 都在正文区域里
      for (final r in [...a, ...b, ...title]) {
        expect(g.body.inflate(1).contains(r.center), isTrue);
      }
      layout.dispose();
    });

    test('点字、选中：页面坐标和排版坐标换算后点到的还是那个字', () {
      final layout = layoutSection(
        chapter(),
        const ReaderTypography(vertical: true),
        g,
      );
      final page = layout.pages.first;
      for (final c in [0, 5, 12, 20]) {
        final box = layout.selectionBoxes(page, (
          start: (1, c),
          end: (1, c + 1),
        ));
        expect(layout.charAt(page, box.single.center), (1, c));
      }
      // 框选：从第 2 段第 3 个字的上边到第 8 个字
      final s = layout.selectionBoxes(page, (start: (1, 3), end: (1, 4)));
      final e = layout.selectionBoxes(page, (start: (1, 8), end: (1, 9)));
      final picked = layout.textIn(
        page,
        Rect.fromLTRB(
          e.single.left + 2,
          s.single.top + 1,
          s.single.right - 2,
          e.single.bottom - 1,
        ),
      );
      expect(picked?.start, (1, 3));
      expect(picked?.end.$1, 1);
      // 左右拖动选段落：给的是横向的范围
      final paras = layout.paragraphsIn(page, s.single.left, s.single.right);
      expect(paras, [1]);
      layout.dispose();
    });

    test('页首位置和横排一样记：同一个位置横排、竖排都能定位到所在的页', () {
      final h = layoutSection(chapter(), const ReaderTypography(), g);
      final v = layoutSection(
        chapter(),
        const ReaderTypography(vertical: true),
        g,
      );
      final page = v.pages[1];
      expect(v.pageOf(page.startOffset, page.startChar), 1);
      // 从这个位置重新分页：正好是页首
      final again = layoutSection(
        chapter(),
        const ReaderTypography(vertical: true),
        g,
        anchor: ParaPosition(page.startOffset, page.startChar),
      );
      expect(again.startsPageAt(page.startOffset, page.startChar), isTrue);
      // 换回横排：落在包含这个字的那一页
      final hp = h.pages[h.pageOf(page.startOffset, page.startChar)];
      final k = h.paragraphs.indexWhere((x) => x.offset == page.startOffset);
      final line = h.paragraphs[k].lineOfChar(page.startChar);
      expect(
        hp.fragments.any(
          (f) => f.para == k && f.firstLine <= line && line <= f.lastLine,
        ),
        isTrue,
      );
      for (final l in [h, v, again]) {
        l.dispose();
      }
    });

    test('立着画的字排版时透明、记下了位置；英文跟着排版画', () {
      final layout = layoutSection(
        chapter(),
        const ReaderTypography(vertical: true),
        g,
      );
      final p = layout.paragraphs[1];
      final glyphs = p.upright!;
      final text = p.text;
      final latin = text.indexOf('iPhone');
      // 段首两个字的缩进占位不算
      expect(glyphs.starts.first, p.prefixLength);
      expect(glyphs.charAt(0), '“');
      expect(
        glyphs.starts.any(
          (s) => s - p.prefixLength >= latin && s - p.prefixLength < latin + 6,
        ),
        isFalse,
      );
      expect(p.lineBaselines, hasLength(p.lineCount));
      layout.dispose();
    });

    test('图片立着画：排版时宽高对调', () {
      const content = SectionContent(
        index: 0,
        start: 0,
        end: 10,
        blocks: [
          ImageBlock(offset: 0, image: ImageRef('a.png', Size(300, 100))),
        ],
      );
      final layout = layoutSection(
        content,
        const ReaderTypography(vertical: true),
        g,
      );
      expect(layout.paragraphs.single.imageSize, const Size(100, 300));
      layout.dispose();
    });

    test('画竖排的页面（含划线、波浪线、笔记小点、章末）不出错', () {
      final layout = layoutSection(
        chapter(),
        const ReaderTypography(vertical: true, chapterEnd: ChapterEnd.seal),
        g,
      );
      for (final page in layout.pages) {
        final rec = ui.PictureRecorder();
        final boxes = layout.selectionBoxes(page, (
          start: (1, 0),
          end: (3, 10),
        ));
        PagePainter(
          layout: layout,
          page: page,
          header: '第一章',
          footer: '1',
          marks: boxes,
          highlights: boxes,
          decorations: [
            PageDecoration(DecorationKind.line, const Color(0xFF000000), boxes),
            PageDecoration(DecorationKind.wave, const Color(0xFF000000), boxes),
            PageDecoration(
              DecorationKind.highlight,
              const Color(0xFFFFFF00),
              boxes,
            ),
          ],
          chapterEndNote: '读到 1%',
        ).paint(Canvas(rec), size);
        rec.endRecording().dispose();
      }
      expect(layout.pages.last.endMark, isNotNull);
      layout.dispose();
    });
  });

  group('设置', () {
    test('竖排：排版参数里带上竖排、标题不加装饰；不能上下滚动、自动阅读按翻页', () {
      const s = ReaderSettings(
        vertical: true,
        turnMode: PageTurnMode.scroll,
        autoReadMode: AutoReadMode.scroll,
      );
      final t = s.typography(ui.Brightness.light, bookId: 'x');
      expect(t.vertical, isTrue);
      expect(t.titleStyle, TitleStyle.classic);
      expect(
        t,
        isNot(s.copyWith(vertical: false).typography(ui.Brightness.light)),
      );
      expect(s.effectiveTurnMode, PageTurnMode.slide);
      expect(s.effectiveAutoReadMode, AutoReadMode.page);
      // 横排时照原样
      final h = s.copyWith(vertical: false);
      expect(h.effectiveTurnMode, PageTurnMode.scroll);
      expect(h.effectiveAutoReadMode, AutoReadMode.scroll);
    });

    test('竖排、阅读方向记在设置里，也能只对一本书', () {
      const s = ReaderSettings(vertical: true, rtl: true);
      final back = ReaderSettings.fromJson(s.toJson());
      expect(back.vertical, isTrue);
      expect(back.rtl, isTrue);
      expect(bookLayoutKeys, containsAll(['vertical', 'rtl']));
    });
  });
}
