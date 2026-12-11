import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';
import '../../app/sheet_parts.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../settings/app_color_mode.dart';
import '../settings/app_font.dart';
import '../settings/reader_fonts.dart';
import '../settings/reader_settings.dart';
import '../settings/settings_pages.dart';

/// 阅读时的快捷设置（点屏幕中间 → 设置）：只放读书时常调的——字号、字体、背景、间距、翻页，
/// 一屏的一半以内放下，不用滑动；其余的在"更多设置"（和"我的"里同一套设置）。
/// 背景不变暗，改了马上能在上面的页面看到效果。
Future<void> showReaderSettings(
  BuildContext context, {
  required ReaderTheme theme,
  required String bookId,
  bool epub = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  barrierColor: Colors.transparent,
  backgroundColor: Colors.transparent,
  builder: (ctx) => Consumer(
    builder: (ctx, ref, _) {
      // 面板上的字用界面字体
      final font = ref.watch(uiFontFamilyProvider);
      return Theme(
        data: theme.dark
            ? AppTheme.dark(fontFamily: font)
            : AppTheme.light(fontFamily: font),
        child: _QuickSettings(bookId: bookId, epub: epub),
      );
    },
  ),
);

class _QuickSettings extends ConsumerStatefulWidget {
  const _QuickSettings({required this.bookId, required this.epub});

  final String bookId;
  final bool epub;

  @override
  ConsumerState<_QuickSettings> createState() => _QuickSettingsState();
}

class _QuickSettingsState extends ConsumerState<_QuickSettings> {
  /// 拖动字号滑块时先只显示数字，松手再排版（每变一号都重排会卡）
  double? _dragSize;

  /// 排版类的只改这本书，主题、翻页方式改全局
  void _change(ReaderSettings Function(ReaderSettings) edit) => unawaited(
    ref.read(bookSettingsProvider(widget.bookId).notifier).change(edit),
  );

  /// 这本书的排版设为全局排版，所有书都用它（先确认，写明会影响几本单独调过的书）
  Future<void> _applyToAll() async {
    final ctl = ref.read(bookSettingsProvider(widget.bookId).notifier);
    final others = await ctl.othersWithOwnLayout();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.layoutApplyAllTitle),
        content: Text(S.layoutApplyAllBody(others)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.layoutApplyAllOk),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await ctl.applyToAll();
    if (mounted) unawaited(Toaster.of(context).show(S.layoutApplied));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(bookSettingsProvider(widget.bookId)).value;
    if (s == null) return const SizedBox.shrink();
    final own = ref
        .read(bookSettingsProvider(widget.bookId).notifier)
        .own
        .isNotEmpty;
    final p = context.palette;
    final size = _dragSize ?? s.fontSize;
    // 夜晚时选的是夜间阅读主题，白天时选的是平时的主题
    final app = appBrightnessOf(ref, context);
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(
          top: BorderSide(color: p.hairline, width: hairlineWidth),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 12, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 32,
                  height: 3,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: p.hairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              SheetRow(
                label: S.setFontSize,
                child: Row(
                  children: [
                    _SizeButton(
                      small: true,
                      tooltip: '${S.setFontSize} −',
                      onTap: () => _change(
                        (s) => s.copyWith(
                          fontSize: s.fontSize - ReaderSettings.fontSizes.step,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: size,
                        min: ReaderSettings.fontSizes.min,
                        max: ReaderSettings.fontSizes.max,
                        divisions:
                            ((ReaderSettings.fontSizes.max -
                                        ReaderSettings.fontSizes.min) /
                                    ReaderSettings.fontSizes.step)
                                .round(),
                        onChanged: (v) => setState(() => _dragSize = v),
                        onChangeEnd: (v) {
                          setState(() => _dragSize = null);
                          _change((s) => s.copyWith(fontSize: v));
                        },
                      ),
                    ),
                    _SizeButton(
                      small: false,
                      tooltip: '${S.setFontSize} +',
                      onTap: () => _change(
                        (s) => s.copyWith(
                          fontSize: s.fontSize + ReaderSettings.fontSizes.step,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 34,
                      child: Text(
                        size.toStringAsFixed(0),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: p.inkSoft,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SheetRow(
                label: S.setFont,
                scroll: true,
                child: _FontChips(
                  current: s.fontId,
                  onPick: (id) => _change(
                    (s) => id == null
                        ? s.copyWith(clearFont: true)
                        : s.copyWith(fontId: id),
                  ),
                ),
              ),
              // 英文字体（和中文字体分开选）、英文字号微调
              SheetRow(
                label: S.setLatin,
                scroll: true,
                child: _FontChips(
                  latin: true,
                  current: s.latinFontId,
                  onPick: (id) => _change(
                    (s) => id == null
                        ? s.copyWith(clearLatinFont: true)
                        : s.copyWith(latinFontId: id),
                  ),
                  trailing: _LatinSize(
                    percent: s.latinSize,
                    onStep: (d) => _change(
                      (s) => s.copyWith(
                        latinSize:
                            s.latinSize + d * ReaderSettings.latinSizes.step,
                      ),
                    ),
                  ),
                ),
              ),
              SheetRow(
                label: S.setBackground,
                scroll: true,
                child: Row(
                  children: [
                    for (final (g, group) in readerThemeGroups.indexed) ...[
                      // 组和组之间一条细竖线
                      if (g > 0)
                        Container(
                          width: hairlineWidth * 2,
                          height: 18,
                          margin: const EdgeInsets.only(right: 12),
                          color: p.hairline,
                        ),
                      for (final t in group)
                        Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: ReaderThemeSwatch(
                            theme: t,
                            selected: t == s.effectiveTheme(app),
                            onTap: () => _change((s) => s.withTheme(t, app)),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              SheetRow(
                label: S.setSpacing,
                scroll: true,
                child: Row(
                  children: [
                    for (final (i, icon) in const [
                      (0, Icons.density_small_rounded),
                      (1, Icons.density_medium_rounded),
                      (2, Icons.density_large_rounded),
                    ])
                      SheetPill(
                        selected: s.spacingPreset == i,
                        tooltip: S.spacingNames[i],
                        onTap: () {
                          final (l, para) = ReaderSettings.spacingPresets[i];
                          _change(
                            (s) => s.copyWith(
                              lineHeight: l,
                              paragraphSpacing: para,
                            ),
                          );
                        },
                        child: Icon(icon, size: 18),
                      ),
                  ],
                ),
              ),
              SheetRow(
                label: S.setTurnShort,
                scroll: true,
                child: Row(
                  children: [
                    for (final (m, name) in [
                      (PageTurnMode.slide, S.turnSlide),
                      (PageTurnMode.cover, S.turnCover),
                      (PageTurnMode.curl, S.turnCurl),
                      (PageTurnMode.scroll, S.turnScrollShort),
                    ])
                      SheetPill(
                        selected: s.turnMode == m,
                        onTap: () => _change((s) => s.copyWith(turnMode: m)),
                        child: Text(name),
                      ),
                  ],
                ),
              ),
              // 平板横屏：一页还是左右两页（上下滚动时总是一页）
              if (isTabletLayout(context) && s.turnMode != PageTurnMode.scroll)
                SheetRow(
                  label: S.setPagesShort,
                  child: Row(
                    children: [
                      for (final (two, name) in [
                        (false, S.pagesOne),
                        (true, S.pagesTwo),
                      ])
                        SheetPill(
                          selected: s.twoPages == two,
                          onTap: () =>
                              _change((s) => s.copyWith(twoPages: two)),
                          child: Text(name),
                        ),
                    ],
                  ),
                ),
              if (own)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    S.layoutBookOnlyChanged,
                    style: TextStyle(fontSize: 11.5, color: p.inkFaint),
                  ),
                ),
              Row(
                children: [
                  if (own) ...[
                    TextButton(
                      onPressed: () => unawaited(
                        ref
                            .read(bookSettingsProvider(widget.bookId).notifier)
                            .reset(),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: p.inkSoft,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(S.layoutFollowSettings),
                    ),
                    TextButton(
                      onPressed: () => unawaited(_applyToAll()),
                      style: TextButton.styleFrom(
                        foregroundColor: p.accent,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(S.layoutApplyAll),
                    ),
                    const Spacer(),
                  ] else
                    Expanded(
                      child: Text(
                        S.layoutBookOnly,
                        maxLines: 2,
                        style: TextStyle(fontSize: 11.5, color: p.inkFaint),
                      ),
                    ),
                  TextButton(
                    onPressed: () => unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SettingsPage(
                            bookId: widget.bookId,
                            open: {S.catLayout},
                          ),
                        ),
                      ),
                    ),
                    style: TextButton.styleFrom(foregroundColor: p.inkSoft),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(S.moreSettings),
                        const Icon(Icons.chevron_right_rounded, size: 18),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SizeButton extends StatelessWidget {
  const _SizeButton({
    required this.small,
    required this.onTap,
    required this.tooltip,
  });

  final bool small;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    visualDensity: VisualDensity.compact,
    icon: Text(
      'A',
      style: TextStyle(
        fontFamily: context.titleFont,
        fontSize: small ? 14 : 20,
        color: context.palette.ink,
      ),
    ),
  );
}

/// 背景主题的小圆（阅读设置、PDF 设置共用）
class ReaderThemeSwatch extends StatelessWidget {
  const ReaderThemeSwatch({
    super.key,
    required this.theme,
    required this.selected,
    required this.onTap,
  });

  final ReaderTheme theme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      label: themeName(theme),
      child: Tooltip(
        message: themeName(theme),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? p.accent : Colors.transparent,
                width: 1.5,
              ),
            ),
            padding: const EdgeInsets.all(3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.background,
                shape: BoxShape.circle,
                border: Border.all(color: p.hairline, width: hairlineWidth),
                // 背景图：小圆里放一小块（按显示大小解码，不占内存）
                image: switch (theme.textureAsset) {
                  final asset? => DecorationImage(
                    image: ResizeImage(AssetImage(asset), width: 96),
                    fit: BoxFit.cover,
                  ),
                  null => null,
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String themeName(ReaderTheme t) => switch (t) {
  ReaderTheme.white => S.themeWhite,
  ReaderTheme.yellow => S.themeYellow,
  ReaderTheme.green => S.themeGreen,
  ReaderTheme.night => S.themeNight,
  ReaderTheme.black => S.themeBlack,
  ReaderTheme.rice => S.themeRice,
  ReaderTheme.ivory => S.themeIvory,
  ReaderTheme.aged => S.themeAged,
  ReaderTheme.watercolor => S.themeWatercolor,
  ReaderTheme.moon => S.themeMoon,
  ReaderTheme.inkwash => S.themeInkwash,
  ReaderTheme.linen => S.themeLinen,
  ReaderTheme.pea => S.themePea,
  ReaderTheme.mist => S.themeMist,
  ReaderTheme.graphite => S.themeGraphite,
  ReaderTheme.ebony => S.themeEbony,
  ReaderTheme.walnut => S.themeWalnut,
  ReaderTheme.dusk => S.themeDusk,
  ReaderTheme.teal => S.themeTeal,
  ReaderTheme.midnight => S.themeMidnight,
};

/// 字体：系统 + 可下载的；没下载的点了先问要不要下载，下载时显示进度，下好自动用上。
/// [latin]：英文字体那一排（第一个是"跟随正文"）。
class _FontChips extends ConsumerWidget {
  const _FontChips({
    required this.current,
    required this.onPick,
    this.latin = false,
    this.trailing,
  });

  final String? current;
  final ValueChanged<String?> onPick;
  final bool latin;

  /// 排在最后的（英文字号）
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(fontStoreProvider);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetPill(
            selected: current == null || readerFontOf(current) == null,
            onTap: () => onPick(null),
            child: Text(latin ? S.latinFollowShort : S.fontSystemFull),
          ),
          for (final f
              in latin
                  ? quickLatinFonts(store, current)
                  : quickFonts(store, current))
            SheetPill(
              selected: current == f.id,
              onTap: () => unawaited(_pick(context, store, f)),
              child: _FontLabel(font: f, store: store),
            ),
          // 其余的字体到"正文字体"页里按分类挑
          SheetPill(
            selected: false,
            onTap: () => unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      FontsPage(initialGroup: latin ? FontGroup.latin : null),
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(S.fontMore),
                const SizedBox(width: 2),
                const Icon(Icons.chevron_right_rounded, size: 14),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Future<void> _pick(
    BuildContext context,
    FontStore store,
    ReaderFont f,
  ) async {
    final st = store.status(f);
    if (st.stage == FontStage.ready) {
      onPick(f.id);
      return;
    }
    if (st.busy) return;
    final ok = await confirmFontDownload(context, f);
    if (!ok) return;
    if (await store.install(f)) onPick(f.id);
  }
}

/// 英文字号微调：− 100% ＋
class _LatinSize extends StatelessWidget {
  const _LatinSize({required this.percent, required this.onStep});

  final int percent;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget step(int d) => SheetPill(
      selected: false,
      padding: 8,
      margin: EdgeInsets.zero,
      tooltip: '${S.setLatinSize} ${d < 0 ? '−' : '+'}',
      onTap: () => onStep(d),
      child: Icon(
        d < 0 ? Icons.remove_rounded : Icons.add_rounded,
        size: 16,
        color: p.inkSoft,
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: hairlineWidth * 2,
          height: 18,
          margin: const EdgeInsets.only(right: 4),
          color: p.hairline,
        ),
        step(-1),
        Semantics(
          label: S.setLatinSize,
          child: Text(
            S.latinSizeValue(percent),
            style: TextStyle(
              fontSize: 13,
              color: p.inkSoft,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        step(1),
      ],
    );
  }
}

class _FontLabel extends StatelessWidget {
  const _FontLabel({required this.font, required this.store});

  final ReaderFont font;
  final FontStore store;

  @override
  Widget build(BuildContext context) {
    final st = store.status(font);
    final text = Text(
      builtinLabel(font.name),
      style: TextStyle(fontFamily: store.isLoaded(font) ? font.family : null),
    );
    if (st.busy) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          text,
          const SizedBox(width: 6),
          SizedBox.square(
            dimension: 12,
            child: CircularProgressIndicator(
              strokeWidth: 1.5,
              value: st.stage == FontStage.downloading ? st.progress : null,
            ),
          ),
        ],
      );
    }
    if (st.stage != FontStage.ready) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          text,
          const SizedBox(width: 3),
          Icon(
            Icons.arrow_downward_rounded,
            size: 12,
            color: context.palette.inkFaint,
          ),
        ],
      );
    }
    return text;
  }
}
