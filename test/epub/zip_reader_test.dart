import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:dabeidushu/app/zip_writer.dart';
import 'package:dabeidushu/features/epub/image_size.dart';
import 'package:dabeidushu/features/epub/zip_reader.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/epub_builder.dart';
import '../helpers/zip_builder.dart';

void main() {
  Future<ZipReader> openBytes(Uint8List bytes) async {
    final dir = Directory.systemTemp.createTempSync('zip_raw');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/a.zip')..writeAsBytesSync(bytes);
    final zip = await ZipReader.open(f.path);
    addTearDown(zip.close);
    return zip;
  }

  // 中文 Windows 自带的压缩用 GBK 写文件名、不标 UTF-8
  const gbkName = [
    202, 233, 47, 199, 224, 202, 175, 213, 242, 190, 201, 202, 194, 46, //
    116, 120, 116,
  ];

  test('文件名：没标 UTF-8 的 GBK 文件名按 GBK 解；UTF-8 的照旧；Unicode 扩展优先', () async {
    final zip = await openBytes(
      buildRawZip([
        RawZipEntry(gbkName, utf8.encode('甲')),
        RawZipEntry(utf8.encode('其他/乙.txt'), utf8.encode('乙')),
        RawZipEntry(utf8.encode('标了/丙.txt'), utf8.encode('丙'), flags: 0x800),
        RawZipEntry(
          gbkName.sublist(0, 2),
          utf8.encode('丁'),
          unicodeName: utf8.encode('扩展/丁.txt'),
        ),
      ]),
    );
    expect(
      zip.entries.keys,
      containsAll(['书/青石镇旧事.txt', '其他/乙.txt', '标了/丙.txt', '扩展/丁.txt']),
    );
    expect(utf8.decode(zip.read('书/青石镇旧事.txt')!), '甲');
  });

  test('ZIP64：条目大小、位置从扩展字段读，内容能解出来', () async {
    final zip = await openBytes(
      buildRawZip([
        RawZipEntry(utf8.encode('a.txt'), utf8.encode('第一本')),
        RawZipEntry(utf8.encode('b/c.txt'), utf8.encode('第二本书的内容')),
      ], zip64: true),
    );
    expect(zip.entries.keys, ['a.txt', 'b/c.txt']);
    expect(zip.entries['b/c.txt']!.size, utf8.encode('第二本书的内容').length);
    expect(utf8.decode(zip.read('b/c.txt')!), '第二本书的内容');
    final dir = Directory.systemTemp.createTempSync('zip64_out');
    addTearDown(() => dir.deleteSync(recursive: true));
    zip.extractTo('a.txt', '${dir.path}/a.txt');
    expect(File('${dir.path}/a.txt').readAsStringSync(), '第一本');
  });

  test('有密码的条目：标出来，读的时候报错', () async {
    final zip = await openBytes(
      buildRawZip([
        RawZipEntry(utf8.encode('a.txt'), [1, 2, 3], flags: 1),
      ]),
    );
    expect(zip.entries['a.txt']!.encrypted, isTrue);
    expect(() => zip.read('a.txt'), throwsFormatException);
  });

  for (final name in ['epub2_basic', 'epub3_basic', 'epub3_vertical']) {
    test('$name：只读中央目录，按需解压条目', () async {
      final exp = jsonDecode(
        File('test/fixtures/epub/$name.expected.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final zip = await ZipReader.open('test/fixtures/epub/$name.epub');
      addTearDown(zip.close);

      expect(utf8.decode(zip.read('mimetype')!), 'application/epub+zip');
      expect(
        utf8.decode(zip.read('META-INF/container.xml')!),
        contains('OEBPS/content.opf'),
      );
      final opf = utf8.decode(zip.read('OEBPS/content.opf')!);
      expect(opf, contains(exp['title'] as String));
      final xhtml = zip.entries.keys
          .where((k) => k.endsWith('.xhtml') && k.contains('/text/'))
          .toList();
      expect(xhtml, hasLength(exp['spine_count'] as int));
      // 解压后的大小与目录里记录的一致
      for (final e in zip.entries.values) {
        expect(zip.read(e.name)!.length, e.size, reason: e.name);
      }
      if (exp['has_cover'] == true) {
        final png = zip.read('OEBPS/images/cover.png')!;
        expect(png.sublist(1, 4), utf8.encode('PNG'));
      }
      expect(zip.read('不存在.xhtml'), isNull);
    });
  }

  test('不是 zip 的文件给出明确错误', () async {
    expect(
      () => ZipReader.open('test/fixtures/txt/tiny_gbk.txt'),
      throwsA(isA<FormatException>()),
    );
  });

  test('只读条目开头：不压缩和 deflate 的条目都只读出够用的部分，内容和完整读取的开头一致', () async {
    final rnd = Random(1);
    final big = Uint8List.fromList([
      ...pngHeader(1600, 900),
      // 随机字节：压缩不了，才能看出 deflate 条目也只解压了开头
      for (var i = 0; i < 300000; i++) rnd.nextInt(256),
    ]);
    final path = writeTempEpub(
      buildZip(
        {'stored.png': big, 'deflated.png': big},
        deflated: {'deflated.png'},
      ),
      name: 'prefix.zip',
    );
    addTearDown(() => File(path).parent.deleteSync(recursive: true));
    final zip = await ZipReader.open(path);
    addTearDown(zip.close);
    expect(zip.entries['deflated.png']!.method, 8);
    for (final name in ['stored.png', 'deflated.png']) {
      final head = zip.readPrefix(name, 64 * 1024)!;
      expect(head.length, greaterThanOrEqualTo(64 * 1024), reason: name);
      expect(head.length, lessThan(big.length), reason: '$name 不应读出整个文件');
      expect(
        head.sublist(0, 64 * 1024),
        big.sublist(0, 64 * 1024),
        reason: name,
      );
      expect(imageSizeOf(head), const Size(1600, 900), reason: name);
    }
    // 小条目整个返回
    expect(zip.readPrefix('stored.png', big.length + 10)!.length, big.length);
    expect(zip.readPrefix('不存在', 10), isNull);
  });
  // 恶意的 zip 不能把内存撑爆
  group('压缩包炸弹和假目录', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('dabei_zip_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    /// 先用"不压缩"打包，再把这一项改成 deflate、填上假的解压大小
    String bomb({required int declaredSize}) {
      // 65 MB 的 0 压缩后只有几十 KB
      final packed = BytesBuilder();
      final enc = ZLibEncoder(raw: true)
          .startChunkedConversion(ByteConversionSink.withCallback(packed.add));
      final zeros = Uint8List(1 << 20);
      for (var i = 0; i < 65; i++) {
        enc.add(zeros);
      }
      enc.close();
      final data = packed.takeBytes();
      final zip = zipFiles({'bomb.xhtml': data});
      final d = ByteData.sublistView(zip);
      d.setUint16(8, 8, Endian.little); // 本地文件头：压缩方式
      for (var i = 0; i + 4 <= zip.length; i++) {
        if (d.getUint32(i, Endian.little) == 0x02014b50) {
          d.setUint16(i + 10, 8, Endian.little); // 中央目录：压缩方式
          d.setUint32(i + 24, declaredSize, Endian.little); // 假的解压大小
          break;
        }
      }
      final f = File('${tmp.path}/bomb.epub')..writeAsBytesSync(zip);
      return f.path;
    }

    test('目录里写的大小是假的：解压超过 64 MB 就停下报错', () async {
      final zip = await ZipReader.open(bomb(declaredSize: 1000));
      addTearDown(zip.close);
      expect(zip.entries['bomb.xhtml']!.size, 1000);
      expect(() => zip.read('bomb.xhtml'), throwsA(isA<FormatException>()));
    });

    test('目录里写明超过 64 MB 的条目直接拒绝', () async {
      final zip = await ZipReader.open(
        bomb(declaredSize: ZipReader.maxEntryBytes + 1),
      );
      addTearDown(zip.close);
      expect(() => zip.read('bomb.xhtml'), throwsA(isA<FormatException>()));
    });

    test('中央目录大小离谱（超过 16 MB 或超出文件）时不去读', () async {
      final zip = zipFiles({'a.txt': utf8.encode('你好')});
      final d = ByteData.sublistView(zip);
      d.setUint32(
        zip.length - 22 + 12,
        ZipReader.maxDirectoryBytes + 1,
        Endian.little,
      );
      final f = File('${tmp.path}/big_dir.epub')..writeAsBytesSync(zip);
      expect(() => ZipReader.open(f.path), throwsA(isA<FormatException>()));
    });
  });
}
