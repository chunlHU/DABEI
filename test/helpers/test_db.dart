import 'package:dabeidushu/data/database.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// 单元测试用的内存数据库。
AppDatabase createTestDatabase() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(NativeDatabase.memory());
}
