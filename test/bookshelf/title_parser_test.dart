import 'package:dabeidushu/features/bookshelf/import/title_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cases = <String, (String, String?)>{
    // 书名作者解析的典型样本
    '《斗破苍穹》作者：天蚕土豆.txt': ('斗破苍穹', '天蚕土豆'),
    '《斗破苍穹》（校对版全本）作者：天蚕土豆.txt': ('斗破苍穹', '天蚕土豆'),
    '《青石镇旧事》 作者:林远.txt': ('青石镇旧事', '林远'),
    '《青石镇旧事》（作者：林远）.txt': ('青石镇旧事', '林远'),
    '青石镇旧事 作者：林远.txt': ('青石镇旧事', '林远'),
    '青石镇旧事作者：林远.txt': ('青石镇旧事', '林远'),
    '青石镇旧事-林远.txt': ('青石镇旧事', '林远'),
    '青石镇旧事_林远.txt': ('青石镇旧事', '林远'),
    '青石镇旧事 - 林远.txt': ('青石镇旧事', '林远'),
    '青石镇旧事 by 林远.txt': ('青石镇旧事', '林远'),
    '《青石镇旧事》by 林远.txt': ('青石镇旧事', '林远'),
    '《青石镇旧事》-林远.txt': ('青石镇旧事', '林远'),
    // 噪声
    '[精校]青石镇旧事.txt': ('青石镇旧事', null),
    '【完结】青石镇旧事.txt': ('青石镇旧事', null),
    '青石镇旧事(完本).txt': ('青石镇旧事', null),
    '青石镇旧事（精校版全本）.txt': ('青石镇旧事', null),
    '青石镇旧事 www.abcxs.com.txt': ('青石镇旧事', null),
    '青石镇旧事【www.abcxs.com】.txt': ('青石镇旧事', null),
    '青石镇旧事全本.txt': ('青石镇旧事', null),
    '《星海》.txt': ('星海', null),
    // 后半段不像作者名：整体作为书名
    '星海-第一部.txt': ('星海-第一部', null),
    '青石镇旧事-上卷.txt': ('青石镇旧事-上卷', null),
    '青石镇旧事_2.txt': ('青石镇旧事_2', null),
    // 英文
    'The Old Man and the Sea - Ernest Hemingway.txt': (
      'The Old Man and the Sea',
      'Ernest Hemingway',
    ),
    'book.txt': ('book', null),
    'BOOK.TXT': ('BOOK', null),
    // 什么都去掉以后为空：用原文件名
    '[精校].txt': ('[精校]', null),
  };

  for (final e in cases.entries) {
    test(e.key, () {
      final r = parseTxtFileName(e.key);
      expect((r.title, r.author), e.value);
    });
  }

  test('元数据书名带换行（套装书把介绍写进书名）：只取第一行', () {
    expect(cleanMetaText('民国印记（套装3本）\n民国风度（回顾一个绝代芳华的时代。）\n民国印象'), '民国印记（套装3本）');
    expect(cleanMetaText('\n\n  青石镇   旧事 \r\n'), '青石镇 旧事');
    expect(cleanMetaText('  \n '), isNull);
    expect(cleanMetaText(null), isNull);
  });
}
