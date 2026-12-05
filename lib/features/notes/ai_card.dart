import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// AI 定制卡片还没有图时的纸色（米白）
const aiCardDefaultPaper = Color(0xFFF3EDE2);

/// 画好的图四周的平均颜色：卡片下半部分的纸用这个颜色，和图淡出的边缘接上。
/// [path] 是绝对路径。
final aiCardPaperProvider = FutureProvider.family<Color, String>((
  ref,
  path,
) async {
  final codec = await ui.instantiateImageCodec(
    await File(path).readAsBytes(),
    targetWidth: 24,
  );
  final frame = await codec.getNextFrame();
  final img = frame.image;
  final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  final w = img.width, h = img.height;
  img.dispose();
  codec.dispose();
  return data == null ? aiCardDefaultPaper : edgeColor(data, w, h);
});

/// RGBA 像素四条边（最外两圈）的平均色
Color edgeColor(ByteData rgba, int w, int h) {
  var r = 0, g = 0, b = 0, n = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final edge = x < 2 || y < 2 || x >= w - 2 || y >= h - 2;
      if (!edge) continue;
      final i = (y * w + x) * 4;
      r += rgba.getUint8(i);
      g += rgba.getUint8(i + 1);
      b += rgba.getUint8(i + 2);
      n++;
    }
  }
  if (n == 0) return aiCardDefaultPaper;
  return Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
}

/// 纸上的字色：浅纸用深字（带一点纸的色相），深纸用米白字
Color aiCardInk(Color paper) => paper.computeLuminance() < 0.3
    ? const Color(0xFFF2EDE3)
    : Color.lerp(paper, const Color(0xFF16120E), 0.85)!;

/// 上传前把照片缩到长边 [aiUploadSide] 以内、转成 PNG：
/// 手机照片动辄十几 MB，两家服务商都限制在 10MB 以内；重新编码也顺带按 EXIF 摆正了方向。
const aiUploadSide = 1280;

Future<Uint8List> prepareAiPhoto(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buffer);
  final long = max(desc.width, desc.height);
  final scale = min(1.0, aiUploadSide / long);
  final codec = await desc.instantiateCodec(
    targetWidth: max(1, (desc.width * scale).round()),
    targetHeight: max(1, (desc.height * scale).round()),
  );
  try {
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    if (data == null) throw const FormatException('照片读不出来');
    return data.buffer.asUint8List();
  } finally {
    codec.dispose();
    desc.dispose();
    buffer.dispose();
  }
}

/// 同意过把照片发给哪个服务商（本地设置；换了服务商再问一次）
const aiCardConsentKey = 'notes.aiCardConsent';
