import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../settings/my_profile.dart';
import 'note_card.dart';
import 'note_labels.dart';
import 'note_repository.dart';
import 'note_sheet.dart' show formatDuration;

/// 导出的笔记卡片图片（参考微信读书的书摘卡）：
/// 顶部头像、昵称、"摘录于 / 划线于 / 写于 日期"，中间大字（我的随笔；没写随笔时是原文），
/// 写了随笔的下面再放原文，然后"/ 书名 · 章节"和作者，最下面一道细线、左下角"大备读书"。
/// 底色跟笔记的颜色标签走（调成白字看得清的深浅），没选颜色时用 App 的鼠尾草绿。默认正方形，字多了往下长。
class NoteShareCard extends ConsumerWidget {
  const NoteShareCard({super.key, required this.item, this.width = 360});

  final NoteWithBook item;
  final double width;

  /// 卡片底色：笔记的颜色标签，调到白字看得清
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
    final me = ref.watch(myProfileProvider);
    final bg = colorOf(n.color);
    const fg = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.78);
    final faint = Colors.white.withValues(alpha: 0.32);
    final font = context.titleFont;
    final title = b == null || b.deletedAt != null
        ? S.notesBookMissing
        : b.title;
    final author = b?.author?.trim() ?? '';
    final chapter = n.anchor?.chapter?.trim() ?? '';
    final body = n.hasText ? n.body!.trim() : null;
    final quote = n.quote.trim();
    final voice = body == null && (n.hasAudio || n.audioElsewhere)
        ? S.noteVoiceLength(
            formatDuration(Duration(milliseconds: n.audioMs ?? 0)),
          )
        : null;
    final main = body ?? quote;
    return Container(
      width: width,
      color: bg,
      child: ConstrainedBox(
        // 默认正方形，字多了往下长
        constraints: BoxConstraints(minHeight: width),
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
                  me.nickname.isEmpty ? S.shareCardReader : me.nickname,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: font,
                    fontSize: 19,
                    fontWeight: AppWeights.semibold,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  stampOf(n.tagList, n.createdAt),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: soft,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 26),
                Text(
                  main,
                  style: TextStyle(
                    fontFamily: font,
                    fontSize: 18,
                    height: 1.8,
                    letterSpacing: 0.4,
                    color: fg,
                  ),
                ),
                if (voice != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(Icons.graphic_eq_rounded, size: 16, color: soft),
                      const SizedBox(width: 6),
                      Text(voice, style: TextStyle(fontSize: 13, color: soft)),
                    ],
                  ),
                ],
                // 写了随笔：原文放在下面，小一号、左边一道细线
                if (body != null && quote.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.only(left: 12),
                    decoration: BoxDecoration(
                      border: Border(left: BorderSide(color: faint, width: 2)),
                    ),
                    child: Text(
                      quote,
                      style: TextStyle(
                        fontFamily: font,
                        fontSize: 14,
                        height: 1.75,
                        color: soft,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Text(
                  '/ $title${chapter.isEmpty ? '' : ' · $chapter'}',
                  style: TextStyle(
                    fontFamily: font,
                    fontSize: 14,
                    height: 1.6,
                    color: soft,
                  ),
                ),
                if (author.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 11, top: 2),
                    child: Text(
                      author,
                      style: TextStyle(
                        fontFamily: font,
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
                    fontFamily: font,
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
    );
  }
}
