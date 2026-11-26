/// 中文排版的字间微调：不改动文字本身（位置、选中、朗读都不受影响），
/// 只在个别字后面多留一点空（排版时给这个字单独加字距）。
///
/// - **中西文间距**：汉字和英文字母、数字相邻时，中间留 1/4 个字的空（"共 3 章""用 Flutter 写"）。
/// - **引号补成全角**：系统字体里的“”‘’常常是西文的窄引号（Roboto、MiSans 都是），
///   放在中文里显得挤、和汉字不对齐；按测量到的宽度补足一个字宽——前引号补在前面、后引号补在后面，
///   看起来就和全角引号一样。省略号、破折号同理。
/// - **标点挤压**：两个标点挨着时（"。”""，“""：“"），前一个标点自带半个字的空白，
///   后面的引号就不再补，避免中间空出一大块。
library;

/// 引号、省略号、破折号这几个"宽度看字体"的标点
const ambiguousPunct = [0x201C, 0x201D, 0x2018, 0x2019, 0x2026, 0x2014];

const _openQuotes = {0x201C, 0x2018};
const _closeQuotes = {0x201D, 0x2019};

/// 汉字、假名（不含标点）
bool isHan(int c) =>
    (c >= 0x4E00 && c <= 0x9FFF) ||
    (c >= 0x3400 && c <= 0x4DBF) ||
    (c >= 0xF900 && c <= 0xFAFF) ||
    (c >= 0x3040 && c <= 0x30FF);

/// 英文字母、数字（含带重音的拉丁字母）
bool isLatin(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0xC0 && c <= 0x24F && c != 0xD7 && c != 0xF7);

/// 全角标点：自带半个字的空白（逗号句号在左边、括号书名号在一侧）
bool isCjkPunct(int c) =>
    (c >= 0x3000 && c <= 0x303F) ||
    (c >= 0xFF01 && c <= 0xFF0F) ||
    (c >= 0xFF1A && c <= 0xFF20) ||
    (c >= 0xFF3B && c <= 0xFF40) ||
    (c >= 0xFF5B && c <= 0xFF65) ||
    c == 0xFE10 ||
    (c >= 0xFE30 && c <= 0xFE4F);

/// 汉字、全角标点（判断引号是不是用在中文里）
bool _isCjk(int c) => isHan(c) || isCjkPunct(c);

/// 算出每个字后面要多留的空（像素）。没有要留的字不在表里。
///
/// [em]：正文字号；[widthOf]：引号、省略号、破折号（[ambiguousPunct]）在当前字体里的实际宽度。
/// 返回的 [indentExtra]：段首就是前引号时，补在首行缩进上的空（没有缩进时不补，引号顶格）。
({Map<int, double> after, double indentExtra}) cjkSpacing(
  String text, {
  required double em,
  required double Function(int codeUnit) widthOf,
  bool latinGap = true,
}) {
  final after = <int, double>{};
  var indentExtra = 0.0;
  void add(int i, double v) {
    if (v <= 0.01 || i < 0) return;
    // 补在代理对（生僻字）的后一半上不行：字会被拆开；这种情况不补
    final c = text.codeUnitAt(i);
    if (c >= 0xD800 && c <= 0xDFFF) return;
    after[i] = (after[i] ?? 0) + v;
  }

  final n = text.length;
  for (var i = 0; i < n; i++) {
    final c = text.codeUnitAt(i);
    final prev = i > 0 ? text.codeUnitAt(i - 1) : null;
    final next = i + 1 < n ? text.codeUnitAt(i + 1) : null;

    // 中西文间距：留在前一个字后面
    if (latinGap && next != null) {
      if ((isHan(c) && isLatin(next)) || (isLatin(c) && isHan(next))) {
        add(i, em * 0.25);
      }
    }

    if (!ambiguousPunct.contains(c)) continue;
    // 只处理用在中文里的（英文里的 don’t、"Hello" 不动）
    final inCjk =
        (prev != null && _isCjk(prev)) ||
        (next != null && _isCjk(next)) ||
        (prev == null && next != null && !isLatin(next));
    if (!inCjk) continue;
    final pad = em - widthOf(c);
    if (pad <= em * 0.08) continue;

    if (_openQuotes.contains(c)) {
      // 前引号：空白在前面。前面是全角标点（自带空白）或另一个前引号时不补
      if (prev == null) {
        indentExtra = pad;
      } else if (!isCjkPunct(prev) && !_openQuotes.contains(prev)) {
        add(i - 1, pad);
      }
    } else if (_closeQuotes.contains(c)) {
      // 后引号：空白在后面。紧挨着全角标点（"。”""！”""”，"）时不补——标点自带的空白已经够了
      if ((prev == null || !isCjkPunct(prev)) &&
          (next == null || !isCjkPunct(next))) {
        add(i, pad);
      }
    } else {
      // 省略号、破折号补足一个字宽
      add(i, pad);
    }
  }
  return (after: after, indentExtra: indentExtra);
}
