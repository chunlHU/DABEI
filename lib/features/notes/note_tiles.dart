import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/database.dart';
import 'note_card.dart';
import 'note_entry.dart' show NoteColors;
import 'note_image.dart';
import 'note_labels.dart';
import 'note_repository.dart';
import 'note_sheet.dart' show formatDuration;

// 全部笔记里的一条：原文斜体、小一号、只显示一行（多了用省略号），
// 我的随笔最多三行；底部颜色点、类别、日期。网格视图是同样的内容缩小成小方卡。

/// 笔记的颜色标签：卡片底色带上这个颜色（够浓，和 App 的底色分得开；不加色条）
Color noteTint(BuildContext context, String? color) {
  final p = context.palette;
  final c = NoteColor.of(color);
  if (c == null) return p.surface;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return Color.alphaBlend(
    c.color.withValues(alpha: dark ? 0.22 : 0.17),
    p.surface,
  );
}

/// 某个颜色标签的卡片底色（[noteTint] 的按颜色版）
Color noteTintOf(BuildContext context, NoteColor c) =>
    noteTint(context, c.name);

class _Parts {
  _Parts(this.item);

  final NoteWithBook item;

  String get bookTitle {
    // 从书架删掉的书还留着书名（只是软删除），照样显示
    return item.book?.title ?? S.notesBookMissing;
  }

  String? get voice {
    final n = item.note;
    if (n.hasText) return null;
    if (n.hasAudio || n.audioElsewhere) {
      return S.noteVoiceLength(
        formatDuration(Duration(milliseconds: n.audioMs ?? 0)),
      );
    }
    return null;
  }
}

/// 选中时右上角的勾
class _Check extends StatelessWidget {
  const _Check({required this.selected, this.size = 20});

  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? p.accent : p.surface.withValues(alpha: 0.85),
        border: Border.all(
          color: selected ? p.accent : p.inkFaint,
          width: selected ? 1 : 1.2,
        ),
      ),
      child: selected
          ? Icon(Icons.check_rounded, size: size * 0.7, color: p.surface)
          : null,
    );
  }
}

