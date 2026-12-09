import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ffi/ffi.dart';
import 'package:flutter/painting.dart' show Offset, Rect;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart' as pdfium;
import 'package:pdfrx_engine/pdfrx_engine.dart' as rx;

/// 打不开的原因
enum PdfOpenProblem {
  /// 有打开密码
  password,

  /// 文件坏了或者不是 PDF
  broken,
}

class PdfOpenError implements Exception {
  const PdfOpenError(this.problem);

  final PdfOpenProblem problem;

  @override
  String toString() => 'PdfOpenError(${problem.name})';
}

/// 一页文字层里的字：每个字和它在页面上的位置（0–1 的比例坐标，左上角为原点）。
class PdfPageText {
  const PdfPageText(this.text, this.boxes);

  final String text;

  /// 和 [text] 一一对应（换行这类没有位置的字是 [Rect.zero]）
  final List<Rect> boxes;

  bool get isEmpty => text.trim().isEmpty;

  /// 框 [region] 里的字：字的中心落在框里就算，按原来的先后顺序；跨行处保留换行。
  String textIn(Rect region) => textWhere(region.contains);

  /// 中心点让 [inside] 说算的字（套索圈出的不规则形状也用它）
  String textWhere(bool Function(Offset center) inside) {
    final buf = StringBuffer();
    var lastIn = -2;
    for (var i = 0; i < text.length && i < boxes.length; i++) {
      final b = boxes[i];
      if (b == Rect.zero) {
        // 换行、空格：前一个字在框里才保留
        if (lastIn == i - 1) {
          buf.write(text[i]);
          lastIn = i;
        }
        continue;
      }
      if (!inside(b.center)) continue;
      // 中间隔着框外的字：另起一行（两栏排版时框只框住了一栏）
      if (lastIn >= 0 && lastIn < i - 1 && !buf.toString().endsWith('\n')) {
        buf.write('\n');
      }
      buf.write(text[i]);
      lastIn = i;
    }
    return tidyPdfText(buf.toString());
  }
}

/// 取出的字整理一下：去掉每行行尾空白、连续空行合成一个；行末连字符断开的英文单词接回去
String tidyPdfText(String s) {
  final lines = s
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((l) => l.trimRight())
      .toList();
  final out = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.isEmpty) {
      if (out.isNotEmpty && !out.toString().endsWith('\n\n')) out.write('\n');
      continue;
    }
    final hyphen = RegExp(r'[A-Za-z]-$').hasMatch(l) && i + 1 < lines.length;
    if (hyphen) {
      out.write(l.substring(0, l.length - 1));
    } else {
      out
        ..write(l)
        ..write('\n');
    }
  }
  return out.toString().trim();
}

/// PDF 自带的目录（书签）里的一项
class PdfTocEntry {
  const PdfTocEntry(this.title, this.level, this.page);

  final String title;

  /// 1 = 最上一层
  final int level;

  /// 从 0 开始的页码
  final int page;
}

/// PDF 文件里记的文档信息（Info 字典）。很多 PDF 是空的或者写错了，只当参考
class PdfDocInfo {
  const PdfDocInfo({
    this.title,
    this.author,
    this.subject,
    this.keywords,
    this.created,
  });

  final String? title;
  final String? author;
  final String? subject;
  final String? keywords;

  /// 创建日期（PDF 的 `D:20240115...` 格式解析出来的）
  final DateTime? created;
}

/// PDF 的"渲染 + 取字"接口。阅读页、导入做封面、摘录取字都只通过它访问 PDF。
///
/// 实现只有一种（[PdfiumEngine]）：手机系统自带的渲染取不到文字层和目录，整个换成了 PDFium，
/// 不和系统渲染并行两套。测试里用假的实现（[pdfEngineOpenerProvider]）。
abstract class PdfEngine {
  int get pageCount;

  /// 每页大小（PDF 的点，1/72 英寸；已按页面的旋转转好）
  List<ui.Size> get pageSizes;

