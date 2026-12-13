/// 章节标题识别规则。
///
/// 规则有改动时把 [chapterRulesVersion] 加 1，已经生成的目录会在下次打开时自动重建。
/// （版本 4：生成目录时顺带识别重复的广告行；
///  版本 5：句号结尾的"第N章 名称。"、"卷一""上卷·名称"这类卷名、纯数字标题和章内小节，
///  超长章节的分块不再占用第 3 级）
library;

const chapterRulesVersion = 5;

/// 标题最多多少个字（超过的一律当正文）。
const maxTitleChars = 40;

const _cnNum = '零〇一二三四五六七八九十百千万两0-9０-９';
const _cnOnly = '零〇一二三四五六七八九十百千两';

/// 序号和名称之间的分隔（空格、间隔号、冒号、顿号、破折号……）
const _sep = r'\s　·・:：、.．—\-_|丨';

// "第"和序号、单位之间可以夹空格（"第 12 章"）
final _volume = RegExp('^第\\s*([$_cnNum]+)\\s*[卷部集]');
// 不带"第"的卷："卷一""卷1 北雁不归"；后面要么结束，要么是分隔符（"卷二十年"这种正文不算）
final _bareVolume = RegExp('^卷\\s*([$_cnNum]+)(?=\$|[$_sep])');
// "上卷""中卷""下卷""上部""下篇"：后面要么结束，要么是分隔符（"上部分"不算）
final _sideVolume = RegExp('^([上中下])[卷部篇](?=\$|[$_sep])');
final _englishVolume = RegExp(
  r'^(?:Volume|VOLUME|Vol\.|Part|PART|Book|BOOK)\s*(\d+|[IVXLC]+)\b',
);
// "回"后面紧跟"合"是"第三回合"，不是章节
final _chapter = RegExp('^第\\s*([$_cnNum]+)\\s*(?:[章节節篇话話幕]|回(?!合))');
final _special = RegExp(
  '^(序章|序言|序|楔子|引子|前言|番外篇|番外|尾声|尾聲|后记|後記|终章|終章|完本感言|后序|跋|附录|附錄)'
  // 后面要么结束，要么是分隔符或序号（"番外一""番外2"），"番外完""番外不定期更新"不算
  '(?=\$|[$_sep（(【\\[$_cnNum])',
);
final _english = RegExp(r'^(?:Chapter|CHAPTER)\s*(\d+)');

// 纯数字标题，置信度低：只在序号基本连续时用（没有别的章节时当作章，章里从 1 开始数的当作小节）
// "1、标题"、"2. 标题"、"3 标题"
final _numbered = RegExp(r'^0*(\d{1,4})(?:[\.、．:：]|\s)\s*\S');
// 单独一行的数字："1""001""１２"
final _bareNumber = RegExp(r'^0*([0-9０-９]{1,4})$');
// "一、标题"、单独一行的"十二"
final _cnNumbered = RegExp('^([$_cnOnly]{1,6})(?:、\\s*\\S|\$)');
// "（一）""(2) 标题"
final _bracketed = RegExp('^[（(]\\s*([$_cnNum]{1,6})\\s*[)）]');

/// 这些标点结尾的行是正文，不是标题（问号、感叹号、右括号结尾的标题很常见，不能排除）。
final _sentenceEnd = RegExp(r'[。，、；,;：:“”‘’"…]$');

/// 带明确序号的标题（"第1章 此人不太顺眼。"）以句号、后引号结尾也算标题，但序号后面要有分隔，
/// 免得"第二节课结束后，……。"这种正文被当成标题。
final _separatedAfterNumber = RegExp(
  '^(?:第\\s*[$_cnNum]+\\s*[章节節篇话話幕回卷部集]|卷\\s*[$_cnNum]+|[上中下][卷部篇])[$_sep]+\\S',
);
// 句号、问号、省略号，以及对白式标题的后引号（"第12章 “我不看，你走。”"）
final _softEnd = RegExp(r'[。！？!?…”’"」』]$');

