import 'dart:convert';
import 'dart:typed_data';

import 'package:dabeidushu/app/zip_writer.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/marks.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/notes_grouping.dart';
import 'package:dabeidushu/features/notes/obsidian_export.dart';
import 'package:dabeidushu/features/notes/paper_meta.dart';
import 'package:dabeidushu/features/reader/render/content.dart'
    show ParaPosition;
import 'package:drift/drift.dart' show Value;
import 'package:flutter/painting.dart' show Rect;
import 'package:flutter_test/flutter_test.dart';

Book book(
  String id,
  String title, {
  String? author,
  List<String> tags = const [],
}) => Book(
  id: id,
  fingerprint: 'fp-$id',
  format: 'txt',
  title: title,
  author: author,
  fileSize: 3500000,
  tags: jsonEncode(tags),
  addedAt: DateTime(2026, 10, 1).millisecondsSinceEpoch,
  updatedAt: 1,
);

int _seq = 0;

NoteWithBook note(
  Book? b, {
  String bookId = '',
  String quote = '原文',
  String? body,
  List<String> tags = const [],
  String? color,
  int offset = 0,
  String kind = 'text',
  int? audioMs,
}) {
  final id = 'n${_seq++}';
  return (
    note: Note(
      id: id,
      bookId: b?.id ?? bookId,
      kind: kind,
      locator: jsonEncode({
        't': 'txt',
        'o': offset,
        'c': 0,
        'eo': offset,
        'ec': 2,
      }),
      quote: quote,
      body: body,
      audioMs: audioMs,
      tags: jsonEncode(tags),
      color: color,
      createdAt: DateTime(2026, 11, 2, 21, 5).millisecondsSinceEpoch,
      updatedAt: DateTime(2026, 11, 2, 21, 5).millisecondsSinceEpoch,
    ),
    book: b,
  );
}

