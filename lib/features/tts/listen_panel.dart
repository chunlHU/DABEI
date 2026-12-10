import 'package:material_ui/material_ui.dart';

import '../../app/sheet_parts.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../notes/note_sheet.dart' show formatDuration;
import '../settings/reader_settings.dart';
import 'headphones_icon.dart';
import 'listen_controller.dart';
import 'tts_engine.dart';

/// 听书时页面右侧的耳机小圆圈：只在听书时出现，点一下从底部拉出听书面板。
class ListenButton extends StatelessWidget {
  const ListenButton({
    super.key,
    required this.controller,
    required this.onTap,
  });

  final ListenController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final p = context.palette;
      final playing = controller.playing;
      return Semantics(
        button: true,
        label: S.listenOpenPanel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.surface.withValues(alpha: 0.94),
              border: Border.all(
                color: playing ? p.accentSoft : p.hairline,
                width: playing ? 1.2 : hairlineWidth * 2,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x22000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Center(
              child: HeadphonesIcon(
                size: 22,
                filled: playing,
                paused: !playing,
                color: playing ? p.accent : p.inkFaint,
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// 听书面板：和阅读设置面板一样的样式。
/// 顶上：状态、章节、回到朗读处、退出；中间：上一句、播放 / 暂停、下一句；
/// 下面一行一项：语速、引擎（手机里有几个时）、声音、定时。选项都是圆角小块，放不下时左右滑。
class ListenSheet extends StatelessWidget {
  const ListenSheet({
    super.key,
    required this.controller,
    required this.voices,
    required this.onRate,
    required this.onVoice,
    this.engines,
    this.onEngine,
    required this.onBack,
    required this.onExit,
    this.chapter,
  });

  final ListenController controller;

  /// 系统引擎里的中文发音人（读出来之前为 null）
  final List<TtsVoice>? voices;
  final ValueChanged<double> onRate;
  final ValueChanged<TtsVoice?> onVoice;

  /// 手机里装的朗读引擎（只有一个时不显示这一行）
  final List<TtsEngineInfo>? engines;
  final ValueChanged<String?>? onEngine;

  /// 回到正在读的那一页
  final VoidCallback onBack;
  final VoidCallback onExit;

  /// 正在读的章节名
  final String? Function()? chapter;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final p = context.palette;
      final c = controller;
      final status = c.finished
          ? S.listenFinished
          : c.failed
          ? S.listenFailed
          : c.playing
          ? S.listenPlaying
          : S.listenPaused;
      final chapter = this.chapter?.call();
      final engines = this.engines ?? const <TtsEngineInfo>[];
      final voices = this.voices ?? const <TtsVoice>[];
      final sleepNote = c.sleepLeft != null
          ? S.sleepLeft(formatDuration(c.sleepLeft!))
          : c.sleepAtChapterEnd
          ? S.sleepAtChapterEnd
          : null;
      return Container(
        decoration: sheetDecoration(context),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHandle(),
                // 状态、章节；回到朗读处、退出
                Row(
                  children: [
                    HeadphonesIcon(size: 17, filled: true, color: p.accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        chapter == null || c.failed || c.finished
                            ? status
                            : '$status · $chapter',
                        maxLines: c.failed ? 3 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: p.inkSoft),
                      ),
                    ),
                    TextButton(
                      onPressed: onBack,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(S.listenBack),
                    ),
                    IconButton(
                      tooltip: S.listenExit,
                      visualDensity: VisualDensity.compact,
                      onPressed: onExit,
                      icon: Icon(Icons.close_rounded, color: p.inkSoft),
                    ),
                  ],
                ),
                // 上一句、播放 / 暂停、下一句
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: S.listenPrev,
                        onPressed: c.previous,
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          size: 30,
                          color: p.ink,
                        ),
                      ),
                      const SizedBox(width: 28),
                      Semantics(
                        button: true,
                        label: c.playing ? S.listenPause : S.listenPlay,
                        child: GestureDetector(
                          onTap: c.toggle,
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: p.accent,
                            ),
                            child: Icon(
                              c.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 32,
                              color: p.surface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 28),
                      IconButton(
                        tooltip: S.listenNext,
                        onPressed: c.next,
                        icon: Icon(
                          Icons.skip_next_rounded,
                          size: 30,
                          color: p.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                SheetRow(
                  label: S.listenRate,
                  child: Row(
                    children: [
                      SheetPill(
                        selected: false,
                        tooltip: '${S.listenRate} −',
                        onTap: c.rate <= ReaderSettings.ttsRates.min
                            ? () {}
                            : () =>
                                  onRate(c.rate - ReaderSettings.ttsRates.step),
                        child: const Icon(Icons.remove_rounded, size: 16),
                      ),
                      SizedBox(
                        width: 52,
                        child: Text(
                          '${_trim(c.rate)}×',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: p.ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      SheetPill(
                        selected: false,
                        tooltip: '${S.listenRate} +',
                        onTap: c.rate >= ReaderSettings.ttsRates.max
                            ? () {}
                            : () =>
                                  onRate(c.rate + ReaderSettings.ttsRates.step),
                        child: const Icon(Icons.add_rounded, size: 16),
                      ),
                    ],
                  ),
                ),
                if (engines.length > 1)
                  SheetRow(
                    label: S.listenEngine,
                    scroll: true,
                    child: Row(
                      children: [
                        SheetPill(
                          selected: !engines.any((e) => e.id == c.engineId),
                          onTap: () => onEngine?.call(null),
                          child: Text(S.listenVoiceDefault),
                        ),
                        for (final e in engines)
                          SheetPill(
                            selected: e.id == c.engineId,
                            onTap: () => onEngine?.call(e.id),
                            child: Text(e.label),
                          ),
                      ],
                    ),
                  ),
                SheetRow(
                  label: S.listenVoice,
                  scroll: true,
                  child: Row(
                    children: [
                      SheetPill(
                        selected: !voices.contains(c.voice),
                        onTap: () => onVoice(null),
                        child: Text(S.listenVoiceDefault),
                      ),
                      for (final (i, v) in voices.indexed)
                        SheetPill(
                          selected: v == c.voice,
                          onTap: () => onVoice(v),
                          child: Text(voiceLabel(i, v)),
                        ),
                    ],
                  ),
                ),
                SheetRow(
                  label: S.listenSleep,
                  scroll: true,
                  child: Row(
                    children: [
                      for (final (label, selected, action) in [
                        (
                          S.sleepOff,
                          c.sleepLeft == null && !c.sleepAtChapterEnd,
                          () => c.sleepAfter(null),
                        ),
                        for (final m in const [15, 30, 60])
                          (
                            S.sleepMinutes(m),
                            false,
                            () => c.sleepAfter(Duration(minutes: m)),
                          ),
                        (
                          S.sleepChapter,
                          c.sleepAtChapterEnd,
                          c.sleepAtEndOfChapter,
                        ),
                      ])
                        SheetPill(
                          selected: selected,
                          onTap: action,
                          child: Text(label),
                        ),
                    ],
                  ),
                ),
                if (sleepNote != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 44, bottom: 4),
                    child: Text(
                      sleepNote,
                      style: TextStyle(fontSize: 12, color: p.accent),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(1) : '$v';
}

/// 发音人的名字（系统里的名字是一串代码，看不懂）：声音 1、声音 2……；要联网的注明
String voiceLabel(int i, TtsVoice v) =>
    '${S.listenVoiceN(i + 1)}${v.name.contains('network') ? S.listenVoiceOnline : ''}';
