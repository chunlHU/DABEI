import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/builtin_labels.dart';
import '../../app/pills.dart';
import '../../app/sheet_parts.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/database.dart';
import '../bookshelf/shelf_sheets.dart' show askName;
import 'note_audio.dart';
import 'note_labels.dart';
import 'note_link_views.dart';
import 'note_links.dart';
import 'note_repository.dart';

/// 框选后新建的笔记：书、位置、框住的原文、选的类型。
typedef NoteDraft = ({
  String bookId,
  NoteAnchor anchor,
  String quote,
  NoteKind kind,
});

/// 新建笔记：文字笔记直接打字，语音笔记点一下开始录、再点一下结束（最长 5 分钟）。
/// 保存了返回 true。
Future<bool> showNewNoteSheet(BuildContext context, NoteDraft draft) =>
    _show(context, _NoteSheet(draft: draft));

/// 查看 / 编辑一条笔记：播放录音、改文字、重录、文字转语音、删除；
/// [onJump] 不为 null 时显示"跳到原文"（从笔记列表打开时）。
Future<bool> showNoteSheet(
  BuildContext context,
  Note note, {
  VoidCallback? onJump,
}) => _show(context, _NoteSheet(note: note, onJump: onJump));

Future<bool> _show(BuildContext context, Widget sheet) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    // 拖下来关掉时拦不住"有没保存的内容"，所以不让拖；点外面关闭会先问一下
    enableDrag: false,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: sheet,
    ),
  );
  return saved ?? false;
}

/// 单条录音最长 5 分钟
const maxRecording = Duration(minutes: 5);

String formatDuration(Duration d) {
  final s = d.inSeconds;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:'
      '${(s % 60).toString().padLeft(2, '0')}';
}

class _NoteSheet extends ConsumerStatefulWidget {
  const _NoteSheet({this.draft, this.note, this.onJump})
    : assert((draft == null) != (note == null));

  final NoteDraft? draft;
  final Note? note;
  final VoidCallback? onJump;

  @override
  ConsumerState<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends ConsumerState<_NoteSheet> {
  // 在 initState 里取好（dispose 里要删没保存的录音，那时不能再用 ref）
  late final NoteRepository _repo;
  late final NoteAudio _audio;
  late final AppPaths _paths;

  /// 新笔记先定好 id（录音文件用这个 id 命名）
  late final String _id = widget.note?.id ?? newNoteId();
  late final _body = TextEditingController(text: widget.note?.body ?? '');
  late final String _initialBody = _body.text;

  /// 已保存的录音 / 合成语音（相对路径）
  late String? _savedAudio = widget.note?.audioPath;
  late int? _savedMs = widget.note?.audioMs;

  /// 这次新录的、还没保存的录音
  String? _pending;
  int? _pendingMs;

  bool _recording = false;

  /// 录了多久（按计时器的跳数算，测试里可以快进）
  Duration _elapsed = Duration.zero;
  static const _tickEvery = Duration(milliseconds: 100);
  Timer? _tick;
  StreamSubscription<double>? _levelSub;
  double _level = 0;
  bool _synthesizing = false;
  bool _done = false;
  String? _error;

  /// 新建笔记时选的类别、颜色、关联的笔记；颜色默认玫红，语音笔记的类别默认"想法"
  late final List<String> _initialTags = _isNew && _kind == NoteKind.voice
      ? const [voiceNoteTag]
      : const [];
  late final _tags = [..._initialTags];
  static final _defaultColor = NoteColor.rose.name;
  String? _color = _defaultColor;
  final _links = <NoteWithBook>[];

  /// 输入框下面展开的是哪一项：标签 / 颜色（关联笔记用弹出的选择面板）。新建时类别默认展开
  _Extra _open = _Extra.tags;

  bool get _isNew => widget.note == null;
  NoteKind get _kind => widget.draft?.kind ?? widget.note!.noteKind;
  String get _quote => widget.draft?.quote ?? widget.note!.quote;
  String? get _audioRel => _pending ?? _savedAudio;
  int? get _audioMs => _pending != null ? _pendingMs : _savedMs;
  String get _text => _body.text.trim();

  bool get _dirty =>
      _pending != null ||
      _recording ||
      _body.text != _initialBody ||
      !listEquals(_tags, _initialTags) ||
      _color != _defaultColor ||
      _links.isNotEmpty;

  bool get _canSave {
    if (_recording) return false;
    if (_isNew) {
      return _kind == NoteKind.text ? _text.isNotEmpty : _pending != null;
    }
    // 语音笔记的录音不能删光；文字笔记的文字可以清空（只要还有语音）
    if (_text.isEmpty && _audioRel == null) return false;
    return _dirty;
  }

  @override
  void initState() {
    super.initState();
    _repo = ref.read(noteRepositoryProvider);
    _audio = ref.read(noteAudioProvider);
    _paths = ref.read(appPathsProvider);
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_levelSub?.cancel());
    if (_recording) unawaited(_audio.cancelRecording());
    // 没保存就关掉：新录的文件删掉
    if (!_done) _deleteFile(_pending);
    _body.dispose();
    super.dispose();
  }

