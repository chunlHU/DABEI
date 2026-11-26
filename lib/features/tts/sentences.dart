import '../purify/purifier.dart' show objectCharacter;
import '../reader/render/content.dart';

/// 朗读的一句：在本章第几块、这块的位置、块内从第几个字到第几个字（不含），以及要读出来的文字。
class Sentence {
  const Sentence({
    required this.block,
    required this.offset,
    required this.start,
    required this.end,
    required this.text,
  });

  /// 在 [SectionContent.blocks] 里的下标
  final int block;

  /// 这一块的位置（[ContentBlock.offset]）
  final int offset;

  /// 块内（显示出来的文字）的起止，止点不含；高亮用
  final int start;
  final int end;

  /// 读出来的文字（去掉了行内图片、"广"字标记的占位）
  final String text;

  @override
  String toString() => 'Sentence($offset, $start–$end, $text)';
}

/// 句末标点
const _ends = '。！？!?；;…';

/// 紧跟在句末标点后面、算在这一句里的符号（引号、括号等）
const _closers = '”’」』）)】》〉"\'';

/// 句子太长时可以在这些地方断开
const _soft = '，,、：:';

/// 一句最多多少字（太长的一句读起来高亮不跟手，也容易让朗读引擎卡住）
const maxSentenceLength = 200;

/// 把一章切成要朗读的句子。
///
/// - 只读文字块：图片、分隔线、整段被净化隐藏的块、补出来的标题跳过；段内被净化的一截（"广"字标记）和行内图片不读
/// - 按 `。！？；…` 断句，句末的引号、括号算在这一句里；超过 [maxSentenceLength] 字在逗号处断开
/// - [fromOffset] / [fromChar]：从这一块的第几个字开始（这一句前面的部分不读）
List<Sentence> sentencesOf(
  SectionContent content, {
  int? fromOffset,
  int fromChar = 0,
}) {
  final out = <Sentence>[];
  var started = fromOffset == null;
  for (var i = 0; i < content.blocks.length; i++) {
    final b = content.blocks[i];
    if (!started) {
      if (b.offset < fromOffset!) continue;
      started = true;
    }
    // 原文里没有、补出来的标题不读（和后面第一段的位置相同，高亮会对不上）
    if (b is! TextBlock || b.generated) continue;
    final from = b.offset == fromOffset ? fromChar : 0;
    out.addAll(splitSentences(b.text, block: i, offset: b.offset, from: from));
  }
  return out;
}

/// 把一段文字切成句子（从第 [from] 个字开始）。
List<Sentence> splitSentences(
  String text, {
  int block = 0,
  int offset = 0,
  int from = 0,
}) {
  final out = <Sentence>[];
  void add(int s, int e) {
    final speech = text.substring(s, e).replaceAll(objectCharacter, '').trim();
    // 只有标点、空白的不读
    if (!speech.runes.any(_isWordy)) return;
    out.add(
      Sentence(block: block, offset: offset, start: s, end: e, text: speech),
    );
  }

  var s = from.clamp(0, text.length);
  var i = s;
  while (i < text.length) {
    if (_ends.contains(text[i])) {
      var e = i + 1;
      while (e < text.length &&
          (_ends.contains(text[e]) || _closers.contains(text[e]))) {
        e++;
      }
      _addLimited(text, s, e, add);
      s = e;
      i = e;
    } else {
      i++;
    }
  }
  if (s < text.length) _addLimited(text, s, text.length, add);
  return out;
}

/// 超过 [maxSentenceLength] 字的一句：在最后一个逗号处断开，没有逗号就硬切。
void _addLimited(String text, int s, int e, void Function(int, int) add) {
  while (e - s > maxSentenceLength) {
    var cut = -1;
    for (var k = s + maxSentenceLength; k > s + maxSentenceLength ~/ 3; k--) {
      if (_soft.contains(text[k - 1])) {
        cut = k;
        break;
      }
    }
    if (cut < 0) cut = s + maxSentenceLength;
    add(s, cut);
    s = cut;
  }
  if (e > s) add(s, e);
}

/// 是不是要读出来的字（汉字、字母、数字）
bool _isWordy(int r) =>
    (r >= 0x30 && r <= 0x39) ||
    (r >= 0x41 && r <= 0x5A) ||
    (r >= 0x61 && r <= 0x7A) ||
    (r >= 0x3400 && r <= 0x9FFF) ||
    (r >= 0xF900 && r <= 0xFAFF) ||
    (r >= 0x20000 && r <= 0x2FFFF) ||
    (r >= 0xFF10 && r <= 0xFF19) ||
    (r >= 0xFF21 && r <= 0xFF3A) ||
    (r >= 0xFF41 && r <= 0xFF5A) ||
    (r > 0x7F && r < 0x3000 && r != 0xFFFC && !_isPunct(r));

bool _isPunct(int r) =>
    (r >= 0x2000 && r <= 0x206F) || // 通用标点（…、“” 等）
    (r >= 0x00A0 && r <= 0x00BF);
