import 'dart:ui' as ui;

import 'package:dabeidushu/features/pdf/engine/pdf_engine.dart';
import 'package:flutter/painting.dart' show Rect;

/// 假的 PDF：每页 600×800 点的白纸；可以给目录、文字层，也可以模拟打不开。
/// 记下调用过的方法，测试里看渲染、关闭有没有发生。
class FakePdfEngine implements PdfEngine {
  FakePdfEngine({
    this.pages = 3,
    this.toc = const [],
    this.texts = const {},
    this.docInfo = const PdfDocInfo(),
  });

  final int pages;
  final List<PdfTocEntry> toc;
  final Map<int, PdfPageText> texts;
  final PdfDocInfo docInfo;
  final calls = <String>[];
  bool closed = false;

  /// 用这个假文档的打开函数；[error] 不为 null 时打开就失败
  PdfEngineOpener opener({PdfOpenProblem? error}) => (path) async {
    calls.add('open');
    if (error != null) throw PdfOpenError(error);
    return this;
  };

  @override
  int get pageCount => pages;

  @override
  List<ui.Size> get pageSizes => List.filled(pages, const ui.Size(600, 800));

  ui.Image _blank(int w, int h) {
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );
    final pic = rec.endRecording();
    final img = pic.toImageSync(w, h);
    pic.dispose();
    return img;
  }

  @override
  Future<ui.Image> renderPage(int page, int width) async {
    calls.add('render');
    return _blank(width, width * 4 ~/ 3);
  }

  @override
  Future<ui.Image> renderRegion(int page, Rect region, int width) async {
    calls.add('renderRegion');
    final h = (width * region.height * 800 / (region.width * 600)).round();
    return _blank(width, h.clamp(1, 4000));
  }

  @override
  Future<PdfPageText?> pageText(int page) async => texts[page];

  @override
  Future<List<PdfTocEntry>> outline() async => toc;

  @override
  Future<PdfDocInfo> info() async => docInfo;

  @override
  Future<void> close() async {
    calls.add('close');
    closed = true;
  }
}
