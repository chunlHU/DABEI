import 'dart:io';

import 'package:dabeidushu/features/bookshelf/import/book_scanner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('scan'));
  tearDown(() => root.deleteSync(recursive: true));

  void file(String rel, int size) => File(p.join(root.path, rel))
    ..createSync(recursive: true)
    ..writeAsBytesSync(List.filled(size, 0x61));

  test('递归扫描：只找支持的格式，跳过隐藏文件夹和别的 App 的私有目录', () {
    file('Download/三体.epub', 3000);
    file('Download/WeiXin/长篇.txt', 50 * 1024);
    file('Download/WeiXin/readme.txt', 100);
    file('Books/a/b/深处.mobi', 2000);
    file('Books/论文.pdf', 4000);
    file('Books/照片.jpg', 4000);
    file('Books/帮助.html', 4000); // 网页不扫（要导入请自己选文件）
    file('.hidden/秘密.epub', 1000);
    file('Android/data/com.x/内部.epub', 1000);
    file('DCIM/截图.txt', 1000);
    final found = scanFolderSync(root.path);
    expect(found.map((f) => f.name).toSet(), {
      '三体.epub',
      '长篇.txt',
      'readme.txt',
      '深处.mobi',
      '论文.pdf',
    });
    final wx = found.firstWhere((f) => f.name == '长篇.txt');
    expect(wx.folder, 'Download/WeiXin');
    expect(wx.source, 'wechat');
    expect(wx.suggested, isTrue);
    // 太小的 TXT 默认不勾
    expect(found.firstWhere((f) => f.name == 'readme.txt').suggested, isFalse);
    expect(found.firstWhere((f) => f.name == '三体.epub').source, 'download');
    expect(found.firstWhere((f) => f.name == '深处.mobi').group, ScanGroup.mobi);
  });

  test('最多列出 limit 个', () {
    for (var i = 0; i < 12; i++) {
      file('书$i.txt', 10);
    }
    expect(scanFolderSync(root.path, limit: 5), hasLength(5));
  });

  test('标出已在书架的（同样大小，或书名一样），这些默认不勾', () {
    FoundBook f(String name, int size) => FoundBook(
      name: name,
      folder: '',
      size: size,
      modified: DateTime(2026),
      path: '/x/$name',
    );
    final marked = markOnShelf(
      [f('《三体》作者：刘慈欣.txt', 900000), f('球状闪电.epub', 1234), f('新书.epub', 5555)],
      [(title: '三体', size: 1), (title: '别的书', size: 1234)],
    );
    expect(marked.map((m) => m.onShelf), [true, true, false]);
    expect(marked.map((m) => m.suggested), [false, false, true]);
  });

  test('按格式分组，组内排序，空组不出现', () {
    FoundBook f(String name, int size, int day) => FoundBook(
      name: name,
      folder: '',
      size: size,
      modified: DateTime(2026, 1, day),
    );
    final found = [
      f('b.txt', 1, 3),
      f('a.txt', 3, 1),
      f('c.epub', 2, 2),
      f('d.azw3', 2, 2),
    ];
    final byName = groupFound(found);
    expect(byName.keys, [ScanGroup.epub, ScanGroup.txt, ScanGroup.mobi]);
    expect(byName[ScanGroup.txt]!.map((x) => x.name), ['a.txt', 'b.txt']);
    expect(
      groupFound(found, sort: ScanSort.size)[ScanGroup.txt]!.map((x) => x.name),
      ['a.txt', 'b.txt'],
    );
    expect(
      groupFound(found, sort: ScanSort.time)[ScanGroup.txt]!.map((x) => x.name),
      ['b.txt', 'a.txt'],
    );
  });
}
