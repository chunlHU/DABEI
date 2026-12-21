import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../../../app/strings.dart';
import 'content.dart';
import 'layout.dart';
import 'paper_texture.dart';
import 'seal.dart';
import 'vertical.dart';

/// 查找已经解码好的图片；还没解码好时返回 null（先画占位框，解码好后这一页重画）。
typedef ImageLookup = ui.Image? Function(ImageRef ref);

/// 画一页：正文按排好的行画出来，图片按排好的位置画，页眉显示章节名，页脚显示页码和全书进度。
///
/// 每页放在单独的 RepaintBoundary 里，翻页动画只移动图层、不会重画文字。
class PagePainter extends CustomPainter {
  PagePainter({
    required this.layout,
    required this.page,
    required this.header,
    required this.footer,
    this.footerLeft = '',
    this.noteIcon = false,
    this.images,
    this.imageVersion = 0,
    this.bodyOnly = false,
    this.paper,
    this.marks = const [],
    this.highlights = const [],
    this.decorations = const [],
    this.chapterEndNote = '',
    this.bookmark,
  });

  final SectionLayout layout;
  final LayoutPage page;
  final String header;
  final String footer;

  /// 页脚左边（时间和电量）
  final String footerLeft;

  /// 页脚最右边画随笔记的小图标（跟着页面一起翻）
  final bool noteIcon;
  final ImageLookup? images;

  /// 上下滚动模式：只画正文区域（画布就是正文区域那么高），页眉页脚由 [PageChromePainter] 固定画
  final bool bodyOnly;

  /// 纸（纯色或纸纹）铺在哪里（页面坐标）；null 时铺满这一页。
  /// 两页并排时左右两页合起来铺一整张：左页铺在 (0,0) 起、两页宽，右页往左挪一页，中间没有接缝
  final Rect? paper;

  /// 有图片解码完成时加 1，让这一页重画
  final int imageVersion;

  /// 记了笔记的字（页面坐标，一行一个框）：底下画一排小点
  final List<Rect> marks;

  /// 听书时正在读的那一句（页面坐标，画在文字下面）
  final List<Rect> highlights;

  /// 选中的文字、划线、波浪线、高亮（页面坐标）
  final List<PageDecoration> decorations;

  /// 章末印章旁边的一行字（这本书读了百分之几、用了多久、几张笔记）；这一页没有章末时用不到
  final String chapterEndNote;

  /// 这一页有书签：右上角画一条书签（燕尾）的颜色
  final Color? bookmark;

  /// 笔记标记的颜色
  static const markColor = Color(0xFF7E9479);

  /// 听书高亮的颜色
  static const highlightColor = Color(0xFF3F8FD8);

  @override
  void paint(Canvas canvas, Size size) {
    final t = layout.typography;
    final g = layout.geometry.body;
    // 只画正文时，正文区域从画布顶部开始
    final body = bodyOnly ? Rect.fromLTWH(g.left, 0, g.width, g.height) : g;
    // 上下滚动时页面是透明的：背景（纸纹）垫在下面固定不动，字在上面滚，页与页之间没有接缝
    if (!bodyOnly) {
      final texture = t.texture;
      if (texture != null) {
        canvas
          ..save()
          ..clipRect(Offset.zero & size);
        paintPaper(canvas, paper ?? Offset.zero & size, texture);
        canvas.restore();
      } else {
        canvas.drawRect(Offset.zero & size, Paint()..color = t.background);
      }
    }
    if (highlights.isNotEmpty) {
      // 和选中一样：先不透明地画进一层再整层叠上去，上下两行的框叠着的地方不会更深
      final dy = body.top - g.top;
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Color.fromRGBO(0, 0, 0, t.dimImages ? 0.22 : 0.18),
      );
      final paint = Paint()..color = highlightColor;
      for (final r in highlights) {
        final x = r.translate(0, dy);
        canvas.drawRRect(
          RRect.fromRectAndRadius(_alongText(x, 1.5), const Radius.circular(3)),
          paint,
        );
      }
      canvas.restore();
    }