enum TitleKind { volume, chapter, special, numbered }

class TitleMatch {
  const TitleMatch(this.kind, this.number);

  final TitleKind kind;

  /// 标题里的序号（"第十二章" → 12）；没有序号时为 null
  final int? number;

  /// 1 = 卷 / 部 / 集，2 = 章 / 回 / 节 / 特殊章节（纯数字标题生成目录时再决定是章还是小节）
  int get level => kind == TitleKind.volume ? 1 : 2;
}

/// 判断一行是不是章节标题。
TitleMatch? matchTitle(String line) {
  final t = line.trim();
  if (t.isEmpty || t.length > maxTitleChars) return null;
  if (_sentenceEnd.hasMatch(t)) {
    // 只有句号一类的结尾、而且是"第N章 名称。"这种带分隔的序号标题，才放过
    if (!_softEnd.hasMatch(t) || !_separatedAfterNumber.hasMatch(t)) {
      return null;
    }
  }
  var m = _volume.firstMatch(t);
  if (m != null) return TitleMatch(TitleKind.volume, parseChineseNumber(m[1]!));
  m = _bareVolume.firstMatch(t);
  if (m != null) return TitleMatch(TitleKind.volume, parseChineseNumber(m[1]!));
  m = _sideVolume.firstMatch(t);
  if (m != null) {
    return TitleMatch(TitleKind.volume, const {'上': 1, '中': 2, '下': 3}[m[1]]);
  }
  m = _englishVolume.firstMatch(t);
  if (m != null) {
    return TitleMatch(TitleKind.volume, int.tryParse(m[1]!) ?? _roman(m[1]!));
  }
  m = _chapter.firstMatch(t);
  if (m != null) {
    return TitleMatch(TitleKind.chapter, parseChineseNumber(m[1]!));
  }
  m = _english.firstMatch(t);
  if (m != null) return TitleMatch(TitleKind.chapter, int.tryParse(m[1]!));
  if (_special.hasMatch(t)) return const TitleMatch(TitleKind.special, null);
  // 纯数字标题：句号结尾的一律不算（"1、先把米淘好。"是正文里的步骤）
  if (_softEnd.hasMatch(t)) return null;
  for (final re in [_bareNumber, _numbered, _bracketed, _cnNumbered]) {
    m = re.firstMatch(t);
    if (m != null) {
      final n = parseChineseNumber(m[1]!);
      if (n != null && n > 0) return TitleMatch(TitleKind.numbered, n);
    }
  }
  return null;
}

int? _roman(String s) {
  const v = {'I': 1, 'V': 5, 'X': 10, 'L': 50, 'C': 100};
  var total = 0;
  for (var i = 0; i < s.length; i++) {
    final a = v[s[i]];
    if (a == null) return null;
    final b = i + 1 < s.length ? v[s[i + 1]] ?? 0 : 0;
    total += a < b ? -a : a;
  }
  return total;
}