  void _deleteFile(String? rel) {
    if (rel == null) return;
    final f = File(_paths.abs(rel));
    if (f.existsSync()) f.deleteSync();
  }

  // ---------------- 录音 ----------------

  Future<void> _toggleRecording() async {
    if (_recording) return _stopRecording();
    setState(() => _error = null);
    if (!await _ensureMic() || !mounted) return;
    final rel = _repo.audioPathFor(
      '$_id-${DateTime.now().millisecondsSinceEpoch}',
    );
    try {
      await _audio.startRecording(_paths.abs(rel));
    } catch (_) {
      if (mounted) setState(() => _error = S.noteRecordFailed);
      return;
    }
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    _deleteFile(_pending);
    setState(() {
      _recording = true;
      _pending = rel;
      _pendingMs = null;
      _level = 0;
    });
    _elapsed = Duration.zero;
    _levelSub = _audio.level.listen((v) {
      if (mounted) setState(() => _level = v);
    });
    _tick = Timer.periodic(_tickEvery, (t) {
      if (!mounted) return;
      // 跳数会把卡顿时错过的也算上
      _elapsed = _tickEvery * t.tick;
      if (_elapsed >= maxRecording) {
        unawaited(_stopRecording(reachedLimit: true));
      } else {
        setState(() {});
      }
    });
  }

