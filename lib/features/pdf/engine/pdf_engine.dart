import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show Rect;

import '../../../platform/pdf_channel.dart';
import '../cards/page_segmenter.dart' show GrayImage;
import 'scan_probe.dart';

/// 一页文字层里的字（有文字层的引擎才有）：每个字和它在页面上的位置（0–1 的比例坐标）。
/// 卡片阅读只用它来定位（搜索直接跳到卡片），不拿来重新排版。
class PdfPageText {
  const PdfPageText(this.text, this.boxes);

  final String text;

  /// 和 [text] 一一对应
  final List<Rect> boxes;
}

/// PDF 的"渲染 + 取字"接口。卡片阅读、原页浏览都只通过它访问 PDF。
///
/// 现在只有一种实现（[SystemPdfEngine]，手机系统自带的渲染，没有文字层）。
/// 以后要取字时整个换成另一种实现（全走 pdfium，或者全走系统接口再降级），不在同一处并行两套。
abstract class PdfEngine {
  int get pageCount;

  /// 每页大小（PDF 的点，1/72 英寸）
  List<ui.Size> get pageSizes;

  /// 整页渲染成宽 [width] 像素的图片（白底）
  Future<ui.Image> renderPage(int page, int width);

  /// 页面上的一块（[region] 是 0–1 的比例坐标）渲染成宽 [width] 像素的图片：放大看一块时比整页渲染清楚、省内存
  Future<ui.Image> renderRegion(int page, Rect region, int width);

  /// 整页渲染成灰度图（切卡片用）
  Future<GrayImage> renderGray(int page, int width);

  /// 一页文字层里的字；引擎不支持、或者这一页没有文字层时返回 null
  Future<PdfPageText?> pageText(int page);

  /// 扫描件的情况（是不是扫描件、扫描的清晰度）；一份文件只算一次
  Future<ScanInfo> scanInfo();

  Future<void> close();
}

/// 手机系统自带的 PDF 渲染（安卓 PdfRenderer、iOS PDFKit）。没有文字层。
class SystemPdfEngine implements PdfEngine {
  SystemPdfEngine(this.doc, this.path);

  final PdfDocument doc;

  /// 文件路径（估计扫描件清晰度时读文件用）
  final String path;

  Future<ScanInfo>? _scan;

  static Future<SystemPdfEngine> open(String path) async =>
      SystemPdfEngine(await PdfChannel.open(path), path);

  @override
  int get pageCount => doc.pageCount;

  @override
  List<ui.Size> get pageSizes => doc.pageSizes;

  @override
  Future<ui.Image> renderPage(int page, int width) => doc.render(page, width);

  @override
  Future<ui.Image> renderRegion(int page, Rect region, int width) =>
      doc.renderRegion(page, region, width);

  @override
  Future<GrayImage> renderGray(int page, int width) async {
    final (w, h, rgba) = await doc.renderPixels(page, width);
    // 转灰度放到后台（一页几十万像素）
    return Isolate.run(() => GrayImage.fromRgba(w, h, rgba));
  }

  @override
  Future<PdfPageText?> pageText(int page) async => null;

  @override
  Future<ScanInfo> scanInfo() => _scan ??= _probe();

  Future<ScanInfo> _probe() async {
    final sizes = pageSizes;
    final file = path;
    try {
      return await Isolate.run(() => probeScan(File(file), sizes));
    } catch (_) {
      return const ScanInfo(scanned: false);
    }
  }

  @override
  Future<void> close() => doc.close();
}