  /// 整页渲染成宽 [width] 像素的图片（白底）
  Future<ui.Image> renderPage(int page, int width);

  /// 页面上的一块（[region] 是 0–1 的比例坐标）渲染成宽 [width] 像素的图片：放大看一块、框选摘录时用
  Future<ui.Image> renderRegion(int page, Rect region, int width);

  /// 一页文字层里的字；这一页没有文字层（扫描件）时返回 null
  Future<PdfPageText?> pageText(int page);

  /// PDF 自带的目录，展开成一列（没有时是空的）
  Future<List<PdfTocEntry>> outline();

  /// 文档信息
  Future<PdfDocInfo> info();

  Future<void> close();
}

/// 打开一个 PDF：正式是 [PdfiumEngine.open]，测试里换成假的
typedef PdfEngineOpener = Future<PdfEngine> Function(String path);

final pdfEngineOpenerProvider = Provider<PdfEngineOpener>(
  (ref) => PdfiumEngine.open,
);

/// 第一页渲染成 PNG（导入时做封面）。打不开返回 null。
Future<Uint8List?> pdfCoverPng(
  String path, {
  int width = 480,
  PdfEngineOpener open = PdfiumEngine.open,
}) async {
  PdfEngine? doc;
  try {
    doc = await open(path);
    if (doc.pageCount == 0) return null;
    final image = await doc.renderPage(0, width);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  } finally {
    await doc?.close();
  }
}

/// PDFium（通过 pdfrx_engine）。所有调用在它自己的后台 Isolate 里排队做，不卡界面。
class PdfiumEngine implements PdfEngine {
  PdfiumEngine._(this._doc)
    : pageSizes = [for (final p in _doc.pages) ui.Size(p.width, p.height)];

  final rx.PdfDocument _doc;

  @override
  final List<ui.Size> pageSizes;

  static Future<void>? _init;

  static Future<void> _ensureInit() => _init ??= () async {
    // PDFium 的临时文件（缺字体时的替换表等）放在系统临时文件夹（安卓是 App 的 cache）
    rx.Pdfrx.cacheDirectoryPath ??= Directory.systemTemp.path;
    await rx.PdfrxEntryFunctions.instance.init();
  }();

  static Future<PdfEngine> open(String path) async {
    await _ensureInit();
    try {
      // 不问密码：有打开密码的直接提示打不开
      final doc = await rx.PdfDocument.openFile(path);
      return PdfiumEngine._(doc);
    } on rx.PdfPasswordException {
      throw const PdfOpenError(PdfOpenProblem.password);
    } on Object {
      throw const PdfOpenError(PdfOpenProblem.broken);
    }
  }

  @override
  int get pageCount => _doc.pages.length;

  @override
  Future<ui.Image> renderPage(int page, int width) =>
      renderRegion(page, const Rect.fromLTRB(0, 0, 1, 1), width);

  @override
  Future<ui.Image> renderRegion(int page, Rect region, int width) async {
    final p = _doc.pages[page];
    final w = max(1, width);
    // 整页放大到多大，才能让这一块正好 w 像素宽
    final fullW = w / max(region.width, 1e-6);
    final fullH = fullW * p.height / p.width;
    final h = max(1, (fullH * region.height).round());
    final img = await p.render(
      x: (region.left * fullW).round(),
      y: (region.top * fullH).round(),
      width: w,
      height: h,
      fullWidth: fullW,
      fullHeight: fullH,
      backgroundColor: 0xFFFFFFFF,
    );
    if (img == null) throw StateError('render failed');
    try {
      return await bgraToImage(img.pixels, img.width, img.height);
    } finally {
      img.dispose();
    }
  }

