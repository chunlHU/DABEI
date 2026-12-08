import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/app_paths.dart';
import '../../data/database.dart';
import 'note_audio.dart';
import 'note_entry.dart';
import 'note_image.dart';
import 'note_repository.dart';
import 'note_sheet.dart';

/// 笔记信息卡：书名、作者，大引号下面是被框住的原文，再下面是我的随笔（文字 / 语音），
/// 底部日期和"大备读书 · 随笔记"。笔记列表里每条笔记都是一张。
class NoteCard extends StatelessWidget {
  const NoteCard({
    super.key,
    required this.note,
    this.book,
    this.onTap,
    this.full = false,
    this.bookLoading = false,
  });

  final Note note;
  final Book? book;

  /// 书还在读（笔记详情刚打开）：书名先空着，不要先显示"书已删除"再变成书名
  final bool bookLoading;
  final VoidCallback? onTap;

  /// 显示全部内容（笔记详情页），否则原文最多 8 行、随笔最多 6 行
  final bool full;

  static String dateOf(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}/${two(d.month)}/${two(d.day)}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final b = book;
    final title = b == null && bookLoading
        ? ''
        : b?.title ?? S.notesBookMissing;
    final author = b?.author?.trim() ?? '';
    final hasText = note.hasText;
    final mine = hasText || note.hasAudio || note.audioElsewhere;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.hairline, width: hairlineWidth * 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          // 笔记卡片上的字一直是细的（不跟界面字重）
          child: DefaultTextStyle.merge(
            style: TextStyle(fontWeight: AppWeights.thin),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 书名 · 作者（一行，小字）
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: title,
                          style: TextStyle(
                            fontFamily: context.titleFont,
                            fontSize: 13,
                            fontWeight: AppWeights.semibold,
                            letterSpacing: 0.6,
                            color: p.ink,
                          ),
                        ),
                        if (author.isNotEmpty)
                          TextSpan(
                            text: '  ·  $author',
                            style: TextStyle(
                              fontSize: 11.5,
                              letterSpacing: 0.4,
                              color: p.inkFaint,
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 12),
                  // 原文：左边一道细细的绿线
                  Container(
                    padding: const EdgeInsets.only(left: 12),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: p.accentSoft, width: 1.5),
                      ),
                    ),
                    child: noteHasImage(note)
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              NoteImage(note, maxHeight: full ? 480 : 220),
                              if (note.quote.trim().isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  note.quote,
                                  maxLines: full ? null : 6,
                                  overflow: full ? null : TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: context.titleFont,
                                    fontSize: 13,
                                    height: 1.75,
                                    letterSpacing: 0.3,
                                    color: p.inkSoft,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : Text(
                            note.quote,
                            maxLines: full ? null : 8,
                            overflow: full ? null : TextOverflow.ellipsis,
                            // 原文比我的随笔小一号、颜色淡一点
                            style: TextStyle(
                              fontFamily: context.titleFont,
                              fontSize: 13,
                              height: 1.75,
                              letterSpacing: 0.3,
                              color: p.inkSoft,
                            ),
                          ),
                  ),
                  if (mine) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(
                          S.cardMyNote,
                          style: TextStyle(
                            fontSize: 10.5,
                            letterSpacing: 2,
                            color: p.accent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            height: hairlineWidth,
                            color: p.hairline,
                          ),
                        ),
                      ],
                    ),
                    if (hasText) ...[
                      const SizedBox(height: 6),
                      Text(
                        note.body!.trim(),
                        maxLines: full ? null : 6,
                        overflow: full ? null : TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.7,
                          color: p.ink,
                        ),
                      ),
                    ],
                    if (note.audioElsewhere) ...[
                      const SizedBox(height: 6),
                      Text(
                        '${S.noteAudioElsewhere}（${formatDuration(Duration(milliseconds: note.audioMs!))}）',
                        style: TextStyle(fontSize: 11.5, color: p.inkFaint),
                      ),
                    ],
                    if (note.hasAudio) ...[
                      const SizedBox(height: 8),
                      NoteVoicePill(
                        path: note.audioPath!,
                        ms: note.audioMs ?? 0,
                        label: note.noteKind == NoteKind.text
                            ? S.noteSynthesized
                            : null,
                      ),
                    ],
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(
                        dateOf(note.createdAt),
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 0.5,
                          color: p.inkFaint,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Spacer(),
                      Text(
                        S.cardBrand,
                        style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 2,
                          color: p.inkFaint.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 卡片上的语音：点一下播放 / 暂停，显示时长。
class NoteVoicePill extends ConsumerStatefulWidget {
  const NoteVoicePill({
    super.key,
    required this.path,
    required this.ms,
    this.label,
  });

  /// 相对路径
  final String path;
  final int ms;
  final String? label;

  @override
  ConsumerState<NoteVoicePill> createState() => _NoteVoicePillState();
}

class _NoteVoicePillState extends ConsumerState<NoteVoicePill> {
  NotePlayback? _p;
  final _subs = <StreamSubscription<Object?>>[];
  bool _playing = false;
  bool _missing = false;
  Duration _pos = Duration.zero;

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_p?.dispose());
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _p?.pause();
      return;
    }
    var p = _p;
    if (p == null) {
      p = ref.read(noteAudioProvider).player();
      _p = p;
      _subs
        ..add(
          p.playing.listen((v) {
            if (mounted) setState(() => _playing = v);
          }),
        )
        ..add(
          p.position.listen((d) {
            if (mounted) setState(() => _pos = d);
          }),
        );
      try {
        await p.open(ref.read(appPathsProvider).abs(widget.path));
      } catch (_) {
        if (mounted) setState(() => _missing = true);
        return;
      }
    }
    await p.play();
  }

  @override
  Widget build(BuildContext context) {
    final total = Duration(milliseconds: widget.ms);
    final shown = _playing || _pos > Duration.zero ? _pos : total;
    final progress = widget.ms == 0
        ? 0.0
        : (_pos.inMilliseconds / widget.ms).clamp(0.0, 1.0);
    return Semantics(
      button: true,
      label: S.noteVoiceLength(formatDuration(total)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _missing ? null : () => unawaited(_toggle()),
        child: Container(
          height: 30,
          padding: const EdgeInsets.only(left: 3, right: 10),
          decoration: BoxDecoration(
            color: NoteColors.green.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: const BoxDecoration(
                  color: NoteColors.green,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 8),
              // 装饰用的声波，播到哪里哪里变深
              SizedBox(
                width: 64,
                height: 16,
                child: CustomPaint(painter: _Wave(progress)),
              ),
              const SizedBox(width: 8),
              Text(
                _missing
                    ? S.noteAudioMissingShort
                    : '${widget.label == null ? '' : '${widget.label} '}'
                          '${formatDuration(shown)}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: NoteColors.green,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Wave extends CustomPainter {
  _Wave(this.progress);

  final double progress;
  static const _heights = [
    0.35, 0.6, 0.9, 0.5, 0.75, 1.0, 0.55, 0.8, 0.4, 0.65, 0.95, 0.5, //
    0.7, 0.45, 0.85, 0.3,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final n = _heights.length;
    final step = size.width / n;
    for (var i = 0; i < n; i++) {
      final h = size.height * _heights[i];
      final x = step * i + step / 2;
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = NoteColors.green.withValues(
            alpha: (i + 0.5) / n <= progress ? 0.95 : 0.4,
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_Wave old) => old.progress != progress;
}
