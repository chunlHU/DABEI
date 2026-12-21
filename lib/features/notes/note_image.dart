import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/app_paths.dart';
import '../../data/database.dart';
import 'note_repository.dart';

/// 笔记图片换了（涂鸦改了、另一台手机同步来的笔记补画了图片）：显示着的图片跟着刷新。
/// 图片文件按笔记 id 命名、路径不变，图片缓存按"路径 + 这个版本号"区分新旧
final noteImagesVersion = ValueNotifier<int>(0);

void noteImageChanged() => noteImagesVersion.value++;

/// 带版本号的 FileImage：同一个文件改过以后版本号不同，缓存里的旧图不会被当成新图
class _VersionedFileImage extends FileImage {
  const _VersionedFileImage(super.file, this.version);

  final int version;

  @override
  bool operator ==(Object other) =>
      other is _VersionedFileImage &&
      other.file.path == file.path &&
      other.version == version;

  @override
  int get hashCode => Object.hash(file.path, version);
}

/// 这条笔记的原文是不是一张图片（PDF 的框选摘录、涂鸦；PDF 上长按选的字不是）
bool noteHasImage(Note n) => n.anchor?.isPdfImage ?? false;

/// PDF 笔记的原文图片。文件还没有（同步来的笔记，打开这本 PDF 后会补上）时显示一行说明
class NoteImage extends ConsumerWidget {
  const NoteImage(
    this.note, {
    super.key,
    this.maxHeight = 240,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.centerLeft,
    this.missing,
  });

  final Note note;
  final double maxHeight;
  final BoxFit fit;
  final Alignment alignment;

  /// 文件还没有时显示的东西（null：一行说明；小缩略图里放不下说明时给个空白）
  final Widget? missing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final file = File(
      ref.read(appPathsProvider).abs(NoteRepository.imagePathFor(note.id)),
    );
    final p = context.palette;
    return ValueListenableBuilder<int>(
      valueListenable: noteImagesVersion,
      builder: (context, version, _) {
        if (!file.existsSync()) {
          if (missing case final m?) return m;
          return Text(
            S.noteImageMissing,
            style: TextStyle(fontSize: 12, color: p.inkFaint),
          );
        }
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Image(
              // 列表里的小图按显示大小解码，不占内存
              image: ResizeImage(
                _VersionedFileImage(file, version),
                height: (maxHeight * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                policy: ResizeImagePolicy.fit,
              ),
              fit: fit,
              alignment: alignment,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        );
      },
    );
  }
}

/// PDF 笔记已经有原文誊写（提取了文字或 AI 誊写过）：原文图片不再占一大块，
/// 卡片上只用字，图片缩成右上角的小图
bool noteImageAsThumb(Note n) => noteHasImage(n) && n.quote.trim().isNotEmpty;

/// 原文图片的小缩略图：点一下弹出大图（可以双指放大）
class NoteThumb extends ConsumerWidget {
  const NoteThumb(this.note, {super.key, this.size = 48});

  final Note note;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: S.noteImagePreview,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(showNoteImage(context, note)),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: p.paper,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: p.hairline, width: hairlineWidth * 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: NoteImage(
            note,
            maxHeight: size,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
          ),
        ),
      ),
    );
  }
}

/// 原文图片铺满整个屏幕看（黑底），双指放大、拖动都在整个屏幕范围里；点一下或返回关掉
Future<void> showNoteImage(BuildContext context, Note note) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black,
        barrierDismissible: true,
        barrierLabel: MaterialLocalizations.of(context).closeButtonTooltip,
        transitionDuration: const Duration(milliseconds: 160),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (ctx, _, _) => _NoteImageViewer(note),
        transitionsBuilder: (_, a, _, child) =>
            FadeTransition(opacity: a, child: child),
      ),
    );

class _NoteImageViewer extends StatelessWidget {
  const _NoteImageViewer(this.note);

  final Note note;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            // 整个屏幕都是缩放区域：放大后可以拖到屏幕边上看，不局限在一个小框里
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 6,
              child: SizedBox.expand(
                child: Center(
                  child: NoteImage(
                    note,
                    maxHeight: size.height,
                    alignment: Alignment.center,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            right: 8,
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// 原文誊写：默认最多 [maxLines] 行，超出时右下角"展开 / 收起"
class TranscriptText extends StatefulWidget {
  const TranscriptText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 2,
  });

  final String text;
  final TextStyle style;
  final int maxLines;

  @override
  State<TranscriptText> createState() => _TranscriptTextState();
}

class _TranscriptTextState extends State<TranscriptText> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: widget.style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: widget.maxLines,
      )..layout(maxWidth: box.maxWidth);
      final long = painter.didExceedMaxLines;
      painter.dispose();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.text,
            maxLines: _open ? null : widget.maxLines,
            overflow: _open ? null : TextOverflow.ellipsis,
            style: widget.style,
          ),
          if (long)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() => _open = !_open),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  foregroundColor: context.palette.inkSoft,
                ),
                child: Text(
                  _open ? S.noteTranscriptLess : S.noteTranscriptMore,
                ),
              ),
            ),
        ],
      );
    },
  );
}
