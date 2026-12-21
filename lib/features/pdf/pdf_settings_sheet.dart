import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sheet_parts.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../reader/reader_settings_sheet.dart'
    show DirectionPill, ReaderThemeSwatch;
import '../settings/app_color_mode.dart';
import '../settings/app_font.dart';
import '../settings/reader_settings.dart';
import 'pdf_prefs.dart';

/// PDF 阅读设置（点屏幕中间 → 设置）：背景、页面颜色、翻页方式、编辑工具、自动阅读速度、
/// 平板上笔记栏显示还是收起、在哪边，还有文献信息的入口（只有资源类型是文献时才有，[onPaperMeta] 为 null 时不显示）。背景不变暗，改了马上能在上面的页面看到效果。
Future<void> showPdfSettings(
  BuildContext context, {
  required ReaderTheme theme,
  required String bookId,
  required bool sideNotes,
  VoidCallback? onPaperMeta,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  barrierColor: Colors.transparent,
  backgroundColor: Colors.transparent,
  builder: (ctx) => Consumer(
    builder: (ctx, ref, _) {
      final font = ref.watch(uiFontFamilyProvider);
      return Theme(
        data: theme.dark
            ? AppTheme.dark(fontFamily: font)
            : AppTheme.light(fontFamily: font),
        child: _PdfSettings(
          bookId: bookId,
          sideNotes: sideNotes,
          onPaperMeta: onPaperMeta,
        ),
      );
    },
  ),
);

class _PdfSettings extends ConsumerWidget {
  const _PdfSettings({
    required this.bookId,
    required this.sideNotes,
    this.onPaperMeta,
  });

  final String bookId;
  final bool sideNotes;
  final VoidCallback? onPaperMeta;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(bookSettingsProvider(bookId)).value;
    final prefs = ref.watch(pdfPrefsProvider);
    final rtl = ref.watch(pdfRtlProvider(bookId)).value ?? false;
    final p = context.palette;
    final app = appBrightnessOf(ref, context);
    final size = MediaQuery.sizeOf(context);
    final portrait = size.height > size.width;
    void change(PdfPrefs Function(PdfPrefs) edit) =>
        unawaited(ref.read(pdfPrefsProvider.notifier).change(edit));
    Widget pills<T>(
      List<(T, String)> options,
      T current,
      ValueChanged<T> on, {
      Widget? lead,
      double padding = 14,
    }) => Row(
      children: [
        ?lead,
        for (final (v, name) in options)
          SheetPill(
            padding: padding,
            selected: v == current,
            onTap: () => on(v),
            child: Text(name),
          ),
      ],
    );
    // 上下连续不分左右
    final sideways = !prefs.scroll || prefs.horizontal;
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
              if (s != null)
                SheetRow(
                  labelWidth: _labelWidth,
                  label: S.setBackground,
                  scroll: true,
                  child: Row(
                    children: [
                      for (final (g, group) in readerThemeGroups.indexed) ...[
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
                              // 主题改全局（和 TXT / EPUB 一样）
                              onTap: () => unawaited(
                                ref
                                    .read(bookSettingsProvider(bookId).notifier)
                                    .change((s) => s.withTheme(t, app)),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              SheetRow(
                labelWidth: _labelWidth,
                label: S.pdfPageColor,
                child: pills(
                  [(true, S.pdfPageTinted), (false, S.pdfPageOriginal)],
                  prefs.tintPages,
                  (v) => change((x) => x.copyWith(tintPages: v)),
                ),
              ),
              SheetRow(
                labelWidth: _labelWidth,
                label: S.setTurnShort,
                // 方向加三个选项在窄屏（360 宽）上放不下一行：可以左右滑
                scroll: true,
                child: pills(
                  [
                    (0, S.pdfFlowPaged),
                    (1, S.pdfFlowScroll),
                    (2, S.pdfFlowHorizontal),
                  ],
                  !prefs.scroll ? 0 : (prefs.horizontal ? 2 : 1),
                  (v) => change(
                    (x) => x.copyWith(scroll: v != 0, horizontal: v == 2),
                  ),
                  padding: DirectionPill.rowPadding,
                  // 最前面是阅读方向（和 TXT / EPUB 一样），这本书单独记
                  lead: DirectionPill(
                    rtl: rtl,
                    enabled: sideways,
                    onTap: () => sideways
                        ? unawaited(
                            ref.read(pdfRtlProvider(bookId).notifier).set(!rtl),
                          )
                        : unawaited(showToast(context, S.pdfDirectionSideways)),
                  ),
                ),
              ),
              SheetRow(
                labelWidth: _labelWidth,
                label: S.pdfTools,
                child: pills(
                  [(true, S.pdfToolsExpanded), (false, S.pdfToolsFolded)],
                  prefs.toolsExpanded,
                  (v) => change((x) => x.copyWith(toolsExpanded: v)),
                ),
              ),
              SheetRow(
                labelWidth: _labelWidth,
                label: S.pdfToolsPlace,
                child: pills(
                  [(true, S.pdfToolsVertical), (false, S.pdfToolsHorizontal)],
                  prefs.toolsVertical,
                  (v) => change((x) => x.copyWith(toolsVertical: v)),
                ),
              ),
              SheetRow(
                labelWidth: _labelWidth,
                label: S.pdfToolOpacity,
                child: Slider(
                  value: prefs.toolOpacity,
                  min: PdfPrefs.minOpacity,
                  onChanged: (v) => change((x) => x.copyWith(toolOpacity: v)),
                ),
              ),
              SheetRow(
                labelWidth: _labelWidth,
                label: S.pdfAutoSpeed,
                child: Slider(
                  value: prefs.autoSpeed.toDouble(),
                  min: 1,
                  max: 10,
                  divisions: 9,
                  label: '${prefs.autoSpeed}',
                  onChanged: (v) =>
                      change((x) => x.copyWith(autoSpeed: v.round())),
                ),
              ),
              if (sideNotes) ...[
                // 横屏、竖屏各记各的（和笔记栏上折叠、展开一样）
                SheetRow(
                  labelWidth: _labelWidth,
                  label: S.pdfNotesSide,
                  child: pills(
                    [(true, S.pdfNotesShow), (false, S.pdfNotesHide)],
                    prefs.notesModeFor(portrait: portrait) !=
                        PdfNotesMode.closed,
                    (show) => change((x) {
                      final now = x.notesModeFor(portrait: portrait);
                      final next = !show
                          ? PdfNotesMode.closed
                          : now == PdfNotesMode.closed
                          ? PdfNotesMode.open
                          : now;
                      return portrait
                          ? x.copyWith(notesModePortrait: next)
                          : x.copyWith(notesMode: next);
                    }),
                  ),
                ),
                SheetRow(
                  labelWidth: _labelWidth,
                  label: S.pdfNotesPosition,
                  child: pills(
                    [(false, S.pdfNotesRight), (true, S.pdfNotesLeft)],
                    prefs.notesLeft,
                    (v) => change((x) => x.copyWith(notesLeft: v)),
                  ),
                ),
              ],
              if (onPaperMeta case final meta?)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      meta();
                    },
                    style: TextButton.styleFrom(foregroundColor: p.inkSoft),
                    icon: const Icon(Icons.school_outlined, size: 18),
                    label: Text(S.citeTitle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 名字最长的一行（"自动阅读速度"）也放得下一行
const _labelWidth = 84.0;
