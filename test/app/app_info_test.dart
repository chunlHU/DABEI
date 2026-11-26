import 'dart:io';

import 'package:dabeidushu/app/app_info.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('版本号和构建号和 pubspec.yaml 一致（发版时两处一起改）', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':').last.trim(), '$appVersion+$appBuild');
  });
}
