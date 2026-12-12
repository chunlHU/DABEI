import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/bookshelf/book_files.dart';
import 'package:flutter_test/flutter_test.dart';

ShelfItem _item(
  String id,
  String title, {
  String? author,
  String? file,
  bool missing = false,
}) => ShelfItem(
  book: Book(
    id: id,
    fingerprint: id,
    format: 'epub',
    title: title,
    author: author,
    filePath: file,
    fileSize: 100,
    tags: '[]',
    addedAt: 1,
    updatedAt: 1,
  ),
  percent: null,
  coverFile: null,
  missingFile: missing,
);

void main() {
  test('导出、分享的文件名：书名 - 作者.扩展名，去掉不能做文件名的字符，重名加序号；没有文件的书跳过', () {
    final r = bookFilesOf([
      _item('a', '傲慢与偏见', author: '简·奥斯汀', file: 'books/a.epub'),
      _item('b', '傲慢与偏见', author: '简·奥斯汀', file: 'books/b.EPUB'),
      _item('c', '问答/上', file: 'books/c.txt'),
      _item('d', '纸质书'),
      _item('e', '别的设备', file: 'books/e.epub', missing: true),
    ], const AppPaths('/app'));
    expect(r.skipped, 2);
    expect(r.files.map((f) => f.name), [
      '傲慢与偏见 - 简·奥斯汀.epub',
      '傲慢与偏见 - 简·奥斯汀 (2).epub',
      '问答 上.txt',
    ]);
    expect(r.files.first.path, '/app/books/a.epub');
    expect(r.files.map((f) => f.mime), [
      'application/epub+zip',
      'application/epub+zip',
      'text/plain',
    ]);
  });
}
