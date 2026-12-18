import 'dart:async';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sheet_parts.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../settings/app_font.dart';
import '../settings/reader_settings.dart';
import 'page_turn_view.dart';
import 'reader_listen.dart';
import 'render/layout.dart';
import 'render/pager.dart';

/// 自动阅读的快慢换算（单独拿出来，方便测试）。
abstract final class AutoReadPace {
  /// 每分钟 [linesPerMinute] 行 → 每秒滚多少像素（按行距算，换了字号、行距读的快慢不变）
  static double scrollSpeed(double linesPerMinute, ReaderTypography t) =>
      linesPerMinute / 60 * t.fontSize * t.lineHeight;

  /// 折页翻过去用多久：慢慢折，看得清是从右上角掀起来的
  static const curlDuration = Duration(milliseconds: 1500);

  /// 两帧之间最多算多久（切到后台、卡了一下回来时不会一下滚出去一大截）
  static double clampDt(double seconds) => seconds.clamp(0.0, 0.1);
}

/// 阅读页的自动阅读：上下慢慢滚动（聚焦正在读的那段），或者到时间从右上角折页翻过去。
///
/// 菜单打开、自动阅读面板打开、选文字、切到后台时暂时停下，收起后接着走；听书时不自动阅读（开始听书就退出）。
/// 自动阅读时右上角有一个淡淡的小圆钮，点它调速度、暂停、退出。
mixin ReaderAutoRead<T extends ConsumerStatefulWidget> on ReaderListen<T> {
  /// 正在自动阅读（含暂停）
  bool autoReading = false;

  /// 点了"暂停"
  bool _autoPaused = false;

  /// 自动阅读面板开着
  bool _autoSheet = false;
  bool _autoForeground = true;

  /// 上下滚动：每帧走一点
  Ticker? _autoTicker;
  Duration _lastTick = Duration.zero;

  /// 左右翻页：每 0.2 秒看一下这一页停够了没有（不用每帧刷新，省电）
  Timer? _autoTimer;
  static const _pageTick = Duration(milliseconds: 200);
  int _lastPageTick = 0;
  double _pageElapsed = 0;
  String? _pageKey;

  /// 到了书的头尾但还能接着读（TXT 临时首屏等目录）：过一会儿再试，免得每帧都提示
  DateTime? _edgeRetryAt;

  /// 正在自动阅读时给 PageTurnView 的方式；没在自动阅读时为 null
  AutoReadMode? get autoReadMode => autoReading
      ? (settings?.effectiveAutoReadMode ?? AutoReadMode.scroll)
      : null;

  @override
  bool get scrollingPages => autoReadMode == AutoReadMode.scroll;

  /// 暂时停着（不往前走）
  bool get _autoHeld =>
      _autoPaused ||
      _autoSheet ||
      menu ||
      selectingNote ||
      listening ||
      !_autoForeground;

  /// 上下滚动、正在走：聚焦正在读的那段
  bool get autoSpotlight =>
      autoReading && autoReadMode == AutoReadMode.scroll && !_autoHeld;

  /// 到了书的最后一页还要往后读时，阅读页决定是真的读完了（返回 true，停下），
  /// 还是还有内容要加载（TXT 临时首屏：去生成目录，返回 false，过一会儿接着读）。
  bool autoReadAtEnd() => true;

  // ---------------- 开始、退出 ----------------

  void startAutoRead() {
    if (listening) return;
    setMenu(false);
    setState(() {
      autoReading = true;
      _autoPaused = false;
    });
    readerSystem.setAutoReading(true);
    _restartAutoClock();
  }

  void stopAutoRead() {
    if (!autoReading) return;
    _leaveScroll(null);
    _autoTicker?.stop();
    _autoTimer?.cancel();
    _autoTimer = null;
    readerSystem.setAutoReading(false);
    if (mounted) setState(() => autoReading = false);
  }

  /// 听书和自动阅读不同时进行：开始听书就退出自动阅读
  @override
  Future<void> startListening({
    required PageRef page,
    required int offset,
    int char = 0,
  }) {
    stopAutoRead();
    return super.startListening(page: page, offset: offset, char: char);
  }

  /// 从上下自动滚动换成 [next]（左右翻页，或退出后回到平时的翻页方式）：显示方式要从上下滚动换回左右翻页时，
  /// 先把滚了一半的位置落到最近的一页上
  void _leaveScroll(AutoReadMode? next) {
    if (autoReadMode != AutoReadMode.scroll || next == AutoReadMode.scroll) {
      return;
    }
    if (next == null && settings?.effectiveTurnMode == PageTurnMode.scroll) {
      return;
    }
    turnKey.currentState?.settleScroll();
  }

  void disposeAutoRead() {
    _autoTicker?.dispose();
    _autoTicker = null;
    _autoTimer?.cancel();
  }

  void autoLifecycle(AppLifecycleState state) {
    _autoForeground = state == AppLifecycleState.resumed;
  }

  /// 换了方式、改了速度后重新开始计时
  void _restartAutoClock() {
    _pageElapsed = 0;
    _pageKey = pager?.current?.key;
    _edgeRetryAt = null;
    _runClock();
  }

  /// 按现在的状态开 / 关计时：上下滚动停着时连每帧的刷新也停掉（暂停久了不费电）。
  /// 每次阅读页重建都会调一下（菜单开关、选文字、听书都会重建），不用一处处去管。
  void _runClock() {
    if (!autoReading) return;
    if (autoReadMode == AutoReadMode.scroll) {
      _autoTimer?.cancel();
      _autoTimer = null;
      final ticker = _autoTicker ??= Ticker(_onFrame);
      if (_autoHeld) {
        if (ticker.isActive) ticker.stop();
      } else if (!ticker.isActive) {
        _lastTick = Duration.zero;
        unawaited(ticker.start());
      }
    } else {
      _autoTicker?.stop();
      if (_autoTimer == null) {
        _lastPageTick = 0;
        _autoTimer = Timer.periodic(_pageTick, _onPageTimer);
      }
    }
  }

  // ---------------- 走 ----------------

  void _onFrame(Duration now) {
    final dt = _lastTick == Duration.zero
        ? 0.0
        : AutoReadPace.clampDt((now - _lastTick).inMicroseconds / 1e6);
    _lastTick = now;
    final view = turnKey.currentState, t = typography, s = settings;
    if (view == null || t == null || s == null || !mounted) return;
    final px = _autoHeld || _waitingEdge
        ? 0.0
        : AutoReadPace.scrollSpeed(s.autoScrollLines, t) * dt;
    if (view.autoScroll(px, dt) == AutoStep.end) _reachedEnd();
  }

  void _onPageTimer(Timer timer) {
    // tick 是从开始到现在应该响过几次（手机忙、响晚了时会一次跳几格），按它算过了多久
    final dt = (timer.tick - _lastPageTick) * _pageTick.inMicroseconds / 1e6;
    _lastPageTick = timer.tick;
    final view = turnKey.currentState, s = settings;
    if (view == null || s == null || !mounted) return;
    final key = pager?.current?.key;
    if (key != _pageKey) {
      // 翻到了新的一页（自动翻的或手动翻的）：从头计时
      _pageKey = key;
      _pageElapsed = 0;
    }
    if (_autoHeld || view.busy || _waitingEdge) return;
    _pageElapsed += min(dt, 0.5);
    if (_pageElapsed < s.autoPageSeconds) return;
    if (view.autoTurn(AutoReadPace.curlDuration) == AutoStep.end) {
      _reachedEnd();
    }
  }

  bool get _waitingEdge {
    final at = _edgeRetryAt;
    return at != null && DateTime.now().isBefore(at);
  }

  void _reachedEnd() {
    if (autoReadAtEnd()) {
      stopAutoRead();
      showReaderToast(S.autoReadEnd);
    } else {
      _edgeRetryAt = DateTime.now().add(const Duration(seconds: 2));
    }
  }

  // ---------------- 界面 ----------------

  /// 底部菜单右上角的小按钮：没在自动阅读时开始，在自动阅读时打开面板
  VoidCallback? autoReadMenuAction(ReaderTheme theme) {
    if (listening) return null;
    if (autoReading) {
      return () {
        setMenu(false);
        unawaited(showAutoReadSheet(theme));
      };
    }
    return startAutoRead;
  }

  /// 自动阅读时右上角淡淡的小圆钮（像听书的耳机圆钮，但更淡，不挡字）；菜单、选文字时不显示。
  List<Widget> autoReadLayers(ReaderTheme theme) {
    _runClock();
    if (!autoReading || menu || selectingNote) return const [];
    return [
      Positioned(
        right: 10,
        top: 8 + MediaQuery.paddingOf(context).top,
        child: AutoReadButton(
          paused: _autoPaused,
          onTap: () => unawaited(showAutoReadSheet(theme)),
        ),
      ),
    ];
  }

  /// 自动阅读面板：方式、速度、暂停 / 继续、退出。打开时先停着，收起后接着走。
  Future<void> showAutoReadSheet(ReaderTheme theme) async {
    if (!autoReading) return;
    setState(() => _autoSheet = true);
    final font = ref.read(uiFontFamilyProvider);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      barrierColor: Colors.transparent,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Theme(
        data: theme.dark
            ? AppTheme.dark(fontFamily: font)
            : AppTheme.light(fontFamily: font),
        child: Consumer(
          builder: (ctx, ref, _) {
            final s = ref.watch(readerSettingsProvider).value ?? settings;
            if (s == null) return const SizedBox.shrink();
            return StatefulBuilder(
              builder: (ctx, setSheet) => AutoReadSheet(
                settings: s,
                vertical: settings?.vertical ?? false,
                paused: _autoPaused,
                onMode: (m) {
                  _leaveScroll(m);
                  unawaited(
                    ref
                        .read(readerSettingsProvider.notifier)
                        .change((s) => s.copyWith(autoReadMode: m)),
                  );
                },
                onSpeed: (s) => unawaited(
                  ref.read(readerSettingsProvider.notifier).change((_) => s),
                ),
                onPause: () {
                  setState(() => _autoPaused = !_autoPaused);
                  setSheet(() {});
                },
                onExit: () {
                  Navigator.pop(ctx);
                  stopAutoRead();
                },
              ),
            );
          },
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _autoSheet = false);
    // 面板里可能换了方式：按新的方式重新计时（这一页从头算）
    _restartAutoClock();
  }
}

/// 自动阅读时右上角的小圆钮
class AutoReadButton extends StatelessWidget {
  const AutoReadButton({super.key, required this.paused, required this.onTap});

  final bool paused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: S.autoReadOpenPanel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          // 半透明：一直在屏幕上，但不抢眼、不挡字
          child: Opacity(
            opacity: paused ? 0.75 : 0.42,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.surface.withValues(alpha: 0.8),
                border: Border.all(color: p.hairline, width: hairlineWidth * 2),
              ),
              child: Icon(
                paused
                    ? Icons.motion_photos_paused_outlined
                    : Icons.motion_photos_auto_outlined,
                size: 20,
                color: paused ? p.inkSoft : p.accent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 自动阅读面板（和听书面板一样的样式）。
class AutoReadSheet extends StatefulWidget {
  const AutoReadSheet({
    super.key,
    required this.settings,
    required this.paused,
    required this.onMode,
    required this.onSpeed,
    required this.onPause,
    required this.onExit,
    this.vertical = false,
  });

  final ReaderSettings settings;

  /// 这本书竖排：只能左右翻页，不显示"方式"
  final bool vertical;
  final bool paused;
  final ValueChanged<AutoReadMode> onMode;

  /// 改了速度的设置（滚动、翻页各存各的）
  final ValueChanged<ReaderSettings> onSpeed;
  final VoidCallback onPause;
  final VoidCallback onExit;

  @override
  State<AutoReadSheet> createState() => _AutoReadSheetState();
}

class _AutoReadSheetState extends State<AutoReadSheet> {
  /// 拖动滑块时先只改显示的数字，松手再存
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = widget.settings;
    final paused = widget.paused;
    final onMode = widget.onMode, onSpeed = widget.onSpeed;
    final scroll = !widget.vertical && s.autoReadMode == AutoReadMode.scroll;
    final range = scroll
        ? ReaderSettings.autoScrollLineRange
        : ReaderSettings.autoPageSecondRange;
    final value = _drag ?? (scroll ? s.autoScrollLines : s.autoPageSeconds);
    // 滚动：行数越多越快；翻页：秒数越少越快。滑块统一往右是"快"
    double toSlider(double v) => scroll ? v : range.max + range.min - v;
    ReaderSettings withValue(double v) => scroll
        ? s.copyWith(autoScrollLines: v)
        : s.copyWith(autoPageSeconds: v);
    void faster(int dir) =>
        onSpeed(withValue(value + (scroll ? dir : -dir) * range.step));
    return Container(
      decoration: sheetDecoration(context),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHandle(),
              Row(
                children: [
                  Icon(
                    paused
                        ? Icons.motion_photos_paused_outlined
                        : Icons.motion_photos_auto_outlined,
                    size: 18,
                    color: paused ? p.inkSoft : p.accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      paused ? S.autoReadPaused : S.autoReadRunning,
                      style: TextStyle(fontSize: 13, color: p.inkSoft),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onExit,
                    style: TextButton.styleFrom(foregroundColor: p.inkSoft),
                    child: Text(S.autoReadExit),
                  ),
                ],
              ),
              if (!widget.vertical)
                SheetRow(
                  label: S.autoReadMode,
                  scroll: true,
                  child: Row(
                    children: [
                      for (final (m, name) in [
                        (AutoReadMode.scroll, S.autoReadScroll),
                        (AutoReadMode.page, S.autoReadPage),
                      ])
                        SheetPill(
                          selected: s.autoReadMode == m,
                          onTap: () => onMode(m),
                          child: Text(name),
                        ),
                    ],
                  ),
                ),
              SheetRow(
                label: S.autoReadSpeed,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '${S.autoReadSpeed} −',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => faster(-1),
                      icon: Icon(Icons.remove_rounded, size: 18, color: p.ink),
                    ),
                    Expanded(
                      child: Slider(
                        value: toSlider(value).clamp(range.min, range.max),
                        min: range.min,
                        max: range.max,
                        divisions: ((range.max - range.min) / range.step)
                            .round(),
                        onChanged: (v) => setState(() => _drag = toSlider(v)),
                        onChangeEnd: (v) {
                          setState(() => _drag = null);
                          onSpeed(withValue(toSlider(v)));
                        },
                      ),
                    ),
                    IconButton(
                      tooltip: '${S.autoReadSpeed} +',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => faster(1),
                      icon: Icon(Icons.add_rounded, size: 18, color: p.ink),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 44, bottom: 4),
                child: Text(
                  scroll
                      ? S.autoReadLinesPerMin(value.round())
                      : S.autoReadSecondsPerPage(value.round()),
                  style: TextStyle(
                    fontSize: 12,
                    color: p.inkFaint,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Center(
                child: FilledButton.tonalIcon(
                  onPressed: widget.onPause,
                  icon: Icon(
                    paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  ),
                  label: Text(paused ? S.autoReadResume : S.autoReadPause),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
