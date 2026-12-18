import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path_lib;

import '../../app/app_info.dart';
import '../../app/builtin_labels.dart';
import '../../app/category_card.dart';
import '../../app/format.dart';
import '../../app/logo.dart';
import '../../app/pills.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../platform/import_channel.dart';
import '../../platform/reader_platform.dart';
import '../../platform/share_channel.dart';
import '../ai/ai_config.dart';
import '../ai/ai_entries.dart' show AiMark, openShelfAi;
import '../ai/ai_settings_page.dart';
import '../bookshelf/booklists_page.dart' show BooklistsPage;
import '../bookshelf/cover_sheet.dart' show CoverStyleRow;
import '../bookshelf/library.dart' show booklistsProvider;
import '../bookshelf/shelf_prefs.dart';
import '../purify/purify_rules_page.dart';
import '../reader/reader_settings_sheet.dart' show themeName;
import '../stats/reading_stats.dart';
import '../stats/stats_page.dart';
import '../sync/cloud_sync_controller.dart';
import '../sync/cloud_sync_page.dart';
import '../tablet/side_panel.dart' show splitMinWidth;
import '../tablet/tablet_settings.dart';
import '../update/update_checker.dart';
import '../update/update_ui.dart';
import 'app_color_mode.dart';
import 'app_font.dart';
import 'app_language.dart';
import 'data_storage/data_storage_page.dart';
import 'faq_page.dart';
import 'my_profile.dart';
import 'reader_fonts.dart';
import 'reader_settings.dart';
import 'system_weight.dart';

// "我的"页面和设置页：设置按类折叠，阅读时的快捷面板只放常调的几项。

/// 分组标题：小字、字距拉开、淡色
class SettingsHeader extends StatelessWidget {
  const SettingsHeader(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 6),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        letterSpacing: 0.3,
        color: context.palette.inkFaint,
      ),
    ),
  );
}

/// 加减一档的一行（行距、段距、页边距）
class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final String value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget btn(IconData icon, VoidCallback onTap, String tip) => IconButton(
      tooltip: tip,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, size: 18, color: p.inkSoft),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 12, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodyLarge),
          ),
          btn(Icons.remove_rounded, onMinus, '$label −'),
          SizedBox(
            width: 44,
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: p.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          btn(Icons.add_rounded, onPlus, '$label +'),
        ],
      ),
    );
  }
}

