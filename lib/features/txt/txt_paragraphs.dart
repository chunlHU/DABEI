import 'txt_reader.dart';

/// 整理后的一个段落。[offset] 是段落第一行在原文件中的字节偏移量。
class TxtParagraph {
  const TxtParagraph(this.offset, this.text);

  final int offset;
  final String text;
}

final _indent = RegExp(r'^[ \t　]');
final _latinEnd = RegExp(r'[A-Za-z0-9,.;:!?)]$');
final _latinStart = RegExp(r'^[A-Za-z0-9(]');

/// 段落整理。只影响显示，不改原文件。
///
/// - 去掉空行、行首行尾空白（缩进统一由 CSS 的 text-indent 负责）
/// - 硬换行合并：如果大部分行都是同一个长度（比如每行 30 字），说明是按固定宽度换行的，
///   把被切断的行接回成完整段落。段首缩进或空行表示新段落开始。
///
/// 同一本书的各章共用一个实例：在某一章确认了换行宽度后，短章节也按同样的宽度处理。
class ParagraphTidy {
  /// 检测到的硬换行宽度（字数）；null 表示还没检测到。
  int? wrapWidth;

  List<TxtParagraph> tidy(List<TxtLine> lines) {
    final width = wrapWidth ?? _detectWidth(lines);
    if (width != null) wrapWidth = width;

    final out = <TxtParagraph>[];
    int? offset;
    StringBuffer? buf;
    var lastLen = 0;

    void flush() {
      if (buf != null) out.add(TxtParagraph(offset!, buf.toString()));
      buf = null;
    }

    for (final line in lines) {
      final trimmed = line.text.trim();
      if (trimmed.isEmpty) {
        flush();
        continue;
      }
      final rawLen = line.text.trimRight().length;
      final continues =
          width != null &&
          buf != null &&
          lastLen >= width - 1 &&
          !_indent.hasMatch(line.text);
      if (continues) {
        final prev = buf.toString();
        if (_latinEnd.hasMatch(prev) && _latinStart.hasMatch(trimmed)) {
          buf!.write(' ');
        }
        buf!.write(trimmed);
      } else {
        flush();
        offset = line.offset;
        buf = StringBuffer(trimmed);
      }
      lastLen = rawLen;
    }
    flush();
    return out;
  }

  /// 统计行长：一半以上的非空行长度都集中在同一个值（±1）附近，就认为是按这个宽度硬换行的。
  static int? _detectWidth(List<TxtLine> lines) {
    final counts = <int, int>{};
    var n = 0;
    for (final l in lines) {
      final len = l.text.trimRight().length;
      if (l.text.trim().isEmpty) continue;
      n++;
      if (len >= 10) counts[len] = (counts[len] ?? 0) + 1;
    }
    if (n < 8 || counts.isEmpty) return null;
    var mode = 0, best = 0;
    counts.forEach((len, c) {
      if (c > best) {
        best = c;
        mode = len;
      }
    });
    final near = best + (counts[mode - 1] ?? 0) + (counts[mode + 1] ?? 0);
    return mode >= 15 && near >= n * 0.5 ? mode : null;
  }
}