  @override
  Future<PdfPageText?> pageText(int page) async {
    final p = _doc.pages[page];
    final t = await p.loadStructuredText();
    if (t.fullText.trim().isEmpty) return null;
    final w = p.width, h = p.height;
    final boxes = <Rect>[
      for (final r in t.charRects)
        r.isEmpty
            ? Rect.zero
            : Rect.fromLTRB(
                r.left / w,
                (h - r.top) / h,
                r.right / w,
                (h - r.bottom) / h,
              ),
    ];
    // 没有位置的字（PDFium 自己补的换行）对齐成 Rect.zero
    while (boxes.length < t.fullText.length) {
      boxes.add(Rect.zero);
    }
    return PdfPageText(t.fullText, boxes);
  }

  @override
  Future<List<PdfTocEntry>> outline() async {
    final out = <PdfTocEntry>[];
    void walk(List<rx.PdfOutlineNode> nodes, int level) {
      for (final n in nodes) {
        final page = n.dest?.pageNumber;
        final title = n.title.trim();
        if (page != null && title.isNotEmpty) {
          out.add(PdfTocEntry(title, level, page - 1));
        }
        walk(n.children, level + 1);
      }
    }

    try {
      walk(await _doc.loadOutline(), 1);
    } catch (_) {
      // 目录坏了：当成没有目录
    }
    return out;
  }

  @override
  Future<PdfDocInfo> info() async {
    try {
      final m = await _doc.useNativeDocumentHandle((handle) {
        final lib = pdfium.pdfiumBindings;
        final doc = pdfium.FPDF_DOCUMENT.fromAddress(handle);
        String? read(String tag) => using((arena) {
          final key = tag.toNativeUtf8(allocator: arena).cast<ffi.Char>();
          final n = lib.FPDF_GetMetaText(doc, key, ffi.nullptr, 0);
          if (n <= 2) return null;
          final buf = arena<ffi.Uint8>(n);
          lib.FPDF_GetMetaText(doc, key, buf.cast(), n);
          // UTF-16LE，结尾两个 0
          final bytes = buf.asTypedList(n - 2);
          final units = Uint16List.view(
            Uint8List.fromList(bytes).buffer,
            0,
            (n - 2) ~/ 2,
          );
          final s = String.fromCharCodes(units).trim();
          return s.isEmpty ? null : s;
        });
        return {
          for (final k in [
            'Title',
            'Author',
            'Subject',
            'Keywords',
            'CreationDate',
          ])
            k: read(k),
        };
      });
      return PdfDocInfo(
        title: m['Title'],
        author: m['Author'],
        subject: m['Subject'],
        keywords: m['Keywords'],
        created: parsePdfDate(m['CreationDate']),
      );
    } catch (_) {
      return const PdfDocInfo();
    }
  }

  @override
  Future<void> close() => _doc.dispose();
}

/// PDFium 渲染出来的 BGRA 像素转成图片
Future<ui.Image> bgraToImage(Uint8List bgra, int width, int height) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bgra);
  final desc = ui.ImageDescriptor.raw(
    buffer,
    width: width,
    height: height,
    pixelFormat: ui.PixelFormat.bgra8888,
  );
  final codec = await desc.instantiateCodec();
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
    desc.dispose();
    buffer.dispose();
  }
}

/// PDF 的日期 `D:YYYYMMDDHHmmSS...`（后面的时区不管）
DateTime? parsePdfDate(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^(?:D:)?(\d{4})(\d{2})?(\d{2})?(\d{2})?(\d{2})?(\d{2})?')
      .firstMatch(s.trim());
  if (m == null) return null;
  int g(int i, int d) => int.tryParse(m.group(i) ?? '') ?? d;
  final y = g(1, 0);
  if (y < 1000) return null;
  return DateTime(y, g(2, 1), g(3, 1), g(4, 0), g(5, 0), g(6, 0));
}

/// 正文里找 DOI（`10.` 开头、斜杠后面到空白为止，去掉句末标点）
String? findDoi(String? text) {
  if (text == null) return null;
  final m = RegExp(
    r'\b(10\.\d{4,9}/[^\s"<>]+)',
    caseSensitive: false,
  ).firstMatch(text);
  if (m == null) return null;
  return m.group(1)!.replaceFirst(RegExp(r'[.,;:)\]]+$'), '');
}
