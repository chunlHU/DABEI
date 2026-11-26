import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import 'note_audio.dart';
import 'note_entry.dart';
import 'note_repository.dart';
import 'note_sheet.dart';

/// 语音笔记：打开就开始录（第一次先说明用途、再申请麦克风），只有一个停止键，停止即保存。
/// 返回 true 表示保存了。
Future<bool> showVoiceRecorder(BuildContext context, NoteDraft draft) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    // 按内容定高（默认最多只有屏幕高度的 9/16，矮屏上停止键会被挤出去）
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (ctx) => _VoiceRecorder(draft: draft),
  );
  return saved ?? false;
}

/// 短于这个长度当成误触，不保存
const minRecording = Duration(milliseconds: 800);

enum _Stage { preparing, recording, saving, failed }

class _VoiceRecorder extends ConsumerStatefulWidget {
  const _VoiceRecorder({required this.draft});

  final NoteDraft draft;

  @override
  ConsumerState<_VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends ConsumerState<_VoiceRecorder> {
  // 在 initState 里取好（dispose 里要删没保存的录音，那时不能再用 ref）
  late final NoteRepository _repo;
  late final NoteAudio _audio;
  late final AppPaths _paths;
  late final String _id = newNoteId();
  late final String _rel = _repo.audioPathFor(
    '$_id-${DateTime.now().millisecondsSinceEpoch}',
  );

  _Stage _stage = _Stage.preparing;
  String? _error;
  Duration _elapsed = Duration.zero;
  Timer? _tick;
  StreamSubscription<double>? _levelSub;

  /// 最近一段时间的音量（画跳动的竖条）
  final _levels = List<double>.filled(_bars, 0);
  static const _bars = 28;
  static const _tickEvery = Duration(milliseconds: 100);
  bool _saved = false;

  /// 录好了但没存进数据库（保存失败）：时长，可以再试一次；录音文件留着
  int? _retryMs;
  bool _retryLimit = false;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(noteRepositoryProvider);
    _audio = ref.read(noteAudioProvider);
    _paths = ref.read(appPathsProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_begin()));
  }

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_levelSub?.cancel());
    if (_stage == _Stage.recording) unawaited(_audio.cancelRecording());
    if (!_saved) _deleteFile();
    super.dispose();
  }

  void _deleteFile() {
    final f = File(_paths.abs(_rel));
    if (f.existsSync()) f.deleteSync();
  }

  Future<void> _begin() async {
    if (!await _ensureMic()) return;
    try {
      await _audio.startRecording(_paths.abs(_rel));
    } catch (_) {
      _fail(S.noteRecordFailed);
      return;
    }
    if (!mounted) {
      unawaited(_audio.cancelRecording());
      return;
    }
    setState(() => _stage = _Stage.recording);
    _levelSub = _audio.level.listen((v) {
      if (!mounted) return;
      setState(() {
        _levels
          ..removeAt(0)
          ..add(v);
      });
    });
    _tick = Timer.periodic(_tickEvery, (t) {
      if (!mounted) return;
      // 跳数会把卡顿时错过的也算上
      setState(() => _elapsed = _tickEvery * t.tick);
      if (_elapsed >= maxRecording) unawaited(_stop(reachedLimit: true));
    });
  }

  /// 第一次录音前先说明用途，再向系统申请麦克风权限。
  Future<bool> _ensureMic() async {
    if (await _audio.micPermission(request: false)) return true;
    if (!mounted) return false;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.noteMicTitle),
        content: Text(S.noteMicExplain),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.noteCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.noteMicContinue),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    if (go != true) {
      Navigator.pop(context, false);
      return false;
    }
    final ok = await _audio.micPermission();
    if (!ok) _fail(S.noteMicDenied);
    return ok;
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.failed;
      _error = message;
    });
  }

  /// 停止并保存（停止键、返回键、录满 5 分钟）。
  Future<void> _stop({bool reachedLimit = false}) async {
    if (_stage != _Stage.recording) return;
    _tick?.cancel();
    unawaited(_levelSub?.cancel());
    setState(() => _stage = _Stage.saving);
    final ms = _elapsed.inMilliseconds;
    try {
      await _audio.stopRecording();
    } catch (_) {
      _fail(S.noteRecordFailed);
      return;
    }
    if (!mounted) return;
    final toast = Toaster.of(context);
    if (_elapsed < minRecording) {
      _deleteFile();
      Navigator.pop(context, false);
      unawaited(toast.show(S.noteRecordTooShort));
      return;
    }
    await _persist(ms, reachedLimit: reachedLimit, toast: toast);
  }

  /// 存进数据库。失败时不删录音，显示"再试一次"
  Future<void> _persist(
    int ms, {
    required bool reachedLimit,
    required Toaster toast,
  }) async {
    final d = widget.draft;
    try {
      await _repo.add(
        id: _id,
        bookId: d.bookId,
        kind: NoteKind.voice,
        anchor: d.anchor,
        quote: d.quote,
        audioPath: _rel,
        audioMs: ms,
      );
    } catch (_) {
      _retryMs = ms;
      _retryLimit = reachedLimit;
      _fail(S.noteSaveFailed);
      return;
    }
    _saved = true;
    _retryMs = null;
    if (!mounted) return;
    Navigator.pop(context, true);
    unawaited(
      toast.show(reachedLimit ? S.noteRecordLimitSaved : S.noteVoiceSaved),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recording = _stage == _Stage.recording;
    return PopScope(
      // 录音时按返回键：停止并保存（不丢录音）
      canPop: _stage == _Stage.failed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_stop());
      },
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NoteQuote(widget.draft.quote, maxLines: 2),
              const SizedBox(height: 20),
              if (_stage == _Stage.failed) ...[
                Text(
                  _error ?? S.noteRecordFailed,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(S.close),
                    ),
                    if (_retryMs case final ms?) ...[
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: () {
                          setState(() => _stage = _Stage.saving);
                          unawaited(
                            _persist(
                              ms,
                              reachedLimit: _retryLimit,
                              toast: Toaster.of(context),
                            ),
                          );
                        },
                        child: Text(S.noteSaveRetry),
                      ),
                    ],
                  ],
                ),
              ] else ...[
                Text(
                  formatDuration(_elapsed),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: recording
                        ? theme.colorScheme.onSurface
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 36,
                  child: CustomPaint(
                    painter: _LevelBars(List.of(_levels), NoteColors.green),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  switch (_stage) {
                    _Stage.preparing => S.notePreparing,
                    _Stage.saving => S.noteSaving,
                    _ => S.noteRecordingAuto,
                  },
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 20),
                Center(
                  child: Semantics(
                    button: true,
                    label: S.noteStop,
                    child: Material(
                      color: recording
                          ? const Color(0xFFE5534B)
                          : theme.disabledColor,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: recording ? () => unawaited(_stop()) : null,
                        child: const SizedBox.square(
                          dimension: 72,
                          child: Icon(
                            Icons.stop_rounded,
                            color: Colors.white,
                            size: 38,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  S.noteStop,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 跳动的音量竖条（最新的在右边）。
class _LevelBars extends CustomPainter {
  _LevelBars(this.levels, this.color);

  final List<double> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final n = levels.length;
    const gap = 3.0;
    final w = min(4.0, (size.width - gap * (n - 1)) / n);
    final total = n * w + (n - 1) * gap;
    var x = (size.width - total) / 2;
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w;
    for (final v in levels) {
      final h = max(w, size.height * (0.12 + 0.88 * v));
      final cx = x + w / 2;
      canvas.drawLine(
        Offset(cx, (size.height - h) / 2 + w / 2),
        Offset(cx, (size.height + h) / 2 - w / 2),
        paint,
      );
      x += w + gap;
    }
  }

  @override
  bool shouldRepaint(_LevelBars old) => true;
}
