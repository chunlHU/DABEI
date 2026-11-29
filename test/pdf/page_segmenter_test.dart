import 'dart:typed_data';

import 'package:dabeidushu/features/pdf/cards/page_segmenter.dart';
import 'package:flutter_test/flutter_test.dart';

/// 画一张假的页面：白底，[bars] 是一块块黑色（代替一行字、一张图）
GrayImage page(List<(int, int, int, int)> bars, {int w = 800, int h = 1131}) {
  final px = Uint8List(w * h)..fillRange(0, w * h, 250);
  for (final (l, t, r, b) in bars) {
    for (var y = t; y < b; y++) {
      for (var x = l; x < r; x++) {
        px[y * w + x] = 20;
      }
    }
  }
  return GrayImage(w, h, px);
}

/// 一栏正文：从 [top] 开始 [n] 行，行高 14、行距 22；每 [para] 行一段（首行缩进 20，上一段最后一行短一些）
List<(int, int, int, int)> column(
  int left,
  int right,
  int top,
  int n, {
  int para = 8,
}) => [
  for (var i = 0; i < n; i++)
    (
      left + (i % para == 0 ? 20 : 0),
      top + i * 22,
      i % para == para - 1 ? right - 120 : right,
      top + i * 22 + 14,
    ),
];

/// 论文首页：通栏的标题、作者、摘要，下面两栏正文，右栏里有一张图；页眉一行小字、页脚页码
List<(int, int, int, int)> paper({bool header = true}) => [
  if (header) (300, 30, 500, 38),
  // 标题两行（大字）、作者一行
  (180, 80, 620, 104),
  (240, 114, 560, 138),
  (260, 170, 540, 184),
  // 摘要：通栏五行
  ...column(60, 740, 230, 5, para: 5),
  // 两栏正文
  ...column(60, 385, 380, 30),
  ...column(415, 740, 380, 12),
  (415, 660, 740, 860), // 图
  ...column(415, 740, 890, 9),
  if (header) (390, 1100, 410, 1108),
];

