import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../engine/pdf_engine.dart';
import 'card_store.dart';
import 'page_segmenter.dart';

/// 卡片流里的一项
sealed class FeedItem {
  const FeedItem(this.page);

  /// 属于第几页（从 0 起）
  final int page;
}

/// 每页开头一个小小的"第 N 页"
class FeedPageHeader extends FeedItem {
  const FeedPageHeader(super.page);
}

/// 这一页还没切好
class FeedPending extends FeedItem {
  const FeedPending(super.page);
}

/// 这一页按原页显示（顶部提示"这一页建议原版看"）
class FeedRawPage extends FeedItem {
  const FeedRawPage(super.page, this.reason);

  final RawReason reason;
}

/// 卡片里的一块：哪一页的第几张卡
typedef CardPart = ({int page, int index, CardRegion card});

String cardId(int page, int index) => '$page:$index';

/// 一张卡片。用户点了"接上"时由几块拼成（跨栏、跨页），从上往下叠着显示
class FeedCard extends FeedItem {
  FeedCard(this.parts) : super(parts.first.page);

  final List<CardPart> parts;

  CardPart get first => parts.first;
  CardPart get last => parts.last;
}

/// 换栏、换页的地方："接上"按钮。[suggested]：看起来像同一段（建议接上）；[joined]：已经接上了（显示"拆开"）
class FeedJoin extends FeedItem {
  const FeedJoin(
    super.page, {
    required this.id,
    required this.suggested,
    this.joined = false,
  });

  /// 后面那张卡的 id
  final String id;
  final bool suggested;
  final bool joined;
}

/// 把每页的切分结果排成卡片流：去掉确认了的页眉页脚，换栏换页处放"接上"按钮；
/// 点过"接上"的（[joins] 里有后面那张卡）拼进前面那张卡里。原页显示的页打断拼接。
List<FeedItem> buildFeed({
  required int from,
  required int to,
  required Map<int, PageLayout> layouts,
  required MarginVotes votes,
  required Set<String> joins,
}) {
  final out = <FeedItem>[];
  FeedCard? prev;
  for (var page = from; page < to; page++) {
    out.add(FeedPageHeader(page));
    final layout = layouts[page];
    if (layout == null) {
      out.add(FeedPending(page));
      prev = null;
      continue;
    }
    if (layout.raw != null) {
      out.add(FeedRawPage(page, layout.raw!));
      prev = null;
      continue;
    }
    for (final (i, card) in layout.cards.indexed) {
      if (votes.hides(page, card)) continue;
      final part = (page: page, index: i, card: card);
      final p = prev;
      // 换页、或者从一栏换到另一栏才可能是同一段接着写；从通栏（标题、摘要）进到分栏不算
      final boundary =
          p != null &&
          (p.last.page != page ||
              (p.last.card.column >= 0 &&
                  card.column >= 0 &&
                  p.last.card.column != card.column));
      final id = cardId(page, i);
      if (boundary && card.margin == null && p.last.card.margin == null) {
        final joined = joins.contains(id);
        out.add(
          FeedJoin(
            page,
            id: id,
            suggested: suggestJoin(p.last.card, card),
            joined: joined,
          ),
        );
        if (joined) {
          p.parts.add(part);
          continue;
        }
      }
      final c = FeedCard([part]);
      out.add(c);
      prev = c;
    }
  }
  // 已经接上的那一处还留着按钮（显示成"拆开"），在拼好的卡片后面
  return out;
}

/// 卡片阅读的数据：每页切分结果（先读缓存，没有的按需在后台切）、页眉页脚的投票、点过的"接上"。
class PdfCardsController extends ChangeNotifier {
  PdfCardsController({required this.engine, required this.store});

  final PdfEngine engine;
  final PdfCardStore store;

  final layouts = <int, PageLayout>{};
  final votes = MarginVotes();
  Set<String> joins = {};
  final _analyzing = <int>{};
  bool _disposed = false;

  /// 切分用的图像宽度（像素）：800–1000 就够分清行和栏缝
  static const analyzeWidth = 900;

  Future<void> init({int around = 0}) async {
    final cached = await store.loadLayouts();
    joins = await store.loadJoins();
    if (_disposed) return;
    for (final l in cached.values) {
      layouts[l.page] = l;
      votes.add(l);
    }
    notifyListeners();
    // 先切开头几页：页眉页脚要几页一起看才认得出来
    for (var i = 0; i < 5 && i < engine.pageCount; i++) {
      unawaited(ensure(i));
    }
    unawaited(ensure(around));
  }

  bool isReady(int page) => layouts.containsKey(page);

  /// 第 [page] 页还没切就去切（后台，切好了通知）
  Future<void> ensure(int page) async {
    if (page < 0 || page >= engine.pageCount) return;
    if (layouts.containsKey(page) || !_analyzing.add(page)) return;
    try {
      final gray = await engine.renderGray(page, analyzeWidth);
      if (_disposed) return;
      final l = await Isolate.run(() => segmentPage(page, gray));
      if (_disposed) return;
      layouts[page] = l;
      votes.add(l);
      store.saveLayout(l);
      notifyListeners();
    } catch (_) {
      // 这一页渲染不出来：按原页显示（原页那边会显示渲染失败的样子）
      if (_disposed) return;
      layouts[page] = PageLayout(
        page: page,
        cards: const [],
        raw: RawReason.blank,
      );
      notifyListeners();
    } finally {
      _analyzing.remove(page);
    }
  }

  Future<void> toggleJoin(String id) async {
    joins = {...joins};
    if (!joins.remove(id)) joins.add(id);
    notifyListeners();
    await store.saveJoins(joins);
  }

  @override
  void dispose() {
    _disposed = true;
    store.dispose();
    super.dispose();
  }
}
