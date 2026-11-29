import 'dart:io';
import 'dart:ui' as ui;

import 'package:dabeidushu/features/pdf/cards/page_segmenter.dart';
import 'package:flutter_test/flutter_test.dart';

/// 真正渲染出来的页面（见 test/fixtures/README.md 的 pdf/）：比画黑条的假页面多了字间空隙、标点、图的浅色底
Future<GrayImage> fixture(String name) async {
  final codec = await ui.instantiateImageCodec(
    File('test/fixtures/pdf/$name').readAsBytesSync(),
  );
  final img = (await codec.getNextFrame()).image;
  final data = await img.toByteData();
  final g = GrayImage.fromRgba(
    img.width,
    img.height,
    data!.buffer.asUint8List(),
  );
  img.dispose();
  codec.dispose();
  return g;
}

void main() {
  test('合成论文首页：标题块、摘要通栏在前；左栏在右栏前；图带图注、表带表题各成一张；小标题跟着下面那段', () async {
    final l = segmentPage(0, await fixture('paper_p1.png'));
    expect(l.raw, isNull);
    final body = l.cards.where((c) => c.margin == null).toList();
    // 标题、作者、单位一张卡，摘要和关键词一张卡，都是通栏
    expect(body[0].column, -1);
    expect(body[1].column, -1);
    expect(body[1].top, greaterThan(body[0].bottom));
    // 两栏：左栏全在右栏前面
    final cols = [for (final c in body.skip(2)) c.column];
    expect(cols.toSet(), {0, 1});
    expect(cols.indexOf(1), greaterThan(cols.lastIndexOf(0)));
    // 图在左栏、表在右栏，各一张
    final fig = body.where((c) => c.kind == CardKind.figure).single;
    final table = body.where((c) => c.kind == CardKind.table).single;
    expect((fig.column, table.column), (0, 1));
    // 图的浅灰底色整个在卡片里（上边不被裁掉），图注也在里面
    expect(fig.height, greaterThan(0.13));
    // 每栏的第一张卡从小标题开始（"1 Introduction"、"2 Method" 没有单独成卡）
    final firstLeft = body.firstWhere((c) => c.column == 0);
    final firstRight = body.firstWhere((c) => c.column == 1);
    expect(firstLeft.height, greaterThan(0.05));
    expect(firstRight.height, greaterThan(0.05));
    // 卡片互不重叠
    for (final a in body) {
      for (final b in body) {
        if (identical(a, b) || a.column != b.column) continue;
        final overlap = a.top < b.bottom - 0.002 && b.top < a.bottom - 0.002;
        expect(overlap, isFalse, reason: '${a.toJson()} ${b.toJson()}');
      }
    }
  });

  test('第二页：页眉、页码是候选；正文按段切，段首有缩进', () async {
    final l = segmentPage(1, await fixture('paper_p2.png'));
    expect(l.raw, isNull);
    expect(l.cards.where((c) => c.margin == 'top').length, 1);
    expect(l.cards.where((c) => c.margin == 'bottom').length, 1);
    final body = l.cards.where((c) => c.margin == null).toList();
    expect(body.length, greaterThanOrEqualTo(12));
    expect(
      body.where((c) => c.startsIndented).length,
      greaterThan(body.length ~/ 2),
    );
  });

  test('模拟扫描件：有污点、发灰、模糊也能切，不会因为栏缝里的污点整页退回原页', () async {
    final l = segmentPage(1, await fixture('scan_p2.png'));
    expect(l.raw, isNull);
    expect(l.cards.where((c) => c.margin == 'top').length, 1);
    final body = l.cards.where((c) => c.margin == null).toList();
    expect(body.length, greaterThanOrEqualTo(10));
    expect(body.map((c) => c.column).toSet(), {0, 1});
  });
}
