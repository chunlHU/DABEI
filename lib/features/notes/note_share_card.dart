import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/app_paths.dart';
import '../bookshelf/book_covers.dart' show ShelfCover;
import '../bookshelf/widgets/book_cover.dart';
import '../settings/my_profile.dart';
import 'ai_card.dart';
import 'card_styles.dart';
import 'note_card.dart';
import 'note_labels.dart';
import 'note_repository.dart';
import 'note_sheet.dart' show formatDuration;
import 'notes_book_card.dart' show shelfByIdProvider;

/// 导出的笔记卡片图片。几种版式（见 [CardTemplate]）共用同样的内容：
/// 大字是我的随笔（没写随笔时是原文），写了随笔的另外放原文；书名、章节、作者；"摘录于 / 划线于 / 写于 日期"；"大备读书"。
/// 配色是双色的（见 [cardPalettes]），可以换成自己的图片做背景；字体可以选下载过的正文字体。
class NoteShareCard extends ConsumerWidget {
  const NoteShareCard({
    super.key,
    required this.item,
    this.width = 360,
    this.style = const NoteCardStyle(),
    this.fontFamily,
  });

  final NoteWithBook item;
  final double width;
  final NoteCardStyle style;

  /// 卡片上的字体（加载好的字体族名）；null 用界面的标题字体
  final String? fontFamily;

  /// "笔记颜色"配色的深色：笔记的颜色标签，调到白字看得清；没选颜色时用 App 的鼠尾草绿
  static Color colorOf(String? color) =>
      _readable(NoteColor.of(color)?.color ?? const Color(0xFF6F927B));

  /// 饱和度压低一点（不刺眼），再往暗里调到白字的对比度够（亮度 ≤ 0.2）
  static Color _readable(Color c) {
    var hsl = HSLColor.fromColor(c);
    hsl = hsl.withSaturation(hsl.saturation.clamp(0.0, 0.42));
    hsl = hsl.withLightness(hsl.lightness.clamp(0.3, 0.56));
    var out = hsl.toColor();
    while (out.computeLuminance() > 0.2 && hsl.lightness > 0.3) {
      hsl = hsl.withLightness(hsl.lightness - 0.02);
      out = hsl.toColor();
    }
    return out;
  }

  /// "摘录于""划线于""写于"
  static String stampOf(List<String> tags, int createdAt) {
    final d = NoteCard.dateOf(createdAt);
    if (tags.contains('摘录')) return S.shareCardExcerptAt(d);
    if (tags.contains('划线')) return S.shareCardMarkedAt(d);
    return S.shareCardWrittenAt(d);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = item.note;
    final b = item.book;
    final palette = style.palette == CardPalette.noteId
        ? CardPalette.ofNote(colorOf(n.color))
        : cardPaletteOf(style.palette);
    final photoPath = style.photo;
    final photo = photoPath == null
        ? null
        : File(ref.watch(appPathsProvider).abs(photoPath));
    final body = n.hasText ? n.body!.trim() : null;
    // PDF 笔记的原文是图片（卡片上暂时不放图）：有誊写用誊写，没有就写第几页
    final quote = switch ((n.quote.trim(), n.anchor?.pdf)) {
      ('', final pdf?) => S.pdfPageN(pdf.page + 1),
      (final q, _) => q,
    };
    final me = ref.watch(myProfileProvider);
    final data = _CardData(
      title: b?.title ?? S.notesBookMissing,
      author: b?.author?.trim() ?? '',
      chapter: n.anchor?.chapter?.trim() ?? '',
      body: body,
      quote: quote,
      voice: body == null && (n.hasAudio || n.audioElsewhere)
          ? S.noteVoiceLength(
              formatDuration(Duration(milliseconds: n.audioMs ?? 0)),
            )
          : null,
      stamp: stampOf(n.tagList, n.createdAt),
      date: NoteCard.dateOf(n.createdAt),
      nickname: me.nickname.isEmpty ? S.shareCardReader : me.nickname,
      font: fontFamily ?? context.titleFont,
      cover: b == null
          ? null
          : ref.watch(shelfByIdProvider.select((m) => m[b.id])) == null
          ? BookCover(title: b.title, author: b.author, seed: b.id)
          : ShelfCover(item: ref.watch(shelfByIdProvider)[b.id]!),
    );
    final photoLayer = photo != null && photo.existsSync()
        ? _Photo(photo)
        : null;
    // AI 定制：画好的图；还没画时先用原照片
    File? art;
    for (final rel in [style.aiImage, style.aiPhoto]) {
      if (rel == null) continue;
      final f = File(ref.watch(appPathsProvider).abs(rel));
      if (f.existsSync()) {
        art = f;
        break;
      }
    }
    return SizedBox(
      width: width,
      // 图片里的字不跟着系统字号放大（每个人导出的图一样）
      child: MediaQuery.withNoTextScaling(
        child: DefaultTextStyle.merge(
          style: TextStyle(fontFamily: data.font),
          child: switch (style.template) {
            CardTemplate.classic => _Classic(data, palette, photoLayer),
            CardTemplate.duo => _Duo(data, palette, photoLayer),
            CardTemplate.paper => _Paper(data, palette, photoLayer),
            CardTemplate.emboss => _Emboss(data, palette, photoLayer),
            CardTemplate.letter => _Letter(data, palette, photoLayer),
            CardTemplate.ai => _AiArt(data, art),
          },
        ),
      ),
    );
  }
}