void main() {
  test('论文首页：标题作者一张卡在最前，然后摘要、左栏、右栏；右栏的图整块保留', () {
    final l = segmentPage(0, page(paper()));
    expect(l.raw, isNull);
    final body = l.cards.where((c) => c.margin == null).toList();
    // 第一张：标题和作者（几行小段合在一起），通栏
    expect(body.first.column, -1);
    expect(body.first.top, closeTo(80 / 1131, 0.005));
    expect(body.first.bottom, closeTo(184 / 1131, 0.005));
    // 第二张：摘要
    expect(body[1].column, -1);
    expect(body[1].top, closeTo(230 / 1131, 0.005));
    // 阅读顺序：左栏全部在右栏前面
    final cols = [for (final c in body.skip(2)) c.column];
    expect(cols.first, 0);
    expect(cols.last, 1);
    expect(cols.indexOf(1), greaterThan(cols.lastIndexOf(0)));
    // 左栏 30 行、每 8 行一段 → 4 段
    expect(body.where((c) => c.column == 0).length, 4);
    // 图
    final fig = body.where((c) => c.kind == CardKind.figure).single;
    expect(fig.column, 1);
    expect(fig.top, closeTo(660 / 1131, 0.005));
    // 段首有缩进，可以用来判断"接上"
    expect(
      body.where((c) => c.column == 0).every((c) => c.startsIndented),
      isTrue,
    );
    // 页眉页脚是候选（字小、在边上），但还没确认
    expect(l.cards.where((c) => c.margin == 'top').length, 1);
    expect(l.cards.where((c) => c.margin == 'bottom').length, 1);
  });

  test('页眉页脚：三页同样位置都有才去掉；第一页永远不去掉', () {
    final votes = MarginVotes();
    final pages = [for (var i = 0; i < 4; i++) segmentPage(i, page(paper()))];
    votes
      ..add(pages[0])
      ..add(pages[1]);
    final header1 = pages[1].cards.firstWhere((c) => c.margin == 'top');
    expect(votes.hides(1, header1), isFalse, reason: '只有两页');
    votes.add(pages[2]);
    expect(votes.hides(1, header1), isTrue);
    final header0 = pages[0].cards.firstWhere((c) => c.margin == 'top');
    expect(votes.hides(0, header0), isFalse, reason: '第一页不去掉');
    // 正文卡不受影响
    expect(
      votes.hides(1, pages[1].cards.firstWhere((c) => c.margin == null)),
      isFalse,
    );
  });

  test('首页标题在页眉区但字大：不是页眉候选', () {
    final l = segmentPage(
      0,
      page([(100, 20, 700, 70), ...column(60, 740, 200, 20)]),
    );
    expect(l.cards.first.margin, isNull);
    expect(l.cards.first.top, closeTo(20 / 1131, 0.005));
  });

  test('切不好就整页原页显示：空白页、碎片太多、栏缝被打断', () {
    expect(segmentPage(0, page(const [])).raw, RawReason.blank);
    // 45 个互不相连的小块（像目录、参考文献那样很碎）
    final bits = [
      for (var i = 0; i < 45; i++) (100, 30 + i * 24, 300, 36 + i * 24),
    ];
    expect(segmentPage(0, page(bits)).raw, RawReason.fragments);
    // 两栏，但中间有一块横穿栏缝（栏缝几乎贯通又不贯通）
    final broken = [
      ...column(60, 385, 100, 40, para: 40),
      ...column(415, 740, 100, 40, para: 40),
      (60, 540, 740, 550), // 一块横跨两栏、上下没留空的东西
    ];
    expect(segmentPage(0, page(broken)).raw, RawReason.columns);
  });

  test('单栏的长段落：太高的卡在行间切开，每张不超过页高的 45%', () {
    final l = segmentPage(0, page(column(60, 740, 40, 48, para: 48)));
    expect(l.raw, isNull);
    expect(l.cards.length, greaterThanOrEqualTo(3));
    for (final c in l.cards) {
      expect(c.height, lessThanOrEqualTo(0.46));
    }
  });

  test('三线表整块是一张卡', () {
    final l = segmentPage(
      0,
      page([
        ...column(60, 740, 60, 6, para: 6),
        (60, 300, 740, 302),
        (100, 310, 300, 320),
        (400, 310, 600, 320),
        (60, 328, 740, 330),
        for (var r = 0; r < 4; r++) ...[
          (100, 340 + r * 20, 300, 350 + r * 20),
          (400, 340 + r * 20, 600, 350 + r * 20),
        ],
        (60, 425, 740, 427),
      ]),
    );
    expect(l.cards.where((c) => c.kind == CardKind.table).length, 1);
  });

  test('存取：JSON 来回一致', () {
    final l = segmentPage(3, page(paper()));
    final back = PageLayout.fromJson(l.toJson());
    expect(back.page, 3);
    expect(back.cards.length, l.cards.length);
    for (var i = 0; i < l.cards.length; i++) {
      expect(back.cards[i].top, closeTo(l.cards[i].top, 1e-4));
      expect(back.cards[i].kind, l.cards[i].kind);
      expect(back.cards[i].column, l.cards[i].column);
      expect(back.cards[i].margin, l.cards[i].margin);
      expect(back.cards[i].startsIndented, l.cards[i].startsIndented);
    }
    final raw = PageLayout.fromJson(segmentPage(0, page(const [])).toJson());
    expect(raw.raw, RawReason.blank);
  });

  test('建议接上：前一张最后一行到头、后一张开头没缩进；表格、图不建议', () {
    const full = CardRegion(
      left: 0,
      top: 0,
      right: 1,
      bottom: 1,
      endsFull: true,
    );
    const fresh = CardRegion(left: 0, top: 0, right: 1, bottom: 1);
    const indented = CardRegion(
      left: 0,
      top: 0,
      right: 1,
      bottom: 1,
      startsIndented: true,
    );
    const fig = CardRegion(
      left: 0,
      top: 0,
      right: 1,
      bottom: 1,
      kind: CardKind.figure,
    );
    expect(suggestJoin(full, fresh), isTrue);
    expect(suggestJoin(full, indented), isFalse);
    expect(suggestJoin(fresh, fresh), isFalse);
    expect(suggestJoin(full, fig), isFalse);
  });
}