/// 一行选项：标题 + 右边的一组小块
class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final labelStyle = Theme.of(context).textTheme.bodyLarge;
    Widget pill(T v, String name) => Semantics(
      button: true,
      selected: v == value,
      child: GestureDetector(
        onTap: () => onChanged(v),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: v == value ? p.accentWash : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: v == value ? p.accentSoft : p.hairline,
              width: v == value ? 1 : hairlineWidth * 1.5,
            ),
          ),
          child: Text(
            name,
            style: TextStyle(
              fontSize: 13,
              color: v == value ? p.accent : p.inkSoft,
              fontWeight: v == value ? AppWeights.semibold : AppWeights.regular,
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: LayoutBuilder(
        builder: (context, c) {
          // 名字和选项放得下一行就一行；放不下（比如英文界面选项多）时选项换到下一行
          double width(String t, TextStyle? st) => (TextPainter(
            text: TextSpan(text: t, style: st),
            textDirection: TextDirection.ltr,
            textScaler: MediaQuery.textScalerOf(context),
          )..layout()).width;
          final pills = options.fold<double>(
            0,
            (a, o) => a + width(o.$2, const TextStyle(fontSize: 13)) + 28,
          );
          final oneLine = width(label, labelStyle) + 12 + pills <= c.maxWidth;
          final row = [for (final (v, name) in options) pill(v, name)];
          if (oneLine) {
            return Row(
              children: [
                Expanded(child: Text(label, style: labelStyle)),
                for (final w in row)
                  Padding(padding: const EdgeInsets.only(left: 6), child: w),
              ],
            );
          }
          return SizedBox(
            width: c.maxWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: labelStyle),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: row),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 设置的一类（设置页里默认折叠，点开再改）
/// AI 助手这一类的图标位置画"Ai"标志（[AiMark]），不用这个图标；只拿它认出是哪一类
const aiCategoryIcon = Icons.smart_toy_outlined;

typedef SettingsCategory = ({
  String title,
  IconData icon,
  String summary,
  List<Widget> children,
});

/// 全部设置，按类分好（"我的 → 设置"和阅读页的"更多设置"共用）。
List<SettingsCategory> settingsCategories(
  BuildContext context,
  WidgetRef ref,
  ReaderSettings s, {
  String? bookId,
}) {
  void change(ReaderSettings Function(ReaderSettings) edit) =>
      unawaited(ref.read(readerSettingsProvider.notifier).change(edit));
  Widget toggle(
    String title,
    bool value,
    ReaderSettings Function(ReaderSettings, bool) edit, {
    String? subtitle,
  }) => SwitchListTile(
    title: Text(title),
    // 说明文字：和其他说明一样小一号、灰色
    subtitle: subtitle == null ? null : _HintText(subtitle, padding: false),
    value: value,
    onChanged: (v) => change((s) => edit(s, v)),
  );

  return [
    (
      title: S.catVisual,
      icon: Icons.palette_outlined,
      summary: S.catVisualSummary,
      children: [
        _ChoiceRow<AppLanguage?>(
          label: S.setLanguage,
          value: ref.watch(appLanguageChoiceProvider),
          options: [
            (null, S.setLanguageSystem),
            for (final e in AppLanguageController.names.entries)
              (e.key, e.value),
          ],
          onChanged: (v) =>
              unawaited(ref.read(appLanguageProvider.notifier).set(v)),
        ),
        const _AppFontRow(),
        // 界面字重三档
        _ChoiceRow<int>(
          label: S.setUiWeight,
          value: ref.watch(uiWeightProvider),
          options: [for (var i = 0; i < 3; i++) (i, S.fontWeightNames[i])],
          onChanged: (v) =>
              unawaited(ref.read(uiWeightProvider.notifier).set(v)),
        ),
        // 颜色模式：白天 / 夜晚 / 跟随系统
        _ChoiceRow<AppColorMode>(
          label: S.setColorMode,
          value: ref.watch(appColorModeProvider),
          options: [
            for (final m in AppColorMode.values) (m, S.colorModeNames[m.index]),
          ],
          onChanged: (v) =>
              unawaited(ref.read(appColorModeProvider.notifier).set(v)),
        ),
        if (ref.watch(appColorModeProvider) != AppColorMode.light)
          _ChoiceRow<ReaderTheme>(
            label: S.setDarkTheme,
            value: s.darkTheme,
            options: [
              (ReaderTheme.night, S.themeNight),
              (ReaderTheme.black, S.themeBlack),
              // 在阅读页里夜晚时选过别的背景：也列出来，看得到现在用的是哪个
              if (s.darkTheme != ReaderTheme.night &&
                  s.darkTheme != ReaderTheme.black)
                (s.darkTheme, themeName(s.darkTheme)),
            ],
            onChanged: (v) => change((s) => s.copyWith(darkTheme: v)),
          ),
        toggle(
          S.setImmersive,
          s.immersive,
          (s, v) => s.copyWith(immersive: v),
          subtitle: S.setImmersiveHint,
        ),
        toggle(
          S.setClockBattery,
          s.clockBattery,
          (s, v) => s.copyWith(clockBattery: v),
        ),
      ],
    ),
    (
      title: S.catLayout,
      icon: Icons.format_line_spacing_rounded,
      summary: S.catLayoutSummary,
      children: [
        // 设置里改的排版对全部书籍生效（在书里单独调过的书以书里的为准）
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Text(
            S.layoutAllBooks,
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: context.palette.inkFaint,
            ),
          ),
        ),
        _StepRow(
          label: S.setFontSize,
          value: s.fontSize.toStringAsFixed(0),
          onMinus: () => change(
            (s) => s.copyWith(
              fontSize: s.fontSize - ReaderSettings.fontSizes.step,
            ),
          ),
          onPlus: () => change(
            (s) => s.copyWith(
              fontSize: s.fontSize + ReaderSettings.fontSizes.step,
            ),
          ),
        ),
        // 字重紧跟在字号下面
        _ChoiceRow<int>(
          label: S.setFontWeight,
          value: s.fontWeight,
          options: [
            for (final (i, w) in ReaderSettings.fontWeights.indexed)
              (w, S.fontWeightNames[i]),
          ],
          onChanged: (v) => change((s) => s.copyWith(fontWeight: v)),
        ),
        ListTile(
          title: Text(S.fontsTitle),
          subtitle: Text(readerFontOf(s.fontId)?.name ?? S.fontSystemFull),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => unawaited(
            Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const FontsPage())),
          ),
        ),
        // 英文字体和中文字体分开选；英文字号按中文字号的百分比微调
        ListTile(
          title: Text(S.setLatinFont),
          subtitle: Text(readerFontOf(s.latinFontId)?.name ?? S.latinFollow),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => unawaited(
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const FontsPage(initialGroup: FontGroup.latin),
              ),
            ),
          ),
        ),
        _StepRow(
          label: S.setLatinSize,
          value: S.latinSizeValue(s.latinSize),
          onMinus: () => change(
            (s) => s.copyWith(
              latinSize: s.latinSize - ReaderSettings.latinSizes.step,
            ),
          ),
          onPlus: () => change(
            (s) => s.copyWith(
              latinSize: s.latinSize + ReaderSettings.latinSizes.step,
            ),
          ),
        ),
        _StepRow(
          label: S.setLineHeight,
          value: s.lineHeight.toStringAsFixed(1),
          onMinus: () => change(
            (s) => s.copyWith(
              lineHeight: s.lineHeight - ReaderSettings.lineHeights.step,
            ),
          ),
          onPlus: () => change(
            (s) => s.copyWith(
              lineHeight: s.lineHeight + ReaderSettings.lineHeights.step,
            ),
          ),
        ),
        _StepRow(
          label: S.setParagraphSpacing,
          value: s.paragraphSpacing.toStringAsFixed(2),
          onMinus: () => change(
            (s) => s.copyWith(
              paragraphSpacing:
                  s.paragraphSpacing - ReaderSettings.paragraphSpacings.step,
            ),
          ),
          onPlus: () => change(
            (s) => s.copyWith(
              paragraphSpacing:
                  s.paragraphSpacing + ReaderSettings.paragraphSpacings.step,
            ),
          ),
        ),
        _StepRow(
          label: S.setMargin,
          value: s.margin.toStringAsFixed(0),
          onMinus: () => change(
            (s) => s.copyWith(margin: s.margin - ReaderSettings.margins.step),
          ),
          onPlus: () => change(
            (s) => s.copyWith(margin: s.margin + ReaderSettings.margins.step),
          ),
        ),
        _ChoiceRow<double>(
          label: S.setLetterSpacing,
          value: s.letterSpacing,
          options: [
            for (final (i, v) in ReaderSettings.letterSpacings.indexed)
              (v, S.letterSpacingNames[i]),
          ],
          onChanged: (v) => change((s) => s.copyWith(letterSpacing: v)),
        ),
        toggle(S.setIndent, s.indent, (s, v) => s.copyWith(indent: v)),
        toggle(S.setJustify, s.justify, (s, v) => s.copyWith(justify: v)),
        _ChoiceRow<bool>(
          label: S.setEpubStyle,
          value: s.epubBookStyle,
          options: [(false, S.epubUnifiedShort), (true, S.epubBookShort)],
          onChanged: (v) => change((s) => s.copyWith(epubBookStyle: v)),
        ),
        // 横排 / 竖排：换成竖排时阅读方向跟着换成从右往左（还可以再改回来）
        _ChoiceRow<bool>(
          label: S.setWriting,
          value: s.vertical,
          options: [(false, S.writingHorizontal), (true, S.writingVertical)],
          onChanged: (v) {
            if (v && s.turnMode == PageTurnMode.scroll) {
              unawaited(showToast(context, S.verticalNoScroll));
            }
            change((s) => s.copyWith(vertical: v, rtl: v));
          },
        ),
        _ChoiceRow<bool>(
          label: S.setDirection,
          value: s.rtl,
          options: [(false, S.directionLtr), (true, S.directionRtl)],
          onChanged: (v) => change((s) => s.copyWith(rtl: v)),
        ),
      ],
    ),
    (
      title: S.catControl,
      icon: Icons.touch_app_outlined,
      summary: S.catControlSummary,
      children: [
        _ChoiceRow<PageTurnMode>(
          label: S.setTurnMode,
          // 竖排时不能上下滚动
          value: s.effectiveTurnMode,
          options: [
            (PageTurnMode.slide, S.turnSlide),
            (PageTurnMode.cover, S.turnCover),
            (PageTurnMode.curl, S.turnCurl),
            if (!s.vertical) (PageTurnMode.scroll, S.turnScrollShort),
          ],
          onChanged: (v) => change((s) => s.copyWith(turnMode: v)),
        ),
        if (isTabletLayout(context))
          toggle(
            S.setTwoPages,
            s.twoPages,
            (s, v) => s.copyWith(twoPages: v),
            subtitle: S.setTwoPagesHint,
          ),
        if (ReaderPlatform.supported)
          toggle(
            S.setVolumeKeys,
            s.volumeKeys,
            (s, v) => s.copyWith(volumeKeys: v),
            subtitle: S.setVolumeKeysHint,
          ),
        toggle(
          S.setKeepScreenOn,
          s.keepScreenOn,
          (s, v) => s.copyWith(keepScreenOn: v),
        ),
        // 阅读时选文字的方式：默认点右下角的小笔，也可以改成长按点选、长按拖选
        _ChoiceRow<SelectMode>(
          label: S.setSelectMode,
          value: s.selectMode,
          options: [
            (SelectMode.tap, S.selectModeTap),
            (SelectMode.longPress, S.selectModeLongPress),
            (SelectMode.drag, S.selectModeDrag),
          ],
          onChanged: (v) => change((s) => s.copyWith(selectMode: v)),
        ),
        // 左对齐，和其他说明一样的字
        _HintText(switch (s.selectMode) {
          SelectMode.tap => S.setSelectModeTapHint,
          SelectMode.longPress => S.setSelectModeLongPressHint,
          SelectMode.drag => S.setSelectModeDragHint,
        }),
        if (s.selectMode == SelectMode.tap)
          toggle(
            S.setNoteBall,
            s.noteBall,
            (s, v) => s.copyWith(noteBall: v),
            subtitle: S.setNoteBallHint,
          ),
      ],
    ),
    (
      title: S.catShelf,
      icon: Icons.shelves,
      summary: S.catShelfSummary,
      children: const [_ShelfPrefsRows()],
    ),
    // 平板布局只在平板上有（手机上没有侧栏，这些设置用不上）
    if (isTabletLayout(context))
      (
        title: S.catTablet,
        icon: Icons.tablet_mac_outlined,
        summary: S.catTabletSummary,
        children: const [TabletSettingsRows()],
      ),
    (
      title: S.catPurify,
      icon: Icons.cleaning_services_outlined,
      summary: S.catPurifySummary,
      children: [
        toggle(
          S.purifyEnabled,
          s.purify,
          (s, v) => s.copyWith(purify: v),
          subtitle: S.setPurifyHint,
        ),
        if (s.purify)
          _ChoiceRow<bool>(
            label: S.setPurifyMarker,
            value: s.purifyMarker,
            options: [
              (true, S.purifyMarkerShowShort),
              (false, S.purifyMarkerHide),
            ],
            onChanged: (v) => change((s) => s.copyWith(purifyMarker: v)),
          ),
        ListTile(
          title: Text(S.purifyRules),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => unawaited(
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PurifyRulesPage(bookId: bookId),
              ),
            ),
          ),
        ),
      ],
    ),
    (
      title: S.aiTitle,
      icon: aiCategoryIcon,
      summary: S.aiSettingsHint,
      children: const [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: AiSettingsBody(),
        ),
      ],
    ),
  ];
}