/// 目录里显示的标题：把序号写全（"卷一 北雁不归" → "第一卷 北雁不归"，"12、名称" → "第12章 名称"），
/// 序号和名称之间统一成一个空格。只改目录里的显示，正文里的标题照原文排。
///
/// [level] 是目录里的层级（1 = 卷，2 = 章，3 = 小节）；小节（"（一）"）照原样。
String tocDisplayTitle(String title, int level) {
  final t = title.trim().replaceAll(RegExp(r'[\s　]+'), ' ');
  if (t.isEmpty || level >= 3) return t;
  String join(String head, String rest) {
    final name = rest.replaceFirst(RegExp('^[$_sep]+'), '').trim();
    return name.isEmpty ? head : '$head $name';
  }

  if (level == 1) {
    var m = _bareVolume.firstMatch(t);
    if (m != null) return join('第${m[1]}卷', t.substring(m.end));
    m = RegExp('^([上中下][卷部篇])').firstMatch(t);
    if (m != null) return join(m[1]!, t.substring(m.end));
    m = RegExp('^第\\s*([$_cnNum]+)\\s*([卷部集])').firstMatch(t);
    if (m != null) return join('第${m[1]}${m[2]}', t.substring(m.end));
    return t;
  }
  var m = RegExp('^第\\s*([$_cnNum]+)\\s*([章节節篇话話幕回])').firstMatch(t);
  if (m != null) return join('第${m[1]}${m[2]}', t.substring(m.end));
  if (_english.hasMatch(t) || _special.hasMatch(t)) return t;
  for (final re in [_bareNumber, _numbered, _bracketed, _cnNumbered]) {
    m = re.firstMatch(t);
    if (m != null) {
      final num = m[1]!;
      // "12、名称"：从序号后面开始取名称（_numbered 会多匹配名称的第一个字）
      final after = t.substring(t.indexOf(num) + num.length);
      final rest = after.replaceFirst(RegExp(r'^\s*[)）]'), '');
      final head = RegExp('[0-9０-９]').hasMatch(num)
          ? '第${parseChineseNumber(num)}章'
          : '第$num章';
      return join(head, rest);
    }
  }
  return t;
}

/// 标题里是不是已经带了序号（"第三章""卷一""Chapter 3""12、"）：EPUB 目录里没有序号的条目才补
bool titleHasNumber(String title) {
  final t = title.trim();
  return _volume.hasMatch(t) ||
      _bareVolume.hasMatch(t) ||
      _sideVolume.hasMatch(t) ||
      _englishVolume.hasMatch(t) ||
      _chapter.hasMatch(t) ||
      _english.hasMatch(t) ||
      _bareNumber.hasMatch(t) ||
      _numbered.hasMatch(t) ||
      _bracketed.hasMatch(t) ||
      _cnNumbered.hasMatch(t);
}

/// 是不是故事正文开始的标题：第一卷 / 第一章 / 楔子 / 引子 / 序章 / Chapter 1。
/// 在它之前的作者简介、文案、内容提要、出版说明、前言、目录页等只用标题样式，不画章末。
bool isStoryStartTitle(String title) {
  final t = title.trim();
  return _volume.hasMatch(t) ||
      _bareVolume.hasMatch(t) ||
      _sideVolume.hasMatch(t) ||
      _englishVolume.hasMatch(t) ||
      _chapter.hasMatch(t) ||
      _english.hasMatch(t) ||
      RegExp('^(楔子|引子|序章)').hasMatch(t) ||
      _bareNumber.hasMatch(t) ||
      _numbered.hasMatch(t);
}

/// 前言、后记、附录这类不属于正文序列的特殊章节（EPUB 补序号时跳过）
bool isSpecialTitle(String title) => _special.hasMatch(title.trim());

final _frontMatter = RegExp(
  r'^(封面|封底|书名页|扉页|版权|版權|目录|目錄|内容简介|內容簡介|内容提要|簡介|简介|文案|出版说明|出版說明|'
  r'编者|編者|编辑|作者|译者|譯者|献词|獻詞|致谢|致謝|鸣谢|序|前言|导读|導讀|引言|凡例|总序|總序|'
  r'后记|後記|跋|附录|附錄|参考文献|參考文獻|索引|注释|注釋|尾注|插图|插圖|图片|圖片|'
  r'Cover|COVER|Title Page|Copyright|COPYRIGHT|Contents|CONTENTS|Table of Contents|Dedication|'
  r'Acknowledg|Preface|Foreword|Introduction|Prologue|Epilogue|Afterword|Appendix|Index|Notes|'
  r'About the Author|Also by)',
);

/// 正文以外的部分（封面、版权页、目录、简介、序、后记、附录……）：EPUB 补序号时不算
bool isFrontMatterTitle(String title) {
  final t = title.trim();
  return _frontMatter.hasMatch(t) || _special.hasMatch(t);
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