    final decoDy = body.top - g.top;
    // 高亮、选中：画在文字下面。每一种颜色先不透明地画进一层、整层再按透明度叠上去：
    // 框挨着、叠着的地方不会叠出深一道的条
    for (final d in decorations) {
      if (d.kind != DecorationKind.highlight &&
          d.kind != DecorationKind.selection) {
        continue;
      }
      if (d.rects.isEmpty) continue;
      final alpha = d.kind == DecorationKind.selection
          ? 0.30
          : (t.dimImages ? 0.30 : 0.42);
      var bounds = d.rects.first;
      for (final r in d.rects.skip(1)) {
        bounds = bounds.expandToInclude(r);
      }
      canvas.saveLayer(
        bounds.translate(0, decoDy).inflate(4),
        Paint()..color = Color.fromRGBO(0, 0, 0, alpha),
      );
      final paint = Paint()..color = d.color.withValues(alpha: 1);
      for (final r in d.rects) {
        // 顺着字的方向两头各放出一点；另一个方向不放，免得碰到相邻的行
        final x = r.translate(0, decoDy);
        canvas.drawRRect(
          RRect.fromRectAndRadius(_alongText(x, 1), const Radius.circular(2)),
          paint,
        );
      }
      canvas.restore();
    }

    if (layout.vertical) {
      _paintVerticalBody(canvas, body);
    } else {
      _paintBody(canvas, body);
    }

