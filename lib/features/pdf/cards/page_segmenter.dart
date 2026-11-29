import 'dart:math';
import 'dart:typed_data';

// PDF 卡片阅读：把一页按阅读顺序切成几块（卡片）。
//
// 只看页面图像的留白（扫描版、文字版都能用，不做 OCR，也不依赖文字层）：
// 1. 先找墨迹：大津法自动定一个深浅分界，比它深的算字 / 图。
// 2. XY 切分：先在横向的大空白处切成几条，每条再找竖着贯通的空白（栏缝），有就分成左栏、右栏接着切，
//    左栏在前、右栏在后——论文首页"上面通栏标题摘要、下面两栏正文"这种版式就是这样切开的。
// 3. 切到不能再切的一块里，按行（横向投影）找出一行行字；段间空白大、首行缩进处是段落的开始，
//    按段落切成卡片；一两行的小段（标题、作者、关键词）合在一起；太高的卡在行与行之间再切开。
// 4. 行特别高（图）、有两条以上横贯的细线（三线表）的块整块保留，不按段切。
//
// 切不好的页宁可不切：栏缝时有时无（栏检测失败）、碎片太多、空白页，整页标成"原页浏览"，界面上按原版显示。
// 卡片永远是原页面的截图，切错了也只是切的位置不好，不会改动或丢失内容。

/// 切分算法的版本：改了算法就加一，旧的缓存自动作废
const segmenterVersion = 1;

/// 一页最多切成几张卡，再多就不切了（多半是表格、目录、版式特别碎的页）
const maxCardsPerPage = 40;

enum CardKind { text, figure, table }

/// 这一页为什么按原页显示
enum RawReason { blank, columns, fragments }

/// 一张卡片：在页面里的位置（0–1 的比例坐标），和显示、拼接要用的几样信息
class CardRegion {
  const CardRegion({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.kind = CardKind.text,
    this.column = -1,
    this.lineHeight = 0,
    this.endsFull = false,
    this.startsIndented = false,
    this.margin,
    this.lines = 0,
    this.textStart,
    this.textEnd,
  });

  final double left, top, right, bottom;

  /// 有几行（标题块这种两三行的卡不放大，只有正文段落字太小时才放大、左右拖）
  final int lines;
  final CardKind kind;

  /// 第几栏：-1 通栏，0 左栏，1 右栏……（换栏的地方显示"接上"）
  final int column;

  /// 这张卡里正文一行的高度（页面高度的比例）：放到屏幕宽度后字太小就允许左右拖
  final double lineHeight;

  /// 最后一行顶到了右边（句子多半没完）／第一行有缩进（新的一段）：判断要不要建议"接上"
  final bool endsFull;
  final bool startsIndented;

  /// 页眉 / 页脚的候选（'top' / 'bottom'）：几页都在同样的位置出现才真的去掉（见 [MarginVotes]）
  final String? margin;

  /// 这张卡对应文字层里的字符范围（有文字层时才有；搜索直接定位到卡片用）
  final int? textStart, textEnd;

  double get width => right - left;
  double get height => bottom - top;

  Map<String, dynamic> toJson() => {
    'r': [
      for (final v in [left, top, right, bottom]) (v * 10000).round(),
    ],
    if (kind != CardKind.text) 'k': kind.name,
    if (column != -1) 'c': column,
    'lh': (lineHeight * 100000).round(),
    if (endsFull) 'ef': 1,
    if (startsIndented) 'si': 1,
    'm': ?margin,
    if (lines > 0) 'n': lines,
    'ts': ?textStart,
    'te': ?textEnd,
  };

  static CardRegion fromJson(Map<String, dynamic> m) {
    final r = [for (final v in m['r'] as List) (v as num) / 10000];
    return CardRegion(
      left: r[0],
      top: r[1],
      right: r[2],
      bottom: r[3],
      kind:
          CardKind.values.where((k) => k.name == m['k']).firstOrNull ??
          CardKind.text,
      column: (m['c'] as num?)?.toInt() ?? -1,
      lineHeight: ((m['lh'] as num?) ?? 0) / 100000,
      endsFull: m['ef'] == 1,
      startsIndented: m['si'] == 1,
      margin: m['m'] as String?,
      lines: (m['n'] as num?)?.toInt() ?? 0,
      textStart: (m['ts'] as num?)?.toInt(),
      textEnd: (m['te'] as num?)?.toInt(),
    );
  }
}

