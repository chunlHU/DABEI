import 'package:material_ui/material_ui.dart';

import 'theme.dart';

// 底部面板的统一样式：阅读设置、选文字、听书三个面板用同一套——
// 圆角顶、顶上一条小横条，一行一个小标签 + 一排圆角小块（选中时淡绿底、绿字）。

/// 底部面板的外框：圆角顶、细线、面板底色
BoxDecoration sheetDecoration(BuildContext context) {
  final p = context.palette;
  return BoxDecoration(
    color: p.surface,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
    border: Border(
      top: BorderSide(color: p.hairline, width: hairlineWidth),
    ),
    boxShadow: const [
      BoxShadow(
        color: Color(0x1A000000),
        blurRadius: 14,
        offset: Offset(0, -2),
      ),
    ],
  );
}

/// 面板顶上的小横条
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 32,
      height: 3,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: context.palette.hairline,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

/// 一行：左边小标签，右边控件
class SheetRow extends StatelessWidget {
  const SheetRow({
    super.key,
    required this.label,
    required this.child,
    this.scroll = false,
    this.height = 50,
    this.labelWidth = 44,
  });

  final String label;
  final double height;

  /// 左边名字占的宽度：名字都是两个字时 44 就够；更长的名字给宽一点。
  /// 再放不下（英文）就缩小字，不折成两行
  final double labelWidth;
  final Widget child;

  /// 窄屏放不下时可以左右滑（一排小块）
  final bool scroll;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Row(
      children: [
        SizedBox(
          width: labelWidth,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 13,
                letterSpacing: 1,
                color: context.palette.inkSoft,
              ),
            ),
          ),
        ),
        Expanded(
          child: scroll
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: child,
                )
              : child,
        ),
      ],
    ),
  );
}

/// 小圆角块：选中时淡绿底、绿字
class SheetPill extends StatelessWidget {
  const SheetPill({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.tooltip,
    this.margin = const EdgeInsets.only(right: 8),
    this.height = 32,
    this.padding = 14,
  });

  /// 左右留白
  final double padding;

  /// 和右边的间距（几个等宽的块排成一排时设成 0，由外面排）
  final EdgeInsets margin;
  final double height;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget pill = Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: height,
          padding: EdgeInsets.symmetric(horizontal: padding),
          margin: margin,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? p.accentWash : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? p.accentSoft : p.hairline,
              width: selected ? 1 : hairlineWidth * 1.5,
            ),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              fontSize: 13,
              color: selected ? p.accent : p.inkSoft,
              fontWeight: selected ? AppWeights.semibold : AppWeights.regular,
            ),
            child: IconTheme.merge(
              data: IconThemeData(color: selected ? p.accent : p.inkSoft),
              child: child,
            ),
          ),
        ),
      ),
    );
    if (tooltip != null) pill = Tooltip(message: tooltip, child: pill);
    return pill;
  }
}
