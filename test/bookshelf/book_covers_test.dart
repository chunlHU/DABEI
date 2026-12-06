import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/providers.dart';
import 'package:dabeidushu/features/bookshelf/book_covers.dart';
import 'package:dabeidushu/features/bookshelf/shelf_prefs.dart';
import 'package:dabeidushu/features/bookshelf/widgets/cover_designs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

ShelfItem _item(String id, {String? cover}) => ShelfItem(
  book: Book(
    id: id,
    fingerprint: 'fp-$id',
    format: 'txt',
    title: '书$id',
    fileSize: 1000,
    tags: '[]',
    addedAt: 1,
    updatedAt: 1,
  ),
  percent: null,
  coverFile: cover,
  missingFile: false,
);

void main() {
  const paths = AppPaths('/data');

  test('随机风格按书固定；书多了各种风格都会用上', () {
    expect(randomCoverStyle('abc'), randomCoverStyle('abc'));
    final used = {for (var i = 0; i < 300; i++) randomCoverStyle('book-$i')};
    expect(used, CoverStyle.values.toSet());
    // 只差一个字母的 id 也不扎堆：13 本书、4 种风格，同一种不超过 5 本
    final shelf = [
      for (final c in 'abcdefghijklm'.split('')) randomCoverStyle(c),
    ];
    for (final s in CoverStyle.values) {
      expect(
        shelf.where((x) => x == s).length,
        lessThanOrEqualTo(5),
        reason: '$s',
      );
    }
  });

  test('选封面的顺序：单独选的图片 / 风格 → 自带封面 → 统一的风格 → 随机', () {
    final plain = _item('a');
    final withCover = _item('b', cover: '/data/covers/b.jpg');
    // 什么都没选：自带封面优先，没有就随机
    expect(resolveCover(withCover, paths: paths).file, '/data/covers/b.jpg');
    expect(resolveCover(plain, paths: paths).file, isNull);
    expect(resolveCover(plain, paths: paths).style, randomCoverStyle('a'));
    // 设置里统一成一种：没封面的书都用它，有封面的书不变
    expect(
      resolveCover(plain, defaultStyle: CoverStyle.purple, paths: paths).style,
      CoverStyle.purple,
    );
    expect(
      resolveCover(
        withCover,
        defaultStyle: CoverStyle.purple,
        paths: paths,
      ).file,
      '/data/covers/b.jpg',
    );
    // 单独选了风格：连自带的封面也换掉
    final styled = resolveCover(
      withCover,
      choice: const CoverChoice(style: CoverStyle.jade),
      paths: paths,
    );
    expect((styled.file, styled.style), (null, CoverStyle.jade));
    // 单独选了图片
    expect(
      resolveCover(
        plain,
        choice: const CoverChoice(image: 'covers/a-custom-1'),
        paths: paths,
      ).file,
      '/data/covers/a-custom-1',
    );
  });

  test('单独选的封面：存进设置表，重新打开还在；恢复后删掉记录', () async {
    final app = TestApp();
    addTearDown(app.close);
    final c = ProviderContainer(overrides: app.overrides);
    addTearDown(c.dispose);
    c.read(coverChoicesProvider);
    await c.read(coverChoicesProvider.notifier).setStyle('b1', CoverStyle.red);
    expect(c.read(coverChoicesProvider)['b1']?.style, CoverStyle.red);

    final again = ProviderContainer(overrides: app.overrides);
    addTearDown(again.dispose);
    again.read(coverChoicesProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(again.read(coverChoicesProvider)['b1']?.style, CoverStyle.red);

    await c.read(coverChoicesProvider.notifier).reset('b1');
    final repo = c.read(bookRepositoryProvider);
    expect(
      await repo.settingsWithPrefix(CoverChoicesController.prefix),
      <String, String>{},
    );
    // LIKE 的通配符不会多选：别的键不受影响
    await repo.setSetting('coverXbook.zz', '{}');
    expect(
      await repo.settingsWithPrefix(CoverChoicesController.prefix),
      <String, String>{},
    );
  });

  test('书架设置：没有封面时的风格（随机 = null）能存能读', () {
    const p = ShelfPrefs(coverStyle: CoverStyle.jade);
    expect(ShelfPrefs.fromJson(p.toJson()).coverStyle, CoverStyle.jade);
    expect(p.copyWith(randomCover: true).coverStyle, isNull);
    expect(ShelfPrefs.fromJson({'coverStyle': '不认识'}).coverStyle, isNull);
    // 以前的风格（墨夜等）已经去掉：当作没选，按书随机
    expect(ShelfPrefs.fromJson({'coverStyle': 'ink'}).coverStyle, isNull);
    expect(CoverChoice.fromJson({'style': 'ink'}), isNull);
  });

  testWidgets('每种内置封面在大小两种尺寸下都画得出来，没有溢出', (tester) async {
    for (final s in CoverStyle.values) {
      for (final size in [const Size(90, 128), const Size(40, 57)]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Center(
                child: SizedBox.fromSize(
                  size: size,
                  child: CoverArt(
                    style: s,
                    title: '一个特别特别长的书名（精校版）第三部',
                    author: '一位名字很长的作者',
                    seed: 's$s',
                    format: 'txt',
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: '$s $size');
      }
    }
  });
}
