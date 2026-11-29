import 'dart:io';
import 'dart:ui' as ui;

import 'package:dabeidushu/features/reader/reader_settings_sheet.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter/services.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('背景图主题：每张图都在 App 里、能解码；纯色主题没有图', () async {
    final textured = ReaderTheme.values.where((t) => t.texture != null);
    expect(textured.length, 15);
    for (final t in textured) {
      final f = File(t.textureAsset!);
      expect(f.existsSync(), isTrue, reason: '${t.name} 的图片不在');
      // 控制安装包大小：每张不超过 300 KB
      expect(f.lengthSync(), lessThan(300 * 1024), reason: t.name);
      final codec = await ui.instantiateImageCodec(f.readAsBytesSync());
      final frame = await codec.getNextFrame();
      expect(frame.image.width, greaterThan(600));
      frame.image.dispose();
      codec.dispose();
      expect(themeName(t), isNotEmpty);
    }
    for (final t in [
      ReaderTheme.white,
      ReaderTheme.yellow,
      ReaderTheme.green,
      ReaderTheme.night,
      ReaderTheme.black,
    ]) {
      expect(t.textureAsset, isNull);
    }
  });

  test('设置面板的背景分组：每个主题正好在一组里', () {
    final all = [for (final g in readerThemeGroups) ...g];
    expect(all.toSet().length, all.length, reason: '没有重复');
    expect(all.toSet(), ReaderTheme.values.toSet(), reason: '没有漏掉');
    expect(readerThemeGroups.length, 5);
  });

  test('字和背景对比够：深色背景用浅色字，浅色背景用深色字（对比度至少 4.5）', () {
    double contrast(ui.Color a, ui.Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (la > lb ? la + 0.05 : lb + 0.05) /
          (la > lb ? lb + 0.05 : la + 0.05);
    }

    for (final t in ReaderTheme.values) {
      expect(
        contrast(t.text, t.background),
        greaterThanOrEqualTo(4.5),
        reason: t.name,
      );
      expect(t.dark, t.background.computeLuminance() < 0.2, reason: t.name);
    }
  });

  test('夜晚时在阅读页选背景改的是夜间阅读主题，选什么用什么；白天改平时的主题', () {
    const s = ReaderSettings();
    final night = s.withTheme(ReaderTheme.walnut, Brightness.dark);
    expect(night.darkTheme, ReaderTheme.walnut);
    expect(night.theme, s.theme, reason: '白天的不动');
    expect(night.effectiveTheme(Brightness.dark), ReaderTheme.walnut);
    // 夜晚也可以选浅色的
    final light = night.withTheme(ReaderTheme.rice, Brightness.dark);
    expect(light.effectiveTheme(Brightness.dark), ReaderTheme.rice);
    final day = light.withTheme(ReaderTheme.aged, Brightness.light);
    expect(day.theme, ReaderTheme.aged);
    expect(day.darkTheme, ReaderTheme.rice);
    // 存起来再读出来一样
    expect(ReaderSettings.fromJson(day.toJson()), day);
  });

  test('排版参数：纸纹只给背景图主题；纯色主题即使传了图也不用', () async {
    final codec = await ui.instantiateImageCodec(
      File(ReaderTheme.rice.textureAsset!).readAsBytesSync(),
    );
    final img = (await codec.getNextFrame()).image;
    const plain = ReaderSettings();
    expect(plain.typography(Brightness.light, texture: img).texture, isNull);
    final paper = plain.withTheme(ReaderTheme.rice, Brightness.light);
    final t = paper.typography(Brightness.light, texture: img);
    expect(identical(t.texture, img), isTrue);
    expect(t.background, ReaderTheme.rice.background);
    // 换了图排版参数就不相等（要重画）
    expect(t == paper.typography(Brightness.light), isFalse);
    img.dispose();
  });

  test('自动阅读设置：默认上下滚动每分钟 24 行、翻页每页 30 秒；超出范围夹回来；存取一致', () {
    const d = ReaderSettings();
    expect(d.autoReadMode, AutoReadMode.scroll);
    expect(d.autoScrollLines, 24);
    expect(d.autoPageSeconds, 30);
    final s = d.copyWith(
      autoReadMode: AutoReadMode.page,
      autoScrollLines: 1000,
      autoPageSeconds: 1,
    );
    expect(s.autoScrollLines, ReaderSettings.autoScrollLineRange.max);
    expect(s.autoPageSeconds, ReaderSettings.autoPageSecondRange.min);
    expect(ReaderSettings.fromJson(s.toJson()), s);
    // 旧数据没有这几项：用默认值
    expect(ReaderSettings.fromJson({'fontSize': 20}).autoPageSeconds, 30);
  });
}