/// 设置页：每一类默认折叠，点开再改。从阅读页"更多设置"进来时带着 [bookId]（净化规则页显示这本书的规则），
/// 并默认展开 [open] 那几类。
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.bookId, this.open = const {}});

  final String? bookId;
  final Set<String> open;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  /// 展开的类（按第几类记：换界面语言时类名变了，展开的还是那几类）
  Set<int>? _open;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(readerSettingsProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(S.settingsTitle)),
      body: s == null
          ? const SizedBox.shrink()
          : Builder(
              builder: (context) {
                final cats = settingsCategories(
                  context,
                  ref,
                  s,
                  bookId: widget.bookId,
                );
                final open = _open ??= {
                  for (final (i, c) in cats.indexed)
                    if (widget.open.contains(c.title)) i,
                };
                return ListView(
                  padding: tabletListPadding(
                    context,
                    const EdgeInsets.fromLTRB(0, 4, 0, 32),
                  ),
                  children: [
                    for (final (i, c) in cats.indexed)
                      CategoryCard(
                        title: c.title,
                        icon: c.icon,
                        mark: c.icon == aiCategoryIcon
                            ? AiMark(color: context.palette.ink, fontSize: 17)
                            : null,
                        summary: c.summary,
                        open: open.contains(i),
                        onToggle: () => setState(() {
                          if (!open.remove(i)) open.add(i);
                        }),
                        children: c.children,
                      ),
                  ],
                );
              },
            ),
    );
  }
}

