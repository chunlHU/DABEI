import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/purify/purifier.dart';
import 'package:dabeidushu/features/purify/purify_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late PurifyRepository repo;

  setUp(() {
    db = createTestDatabase();
    repo = PurifyRepository(db);
  });
  tearDown(() => db.close());

  test('选中文字净化：对所有书 / 只对本书；同样的文字不会重复添加', () async {
    await repo.addText('【某某书屋】');
    await repo.addText('  【某某书屋】 ');
    await repo.addText('本书专属广告', bookId: 'a');
    final a = await repo.load('a');
    final b = await repo.load('b');
    expect(
      a.rules.map((r) => r.pattern),
      unorderedEquals(['【某某书屋】', '本书专属广告']),
    );
    expect(b.rules.map((r) => r.pattern), ['【某某书屋】']);
    expect(a.rules.every((r) => r.source == RuleSource.user), isTrue);
  });

  test('"我的 → 设置"里的规则页：每本书里标为广告的也列出来，带书名', () async {
    await db
        .into(db.books)
        .insert(
          BooksCompanion.insert(
            id: 'a',
            fingerprint: 'fp-a',
            format: 'epub',
            title: '星海',
            fileSize: 1,
            addedAt: 1,
            updatedAt: 1,
          ),
        );
    await repo.addText('所有书都有的广告');
    await repo.addText('星海里的广告', bookId: 'a');
    await repo.addText('书删掉了的广告', bookId: 'gone');
    final all = await repo.watchAllUserRules().first;
    expect(
      {for (final e in all) e.rule.pattern: e.bookTitle},
      {'所有书都有的广告': null, '星海里的广告': '星海', '书删掉了的广告': null},
    );
    expect(all.firstWhere((e) => e.bookTitle == '星海').rule.bookId, 'a');
    // 删除后不再列出
    await repo.delete(all.first.rule.id);
    expect(await repo.watchAllUserRules().first, hasLength(2));
  });

  test('开关和删除：内置规则只能关；删除后不再生效', () async {
    await repo.setEnabled('builtin:url-line', false);
    expect((await repo.load('a')).disabledBuiltins, {'builtin:url-line'});
    await repo.setEnabled('builtin:url-line', true);
    expect((await repo.load('a')).disabledBuiltins, isEmpty);

    await repo.addText('广告');
    final id = (await repo.load('a')).rules.single.id;
    await repo.setEnabled(id, false);
    expect((await repo.load('a')).rules.single.enabled, isFalse);
    await repo.delete(id);
    expect((await repo.load('a')).rules, isEmpty);
  });

  test('自动规则：重新识别时换成新的，用户关掉的保持关掉', () async {
    await repo.replaceAutoRules('a', ['求月票！', '本书首发××']);
    var rules = (await repo.load('a')).rules;
    expect(rules.map((r) => r.pattern), unorderedEquals(['求月票！', '本书首发××']));
    expect(rules.every((r) => r.source == RuleSource.auto), isTrue);
    await repo.setEnabled(
      rules.firstWhere((r) => r.pattern == '求月票！').id,
      false,
    );

    await repo.replaceAutoRules('a', ['求月票！', '新的重复行']);
    rules = (await repo.load('a')).rules;
    expect(rules.map((r) => r.pattern), unorderedEquals(['求月票！', '新的重复行']));
    expect(rules.firstWhere((r) => r.pattern == '求月票！').enabled, isFalse);
    expect((await repo.load('b')).rules, isEmpty, reason: '只对这本书');
  });

  test('规则签名：规则或开关变了签名就变（阅读页据此重新排版）', () async {
    final s1 = (await repo.load('a')).signature;
    await repo.addText('广告');
    final s2 = (await repo.load('a')).signature;
    await repo.setEnabled('builtin:inline', false);
    final s3 = (await repo.load('a')).signature;
    expect({s1, s2, s3}, hasLength(3));
  });
}