/// 一页切出来的结果
class PageLayout {
  const PageLayout({
    required this.page,
    required this.cards,
    this.raw,
    this.bodyLineHeight = 0,
  });

  final int page;
  final List<CardRegion> cards;

  /// 不为 null 时这一页按原页显示（顶部提示"这一页建议原版看"）
  final RawReason? raw;

  /// 正文一行的高度（页面高度的比例），判断页眉页脚的字号用
  final double bodyLineHeight;

  Map<String, dynamic> toJson() => {
    'p': page,
    'raw': ?raw?.name,
    'lh': (bodyLineHeight * 100000).round(),
    'cards': [for (final c in cards) c.toJson()],
  };

  static PageLayout fromJson(Map<String, dynamic> m) => PageLayout(
    page: (m['p'] as num).toInt(),
    raw: RawReason.values.where((r) => r.name == m['raw']).firstOrNull,
    bodyLineHeight: ((m['lh'] as num?) ?? 0) / 100000,
    cards: [
      for (final c in m['cards'] as List)
        CardRegion.fromJson(c as Map<String, dynamic>),
    ],
  );
}

/// 灰度图（一个字节一个像素，0 黑 255 白）
class GrayImage {
  GrayImage(this.width, this.height, this.pixels)
    : assert(pixels.length >= width * height);

  final int width, height;
  final Uint8List pixels;

  /// RGBA → 灰度
  factory GrayImage.fromRgba(int width, int height, Uint8List rgba) {
    final out = Uint8List(width * height);
    for (var i = 0, j = 0; i < out.length; i++, j += 4) {
      out[i] = (rgba[j] * 77 + rgba[j + 1] * 150 + rgba[j + 2] * 29) >> 8;
    }
    return GrayImage(width, height, out);
  }
}

/// 整数矩形（像素，右、下不含）
class _Box {
  const _Box(this.l, this.t, this.r, this.b);
  final int l, t, r, b;
  int get w => r - l;
  int get h => b - t;
}

class _Line {
  _Line(this.t, this.b, this.l, this.r);
  final int t, b;
  int l, r;
  int get h => b - t;
}

class _Leaf {
  _Leaf(this.box, this.column, this.lines);
  final _Box box;
  final int column;
  final List<_Line> lines;
}

/// 切一页。[page] 只是记下来；图像宽度 800–1000 像素就够了。
PageLayout segmentPage(int page, GrayImage img) {
  final s = _Segmenter(img);
  return s.run(page);
}

class _Segmenter {
  _Segmenter(this.img)
    : w = img.width,
      h = img.height,
      sat = Int32List((img.width + 1) * (img.height + 1));

  final GrayImage img;
  final int w, h;

  /// 墨迹的积分图：任意矩形里有几个墨点 O(1) 算出来
  final Int32List sat;

  /// 扫描件的纸上有零星的污点：一行（一列）里只有长度千分之四以内的几个墨点，当成空白
  static bool _blank(int ink, int length) => ink <= length * 0.004;

  int _ink(int l, int t, int r, int b) {
    final s = w + 1;
    return sat[b * s + r] - sat[t * s + r] - sat[b * s + l] + sat[t * s + l];
  }

  /// 大津法：让"字"和"纸"两类各自最集中的分界
  int _threshold() {
    final hist = List<int>.filled(256, 0);
    for (final v in img.pixels.take(w * h)) {
      hist[v]++;
    }
    final total = w * h;
    var sum = 0.0;
    for (var i = 0; i < 256; i++) {
      sum += i * hist[i];
    }
    var sumB = 0.0, wB = 0, best = 0.0, t = 128;
    for (var i = 0; i < 256; i++) {
      wB += hist[i];
      if (wB == 0) continue;
      final wF = total - wB;
      if (wF == 0) break;
      sumB += i * hist[i];
      final mB = sumB / wB, mF = (sum - sumB) / wF;
      final between = wB * wF * (mB - mF) * (mB - mF);
      if (between > best) {
        best = between;
        t = i;
      }
    }
    // 几乎全白的页（大津法会在纸的噪点里找分界）：至少比纸色深一截才算字
    return min(t, 200);
  }

