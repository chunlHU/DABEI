import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/database.dart' as d;
import '../../data/providers.dart';
import 'purifier.dart';

/// 净化规则的存取（表 purify_rules；以后跟随账号同步，所以删除是软删除）。
///
/// 内置规则写在代码里；用户关掉某条内置规则时存一行 `source = builtin、enabled = false`。
class PurifyRepository {
  PurifyRepository(this.db);

  final d.AppDatabase db;

  int _now() => DateTime.now().millisecondsSinceEpoch;

  /// 对这本书生效的规则（所有书的 + 这本书的），以及被关掉的内置规则（实时更新）。
  Stream<PurifyRules> watch(String bookId) {
    final q = db.select(db.purifyRules)
      ..where(
        (r) =>
            r.deletedAt.isNull() &
            (r.scope.equals('global') | r.bookId.equals(bookId)),
      )
      ..orderBy([(r) => OrderingTerm.asc(r.updatedAt)]);
    return q.watch().map(_toRules);
  }

  Future<PurifyRules> load(String bookId) => watch(bookId).first;

  /// 用户自己加的、恢复显示的规则，包括每本书里单独加的（"我的 → 设置"里的规则页用），带上书名（实时更新）。
  Stream<List<({PurifyRule rule, String? bookTitle})>> watchAllUserRules() {
    final q =
        db.select(db.purifyRules).join([
            leftOuterJoin(
              db.books,
              db.books.id.equalsExp(db.purifyRules.bookId),
            ),
          ])
          ..where(
            db.purifyRules.deletedAt.isNull() &
                db.purifyRules.source.isIn([
                  RuleSource.user.name,
                  RuleSource.allow.name,
                ]),
          )
          ..orderBy([OrderingTerm.asc(db.purifyRules.updatedAt)]);
    return q.watch().map(
      (rows) => [
        for (final row in rows)
          for (final r in _toRules([row.readTable(db.purifyRules)]).rules)
            (rule: r, bookTitle: row.readTableOrNull(db.books)?.title),
      ],
    );
  }

  static PurifyRules _toRules(List<d.PurifyRule> rows) {
    final rules = <PurifyRule>[];
    final disabled = <String>{};
    for (final r in rows) {
      final source = RuleSource.values
          .where((s) => s.name == r.source)
          .firstOrNull;
      if (source == null) continue;
      if (source == RuleSource.builtin) {
        if (!r.enabled) disabled.add(r.id);
        continue;
      }
      rules.add(
        PurifyRule(
          id: r.id,
          pattern: r.pattern,
          isRegex: r.isRegex,
          source: source,
          bookId: r.scope == 'book' ? r.bookId : null,
          enabled: r.enabled,
        ),
      );
    }
    return PurifyRules(rules, disabled);
  }

  /// 选中文字 → 净化此文字。[bookId] 为 null 时对所有书生效。重复添加同样的文字不会多出一条。
  /// 返回规则 id（撤销用）。
  Future<String?> addText(String text, {String? bookId}) async {
    final t = text.trim();
    if (t.isEmpty) return null;
    final dup =
        await (db.select(db.purifyRules)..where(
              (r) =>
                  r.deletedAt.isNull() &
                  r.pattern.equals(t) &
                  r.isRegex.equals(false) &
                  (bookId == null
                      ? r.scope.equals('global')
                      : r.bookId.equals(bookId)),
            ))
            .getSingleOrNull();
    if (dup != null) {
      if (!dup.enabled) await setEnabled(dup.id, true);
      return dup.id;
    }
    final id = const Uuid().v4();
    await db
        .into(db.purifyRules)
        .insert(
          d.PurifyRulesCompanion.insert(
            id: id,
            pattern: t,
            isRegex: false,
            scope: bookId == null ? 'global' : 'book',
            bookId: Value(bookId),
            source: RuleSource.user.name,
            updatedAt: _now(),
          ),
        );
    return id;
  }

