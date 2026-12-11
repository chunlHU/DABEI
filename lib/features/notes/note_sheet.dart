import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, setEquals;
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
import '../ai/ai_transcribe.dart';
import '../bookshelf/shelf_sheets.dart' show askName;
import 'marks.dart' show excerptNoteTag;
import 'note_audio.dart';
import 'note_image.dart';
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
/// [image] 不为 null 时是 PDF 的框选摘录：原文是这张图片（PNG），下面可以填原文誊写；
/// [extractText] 从 PDF 文字层取出框里的字（没有文字层时不传）。
/// 保存了返回 true。
Future<bool> showNewNoteSheet(
  BuildContext context,
  NoteDraft draft, {
  Uint8List? image,
  Future<String?> Function()? extractText,
}) => _show(
  context,
  _NoteSheet(draft: draft, image: image, extractText: extractText),
);

/// 查看 / 编辑一条笔记：播放录音、改文字、重录、文字转语音、删除；
/// [onJump] 不为 null 时显示"跳到原文"（从笔记列表打开时）。
Future<bool> showNoteSheet(
  BuildContext context,
  Note note, {
  VoidCallback? onJump,
  Future<String?> Function()? extractText,
}) => _show(
  context,
  _NoteSheet(note: note, onJump: onJump, extractText: extractText),
);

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
  const _NoteSheet({
    this.draft,
    this.note,
    this.onJump,
    this.image,
    this.extractText,
  }) : assert((draft == null) != (note == null));

  final NoteDraft? draft;
  final Note? note;
  final VoidCallback? onJump;

  /// 新建的框选摘录的图片
  final Uint8List? image;
  final Future<String?> Function()? extractText;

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

  /// 类别、颜色、关联的笔记：新建时颜色默认玫红，语音笔记的类别默认"想法"，框选摘录默认"摘录"；
  /// 打开已有的笔记时是它现在的，一样能改
  late final List<String> _initialTags = !_isNew
      ? widget.note!.tagList
      : _kind == NoteKind.voice
      ? const [voiceNoteTag]
      : _isImage
      ? const [excerptNoteTag]
      : const [];
  late final _tags = [..._initialTags];
  late final String? _initialColor = _isNew
      ? NoteColor.rose.name
      : widget.note!.color;
  late String? _color = _initialColor;
  final _links = <NoteWithBook>[];

  /// 已有笔记原来关联着的（打开后读出来）
  Set<String> _initialLinks = const {};

  Set<String> get _linkIds => {for (final n in _links) n.note.id};

  /// 输入框下面展开的是哪一项：标签 / 颜色（关联笔记用弹出的选择面板）。新建时类别默认展开
  late _Extra _open = _isNew ? _Extra.tags : _Extra.none;

  bool get _isNew => widget.note == null;

  /// 原文是一张图片（PDF 的框选摘录、涂鸦）：原文誊写可以改
  late final bool _isImage =
      widget.image != null ||
      (widget.note != null && noteHasImage(widget.note!));
  late final _quoteCtl = TextEditingController(text: _quote);
  final _quoteFocus = FocusNode();

  /// 原文誊写展开了（默认只显示两行）
  bool _quoteOpen = false;

  late final String _initialQuote = _quoteCtl.text;

  /// 正在提取文字 / AI 誊写
  bool _transcribing = false;
  NoteKind get _kind => widget.draft?.kind ?? widget.note!.noteKind;
  String get _quote => widget.draft?.quote ?? widget.note!.quote;
  String? get _audioRel => _pending ?? _savedAudio;
  int? get _audioMs => _pending != null ? _pendingMs : _savedMs;
  String get _text => _body.text.trim();

  bool get _dirty =>
      _pending != null ||
      _recording ||
      _body.text != _initialBody ||
      (_isImage && _quoteCtl.text != _initialQuote) ||
      !listEquals(_tags, _initialTags) ||
      _color != _initialColor ||
      !setEquals(_linkIds, _initialLinks);

  bool get _canSave {
    if (_recording) return false;
    if (_isNew) {
      // 框选摘录：图片本身就是内容，不写字也能存
      if (_isImage) return true;
      return _kind == NoteKind.text ? _text.isNotEmpty : _pending != null;
    }
    // 语音笔记的录音不能删光；文字笔记的文字可以清空（只要还有语音或者原文图片）
    if (_text.isEmpty && _audioRel == null && !_isImage) return false;
    return _dirty;
  }

  @override
  void initState() {
    super.initState();
    _repo = ref.read(noteRepositoryProvider);
    _audio = ref.read(noteAudioProvider);
    _paths = ref.read(appPathsProvider);
    _body.addListener(() => setState(() {}));
    _quoteCtl.addListener(() => setState(() {}));
    _quoteFocus.addListener(() => setState(() {}));
    if (!_isNew) unawaited(_loadLinks());
  }

  Future<void> _loadLinks() async {
    final related = await ref.read(noteLinkRepositoryProvider).relatedOf(_id);
    if (!mounted) return;
    setState(() {
      _links
        ..clear()
        ..addAll(related);
      _initialLinks = _linkIds;
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_levelSub?.cancel());
    if (_recording) unawaited(_audio.cancelRecording());
    // 没保存就关掉：新录的文件删掉
    if (!_done) _deleteFile(_pending);
    _body.dispose();
    _quoteCtl.dispose();
    _quoteFocus.dispose();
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
      // 图片先写好再记进数据库：列表里一出现就有图
      if (widget.image case final png?) {
        final f = File(_paths.abs(NoteRepository.imagePathFor(_id)));
        await f.parent.create(recursive: true);
        await f.writeAsBytes(png, flush: true);
        noteImageChanged();
      }
      await _repo.add(
        id: _id,
        bookId: draft.bookId,
        kind: draft.kind,
        anchor: draft.anchor,
        quote: _isImage ? _quoteCtl.text.trim() : draft.quote,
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
      if (_isImage && _quoteCtl.text != _initialQuote) {
        await _repo.setQuote(_id, _quoteCtl.text.trim());
      }
      if (_pending != null) await _repo.setAudio(_id, _pending, _pendingMs);
      if (!listEquals(_tags, _initialTags)) await _repo.setTags(_id, _tags);
      if (_color != _initialColor) await _repo.setColor(_id, _color);
      final now = _linkIds;
      final links = ref.read(noteLinkRepositoryProvider);
      final added = now.difference(_initialLinks);
      if (added.isNotEmpty) await links.link(_id, added);
      for (final gone in _initialLinks.difference(now)) {
        await links.unlink(_id, gone);
      }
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
              if (_isImage)
                ..._imageQuote()
              else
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
              // 新建的语音笔记先录音；已有的笔记都能改类别、颜色、关联
              if (!_isNew || !voice) ..._extras(),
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

  /// 原文图片 + 原文誊写（可以从文字层提取、让 AI 誊写，也可以自己打）
  List<Widget> _imageQuote() {
    final p = context.palette;
    final png = widget.image;
    Widget button(IconData icon, String label, Future<void> Function() go) =>
        TextButton.icon(
          onPressed: _transcribing ? null : () => unawaited(go()),
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            foregroundColor: p.inkSoft,
          ),
          icon: Icon(icon, size: 16),
          label: Text(label),
        );
    return [
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          border: Border.all(color: p.hairline, width: hairlineWidth),
          borderRadius: BorderRadius.circular(6),
        ),
        child: png != null
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: Image.memory(png, fit: BoxFit.contain),
              )
            : NoteImage(
                widget.note!,
                maxHeight: 200,
                alignment: Alignment.center,
              ),
      ),
      const SizedBox(height: 4),
      Row(
        children: [
          Text(
            S.noteTranscript,
            style: TextStyle(fontSize: 12, color: p.inkSoft),
          ),
          const Spacer(),
          if (_transcribing)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          if (widget.extractText case final extract?)
            button(Icons.text_fields_rounded, S.noteExtractText, () async {
              await _fillQuote(extract, empty: S.noteNoTextLayer);
            }),
          button(Icons.auto_awesome_outlined, S.noteAiTranscribe, () async {
            await _fillQuote(() async {
              final bytes = png ?? await _savedImage();
              if (bytes == null || !mounted) return null;
              return transcribeWithAi(context, ref, bytes);
            });
          }),
        ],
      ),
      // 默认最多两行（长的可以展开）；点进去改的时候自动展开
      LayoutBuilder(
        builder: (context, box) {
          const style = TextStyle(fontSize: 13.5);
          // 量一下两行放不放得下（输入框左右各约 12 的内边距）
          final painter = TextPainter(
            text: TextSpan(text: _quoteCtl.text, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 2,
          )..layout(maxWidth: max(0, box.maxWidth - 26));
          final long = painter.didExceedMaxLines;
          painter.dispose();
          final editing = _quoteFocus.hasFocus;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _quoteCtl,
                focusNode: _quoteFocus,
                minLines: 1,
                maxLines: _quoteOpen || editing ? 10 : 2,
                style: style,
                decoration: InputDecoration(
                  hintText: S.noteTranscriptHint,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (long && !editing)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setState(() => _quoteOpen = !_quoteOpen),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      foregroundColor: p.inkSoft,
                    ),
                    child: Text(
                      _quoteOpen ? S.noteTranscriptLess : S.noteTranscriptMore,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ];
  }

  Future<Uint8List?> _savedImage() async {
    final f = File(_paths.abs(NoteRepository.imagePathFor(_id)));
    return f.existsSync() ? f.readAsBytes() : null;
  }

  /// 原文誊写框里填上取到的字；框里已经有字时先问一下要不要换掉
  Future<void> _fillQuote(
    Future<String?> Function() get, {
    String? empty,
  }) async {
    setState(() => _transcribing = true);
    String? text;
    try {
      text = await get();
    } finally {
      if (mounted) setState(() => _transcribing = false);
    }
    if (!mounted || text == null) return;
    if (text.trim().isEmpty) {
      if (empty != null) unawaited(showToast(context, empty));
      return;
    }
    if (_quoteCtl.text.trim().isNotEmpty && _quoteCtl.text.trim() != text) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(S.noteTranscriptReplace),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(S.noteTranscriptReplaceOk),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    _quoteCtl.text = text.trim();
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

  /// 输入框下面一排"标签、颜色、@ 关联笔记"（新建的文字笔记、打开的已有笔记）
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
                bookId: widget.draft?.bookId ?? widget.note?.bookId,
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
