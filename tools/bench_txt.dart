// TXT 引擎基准测试（在电脑上粗测；手机上的耗时会更长，以真机测量为准）。
// 用法：dart run tools/bench_txt.dart build/test_books/perf_200mb_gbk.txt
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:dabeidushu/features/txt/chapter_indexer.dart';
import 'package:dabeidushu/features/txt/txt_reader.dart';

Future<void> main(List<String> args) async {
  for (final path in args) {
    final sw = Stopwatch()..start();
    final src = await TxtSource.open(path);
    final tProbe = sw.elapsedMicroseconds / 1000;
    final w = await readTxtAround(src, 0);
    final tFirst = sw.elapsedMicroseconds / 1000;
    sw.reset();
    final index = scanChapters(
      src,
      IndexLabels(preamble: '开头', section: (n) => '第 $n 节'),
    );
    final tIndex = sw.elapsedMilliseconds;
    print(
      '$path  ${(src.length / 1048576).toStringAsFixed(0)} MB  ${src.encoding.id}',
    );
    print(
      '  识别编码 ${tProbe.toStringAsFixed(1)} ms；首屏 256KB 读取+解码+按行切开 ${tFirst.toStringAsFixed(1)} ms（${w.lines.length} 行）',
    );
    print(
      '  生成目录 $tIndex ms，${index.chapters.length} 章；最大 RSS ${ProcessInfo.maxRss ~/ 1048576} MB',
    );
  }
}