  /// "这不是广告"：这本书里同样的文字以后不再隐藏。
  Future<void> allowTexts(
    Iterable<String> texts, {
    required String bookId,
  }) async {
    for (final raw in texts) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      final dup =
          await (db.select(db.purifyRules)..where(
                (r) =>
                    r.deletedAt.isNull() &
                    r.pattern.equals(t) &
                    r.bookId.equals(bookId) &
                    r.source.equals(RuleSource.allow.name),
              ))
              .getSingleOrNull();
      if (dup != null) continue;
      await db
          .into(db.purifyRules)
          .insert(
            d.PurifyRulesCompanion.insert(
              id: const Uuid().v4(),
              pattern: t,
              isRegex: false,
              scope: 'book',
              bookId: Value(bookId),
              source: RuleSource.allow.name,
              updatedAt: _now(),
            ),
          );
    }
  }

  /// 开关一条规则（包括内置规则）。
  Future<void> setEnabled(String id, bool enabled) async {
    if (builtinRules.any((b) => b.id == id)) {
      await db
          .into(db.purifyRules)
          .insertOnConflictUpdate(
            d.PurifyRulesCompanion.insert(
              id: id,
              pattern: id,
              isRegex: false,
              scope: 'global',
              source: RuleSource.builtin.name,
              enabled: Value(enabled),
              updatedAt: _now(),
            ),
          );
      return;
    }
    await (db.update(db.purifyRules)..where((r) => r.id.equals(id))).write(
      d.PurifyRulesCompanion(enabled: Value(enabled), updatedAt: Value(_now())),
    );
  }

  /// 删除用户添加的或自动识别的规则（内置规则只能关不能删）。
  Future<void> delete(String id) =>
      (db.update(db.purifyRules)..where((r) => r.id.equals(id))).write(
        d.PurifyRulesCompanion(
          deletedAt: Value(_now()),
          updatedAt: Value(_now()),
        ),
      );

  /// 生成目录时识别出的重复行：换成这本书新的自动规则。
  /// 已经有的同样文字保留原来的开关状态（用户关掉的不会被重新打开）。
  Future<void> replaceAutoRules(String bookId, List<String> lines) async {
    final keep = lines.map((l) => l.trim()).where((l) => l.isNotEmpty).toSet();
    await db.transaction(() async {
      final old =
          await (db.select(db.purifyRules)..where(
                (r) =>
                    r.deletedAt.isNull() &
                    r.bookId.equals(bookId) &
                    r.source.equals(RuleSource.auto.name),
              ))
              .get();
      final existing = {for (final r in old) r.pattern};
      for (final r in old) {
        if (!keep.contains(r.pattern)) await delete(r.id);
      }
      for (final t in keep.difference(existing)) {
        await db
            .into(db.purifyRules)
            .insert(
              d.PurifyRulesCompanion.insert(
                id: const Uuid().v4(),
                pattern: t,
                isRegex: false,
                scope: 'book',
                bookId: Value(bookId),
                source: RuleSource.auto.name,
                updatedAt: _now(),
              ),
            );
      }
    });
  }
}

/// 一本书适用的规则：用户 / 自动规则，加上被关掉的内置规则。
class PurifyRules {
  const PurifyRules(this.rules, this.disabledBuiltins);

  final List<PurifyRule> rules;
  final Set<String> disabledBuiltins;

  Purifier purifier({required bool enabled, bool showMarkers = false}) =>
      Purifier(
        rules: rules,
        disabledBuiltins: disabledBuiltins,
        enabled: enabled,
        showMarkers: showMarkers,
      );

  /// 规则有没有变（变了要重新排版）
  String get signature => [
    for (final r in rules) '${r.id}:${r.enabled}:${r.pattern}',
    for (final b in disabledBuiltins) '-$b',
  ].join('|');
}

final purifyRepositoryProvider = Provider<PurifyRepository>(
  (ref) => PurifyRepository(ref.watch(appDatabaseProvider)),
);

/// 用户加的规则（所有书的 + 每本书单独加的），带书名（实时更新）。
final allUserPurifyRulesProvider =
    StreamProvider<List<({PurifyRule rule, String? bookTitle})>>(
      (ref) => ref.watch(purifyRepositoryProvider).watchAllUserRules(),
    );

/// 一本书适用的净化规则（实时更新）。
final purifyRulesProvider = StreamProvider.family<PurifyRules, String>(
  (ref, bookId) => ref.watch(purifyRepositoryProvider).watch(bookId),
);