/// 背景图片解码成多宽（卡片 360 宽、按 3 倍存图）
const cardPhotoCacheWidth = 1200;

/// 卡片上要放的内容
class _CardData {
  const _CardData({
    required this.title,
    required this.author,
    required this.chapter,
    required this.body,
    required this.quote,
    required this.voice,
    required this.stamp,
    required this.date,
    required this.nickname,
    required this.font,
    required this.cover,
  });

  final String title;
  final String author;
  final String chapter;

  /// 我的随笔（没写时 null）
  final String? body;
  final String quote;

  /// 只录了语音：语音时长
  final String? voice;
  final String stamp;
  final String date;
  final String nickname;
  final String? font;

  /// 书的封面（纸页版式用；书删了时 null）
  final Widget? cover;

  /// 大字：我的随笔，没写时是原文
  String get main => body ?? quote;

  /// 写了随笔时另外放的原文
  String? get extraQuote => body != null && quote.isNotEmpty ? quote : null;

  String get source => chapter.isEmpty ? title : '$title · $chapter';
}

/// 自己选的背景图片：铺满，盖一层颜色让字看得清（[tint] 的不透明度决定压多暗 / 多亮）
class _Photo extends StatelessWidget {
  const _Photo(this.file, {this.tint});

  final File file;
  final Color? tint;

  _Photo tinted(Color c) => _Photo(file, tint: c);

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Image.file(
        file,
        fit: BoxFit.cover,
        cacheWidth: cardPhotoCacheWidth,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      ColoredBox(color: tint ?? const Color(0x73000000)),
    ],
  );
}

/// 一道细线中间一个点："——•——"
class _Ornament extends StatelessWidget {
  const _Ornament(this.color, {this.width = 96});

  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: 8,
    child: CustomPaint(painter: _OrnamentPainter(color)),
  );
}

class _OrnamentPainter extends CustomPainter {
  _OrnamentPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2, mid = size.width / 2;
    final line = Paint()
      ..color = color
      ..strokeWidth = 0.8;
    canvas
      ..drawLine(Offset(0, y), Offset(mid - 8, y), line)
      ..drawLine(Offset(mid + 8, y), Offset(size.width, y), line)
      ..drawCircle(Offset(mid, y), 1.8, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_OrnamentPainter old) => old.color != color;
}

/// 原文：小一号，左边一道细线
Widget _quoteBlock(String text, Color color, Color bar, {double size = 14}) =>
    Container(
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: bar, width: 2)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: size, height: 1.75, color: color),
      ),
    );

Widget _voiceLine(String text, Color color) => Row(
  children: [
    Icon(Icons.graphic_eq_rounded, size: 16, color: color),
    const SizedBox(width: 6),
    Text(text, style: TextStyle(fontSize: 13, color: color)),
  ],
);

// ---------------- 经典 ----------------

/// 经典（原来那款，参考微信读书的书摘卡）：顶部头像、昵称、日期，中间大字，
/// 下面"/ 书名 · 章节"和作者，最下面一道细线、左下角"大备读书"。默认正方形，字多了往下长。
class _Classic extends StatelessWidget {
  const _Classic(this.d, this.palette, this.photo);