/// 书架：在读区显示哪些书（本次 / 今日 / 本周）、封面视图每排的高度
class _ShelfPrefsRows extends ConsumerWidget {
  const _ShelfPrefsRows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(shelfPrefsProvider);
    final ctl = ref.read(shelfPrefsProvider.notifier);
    final p = context.palette;
    Widget hint(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: Text(t, style: TextStyle(fontSize: 12, color: p.inkFaint)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ChoiceRow<ReadingScope>(
          label: S.setReadingScope,
          value: prefs.scope,
          options: [
            for (final v in ReadingScope.values)
              (v, S.readingScopeNames[v.index]),
          ],
          onChanged: (v) => unawaited(ctl.set(prefs.copyWith(scope: v))),
        ),
        hint(S.setReadingScopeHint),
        _ChoiceRow<ReadingStyle>(
          label: S.setReadingStyle,
          value: prefs.style,
          options: [
            for (final v in ReadingStyle.values)
              (v, S.readingStyleNames[v.index]),
          ],
          onChanged: (v) => unawaited(ctl.set(prefs.copyWith(style: v))),
        ),
        hint(S.setReadingStyleHint),
        const CoverStyleRow(),
        hint(S.setCoverStyleHint),
        _ChoiceRow<GridRow>(
          label: S.setGridRow,
          value: prefs.gridRow,
          options: [
            for (final v in GridRow.values) (v, S.gridRowNames[v.index]),
          ],
          onChanged: (v) => unawaited(ctl.set(prefs.copyWith(gridRow: v))),
        ),
        hint(S.setGridRowHint),
      ],
    );
  }
}