void main() {
  final xinghai = book('a', '星海', author: '林远舟', tags: ['科幻']);
  final jiucheng = book('b', '旧城', author: '许知秋');

  group('全部笔记分组', () {
    test('按书：最近改过的书在前，书里按原文先后', () {
      final items = [
        note(xinghai, offset: 900),
        note(jiucheng),
        note(xinghai, offset: 100),
      ];
      final s = groupNotes(items, NoteGroupBy.book);
      expect([for (final x in s) x.label], ['星海', '旧城']);
      expect(s.first.sub, '林远舟');
      expect(
        [for (final i in s.first.items) i.note.anchor!.start.offset],
        [100, 900],
      );
    });

    test('按书：找不到书的记录时显示"这本书已经删除"', () {
      final s = groupNotes([note(null, bookId: 'x')], NoteGroupBy.book);
      expect(s.single.label, '这本书已经删除');
      expect(s.single.sub, isNull);
      expect(s.single.gone, isTrue);
    });

    test('按书：从书架删掉的书照样显示书名和作者，排在最后', () {
      final gone = book(
        'c',
        '旧梦',
        author: '沈溪',
      ).copyWith(deletedAt: const Value(5));
      final s = groupNotes([
        note(gone),
        note(xinghai),
        note(jiucheng),
      ], NoteGroupBy.book);
      expect([for (final x in s) x.label], ['星海', '旧城', '旧梦']);
      expect(s.last.sub, '沈溪');
      expect([for (final x in s) x.gone], [false, false, true]);
    });

    test('按类别：按主类别（第一个）分组，一条只在一组；预设在前、自定义按名字、未分类最后', () {
      final items = [
        note(xinghai, tags: ['疑问', '想法']),
        note(xinghai, tags: ['想法']),
        note(xinghai, tags: ['我的']),
        note(xinghai),
      ];
      final s = groupNotes(items, NoteGroupBy.tag);
      expect([for (final x in s) x.label], ['想法', '疑问', '我的', '未分类']);
      expect(s[0].items.single.note.id, items[1].note.id);
      expect(s[1].items.single.note.id, items[0].note.id);
      expect(s.last.key, '');
    });

    test('按颜色：按颜色表顺序，没颜色的最后', () {
      final s = groupNotes([
        note(xinghai, color: 'clay'),
        note(xinghai),
        note(xinghai, color: 'sage'),
      ], NoteGroupBy.color);
      expect([for (final x in s) x.label], ['松石', '橘红', '无颜色']);
    });

    test('不分组：一组，顺序不变；没有笔记时没有组', () {
      final items = [note(jiucheng), note(xinghai)];
      expect(groupNotes(items, NoteGroupBy.none).single.items, items);
      expect(groupNotes(const [], NoteGroupBy.none), isEmpty);
    });

    test('书卡上的条数：写了想法（文字、语音）的算想法，其余按划线、摘录算', () {
      final k = noteKindsOf([
        note(xinghai, body: '想法'),
        note(xinghai, tags: [markNoteTag], body: '划线上写了想法'),
        note(xinghai, tags: [markNoteTag]),
        note(xinghai, tags: [markNoteTag]),
        note(xinghai, tags: [excerptNoteTag]),
        note(xinghai, kind: 'voice', audioMs: 3000),
        note(xinghai, tags: ['心得']),
      ]);
      expect(k.thoughts, 3);
      expect(k.marks, 2);
      expect(k.excerpts, 1);
    });
  });

  group('导出到 Obsidian', () {
    NoteLink link(String from, String to) => NoteLink(
      id: '$from>$to',
      fromNote: from,
      toNote: to,
      createdAt: 1,
      updatedAt: 1,
    );
    String fileOf(List<VaultFile> files, String part) =>
        files.firstWhere((f) => f.path.contains(part)).content;

    test('每条笔记一个文件：书、作者、章节、类别、颜色、原文、随笔都在', () {
      final n1 = note(
        xinghai,
        quote: '夜里的雪很轻，\n灯下的书页还没翻完。',
        body: '读到这里停了很久。',
        tags: ['心得'],
        color: 'sage',
      );
      final n2 = note(
        xinghai,
        quote: '慢一点走也能走得很远了啊。',
        kind: 'voice',
        audioMs: 23000,
      );
      final files = buildVault(
        notes: [n1, n2],
        books: {'a': ExportBook(book: xinghai, percent: 0.42)},
        links: const [],
        everything: {n1.note.id: n1, n2.note.id: n2},
        now: DateTime(2026, 11, 18, 9, 30),
        chapterOf: (n) => n.id == n1.note.id ? '第一章 科学边界' : null,
      );
      expect(
        [for (final f in files) f.path],
        [
          '大备读书笔记/笔记/星海 · 夜里的雪很轻， 灯下的书页还没翻 (${n1.note.id}).md',
          '大备读书笔记/笔记/星海 · 慢一点走也能走得很远了啊。 (${n2.note.id}).md',
          '大备读书笔记/书/星海.md',
        ],
      );
      final md1 = files[0].content;
      expect(md1, startsWith('---\nid: ${n1.note.id}\n'));
      expect(md1, contains('book: "[[星海]]"'));
      expect(md1, contains('author: "林远舟"'));
      expect(md1, contains('fingerprint: fp-a'));
      expect(md1, contains('chapter: "第一章 科学边界"'));
      expect(md1, contains('tags: ["心得"]'));
      expect(md1, contains('color: 松石'));
      expect(md1, contains('kind: 文字笔记'));
      expect(md1, contains('created: 2026-11-02 21:05'));
      expect(md1, contains('> 夜里的雪很轻，\n> 灯下的书页还没翻完。'));
      expect(md1, contains('读到这里停了很久。'));
      expect(md1, isNot(contains('## 关联')));
      final md2 = files[1].content;
      expect(md2, contains('kind: 语音笔记'));
      expect(md2, contains('audio: 00:23（录音只保存在手机上）'));
      final bookMd = files[2].content;
      expect(bookMd, contains('title: "星海"'));
      expect(bookMd, contains('format: TXT'));
      expect(bookMd, contains('tags: ["科幻"]'));
      expect(bookMd, contains('progress: 42%'));
      expect(bookMd, contains('notes: 2'));
      expect(bookMd, contains('# 星海'));
      expect(bookMd, contains('## 第一章 科学边界'));
      expect(
        bookMd,
        contains(
          '- [[星海 · 夜里的雪很轻， 灯下的书页还没翻 (${n1.note.id})|夜里的雪很轻， 灯下的书页还没翻完。]]',
        ),
      );
      expect(bookMd, contains('导出自「大备读书」 · 2026-11-18 09:30'));
    });

    test('PDF 笔记：嵌入原文图片、写页码；书有文献信息时每条笔记带引用键，书的笔记写文献属性', () {
      final paper = book('p', '深度阅读').copyWith(
        format: 'pdf',
        paperMeta: Value(
          const PaperMeta(
            title: 'Deep Reading',
            authors: ['Ann Lee'],
            year: '2021',
            doi: '10.1000/abc',
          ).encode(),
        ),
      );
      final base = note(paper, quote: '');
      final pdfNote = (
        note: base.note.copyWith(
          locator: jsonEncode(
            NoteAnchor.pdfRegion(
              2,
              const Rect.fromLTRB(0.1, 0.2, 0.9, 0.4),
            ).toJson(),
          ),
          tags: jsonEncode(['摘录']),
        ),
        book: paper,
      );
      final files = buildVault(
        notes: [pdfNote],
        books: {'p': ExportBook(book: paper)},
        links: const [],
        everything: {pdfNote.note.id: pdfNote},
        now: DateTime(2026, 12, 1),
      );
      final md = fileOf(files, '/笔记/');
      expect(files.first.path, contains('第 3 页'));
      expect(md, contains('citekey: "lee2021deep"'));
      expect(md, contains('page: 3'));
      expect(md, contains('![[附件/${pdfNote.note.id}.png]]'));
      expect(md, isNot(contains('> ')), reason: '没有誊写就不写引用块');
      expect(vaultImagePath(pdfNote.note), '大备读书笔记/附件/${pdfNote.note.id}.png');
      final bookMd = fileOf(files, '/书/');
      expect(bookMd, contains('doi: "10.1000/abc"'));
      expect(bookMd, contains('url: "https://doi.org/10.1000/abc"'));
      expect(bookMd, contains('[[@lee2021deep]]'));
    });

    test('摘录（没有随笔、只有原文）也能导出', () {
      final ex = note(xinghai, quote: '宇宙很大，生活更大。', tags: ['摘录']);
      final files = buildVault(
        notes: [ex],
        books: {'a': ExportBook(book: xinghai)},
        links: const [],
        everything: {ex.note.id: ex},
        now: DateTime(2026, 11, 18),
      );
      expect(files, hasLength(2));
      expect(files[0].content, contains('tags: ["摘录"]'));
      expect(files[0].content, contains('> 宇宙很大，生活更大。'));
      expect(files[1].content, isNot(contains('progress')));
    });

    test('关联写成 [[文件名|原文]]；另一头没导出也写上（导出到同一个文件夹就连上了）', () {
      final a = note(xinghai, quote: '黑暗森林');
      final b = note(xinghai, quote: '星光雨');
      final c = note(jiucheng, quote: '河边的风吹过来了');
      final everything = {
        for (final n in [a, b, c]) n.note.id: n,
      };
      final links = [link(a.note.id, b.note.id), link(a.note.id, c.note.id)];
      final files = buildVault(
        notes: [a, b],
        books: {'a': ExportBook(book: xinghai)},
        links: links,
        everything: everything,
        now: DateTime(2026, 11, 18),
      );
      final md = fileOf(files, '黑暗森林');
      expect(md, contains('## 关联'));
      expect(md, contains('- [[星海 · 星光雨 (${b.note.id})|星光雨]]'));
      expect(md, contains('- [[旧城 · 河边的风吹过来了 (${c.note.id})|河边的风吹过来了]]'));
      // 被引用的那头不重复写（Obsidian 自己会显示反向链接）
      expect(fileOf(files, '星光雨'), isNot(contains('## 关联')));
      // 只导出了星海的书文件
      expect(files.where((f) => f.path.contains('/书/')), hasLength(1));

      final broken = brokenLinks(
        notes: [a, b],
        links: links,
        everything: everything,
      );
      expect(broken.single.note.note.id, a.note.id);
      expect(broken.single.other.note.id, c.note.id);
      // 被别的笔记引用、引用它的那条没导出：也提醒
      final back = brokenLinks(
        notes: [c],
        links: links,
        everything: everything,
      );
      expect(back.single.other.note.id, a.note.id);
      expect(
        brokenLinks(notes: [a, b, c], links: links, everything: everything),
        isEmpty,
      );
    });

    test('文件名：去掉不能用的字符；同名的书加指纹区分', () {
      expect(safeFileName('a/b:c*d?"e"<f>|g#h^[i]'), 'a b c d e f g h i');
      expect(safeFileName('  \n '), '未命名');
      final twin = book('c', '星海');
      final names = bookFileNames([xinghai, twin, jiucheng]);
      expect(names['a'], '星海 (fp-a)');
      expect(names['c'], '星海 (fp-c)');
      expect(names['b'], '旧城');
    });

    test('zip：CRC 对、文件名是 UTF-8、目录完整', () {
      expect(crc32(utf8.encode('123456789')), 0xCBF43926);
      final zip = zipFiles({
        '大备读书笔记/书/星海.md': utf8.encode('# 星海'),
        'a.txt': utf8.encode('hello'),
      }, time: DateTime(2026, 11, 18, 9, 30));
      final data = ByteData.sublistView(zip);
      expect(data.getUint32(0, Endian.little), 0x04034b50);
      expect(data.getUint16(6, Endian.little), 0x0800);
      final end = zip.length - 22;
      expect(data.getUint32(end, Endian.little), 0x06054b50);
      expect(data.getUint16(end + 10, Endian.little), 2);
      final dir = data.getUint32(end + 16, Endian.little);
      expect(data.getUint32(dir, Endian.little), 0x02014b50);
      final nameLen = data.getUint16(dir + 28, Endian.little);
      expect(
        utf8.decode(zip.sublist(dir + 46, dir + 46 + nameLen)),
        '大备读书笔记/书/星海.md',
      );
      expect(
        data.getUint32(dir + 16, Endian.little),
        crc32(utf8.encode('# 星海')),
      );
    });
  });

  group('划线', () {
    TextMark mark(int offset, int s, int e, {int len = 20, int? spine}) =>
        TextMark(
          id: 'm$offset-$s',
          bookId: 'b1',
          locator: jsonEncode(
            NoteAnchor(
              spine: spine,
              start: ParaPosition(offset, s, len),
              end: ParaPosition(offset, e, len),
            ).toJson(),
          ),
          style: 'line',
          color: 'red',
          createdAt: 0,
          updatedAt: 0,
        );

    test('和选中的文字重叠：同一章、同一段、字的范围有交叠才算', () {
      final marks = [
        mark(100, 0, 5),
        mark(100, 10, 15),
        mark(200, 0, 20),
        mark(100, 0, 20, spine: 2),
      ];
      final hit = marksOverlapping(marks, [
        (spine: null, offset: 100, start: 4, end: 8, len: 20),
      ]);
      expect(hit.map((m) => m.id), ['m100-0']);
      expect(
        marksOverlapping(marks, [
          (spine: null, offset: 100, start: 5, end: 10, len: 20),
        ]),
        isEmpty,
        reason: '止点不含：刚好挨着不算重叠',
      );
    });

    test('段落字数变了（换编码、净化）时按比例换算', () {
      final a = mark(100, 10, 20).anchor!;
      expect(markRange(a, 20), (10, 20));
      expect(markRange(a, 40), (20, 40));
      expect(scaledChar(30, 20, 10), 10, reason: '不超出这段');
    });

    test('去掉选中的几截后，划线剩下的部分', () {
      expect(subtractRanges((0, 20), [(5, 10)]), [(0, 5), (10, 20)]);
      expect(subtractRanges((0, 20), [(0, 8), (12, 30)]), [(8, 12)]);
      expect(subtractRanges((5, 10), [(0, 20)]), isEmpty);
      expect(subtractRanges((5, 10), [(12, 20)]), [(5, 10)]);
    });

    test('样式、颜色认不出时用默认值', () {
      final m = mark(1, 0, 2).copyWith(style: 'zigzag', color: 'gold');
      expect(m.markStyle, MarkStyle.line);
      expect(m.markColor, MarkColor.red);
      expect(MarkColor.lineColors.length, 2);
      expect(MarkColor.highlightColors.length, 2);
    });
  });
}
