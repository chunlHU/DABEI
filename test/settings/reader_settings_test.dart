import 'dart:convert';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/providers.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter/services.dart' show Brightness, Offset;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  test('存取：JSON 来回一致；缺的项用默认值；认不出的值用默认值', () {
    const s = ReaderSettings(
      fontSize: 22,
      theme: ReaderTheme.green,
      turnMode: PageTurnMode.scroll,
      volumeKeys: true,
      indent: false,
    );
    expect(
      ReaderSettings.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      ),
      s,
    );
    final partial = ReaderSettings.fromJson({
      'fontSize': 25,
      'theme': '不存在的主题',
      'justify': 'yes',
    });
    expect(partial.fontSize, 25);
    expect(partial.theme, ReaderTheme.white);
    expect(partial.justify, isTrue);
    expect(partial.lineHeight, const ReaderSettings().lineHeight);
  });

  test('字重三档：默认"细"（= 手机系统的字重）；以前存的粗细换算成三档', () {
    expect(const ReaderSettings().fontWeight, 0);
    // 最早的版本（fontWeight）：400 是当时的默认值 → 默认
    expect(ReaderSettings.fromJson({'fontWeight': 400}).fontWeight, 0);
    expect(ReaderSettings.fromJson({'fontWeight': 300}).fontWeight, 0);
    expect(ReaderSettings.fromJson({'fontWeight': 700}).fontWeight, 2);
    // 第八、九轮（textWeight）
    expect(ReaderSettings.fromJson({'textWeight': 0}).fontWeight, 0);
    expect(ReaderSettings.fromJson({'textWeight': 330}).fontWeight, 0);
    expect(ReaderSettings.fromJson({'textWeight': 400}).fontWeight, 1);
    expect(ReaderSettings.fromJson({'textWeight': 500}).fontWeight, 2);
    final s = const ReaderSettings().copyWith(fontWeight: 1);
    expect(ReaderSettings.fromJson(s.toJson()).fontWeight, 1);
    // 实际字重 = 系统字重 + 0 / 70 / 170
    expect(
      const ReaderSettings()
          .typography(Brightness.light, systemWeight: 380)
          .fontWeight,
      380,
    );
    expect(s.typography(Brightness.light, systemWeight: 380).fontWeight, 450);
    expect(
      s.typography(Brightness.light, systemWeight: 380).fakeBold,
      0,
      reason: '系统字体不叠画',
    );
    // 下载的字体只有常规体：字重不变，按档叠画加粗，默认档就加粗一点
    for (final level in [0, 1, 2]) {
      final t = const ReaderSettings()
          .copyWith(fontWeight: level)
          .typography(Brightness.light, fontFamily: 'dabei_kai');
      expect(t.fontWeight, 400);
      expect(t.fakeBold, level + 1);
      expect(t.boldPasses, isNotEmpty);
    }
    final passes = [
      for (final level in [1, 2, 3])
        ReaderTypography(fakeBold: level).boldPasses,
    ];
    double reach(List<Offset> p) =>
        p.fold(0.0, (a, o) => a + o.dx.abs() + o.dy.abs());
    expect(reach(passes[0]), lessThan(reach(passes[1])));
    expect(reach(passes[1]), lessThan(reach(passes[2])));
    expect(const ReaderTypography().boldPasses, isEmpty);
    expect(const ReaderSettings().letterSpacing, 0.02);
    expect(
      ReaderSettings.fromJson({'letterSpacing': 0.07}).letterSpacing,
      0.05,
      reason: '对齐到最近的一档',
    );
    expect(
      const ReaderSettings()
          .copyWith(letterSpacing: 0.1)
          .typography(Brightness.light)
          .letterSpacing,
      0.1,
    );
  });

  test('数值夹在范围内，并对齐到步长', () {
    const s = ReaderSettings();
    expect(s.copyWith(fontSize: 99).fontSize, ReaderSettings.fontSizes.max);
    expect(s.copyWith(fontSize: 2).fontSize, ReaderSettings.fontSizes.min);
    expect(s.copyWith(lineHeight: 1.8 + 0.1).lineHeight, closeTo(1.9, 1e-9));
    expect(s.copyWith(lineHeight: 1.84).lineHeight, closeTo(1.8, 1e-9));
    expect(s.copyWith(margin: 26).margin, anyOf(24, 28));
  });

  test('App 是夜晚（颜色模式夜晚，或跟随系统时系统深色）用夜晚阅读主题，白天用平时的主题', () {
    const s = ReaderSettings(
      theme: ReaderTheme.yellow,
      darkTheme: ReaderTheme.black,
    );
    expect(s.effectiveTheme(Brightness.light), ReaderTheme.yellow);
    expect(s.effectiveTheme(Brightness.dark), ReaderTheme.black);
    final t = s.typography(Brightness.dark);
    expect(t.background, ReaderTheme.black.background);
    expect(t.dimImages, isTrue);
    expect(s.copyWith(indent: false).typography(Brightness.light).indent, 0);
  });

  test('设置保存到数据库，重新读取一致；兼容早期版本单独存的 EPUB 显示方式', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    var c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(const AppPaths('/nonexistent')),
      ],
    );
    await c.read(bookRepositoryProvider).setSetting('epub.styleMode', 'book');
    expect((await c.read(readerSettingsProvider.future)).epubBookStyle, isTrue);
    await c
        .read(readerSettingsProvider.notifier)
        .change((s) => s.copyWith(fontSize: 24, theme: ReaderTheme.night));
    c.dispose();

    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(const AppPaths('/nonexistent')),
      ],
    );
    addTearDown(c.dispose);
    final s = await c.read(readerSettingsProvider.future);
    expect(s.fontSize, 24);
    expect(s.theme, ReaderTheme.night);
    expect(s.epubBookStyle, isTrue);
  });

  test('选文字方式：三种存取一致；旧版只有"长按"开关的也认得出', () {
    for (final m in SelectMode.values) {
      final json = ReaderSettings(selectMode: m).toJson();
      expect(ReaderSettings.fromJson(json).selectMode, m);
      expect(json['longPressSelect'], m != SelectMode.tap);
    }
    expect(
      ReaderSettings.fromJson({'longPressSelect': true}).selectMode,
      SelectMode.longPress,
    );
    expect(
      ReaderSettings.fromJson({'longPressSelect': false}).selectMode,
      SelectMode.tap,
    );
    expect(ReaderSettings.fromJson({}).selectMode, SelectMode.tap);
  });

  test('"仅应用到当前书籍"：开着只改这本书；关着改全局、所有书跟着变；关上时这本书回到全局排版', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(const AppPaths('/nonexistent')),
      ],
    );
    addTearDown(c.dispose);
    // Riverpod 3 不会给没人听的 provider 更新状态：先听着
    for (final id in ['a', 'b']) {
      c.listen(bookSettingsProvider(id), (_, _) {});
    }
    final a = c.read(bookSettingsProvider('a').notifier);
    await c.read(bookSettingsProvider('a').future);
    await c.read(bookSettingsProvider('b').future);
    expect(a.bookOnly, isFalse, reason: '没单独调过的书默认关着');

    // 关着：改的是全局，别的书也变
    await a.change((s) => s.copyWith(fontSize: 22));
    expect((await c.read(readerSettingsProvider.future)).fontSize, 22);
    expect((await c.read(bookSettingsProvider('b').future)).fontSize, 22);
    expect(a.own, isEmpty);

    // 开着：只改这本书
    await a.setBookOnly(true);
    expect(a.bookOnly, isTrue);
    await a.change((s) => s.copyWith(fontSize: 26, theme: ReaderTheme.green));
    expect((await c.read(bookSettingsProvider('a').future)).fontSize, 26);
    expect((await c.read(bookSettingsProvider('b').future)).fontSize, 22);
    final g = await c.read(readerSettingsProvider.future);
    expect(g.fontSize, 22);
    expect(g.theme, ReaderTheme.green, reason: '主题这类不是排版的照样改全局');

    // 下次打开还是开着
    c.invalidate(bookSettingsProvider('a'));
    await c.read(bookSettingsProvider('a').future);
    expect(c.read(bookSettingsProvider('a').notifier).bookOnly, isTrue);

    // 关上：这本书回到全局排版
    await c.read(bookSettingsProvider('a').notifier).setBookOnly(false);
    expect((await c.read(bookSettingsProvider('a').future)).fontSize, 22);
    expect(c.read(bookSettingsProvider('a').notifier).own, isEmpty);
  });
}
