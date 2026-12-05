/// 章节标题样式、章末样式（阅读设置 → 排版）。都是排版时画的，不改原文：
/// 标题拆成"序号""名称"两行时，只是把中间的空格换成换行（字数不变，阅读位置、笔记照旧）。
library;

/// 章节标题的样式
enum TitleStyle {
  /// 默认：整个标题一行大字（原来的样子）
  classic,

  /// 竖线：左边一条色条，上面序号、下面大字名称（都是强调色）
  bar,

  /// 居中：序号小字在上，名称在下，下面一条带菱形的细线
  center,

  /// 大序号：右上角一个很淡的大号数字作底，名称靠左
  numeral,

  /// 简约：序号小字，名称大字，下面一小段强调色的短线
  minimal,
}

/// 章节结束时正文下面的装饰（只有图形，不加字）
enum ChapterEnd {
  none,

  /// 一小段短线
  line,

  /// 三个小圆点
  dots,

  /// 两段线中间一枚菱形
  flower,

  /// 一段波纹
  wave,
}

/// 标题里序号和名称的分界：序号是 [0, numEnd)，名称从 [nameStart] 开始，中间是分隔的空格或标点。
/// 只有序号时 nameStart == text.length；序号和名称挨着（"第一章风起"）时 nameStart == numEnd。
typedef TitleParts = ({int numEnd, int nameStart});

const _cnDigits = '零〇一二两三四五六七八九十百千万';
const _cnNum = '[0-9０-９$_cnDigits]';

final _number = RegExp(
  '^(?:第\\s*$_cnNum+\\s*[章节回卷集部篇幕话册]'
  '|(?:卷|chapter|part|book)\\s*(?:$_cnNum+|[ivxlc]+)'
  '|[0-9０-９]{1,4}(?![0-9０-９])'
  '|[一二三四五六七八九十百]{1,4}(?=[、.．:：\\s])'
  '|序章|序言|序|楔子|引子|引言|前言|尾声|后记|终章|番外\\s*$_cnNum*)',
  caseSensitive: false,
);

final _separator = RegExp(r'^[\s　、.．:：·•—\-–_|]+');

/// 拆出标题的序号；没有序号（整个都是名称）时返回 null。
TitleParts? splitTitle(String text) {
  final m = _number.firstMatch(text);
  if (m == null) return null;
  final numEnd = m.end;
  if (numEnd >= text.length) return (numEnd: numEnd, nameStart: numEnd);
  final sep = _separator.firstMatch(text.substring(numEnd));
  final nameStart = numEnd + (sep?.end ?? 0);
  // 分隔符后面什么都没有（"第一章 "）：只有序号
  if (nameStart >= text.length) {
    return (numEnd: numEnd, nameStart: text.length);
  }
  // 光秃秃的数字后面直接跟着字（"2023年的夏天"）、序号后面直接跟着字母数字：不算序号
  if (sep == null &&
      (RegExp(r'^[0-9０-９]').hasMatch(text) ||
          RegExp(r'^[0-9A-Za-z]').hasMatch(text.substring(numEnd)))) {
    return null;
  }
  return (numEnd: numEnd, nameStart: nameStart);
}

/// 序号里的数（"第十四章" → 14，"14" → 14，"Chapter 3" → 3）；没有数（"楔子"）时返回 null。
int? titleNumberValue(String number) {
  final digits = RegExp(r'[0-9０-９]+').firstMatch(number)?[0];
  if (digits != null) {
    return int.tryParse(
      String.fromCharCodes(
        digits.runes.map((c) => c >= 0xFF10 ? c - 0xFF10 + 0x30 : c),
      ),
    );
  }
  final cn = RegExp('[$_cnDigits]+').firstMatch(number)?[0];
  return cn == null ? null : chineseNumber(cn);
}

/// 中文数字转成整数（"十四" → 14，"一百零三" → 103，"二〇二" → 202）；认不出时返回 null。
int? chineseNumber(String s) {
  const digit = {
    '零': 0, '〇': 0, '一': 1, '二': 2, '两': 2, '三': 3, '四': 4, //
    '五': 5, '六': 6, '七': 7, '八': 8, '九': 9,
  };
  const unit = {'十': 10, '百': 100, '千': 1000, '万': 10000};
  if (s.isEmpty) return null;
  // 没有"十百千"的（"二〇二"）：一位一位读
  if (!s.split('').any(unit.containsKey)) {
    var n = 0;
    for (final c in s.split('')) {
      final d = digit[c];
      if (d == null) return null;
      n = n * 10 + d;
    }
    return n;
  }
  var total = 0, section = 0, current = 0;
  for (final c in s.split('')) {
    final d = digit[c];
    if (d != null) {
      current = d;
      continue;
    }
    final u = unit[c];
    if (u == null) return null;
    if (u == 10000) {
      total += (section + current) * u;
      section = 0;
    } else {
      // "十四"开头的"十"是一十
      section += (current == 0 ? 1 : current) * u;
    }
    current = 0;
  }
  return total + section + current;
}
