import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';

/// 笔记的类别标签：预设五个，也可以自己加。
/// "划线"是书里划的直线、波浪线、高亮自动进来的，"摘录"是摘下来的原文（PDF 框选的图片也是），
/// "涂鸦"是 PDF 上画了笔迹的那一页自动生成的，语音笔记默认是"想法"。
/// 以前的几个预设（心得、感慨、吐槽、灵感）不再列出，用过的照样留在笔记上，和自己加的一样显示。
const presetNoteTags = ['划线', '摘录', '想法', '疑问', '涂鸦', '白板'];

/// 新录的语音笔记默认带的类别
const voiceNoteTag = '想法';

/// 笔记的颜色标签（像便签的颜色）：存的是名字，换主题也不变。
/// 颜色要和 App 自己的鼠尾草绿、米白拉开，一眼看得出。
enum NoteColor {
  sage('松石', Color(0xFF2E9C8F)),
  clay('橘红', Color(0xFFE0703F)),
  ochre('明黄', Color(0xFFE2B33A)),
  slate('湖蓝', Color(0xFF3D7FC6)),
  plum('紫藤', Color(0xFF8E5BB5)),
  rose('玫红', Color(0xFFD9536F));

  const NoteColor(this._zh, this.color);

  final String _zh;

  /// 界面上显示的名字（跟着界面语言）
  String get label => builtinLabel(_zh);
  final Color color;

  static NoteColor? of(String? name) =>
      NoteColor.values.where((c) => c.name == name).firstOrNull;
}
