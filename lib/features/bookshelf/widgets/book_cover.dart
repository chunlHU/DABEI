import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../app/strings.dart';
import '../../../app/theme.dart';
import '../title_keywords.dart';
import 'cover_designs.dart';

/// 书皮的颜色：几种沉静的大地色，和鼠尾草绿协调；按书名选，同一本书每次都是同一个颜色。
abstract final class BookTones {
  static const palette = [
    Color(0xFF7E9479), // 鼠尾草
    Color(0xFF5F7457), // 苔绿
    Color(0xFF5E6E7E), // 石板蓝
    Color(0xFF45556A), // 墨蓝
    Color(0xFFA8775E), // 陶土
    Color(0xFFAE8F57), // 赭黄
    Color(0xFF8B8579), // 岩灰
    Color(0xFF7A6170), // 藕紫
    Color(0xFF5D7C7A), // 青灰
    Color(0xFF6F5B4B), // 赭褐
  ];

  /// 书皮上的字（象牙白）
  static const ink = Color(0xFFF6F3EA);

  static int hashOf(String s) {
    var h = 0;
    for (final c in s.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h;
  }

  static Color of(String title) => palette[hashOf(title) % palette.length];
}

/// 本机没有文件的书：去色、变淡
Widget _faded(Widget child) => Opacity(
  opacity: 0.45,
  child: ColorFiltered(
    colorFilter: const ColorFilter.matrix(<double>[
      0.33, 0.33, 0.33, 0, 0, //
      0.33, 0.33, 0.33, 0, 0, //
      0.33, 0.33, 0.33, 0, 0, //
      0, 0, 0, 1, 0, //
    ]),
    child: child,
  ),
);

/// 书籍封面：EPUB 自带封面显示图片；TXT 和没有封面的书显示文字封面。
/// 本机没有文件的书（其他设备同步过来的书单）显示为灰色。
/// 图片第一次读出来时淡入（已经在缓存里的直接显示，不淡入）。底下要垫着底色。
Widget fadeInFrame(
  BuildContext context,
  Widget child,
  int? frame,
  bool wasSynchronouslyLoaded,
) => wasSynchronouslyLoaded
    ? child
    : AnimatedOpacity(
        opacity: frame == null ? 0 : 1,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: child,
      );

class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.title,
    this.author,
    this.coverFile,
    this.format,
    this.missing = false,
    this.shadow = true,
    this.style = CoverStyle.classic,
    this.seed,
  });

  final String title;
  final String? author;
  final String? coverFile;
  final String? format;
  final bool missing;

  /// 底下一点点影子（翻书动画里不要）
  final bool shadow;

  /// 没有图片时用哪种内置封面
  final CoverStyle style;

  /// 内置封面的配色、随机细节按它选（书的 id）；没给时按书名
  final String? seed;

  @override
  Widget build(BuildContext context) {
    Widget art() => CoverArt(
      style: style,
      title: title,
      author: author,
      format: format,
      seed: seed ?? title,
    );
    Widget cover = coverFile == null
        ? art()
        // 图片还没读出来时先是这本书的底色，读出来后淡入（不会先空一下再"跳"出来）
        : ColoredBox(
            color: BookTones.of(title),
            child: Image.file(
              File(coverFile!),
              fit: BoxFit.cover,
              cacheWidth: 360,
              frameBuilder: fadeInFrame,
              errorBuilder: (_, _, _) => art(),
            ),
          );
    if (missing) cover = _faded(cover);
    const radius = BorderRadius.only(
      topRight: Radius.circular(3),
      bottomRight: Radius.circular(3),
      topLeft: Radius.circular(1.5),
      bottomLeft: Radius.circular(1.5),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow
            ? const [
                BoxShadow(
                  color: Color(0x1F1F2420),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
                BoxShadow(
                  color: Color(0x141F2420),
                  blurRadius: 2,
                  offset: Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            cover,
            // 书脊的折痕：左边一道很淡的暗线和高光，图片封面也像一本书
            const Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 7,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color(0x26000000),
                      Color(0x12FFFFFF),
                      Color(0x00000000),
                    ],
                    stops: [0, 0.55, 1],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 文字封面：沉静的底色，书名（界面字体）、一道细线、作者，右下角小小的格式。
class TextCover extends StatelessWidget {
  const TextCover({super.key, required this.title, this.author, this.format});

  final String title;
  final String? author;
  final String? format;

  /// 兼容旧代码：书皮颜色
  static Color colorFor(String title) => BookTones.of(title);

  @override
  Widget build(BuildContext context) {
    final base = BookTones.of(title);
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth.isFinite ? c.maxWidth : 100.0;
        final tiny = w < 60;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(base, Colors.white, 0.06)!,
                Color.lerp(base, Colors.black, 0.08)!,
              ],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(w * 0.16, w * 0.17, w * 0.1, w * 0.1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: tiny ? 3 : 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: context.titleFont,
                      color: BookTones.ink,
                      fontSize: (w * 0.135).clamp(8, 19),
                      fontWeight: AppWeights.semibold,
                      height: 1.35,
                      letterSpacing: tiny ? 0 : w * 0.006,
                    ),
                  ),
                ),
                if (!tiny) ...[
                  SizedBox(height: w * 0.07),
                  Container(
                    width: w * 0.16,
                    height: 1,
                    color: BookTones.ink.withValues(alpha: 0.5),
                  ),
                  SizedBox(height: w * 0.06),
                  if (author != null)
                    Text(
                      author!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: BookTones.ink.withValues(alpha: 0.78),
                        fontSize: (w * 0.085).clamp(7, 12),
                        letterSpacing: 0.5,
                      ),
                    ),
                  const Spacer(),
                  if (format != null)
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Text(
                        format!.toUpperCase(),
                        style: TextStyle(
                          color: BookTones.ink.withValues(alpha: 0.45),
                          fontSize: (w * 0.065).clamp(6, 9),
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 书脊（本次在读、阅读统计里读完的书）：竖排书名和作者，像图书馆书架上一本本立着的书。
/// 宽度看文件大小（厚书宽一些），高度按书名稍有不同。
/// 有封面图片的书，书脊背景取封面上的一竖条（每本书取的位置固定），看颜色就能认出是哪本书；
/// 文字封面的书用和封面一样的底色。
/// 书名太长时先取关键部分（[spineTitle]），还放不下就把字缩小一点，再放不下最后一个字换成"︙"。
class BookSpine extends StatelessWidget {
  const BookSpine({
    super.key,
    required this.title,
    this.author,
    required this.fileSize,
    this.coverFile,
    this.missing = false,
    this.selected = false,
    this.scale = 1,
    this.tone,
  });

  final String title;
  final String? author;
  final int fileSize;

  /// 书脊的底色（内置封面风格的颜色）；null 时按书名取，和文字封面一样
  final Color? tone;

  /// 封面图片（绝对路径；没有时用文字封面的底色）
  final String? coverFile;
  final bool missing;

  /// 选中了（多选、书架整理）：抬起来一点，顶上一个小勾
  final bool selected;

  /// 本次在读区里小一号
  final double scale;

  static double widthFor(int bytes) {
    final mb = bytes / (1 << 20);
    if (mb < 0.3) return 30;
    if (mb < 2) return 34;
    if (mb < 10) return 38;
    if (mb < 50) return 42;
    return 46;
  }

  static double heightFor(String title) =>
      152 + (BookTones.hashOf(title) % 5) * 7.0;

  /// 竖排书名：字号和显示的字（放不下时缩小字号，最后截断）
  static (double, List<String>) fitTitle(String title, double w, double h) {
    final chars = spineTitle(title).characters
        .where((ch) => ch.trim().isNotEmpty)
        .toList();
    var size = (w * 0.36).clamp(11.0, 15.0);
    int room() => ((h - 64) / (size * 1.18)).floor().clamp(1, 60);
    while (chars.length > room() && size > 9) {
      size = max(9.0, size - 0.5);
    }
    final r = room();
    return (size, chars.length > r ? [...chars.take(r - 1), '︙'] : chars);
  }

  /// 取封面上哪一竖条（-0.8 到 0.8，按书名固定；两头是封面的边和书脊折痕，不取）
  static double stripOf(String title) =>
      (BookTones.hashOf('$title#strip') % 1000) / 1000 * 1.6 - 0.8;

  @override
  Widget build(BuildContext context) {
    final w = widthFor(fileSize) * scale, h = heightFor(title) * scale;
    final base = this.tone ?? BookTones.of(title);
    final (size, shown) = fitTitle(title, w / scale, h / scale);
    final who = author?.characters.take(3).join();
    final image = coverFile != null;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 3;
    // 文字封面的底色（也是封面图片读不出来时的样子）
    final tone = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(base, Colors.black, 0.12)!,
            Color.lerp(base, Colors.white, 0.08)!,
            base,
            Color.lerp(base, Colors.black, 0.16)!,
          ],
          stops: const [0, 0.22, 0.7, 1],
        ),
      ),
    );
    // 书脊的圆柱感：两边暗一点；封面图上再压暗一层，字才看得清
    final shade = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color(image ? 0x66000000 : 0x00000000),
            Color(image ? 0x2E000000 : 0x00000000),
            Color(image ? 0x38000000 : 0x00000000),
            Color(image ? 0x70000000 : 0x00000000),
          ],
          stops: const [0, 0.25, 0.7, 1],
        ),
      ),
    );
    final textShadow = image
        ? const [Shadow(color: Color(0x99000000), blurRadius: 3)]
        : null;

    Widget spine = Container(
      width: w,
      height: h,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
        boxShadow: selected
            ? const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 8,
                  offset: Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 底色一直垫着；封面图片读出来后淡入
          tone,
          if (image)
            Image.file(
              File(coverFile!),
              fit: BoxFit.fitHeight,
              alignment: Alignment(stripOf(title), 0),
              cacheHeight: (h * dpr).round(),
              frameBuilder: fadeInFrame,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          shade,
          _spineText(context, size, shown, who, h, textShadow),
        ],
      ),
    );
    if (missing) spine = _faded(spine);
    return Semantics(
      label: title,
      button: true,
      selected: selected,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        offset: Offset(0, selected ? -12 / h : 0),
        child: spine,
      ),
    );
  }

  /// 书脊上的字和烫印线（按原始大小排，再整体缩放到 [scale]）
  Widget _spineText(
    BuildContext context,
    double size,
    List<String> shown,
    String? who,
    double h,
    List<Shadow>? textShadow,
  ) => FittedBox(
    fit: BoxFit.fill,
    child: SizedBox(
      width: widthFor(fileSize),
      height: h / scale,
      child: Stack(
        children: [
          // 上下两道细线（书脊上的烫印线）
          for (final top in [10.0, h / scale - 12])
            Positioned(
              left: 4,
              right: 4,
              top: top,
              child: Container(
                height: 0.8,
                color: BookTones.ink.withValues(alpha: 0.35),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            top: 20,
            bottom: 34,
            child: Column(
              children: [
                for (final ch in shown)
                  SizedBox(
                    height: size * 1.18,
                    child: Center(
                      child: Text(
                        ch,
                        style: TextStyle(
                          fontFamily: context.titleFont,
                          fontSize: size,
                          height: 1,
                          fontWeight: AppWeights.semibold,
                          color: BookTones.ink,
                          shadows: textShadow,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (who != null && who.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: Text(
                who,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  fontSize: 7.5,
                  color: BookTones.ink.withValues(alpha: 0.8),
                  shadows: textShadow,
                ),
              ),
            ),
          if (selected)
            const Positioned(
              left: 0,
              right: 0,
              top: 1,
              child: Center(
                child: Icon(
                  Icons.check_circle_rounded,
                  size: 13,
                  color: BookTones.ink,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// 书架上显示的进度文字。
String shelfProgressText({required bool missing, double? percent}) {
  if (missing) return S.shelfNotImported;
  if (percent == null) return S.shelfUnread;
  return S.shelfProgress((percent * 100).clamp(0, 100).floor());
}
