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

/// 这条笔记的原文是不是一张图片（PDF 的框选摘录、涂鸦）
bool noteHasImage(Note n) => n.anchor?.isPdf ?? false;

/// PDF 笔记的原文图片。文件还没有（同步来的笔记，打开这本 PDF 后会补上）时显示一行说明
class NoteImage extends ConsumerWidget {
  const NoteImage(
    this.note, {
    super.key,
    this.maxHeight = 240,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.centerLeft,
  });

  final Note note;
  final double maxHeight;
  final BoxFit fit;
  final Alignment alignment;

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