/// 列表视图的一条
class NoteListTile extends StatelessWidget {
  const NoteListTile({
    super.key,
    required this.item,
    required this.showBook,
    this.selecting = false,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 4),
  });

  final NoteWithBook item;

  /// 外边距（放在笔记页的书卡里时窄一点）
  final EdgeInsetsGeometry margin;

  /// 显示书名（不按书分组时）
  final bool showBook;
  final bool selecting;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = item.note;
    final parts = _Parts(item);
    final color = NoteColor.of(n.color);
    final tags = n.tagList;
    final voice = parts.voice;
    return Padding(
      padding: margin,
      child: Material(
        color: noteTint(context, n.color),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? p.accent : p.hairline,
            width: selected ? 1.2 : hairlineWidth * 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          // 笔记卡片上的字一直是细的（不跟界面字重）
          child: DefaultTextStyle.merge(
            style: TextStyle(fontWeight: AppWeights.thin),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 14, 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (showBook) ...[
                              Text(
                                '《${parts.bookTitle}》',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: context.titleFont,
                                  fontSize: 11.5,
                                  letterSpacing: 0.4,
                                  color: p.inkFaint,
                                ),
                              ),
                              const SizedBox(height: 6),
                            ],
                            // PDF 笔记的原文是一张图片：放一张小图（誊写过的只用字，小图在右上角）
                            if (noteHasImage(n) && !noteImageAsThumb(n))
                              NoteImage(n, maxHeight: 72),
                            // 原文：斜体、小一号、一行（PDF 笔记是誊写的字，可能没有；誊写过的给两行）
                            if (!noteHasImage(n) || n.quote.trim().isNotEmpty)
                              Text(
                                n.quote.replaceAll('\n', ' ').trim(),
                                maxLines: noteImageAsThumb(n) ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: context.titleFont,
                                  fontStyle: FontStyle.italic,
                                  fontSize: 12,
                                  height: 1.5,
                                  color: p.inkSoft,
                                ),
                              ),
                            if (n.hasText) ...[
                              const SizedBox(height: 5),
                              Text(
                                n.body!.trim(),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.6,
                                  color: p.ink,
                                ),
                              ),
                            ] else if (voice != null) ...[
                              const SizedBox(height: 6),
                              _VoiceLine(voice),
                            ],
                            const SizedBox(height: 9),
                            Row(
                              children: [
                                if (color != null) ...[
                                  _Dot(color.color),
                                  const SizedBox(width: 6),
                                ],
                                Expanded(
                                  child: Text(
                                    tags.map(builtinLabel).join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      letterSpacing: 0.5,
                                      color: p.accent,
                                    ),
                                  ),
                                ),
                                Text(
                                  NoteCard.dateOf(n.createdAt),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    letterSpacing: 0.4,
                                    color: p.inkFaint,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      // 誊写过的 PDF 摘录：原图在右上角，点开看大图（多选时点卡片是选中，不放）
                      if (noteImageAsThumb(n) && !selecting) ...[
                        const SizedBox(width: 10),
                        NoteThumb(n, size: 44),
                      ],
                      if (selecting) ...[
                        const SizedBox(width: 10),
                        _Check(selected: selected),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 网格视图的一张小方卡（每排三张）
class NoteGridTile extends StatelessWidget {
  const NoteGridTile({
    super.key,
    required this.item,
    required this.showBook,
    this.selecting = false,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  });

  final NoteWithBook item;
  final bool showBook;
  final bool selecting;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = item.note;
    final parts = _Parts(item);
    final color = NoteColor.of(n.color);
    final tags = n.tagList;
    final voice = parts.voice;
    return Material(
      color: noteTint(context, n.color),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? p.accent : p.hairline,
          width: selected ? 1.2 : hairlineWidth * 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: DefaultTextStyle.merge(
          style: TextStyle(fontWeight: AppWeights.thin),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(9, 9, 9, 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: selecting
                              ? 16
                              : noteImageAsThumb(n)
                              ? 30
                              : 0,
                        ),
                        child: noteHasImage(n) && !noteImageAsThumb(n)
                            ? _GridImage(
                                n,
                                body: n.hasText ? n.body!.trim() : null,
                              )
                            : _GridBody(
                                quote: n.quote.replaceAll('\n', ' ').trim(),
                                body: n.hasText ? n.body!.trim() : null,
                                voice: voice,
                                quoteFirst:
                                    noteImageAsThumb(n) ||
                                    tags.contains('摘录') ||
                                    tags.contains('划线'),
                              ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (color != null) ...[
                          _Dot(color.color, size: 6),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            showBook
                                ? parts.bookTitle
                                : tags.isNotEmpty
                                ? tags.map(builtinLabel).join('·')
                                : NoteCard.dateOf(n.createdAt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              letterSpacing: 0.3,
                              color: !showBook && tags.isNotEmpty
                                  ? p.accent
                                  : p.inkFaint,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (selecting)
                Positioned(
                  top: 6,
                  right: 6,
                  child: _Check(selected: selected, size: 16),
                )
              else if (noteImageAsThumb(n))
                Positioned(top: 8, right: 8, child: NoteThumb(n, size: 26)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 网格卡片上的 PDF 笔记：上面是原文图片，下面最多两行随笔
class _GridImage extends StatelessWidget {
  const _GridImage(this.note, {required this.body});

  final Note note;
  final String? body;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: NoteImage(
            note,
            maxHeight: c.maxHeight,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
          ),
        ),
        if (body case final b?) ...[
          const SizedBox(height: 4),
          Text(
            b,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: context.palette.ink,
            ),
          ),
        ],
      ],
    ),
  );
}

/// 网格卡片中间的字：按卡片的高度分配原文和随笔的行数，不留大块空白。
/// - 摘录、划线（[quoteFirst]）：原文就是内容，铺满卡片（和别的卡片上的原文一样是小一号的斜体）
/// - 其他：随笔最多占到剩下的地方、至少给原文留一行；随笔短、空出来的行都给原文
class _GridBody extends StatelessWidget {
  const _GridBody({
    required this.quote,
    required this.body,
    required this.voice,
    required this.quoteFirst,
  });

  final String quote;
  final String? body;
  final String? voice;
  final bool quoteFirst;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scaler = MediaQuery.textScalerOf(context);
    // 原文一律小一号的斜体（摘录、划线也一样）
    final quoteStyle = TextStyle(
      fontFamily: context.titleFont,
      fontStyle: FontStyle.italic,
      fontSize: 10,
      height: 1.4,
      color: p.inkSoft,
    );
    final bodyStyle = TextStyle(fontSize: 11.5, height: 1.5, color: p.ink);
    double lineOf(TextStyle s) => scaler.scale(s.fontSize!) * s.height!;
    const gap = 4.0;
    return LayoutBuilder(
      builder: (context, c) {
        // 留一点余量：中英文混排时个别行会高一点
        final h = c.maxHeight - 2;
        final qLine = lineOf(quoteStyle), bLine = lineOf(bodyStyle);
        final voiceH = voice == null ? 0.0 : 16.0 + gap;
        Widget quoteText(int lines) => Text(
          quote,
          maxLines: max(1, lines),
          overflow: TextOverflow.ellipsis,
          style: quoteStyle,
        );
        final b = body;
        if (b == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              quoteText(((h - voiceH) / qLine).floor()),
              if (voice case final v?) ...[
                const SizedBox(height: gap),
                _VoiceLine(v, small: true),
              ],
            ],
          );
        }
        // 随笔要几行（最多占到只给原文留一行）
        final maxBody = max(1, ((h - qLine - gap) / bLine).floor());
        final tp = TextPainter(
          text: TextSpan(text: b, style: bodyStyle),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: maxBody,
        )..layout(maxWidth: c.maxWidth);
        final bodyLines = tp.computeLineMetrics().length.clamp(1, maxBody);
        tp.dispose();
        final quoteLines = ((h - bodyLines * bLine - gap) / qLine).floor();
        final bodyText = Text(
          b,
          maxLines: bodyLines,
          overflow: TextOverflow.ellipsis,
          style: bodyStyle,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            quoteText(quoteLines),
            const SizedBox(height: gap),
            bodyText,
          ],
        );
      },
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, {this.size = 7});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _VoiceLine extends StatelessWidget {
  const _VoiceLine(this.text, {this.small = false});

  final String text;
  final bool small;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.graphic_eq_rounded,
        size: small ? 12 : 14,
        color: NoteColors.green,
      ),
      const SizedBox(width: 4),
      Text(
        text,
        style: TextStyle(
          fontSize: small ? 10 : 11.5,
          color: NoteColors.green,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}