  void _buildSat(int thr) {
    final s = w + 1;
    void build(bool Function(int i) ink) {
      for (var y = 0; y < h; y++) {
        var row = 0;
        for (var x = 0; x < w; x++) {
          if (ink(y * w + x)) row++;
          sat[(y + 1) * s + x + 1] = sat[y * s + x + 1] + row;
        }
      }
    }

    build((i) => img.pixels[i] <= thr);
    // 去污点：一个墨点周围 3×3 里的墨点和 9×9 里的一样多（附近没有别的墨迹）、而且不超过 6 个，
    // 就是扫描件纸上的小污点，去掉。i 上的点、标点离旁边的字很近，不会被去掉
    final clean = Uint8List(w * h);
    var removed = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        if (img.pixels[i] > thr) continue;
        final near = _ink(
          max(0, x - 1),
          max(0, y - 1),
          min(w, x + 2),
          min(h, y + 2),
        );
        if (near <= 6 &&
            _ink(max(0, x - 4), max(0, y - 4), min(w, x + 5), min(h, y + 5)) ==
                near) {
          removed++;
          continue;
        }
        clean[i] = 1;
      }
    }
    if (removed > 0) build((i) => clean[i] == 1);
  }

  /// 浅色墨迹（比纸稍深就算）的积分图：只在找图、表的范围时用，用到时才建
  Int32List? _faint;

  int _faintInk(int l, int t, int r, int b) {
    final f = _faint ??= () {
      final s = w + 1;
      final out = Int32List(s * (h + 1));
      for (var y = 0; y < h; y++) {
        var row = 0;
        for (var x = 0; x < w; x++) {
          if (img.pixels[y * w + x] < 238) row++;
          out[(y + 1) * s + x + 1] = out[y * s + x + 1] + row;
        }
      }
      return out;
    }();
    final s = w + 1;
    return f[b * s + r] - f[t * s + r] - f[b * s + l] + f[t * s + l];
  }

  /// 从图、表的深色范围往外扩：一行（一列）里只有浅色、没有深色墨迹，并且浅色占到两成以上，
  /// 就还算图的底色；碰到深色（旁边的正文）就停。上下最多扩页高的 10%，左右最多扩页宽的 4%
  (int, int, int, int) _faintExtent(int t, int b, int l, int r) {
    final needRow = max(1, ((r - l) * 0.2).round());
    final needCol = max(1, ((b - t) * 0.2).round());
    final dy = (h * 0.1).round(), dx = (w * 0.04).round();
    bool rowOk(int y) =>
        _ink(l, y, r, y + 1) == 0 && _faintInk(l, y, r, y + 1) >= needRow;
    bool colOk(int x, int t, int b) =>
        _ink(x, t, x + 1, b) == 0 && _faintInk(x, t, x + 1, b) >= needCol;
    var top = t, bottom = b, left = l, right = r;
    while (top > 0 && t - top < dy && rowOk(top - 1)) {
      top--;
    }
    while (bottom < h && bottom - b < dy && rowOk(bottom)) {
      bottom++;
    }
    while (left > 0 && l - left < dx && colOk(left - 1, top, bottom)) {
      left--;
    }
    while (right < w && right - r < dx && colOk(right, top, bottom)) {
      right++;
    }
    return (top, bottom, left, right);
  }

  /// 把框收紧到墨迹的范围；没有墨迹返回 null
  _Box? _trim(_Box b) {
    if (b.w <= 0 || b.h <= 0 || _ink(b.l, b.t, b.r, b.b) == 0) return null;
    var t = b.t, bb = b.b, l = b.l, r = b.r;
    while (t < bb && _blank(_ink(l, t, r, t + 1), r - l)) {
      t++;
    }
    while (bb > t && _blank(_ink(l, bb - 1, r, bb), r - l)) {
      bb--;
    }
    while (l < r && _blank(_ink(l, t, l + 1, bb), bb - t)) {
      l++;
    }
    while (r > l && _blank(_ink(r - 1, t, r, bb), bb - t)) {
      r--;
    }
    return _Box(l, t, r, bb);
  }

  late final int _gapH = max(6, (h * 0.018).round());
  late final int _gutterW = max(4, (w * 0.012).round());

  RawReason? _fail;

  PageLayout run(int page) {
    _buildSat(_threshold());
    final all = _trim(_Box(0, 0, w, h));
    // 几乎没有墨迹（空白页、只有一两个噪点）
    if (all == null || _ink(0, 0, w, h) < w * h * 0.0005) {
      return PageLayout(page: page, cards: const [], raw: RawReason.blank);
    }
    final leaves = <_Leaf>[];
    _cut(all, -1, 0, leaves);
    if (_fail != null) {
      return PageLayout(page: page, cards: const [], raw: _fail);
    }
    // 正文行高：所有块里行高的中位数（页眉页脚、图不算在里面也差不多，取中位数就够稳）
    final heights = [
      for (final leaf in leaves)
        for (final l in leaf.lines)
          if (l.h > 2) l.h,
    ]..sort();
    final body = heights.isEmpty ? 12 : heights[heights.length ~/ 2];
    final pieces = [for (final leaf in leaves) ..._pieces(leaf, body)];
    // 碎片数按合并之前的段落数算：目录、参考文献、复杂表格这种页一段段很碎，切出来也不好读
    if (pieces.length > maxCardsPerPage) {
      return PageLayout(page: page, cards: const [], raw: RawReason.fragments);
    }
    final cards = _emit(_mergeSmall(pieces, body), body);
    return PageLayout(page: page, cards: cards, bodyLineHeight: body / h);
  }

  /// XY 切分：横着切成几条，每条有栏缝就分栏再切
  void _cut(_Box box, int column, int depth, List<_Leaf> out) {
    for (final slab in _slabs(box)) {
      final gutter = depth < 3 ? _gutter(slab) : null;
      if (gutter != null) {
        final (gl, gr) = gutter;
        final left = _trim(_Box(slab.l, slab.t, gl, slab.b));
        final right = _trim(_Box(gr, slab.t, slab.r, slab.b));
        if (left != null) _cut(left, column < 0 ? 0 : column, depth + 1, out);
        if (right != null) {
          _cut(right, column < 0 ? 1 : column + 1, depth + 1, out);
        }
      } else if (_ink(slab.l, slab.t, slab.r, slab.b) >= 12) {
        // 只有几个墨点的小块是纸上的污点，不成卡片
        out.add(_Leaf(slab, column, _lines(slab)));
      }
      if (_fail != null) return;
    }
  }

  /// 在横贯整个框的大空白处切开
  List<_Box> _slabs(_Box box) {
    final out = <_Box>[];
    var start = box.t, blank = 0;
    for (var y = box.t; y < box.b; y++) {
      final empty = _blank(_ink(box.l, y, box.r, y + 1), box.w);
      if (empty) {
        blank++;
      } else {
        if (blank >= _gapH && y - blank > start) {
          final s = _trim(_Box(box.l, start, box.r, y - blank));
          if (s != null) out.add(s);
          start = y;
        }
        blank = 0;
      }
    }
    final last = _trim(_Box(box.l, start, box.r, box.b));
    if (last != null) out.add(last);
    return out;
  }

  /// 竖着贯通的空白（栏缝），返回空白的左右边；没有返回 null。
  /// 只在中间那一段（左右各留四分之一）找，太矮的条不分栏。
  /// 有"几乎贯通、但被一两处打断"的空白而没有真正贯通的：版式拿不准，整页按原页显示。
  (int, int)? _gutter(_Box s) {
    if (s.h < h * 0.06 || s.w < w * 0.3) return null;
    final from = s.l + s.w ~/ 4, to = s.r - s.w ~/ 4;
    (int, int)? best;
    var nearGap = false;
    var run = 0, nearRun = 0;
    final mid = (s.l + s.r) / 2;
    for (var x = from; x <= to; x++) {
      final ink = x < to ? _ink(x, s.t, x + 1, s.b) : -1;
      if (ink >= 0 && _blank(ink, s.h)) {
        run++;
      } else {
        if (run >= _gutterW) {
          final cand = (x - run, x);
          final d = ((cand.$1 + cand.$2) / 2 - mid).abs();
          if (best == null || d < ((best.$1 + best.$2) / 2 - mid).abs()) {
            best = cand;
          }
        }
        run = 0;
      }
      // 几乎空白：这一竖条上的墨点不到条高的 3%
      if (ink >= 0 && ink <= s.h * 0.03) {
        nearRun++;
      } else {
        if (nearRun >= _gutterW * 2) nearGap = true;
        nearRun = 0;
      }
    }
    if (best != null) {
      // 两边都得有像样的内容（不是一行字里的大空格）
      final (gl, gr) = best;
      final leftInk = _ink(s.l, s.t, gl, s.b),
          rightInk = _ink(gr, s.t, s.r, s.b);
      if (leftInk < s.h * 2 || rightInk < s.h * 2) return null;
      return best;
    }
    if (nearGap && s.h > h * 0.25) _fail = RawReason.columns;
    return null;
  }

  /// 一块里的一行行字（横向投影的墨迹段）
  List<_Line> _lines(_Box b) {
    final out = <_Line>[];
    var start = -1;
    for (var y = b.t; y <= b.b; y++) {
      final ink = y < b.b && !_blank(_ink(b.l, y, b.r, y + 1), b.w);
      if (ink && start < 0) start = y;
      if (!ink && start >= 0) {
        final box = _trim(_Box(b.l, start, b.r, y));
        if (box != null) out.add(_Line(box.t, box.b, box.l, box.r));
        start = -1;
      }
    }
    // 只隔一两个像素的（字的上下部分，比如"二""三"）合成一行
    final merged = <_Line>[];
    for (final l in out) {
      final last = merged.isEmpty ? null : merged.last;
      if (last != null && l.t - last.b <= 1) {
        merged[merged.length - 1] = _Line(
          last.t,
          l.b,
          min(last.l, l.l),
          max(last.r, l.r),
        );
      } else {
        merged.add(l);
      }
    }
    return merged;
  }

  /// 一块按段落切成小片：页眉页脚候选、图、表整块一片；正文按段前空白和首行缩进分段
  List<_Piece> _pieces(_Leaf leaf, int body) {
    final b = leaf.box, lines = leaf.lines;
    if (lines.isEmpty) return const [];
    final lhs = [for (final l in lines) l.h]..sort();
    final lh = lhs[lhs.length ~/ 2];
    _Piece whole(CardKind kind, {String? margin, int? lineH}) =>
        _Piece(leaf, lines, kind, lineH ?? body, margin: margin);

    // 页眉 / 页脚的候选：整块在页面最上 / 最下 8%，字比正文小（< 0.8 倍）
    if (b.b <= h * 0.08 && lh < body * 0.8) {
      return [whole(CardKind.text, margin: 'top', lineH: lh)];
    }
    if (b.t >= h * 0.92 && lh < body * 0.8) {
      return [whole(CardKind.text, margin: 'bottom', lineH: lh)];
    }

    // 图：比正文行高三倍还高的"行"；表：两条以上横贯的细线（三线表）之间。
    // 只把图、表那几行单独拿出来整块保留，前后的正文照常分段
    final isRule = [for (final l in lines) l.h <= 3 && l.r - l.l >= b.w * 0.6];
    final ruleAt = [
      for (var i = 0; i < lines.length; i++)
        if (isRule[i]) i,
    ];
    // 表：从第一条线到最后一条线（相邻两条线隔得太远的不算同一张表）
    final tables = <(int, int)>[];
    for (var k = 0; k < ruleAt.length; k++) {
      var end = k;
      while (end + 1 < ruleAt.length &&
          lines[ruleAt[end + 1]].t - lines[ruleAt[end]].b < h * 0.25) {
        end++;
      }
      if (end > k) tables.add((ruleAt[k], ruleAt[end]));
      k = end;
    }

    final indent = max(3, (body * 0.9).round());
    final out = <_Piece>[];
    _Piece? para;
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final table = tables.where((t) => t.$1 == i).firstOrNull;
      if (table != null) {
        out.add(
          _Piece(
            leaf,
            lines.sublist(table.$1, table.$2 + 1),
            CardKind.table,
            body,
          ),
        );
        para = null;
        i = table.$2;
        continue;
      }
      if (l.h > body * 3) {
        out.add(_Piece(leaf, [l], CardKind.figure, body));
        para = null;
        continue;
      }
      // 按段落切：段前空白比行距大得多，或者首行缩进（上一行没写满、或者段前有点空白）
      final prev = para?.lines.last;
      final gap = prev == null ? 0 : l.t - prev.b;
      final indented = l.l - b.l >= indent;
      final prevShort = prev != null && prev.r < b.r - b.w * 0.08;
      final newPara =
          prev == null ||
          gap > body * 0.9 ||
          (indented && prevShort) ||
          (indented && gap > body * 0.5);
      if (newPara) {
        para = _Piece(leaf, [l], CardKind.text, lh);
        out.add(para);
      } else {
        para!.lines.add(l);
      }
    }
    return _attachCaptions(out, body);
  }

  /// 图注、表头的说明（紧挨着图、表的一两行）并进图、表那张卡
  List<_Piece> _attachCaptions(List<_Piece> pieces, int body) {
    final out = <_Piece>[];
    bool caption(_Piece p) =>
        p.kind == CardKind.text && p.margin == null && p.lines.length <= 2;
    bool close(_Piece a, _Piece b) =>
        (b.lines.first.t - a.lines.last.b).abs() <= body * 1.6;
    for (var i = 0; i < pieces.length; i++) {
      final p = pieces[i];
      final last = out.isEmpty ? null : out.last;
      // 图 / 表后面紧跟的一两行：图注
      if (last != null &&
          last.kind != CardKind.text &&
          caption(p) &&
          close(last, p)) {
        out[out.length - 1] = last.joined(p, keepKind: true);
        continue;
      }
      // 一两行后面紧跟着表：表头上的说明（"表 1 …"）
      if (p.kind == CardKind.table &&
          last != null &&
          caption(last) &&
          close(last, p)) {
        out[out.length - 1] = last.joined(p, keepKind: true, kind: p.kind);
        continue;
      }
      out.add(p);
    }
    return out;
  }

  /// 小片（两行以内：标题、作者、关键词、小标题）和后面挨着的小片合成一张卡：
  /// 同一栏、上下离得不远、合起来不超过页高的 30%、最多 6 行
  List<_Piece> _mergeSmall(List<_Piece> pieces, int body) {
    final out = <_Piece>[];
    for (final p in pieces) {
      final last = out.isEmpty ? null : out.last;
      if (last != null &&
          last.smallGroup &&
          p.smallGroup &&
          last.leaf.column == p.leaf.column &&
          last.lines.length + p.lines.length <= 6 &&
          p.lines.first.t - last.lines.last.b <= body * 4 &&
          p.lines.last.b - last.lines.first.t <= h * 0.3) {
        out[out.length - 1] = last.joined(p);
      } else if (last != null &&
          last.smallGroup &&
          last.lines.length == 1 &&
          p.kind == CardKind.text &&
          p.margin == null &&
          last.leaf.column == p.leaf.column &&
          p.lines.first.t - last.lines.last.b <= body) {
        // 一行的小标题紧挨着下面一段：小标题跟着它介绍的那一段走
        out[out.length - 1] = last.joined(p, keepKind: true);
      } else {
        out.add(p);
      }
    }
    return out;
  }

  /// 片 → 卡：太高的（超过页高 45%）在行与行之间切开
  List<CardRegion> _emit(List<_Piece> pieces, int body) {
    final maxH = h * 0.45;
    final out = <CardRegion>[];
    for (final p in pieces) {
      final l = p.left, r = p.right;
      final indent = max(3, (body * 0.9).round());
      if (p.margin != null) {
        out.add(p.region(this, p.lines.first.t, p.lines.last.b, l, r));
        continue;
      }
      if (p.kind != CardKind.text) {
        // 图、表的浅色部分（底色、浅灰的网格线）不算墨迹：上下再往外找浅色的范围，别把图裁掉一截
        final (t, bb, fl, fr) = _faintExtent(
          p.lines.first.t,
          p.lines.last.b,
          l,
          r,
        );
        out.add(p.region(this, t, bb, fl, fr));
        continue;
      }
      var group = <_Line>[];
      void flush() {
        if (group.isEmpty) return;
        final first = group.first, last = group.last;
        out.add(
          p.region(
            this,
            max(0, first.t - 1),
            min(h, last.b + 1),
            l,
            r,
            endsFull: last.r >= r - (r - l) * 0.03,
            startsIndented: first.l - l >= indent,
            group: group,
          ),
        );
        group = [];
      }

      for (final line in p.lines) {
        if (group.isNotEmpty && line.b - group.first.t > maxH) flush();
        group.add(line);
      }
      flush();
    }
    return out;
  }
}

