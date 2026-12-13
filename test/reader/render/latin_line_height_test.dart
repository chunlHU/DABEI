import 'dart:io';

import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _g = PageGeometry(
  size: Size(393, 800),
  body: Rect.fromLTWH(24, 40, 345, 700),
);

const _paras = [
  'Mr. Bingley had soon made himself acquainted with all the principal people '
      'in the room; he was lively and unreserved, danced every dance, was angry '
      'that the ball closed so early, and talked of giving one himself at '
      'Netherfield. Such amiable qualities must speak for themselves.',
  'Elizabeth Bennet had been obliged, by the scarcity of gentlemen, to sit '
      'down for two dances; and during part of that time, Mr. Darcy had been '
      'standing near enough for her to overhear a conversation.',
  '“Come, Darcy,” said he, “I must have you dance. I hate to see you '
      'standing about by yourself in this stupid manner.”',
  'Mr. Bingley followed his advice. Mr. Darcy walked off; and Elizabeth '
      'remained with no very cordial feelings towards him.',
];

/// 英文换了字体、调了字号（英文原版书）：行距还是统一的，段落之间不会压在一起
void main() {
  setUpAll(() async {
    // 英文字体用安装包里的 Inter，正文是测试默认字体：两种字体上下高度不同
    final loader = FontLoader('LatinTest')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Inter-Latin.ttf').readAsBytesSync(),
          ),
        ),
      );
    await loader.load();
  });

  for (final scale in [0.85, 1.0, 1.15]) {
    test('英文字号 ${(scale * 100).round()}%：每行一样高，下一段接在上一段画出来的最后一行下面', () {
      final content = SectionContent(
        index: 0,
        start: 0,
        end: 1000,
        blocks: [
          for (final (i, t) in _paras.indexed)
            TextBlock(offset: i * 200, text: t),
        ],
      );
      final l = layoutSection(
        content,
        ReaderTypography(
          fontSize: 20,
          lineHeight: 1.8,
          paragraphSpacing: 0,
          latinFamily: 'LatinTest',
          latinScale: scale,
        ),
        _g,
      );
      addTearDown(l.dispose);
      const lineH = 20 * 1.8;
      for (final p in l.paragraphs) {
        for (var i = 0; i < p.lineCount; i++) {
          expect(
            p.lineBottoms[i] - p.lineTops[i],
            closeTo(lineH, 0.5),
            reason: '每行都按统一的行高算',
          );
        }
        // 算出来的段落高度和画出来的一样
        expect(
          p.lineBottoms.last - p.lineTops.first,
          closeTo(p.painter!.height, 0.5),
        );
      }
      final frags = l.pages.first.fragments;
      for (var k = 1; k < frags.length; k++) {
        final prev = l.paragraphs[frags[k - 1].para];
        final bottom =
            frags[k - 1].y +
            prev.lineBottoms[frags[k - 1].lastLine] -
            prev.lineTops[frags[k - 1].firstLine];
        expect(frags[k].y, closeTo(bottom, 0.5), reason: '不重叠、也不多空');
      }
    });
  }
}