  Future<void> _stopRecording({bool reachedLimit = false}) async {
    if (!_recording) return;
    _tick?.cancel();
    unawaited(_levelSub?.cancel());
    _levelSub = null;
    final ms = _elapsed.inMilliseconds;
    setState(() => _recording = false);
    try {
      await _audio.stopRecording();
    } catch (_) {
      _deleteFile(_pending);
      if (mounted) {
        setState(() {
          _pending = null;
          _error = S.noteRecordFailed;
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _pendingMs = ms;
      if (reachedLimit) _error = S.noteRecordReachedLimit;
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
    if (go != true) return false;
    final ok = await _audio.micPermission();
    if (!ok && mounted) setState(() => _error = S.noteMicDenied);
    return ok;
  }

  // ---------------- 文字转语音 ----------------

  Future<void> _synthesize() async {
    final text = _text;
    if (text.isEmpty || _synthesizing) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _synthesizing = true;
      _error = null;
    });
    final rel = _repo.audioPathFor(
      '$_id-tts-${DateTime.now().millisecondsSinceEpoch}',
      ext: 'wav',
    );
    int? ms;
    try {
      ms = await _audio.synthesize(text, _paths.abs(rel));
    } catch (_) {
      ms = null;
    }
    if (!mounted) {
      _deleteFile(rel);
      return;
    }
    if (ms == null) {
      _deleteFile(rel);
      setState(() {
        _synthesizing = false;
        _error = S.noteToVoiceFailed;
      });
      return;
    }
    // 合成用的是框里现在的文字：一起保存
    if (_body.text != (widget.note?.body ?? '')) {
      await _repo.setBody(_id, text);
    }
    await _repo.setAudio(_id, rel, ms);
    if (!mounted) return;
    setState(() {
      _synthesizing = false;
      _savedAudio = rel;
      _savedMs = ms;
    });
    unawaited(showToast(context, S.noteToVoiceDone));
  }

  // ---------------- 保存、删除、关闭 ----------------

  /// 保存中（防止连点）；新笔记已经写进数据库（再试时不重复插入）
  bool _saving = false;
  bool _added = false;

  /// 保存失败时不关面板、不删录音，提示再试一次
  Future<void> _save() async {
    if (!_canSave || _saving) return;
    _saving = true;
    try {
      await _persist();
    } catch (_) {
      if (mounted) unawaited(showToast(context, S.noteSaveFailed));
      return;
    } finally {
      _saving = false;
    }
    _done = true;
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _persist() async {
    final body = _text.isEmpty ? null : _text;
    final draft = widget.draft;
    if (draft != null && !_added) {
      await _repo.add(
        id: _id,
        bookId: draft.bookId,
        kind: draft.kind,
        anchor: draft.anchor,
        quote: draft.quote,
        body: body,
        audioPath: _pending,
        audioMs: _pendingMs,
        tags: _tags,
        color: _color,
      );
      _added = true;
    }
    if (draft != null) {
      if (_links.isNotEmpty) {
        await ref.read(noteLinkRepositoryProvider).link(_id, [
          for (final n in _links) n.note.id,
        ]);
      }
    } else {
      if (_body.text != _initialBody) await _repo.setBody(_id, body);
      if (_pending != null) await _repo.setAudio(_id, _pending, _pendingMs);
    }
  }

  Future<void> _delete() async {
    // 有关联的笔记列出来，说明删除后关联一起取消
    final ok = await confirmNotesDelete(context, ref, [_id]);
    if (!ok || !mounted) return;
    await _repo.delete(_id);
    if (!mounted) return;
    unawaited(showToast(context, S.noteDeleted));
    Navigator.pop(context, false);
  }

  /// 有没保存的内容时先问一下。返回面板是不是真的关了（选了"继续编辑"时为 false）
  Future<bool> _close() async {
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(S.noteDiscardTitle),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(S.noteDiscard),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(S.noteKeepEditing),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return false;
    }
    _done = false;
    Navigator.pop(context, false);
    return true;
  }

  // ---------------- 界面 ----------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final voice = _kind == NoteKind.voice;
    final hasAudioArea = voice || _audioRel != null;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    voice ? Icons.mic_none : Icons.edit_note,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    voice ? S.noteVoice : S.noteText,
                    style: theme.textTheme.titleMedium,
                  ),
                  const Spacer(),
                  if (widget.onJump case final jump?)
                    TextButton.icon(
                      // 有没保存的修改时先问"放弃 / 继续编辑"，不直接丢掉
                      onPressed: () async {
                        if (await _close()) jump();
                      },
                      icon: const Icon(Icons.menu_book_outlined, size: 18),
                      label: Text(S.noteJump),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              NoteQuote(_quote, maxLines: 4),
              const SizedBox(height: 12),
              if (hasAudioArea) ...[
                _audioArea(theme),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _body,
                autofocus: _isNew && !voice,
                minLines: voice ? 1 : 3,
                maxLines: 8,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: voice ? S.noteTextExtraHint : S.noteTextHint,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
              if (_isNew && !voice) ..._extras(),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (!_isNew)
                    IconButton(
                      tooltip: S.noteDelete,
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline),
                    ),
                  if (!_isNew && _kind == NoteKind.text && _text.isNotEmpty)
                    TextButton.icon(
                      onPressed: _synthesizing ? null : _synthesize,
                      icon: _synthesizing
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.record_voice_over_outlined),
                      label: Text(
                        _synthesizing
                            ? S.noteToVoiceBusy
                            : _savedAudio == null
                            ? S.noteToVoice
                            : S.noteToVoiceAgain,
                      ),
                    ),
                  const Spacer(),
                  TextButton(onPressed: _close, child: Text(S.noteCancel)),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _canSave ? _save : null,
                    child: Text(S.noteSave),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 新建时加一个自定义类别（加进候选，并选上）
  Future<void> _newTag() async {
    final t = await askName(context, S.noteTagNew);
    if (t == null || !mounted) return;
    await ref.read(noteRepositoryProvider).addCustomTag(t);
    if (!mounted) return;
    setState(() {
      if (!_tags.contains(t)) _tags.add(t);
    });
  }

  /// 新建文字笔记：输入框下面一排"标签、颜色、@ 关联笔记"
  List<Widget> _extras() {
    final p = context.palette;
    final custom = ref.watch(noteCustomTagsProvider).value ?? const [];
    final color = NoteColor.of(_color);
    Widget button(
      _Extra which,
      IconData icon,
      String label,
      VoidCallback onTap,
    ) => SheetPill(
      selected: _open == which && which != _Extra.none,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 15), const SizedBox(width: 4), Text(label)],
      ),
    );
    return [
      const SizedBox(height: 10),
      Row(
        children: [
          button(
            _Extra.tags,
            Icons.tag_rounded,
            _tags.isEmpty ? S.noteAddTags : '${S.noteAddTags} ${_tags.length}',
            () => setState(
              () => _open = _open == _Extra.tags ? _Extra.none : _Extra.tags,
            ),
          ),
          SheetPill(
            selected: _open == _Extra.color,
            onTap: () => setState(
              () => _open = _open == _Extra.color ? _Extra.none : _Extra.color,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color?.color,
                    border: color == null
                        ? Border.all(color: p.inkFaint, width: 1)
                        : null,
                  ),
                ),
                const SizedBox(width: 5),
                Text(color?.label ?? S.noteAddColor),
              ],
            ),
          ),
          button(
            _Extra.none,
            Icons.alternate_email_rounded,
            S.noteAddLinks,
            () async {
              final picked = await showNoteLinkPicker(
                context,
                bookId: widget.draft?.bookId,
                exclude: {_id},
                initial: _links,
              );
              if (picked == null || !mounted) return;
              setState(() {
                _links
                  ..clear()
                  ..addAll(picked);
              });
            },
          ),
        ],
      ),
      if (_open == _Extra.tags) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in [
              ...presetNoteTags,
              for (final c in custom)
                if (!presetNoteTags.contains(c)) c,
            ])
              SelectPill(
                label: builtinLabel(t),
                dense: true,
                selected: _tags.contains(t),
                // 第一个选的是主类别
                badge: _tags.length > 1 && _tags.first == t
                    ? S.tagsPrimary
                    : null,
                onTap: () => setState(() {
                  if (!_tags.remove(t)) _tags.add(t);
                }),
              ),
            // 自定义类别（和笔记详情里一样）
            SelectPill(
              label: S.noteTagNew,
              dense: true,
              selected: false,
              leading: Icon(Icons.add_rounded, size: 14, color: p.inkSoft),
              onTap: () => unawaited(_newTag()),
            ),
          ],
        ),
      ],
      if (_open == _Extra.color) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            for (final c in NoteColor.values)
              Semantics(
                button: true,
                selected: _color == c.name,
                label: c.label,
                child: GestureDetector(
                  onTap: () =>
                      setState(() => _color = _color == c.name ? null : c.name),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.color,
                      border: Border.all(
                        color: _color == c.name ? p.ink : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: _color == c.name
                        ? const Icon(
                            Icons.check_rounded,
                            size: 15,
                            color: Colors.white,
                          )
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ],
      if (_links.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final n in _links)
              LinkChip(
                note: n,
                onRemove: () => setState(() => _links.remove(n)),
              ),
          ],
        ),
      ],
    ];
  }

  Widget _audioArea(ThemeData theme) {
    final scheme = theme.colorScheme;
    if (_recording) {
      return Row(
        children: [
          _RoundButton(
            icon: Icons.stop_rounded,
            color: scheme.error,
            onTap: _toggleRecording,
            tooltip: S.noteRecording,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(S.noteRecording, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 4),
                Text(
                  '${formatDuration(_elapsed)} / '
                  '${formatDuration(maxRecording)}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: _level, minHeight: 4),
              ],
            ),
          ),
        ],
      );
    }
    final rel = _audioRel;
    if (rel == null) {
      return Row(
        children: [
          _RoundButton(
            icon: Icons.mic,
            color: scheme.primary,
            onTap: _toggleRecording,
            tooltip: S.noteRecordStart,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(S.noteRecordStart, style: theme.textTheme.bodyMedium),
                Text(S.noteRecordLimit, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: NotePlayer(
            key: ValueKey(rel),
            absPath: _paths.abs(rel),
            ms: _audioMs,
            label: _kind == NoteKind.text ? S.noteSynthesized : null,
          ),
        ),
        if (_kind == NoteKind.voice)
          TextButton(
            onPressed: _toggleRecording,
            child: Text(S.noteRecordAgain),
          ),
      ],
    );
  }
}

