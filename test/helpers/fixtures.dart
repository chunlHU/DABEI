import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 读取 tools/gen_test_books.py 生成的测试样本。
abstract final class TxtFixtures {
  static const dir = 'test/fixtures/txt';

  /// 全部 TXT 样本名（不含扩展名）。
  static List<String> names() {
    final index =
        jsonDecode(File('$dir/index.json').readAsStringSync()) as List<dynamic>;
    return [
      for (final e in index)
        ((e as Map<String, dynamic>)['file'] as String).replaceAll('.txt', ''),
    ];
  }

  static Uint8List bytes(String name) =>
      File('$dir/$name.txt').readAsBytesSync();

  static Map<String, dynamic> expected(String name) =>
      jsonDecode(File('$dir/$name.expected.json').readAsStringSync())
          as Map<String, dynamic>;

  static List<Map<String, dynamic>> chapters(String name) => [
    for (final c in expected(name)['chapters'] as List<dynamic>)
      c as Map<String, dynamic>,
  ];
}
