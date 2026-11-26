import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 截图自查工具（不在 `flutter test` 默认范围里）：在测试里加载真的中文字体和图标字体，把界面画成 PNG。
///
/// 用法：`flutter test tools/screens/xxx_test.dart`，图片写到 [shotDir]（默认 build/screens）。
final shotDir = Platform.environment['SHOT_DIR'] ?? 'build/screens';

/// 本机找得到的中文字体（截图用；App 里不打包）
const _cjk = [
  '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc',
  '/System/Library/Fonts/PingFang.ttc',
];

Future<void> _load(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.view(bytes.buffer)));
  await loader.load();
}

/// 加载字体：没指定字体的文字、"serif"、"sans-serif" 都用本机的中文字体；图标用 Material 图标字体。
/// [extra]：再加载的字体（族名 → 文件）。
Future<void> loadShotFonts(
  WidgetTester tester, {
  Map<String, String> extra = const {},
}) async {
  await tester.runAsync(() async {
    final cjk = _cjk.firstWhere((p) => File(p).existsSync());
    for (final f in ['FlutterTest', 'Roboto', 'serif']) {
      await _load(f, cjk);
    }
    final flutter = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';
    await _load(
      'MaterialIcons',
      '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    // 打包进 App 的英文字体
    const inter = 'assets/fonts/Inter-Latin.ttf';
    if (File(inter).existsSync()) await _load('Inter', inter);
    for (final e in extra.entries) {
      if (File(e.value).existsSync()) await _load(e.key, e.value);
    }
  });
}

/// 把 [child] 按手机尺寸（逻辑像素 [size]，3 倍屏）画出来，存成 `<name>.png`。
Future<void> shot(
  WidgetTester tester,
  String name,
  Widget child, {
  Size size = const Size(393, 852),
  double pixelRatio = 2,
  Future<void> Function()? settle,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(key: key, child: child),
    ),
  );
  if (settle != null) {
    await settle();
  } else {
    await tester.pumpAndSettle();
  }
  await capture(tester, key, name, pixelRatio: pixelRatio);
}

/// 把 [key] 所在的 RepaintBoundary 存成 PNG。
Future<void> capture(
  WidgetTester tester,
  GlobalKey key,
  String name, {
  double pixelRatio = 2,
}) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: pixelRatio);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory(shotDir).createSync(recursive: true);
    File('$shotDir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}