/// 切的过程中的一片：属于哪一块、哪几行
class _Piece {
  _Piece(
    this.leaf,
    List<_Line> lines,
    this.kind,
    this.lineH, {
    this.margin,
    bool? smallGroup,
    int? left,
    int? right,
  }) : lines = [...lines],
       left = left ?? leaf.box.l,
       right = right ?? leaf.box.r,
       smallGroup =
           smallGroup ??
           (kind == CardKind.text && margin == null && lines.length <= 2);

  final _Leaf leaf;
  final List<_Line> lines;
  final CardKind kind;
  final int lineH;
  final String? margin;
  final int left, right;

  /// 是一两行的小片、或者全由小片合成的：只有这种才和别的小片合并
  /// （一大段正文后面跟着的小标题属于下一段，不能并到前面去）
  final bool smallGroup;

  /// 和后面一片合成一片（左右取两块合起来的范围）。合小片时还是小片；图注并进图时是图（[keepKind]）
  _Piece joined(_Piece next, {bool keepKind = false, CardKind? kind}) => _Piece(
    leaf,
    [...lines, ...next.lines],
    kind ?? this.kind,
    lineH,
    smallGroup: !keepKind,
    left: min(left, next.left),
    right: max(right, next.right),
  );

  CardRegion region(
    _Segmenter s,
    int t,
    int b,
    int l,
    int r, {
    bool endsFull = false,
    bool startsIndented = false,
    List<_Line>? group,
  }) => CardRegion(
    left: l / s.w,
    top: t / s.h,
    right: r / s.w,
    bottom: b / s.h,
    kind: kind,
    column: leaf.column,
    lineHeight: lineH / s.h,
    endsFull: endsFull,
    startsIndented: startsIndented,
    margin: margin,
    lines: (group ?? lines).length,
  );
}

