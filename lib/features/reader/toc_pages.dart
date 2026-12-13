import 'dart:math';

import 'render/layout.dart';

/// 目录里的页码估算（TXT、EPUB）。
///
/// 精确的页码要把整本书按当前字号、版式排一遍（几百 MB 的 TXT 要几十秒），打开目录时等不起。
/// 这里用已经排好版的几节量出"一页大约多少字节（或字）"，再按每节的长度往下累加：
/// 每节都从新的一页开始，所以一节至少占一页、不满一页按一页算。量的是当前字号下的排版，
/// 换了字号、页边距下次打开目录就跟着变。
class PageEstimate {
  PageEstimate._(this._first, this.perPage);

  /// [lengths]：每一节的长度（TXT 是字节数，EPUB 是解压后的文件大小，单位和 [perPage] 一致）
  factory PageEstimate(List<int> lengths, double perPage) {
    final first = List<int>.filled(lengths.length + 1, 1);
    for (var i = 0; i < lengths.length; i++) {
      first[i + 1] = first[i] + max(1, (lengths[i] / perPage).ceil());
    }
    return PageEstimate._(first, perPage);
  }

  final List<int> _first;

  /// 一页大约多少（字节或字）
  final double perPage;

  /// 第 [section] 节第一页的页码（从 1 开始）
  int firstPage(int section) => _first[section.clamp(0, _first.length - 1)];

  /// 第 [section] 节里往后 [into]（和长度同一单位）的地方在第几页；不会跑到下一节去
  int pageAt(int section, num into) {
    final s = section.clamp(0, _first.length - 2);
    final last = _first[s + 1] - 1;
    return min(last, _first[s] + max(0, into ~/ perPage));
  }

  /// 全书大约多少页
  int get total => _first.last - 1;
}

/// 用排好版的几节量"一页多少"：[unitsOf] 给出一节的长度（和 [PageEstimate] 的长度同一单位）。
/// 只有一两页的节（卷首页、插图页）量不准，有更长的就不用它们。
double? unitsPerPage(
  Iterable<SectionLayout> laidOut,
  int? Function(SectionLayout l) unitsOf,
) {
  var units = 0, pages = 0, shortUnits = 0, shortPages = 0;
  for (final l in laidOut) {
    final u = unitsOf(l);
    if (u == null || u <= 0 || l.pageCount <= 0) continue;
    if (l.pageCount >= 3) {
      units += u;
      pages += l.pageCount;
    } else {
      shortUnits += u;
      shortPages += l.pageCount;
    }
  }
  if (pages > 0) return units / pages;
  if (shortPages > 0) return max(1, shortUnits / shortPages);
  return null;
}