    // 直线、波浪线：画在文字下边（竖排时在字的右边）
    final vertical = layout.vertical;
    for (final d in decorations) {
      if (d.kind != DecorationKind.line && d.kind != DecorationKind.wave) {
        continue;
      }
      final paint = Paint()
        ..color = d.color.withValues(alpha: t.dimImages ? 0.75 : 0.9)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      // 画在上下两行字正中间；行距小时波浪起伏跟着变小，不碰到字
      final amp = (t.inkGap * 0.15).clamp(0.6, 1.6);
      for (final r0 in d.rects) {
        final r = r0.translate(0, decoDy);
        if (vertical) {
          final x = r.center.dx + t.decoBelowCenter;
          if (d.kind == DecorationKind.line) {
            canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), paint);
          } else {
            // 横着的波浪线转成竖的：(u, v) → (x + v, u)
            final m = Float64List.fromList([
              0, 1, 0, 0, //
              1, 0, 0, 0,
              0, 0, 1, 0,
              x, 0, 0, 1,
            ]);
            canvas.drawPath(
              wavePath(r.top, r.bottom, 0, amp: amp).transform(m),
              paint,
            );
          }
          continue;
        }
        final y = r.center.dy + t.decoBelowCenter;
        if (d.kind == DecorationKind.line) {
          canvas.drawLine(Offset(r.left, y), Offset(r.right, y), paint);
        } else {
          canvas.drawPath(wavePath(r.left, r.right, y, amp: amp), paint);
        }
      }
    }

    // 记了笔记的字：底下一排稀疏的浅色小点（看得出有笔记，又不抢眼）；竖排时在右边一列
    if (marks.isNotEmpty) {
      final paint = Paint()
        ..color = markColor.withValues(alpha: t.dimImages ? 0.6 : 0.8);
      final radius = (t.fontSize * 0.055).clamp(0.9, 1.5);
      final step = (t.fontSize * 0.32).clamp(4.5, 8.0);
      for (final r0 in marks) {
        final r = r0.translate(0, decoDy);
        if (vertical) {
          final x = r.center.dx + t.decoBelowCenter;
          for (var y = r.top + step / 2; y < r.bottom; y += step) {
            canvas.drawCircle(Offset(x, y), radius, paint);
          }
          continue;
        }
        // 和划线一样在上下两行字正中间
        final y = r.center.dy + t.decoBelowCenter;
        for (var x = r.left + step / 2; x < r.right; x += step) {
          canvas.drawCircle(Offset(x, y), radius, paint);
        }
      }
    }

    if (!bodyOnly) {
      paintPageChrome(
        canvas,
        layout.typography,
        body,
        header,
        footer,
        footerLeft,
        noteIcon: noteIcon,
      );
      if (bookmark case final c?) paintBookmarkRibbon(canvas, size, c);
    }

    // 选文字时整页蒙一层（像截图），选中的字、拖动的框里不蒙
    for (final d in decorations) {
      if (d.kind != DecorationKind.veil) continue;
      final all = Offset.zero & size;
      canvas
        ..saveLayer(all, Paint())
        ..drawRect(all, Paint()..color = d.color);
      final clear = Paint()..blendMode = BlendMode.clear;
      for (final r in d.rects) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            r.translate(0, decoDy).inflate(1.5),
            const Radius.circular(3),
          ),
          clear,
        );
      }
      canvas.restore();
    }
  }

  /// 高亮、选中的框顺着字的方向（横排左右、竖排上下）两头放出 [d]
  Rect _alongText(Rect r, double d) => layout.vertical
      ? Rect.fromLTRB(r.left, r.top - d, r.right, r.bottom + d)
      : Rect.fromLTRB(r.left - d, r.top, r.right + d, r.bottom);

  /// 横排的正文：段落、图片、标题装饰、章末
  void _paintBody(Canvas canvas, Rect body) {
    final t = layout.typography;
    // 印章样式的印章垫在标题的字下面
    _paintTitleDecor(canvas, body, under: true);
    final bold = t.boldPasses;
    for (final f in page.fragments) {
      final p = layout.paragraphs[f.para];
      final top = p.lineTops[f.firstLine];
      final bottom = p.lineBottoms[f.lastLine];
      final x = body.left + p.left;
      final y = body.top + f.y;
      final painter = p.painter;
      if (painter != null) {
        canvas
          ..save()
          ..clipRect(
            Rect.fromLTWH(body.left - 2, y, body.width + 4, bottom - top),
          );
        final origin = Offset(x, y - top);
        painter.paint(canvas, origin);
        // 只有一个字重的下载字体：错开一点点再画几遍加粗（见 ReaderTypography.fakeBold）
        for (final o in bold) {
          painter.paint(canvas, origin + o);
        }
        _paintInlineImages(canvas, p, painter, origin);
        canvas.restore();
      } else if (p.image != null) {
        final s = p.imageSize!;
        _paintImage(
          canvas,
          p.image!,
          Rect.fromLTWH(x + (p.width - s.width) / 2, y, s.width, s.height),
        );
      } else if (p.hidden != null) {
        final d = t.fontSize * markerEm;
        _paintMarker(canvas, Rect.fromLTWH(x, y, d, d));
      } else if (p.isRule) {
        final w = p.ruleLength ?? p.width / 3;
        final ry = y + (bottom - top) / 2;
        canvas.drawLine(
          Offset(x + (p.width - w) / 2, ry),
          Offset(x + (p.width + w) / 2, ry),
          Paint()
            ..color = t.secondaryColor
            ..strokeWidth = 1,
        );
      }
    }

    _paintTitleDecor(canvas, body, under: false);
    final endMark = page.endMark;
    if (endMark != null && t.chapterEnd != ChapterEnd.none) {
      paintChapterEnd(
        canvas,
        body.left,
        body.right,
        body.top + endMark,
        t,
        chapterEndNote,
      );
    }
  }

  /// 竖排的正文（见 vertical.dart）：画布转 90°，段落照横排的样子画（英文、数字跟着转过来，
  /// 汉字是透明的），再把汉字一个一个立着画上去；图片、标记立着画在转过来的位置上
  void _paintVerticalBody(Canvas canvas, Rect body) {
    final t = layout.typography;
    final bold = t.boldPasses;
    // 排版坐标（从原点开始，宽高对调）里的一个框在页面上的位置
    Rect toPage(Rect r) => Rect.fromLTRB(
      body.right - r.bottom,
      body.top + r.left,
      body.right - r.top,
      body.top + r.right,
    );
    final width = body.height;
    final upright = <(Object, Rect)>[];
    canvas
      ..save()
      ..translate(body.right, body.top)
      ..rotate(pi / 2);
    for (final f in page.fragments) {
      final p = layout.paragraphs[f.para];
      final top = p.lineTops[f.firstLine];
      final bottom = p.lineBottoms[f.lastLine];
      final x = p.left;
      final y = f.y;
      final painter = p.painter;
      if (painter != null) {
        canvas
          ..save()
          ..clipRect(Rect.fromLTWH(-2, y, width + 4, bottom - top));
        final origin = Offset(x, y - top);
        painter.paint(canvas, origin);
        for (final o in bold) {
          painter.paint(canvas, origin + o);
        }
        final g = p.upright;
        if (g != null) {
          // 只画这一页上的那几行
          final from = p.lineStarts[f.firstLine];
          final to = f.lastLine + 1 < p.lineCount
              ? p.lineStarts[f.lastLine + 1]
              : 1 << 30;
          for (final (i, box, base) in g.boxesIn(
            painter,
            from,
            to,
            p.baselineAt,
          )) {
            paintUprightGlyph(
              canvas,
              g.charAt(i),
              g.styleAt(i),
              box,
              base,
              origin,
              extra: bold,
            );
          }
        }
        canvas.restore();
        final boxes = painter.inlinePlaceholderBoxes ?? const <TextBox>[];
        for (var i = 0; i < boxes.length && i < p.inlines.length; i++) {
          final r = boxes[i].toRect();
          if (r.center.dy < top || r.center.dy > bottom) continue;
          upright.add((p.inlines[i], toPage(r.shift(origin))));
        }
      } else if (p.image != null) {
        final s = p.imageSize!;
        upright.add((
          p.image!,
          toPage(
            Rect.fromLTWH(x + (p.width - s.width) / 2, y, s.width, s.height),
          ),
        ));
      } else if (p.hidden != null) {
        final d = t.fontSize * markerEm;
        upright.add((p.hidden!, toPage(Rect.fromLTWH(x, y, d, d))));
      } else if (p.isRule) {
        final w = p.ruleLength ?? p.width / 3;
        final ry = y + (bottom - top) / 2;
        canvas.drawLine(
          Offset(x + (p.width - w) / 2, ry),
          Offset(x + (p.width + w) / 2, ry),
          Paint()
            ..color = t.secondaryColor
            ..strokeWidth = 1,
        );
      }
    }
    canvas.restore();
    for (final (item, rect) in upright) {
      switch (item) {
        case final ImageRef ref:
          _paintImage(canvas, ref, rect);
        case HiddenText():
          _paintMarker(canvas, rect);
        case FootnoteRef():
          paintNoteMark(canvas, rect, t);
      }
    }
    final endMark = page.endMark;
    if (endMark != null && t.chapterEnd != ChapterEnd.none) {
      paintChapterEndVertical(
        canvas,
        body.top,
        body.bottom,
        body.right - endMark,
        t,
        chapterEndNote,
      );
    }
  }

  void _paintInlineImages(
    Canvas canvas,
    LaidOutParagraph p,
    TextPainter painter,
    Offset origin,
  ) {
    if (p.inlines.isEmpty) return;
    final boxes = painter.inlinePlaceholderBoxes ?? const <TextBox>[];
    for (var i = 0; i < boxes.length && i < p.inlines.length; i++) {
      final rect = boxes[i].toRect().shift(origin);
      switch (p.inlines[i]) {
        case final ImageRef ref:
          _paintImage(canvas, ref, rect);
        case HiddenText():
          _paintMarker(canvas, rect);
        case FootnoteRef():
          paintNoteMark(canvas, rect, layout.typography);
      }
    }
  }

  /// 章节开头标题的装饰：竖线样式的色条；印章样式的印章（画在字下面）和下面的细线
  void _paintTitleDecor(Canvas canvas, Rect body, {required bool under}) {
    final t = layout.typography;
    final em = t.fontSize;
    for (final f in page.fragments) {
      final p = layout.paragraphs[f.para];
      final d = p.decor;
      if (d == null) continue;
      final x = body.left + p.left;
      final y = body.top + f.y;
      final h = p.lineBottoms[f.lastLine] - p.lineTops[f.firstLine];
      final endsHere = f.lastLine == p.lineCount - 1;
      switch (d.style) {
        case TitleStyle.bar:
          if (under) break;
          // 一段一段的色条连起来：不是最后一段时往下补上段间的空
          final extra = endsHere && !d.last ? p.spacingAfter : 0.0;
          final bx = x - em * titleBarPadEm;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                bx,
                y + (d.first && f.firstLine == 0 ? em * 0.12 : 0),
                em * titleBarWidthEm,
                h + extra - (d.last && endsHere ? em * 0.12 : 0),
              ),
              Radius.circular(em * 0.08),
            ),
            Paint()..color = t.titleColor,
          );
        case TitleStyle.seal:
          final n = d.numberEnd;
          final painter = p.painter;
          if (n == null || painter == null || f.firstLine != 0) break;
          final origin = Offset(x, y - p.lineTops[f.firstLine]);
          final glyph = sealGlyphRect(p);
          if (glyph == null) break;
          final seal = sealRectAround(glyph.shift(origin));
          if (under) {
            paintSealBase(
              canvas,
              seal,
              t.titleColor,
              sealSeed(p.text.substring(0, min(n, p.text.length))),
            );
            break;
          }
          // 细线：印章下面、名称上面，横跨整页。名称在下一行时画在印章和下一行中间，
          // 名称在下一段（这一段只有序号）时画在段后的空里
          final double lineY;
          if (p.lineCount > 1) {
            if (f.lastLine < 1) break;
            // 下一行字的顶（字框按字体的上下沿算，不含行距）
            final start = p.prefixLength + p.charOfLine(1);
            final next = painter.getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: start + 1),
            );
            final nextTop = next.isEmpty
                ? y + p.lineTops[1] - p.lineTops[f.firstLine]
                : next.first.toRect().shift(origin).top;
            lineY = (seal.bottom + nextTop) / 2;
          } else {
            lineY = y + h + p.spacingAfter / 2;
          }
          canvas.drawLine(
            Offset(body.left, lineY),
            Offset(body.right, lineY),
            Paint()
              ..color = t.textColor.withValues(alpha: t.dimImages ? 0.45 : 0.6)
              ..strokeWidth = max(1.0, em * 0.06),
          );
        case TitleStyle.classic:
          break;
      }
    }
  }

  /// 章末：顶边在 [top]，从 [left] 到 [right]。
  /// "本章已读完"灰色小字、横跨整页的细线、左下一方"大备"印章，印章右边底对齐一行 [note]（这本书读到哪了）
  static void paintChapterEnd(
    Canvas canvas,
    double left,
    double right,
    double top,
    ReaderTypography t,
    String note,
  ) {
    final em = t.fontSize;
    final family = t.uiFontFamily ?? ReaderTypography.debugFontFamily;
    TextPainter text(String s, double size, Color color, double maxWidth) =>
        TextPainter(
          text: TextSpan(
            text: s,
            style: TextStyle(
              fontSize: size,
              height: 1.2,
              color: color,
              fontFamily: family,
              letterSpacing: size * 0.08,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 2,
          ellipsis: '…',
        )..layout(maxWidth: max(1, maxWidth));
    final width = right - left;
    final done = text(S.chapterEndDone, em * 0.7, t.secondaryColor, width);
    done.paint(canvas, Offset(left, top));
    final lineY = top + done.height + em * 0.75;
    canvas.drawLine(
      Offset(left, lineY),
      Offset(right, lineY),
      Paint()
        ..color = t.secondaryColor.withValues(alpha: 0.55)
        ..strokeWidth = 1,
    );
    done.dispose();
    final side = em * chapterEndSealEm;
    final seal = Rect.fromLTWH(left, lineY + em * 0.9, side, side);
    _paintEndSeal(canvas, seal, t);
    if (note.isNotEmpty) {
      final gap = em * 0.7;
      final info = text(note, em * 0.62, t.secondaryColor, width - side - gap);
      info.paint(canvas, Offset(seal.right + gap, seal.bottom - info.height));
      info.dispose();
    }
  }

  /// 竖排的章末：横排的样子转过来——最右一列"本章已读完"，往左一条从上到下的细线，
  /// 线左边上方一方印章，印章下面一列 [note]。[right] 是章末最右边（页面坐标）。
  static void paintChapterEndVertical(
    Canvas canvas,
    double top,
    double bottom,
    double right,
    ReaderTypography t,
    String note,
  ) {
    final em = t.fontSize;
    final family = t.uiFontFamily ?? ReaderTypography.debugFontFamily;
    TextStyle small(double size) =>
        TextStyle(fontSize: size, color: t.secondaryColor, fontFamily: family);
    final doneW = em * 0.7 * 1.2;
    paintVerticalText(
      canvas,
      S.chapterEndDone,
      small(em * 0.7),
      right - doneW / 2,
      top,
      bottom - top,
    );
    final lineX = right - doneW - em * 0.6;
    canvas.drawLine(
      Offset(lineX, top),
      Offset(lineX, bottom),
      Paint()
        ..color = t.secondaryColor.withValues(alpha: 0.55)
        ..strokeWidth = 1,
    );
    final side = em * chapterEndSealEm;
    final seal = Rect.fromLTWH(lineX - em * 0.7 - side, top, side, side);
    _paintEndSeal(canvas, seal, t);
    if (note.isNotEmpty) {
      final size = em * 0.62;
      final y = seal.bottom + em * 0.7;
      paintVerticalText(
        canvas,
        note,
        small(size),
        seal.left + size * 0.6,
        y,
        max(0, bottom - y),
      );
    }
  }

  /// 章末的"大备"印章
  static void _paintEndSeal(Canvas canvas, Rect seal, ReaderTypography t) {
    final side = seal.width;
    paintSealBase(canvas, seal, t.titleColor, sealSeed('${t.titleTone}end'));
    final mark = TextPainter(
      text: TextSpan(
        text: S.chapterEndSeal,
        style: TextStyle(
          fontSize: side * 0.34,
          height: 1,
          fontWeight: FontWeight.w700,
          fontFamily: t.fontFamily ?? ReaderTypography.debugFontFamily,
          color: t.sealInk,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: side);
    mark.paint(canvas, seal.center - Offset(mark.width / 2, mark.height / 2));
    mark.dispose();
  }

  /// 注释标记：橙色小圆圈里一个白色的"注"字（深色主题暗一些，不刺眼）
  static void paintNoteMark(Canvas canvas, Rect rect, ReaderTypography t) {
    final d = min(rect.height, rect.width / 1.2);
    final c = rect.center;
    final dark = t.background.computeLuminance() < 0.25;
    canvas.drawCircle(
      c,
      d / 2,
      Paint()..color = dark ? const Color(0xFFB7652E) : const Color(0xFFE0782F),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: '注',
        style: TextStyle(
          fontSize: d * 0.62,
          height: 1,
          color: dark ? const Color(0xFFF3E4D6) : const Color(0xFFFFFFFF),
          fontFamily: t.fontFamily ?? ReaderTypography.debugFontFamily,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  /// 被净化隐藏的地方：灰色小圆圈里一个"广"字，点它可以看原文
  void _paintMarker(Canvas canvas, Rect rect) {
    final t = layout.typography;
    final d = rect.shortestSide;
    final c = rect.center;
    canvas.drawCircle(
      c,
      d / 2,
      Paint()..color = t.secondaryColor.withValues(alpha: 0.16),
    );
    canvas.drawCircle(
      c,
      d / 2 - 0.5,
      Paint()
        ..color = t.secondaryColor.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: '广',
        style: TextStyle(
          fontSize: d * 0.6,
          height: 1,
          color: t.secondaryColor,
          fontFamily: t.fontFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  void _paintImage(Canvas canvas, ImageRef ref, Rect dst) {
    final img = images?.call(ref);
    if (img == null) {
      canvas.drawRect(
        dst,
        Paint()
          ..color = layout.typography.secondaryColor.withValues(alpha: 0.12),
      );
      return;
    }
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (layout.typography.dimImages) paint.colorFilter = _dim;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      dst,
      paint,
    );
  }

  /// 深色主题下图片亮度降到 80%
  static const _dim = ColorFilter.matrix(<double>[
    0.8, 0, 0, 0, 0, //
    0, 0.8, 0, 0, 0,
    0, 0, 0.8, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  bool shouldRepaint(PagePainter old) =>
      old.layout != layout ||
      old.page != page ||
      old.header != header ||
      old.footer != footer ||
      old.footerLeft != footerLeft ||
      old.noteIcon != noteIcon ||
      old.bodyOnly != bodyOnly ||
      old.paper != paper ||
      old.imageVersion != imageVersion ||
      !listEquals(old.marks, marks) ||
      !listEquals(old.highlights, highlights) ||
      !listEquals(old.decorations, decorations) ||
      old.chapterEndNote != chapterEndNote ||
      old.bookmark != bookmark;
}

/// 页面右上角的书签：从页面顶边垂下来的一条丝带，下端剪成燕尾，带一点阴影
void paintBookmarkRibbon(Canvas canvas, Size page, Color color) {
  const w = 14.0, h = 38.0, notch = 6.0, right = 22.0;
  final x = page.width - right - w;
  final path = Path()
    ..moveTo(x, 0)
    ..lineTo(x + w, 0)
    ..lineTo(x + w, h)
    ..lineTo(x + w / 2, h - notch)
    ..lineTo(x, h)
    ..close();
  canvas.drawShadow(path, const Color(0x66000000), 2, false);
  canvas.drawPath(path, Paint()..color = color);
  // 丝带上一道浅色的压线，看起来不是一块平涂的色块
  canvas.drawLine(
    Offset(x + 2.5, 0),
    Offset(x + 2.5, h - notch * 0.6),
    Paint()
      ..color = const Color(0x33FFFFFF)
      ..strokeWidth = 1,
  );
}

/// 页眉（章节名）和页脚（左边时间电量，右边页码进度），画在正文区域 [body] 的上下方。
/// 页脚右边随笔记小图标的位置（页面坐标）。点击区域见 [noteIconTapRect]。
Rect noteIconRect(Rect body) => Rect.fromLTWH(
  body.right - noteIconSize,
  body.bottom + 9,
  noteIconSize,
  noteIconSize,
);

/// 随笔记小图标的点击区域（比图标大一圈，好点）
Rect noteIconTapRect(Rect body) => noteIconRect(body).inflate(14);

const noteIconSize = 15.0;

/// 随笔记图标：一支细笔（画在页面上，颜色和页码一样淡）
const noteIconGlyph = Icons.edit_outlined;

void paintPageChrome(
  Canvas canvas,
  ReaderTypography t,
  Rect body,
  String header,
  String footer,
  String footerLeft, {
  bool noteIcon = false,
}) {
  void draw(String text, Offset at, double width, TextAlign align) {
    if (text.isEmpty) return;
    final tp = TextPainter(
      text: TextSpan(text: text, style: t.small),
      textAlign: align,
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(minWidth: width, maxWidth: width);
    tp.paint(canvas, at);
    tp.dispose();
  }

  draw(header, Offset(body.left, body.top - 28), body.width, TextAlign.left);
  // 有随笔记图标时页码往左让出图标的位置
  final iconRoom = noteIcon ? noteIconSize + 10 : 0.0;
  draw(
    footer,
    Offset(body.left, body.bottom + 10),
    body.width - iconRoom,
    TextAlign.right,
  );
  if (noteIcon) {
    final r = noteIconRect(body);
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(noteIconGlyph.codePoint),
        style: TextStyle(
          fontFamily: noteIconGlyph.fontFamily,
          fontSize: noteIconSize,
          height: 1,
          color: t.secondaryColor.withValues(alpha: 0.9),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, r.topLeft);
    tp.dispose();
  }
  draw(
    footerLeft,
    Offset(body.left, body.bottom + 10),
    body.width / 2,
    TextAlign.left,
  );
}

/// 上下滚动模式的固定页眉页脚：盖住正文区域以外滚过来的内容。
class PageChromePainter extends CustomPainter {
  PageChromePainter({
    required this.typography,
    required this.body,
    required this.header,
    required this.footer,
    this.footerLeft = '',
    this.noteIcon = false,
  });

  final ReaderTypography typography;
  final Rect body;
  final String header;
  final String footer;
  final String footerLeft;
  final bool noteIcon;

  @override
  void paint(Canvas canvas, Size size) {
    // 正文区域外面不用再盖一层底色：滚动的页面已经裁在正文区域里，纸纹从下面透上来
    paintPageChrome(
      canvas,
      typography,
      body,
      header,
      footer,
      footerLeft,
      noteIcon: noteIcon,
    );
  }

  @override
  bool shouldRepaint(PageChromePainter old) =>
      old.typography != typography ||
      old.body != body ||
      old.header != header ||
      old.footer != footer ||
      old.footerLeft != footerLeft ||
      old.noteIcon != noteIcon;
}

/// 页面上的装饰：选中、高亮（画在文字下面）、直线、波浪线（画在文字下边）、
/// 选文字时整页的蒙层（[PageDecoration.rects] 是不蒙的地方：选中的字、拖动的框）
enum DecorationKind { selection, highlight, line, wave, veil }

/// 一种装饰的几个方框（页面坐标，一行一个）
class PageDecoration {
  const PageDecoration(this.kind, this.color, this.rects);

  final DecorationKind kind;
  final Color color;
  final List<Rect> rects;

  @override
  bool operator ==(Object other) =>
      other is PageDecoration &&
      other.kind == kind &&
      other.color == color &&
      listEquals(other.rects, rects);

  @override
  int get hashCode => Object.hash(kind, color, Object.hashAll(rects));
}

/// 波浪线：从 [left] 到 [right]，中线在 [y]，上下起伏 [amp]
Path wavePath(double left, double right, double y, {double amp = 1.5}) {
  // 一个起伏 18 像素（约一个字宽）：稀疏、舒展，一眼看得出是波浪
  const wave = 18.0;
  final path = Path()..moveTo(left, y);
  var x = left;
  var up = true;
  while (x < right) {
    final nx = min(x + wave / 2, right);
    path.quadraticBezierTo((x + nx) / 2, y + (up ? -amp : amp) * 2, nx, y);
    x = nx;
    up = !up;
  }
  return path;
}
