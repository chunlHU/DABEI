import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show Rect;
import 'package:path/path.dart' as p;

import '../../../data/app_paths.dart';
import '../../../data/book_repository.dart';
import '../engine/pdf_engine.dart';
import 'page_segmenter.dart';

/// PDF 卡片阅读的缓存：切分结果和渲染好的卡片图片都存下来，第二次打开不用重新切、重新渲染。
///
/// 放在 App 私有目录的 cache/pdf/<书的 id>/ 里（不进备份，删了会重新生成）：
/// - layout_v<算法版本>.json：每页切成的卡片；文件大小、页数变了（换了文件）就作废
/// - img/：卡片图片（PNG），最多留 [maxDiskImages] 张，多了删最旧的
///
/// 用户点过的"接上"存在设置表里（跟着备份走）。
class PdfCardStore {
  PdfCardStore({
    required this.paths,
    required this.repo,
    required this.bookId,
    required this.fileSize,
    required this.pageCount,
  });

  final AppPaths paths;
  final BookRepository repo;
  final String bookId;
  final int fileSize;
  final int pageCount;

  static const maxMemoryImages = 24;
  static const maxDiskImages = 400;

  String get _dir => paths.abs(p.join(AppPaths.cacheDir, 'pdf', bookId));
  String get _layoutFile => p.join(_dir, 'layout_v$segmenterVersion.json');
  String get _imgDir => p.join(_dir, 'img');

  // ---------------- 切分结果 ----------------

  final _layouts = <int, PageLayout>{};
  Timer? _saveTimer;

  Future<Map<int, PageLayout>> loadLayouts() async {
    try {
      final f = File(_layoutFile);
      if (!f.existsSync()) return const {};
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      if (m['size'] != fileSize || m['pages'] != pageCount) return const {};
      for (final e in m['layouts'] as List) {
        final l = PageLayout.fromJson(e as Map<String, dynamic>);
        _layouts[l.page] = l;
      }
    } on Object {
      // 缓存坏了：当没有，重新切
      _layouts.clear();
    }
    return Map.of(_layouts);
  }

  /// 记下一页的切分结果（攒一会儿再一起写文件）
  void saveLayout(PageLayout l) {
    _layouts[l.page] = l;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () => unawaited(flush()));
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    if (_layouts.isEmpty) return;
    try {
      Directory(_dir).createSync(recursive: true);
      final tmp = File('$_layoutFile.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'size': fileSize,
          'pages': pageCount,
          'layouts': [for (final l in _layouts.values) l.toJson()],
        }),
      );
      await tmp.rename(_layoutFile);
    } on FileSystemException {
      // 写不了缓存不影响阅读
    }
  }

  // ---------------- 卡片图片 ----------------

  final _images = <String, ui.Image>{};
  final _pending = <String, Future<ui.Image?>>{};

  static String imageKey(int page, Rect r, int width) =>
      '$page-${(r.left * 10000).round()}-${(r.top * 10000).round()}-'
      '${(r.right * 10000).round()}-${(r.bottom * 10000).round()}-$width';

  /// 卡片图片：内存里有直接给，磁盘上有读出来，都没有就渲染（同一张同时只渲染一次）。
  /// 返回的是一份拷贝，调用方用完 dispose。
  Future<ui.Image?> image(PdfEngine engine, int page, Rect r, int width) async {
    final key = imageKey(page, r, width);
    final hit = _images.remove(key);
    if (hit != null) {
      _images[key] = hit;
      return hit.clone();
    }
    final img = await (_pending[key] ??= _load(engine, key, page, r, width));
    return img?.clone();
  }

  Future<ui.Image?> _load(
    PdfEngine engine,
    String key,
    int page,
    Rect r,
    int width,
  ) async {
    try {
      final file = File(p.join(_imgDir, '$key.png'));
      ui.Image img;
      if (file.existsSync()) {
        final codec = await ui.instantiateImageCodec(await file.readAsBytes());
        img = (await codec.getNextFrame()).image;
        codec.dispose();
      } else {
        img = await engine.renderRegion(page, r, width);
        unawaited(_write(file, img.clone()));
      }
      _images[key] = img;
      while (_images.length > maxMemoryImages) {
        _images.remove(_images.keys.first)?.dispose();
      }
      return img;
    } catch (_) {
      return null;
    } finally {
      _pending.remove(key)?.ignore();
    }
  }

  Future<void> _write(File file, ui.Image img) async {
    try {
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final dir = Directory(_imgDir)..createSync(recursive: true);
      await file.writeAsBytes(data.buffer.asUint8List());
      _trimDisk(dir);
    } on Object {
      // 写不了缓存不影响阅读
    } finally {
      img.dispose();
    }
  }

  void _trimDisk(Directory dir) {
    final files = dir.listSync().whereType<File>().toList();
    if (files.length <= maxDiskImages) return;
    files.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    for (final f in files.take(files.length - maxDiskImages * 3 ~/ 4)) {
      try {
        f.deleteSync();
      } on FileSystemException {
        // 忽略
      }
    }
  }

  // ---------------- 接上 ----------------

  String get _joinKey => 'pdf.joins.$bookId';

  /// 点过"接上"的卡片（"页:第几张"，记的是后面那一张）；换了切分算法就作废
  Future<Set<String>> loadJoins() async {
    try {
      final raw = await repo.getSetting(_joinKey);
      if (raw == null) return {};
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (m['v'] != segmenterVersion) return {};
      return {for (final j in m['j'] as List) j as String};
    } on Object {
      return {};
    }
  }

  Future<void> saveJoins(Set<String> joins) => repo.setSetting(
    _joinKey,
    jsonEncode({'v': segmenterVersion, 'j': joins.toList()}),
  );

  void dispose() {
    unawaited(flush());
    for (final i in _images.values) {
      i.dispose();
    }
    _images.clear();
  }
}
