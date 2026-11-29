import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// PDF 打开、渲染（简化版）：用手机系统自带的 PDF 渲染——安卓 `PdfRenderer`、
/// iOS PDFKit（见 android/.../PdfChannel.kt、ios/Runner/AppDelegate.swift），不引入第三方 SDK。
/// 只显示页面图片：不能选字、划线、记笔记、听书（上线后再做）。
abstract final class PdfChannel {
  static const _channel = MethodChannel('dabeidushu/pdf');

  /// 打开一个 PDF。打不开时抛出 [PdfOpenError]。
  static Future<PdfDocument> open(String path) async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('open', {
        'path': path,
      });
      if (m == null) throw const PdfOpenError(PdfOpenProblem.unsupported);
      final widths = (m['widths'] as List).cast<num>();
      final heights = (m['heights'] as List).cast<num>();
      return PdfDocument._(m['id'] as int, [
        for (var i = 0; i < widths.length; i++)
          ui.Size(widths[i].toDouble(), heights[i].toDouble()),
      ]);
    } on PlatformException catch (e) {
      throw PdfOpenError(switch (e.code) {
        'password' => PdfOpenProblem.password,
        _ => PdfOpenProblem.broken,
      });
    } on MissingPluginException {
      throw const PdfOpenError(PdfOpenProblem.unsupported);
    }
  }

  /// 第一页渲染成 PNG（导入时做封面）。打不开返回 null。
  static Future<Uint8List?> coverPng(String path, {int width = 480}) async {
    PdfDocument? doc;
    try {
      doc = await open(path);
      if (doc.pageCount == 0) return null;
      final image = await doc.render(0, width);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      await doc?.close();
    }
  }
}

enum PdfOpenProblem {
  /// 有打开密码
  password,

  /// 文件坏了或者不是 PDF
  broken,

  /// 这个平台还不支持（iOS 以前的版本）
  unsupported,
}

class PdfOpenError implements Exception {
  const PdfOpenError(this.problem);

  final PdfOpenProblem problem;

  @override
  String toString() => 'PdfOpenError(${problem.name})';
}

/// 一个打开着的 PDF（用完要 [close]）
class PdfDocument {
  PdfDocument._(this._id, this.pageSizes);

  final int _id;

  /// 每一页的大小（PDF 的点，1/72 英寸）
  final List<ui.Size> pageSizes;
  bool _closed = false;

  int get pageCount => pageSizes.length;

  /// 把第 [page] 页（从 0 起）渲染成宽 [width] 像素的图片（白底）。
  Future<ui.Image> render(int page, int width) async {
    final (w, h, pixels) = await renderPixels(page, width);
    return _decode(w, h, pixels);
  }

  /// 渲染成原始像素（RGBA，宽、高、字节）：卡片阅读切分页面时直接用像素，不用先变成图片
  Future<(int, int, Uint8List)> renderPixels(int page, int width) async {
    if (_closed) throw StateError('closed');
    final m = await PdfChannel._channel.invokeMapMethod<String, Object?>(
      'render',
      {'id': _id, 'page': page, 'width': width},
    );
    return (m!['width'] as int, m['height'] as int, m['pixels'] as Uint8List);
  }

  bool _noRegion = false;

  /// 页面上的一块（[region]：0–1 的比例坐标）渲染成宽 [width] 像素的图片。
  /// 安卓直接只画这一块（清楚、省内存）；平台还不支持时整页放大渲染后裁出来（TODO(iOS)：原生只画一块）。
  Future<ui.Image> renderRegion(int page, ui.Rect region, int width) async {
    if (_closed) throw StateError('closed');
    if (!_noRegion) {
      try {
        final m = await PdfChannel._channel.invokeMapMethod<String, Object?>(
          'renderRegion',
          {
            'id': _id,
            'page': page,
            'width': width,
            'l': region.left,
            't': region.top,
            'r': region.right,
            'b': region.bottom,
          },
        );
        return await _decode(
          m!['width'] as int,
          m['height'] as int,
          m['pixels'] as Uint8List,
        );
      } on MissingPluginException {
        _noRegion = true;
      } on PlatformException catch (e) {
        if (e.code != 'notImplemented') rethrow;
        _noRegion = true;
      }
    }
    final full = (width / region.width.clamp(0.05, 1.0)).round().clamp(
      16,
      4096,
    );
    final img = await render(page, full);
    try {
      final src = ui.Rect.fromLTRB(
        region.left * img.width,
        region.top * img.height,
        region.right * img.width,
        region.bottom * img.height,
      );
      final out = src.width.round().clamp(1, 4096);
      final outH = (src.height * out / src.width).round().clamp(1, 8192);
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawImageRect(
        img,
        src,
        ui.Rect.fromLTWH(0, 0, out.toDouble(), outH.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      final pic = rec.endRecording();
      final cropped = await pic.toImage(out, outH);
      pic.dispose();
      return cropped;
    } finally {
      img.dispose();
    }
  }

  Future<ui.Image> _decode(int w, int h, Uint8List pixels) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      w,
      h,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await PdfChannel._channel.invokeMethod<void>('close', {'id': _id});
    } on MissingPluginException {
      // 测试里没有原生实现
    }
  }
}
