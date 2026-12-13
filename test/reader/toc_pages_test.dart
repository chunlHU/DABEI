import 'package:dabeidushu/features/reader/toc_pages.dart';
import 'package:flutter_test/flutter_test.dart';

/// 目录页码估算：每节从新的一页开始，不满一页按一页算。
void main() {
  test('每节第一页、节里某处在第几页、全书多少页', () {
    // 一页 1000：0 字的卷首页也占一页；2500 占三页
    final e = PageEstimate([0, 2500, 1000, 999], 1000);
    expect([for (var i = 0; i < 4; i++) e.firstPage(i)], [1, 2, 5, 6]);
    expect(e.total, 6);
    expect(e.pageAt(1, 0), 2);
    expect(e.pageAt(1, 1999), 3);
    expect(e.pageAt(1, 2500), 4, reason: '最后一个字在这一节的最后一页');
    expect(e.pageAt(1, 99999), 4, reason: '不跑到下一节去');
    expect(e.pageAt(3, 500), 6);
    expect(e.firstPage(99), 7, reason: '越界时夹到最后');
  });
}
