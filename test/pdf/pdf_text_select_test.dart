import 'dart:convert';

import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/note_image.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/obsidian_export.dart';
import 'package:dabeidushu/features/pdf/engine/pdf_engine.dart';
import 'package:dabeidushu/features/pdf/pdf_text_select.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_pdf.dart';

/// PDF 长按选字的纯逻辑：手指下面是哪个字、选中的字按行合成的框、拖柄、划线剪开、笔记位置
void main() {
  group('文字层几何', () {
    final t = fakePdfText([
      (0.1, ['甲乙丙丁', '戊己庚']),
      (0.6, ['子丑寅']),
    ]);

    test('手指下面的字：在字框里；同一行旁边不远也算；行外、太远的不算', () {
      // 第一行第二个字"乙"的中心
      expect(t.charAt(const Offset(0.145, 0.115)), 1);
      expect(t.text[t.charAt(const Offset(0.145, 0.115))!], '乙');
      // 第一行右边一点点（还在 3% 以内）：最后一个字"丁"
      expect(t.text[t.charAt(const Offset(0.23, 0.115))!], '丁');
      // 行与行之间、离得远：没有
      expect(t.charAt(const Offset(0.4, 0.115)), isNull);
      expect(t.charAt(const Offset(0.15, 0.5)), isNull);
      // 右栏
      expect(t.text[t.charAt(const Offset(0.62, 0.11))!], '子');
    });

    test('拖动时取最近的字：手指在行尾空白处是这一行末尾，不跳到下一行', () {
      expect(t.text[t.nearestChar(const Offset(0.35, 0.12))!], '丁');
      expect(t.text[t.nearestChar(const Offset(0.0, 0.17))!], '戊');
      expect(t.text[t.nearestChar(const Offset(0.7, 0.2))!], '寅');
    });

    test('选中的字按行合成框：换行处分开，两栏各画各的', () {
      // "丙丁\n戊己庚\n子丑"
      final from = t.text.indexOf('丙'), to = t.text.indexOf('寅');
      final rects = t.rectsOf(from, to);
      expect(rects, hasLength(3));
      expect(rects[0].left, closeTo(0.16, 1e-9));
      expect(rects[0].right, closeTo(0.22, 1e-9));
      expect(rects[1].width, closeTo(0.09, 1e-9));
      expect(rects[1].top, closeTo(0.15, 1e-9));
      expect(rects[2].left, closeTo(0.6, 1e-9));
      expect(rects[2].right, closeTo(0.66, 1e-9));
      // 外框、两头的竖条
      final b = t.boundsOf(from, to)!;
      expect(b.left, closeTo(0.1, 1e-9));
      expect(b.right, closeTo(0.66, 1e-9));
      final (start, end) = t.caretsOf(from, to)!;
      expect(start.width, 0);
      expect(start.left, closeTo(0.16, 1e-9));
      expect(end.left, closeTo(0.66, 1e-9));
      expect(end.top, closeTo(0.1, 1e-9));
      expect(t.textOf(from, to), '丙丁\n戊己庚\n子丑');
    });

    test('同一行里隔得很远的两段（两栏挨着排在同一行）分成两个框', () {
      const row = PdfPageText('ab', [
        Rect.fromLTWH(0.1, 0.1, 0.02, 0.03),
        Rect.fromLTWH(0.6, 0.1, 0.02, 0.03),
      ]);
      expect(row.rectsOf(0, 2), hasLength(2));
    });

    test('竖排的字（一列从上往下）合成一个竖的框', () {
      final col = PdfPageText('一二三', [
        for (var i = 0; i < 3; i++)
          Rect.fromLTWH(0.8, 0.1 + i * 0.031, 0.03, 0.03),
      ]);
      final rects = col.rectsOf(0, 3);
      expect(rects, hasLength(1));
      expect(rects.single.height, greaterThan(rects.single.width * 2));
    });

    test('选词：英文按单词，标点、空白只选一个字', () {
      final en = fakePdfText([
        (0.1, ['Hello world, again']),
      ]);
      expect(en.wordAt(1), (0, 5));
      expect(en.wordAt(8), (6, 11));
      expect(en.wordAt(11), (11, 12), reason: '逗号');
      expect(en.wordAt(5), (5, 6), reason: '空格');
      // 很长的一串（超过上限）只选一个字
      final long = fakePdfText([
        (0.0, ['a' * 30]),
      ], w: 0.02);
      expect(long.wordAt(3), (3, 4));
    });
  });

  group('选区怎么变', () {
    test('长按选中一个词后接着拖：往后拖到手指处，往前拖从手指处到词尾，拖回词里还是这个词', () {
      expect(extendSpan((4, 6), 10), (4, 11));
      expect(extendSpan((4, 6), 1), (1, 6));
      expect(extendSpan((4, 6), 5), (4, 6));
    });

    test('拖柄：至少留一个字，拖过另一头就停在那里', () {
      expect(dragHandle((4, 10), 0, 2), (2, 10));
      expect(dragHandle((4, 10), 0, 20), (9, 10));
      expect(dragHandle((4, 10), 1, 14), (4, 15));
      expect(dragHandle((4, 10), 1, 0), (4, 5));
    });

    test('划线剪掉选中的部分：两头留下的几截', () {
      expect(cutRange((0, 10), (3, 5)), [(0, 3), (5, 10)]);
      expect(cutRange((0, 10), (0, 10)), isEmpty);
      expect(cutRange((0, 10), (5, 20)), [(0, 5)]);
      expect(cutRange((4, 8), (0, 6)), [(6, 8)]);
    });

    test('页面坐标和屏幕坐标互换', () {
      const page = Rect.fromLTWH(20, 40, 200, 400);
      final r = pageToView(const Rect.fromLTRB(0.1, 0.5, 0.2, 0.6), page);
      expect(r, const Rect.fromLTRB(40, 240, 60, 280));
      expect(viewToPage(const Offset(120, 240), page), const Offset(0.5, 0.5));
    });
  });

  group('存笔记的位置', () {
    test('PDF 上选中的字：记下页、字的范围和外框；读回来一样', () {
      final a = NoteAnchor.pdfText(
        2,
        10,
        25,
        const Rect.fromLTRB(0.1, 0.2, 0.8, 0.3),
        chapter: '第一章',
        percent: 0.5,
      );
      final j = a.toJson();
      expect(j['t'], 'pdf');
      expect(j['pg'], 2);
      expect(j['pc'], [10, 25]);
      expect(j['rc'], [1000, 2000, 8000, 3000]);
      final back = NoteAnchor.fromJson(j)!;
      expect(back.pdfText, (start: 10, end: 25));
      expect(back.pdf!.page, 2);
      expect(back.isPdfImage, isFalse);
      expect(back, a);
      // 同一页同一处框选的图片笔记不算同一个位置
      expect(
        back ==
            NoteAnchor.pdfRegion(2, const Rect.fromLTRB(0.1, 0.2, 0.8, 0.3)),
        isFalse,
      );
    });

    test('没有字的范围（框选摘录、旧版记的）：还是图片笔记', () {
      final region = NoteAnchor.pdfRegion(
        0,
        const Rect.fromLTRB(0.1, 0.1, 0.5, 0.2),
      );
      final back = NoteAnchor.fromJson(region.toJson())!;
      expect(back.pdfText, isNull);
      expect(back.isPdfImage, isTrue);
      // 坏的范围不认
      final bad = {
        ...region.toJson(),
        'pc': [5, 5],
      };
      expect(NoteAnchor.fromJson(bad)!.pdfText, isNull);
    });

    Note note(
      NoteAnchor a, {
      String quote = '',
      List<String> tags = const [],
    }) => Note(
      id: 'n1abcdef',
      bookId: 'b',
      kind: 'text',
      locator: jsonEncode(a.toJson()),
      quote: quote,
      tags: tags.isEmpty ? '[]' : '["${tags.join('","')}"]',
      createdAt: 0,
      updatedAt: 0,
    );

    test('选字记的笔记原文是文字：不当图片显示，导出到 Obsidian 引用原文', () {
      final text = note(
        NoteAnchor.pdfText(0, 0, 4, const Rect.fromLTRB(0.1, 0.1, 0.3, 0.13)),
        quote: '甲乙丙丁',
        tags: const ['摘录'],
      );
      expect(noteHasImage(text), isFalse);
      final region = note(
        NoteAnchor.pdfRegion(0, const Rect.fromLTRB(0.1, 0.1, 0.3, 0.13)),
        tags: const ['摘录'],
      );
      expect(noteHasImage(region), isTrue);
      expect(noteFileName(text, null), contains('甲乙丙丁'));
      expect(noteFileName(region, null), contains('第 1 页'));
    });
  });
}