/// 页眉页脚要在至少三页的同样位置出现才去掉（论文首页的标题、作者常在页眉区，只出现一次的不会被当成页眉）；
/// 第一页永远不去掉。
class MarginVotes {
  final _bands = <int, List<CardRegion>>{};

  void add(PageLayout layout) {
    _bands[layout.page] = [
      for (final c in layout.cards)
        if (c.margin != null) c,
    ];
  }

  /// 这张卡是不是确认了的页眉 / 页脚（要隐藏）
  bool hides(int page, CardRegion card) {
    if (page == 0 || card.margin == null) return false;
    var same = 1;
    for (final e in _bands.entries) {
      if (e.key == page) continue;
      if (e.value.any((o) => _similar(o, card))) same++;
      if (same >= 3) return true;
    }
    return false;
  }

  static bool _similar(CardRegion a, CardRegion b) {
    if (a.margin != b.margin) return false;
    final ca = (a.top + a.bottom) / 2, cb = (b.top + b.bottom) / 2;
    if ((ca - cb).abs() > 0.015) return false;
    final ra = a.height <= 0 ? 0 : b.height / a.height;
    return ra > 0.5 && ra < 2;
  }
}

/// 跨栏 / 跨页的两张卡要不要建议"接上"：前一张最后一行顶到了头、后一张开头没有缩进，像是一句话没说完。
/// 只是提示：默认不拼，用户点了"接上"才拼（拼错了是内容事故，多点一下没关系）。
bool suggestJoin(CardRegion before, CardRegion after) =>
    before.kind == CardKind.text &&
    after.kind == CardKind.text &&
    before.margin == null &&
    after.margin == null &&
    before.endsFull &&
    !after.startsIndented;
