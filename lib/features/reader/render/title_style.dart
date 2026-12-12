/// 章节标题样式、章末样式。都是排版时画的，不改原文：
/// 标题拆成"序号""名称"两行时，只是把中间的空格换成换行（字数不变，阅读位置、笔记照旧）。
///
/// 不让用户选：每本书按书的编号固定挑一种标题样式和一种配色（[titleLookForBook]），
/// 同一本书每次打开都一样（换手机也一样）；章末样式所有书统一。
library;

import 'dart:ui' show Color;

/// 章节标题的样式
enum TitleStyle {
  /// 原样：整个标题一行大字（EPUB 用书籍自带样式、大备书库自己定了版式时）
  classic,

  /// 竖线：左边一条色条，上面序号、下面大字名称（都是标题色）
  bar,

  /// 印章：序号盖在一方印章里，下面一条横跨整页的细线，再下面是大字名称
  seal,
}

/// 章节结束时正文下面的样式
enum ChapterEnd {
  none,

  /// "本章已读完"，一条横跨整页的细线，下面一方"大备"印章，旁边一行这本书读到哪了
  seal,
}

/// 标题的配色：几种暗深的颜色（浅色背景上用 [light]，深色背景上用 [dark]）
const titleTones = <({Color light, Color dark})>[
  (light: Color(0xFF6E1E2C), dark: Color(0xFFC98A90)), // 酒红
  (light: Color(0xFF9C2B1F), dark: Color(0xFFD9887A)), // 朱砂
  (light: Color(0xFF1F3A5A), dark: Color(0xFF8FA9CB)), // 藏青
  (light: Color(0xFF2E4A3A), dark: Color(0xFF8FB59D)), // 墨绿
  (light: Color(0xFF7A4520), dark: Color(0xFFD1A17C)), // 赭石
  (light: Color(0xFF4A2F57), dark: Color(0xFFB59CC3)), // 黛紫
  (light: Color(0xFF33302B), dark: Color(0xFFBDB5AA)), // 墨色
];

/// 一本书的标题样式和配色
typedef TitleLook = ({TitleStyle style, int tone});

/// 按书的编号挑标题样式（竖线 / 印章）和配色：同一本书永远一样。
/// 用自己算的散列（FNV-1a），不用 String.hashCode：那个每次运行可能不一样。
TitleLook titleLookForBook(String bookId) {
  var h = 0x811C9DC5;
  for (final c in bookId.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
  }
  return (
    style: h & 1 == 0 ? TitleStyle.bar : TitleStyle.seal,
    tone: (h >> 1) % titleTones.length,
  );
}

/// 标题里序号和名称的分界：序号是 [0, numEnd)，名称从 [nameStart] 开始，中间是分隔的空格或标点。
/// 只有序号时 nameStart == text.length；序号和名称挨着（"第一章风起"）时 nameStart == numEnd。
typedef TitleParts = ({int numEnd, int nameStart});

const _cnDigits = '零〇一二两三四五六七八九十百千万';
const _cnNum = '[0-9０-９$_cnDigits]';

final _number = RegExp(
  '^(?:第\\s*$_cnNum+\\s*[章节回卷集部篇幕话册]'
  '|卷\\s*(?:$_cnNum+|[ivxlc]+)'
  // 英文原版书：Chapter I、Letter IV（书信体小说）、Adventure III（福尔摩斯短篇集）……
  // 后面不能紧跟字母，免得"Book Club""Part Lily"这种普通标题被拆开
  '|(?:chapter|part|book|letter|adventure|volume|stave)\\s*(?:$_cnNum+|[ivxlc]+)(?![a-z])'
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