/// 界面字体：系统 / 下载过的正文字体（没下载的先问要不要下载）
class _AppFontRow extends ConsumerWidget {
  const _AppFontRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(appFontProvider);
    final ctl = ref.read(appFontProvider.notifier);
    final store = ref.watch(fontStoreProvider);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final current = ctl.id;
        Future<void> pick(ReaderFont? f) async {
          if (f == null) return ctl.set(null);
          if (!store.isReady(f)) {
            if (!await confirmFontDownload(context, f)) return;
            if (!await store.install(f)) return;
          }
          await ctl.set(f.id);
        }

        final busy = readerFonts.where((f) => store.status(f).busy).firstOrNull;
        // 占满整行：不然这一块只有选项那么宽，在分类卡片里被居中，看起来比别的行靠后
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(S.appFont, style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SelectPill(
                      label: S.fontSystemFull,
                      selected: current == null,
                      onTap: () => unawaited(pick(null)),
                    ),
                    for (final f in quickFonts(store, current))
                      SelectPill(
                        label: store.isReady(f)
                            ? builtinLabel(f.name)
                            : '${builtinLabel(f.name)} ${formatBytes(f.totalBytes)}',
                        selected: current == f.id,
                        onTap: busy != null ? null : () => unawaited(pick(f)),
                      ),
                  ],
                ),
                if (busy != null) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: store.status(busy).stage == FontStage.downloading
                        ? store.status(busy).progress
                        : null,
                    minHeight: 2,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 下载字体前问一下（几 MB 到二十几 MB）。
Future<bool> confirmFontDownload(BuildContext context, ReaderFont f) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.fontDownloadTitle(builtinLabel(f.name))),
        content: Text(
          S.fontDownloadBody(formatBytes(f.totalBytes), builtinLabel(f.style)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.fontDownload),
          ),
        ],
      ),
    ) ==
    true;

/// 正文字体：每种字体的名字（用它自己的样子写）、大小；下载、使用、删除。
/// 顶上按宋体、楷体、黑体、其他、英文、我的（自己添加的）分类看。
/// 英文字体和中文字体分开选："全部"里只有中文字体，英文字体在"英文"一类里。
class FontsPage extends ConsumerStatefulWidget {
  const FontsPage({super.key, this.initialGroup});

  /// 打开时看哪一类（null = 全部）
  final FontGroup? initialGroup;

  @override
  ConsumerState<FontsPage> createState() => _FontsPageState();
}

