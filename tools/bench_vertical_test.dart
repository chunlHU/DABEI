// 竖排排版、画页面的粗测（在电脑上跑；手机上耗时更长，以真机为准）。
// 先生成测试书：python3 tools/gen_test_books.py perf --sizes 1 --encodings utf-8
// 再运行：flutter test tools/bench_vertical_test.dart
//
// 同一批章节分别按横排、竖排排版，再把每一页画一遍（录成 Picture，和真机上每页画进一个图层一样），比较耗时。
// 竖排第一次画一页时要量出这一页上每个汉字的位置、排好没见过的字，第二次画（翻回来）只剩画的时间。
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/render/page_painter.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens/shot.dart';

void main() {
  final path =
      Platform.environment['TXT'] ?? 'build/test_books/perf_1mb_utf8.txt';

  testWidgets('横排、竖排：排版和画页面的耗时', (tester) async {
    if (!File(path).existsSync()) {
      print('没有 $path：先运行 python3 tools/gen_test_books.py perf --sizes 1');
      return;
    }
    await loadShotFonts(tester);
    ReaderTypography.debugFontFamily = 'Roboto';
    final chapters = _chapters(File(path).readAsLinesSync(), 30);
    // 小米 12 竖屏的逻辑尺寸
    final g = PageGeometry.forScreen(
      const Size(393, 873),
      const EdgeInsets.only(top: 36, bottom: 24),
    );
    final chars = chapters.fold(0, (a, c) => a + c.end - c.start);
    print('${chapters.length} 章，共 $chars 字');

    for (final vertical in [false, true]) {
      final t = ReaderTypography(
        vertical: vertical,
        chapterEnd: ChapterEnd.seal,
      );
      // 热身：第一次排版要加载字体
      layoutSection(chapters.first, t, g).dispose();
      final sw = Stopwatch()..start();
      final layouts = [for (final c in chapters) layoutSection(c, t, g)];
      final layoutMs = sw.elapsedMicroseconds / 1000;
      final pages = layouts.fold(0, (a, l) => a + l.pageCount);

      final first = <double>[], again = <double>[];
      for (final pass in [first, again]) {
        for (final l in layouts) {
          for (final page in l.pages) {
            final rec = ui.PictureRecorder();
            final w = Stopwatch()..start();
            PagePainter(
              layout: l,
              page: page,
              header: '第一章',
              footer: '1/1',
            ).paint(Canvas(rec), g.size);
            final pic = rec.endRecording();
            pass.add(w.elapsedMicroseconds / 1000);
            pic.dispose();
          }
        }
      }
      String stat(List<double> xs) {
        final s = [...xs]..sort();
        final avg = s.reduce((a, b) => a + b) / s.length;
        return '平均 ${avg.toStringAsFixed(2)} ms，'
            '最慢 ${s.last.toStringAsFixed(2)} ms，'
            '九成以内 ${s[(s.length * 0.9).floor()].toStringAsFixed(2)} ms';
      }

      print(
        '${vertical ? '竖排' : '横排'}：排版 ${chapters.length} 章 '
        '${layoutMs.toStringAsFixed(0)} ms（每章 '
        '${(layoutMs / chapters.length).toStringAsFixed(1)} ms），$pages 页',
      );
      print('  第一次画一页：${stat(first)}');
      print('  再画一次：${stat(again)}');
      for (final l in layouts) {
        l.dispose();
      }
    }
  });
}

/// 按"第…章"切出前 [n] 章（每行一段）
List<SectionContent> _chapters(List<String> lines, int n) {
  final out = <SectionContent>[];
  var paras = <({int offset, String text})>[];
  var offset = 0, start = 0;
  var started = false;
  final head = RegExp(r'^第.+章');
  void flush() {
    if (paras.isEmpty) return;
    out.add(
      SectionContent.txt(
        index: out.length,
        start: start,
        end: offset,
        paragraphs: paras,
        titles: {0},
      ),
    );
    paras = [];
  }

  for (final line in lines) {
    final text = line.trim();
    if (head.hasMatch(text)) {
      flush();
      if (out.length >= n) break;
      start = offset;
      started = true;
    }
    if (started && text.isNotEmpty) {
      paras.add((offset: offset, text: text));
    }
    offset += line.length + 1;
  }
  flush();
  return out.take(n).toList();
}
