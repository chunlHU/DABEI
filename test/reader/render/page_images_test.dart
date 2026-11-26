import 'dart:ui' as ui;

import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/page_images.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/epub_builder.dart';

void main() {
  testWidgets('图片按需解码、缓存；认不出的格式只试一次', (tester) async {
    var reads = 0;
    final images = PageImages((key) {
      reads++;
      return key == 'ok' ? tinyPng : null;
    });
    addTearDown(images.dispose);
    const ok = ImageRef('ok', Size(4, 3));
    const bad = ImageRef('bad', Size(1, 1));
    expect(images.get(ok), isNull);
    final img = await tester.runAsync<ui.Image?>(() => images.load(ok));
    expect(img, isNotNull);
    expect((img!.width, img.height), (4, 3));
    expect(images.get(ok), same(img));
    await tester.runAsync(() => images.load(ok));
    expect(reads, 1, reason: '解码过的不再读');
    expect(await tester.runAsync(() => images.load(bad)), isNull);
    expect(images.isReady(bad), isTrue);
    await tester.runAsync(() => images.load(bad));
    expect(reads, 2, reason: '失败的不再重试');
  });

  testWidgets('超出内存预算时释放最久没用的图片（至少留 3 张）', (tester) async {
    final images = PageImages((_) => tinyPng, budgetBytes: 4 * 3 * 4 * 3);
    addTearDown(images.dispose);
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => images.load(ImageRef('k$i', const Size(4, 3))),
      );
    }
    expect(images.get(const ImageRef('k0', Size(4, 3))), isNull);
    expect(images.get(const ImageRef('k5', Size(4, 3))), isNotNull);
  });
}
