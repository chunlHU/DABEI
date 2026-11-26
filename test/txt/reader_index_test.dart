import 'dart:io';

import 'package:dabeidushu/features/txt/chapter_indexer.dart';
import 'package:dabeidushu/features/txt/chapter_rules.dart';
import 'package:dabeidushu/features/txt/codec/decoders.dart';
import 'package:dabeidushu/features/txt/txt_reader.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';

final _labels = IndexLabels(preamble: '开头', section: (n) => '第 $n 节');

String _path(String name) => '${TxtFixtures.dir}/$name.txt';

void main() {
  group('按字节范围读取：对齐到行边界、偏移量准确', () {
    for (final name in [
      'std_chinese_gbk',
      'utf16le_bom',
      'utf16be_bom',
      'big5_traditional',
      'std_arabic_utf8',
    ]) {
      test(name, () async {
        final src = await TxtSource.open(_path(name));
        final bytes = File(src.path).readAsBytesSync();
        for (final offset in [
          src.bomLength,
          src.length ~/ 3,
          src.length ~/ 2 + 1,
          src.length - 10,
        ]) {
          final w = await readTxtAround(src, offset, size: 4096);
          expect(w.start, lessThanOrEqualTo(offset));
          expect(w.lines, isNotEmpty);
          for (final line in w.lines) {
            // 每一行的偏移量处，单独解码出来的内容就是这一行
            final raw = decodeBytes(
              src.encoding,
              bytes,
              line.offset,
              line.offset + 400 > bytes.length
                  ? bytes.length
                  : line.offset + 400,
            );
            expect(
              raw.startsWith(line.text),
              isTrue,
              reason: '$name @${line.offset}',
            );
          }
        }
      });
    }
  });

  test('首屏：从文件开头读 256KB，按行切开、解码正确', () async {
    final src = await TxtSource.open(_path('std_chinese_gbk'));
    final w = await readTxtAround(src, 0);
    final first = TxtFixtures.chapters('std_chinese_gbk').first;
    final title = w.lines.firstWhere((l) => l.text.startsWith('第一章'));
    expect(title.offset, first['offset']);
    expect(w.lines.any((l) => l.text.contains('�')), isFalse);
  });

  group('章节识别：全部样本完全正确', () {
    final names = [
      for (final n in TxtFixtures.names())
        if (TxtFixtures.expected(n)['fallback'] != true) n,
    ];
    for (final name in names) {
      test(name, () async {
        final src = await TxtSource.open(_path(name));
        final index = scanChapters(src, _labels);
        final exp = TxtFixtures.chapters(name);
        final got = index.chapters.where((c) => c.title != '开头').toList();
        expect(index.fallback, isFalse);
        expect(
          got.map((c) => c.title).toList(),
          exp.map((c) => c['title']).toList(),
        );
        expect(
          got.map((c) => c.level).toList(),
          exp.map((c) => c['level']).toList(),
        );
        // 第一章可能被并入文件开头（没有前言时），其余章节的起点必须精确
        for (var i = 1; i < got.length; i++) {
          expect(got[i].start, exp[i]['offset'], reason: got[i].title);
        }
        // 章节首尾相接，覆盖整个文件
        expect(index.chapters.last.end, src.length);
        for (var i = 1; i < index.chapters.length; i++) {
          expect(index.chapters[i].start, index.chapters[i - 1].end);
        }
      });
    }
  });

  group('没有章节时按约 1 万字兜底分节', () {
    for (final name in [
      'no_chapters',
      'few_chapters_long',
      'tiny_gbk',
      'empty_file',
    ]) {
      test(name, () async {
        final src = await TxtSource.open(_path(name));
        final index = scanChapters(src, _labels);
        final exp = TxtFixtures.expected(name);
        expect(index.fallback, isTrue);
        final approx = exp['approx_sections'] as int;
        expect(
          index.chapters.length,
          inInclusiveRange(approx == 0 ? 1 : approx - 1, approx + 1),
        );
        expect(index.chapters.first.title, '第 1 节');
      });
    }
  });

  test('后台 Isolate 生成目录：结果与同步扫描一致', () async {
    final src = await TxtSource.open(_path('volumes_continuous'));
    final events = await indexInBackground(src, _labels).toList();
    final done = events.whereType<IndexDone>().single;
    final sync = scanChapters(src, _labels);
    expect(
      done.index.chapters.map((c) => '${c.title}@${c.start}-${c.end}'),
      sync.chapters.map((c) => '${c.title}@${c.start}-${c.end}'),
    );
  });

  test('分章准确率 ≥ 95%', () async {
    var want = 0, hit = 0, wrong = 0;
    final report = StringBuffer(
      '\n样本                          期望  识别  命中  误判\n',
    );
    for (final name in TxtFixtures.names()) {
      final exp = TxtFixtures.expected(name);
      if (exp['fallback'] == true) continue;
      final src = await TxtSource.open(_path(name));
      final index = scanChapters(src, _labels);
      final expected = [
        for (final c in TxtFixtures.chapters(name))
          '${c['title']}@${c['offset']}',
      ];
      final got = [
        for (final c in index.chapters)
          if (c.title != '开头') '${c.title}@${c.start}',
      ];
      // 第一章的起点可能被并入文件开头，按标题比较
      final gotTitles = got.map((e) => e.split('@').first).toList();
      final h = [for (final e in expected) e.split('@').first]
          .where(gotTitles.contains)
          .length;
      final w = gotTitles
          .where((t) => !expected.any((e) => e.startsWith('$t@')))
          .length;
      want += expected.length;
      hit += h;
      wrong += w;
      report.writeln(
        '${name.padRight(30)}${expected.length.toString().padLeft(4)}${got.length.toString().padLeft(6)}${h.toString().padLeft(6)}${w.toString().padLeft(6)}',
      );
    }
    final recall = hit / want, precision = hit / (hit + wrong);
    report.writeln(
      '合计：召回 ${(recall * 100).toStringAsFixed(1)}%，准确 ${(precision * 100).toStringAsFixed(1)}%',
    );
    // ignore: avoid_print
    print(report);
    expect(recall, greaterThanOrEqualTo(0.95));
    expect(precision, greaterThanOrEqualTo(0.95));
  });

  test('中文数字解析', () {
    for (final (s, n) in [
      ('一', 1),
      ('十', 10),
      ('十一', 11),
      ('二十', 20),
      ('一百零一', 101),
      ('一百一十', 110),
      ('一千〇一', 1001),
      ('两千', 2000),
      ('一万零一十', 10010),
      ('１２', 12),
      ('001', 1),
      ('一〇一', 101),
    ]) {
      expect(parseChineseNumber(s), n, reason: s);
    }
  });

  test('超长章节按段落切成约 256 KB 的分块，分块首尾相接', () async {
    final dir = Directory.systemTemp.createTempSync('dabei_long_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // 30 个正常章节 + 第 15 章特别长（约 1.6 MB），平均章长不到 5 万字，不触发兜底分节
    final sb = StringBuffer();
    for (var n = 1; n <= 30; n++) {
      sb.writeln(n == 15 ? '第$n章 很长的一章' : '第$n章 普通的一章');
      final lines = n == 15 ? 20000 : 100;
      for (var i = 0; i < lines; i++) {
        sb.writeln('　　这一章的正文，每一段都差不多，用来测试超长章节的分块。');
      }
    }
    final f = File('${dir.path}/long.txt')..writeAsStringSync(sb.toString());
    final src = await TxtSource.open(f.path);
    final index = scanChapters(src, _labels);
    final titles = index.chapters
        .where((c) => !c.isBlock)
        .map((c) => c.title)
        .toList();
    expect(titles, hasLength(30));
    expect(titles[14], '第15章 很长的一章');
    final blocks = index.chapters.where((c) => c.isBlock).toList();
    expect(blocks, isNotEmpty);
    for (final c in index.chapters) {
      expect(
        c.end - c.start,
        lessThanOrEqualTo(maxSectionBytes),
        reason: c.toString(),
      );
    }
    for (var i = 1; i < index.chapters.length; i++) {
      expect(index.chapters[i].start, index.chapters[i - 1].end);
    }
  });
}
