import 'dart:typed_data';

import 'package:dabeidushu/features/bookshelf/motto_background.dart';

import 'package:dabeidushu/features/notes/ai_card.dart';
import 'package:dabeidushu/features/notes/card_styles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('NoteCardStyle', () {
    test('存了再读回来一样', () {
      const s = NoteCardStyle(
        template: CardTemplate.paper,
        palette: 'burgundy',
        fontId: 'lxgw',
        photo: 'profile/card_1',
      );
      expect(NoteCardStyle.fromJson(s.toJson()), s);
      expect(
        NoteCardStyle.fromJson(const NoteCardStyle().toJson()),
        const NoteCardStyle(),
      );
    });

    test('认不出的版式、配色用默认的，类型不对的字段忽略', () {
      final s = NoteCardStyle.fromJson({
        'template': 'hologram',
        'palette': 'neon',
        'font': 3,
        'photo': false,
      });
      expect(s.template, CardTemplate.classic);
      expect(s.palette, CardPalette.noteId);
      expect(s.fontId, isNull);
      expect(s.photo, isNull);
      expect(NoteCardStyle.fromJson({}), const NoteCardStyle());
    });

    test('copyWith 能清掉字体和图片', () {
      const s = NoteCardStyle(fontId: 'a', photo: 'b');
      expect(s.copyWith(clearFont: true).fontId, isNull);
      expect(s.copyWith(clearPhoto: true).photo, isNull);
      expect(s.copyWith(palette: 'straw').fontId, 'a');
    });
  });

  group('AI 定制', () {
    test('风格、改过的提示词存下来；照片和画好的图不存（下次打开是空的）；认不出的风格用第一个', () {
      const s = NoteCardStyle(
        template: CardTemplate.ai,
        aiPhoto: 'profile/card_src_1',
        aiImage: 'profile/card_ai_2.png',
        aiPreset: 'ink',
        aiPrompt: '画成版画',
      );
      expect(
        NoteCardStyle.fromJson(s.toJson()),
        s.copyWith(clearAiPhoto: true, clearAiImage: true),
      );
      expect(s.aiStylePrompt, '画成版画');
      expect(
        s.copyWith(clearAiPrompt: true).aiStylePrompt,
        aiCardPresetOf('ink').prompt,
      );
      final odd = NoteCardStyle.fromJson({
        'template': 'ai',
        'aiPreset': 'neon',
      });
      expect(odd.template, CardTemplate.ai);
      expect(odd.aiPreset, aiCardPresets.first.id);
    });

    test('每个风格都有名字；发给模型的要求里写明不要字', () {
      expect(
        aiCardPresets.map((x) => x.label).toSet().length,
        aiCardPresets.length,
      );
      expect(aiCardPromptTail, contains('不要出现任何文字'));
    });

    test('纸色取画的四周的平均色；浅纸配深字，深纸配浅字', () {
      const w = 6, h = 6;
      final data = ByteData(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        final x = i % w, y = i ~/ w;
        final edge = x < 2 || y < 2 || x >= w - 2 || y >= h - 2;
        // 四周米白，中间（画的主体）是黑的，不算进去
        final v = edge ? 240 : 0;
        data
          ..setUint8(i * 4, v)
          ..setUint8(i * 4 + 1, v)
          ..setUint8(i * 4 + 2, edge ? 220 : 0)
          ..setUint8(i * 4 + 3, 255);
      }
      final paper = edgeColor(data, w, h);
      expect(paper, const Color.fromARGB(255, 240, 240, 220));
      expect(_contrast(aiCardInk(paper), paper), greaterThan(7));
      const dark = Color(0xFF202830);
      expect(_contrast(aiCardInk(dark), dark), greaterThan(7));
    });
  });

  group('CardPalette', () {
    test('编号不重复，按编号能找回来', () {
      final ids = cardPalettes.map((c) => c.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final c in cardPalettes) {
        expect(cardPaletteOf(c.id), same(c));
      }
      expect(cardPaletteOf('nope'), cardPalettes.first);
    });

    test('浅色上的字够深（和浅色的对比度至少 4.5）', () {
      for (final c in cardPalettes) {
        final ratio = _contrast(c.ink, c.light);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: c.id);
      }
    });
  });

  group('书架语录背景', () {
    test('以前的纹理背景读出来是远山，素色还是素色', () {
      for (final old in ['paper', 'linen', 'grid', 'wave', null]) {
        expect(MottoBackgroundX.of(old), MottoBackground.mountain);
      }
      expect(MottoBackgroundX.of('plain'), MottoBackground.plain);
      expect(MottoBackgroundX.of('burgundy'), MottoBackground.burgundy);
    });

    test('双色背景都对得上笔记卡片的配色；远山排第一、图片排最后', () {
      final duo = MottoBackground.values.where(
        (b) => ![
          MottoBackground.plain,
          MottoBackground.mountain,
          MottoBackground.photo,
        ].contains(b),
      );
      for (final b in duo) {
        expect(b.palette, isNotNull, reason: b.name);
      }
      final choices = MottoBackgroundX.choices;
      expect(choices.first, MottoBackground.mountain);
      expect(choices.last, MottoBackground.photo);
      expect(choices.toSet().length, MottoBackground.values.length);
    });
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