class _FontsPageState extends ConsumerState<FontsPage> {
  /// 看哪一类（null = 全部）
  late FontGroup? _group = widget.initialGroup;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(readerSettingsProvider).value;
    final store = ref.watch(fontStoreProvider);
    final p = context.palette;
    void use(String? id) => unawaited(
      ref
          .read(readerSettingsProvider.notifier)
          .change(
            (s) => id == null
                ? s.copyWith(clearFont: true)
                : s.copyWith(fontId: id),
          ),
    );
    void useLatin(String? id) => unawaited(
      ref
          .read(readerSettingsProvider.notifier)
          .change(
            (s) => id == null
                ? s.copyWith(clearLatinFont: true)
                : s.copyWith(latinFontId: id),
          ),
    );
    final latinGroup = _group == FontGroup.latin;
    final shown = [
      for (final f in latinGroup ? latinFonts : allFonts)
        if (_group == null || f.group == _group) f,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(S.fontsTitle)),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          // 已经下载的先加载进来，样张才能用那种字体显示
          for (final f in shown) {
            if (store.isReady(f) && !store.isLoaded(f)) {
              unawaited(store.ensureLoaded(f));
            }
          }
          final current = readerFontOf(s?.fontId)?.id;
          final currentLatin = readerFontOf(s?.latinFontId)?.id;
          Widget card({
            required String name,
            required String meta,
            String? family,
            String? nameImage,
            required bool selected,
            required Widget action,
            Widget? progress,
          }) => Container(
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? p.accentSoft : p.hairline,
                width: selected ? 1.2 : hairlineWidth * 1.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 没下载的字体：用预先画好的名字小图显示样子
                          if (family == null && nameImage != null)
                            Image.asset(
                              nameImage,
                              height: 22,
                              color: p.ink,
                              colorBlendMode: BlendMode.srcIn,
                              filterQuality: FilterQuality.medium,
                              semanticLabel: name,
                              errorBuilder: (_, _, _) => _nameText(name, p),
                            )
                          else
                            _nameText(name, p, family: family),
                          const SizedBox(height: 4),
                          Text(
                            meta,
                            style: TextStyle(fontSize: 11.5, color: p.inkFaint),
                          ),
                        ],
                      ),
                    ),
                    action,
                  ],
                ),
                ?progress,
              ],
            ),
          );

          return ListView(
            padding: const EdgeInsets.only(top: 8, bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Text(
                  latinGroup ? S.latinFontsIntro : S.fontsIntro,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: p.inkSoft,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (i, name) in S.fontGroupNames.indexed)
                      // "我的"：没添加过字体时不显示这一类（在下面"添加字体"里加）
                      if (i == 0 ||
                          FontGroup.values[i - 1] != FontGroup.mine ||
                          userFonts.isNotEmpty)
                        SelectPill(
                          label: name,
                          selected:
                              (i == 0 ? null : FontGroup.values[i - 1]) ==
                              _group,
                          onTap: () => setState(
                            () => _group = i == 0
                                ? null
                                : FontGroup.values[i - 1],
                          ),
                        ),
                  ],
                ),
              ),
              if (_group == null)
                card(
                  name: S.fontSystemFull,
                  meta: S.fontSystemMeta,
                  selected: current == null,
                  action: current == null
                      ? _InUse()
                      : TextButton(
                          onPressed: () => use(null),
                          child: Text(S.fontUse),
                        ),
                ),
              if (latinGroup)
                card(
                  name: S.latinFollow,
                  meta: S.latinFollowMeta,
                  selected: currentLatin == null,
                  action: currentLatin == null
                      ? _InUse()
                      : TextButton(
                          onPressed: () => useLatin(null),
                          child: Text(S.fontUse),
                        ),
                ),
              for (final f in shown)
                () {
                  final st = store.status(f);
                  final ready = st.stage == FontStage.ready;
                  final selected = f.latin
                      ? currentLatin == f.id
                      : current == f.id;
                  final pick = f.latin ? useLatin : use;
                  final Widget action;
                  if (st.busy) {
                    action = TextButton(
                      onPressed: () => store.cancel(f),
                      child: Text(S.cancel),
                    );
                  } else if (!ready) {
                    action = TextButton(
                      onPressed: () async {
                        if (await store.install(f)) pick(f.id);
                      },
                      child: Text(
                        S.fontDownloadSize(formatBytes(f.totalBytes)),
                      ),
                    );
                  } else if (selected) {
                    action = _InUse();
                  } else {
                    action = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: S.fontDelete,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 20,
                            color: p.inkFaint,
                          ),
                          onPressed: () => unawaited(store.remove(f)),
                        ),
                        TextButton(
                          onPressed: () => pick(f.id),
                          child: Text(S.fontUse),
                        ),
                      ],
                    );
                  }
                  return card(
                    name: builtinLabel(f.name),
                    meta: [
                      if (f.style.isNotEmpty) builtinLabel(f.style),
                      formatBytes(f.totalBytes),
                      S.fontLicenseOf(f.license),
                    ].join(' · '),
                    family: store.isLoaded(f) ? f.family : null,
                    nameImage: f.user ? null : 'assets/fonts/names/${f.id}.png',
                    selected: selected,
                    action: action,
                    progress: st.busy || st.stage == FontStage.failed
                        ? Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: st.stage == FontStage.failed
                                ? Text(
                                    st.error ?? '',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error,
                                    ),
                                  )
                                : LinearProgressIndicator(
                                    value: st.stage == FontStage.downloading
                                        ? st.progress
                                        : null,
                                    minHeight: 2,
                                  ),
                          )
                        : null,
                  );
                }(),
              if (_group == null || _group == FontGroup.mine)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: OutlinedButton.icon(
                    onPressed: _adding ? null : () => unawaited(_addFont()),
                    icon: _adding
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_rounded, size: 18),
                    label: Text(S.fontAdd),
                  ),
                ),
              if (_group == null || _group == FontGroup.mine)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: Text(
                    S.fontAddHint,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.5,
                      color: p.inkFaint,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 正在复制、检查用户选的字体文件
  var _adding = false;

  /// 添加字体：选一个 TTF / OTF 文件，复制进来，加好后直接用上
  Future<void> _addFont() async {
    final toast = Toaster.of(context);
    if (!ImportChannel.supported) {
      unawaited(toast.show(S.fontAddUnsupported));
      return;
    }
    final uri = await ImportChannel.pickFont();
    if (uri == null || !mounted) return;
    final store = ref.read(fontStoreProvider);
    setState(() => _adding = true);
    final tmp = File(
      path_lib.join(
        Directory.systemTemp.path,
        'dabei_font_${DateTime.now().millisecondsSinceEpoch}',
      ),
    );
    try {
      final src = await ImportChannel.open(uri);
      if (src.size > FontStore.maxUserFontBytes) {
        throw const FontFileError.tooLarge();
      }
      await src.copyTo(tmp.path);
      final f = await store.addUserFont(tmp.path, fallbackName: src.name);
      await ref
          .read(readerSettingsProvider.notifier)
          .change((s) => s.copyWith(fontId: f.id));
      unawaited(toast.show(S.fontAdded(f.name)));
    } on FontFileError catch (e) {
      unawaited(toast.show(e.tooLarge ? S.fontAddTooLarge : S.fontAddNotFont));
    } catch (_) {
      unawaited(toast.show(S.fontAddNotFont));
    } finally {
      if (tmp.existsSync()) unawaited(tmp.delete());
      ImportChannel.discardPicked(uri);
      if (mounted) setState(() => _adding = false);
    }
  }
}