/// 新笔记的 id
String newNoteId() => const Uuid().v4();

/// 新建笔记时输入框下面展开的一项
enum _Extra { none, tags, color }

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.color,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: color,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: 56,
          child: Icon(icon, color: Colors.white, size: 30),
        ),
      ),
    ),
  );
}

/// 被框住的原文（灰色、左边一道竖线）。
class NoteQuote extends StatelessWidget {
  const NoteQuote(this.text, {super.key, this.maxLines = 3});

  final String text;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 2, 4, 2),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: theme.colorScheme.outlineVariant, width: 3),
        ),
      ),
      child: Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 播放一段录音 / 合成语音：播放暂停、进度条、时长。
class NotePlayer extends ConsumerStatefulWidget {
  const NotePlayer({super.key, required this.absPath, this.ms, this.label});

  final String absPath;
  final int? ms;

  /// 时长前面的说明（如"合成语音"）
  final String? label;

  @override
  ConsumerState<NotePlayer> createState() => _NotePlayerState();
}

class _NotePlayerState extends ConsumerState<NotePlayer> {
  late final NotePlayback _p = ref.read(noteAudioProvider).player();
  final _subs = <StreamSubscription<Object?>>[];
  Duration _pos = Duration.zero;
  late Duration _dur = Duration(milliseconds: widget.ms ?? 0);
  bool _playing = false;
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    _subs
      ..add(
        _p.position.listen((d) {
          if (mounted) setState(() => _pos = d);
        }),
      )
      ..add(
        _p.playing.listen((v) {
          if (mounted) setState(() => _playing = v);
        }),
      );
  }

  Future<void> _open() async {
    try {
      final d = await _p.open(widget.absPath);
      if (!mounted) return;
      setState(() {
        _ready = true;
        if (d != null && d > Duration.zero) _dur = d;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_p.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = _dur.inMilliseconds;
    final pos = _pos.inMilliseconds.clamp(0, total);
    return Row(
      children: [
        IconButton.filledTonal(
          onPressed: !_ready ? null : () => _playing ? _p.pause() : _p.play(),
          icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
        ),
        Expanded(
          child: _failed
              ? Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    S.noteAudioMissing,
                    style: theme.textTheme.bodySmall,
                  ),
                )
              : Slider(
                  value: total == 0 ? 0 : pos / total,
                  onChanged: !_ready || total == 0
                      ? null
                      : (v) => _p.seek(
                          Duration(milliseconds: (v * total).round()),
                        ),
                ),
        ),
        Text(
          '${widget.label == null ? '' : '${widget.label} '}'
          '${formatDuration(_playing || pos > 0 ? Duration(milliseconds: pos) : _dur)}',
          style: theme.textTheme.bodySmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
