import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'content.dart';

/// 书里的图片：按需读出、按显示需要的尺寸解码，最近用过的留在内存里。
///
/// 排版只需要图片的原始尺寸（解析时从文件头读出，不用解码）；
/// 真正画到页面上时才解码，相邻的页提前画，所以翻到时通常已经解码好。
class PageImages {
  PageImages(this._read, {this.maxPixels = 1600, this.budgetBytes = 64 << 20});

  /// 按 [ImageRef.key] 读出图片文件的字节；找不到返回 null
  final Uint8List? Function(String key) _read;

  /// 解码后最长边的像素数上限（手机屏幕宽度 1080–1440 像素，再大没有意义）
  final int maxPixels;

  /// 解码后的图片最多占多少内存，超过时释放最久没用的
  final int budgetBytes;

  final _cache = <String, ui.Image>{};
  final _loading = <String, Future<ui.Image?>>{};
  final _failed = <String>{};
  int _bytes = 0;
  bool _disposed = false;

  /// 已经解码好的图片；没有时返回 null（调用 [load]）。
  ui.Image? get(ImageRef ref) {
    final img = _cache.remove(ref.key);
    if (img != null) _cache[ref.key] = img; // 最近用过，排到最后
    return img;
  }

  bool isReady(ImageRef ref) =>
      _cache.containsKey(ref.key) || _failed.contains(ref.key);

  /// 读出并解码图片；格式不支持（例如 SVG）或文件损坏时返回 null，以后不再重试。
  Future<ui.Image?> load(ImageRef ref) {
    final done = _cache[ref.key];
    if (done != null) return Future.value(done);
    if (_failed.contains(ref.key)) return Future.value();
    // 回调不能返回 _loading.remove(...)（那就是这个 Future 本身，whenComplete 会等它，永远等不到）
    return _loading[ref.key] ??= _decode(ref.key).whenComplete(() {
      _loading.remove(ref.key);
    });
  }

  Future<ui.Image?> _decode(String key) async {
    try {
      final bytes = _read(key);
      if (bytes == null) {
        _failed.add(key);
        return null;
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final desc = await ui.ImageDescriptor.encoded(buffer);
      final scale = min(1.0, maxPixels / max(1, max(desc.width, desc.height)));
      final codec = await desc.instantiateCodec(
        targetWidth: max(1, (desc.width * scale).round()),
        targetHeight: max(1, (desc.height * scale).round()),
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      desc.dispose();
      buffer.dispose();
      if (_disposed) {
        frame.image.dispose();
        return null;
      }
      _put(key, frame.image);
      return frame.image;
    } catch (_) {
      _failed.add(key);
      return null;
    }
  }

  void _put(String key, ui.Image img) {
    final prev = _cache.remove(key);
    if (prev != null) {
      _bytes -= prev.width * prev.height * 4;
      prev.dispose();
    }
    _cache[key] = img;
    _bytes += img.width * img.height * 4;
    // 至少留 3 张（一页上可能有好几张），超出预算时释放最久没用的
    while (_bytes > budgetBytes && _cache.length > 3) {
      final oldest = _cache.keys.first;
      final old = _cache.remove(oldest)!;
      _bytes -= old.width * old.height * 4;
      old.dispose();
    }
  }

  void dispose() {
    _disposed = true;
    for (final img in _cache.values) {
      img.dispose();
    }
    _cache.clear();
    _bytes = 0;
  }
}
