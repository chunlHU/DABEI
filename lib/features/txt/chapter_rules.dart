/// 章节标题识别规则。
///
/// 规则有改动时把 [chapterRulesVersion] 加 1，已经生成的目录会在下次打开时自动重建。
/// （版本 4：生成目录时顺带识别重复的广告行，旧目录需要重建一次）
library;

const chapterRulesVersion = 4;

/// 标题最多多少个字（超过的一律当正文）。
const maxTitleChars = 40;

const _cnNum = '零〇一二三四五六七八九十百千万两0-9０-９';

final _volume = RegExp('^第([$_cnNum]+)[卷部集]');
final _chapter = RegExp('^第([$_cnNum]+)[章回节節篇]');
final _special = RegExp(r'^(序章|序言|楔子|引子|前言|番外|尾声|尾聲|后记|後記|终章|終章|完本感言)');
final _english = RegExp(r'^(?:Chapter|CHAPTER)\s*(\d+)');
// 纯数字标题（"1、标题"、"2. 标题"、"3 标题"），置信度低，只在其他规则找不到章节时使用
final _numbered = RegExp(r'^(\d{1,4})(?:[\.、．]|\s)\s*\S');

/// 这些标点结尾的行是正文，不是标题（问号、感叹号、右括号结尾的标题很常见，不能排除）。
final _sentenceEnd = RegExp(r'[。，、；,;：:“”‘’"…]$');

enum TitleKind { volume, chapter, special, numbered }

class TitleMatch {
  const TitleMatch(this.kind, this.number);

  final TitleKind kind;

  /// 标题里的序号（"第十二章" → 12）；没有序号时为 null
  final int? number;

  /// 1 = 卷 / 部 / 集，2 = 章 / 回 / 节 / 特殊章节
  int get level => kind == TitleKind.volume ? 1 : 2;
}

/// 判断一行是不是章节标题。
TitleMatch? matchTitle(String line) {
  final t = line.trim();
  if (t.isEmpty || t.length > maxTitleChars) return null;
  if (_sentenceEnd.hasMatch(t)) return null;
  var m = _volume.firstMatch(t);
  if (m != null) return TitleMatch(TitleKind.volume, parseChineseNumber(m[1]!));
  m = _chapter.firstMatch(t);
  if (m != null) {
    return TitleMatch(TitleKind.chapter, parseChineseNumber(m[1]!));
  }
  m = _english.firstMatch(t);
  if (m != null) return TitleMatch(TitleKind.chapter, int.tryParse(m[1]!));
  if (_special.hasMatch(t)) return const TitleMatch(TitleKind.special, null);
  m = _numbered.firstMatch(t);
  if (m != null) return TitleMatch(TitleKind.numbered, int.tryParse(m[1]!));
  return null;
}

const _digits = {
  '零': 0, '〇': 0, '一': 1, '二': 2, '两': 2, '三': 3, '四': 4, //
  '五': 5, '六': 6, '七': 7, '八': 8, '九': 9,
};

/// 中文数字 / 阿拉伯数字（含全角）→ 整数："一百零一" → 101，"两千" → 2000，"１２" → 12。
int? parseChineseNumber(String s) {
  final half = s.replaceAllMapped(
    RegExp('[０-９]'),
    (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFEE0),
  );
  final direct = int.tryParse(half);
  if (direct != null) return direct;
  // 只有数字没有单位的写法："一〇一" → 101
  if (!RegExp('[十百千万]').hasMatch(half)) {
    var v = 0;
    for (final c in half.split('')) {
      final d = _digits[c];
      if (d == null) return null;
      v = v * 10 + d;
    }
    return v;
  }
  var total = 0, section = 0, digit = 0;
  for (final c in half.split('')) {
    final d = _digits[c];
    if (d != null) {
      digit = d;
      continue;
    }
    switch (c) {
      case '十':
        section += (digit == 0 ? 1 : digit) * 10;
      case '百':
        section += digit * 100;
      case '千':
        section += digit * 1000;
      case '万':
        total = (total + section + digit) * 10000;
        section = 0;
      default:
        return null;
    }
    digit = 0;
  }
  return total + section + digit;
}
