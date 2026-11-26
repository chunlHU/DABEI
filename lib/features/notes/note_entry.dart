import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';

/// 随笔记的配色：鼠尾草绿。
abstract final class NoteColors {
  /// 主色：边框、标记、按钮
  static const green = Color(0xFF6F8A6C);

  /// 入口小长条的底色（浅色主题）
  static const pale = Color(0xFFDDEFE1);

  /// 入口小长条上的字（浅色主题）
  static const paleText = Color(0xFF86B592);

  /// 深色主题下的底色和字
  static const darkPale = Color(0x335FAE73);
  static const darkText = Color(0xFF6E9C79);
}

/// 随笔记入口：页脚最右边一支淡淡的小笔，画在页面上、跟着页面一起翻
/// （见 `noteIconRect`）；这里是它上面一块透明的点击区域。长按显示"随笔记"。
class NoteEntryTarget extends StatelessWidget {
  const NoteEntryTarget({super.key, required this.onTap});

  final VoidCallback onTap;

  /// 框选时"取消"放在页脚正中
  static const cancelWidth = 84.0;
  static const cancelHeight = 24.0;
  static Rect cancelRectIn(Size layer, double bodyBottom) => Rect.fromLTWH(
    (layer.width - cancelWidth) / 2,
    bodyBottom + 6,
    cancelWidth,
    cancelHeight,
  );

  @override
  Widget build(BuildContext context) => Tooltip(
    message: S.noteEntry,
    child: Semantics(
      button: true,
      label: S.noteEntry,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap),
    ),
  );
}
