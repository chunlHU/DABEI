import 'dart:convert';

import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/ai/ai_transcribe.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/paper_meta.dart';
import 'package:dabeidushu/features/pdf/engine/pdf_engine.dart';
import 'package:dabeidushu/features/pdf/pdf_ink.dart';
import 'package:dabeidushu/features/pdf/pdf_notes_outline.dart';
import 'package:dabeidushu/features/pdf/pdf_paper_meta.dart';
import 'package:dabeidushu/features/pdf/pdf_prefs.dart';
import 'package:dabeidushu/features/pdf/pdf_side_notes.dart';
import 'package:dabeidushu/features/pdf/pdf_surface.dart';
import 'package:dabeidushu/features/pdf/pdf_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// PDF 相关的纯逻辑：取字、DOI、日期、笔迹、设置、文献信息、AI 誊写的清理。
void main() {
  group('文字层', () {
    // 两栏：左栏"甲乙"、右栏"丙丁"，各占一行；第二行左栏"戊己"
    const text = '甲乙丙丁\n戊己';
    final boxes = [
      const Rect.fromLTWH(0.1, 0.1, 0.05, 0.03),
      const Rect.fromLTWH(0.16, 0.1, 0.05, 0.03),
      const Rect.fromLTWH(0.6, 0.1, 0.05, 0.03),
      const Rect.fromLTWH(0.66, 0.1, 0.05, 0.03),
      Rect.zero,
      const Rect.fromLTWH(0.1, 0.15, 0.05, 0.03),
      const Rect.fromLTWH(0.16, 0.15, 0.05, 0.03),
    ];

    test('框里的字：字的中心在框里才算；中间隔着框外的字另起一行', () {
      final t = PdfPageText(text, boxes);
      expect(t.textIn(const Rect.fromLTRB(0, 0, 1, 1)), '甲乙丙丁\n戊己');
      expect(t.textIn(const Rect.fromLTRB(0, 0, 0.5, 1)), '甲乙\n戊己');
      expect(t.textIn(const Rect.fromLTRB(0.5, 0, 1, 1)), '丙丁');
      expect(t.textIn(const Rect.fromLTRB(0, 0.5, 1, 1)), '');
      // 套索这类不规则形状：只看中心点在不在形状里
      expect(t.textWhere((c) => c.dx < 0.15), '甲\n戊');
      expect(t.isEmpty, isFalse);
      expect(const PdfPageText(' \n', []).isEmpty, isTrue);
    });

    test('整理取出的字：行尾空白、多余空行、断开的英文单词', () {
      expect(tidyPdfText('a  \n\n\n\nb'), 'a\n\nb');
      expect(tidyPdfText('inter-\nnational trade'), 'international trade');
      expect(tidyPdfText('x\r\ny'), 'x\ny');
    });
  });

  test('DOI：去掉句末标点；没有就是 null', () {
    expect(
      findDoi('see https://doi.org/10.1038/nature12373.'),
      '10.1038/nature12373',
    );
    expect(
      findDoi('DOI: 10.1145/3366423.3380130, 2020'),
      '10.1145/3366423.3380130',
    );
    expect(findDoi('no doi here 10.12/ab'), isNull);
    expect(findDoi(null), isNull);
  });

  test('PDF 日期', () {
    expect(
      parsePdfDate("D:20240115093000+08'00'"),
      DateTime(2024, 1, 15, 9, 30),
    );
    expect(parsePdfDate('2019'), DateTime(2019));
    expect(parsePdfDate('garbage'), isNull);
  });

  group('笔迹', () {
    const s = InkStroke(Color(0xFFE5484D), 0.004, [
      Offset(0.1, 0.1),
      Offset(0.5, 0.1),
    ]);

    test('存成整数（万分之一），读回来一样；坏数据跳过', () {
      final back = decodeInk(encodeInk([s]));
      expect(back.single.color, s.color);
      expect(back.single.width, closeTo(0.004, 1e-9));
      expect(back.single.points, s.points);
      expect(
        decodeInk([
          {'c': 1},
          'x',
          null,
        ]),
        isEmpty,
      );
      expect(decodeInk(null), isEmpty);
    });

    test('橡皮碰到线段上任何一点就擦掉整笔', () {
      expect(s.hits(const Offset(0.3, 0.105), 0.012, 1.4), isTrue);
      expect(s.hits(const Offset(0.3, 0.2), 0.012, 1.4), isFalse);
      expect(s.hits(const Offset(0.7, 0.1), 0.012, 1.4), isFalse);
    });
  });

  test('PDF 阅读设置：存取、范围', () {
    const p = PdfPrefs(
      scroll: true,
      horizontal: true,
      notesLeft: true,
      autoSpeed: 7,
    );
    final back = PdfPrefs.fromJson(p.toJson());
    expect(back.scroll, isTrue);
    expect(back.horizontal, isTrue);
    expect(const PdfPrefs().horizontal, isFalse);
    expect(back.notesLeft, isTrue);
    expect(back.autoSpeed, 7);
    final wild = PdfPrefs.fromJson({'toolOpacity': 0.01, 'autoSpeed': 99});
    expect(wild.toolOpacity, greaterThanOrEqualTo(0.3));
    expect(wild.autoSpeed, 10);
    expect(PdfPrefs.fromJson(const {}).toolsExpanded, isTrue);
    expect(PdfPrefs.fromJson(const {}).toolsVertical, isTrue);
    expect(
      PdfPrefs.fromJson(const PdfPrefs(toolsVertical: false).toJson())
          .toolsVertical,
      isFalse,
    );
  });

  test('平板笔记栏设置：宽度比例有上下限；横竖屏各记各的样子', () {
    const d = PdfPrefs();
    expect(d.notesModeFor(portrait: false), PdfNotesMode.open);
    expect(d.notesModeFor(portrait: true), PdfNotesMode.folded);
    expect(d.notesPageOnly, isTrue);
    final back = PdfPrefs.fromJson(
      d
          .copyWith(
            notesRatio: 0.5,
            notesMode: PdfNotesMode.closed,
            notesPageOnly: false,
          )
          .toJson(),
    );
    expect(back.notesRatio, 0.5);
    expect(back.notesMode, PdfNotesMode.closed);
    expect(back.notesModePortrait, PdfNotesMode.folded);
    expect(back.notesPageOnly, isFalse);
    final wild = PdfPrefs.fromJson(const {'notesRatio': 3, 'notesMode': 'x'});
    expect(wild.notesRatio, PdfPrefs.maxNotesRatio);
    expect(wild.notesMode, PdfNotesMode.open);
    // 展开时的宽度：按比例，但不窄于最窄
    expect(PdfNotesSplit.openWidth(1200, 0.36), closeTo(432, 0.01));
    expect(PdfNotesSplit.openWidth(600, 0.22), PdfNotesSplit.minWidth);
  });

  test('套索：外框、封口的形状', () {
    const pts = [Offset(0.2, 0.1), Offset(0.6, 0.3), Offset(0.3, 0.5)];
    expect(lassoBounds(pts), const Rect.fromLTRB(0.2, 0.1, 0.6, 0.5));
    expect(lassoBounds(const []), Rect.zero);
    final path = lassoPath(
      pts,
      const Rect.fromLTRB(0.2, 0.1, 0.6, 0.5),
      const Size(40, 40),
    );
    // 三角形里面的点算，外框角上的点不算
    expect(path.contains(const Offset(15, 20)), isTrue);
    expect(path.contains(const Offset(38, 38)), isFalse);
  });

  group('文献信息', () {
    const bib = '''
@article{smith2020deep,
  title = {Deep {Learning} for \\& Reading},
  author = {Smith, John and Doe, Jane and 王小明},
  journal = "Journal of Reading",
  year = 2020,
  volume = {12}, number = {3},
  pages = {100--120},
  doi = {https://doi.org/10.1000/xyz123},
}''';

    test('BibTeX：嵌套大括号、引号、裸值；作者换成"名 姓"；DOI 去掉网址前缀', () {
      final m = PaperMeta.parse(bib)!;
      expect(m.type, 'article');
      expect(m.citekey, 'smith2020deep');
      expect(m.title, 'Deep Learning for Reading');
      expect(m.authors, ['John Smith', 'Jane Doe', '王小明']);
      expect(m.journal, 'Journal of Reading');
      expect(m.year, '2020');
      expect(m.issue, '3');
      expect(m.pages, '100–120');
      expect(m.doi, '10.1000/xyz123');
    });

    test('RIS', () {
      final m = PaperMeta.parse('''
TY  - JOUR
TI  - A Study of Things
AU  - Lee, Ann
AU  - Park, Bo
PY  - 2018/05/01
JO  - Science
VL  - 7
SP  - 11
EP  - 19
DO  - 10.1/abc
ER  -
''')!;
      expect(m.type, 'article');
      expect(m.authors, ['Ann Lee', 'Bo Park']);
      expect(m.year, '2018');
      expect(m.pages, '11–19');
      expect(m.doi, '10.1/abc');
      expect(PaperMeta.parse('随便一段话'), isNull);
    });

    test('引用键：自己填的优先，否则"姓 + 年份 + 标题第一个实词"', () {
      const m = PaperMeta(
        title: 'The Art of Reading Slowly',
        authors: ['John Smith'],
        year: '2021',
      );
      expect(m.effectiveCitekey, 'smith2021reading');
      expect(m.copyWith(citekey: 'mine').effectiveCitekey, 'mine');
      expect(const PaperMeta(title: 'x').effectiveCitekey, isNull);
    });

    test('Obsidian 属性只写有的字段；有 DOI 没网址时补上 doi.org 链接；引用一行', () {
      const m = PaperMeta(
        title: 'T',
        authors: ['A B', 'C D', 'E F'],
        year: '2000',
        journal: 'J',
        volume: '3',
        issue: '2',
        doi: '10.5/q',
      );
      final f = m.frontmatter();
      expect(f['url'], 'https://doi.org/10.5/q');
      expect(f.containsKey('publisher'), isFalse);
      expect(f['citekey'], 'b2000');
      expect(m.citation(), 'A B et al.. 2000. T. J 3(2). doi:10.5/q');
    });

    test('JSON 往返；空的存成 null；补空项不动已有的', () {
      const m = PaperMeta(title: 'T', authors: ['X'], doi: '10.1/a');
      expect(PaperMeta.decode(m.encode())!.toJson(), m.toJson());
      expect(const PaperMeta().encode(), isNull);
      expect(PaperMeta.decode('not json'), isNull);
      final filled = m.fillFrom(const PaperMeta(title: 'Other', year: '1999'));
      expect(filled.title, 'T');
      expect(filled.year, '1999');
    });

    test('从 PDF 读：排版软件填的标题不要；作者按分号拆；DOI 从第一页找', () {
      final m = paperMetaFromPdf(
        PdfDocInfo(
          title: 'Microsoft Word - draft3.docx',
          author: 'Ann Lee; Bo Park',
          created: DateTime(2017, 3),
        ),
        'Abstract ... https://doi.org/10.1093/zz. Intro',
      );
      expect(m.title, isNull);
      expect(m.authors, ['Ann Lee', 'Bo Park']);
      expect(m.year, '2017');
      expect(m.doi, '10.1093/zz');
    });
  });

  test('AI 誊写的结果：去掉代码块围栏；"（无文字）"当成空', () {
    expect(cleanTranscript('```markdown\n第一行\n第二行\n```'), '第一行\n第二行');
    expect(cleanTranscript('  （无文字） '), '');
    expect(cleanTranscript('原样'), '原样');
  });

  group('固定宽度', () {
    test('屏幕上看到的左右范围；整页都看得到时不算；存取', () {
      const view = Size(360, 640);
      // 页宽 900、左边在 -270：看到的是 0.3–0.7
      final c = PdfCrop.visible(const Rect.fromLTWH(-270, 0, 900, 1200), view)!;
      expect(c.left, closeTo(0.3, 1e-9));
      expect(c.right, closeTo(0.7, 1e-9));
      expect(
        PdfCrop.visible(const Rect.fromLTWH(0, 80, 360, 480), view),
        isNull,
      );
      expect(PdfCrop.fromJson(c.toJson()), c);
      expect(PdfCrop.fromJson({'l': 4000, 'r': 4500}), isNull, reason: '太窄');
      expect(PdfCrop.fromJson('x'), isNull);
    });

    test('拖动范围：只能在固定的那一段里左右拖，比屏幕窄时居中；倍数不小于最小倍数', () {
      const view = Size(360, 640);
      const region = Rect.fromLTRB(90, 0, 270, 2000);
      final m = clampTransform(
        Matrix4.identity()..translateByDouble(50, -100, 0, 1),
        view,
        region,
        minScale: 2,
      );
      expect(m.getMaxScaleOnAxis(), 2);
      // 180 宽 × 2 = 360：左边正好是固定段的左边
      expect(m.getTranslation().x, -180);
      expect(m.getTranslation().y, -100);
    });
  });

  group('笔记栏的白板和大纲', () {
    Note note(String id, int page, {bool board = false}) => Note(
      id: id,
      bookId: 'b',
      kind: 'text',
      locator: jsonEncode(
        (board
                ? NoteAnchor.pdfBoard()
                : NoteAnchor.pdfRegion(page, const Rect.fromLTRB(0, 0, 1, 1)))
            .toJson(),
      ),
      quote: '',
      tags: '[]',
      createdAt: 0,
      updatedAt: 0,
    );

    test('钢笔的笔压跟着存；旧笔迹没有笔压时照旧是固定粗细', () {
      const pen = InkStroke(
        Color(0xFF222222),
        0.007,
        [Offset(0.1, 0.2), Offset(0.3, 1.8)],
        [0.25, 0.8],
      );
      final back = InkStroke.fromJson(pen.toJson())!;
      expect(back.isPen, isTrue);
      expect(back.pressures, [0.25, 0.8]);
      // 白板往下超过一个宽度的坐标也存得下
      expect(back.points.last.dy, closeTo(1.8, 1e-4));
      final old = InkStroke.fromJson({
        'c': 0xFF000000,
        'w': 40,
        'p': [1000, 1000, 2000, 2000],
      })!;
      expect(old.isPen, isFalse);
      // 笔压的个数对不上（数据坏了）就当作没有
      final bad = InkStroke.fromJson({
        ...pen.toJson(),
        'q': [50],
      })!;
      expect(bad.isPen, isFalse);
      expect(penScale(0), penThin);
      expect(penScale(1), penThick);
      expect(boardBottom([pen]), closeTo(1.8, 1e-4));
      expect(boardBottom(const []), 0);
    });

    test('白板笔记的位置：带白板标记，记成第 1 页，排在本书笔记最前面', () {
      final a = NoteAnchor.fromJson(NoteAnchor.pdfBoard().toJson())!;
      expect(a.board, isTrue);
      expect(a.pdf!.page, 0);
      final page1 = NoteAnchor.pdfRegion(0, const Rect.fromLTRB(0, 0, 1, 1));
      expect(page1.board, isFalse);
      expect(a.sortKey.$2, lessThan(page1.sortKey.$2));
      expect(isBoardNote(note('x', 0, board: true)), isTrue);
      expect(isBoardNote(note('y', 0)), isFalse);
    });

    test('笔记栏显示方式记住；读不懂的值用卡片', () {
      const d = PdfPrefs();
      expect(d.notesView, PdfNotesView.cards);
      final back = PdfPrefs.fromJson(
        d.copyWith(notesView: PdfNotesView.outline).toJson(),
      );
      expect(back.notesView, PdfNotesView.outline);
      expect(
        PdfPrefs.fromJson(const {'notesView': 'x'}).notesView,
        PdfNotesView.cards,
      );
    });

    test('大纲：笔记归到开始页不在它后面的最深那一节；没笔记的节不显示；目录前的单独一组', () {
      const toc = [
        PdfTocEntry('第一章', 1, 2),
        PdfTocEntry('1.1', 2, 3),
        PdfTocEntry('1.2', 2, 6),
        PdfTocEntry('第二章', 1, 10),
        PdfTocEntry('2.1', 2, 12),
        PdfTocEntry('第三章', 1, 20),
      ];
      final groups = groupNotesByOutline(toc, [
        note('封面', 0),
        note('章首', 2),
        note('小节', 4),
        note('又一条', 5),
        note('二章', 11),
        note('二一', 15),
      ]);
      expect([for (final g in groups) g.title], [null, '第一章', '第二章']);
      expect(groups.first.notes.single.id, '封面');
      final ch1 = groups[1];
      expect(ch1.notes.single.id, '章首');
      // 1.2 没有笔记：不显示
      expect([for (final c in ch1.children) c.title], ['1.1']);
      expect([for (final n in ch1.children.single.notes) n.id], ['小节', '又一条']);
      expect(ch1.count, 3);
      expect(groups[2].notes.single.id, '二章');
      expect(groups[2].children.single.notes.single.id, '二一');
      expect(groups[2].tocIndex, 3);
    });

    test('大纲：没有目录时每 10 页一组', () {
      final groups = groupNotesByOutline(const [], [
        note('a', 0),
        note('b', 9),
        note('c', 10),
        note('d', 31),
      ]);
      expect([for (final g in groups) g.pages], [(1, 10), (11, 20), (31, 40)]);
      expect([for (final g in groups) g.count], [2, 1, 1]);
    });
  });
}