Widget _nameText(String name, Palette p, {String? family}) => Text(
  name,
  style: TextStyle(
    fontSize: 16,
    fontWeight: AppWeights.semibold,
    color: p.ink,
    fontFamily: family,
  ),
);

class _InUse extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check_rounded, size: 16, color: context.palette.accent),
        const SizedBox(width: 4),
        Text(
          S.fontInUse,
          style: TextStyle(fontSize: 13, color: context.palette.accent),
        ),
      ],
    ),
  );
}

/// "我的"：账号（登录、同步）、书单、阅读统计、设置、版本。
class MePage extends ConsumerStatefulWidget {
  const MePage({super.key});

  @override
  ConsumerState<MePage> createState() => _MePageState();
}

/// "我的"里能在右边一栏打开的几项（平板横屏分栏时）
enum _MePane { booklists, stats, settings, sync, data, faq }

class _MePageState extends ConsumerState<MePage> {
  /// 平板横屏分栏时右边一栏显示的那一项
  var _pane = _MePane.booklists;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      // 平板横屏：中间一栏是"我的"这几项，右边一栏是点开的那一项
      if (!isTabletLayout(context) || c.maxWidth < splitMinWidth) {
        return _list(split: false);
      }
      final page = switch (_pane) {
        _MePane.booklists => const BooklistsPage(),
        _MePane.stats => const StatsPage(),
        _MePane.settings => const SettingsPage(),
        _MePane.sync => const CloudSyncPage(),
        _MePane.data => const DataStoragePage(),
        _MePane.faq => const FaqPage(),
      };
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: _listWidth, child: _list(split: true)),
          Container(width: hairlineWidth, color: context.palette.hairline),
          // 右边一栏自己带 Navigator：里面再打开的页面（AI 设置等）也在这一栏里
          Expanded(
            child: ColumnSize(
              child: HeroControllerScope.none(
                child: Navigator(
                  key: ValueKey(_pane),
                  pages: [
                    MaterialPage<void>(key: ValueKey(_pane), child: page),
                  ],
                  onDidRemovePage: (_) {},
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  /// 分栏时中间一栏多宽（头像卡片要放得下）
  static const _listWidth = 320.0;

  Widget _list({required bool split}) {
    final lists = ref.watch(booklistsProvider).value;
    final stats = ref.watch(readingSummaryProvider).value;
    final update = ref.watch(updateControllerProvider);
    final cloud = ref.watch(cloudSyncProvider);
    // 书库、书架、笔记页的 AI 小按钮关掉了：这里放一个入口
    final aiHere = !ref.watch(aiSettingsProvider.select((s) => s.showFab));
    // 分栏时在右边一栏打开，平时整页打开
    VoidCallback go(_MePane pane, String route) => split
        ? () => setState(() => _pane = pane)
        : () => unawaited(context.push(route));
    bool on(_MePane pane) => split && _pane == pane;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: split
              ? const EdgeInsets.only(bottom: 32)
              : tabletListPadding(context, const EdgeInsets.only(bottom: 32)),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
              child: Row(
                children: [
                  const LogoMark(size: 44),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      S.appName,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // 我的形象：只在本机的头像、昵称、签名（不需要账号）
            const ProfileCard(),
            const SizedBox(height: 14),
            _MeGroup(
              children: [
                _MeRow(
                  icon: Icons.collections_bookmark_outlined,
                  title: S.meBooklists,
                  value: lists == null ? '' : S.meBooklistCount(lists.length),
                  selected: on(_MePane.booklists),
                  onTap: go(_MePane.booklists, AppRoutes.booklists),
                ),
                _MeRow(
                  icon: Icons.insights_outlined,
                  title: S.meStats,
                  value: stats == null
                      ? ''
                      : S.meStatsToday(formatReadingTime(stats.todayMs)),
                  selected: on(_MePane.stats),
                  onTap: go(_MePane.stats, AppRoutes.stats),
                ),
                if (aiHere)
                  _MeRow(
                    icon: Icons.forum_outlined,
                    mark: AiMark(color: context.palette.ink, fontSize: 16),
                    title: S.aiShelfTitle,
                    value: '',
                    onTap: () => unawaited(openShelfAi(context, ref)),
                  ),
                _MeRow(
                  icon: Icons.tune_rounded,
                  title: S.settingsTitle,
                  value: '',
                  selected: on(_MePane.settings),
                  onTap: go(_MePane.settings, AppRoutes.settings),
                ),
                // 多端同步：用自己的网盘（WebDAV / S3）在几台手机之间同步
                _MeRow(
                  icon: Icons.sync_rounded,
                  title: S.cloudTitle,
                  value: cloudStatusShort(cloud),
                  selected: on(_MePane.sync),
                  onTap: go(_MePane.sync, AppRoutes.sync),
                ),
                // 数据与存储：占用空间、导出全部笔记、备份、恢复
                _MeRow(
                  icon: Icons.folder_outlined,
                  title: S.meDataStorage,
                  value: '',
                  selected: on(_MePane.data),
                  onTap: go(_MePane.data, AppRoutes.dataStorage),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _MeGroup(
              children: [
                // 版本：点开看版本号、手动检查更新、自动检查的开关；有新版本时显示"有新版本"
                _MeRow(
                  icon: Icons.info_outline_rounded,
                  title: S.aboutVersion,
                  value: update.available == null
                      ? S.aboutVersionValue(appVersion)
                      : S.updateNew,
                  highlight: update.available != null,
                  onTap: () => showVersionSheet(context),
                ),
                // 开源许可不放在这里（在"版本"里面，见 update_ui.dart）；
                // 官网、问答、反馈的几个入口都交给浏览器 / QQ / 小红书打开，App 自己不联网
                _MeRow(
                  icon: Icons.language_rounded,
                  title: S.aboutWebsite,
                  value: Uri.parse(websiteUrl).host,
                  onTap: () => unawaited(_open(context, websiteUrl)),
                ),
                _MeRow(
                  icon: Icons.help_outline_rounded,
                  title: S.aboutFaq,
                  value: '',
                  selected: on(_MePane.faq),
                  onTap: go(_MePane.faq, AppRoutes.faq),
                ),
                _MeRow(
                  icon: Icons.groups_outlined,
                  title: S.aboutQq,
                  value: qqGroupNumber,
                  onTap: () => unawaited(_qqSheet(context)),
                ),
                _MeRow(
                  icon: Icons.explore_outlined,
                  title: S.aboutXhs,
                  value: '',
                  onTap: () => unawaited(_open(context, xhsUrl)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 用浏览器（或接管这个链接的 App）打开；打不开时提示
Future<void> _open(BuildContext context, String url) async {
  final toast = Toaster.of(context);
  if (!await SharePlatform.openUrl(url)) {
    unawaited(toast.show(S.aboutOpenFailed));
  }
}

/// QQ 群：打开 QQ 加群，或者复制群号（手机上没装 QQ、链接打不开时用）
Future<void> _qqSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  showDragHandle: true,
  builder: (ctx) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(S.aboutQq, style: Theme.of(ctx).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          qqGroupNumber,
          style: TextStyle(fontSize: 13, color: ctx.palette.inkFaint),
        ),
        const SizedBox(height: 8),
        ListTile(
          leading: const Icon(Icons.open_in_new_rounded),
          title: Text(S.aboutQqJoin),
          onTap: () {
            Navigator.pop(ctx);
            unawaited(_open(context, qqGroupUrl));
          },
        ),
        ListTile(
          leading: const Icon(Icons.copy_rounded),
          title: Text(S.aboutQqCopy),
          onTap: () {
            final toast = Toaster.of(context);
            Navigator.pop(ctx);
            unawaited(
              Clipboard.setData(const ClipboardData(text: qqGroupNumber)),
            );
            unawaited(toast.show(S.aboutQqCopied(qqGroupNumber)));
          },
        ),
        const SizedBox(height: 8),
      ],
    ),
  ),
);

/// 一组行（一张圆角卡片，行之间极细线）
class _MeGroup extends StatelessWidget {
  const _MeGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.hairline, width: hairlineWidth * 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0) const Divider(height: hairlineWidth, indent: 52),
              c,
            ],
          ],
        ),
      ),
    );
  }
}

class _MeRow extends StatelessWidget {
  const _MeRow({
    required this.icon,
    this.mark,
    required this.title,
    required this.value,
    this.onTap,
    this.highlight = false,
    this.selected = false,
  });

  final IconData icon;

  /// 平板分栏时：这一项正在右边一栏里打开着
  final bool selected;

  /// 放在图标位置上的自己画的标志（AI 助手的"Ai"）；有它时不画 [icon]
  final Widget? mark;
  final String title;
  final String value;
  final VoidCallback? onTap;

  /// 右边的文字用强调色（例如"有新版本"）
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      child: Ink(
        color: selected ? p.accentWash : null,
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 20,
              child: Center(
                child: mark ?? Icon(icon, size: 20, color: p.accent),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(title, style: TextStyle(fontSize: 15, color: p.ink)),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 13,
                color: highlight ? p.accent : p.inkFaint,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, color: p.inkFaint),
            ] else
              const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// 设置里的说明文字：左对齐、小一号、灰色
class _HintText extends StatelessWidget {
  const _HintText(this.text, {this.padding = true});

  final String text;

  /// false：放在开关的副标题里，不另加边距
  final bool padding;

  @override
  Widget build(BuildContext context) {
    final t = Text(
      text,
      textAlign: TextAlign.start,
      style: TextStyle(
        fontSize: 12,
        height: 1.5,
        color: context.palette.inkFaint,
      ),
    );
    if (!padding) return t;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Align(alignment: AlignmentDirectional.centerStart, child: t),
    );
  }
}