  final _CardData d;
  final CardPalette palette;
  final _Photo? photo;

  @override
  Widget build(BuildContext context) {
    const fg = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.78);
    final faint = Colors.white.withValues(alpha: 0.32);
    // 默认正方形，字多了往下长
    return LayoutBuilder(
      builder: (context, c) => Stack(
        children: [
          Positioned.fill(child: photo ?? ColoredBox(color: palette.deep)),
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxWidth),
            child: IntrinsicHeight(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 30, 28, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                      child: const ProfileAvatar(size: 44),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      d.nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: AppWeights.semibold,
                        color: fg,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      d.stamp,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: soft,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 26),
                    Text(
                      d.main,
                      style: const TextStyle(
                        fontSize: 18,
                        height: 1.8,
                        letterSpacing: 0.4,
                        color: fg,
                      ),
                    ),
                    if (d.voice != null) ...[
                      const SizedBox(height: 12),
                      _voiceLine(d.voice!, soft),
                    ],
                    if (d.extraQuote != null) ...[
                      const SizedBox(height: 16),
                      _quoteBlock(d.extraQuote!, soft, faint),
                    ],
                    const SizedBox(height: 22),
                    Text(
                      '/ ${d.source}',
                      style: TextStyle(fontSize: 14, height: 1.6, color: soft),
                    ),
                    if (d.author.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 11, top: 2),
                        child: Text(
                          d.author,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.6,
                            color: soft,
                          ),
                        ),
                      ),
                    const Spacer(),
                    const SizedBox(height: 24),
                    Container(height: 0.8, color: faint),
                    const SizedBox(height: 14),
                    Text(
                      S.shareCardBrand,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: AppWeights.semibold,
                        letterSpacing: 1.5,
                        color: Colors.white.withValues(alpha: 0.86),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- 双色 ----------------

/// 双色：上面浅色、下面深色两块（像双色色卡），斜斜地透进一点光；
/// 中间浮着一张浅色卡片，底下有柔和的投影，看着是立起来的。日期在上，"大备读书"在下面的深色上。
class _Duo extends StatelessWidget {
  const _Duo(this.d, this.palette, this.photo);

  final _CardData d;
  final CardPalette palette;
  final _Photo? photo;

  @override
  Widget build(BuildContext context) {
    final onTop = photo == null ? palette.ink : Colors.white;
    final onBottom = photo == null
        ? palette.onDeep.withValues(alpha: 0.85)
        : Colors.white.withValues(alpha: 0.9);
    final card = Color.lerp(palette.light, Colors.white, 0.22)!;
    return Stack(
      children: [
        Positioned.fill(
          child:
              photo ??
              Stack(
                fit: StackFit.expand,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 42,
                        child: ColoredBox(color: palette.light),
                      ),
                      Expanded(
                        flex: 58,
                        child: ColoredBox(color: palette.deep),
                      ),
                    ],
                  ),
                  // 从左上角斜着透进来的光
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0x26FFFFFF),
                          Color(0x00FFFFFF),
                          Color(0x14000000),
                        ],
                        stops: [0, 0.55, 1],
                      ),
                    ),
                  ),
                ],
              ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 440),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(26, 30, 26, 26),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  children: [
                    Text(
                      d.stamp,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        letterSpacing: 3,
                        color: onTop,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 8),
                    _Ornament(onTop.withValues(alpha: 0.7), width: 80),
                    const SizedBox(height: 22),
                    // 浮起来的卡片：两层投影（远处一大片淡的、近处一小圈深的）
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
                      decoration: BoxDecoration(
                        color: card,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.45),
                          width: 0.8,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x47000000),
                            blurRadius: 30,
                            offset: Offset(0, 16),
                          ),
                          BoxShadow(
                            color: Color(0x1F000000),
                            blurRadius: 6,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.main,
                            style: TextStyle(
                              fontSize: 17,
                              height: 1.85,
                              letterSpacing: 0.4,
                              color: palette.ink,
                            ),
                          ),
                          if (d.voice != null) ...[
                            const SizedBox(height: 10),
                            _voiceLine(
                              d.voice!,
                              palette.ink.withValues(alpha: 0.7),
                            ),
                          ],
                          if (d.extraQuote != null) ...[
                            const SizedBox(height: 14),
                            _quoteBlock(
                              d.extraQuote!,
                              palette.ink.withValues(alpha: 0.68),
                              palette.deep.withValues(alpha: 0.3),
                              size: 13.5,
                            ),
                          ],
                          const SizedBox(height: 20),
                          Center(
                            child: _Ornament(
                              palette.deep.withValues(alpha: 0.55),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Center(
                            child: Text(
                              '《${d.title}》',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14.5,
                                height: 1.5,
                                fontWeight: AppWeights.semibold,
                                color: palette.ink,
                              ),
                            ),
                          ),
                          if (d.author.isNotEmpty || d.chapter.isNotEmpty)
                            Center(
                              child: Text(
                                [
                                  d.author,
                                  d.chapter,
                                ].where((x) => x.isNotEmpty).join(' · '),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.6,
                                  color: palette.ink.withValues(alpha: 0.6),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 28),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 0.8,
                          color: onBottom.withValues(alpha: 0.5),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Text(
                          S.shareCardBrand,
                          style: TextStyle(
                            fontSize: 14,
                            letterSpacing: 4,
                            color: onBottom,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Container(
                          height: 0.8,
                          color: onBottom.withValues(alpha: 0.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------- 纸页 ----------------

/// 纸页：桌面上几张纸错开叠着（每张一点投影），最上面一张左边三个装订孔；
/// 左上角是书的封面（白边、投影，下面写日期），右边书名、一道短线、作者；下面原文和随笔。
class _Paper extends StatelessWidget {
  const _Paper(this.d, this.palette, this.photo);

  final _CardData d;
  final CardPalette palette;
  final _Photo? photo;

  @override
  Widget build(BuildContext context) {
    final desk = Color.lerp(palette.light, const Color(0xFF8C8C8C), 0.28)!;
    final sheet = Color.lerp(palette.light, Colors.white, 0.5)!;
    final under = Color.lerp(palette.light, Colors.white, 0.3)!;
    const shadow = [
      BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 4)),
    ];
    Widget back(double angle, Offset shift) => Positioned.fill(
      child: Transform.translate(
        offset: shift,
        child: Transform.rotate(
          angle: angle,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: under,
              borderRadius: BorderRadius.circular(3),
              boxShadow: shadow,
            ),
          ),
        ),
      ),
    );
    final ink = Color.lerp(palette.ink, Colors.black, 0.35)!;
    return Stack(
      children: [
        Positioned.fill(child: photo ?? ColoredBox(color: desk)),
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 34, 26, 40),
          child: Stack(
            children: [
              back(-0.045, const Offset(-6, 8)),
              back(0.035, const Offset(7, 12)),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: sheet,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: shadow,
                ),
                child: Stack(
                  children: [
                    // 三个装订孔
                    Positioned(
                      left: 10,
                      top: 0,
                      bottom: 0,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (var i = 0; i < 3; i++)
                            Container(
                              width: 11,
                              height: 11,
                              decoration: BoxDecoration(
                                color: desk,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0x33000000),
                                  width: 0.8,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(36, 24, 22, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (d.cover != null) ...[
                                Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    5,
                                    5,
                                    5,
                                    4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(2),
                                    boxShadow: shadow,
                                  ),
                                  child: Column(
                                    children: [
                                      SizedBox(
                                        width: 72,
                                        height: 102,
                                        child: d.cover,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        d.date,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: ink.withValues(alpha: 0.7),
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 18),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      d.title,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 20,
                                        height: 1.4,
                                        color: palette.deep,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Container(
                                      width: 40,
                                      height: 1.2,
                                      color: palette.deep,
                                    ),
                                    if (d.author.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      Text(
                                        d.author,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: palette.deep.withValues(
                                            alpha: 0.85,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (d.cover == null) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        d.date,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: ink.withValues(alpha: 0.6),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),
                          // 原文在前（深色），随笔在后（灰一点）
                          Text(
                            d.quote.isEmpty ? d.main : d.quote,
                            style: TextStyle(
                              fontSize: 15.5,
                              height: 1.8,
                              letterSpacing: 0.3,
                              color: ink,
                            ),
                          ),
                          if (d.body != null && d.quote.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(
                              d.body!,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.75,
                                color: ink.withValues(alpha: 0.6),
                              ),
                            ),
                          ],
                          if (d.voice != null) ...[
                            const SizedBox(height: 10),
                            _voiceLine(d.voice!, ink.withValues(alpha: 0.6)),
                          ],
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  d.chapter,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: ink.withValues(alpha: 0.5),
                                  ),
                                ),
                              ),
                              Text(
                                S.shareCardBrand,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  letterSpacing: 2,
                                  color: palette.deep.withValues(alpha: 0.75),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------- 浮雕 ----------------

/// 浮雕：深色底（中间亮、四周暗），上面凸起一块浅色的牌子（左上一道亮边、右下一片投影）；
/// 牌子顶上一枚压进去的圆章，写书名的第一个字。
class _Emboss extends StatelessWidget {
  const _Emboss(this.d, this.palette, this.photo);

  final _CardData d;
  final CardPalette palette;
  final _Photo? photo;

  @override
  Widget build(BuildContext context) {
    final plate = palette.light;
    final seal = d.title.characters.firstOrNull ?? '书';
    final onBg = photo == null ? palette.onDeep : Colors.white;
    return Stack(
      children: [
        Positioned.fill(
          child:
              photo ??
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.2, -0.3),
                    radius: 1.2,
                    colors: [
                      Color.lerp(palette.deep, Colors.white, 0.1)!,
                      Color.lerp(palette.deep, Colors.black, 0.25)!,
                    ],
                  ),
                ),
              ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 34, 28, 22),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(26, 22, 26, 24),
                decoration: BoxDecoration(
                  color: plate,
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color.lerp(plate, Colors.white, 0.18)!,
                      Color.lerp(plate, Colors.black, 0.06)!,
                    ],
                  ),
                  boxShadow: [
                    const BoxShadow(
                      color: Color(0x59000000),
                      blurRadius: 26,
                      offset: Offset(8, 14),
                    ),
                    BoxShadow(
                      color: Colors.white.withValues(alpha: 0.12),
                      blurRadius: 10,
                      offset: const Offset(-4, -4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // 压进去的圆章：外圈亮、里面暗一点
                    Container(
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(plate, Colors.black, 0.12)!,
                            Color.lerp(plate, Colors.white, 0.3)!,
                          ],
                        ),
                      ),
                      child: Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.lerp(plate, Colors.black, 0.03),
                        ),
                        child: Text(
                          seal,
                          style: TextStyle(fontSize: 20, color: palette.deep),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      d.main,
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.85,
                        letterSpacing: 0.4,
                        color: palette.ink,
                      ),
                    ),
                    if (d.voice != null) ...[
                      const SizedBox(height: 10),
                      _voiceLine(d.voice!, palette.ink.withValues(alpha: 0.7)),
                    ],
                    if (d.extraQuote != null) ...[
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: _quoteBlock(
                          d.extraQuote!,
                          palette.ink.withValues(alpha: 0.65),
                          palette.deep.withValues(alpha: 0.3),
                          size: 13.5,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    _Ornament(palette.deep.withValues(alpha: 0.5)),
                    const SizedBox(height: 12),
                    Text(
                      '《${d.title}》${d.author.isEmpty ? '' : '  ${d.author}'}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.6,
                        color: palette.ink.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              Row(
                children: [
                  Text(
                    S.shareCardBrand,
                    style: TextStyle(
                      fontSize: 13.5,
                      letterSpacing: 3,
                      color: onBg.withValues(alpha: 0.85),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    d.date,
                    style: TextStyle(
                      fontSize: 12,
                      color: onBg.withValues(alpha: 0.65),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------- 信笺 ----------------

/// 信笺：浅色信纸、深色双线边框；抬头小字和日期，正文、原文，落款"——《书名》"，
/// 右下角一方印章（"大备读书"四个字，从右往左读）。
class _Letter extends StatelessWidget {
  const _Letter(this.d, this.palette, this.photo);

  final _CardData d;
  final CardPalette palette;
  final _Photo? photo;

  @override
  Widget build(BuildContext context) {
    final ink = palette.ink;
    final line = palette.deep.withValues(alpha: 0.7);
    return Stack(
      children: [
        Positioned.fill(
          child:
              photo?.tinted(palette.light.withValues(alpha: 0.78)) ??
              ColoredBox(color: palette.light),
        ),
        // 双线边框
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: line, width: 1.4),
              ),
              child: Padding(
                padding: const EdgeInsets.all(3.5),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: line, width: 0.6),
                  ),
                ),
              ),
            ),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 400),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(40, 40, 40, 36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      d.nickname,
                      style: TextStyle(
                        fontSize: 12.5,
                        letterSpacing: 2,
                        color: ink,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      d.date,
                      style: TextStyle(
                        fontSize: 12,
                        color: ink.withValues(alpha: 0.7),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(height: 0.6, color: line),
                const SizedBox(height: 22),
                Text(
                  d.main,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.95,
                    letterSpacing: 0.5,
                    color: ink,
                  ),
                ),
                if (d.voice != null) ...[
                  const SizedBox(height: 10),
                  _voiceLine(d.voice!, ink.withValues(alpha: 0.7)),
                ],
                if (d.extraQuote != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    '「${d.extraQuote}」',
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.8,
                      color: ink.withValues(alpha: 0.65),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '——《${d.title}》',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 14, height: 1.6, color: ink),
                  ),
                ),
                if (d.author.isNotEmpty || d.chapter.isNotEmpty)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      [
                        d.author,
                        d.chapter,
                      ].where((x) => x.isNotEmpty).join(' · '),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.6,
                        color: ink.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                Align(
                  alignment: Alignment.centerRight,
                  child: _Seal(color: palette.deep, paper: palette.light),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 一方小印章："大备读书"四个字，两行两列，从右往左读（右边一列"大备"、左边一列"读书"）
class _Seal extends StatelessWidget {
  const _Seal({required this.color, required this.paper, this.size = 46});

  final Color color;
  final Color paper;
  final double size;

  @override
  Widget build(BuildContext context) {
    final chars = S.shareCardBrand.characters.toList();
    // 不是四个字（英文界面）时只写一个"读"
    final grid = chars.length == 4
        ? [chars[2], chars[0], chars[3], chars[1]]
        : const ['读'];
    final fg = Color.lerp(paper, Colors.white, 0.4)!;
    return Transform.rotate(
      angle: -4 * pi / 180,
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 4 / 46),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(4),
        ),
        child: grid.length == 1
            ? Center(
                child: Text(
                  grid.single,
                  style: TextStyle(fontSize: size * 22 / 46, color: fg),
                ),
              )
            : Column(
                children: [
                  for (final row in [grid.sublist(0, 2), grid.sublist(2)])
                    Expanded(
                      child: Row(
                        children: [
                          for (final c in row)
                            Expanded(
                              child: Center(
                                child: Text(
                                  c,
                                  style: TextStyle(
                                    fontSize: size * 15 / 46,
                                    height: 1,
                                    color: fg,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

// ---------------- AI 定制 ----------------

/// AI 定制卡片的高宽比：固定 4:3 竖版，字多时缩小字号，不把卡片撑高
const aiCardAspect = 4 / 3;

/// AI 定制：上面是画图模型按风格重画的照片，底边淡进纸里；下面的纸色取自画的四周，
/// 字由 App 排：大字（字多时自动缩小）、原文，最下面一行书名作者日期、"大备读书"和印章（一定带着）。
class _AiArt extends ConsumerWidget {
  const _AiArt(this.d, this.art);

  final _CardData d;

  /// 画好的图（还没画时是原照片，都没有时 null）
  final File? art;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = art;
    final paper = f == null
        ? aiCardDefaultPaper
        : ref.watch(aiCardPaperProvider(f.path)).value ?? aiCardDefaultPaper;
    final ink = aiCardInk(paper);
    final soft = ink.withValues(alpha: 0.72);
    final faint = ink.withValues(alpha: 0.45);
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        return SizedBox(
          width: w,
          height: w * aiCardAspect,
          child: ColoredBox(
            color: paper,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: w * 0.62,
                  // 还没有照片：示例效果（左半边原照片、右半边画出来的水彩）
                  child: f == null
                      ? _AiExample(paper: paper, ink: ink)
                      // 底边淡出，和下面的纸接上
                      : ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (r) => const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.white,
                              Colors.white,
                              Colors.transparent,
                            ],
                            stops: [0, 0.7, 1],
                          ).createShader(r),
                          child: Image.file(
                            f,
                            fit: BoxFit.cover,
                            cacheWidth: cardPhotoCacheWidth,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(26, 4, 26, 0),
                    child: _FitText(
                      main: d.main,
                      quote: d.extraQuote,
                      voice: d.voice,
                      ink: ink,
                      soft: soft,
                      bar: faint,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(26, 10, 22, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              [
                                '《${d.title}》',
                                d.author,
                              ].where((x) => x.isNotEmpty).join(' '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: soft),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              d.stamp,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: faint,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        S.shareCardBrand,
                        style: TextStyle(
                          fontSize: 12,
                          letterSpacing: 1.6,
                          fontWeight: AppWeights.semibold,
                          color: soft,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _Seal(
                        color: const Color(0xFFA2342A),
                        paper: paper,
                        size: 28,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 笔记卡片 AI 定制的示例图（作者自己拍的照片和用视觉模型画的水彩，左右各一半）
const aiCardExampleAsset = 'assets/cards/ai_example.jpg';

/// AI 定制还没选照片时：示例效果，左上角标着"示例效果"，底边一样淡进纸里
class _AiExample extends StatelessWidget {
  const _AiExample({required this.paper, required this.ink});

  final Color paper;
  final Color ink;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0, 0.7, 1],
        ).createShader(r),
        child: Image.asset(
          aiCardExampleAsset,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) =>
              ColoredBox(color: Color.lerp(paper, ink, 0.06)!),
        ),
      ),
      Positioned(
        left: 12,
        top: 12,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0x99000000),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            S.cardAiExample,
            style: const TextStyle(
              fontSize: 11.5,
              letterSpacing: 1,
              color: Colors.white,
            ),
          ),
        ),
      ),
    ],
  );
}

/// 卡片上的大字和原文：放不下时一号一号缩小字号（最小 [minSize]），还放不下才截断
class _FitText extends StatelessWidget {
  const _FitText({
    required this.main,
    required this.quote,
    required this.voice,
    required this.ink,
    required this.soft,
    required this.bar,
  });

  final String main;
  final String? quote;
  final String? voice;
  final Color ink;
  final Color soft;
  final Color bar;

  static const maxSize = 18.0;
  static const minSize = 11.0;

  TextStyle _main(TextStyle base, double size) => base.copyWith(
    fontSize: size,
    height: 1.75,
    letterSpacing: 0.3,
    color: ink,
  );

  TextStyle _quote(TextStyle base, double size) =>
      base.copyWith(fontSize: size * 0.78, height: 1.7, color: soft);

  /// 这个字号下需要多高
  double _height(TextStyle base, double size, double width) {
    double measure(String text, TextStyle style, double w) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w);
      final h = tp.height;
      tp.dispose();
      return h;
    }

    var h = measure(main, _main(base, size), width);
    if (voice != null) h += 8 + 18;
    if (quote != null) {
      h += size * 0.6 + measure(quote!, _quote(base, size), width - 12);
    }
    return h;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final base = DefaultTextStyle.of(context).style;
      var size = maxSize;
      final room = c.maxHeight - 2;
      while (size > minSize && _height(base, size, c.maxWidth) > room) {
        size -= 0.5;
      }
      // 最小字号还放不下（极长的笔记）：不放原文，大字按放得下的行数截断。
      // 注意 Text 的省略号只在给了 maxLines 时才对：不给 maxLines 时会只剩一行
      final fits = _height(base, size, c.maxWidth) <= room;
      final showQuote = quote != null && fits;
      final lineH = size * 1.75;
      final voiceH = voice == null ? 0.0 : 26.0;
      final mainLines = fits ? null : max(1, ((room - voiceH) / lineH).floor());
      // 量出来的高度和实际排出来的可能差一两个像素：放在不能滚的滚动区里，多出来的裁掉，不报溢出
      return SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              main,
              maxLines: mainLines,
              overflow: fits ? TextOverflow.clip : TextOverflow.ellipsis,
              style: _main(base, size),
            ),
            if (voice != null) ...[
              const SizedBox(height: 8),
              _voiceLine(voice!, soft),
            ],
            if (showQuote) ...[
              SizedBox(height: size * 0.6),
              Container(
                padding: const EdgeInsets.only(left: 10),
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: bar, width: 2)),
                ),
                child: Text(quote!, style: _quote(base, size)),
              ),
            ],
          ],
        ),
      );
    },
  );
}
