import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../reader/render/content.dart';
import '../reader/render/layout.dart';
import '../reader/render/page_painter.dart';
import 'reader_settings.dart';

/// 章节标题样式、章末样式的选择：一排小小的页面预览（用阅读页同样的排版和画法画出来，
/// 颜色跟着当前的阅读背景），点一下选中。
class TitleStylePicker extends StatelessWidget {
  const TitleStylePicker({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  final ReaderSettings settings;
  final ValueChanged<ReaderSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(S.setTitleStyle),
        _Strip(
          children: [
            for (final v in TitleStyle.values)
              _Preview(
                label: S.titleStyleNames[v.index],
                selected: s.titleStyle == v,
                onTap: () => onChanged(s.copyWith(titleStyle: v)),
                typography: _typography(context, v, ChapterEnd.none),
                content: _titleSample,
              ),
          ],
        ),
        _Label(S.setChapterEnd),
        _Strip(
          children: [
            for (final v in ChapterEnd.values)
              _Preview(
                label: S.chapterEndNames[v.index],
                selected: s.chapterEnd == v,
                onTap: () => onChanged(s.copyWith(chapterEnd: v)),
                typography: _typography(context, TitleStyle.classic, v),
                content: _endSample,
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
          child: Text(
            S.setTitleStyleHint,
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: context.palette.inkFaint,
            ),
          ),
        ),
      ],
    );
  }

  ReaderTypography _typography(
    BuildContext context,
    TitleStyle title,
    ChapterEnd end,
  ) {
    final th = settings.effectiveTheme(Theme.of(context).brightness);
    return ReaderTypography(
      fontSize: 8,
      lineHeight: 1.7,
      paragraphSpacing: 0.3,
      textColor: th.text,
      secondaryColor: th.secondary,
      background: th.background,
      fontFamily: ReaderTypography.debugFontFamily,
      uiFontFamily: ReaderTypography.debugFontFamily,
      titleStyle: title,
      chapterEnd: end,
    );
  }
}

/// 预览用的一页：章节开头
const _titleSample = SectionContent(
  index: 0,
  start: 0,
  end: 100,
  endsChapter: false,
  blocks: [
    TextBlock(offset: 0, text: '第十四章 红岸之三', style: BlockStyle.title),
    TextBlock(offset: 10, text: '红岸工程部分文件，这批文件的解密时间是三年之后。'),
    TextBlock(offset: 40, text: '一、世界基础科学研究趋势中一个被忽略的重要问题。'),
  ],
);

/// 预览用的一页：章节结尾
const _endSample = SectionContent(
  index: 0,
  start: 0,
  end: 100,
  blocks: [TextBlock(offset: 0, text: '他抬起头，看见星星一颗一颗地亮起来。这一夜过得很慢。')],
);

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
    child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
  );
}

class _Strip extends StatelessWidget {
  const _Strip({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _Preview.height + 26,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (_, i) => children[i],
    ),
  );
}

class _Preview extends StatelessWidget {
  const _Preview({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.typography,
    required this.content,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final ReaderTypography typography;
  final SectionContent content;

  static const width = 86.0;
  static const height = 104.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: width,
              height: height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected ? p.accent : p.hairline,
                  width: selected ? 1.6 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: CustomPaint(
                  painter: _PagePreviewPainter(typography, content),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: selected ? p.accent : p.inkSoft,
                fontWeight: selected ? AppWeights.semibold : AppWeights.regular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PagePreviewPainter extends CustomPainter {
  _PagePreviewPainter(this.t, this.content);

  final ReaderTypography t;
  final SectionContent content;

  @override
  void paint(Canvas canvas, Size size) {
    final g = PageGeometry(
      size: size,
      body: Rect.fromLTWH(9, 8, size.width - 18, size.height - 14),
    );
    final layout = layoutSection(content, t, g);
    PagePainter(
      layout: layout,
      page: layout.pages.first,
      header: '',
      footer: '',
    ).paint(canvas, size);
    layout.dispose();
  }

  @override
  bool shouldRepaint(_PagePreviewPainter old) =>
      old.t != t || old.content != content;
}
