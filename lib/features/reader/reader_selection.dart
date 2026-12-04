import 'dart:math';

import '../purify/purifier.dart' show objectCharacter;
import 'render/layout.dart' show sentenceRange;

/// 选中的一段里的一截：第几节（[section]）、段落位置（[offset]，TXT 是字节偏移量，EPUB 是章内字符偏移量）、
/// 这段的字数（[len]）、段内第 [start] 到 [end] 个字（不含）。
typedef SelectedPiece = ({
  int section,
  int offset,
  int len,
  int start,
  int end,
  String text,
});

/// 阅读页里选中的文字：可以选几段、几截，可以跨页（按章节和段落位置记，不按页记）。
///
/// - 点一下没选中的字：选中那一句
/// - 点一下已经选中的字：取消那一句（一段三句选了整段，点第二句后剩第一句和第三句）
/// - 拖动：拖过的段落整段选上
class ReaderSelection {
  ReaderSelection();

  ReaderSelection._(Map<(int, int), _Para> paras) : _paras = paras;

  Map<(int, int), _Para> _paras = {};

  bool get isEmpty => _paras.values.every((p) => p.ranges.isEmpty);
  bool get isNotEmpty => !isEmpty;

  /// 选中的字数（不算行内图片的占位）
  int get length => pieces.fold(
    0,
    (n, p) => n + p.text.replaceAll(objectCharacter, '').length,
  );

  ReaderSelection copy() => ReaderSelection._({
    for (final e in _paras.entries) e.key: e.value.copy(),
  });

  /// [section] 节、段落位置 [offset] 第 [char] 个字是不是选中了
  bool contains(int section, int offset, int char) =>
      _paras[(section, offset)]?.ranges.any(
        (r) => r.$1 <= char && char < r.$2,
      ) ??
      false;

  /// 选中整段（已经选了一部分的补齐）
  void addParagraph(int section, int offset, String text) {
    if (text.isEmpty) return;
    final p = _paras[(section, offset)] ??= _Para(text);
    p.ranges = [(0, text.length)];
  }

  /// 取消第 [char] 个字所在的那一句
  void removeSentence(int section, int offset, int char) {
    final p = _paras[(section, offset)];
    if (p == null) return;
    final (s, e) = sentenceRange(p.text, char);
    p.subtract(s, max(e, s + 1));
    if (p.ranges.isEmpty) _paras.remove((section, offset));
  }

  /// 点一下：没选中的选上那一句，选中的取消那一句（按句选比整段选更精确）
  void toggleAt(int section, int offset, String text, int char) {
    if (contains(section, offset, char)) {
      removeSentence(section, offset, char);
    } else {
      addSentence(section, offset, text, char);
    }
  }

  /// 选中一句（长按选文字时用）
  void addSentence(int section, int offset, String text, int char) {
    if (text.isEmpty) return;
    final (s, e) = sentenceRange(text, char);
    if (e <= s) return;
    (_paras[(section, offset)] ??= _Para(text)).add(s, e);
  }

  /// 长按拖选：一节里从第 [from] 段第 [fromChar] 个字到第 [to] 段第 [toChar] 个字（不含）之间连续的字都选上。
  /// [paras] 是这一节排好的段落（按先后，下标就是段落下标）；null 的（图片、补出来的标题）跳过。
  /// [from] 小于 0 表示从这一节开头，[to] 大于等于段数表示到这一节末尾（跨两节时用）。
  void addSpan(
    int section,
    List<({int offset, String text})?> paras,
    int from,
    int fromChar,
    int to,
    int toChar,
  ) {
    if (paras.isEmpty) return;
    final first = max(0, from), last = min(paras.length - 1, to);
    for (var k = first; k <= last; k++) {
      final p = paras[k];
      if (p == null || p.text.isEmpty) continue;
      final s = k == from ? fromChar.clamp(0, p.text.length) : 0;
      final e = k == to ? toChar.clamp(0, p.text.length) : p.text.length;
      if (e <= s || p.text.substring(s, e).trim().isEmpty) continue;
      (_paras[(section, p.offset)] ??= _Para(p.text)).add(s, e);
    }
  }

  /// 这一段的全文（选过的段才有）
  String? paragraphText(int section, int offset) =>
      _paras[(section, offset)]?.text;

  /// 这一段选中的几截（段内的字的范围，从前到后）
  List<(int, int)> rangesOf(int section, int offset) =>
      _paras[(section, offset)]?.ranges ?? const [];

  /// 选中的所有截，按章节、段落、段内位置排好
  List<SelectedPiece> get pieces {
    final keys = _paras.keys.toList()
      ..sort(
        (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
      );
    return [
      for (final k in keys)
        for (final (s, e) in _paras[k]!.ranges)
          (
            section: k.$1,
            offset: k.$2,
            len: _paras[k]!.text.length,
            start: s,
            end: e,
            text: _paras[k]!.text.substring(s, e),
          ),
    ];
  }

  /// 选中的文字：同一段里隔开的几截用"……"连起来，段与段之间换行；去掉行内图片的占位
  String get text {
    final out = StringBuffer();
    (int, int)? last;
    for (final p in pieces) {
      final t = p.text.replaceAll(objectCharacter, '').trim();
      if (t.isEmpty) continue;
      if (last != null) out.write(last == (p.section, p.offset) ? '……' : '\n');
      out.write(t);
      last = (p.section, p.offset);
    }
    return out.toString();
  }
}

class _Para {
  _Para(this.text);

  final String text;

  /// 选中的几截（不重叠、从前到后）
  List<(int, int)> ranges = [];

  _Para copy() => _Para(text)..ranges = [...ranges];

  void add(int s, int e) {
    final all = [...ranges, (s, e)]..sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(int, int)>[];
    for (final r in all) {
      if (merged.isNotEmpty && r.$1 <= merged.last.$2) {
        merged[merged.length - 1] = (merged.last.$1, max(merged.last.$2, r.$2));
      } else {
        merged.add(r);
      }
    }
    ranges = merged;
  }

  void subtract(int s, int e) {
    ranges =
        [
              for (final (a, b) in ranges) ...[
                if (a < s) (a, min(b, s)),
                if (b > e) (max(a, e), b),
              ],
            ]
            .where(
              (r) =>
                  r.$2 > r.$1 && text.substring(r.$1, r.$2).trim().isNotEmpty,
            )
            .toList();
  }
}
