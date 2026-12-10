// PDF 放大渲染的粗测（在电脑上用真的 PDFium 跑；手机上耗时更长，以真机为准）。
// 先生成测试用的双栏 PDF：python3 tools/gen_test_books.py pdf
// 再运行：flutter test tools/bench_pdf_test.dart
//
// 比较放大到 3 倍的过程中要渲染多少：
// - 以前：每放大一点（按 128 像素一档）就把整页重新渲染一张更大的图，手势当中一直在渲染；
// - 现在：手势当中不渲染，停下来后只渲染屏幕上看得到的那一块。
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:dabeidushu/features/pdf/engine/pdf_engine.dart';
import 'package:dabeidushu/features/pdf/pdf_split.dart';
import 'package:flutter/painting.dart' show Rect;
import 'package:flutter_test/flutter_test.dart';

/// 小米 12 竖屏：1080 × 2400 像素
const _screenW = 1080, _screenH = 2400;

void main() {
  final path =
      Platform.environment['PDF'] ?? 'build/test_books/paper_2col_en_12p.pdf';

  testWidgets('放大到 3 倍：以前整页一档一档重新渲染，现在只渲染看得到的一块', (tester) async {
    if (!File(path).existsSync()) {
      print('没有 $path：先运行 python3 tools/gen_test_books.py pdf');
      return;
    }
    await tester.runAsync(() async {
      final engine = await PdfiumEngine.open(path);
      const page = 2;
      final size = engine.pageSizes[page];
      // 先热身一次（第一次要加载字体）
      (await engine.renderPage(page, 512)).dispose();

      Future<(double, int)> timed(Future<ui.Image> Function() f) async {
        final sw = Stopwatch()..start();
        final img = await f();
        final ms = sw.elapsedMicroseconds / 1000;
        final bytes = img.width * img.height * 4;
        img.dispose();
        return (ms, bytes);
      }

      // 以前：宽度从 1152 到 3 倍（3240 → 3328）每 128 像素渲染一次整页
      var oldTotal = 0.0, oldMax = 0.0, oldPeak = 0, oldCount = 0;
      for (var w = 1152; w <= (_screenW * 3 + 127) ~/ 128 * 128; w += 128) {
        final (ms, bytes) = await timed(() => engine.renderPage(page, w));
        oldTotal += ms;
        oldMax = max(oldMax, ms);
        oldPeak = max(oldPeak, bytes);
        oldCount++;
      }

      // 现在：整页按屏幕宽一张（1152），放大到 3 倍停下来后渲染看得到的那一块（四周多留 25%）
      final (baseMs, baseBytes) = await timed(
        () => engine.renderPage(page, 1152),
      );
      final pageH = _screenW * size.height / size.width;
      final seenW = 1 / 3, seenH = min(1.0, _screenH / (pageH * 3));
      final r = Rect.fromCenter(
        center: const ui.Offset(0.5, 0.5),
        width: min(1.0, seenW * 1.5),
        height: min(1.0, seenH * 1.5),
      );
      final patchW = (r.width * _screenW * 3).round();
      final (patchMs, patchBytes) = await timed(
        () => engine.renderRegion(page, r, patchW),
      );

      // 双栏切分：一栏按屏幕宽渲染
      final (colMs, colBytes) = await timed(
        () => engine.renderRegion(
          page,
          const Rect.fromLTRB(0.07, 0, 0.5, 1),
          (_screenW + 127) ~/ 128 * 128,
        ),
      );

      String mb(int b) => '${(b / 1048576).toStringAsFixed(1)} MB';
      print(
        'PDF：$path 第 ${page + 1} 页（${size.width.round()}×${size.height.round()} 点）',
      );
      print(
        '以前 放大到 3 倍：手势当中整页渲染 $oldCount 次，共 ${oldTotal.round()} ms，'
        '最慢一次 ${oldMax.round()} ms，最大一张 ${mb(oldPeak)}',
      );
      print(
        '现在 放大到 3 倍：手势当中渲染 0 次；停下后渲染看得到的一块 1 次 ${patchMs.round()} ms（${mb(patchBytes)}），'
        '整页底图 ${baseMs.round()} ms（${mb(baseBytes)}，缩放前就有）',
      );
      print('双栏切分：一栏按屏幕宽渲染 ${colMs.round()} ms（${mb(colBytes)}）');
      final sw = Stopwatch()..start();
      final samples = [
        for (final i in splitSamplePages(engine.pageCount))
          await engine.pageText(i),
      ];
      final split = detectSplit(samples);
      print(
        '找栏间空白：抽 ${samples.length} 页 ${sw.elapsedMilliseconds} ms → $split',
      );
      await engine.close();
    });
  });
}
