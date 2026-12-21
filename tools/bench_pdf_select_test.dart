// PDF 长按选字的粗测（在电脑上用真的 PDFium 跑；手机上耗时更长，以真机为准）。
// 先生成测试用的双栏 PDF：python3 tools/gen_test_books.py pdf
// 再运行：flutter test tools/bench_pdf_select_test.dart
//
// 长按时要取这一页的文字层（每页取一次，之后用缓存）；手指拖动时每动一下找一次最近的字、
// 把选中的字按行合成框。看这几步各要多久。
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:dabeidushu/features/pdf/engine/pdf_engine.dart';
import 'package:dabeidushu/features/pdf/pdf_text_select.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final path =
      Platform.environment['PDF'] ?? 'build/test_books/paper_2col_en_300p.pdf';

  testWidgets('取文字层、找手指下的字、选词、按行合成框', (tester) async {
    if (!File(path).existsSync()) {
      print('没有 $path：先运行 python3 tools/gen_test_books.py pdf');
      return;
    }
    await tester.runAsync(() async {
      final engine = await PdfiumEngine.open(path);
      final pages = [for (var p = 1; p < engine.pageCount; p += 30) p];
      var textMs = 0.0, maxTextMs = 0.0, chars = 0;
      final texts = <PdfPageText>[];
      for (final p in pages) {
        final sw = Stopwatch()..start();
        final t = await engine.pageText(p);
        final ms = sw.elapsedMicroseconds / 1000;
        textMs += ms;
        if (ms > maxTextMs) maxTextMs = ms;
        if (t != null) {
          texts.add(t);
          chars += t.text.length;
        }
      }
      print(
        '文字层：${pages.length} 页，平均每页 ${(chars / texts.length).round()} 字，'
        '取一页平均 ${(textMs / pages.length).toStringAsFixed(1)} ms、'
        '最慢 ${maxTextMs.toStringAsFixed(1)} ms',
      );

      // 手指拖过一页：每一下找最近的字 + 把选区按行合成框（模拟 120 次移动）
      var moveUs = 0, maxMoveUs = 0, moves = 0;
      var wordUs = 0, words = 0;
      for (final t in texts) {
        final start = t.charAt(const Offset(0.3, 0.3)) ?? 0;
        final sw0 = Stopwatch()..start();
        final word = t.wordAt(start);
        wordUs += sw0.elapsedMicroseconds;
        words++;
        for (var k = 0; k < 120; k++) {
          final sw = Stopwatch()..start();
          final j = t.nearestChar(
            Offset(0.1 + 0.8 * (k % 12) / 12, 0.3 + k * 0.005),
          );
          if (j != null) {
            final (a, b) = extendSpan(word, j);
            t.rectsOf(a, b);
          }
          final us = sw.elapsedMicroseconds;
          moveUs += us;
          if (us > maxMoveUs) maxMoveUs = us;
          moves++;
        }
      }
      print(
        '拖动：每动一下平均 ${(moveUs / moves / 1000).toStringAsFixed(2)} ms、'
        '最慢 ${(maxMoveUs / 1000).toStringAsFixed(2)} ms；'
        '选词平均 ${(wordUs / words / 1000).toStringAsFixed(2)} ms',
      );
      // 看一眼取到的是不是对的：第一页上选中的词、往后 200 个字合成几行
      final t = texts.first;
      final i = t.charAt(const Offset(0.3, 0.3)) ?? 0;
      final (ws, we) = t.wordAt(i);
      final lines = t.rectsOf(ws, ws + 200);
      print(
        '选词"${t.text.substring(ws, we)}"；往后 200 字是 ${lines.length} 行：'
        '${t.textOf(ws, ws + 60).replaceAll('\n', ' / ')}…',
      );
      await engine.close();
    });
  });
}
