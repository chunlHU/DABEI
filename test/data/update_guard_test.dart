import 'dart:io';

import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/update_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('dabei_guard_'));
  tearDown(() => dir.deleteSync(recursive: true));

  File db() => File(p.join(dir.path, AppDatabase.fileName));
  List<String> copies() {
    final d = Directory(p.join(dir.path, UpdateGuard.dir));
    if (!d.existsSync()) return [];
    return [for (final f in d.listSync()) p.basename(f.path)]..sort();
  }

  test('新装（还没有数据库）：不复制，只记下构建号', () {
    UpdateGuard.run(dir.path, 900);
    expect(copies(), isEmpty);
    expect(
      File(p.join(dir.path, UpdateGuard.marker)).readAsStringSync(),
      '900',
    );
  });

  test('升级后第一次启动：打开数据库前复制一份，内容一样；同一版本再启动不再复制', () {
    db().writeAsStringSync('旧数据');
    UpdateGuard.run(dir.path, 900); // 以前的版本没有记构建号
    expect(copies(), ['dabeidushu-0-to-900.sqlite']);
    expect(
      File(p.join(dir.path, UpdateGuard.dir, copies().single))
          .readAsStringSync(),
      '旧数据',
    );
    UpdateGuard.run(dir.path, 900);
    expect(copies(), hasLength(1));
  });

  test('只保留最近两份', () {
    db().writeAsStringSync('数据');
    for (final b in [900, 901, 902]) {
      UpdateGuard.run(dir.path, b);
      // 让修改时间有先后
      sleep(const Duration(milliseconds: 20));
    }
    expect(copies(), [
      'dabeidushu-900-to-901.sqlite',
      'dabeidushu-901-to-902.sqlite',
    ]);
  });
}
