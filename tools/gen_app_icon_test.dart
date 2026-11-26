import 'dart:io';
import 'dart:ui' as ui;

import 'package:dabeidushu/app/logo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 由 [LogoPainter] 生成全部图标（改了标志后重新运行）：
///
/// ```
/// flutter test tools/gen_app_icon_test.dart
/// ```
///
/// 安卓：
/// - `mipmap-*/ic_launcher.png`：安卓 8 以前的圆角方块图标
/// - `mipmap-*/ic_launcher_foreground.png`：自适应图标的前景（透明底），底色在 `values/colors.xml`
/// - `mipmap-*/ic_launcher_monochrome.png`：安卓 13 主题图标（系统按壁纸上色）
/// - `drawable-nodpi/splash_logo.png`：安卓 12 以前启动页中间的标志
///
/// iOS：`AppIcon.appiconset` 全部尺寸（不透明，系统自己切圆角）、启动页标志 `LaunchImage`。
///
/// 另外在 `build/brand/` 输出几张大图（标志、应用图标、深色底、官网用的小图标），给官网和宣传用。
const _res = 'android/app/src/main/res';
const _ios = 'ios/Runner/Assets.xcassets';
const _brand = 'build/brand';
const _densities = {
  'mdpi': 1.0,
  'hdpi': 1.5,
  'xhdpi': 2.0,
  'xxhdpi': 3.0,
  'xxxhdpi': 4.0,
};

Future<void> _png(String path, int px, CustomPainter painter) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  painter.paint(c, Size.square(px.toDouble()));
  final img = await rec.endRecording().toImage(px, px);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(data!.buffer.asUint8List());
}

/// 圆角方块图标（四周留 [inset] 比例的透明边）：安卓老图标、预览图
class _Rounded extends CustomPainter {
  const _Rounded({this.inset = 0.04, this.radius = 0.24, this.scale = 0.6});

  final double inset;
  final double radius;
  final double scale;

  @override
  void paint(Canvas c, Size size) {
    final d = size.width * inset;
    final r = Rect.fromLTWH(d, d, size.width - d * 2, size.height - d * 2);
    c
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(r, Radius.circular(r.width * radius)))
      ..translate(r.left, r.top);
    LogoPainter(background: BrandColors.paper, scale: scale).paint(c, r.size);
    c.restore();
  }

  @override
  bool shouldRepaint(_) => false;
}

/// 整张方形、不透明（iOS 图标不能有透明通道，系统自己切圆角）
class _Square extends CustomPainter {
  const _Square({this.scale = 0.6});

  final double scale;

  @override
  void paint(Canvas c, Size size) =>
      LogoPainter(background: BrandColors.paper, scale: scale).paint(c, size);

  @override
  bool shouldRepaint(_) => false;
}

void main() {
  test('生成应用图标和品牌图片', () async {
    // ---------------- 安卓 ----------------
    for (final MapEntry(key: d, value: k) in _densities.entries) {
      await _png(
        '$_res/mipmap-$d/ic_launcher.png',
        (48 * k).round(),
        const _Rounded(),
      );
      // 自适应图标：108dp 的方格里只有中间直径 66dp 的圆一定看得见，标志高度取一半
      await _png(
        '$_res/mipmap-$d/ic_launcher_foreground.png',
        (108 * k).round(),
        const LogoPainter(scale: 0.5),
      );
      await _png(
        '$_res/mipmap-$d/ic_launcher_monochrome.png',
        (108 * k).round(),
        const LogoPainter(colors: LogoColors.mono, scale: 0.5),
      );
    }
    // 安卓 12 以前的启动页：纸色底上的标志，288 px 显示成 96dp
    await _png(
      '$_res/drawable-nodpi/splash_logo.png',
      288,
      const LogoPainter(scale: 0.9),
    );

    // ---------------- iOS ----------------
    const iosIcons = {
      'Icon-App-20x20@1x.png': 20,
      'Icon-App-20x20@2x.png': 40,
      'Icon-App-20x20@3x.png': 60,
      'Icon-App-29x29@1x.png': 29,
      'Icon-App-29x29@2x.png': 58,
      'Icon-App-29x29@3x.png': 87,
      'Icon-App-40x40@1x.png': 40,
      'Icon-App-40x40@2x.png': 80,
      'Icon-App-40x40@3x.png': 120,
      'Icon-App-60x60@2x.png': 120,
      'Icon-App-60x60@3x.png': 180,
      'Icon-App-76x76@1x.png': 76,
      'Icon-App-76x76@2x.png': 152,
      'Icon-App-83.5x83.5@2x.png': 167,
      'Icon-App-1024x1024@1x.png': 1024,
    };
    for (final MapEntry(key: name, value: px) in iosIcons.entries) {
      await _png('$_ios/AppIcon.appiconset/$name', px, const _Square());
    }
    // 启动页中间的标志：96pt
    for (final (suffix, k) in [('', 1), ('@2x', 2), ('@3x', 3)]) {
      await _png(
        '$_ios/LaunchImage.imageset/LaunchImage$suffix.png',
        96 * k,
        const LogoPainter(scale: 0.9),
      );
    }

    // ---------------- 品牌图片（官网、宣传） ----------------
    await _png('$_brand/logo-1024.png', 1024, const _Square(scale: 0.66));
    await _png(
      '$_brand/logo-transparent-1024.png',
      1024,
      const LogoPainter(scale: 0.9),
    );
    await _png(
      '$_brand/logo-dark-1024.png',
      1024,
      const LogoPainter(
        colors: LogoColors.dark,
        background: BrandColors.night,
        scale: 0.66,
      ),
    );
    await _png('$_brand/app-icon-1024.png', 1024, const _Square());
    await _png(
      '$_brand/app-icon-rounded-1024.png',
      1024,
      const _Rounded(inset: 0, radius: 0.225),
    );
    // 官网：浏览器标签页图标、iPhone 主屏幕图标、安卓 / PWA 图标
    await _png(
      '$_brand/web/favicon-32.png',
      32,
      const _Rounded(inset: 0, radius: 0.2, scale: 0.78),
    );
    await _png('$_brand/web/apple-touch-icon.png', 180, const _Square());
    await _png('$_brand/web/icon-512.png', 512, const _Square());
  });
}
