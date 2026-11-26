import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../settings/reader_settings.dart';
import 'purifier.dart';
import 'purify_repository.dart';

/// 净化规则管理：总开关（一键显示原文）、内置规则、本书自动识别的、我添加的；可以开关、删除。
class PurifyRulesPage extends ConsumerWidget {
  const PurifyRulesPage({super.key, this.bookId});

  /// 当前在读的书（显示这本书的自动规则和"本书"规则）；从"我的"打开时为 null，
  /// 显示所有书通用的，以及每本书里单独加的（标上书名）
  final String? bookId;

  static final _builtinNames = {
    'builtin:url-line': (S.builtinUrlLine, S.builtinUrlLineHint),
    'builtin:promo-line': (S.builtinPromoLine, S.builtinPromoLineHint),
    'builtin:inline': (S.builtinInline, S.builtinInlineHint),
    'builtin:ad-feature': (S.builtinAdFeature, S.builtinAdFeatureHint),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(readerSettingsProvider).value;
    final rules = ref.watch(purifyRulesProvider(bookId ?? '')).value;
    final everyBook = bookId == null
        ? ref.watch(allUserPurifyRulesProvider).value
        : null;
    final repo = ref.read(purifyRepositoryProvider);
    if (settings == null || rules == null) {
      return Scaffold(appBar: AppBar(title: Text(S.purifyRules)));
    }
    final auto = rules.rules.where((r) => r.source == RuleSource.auto).toList();
    // 从"我的"打开：每本书里单独加的也列出来，标上书名
    final titles = {
      for (final e
          in everyBook ?? const <({PurifyRule rule, String? bookTitle})>[])
        e.rule.id: e.bookTitle,
    };
    final listed = everyBook == null
        ? rules.rules
        : [for (final e in everyBook) e.rule];
    final user = listed.where((r) => r.source == RuleSource.user).toList();
    final allowed = listed.where((r) => r.source == RuleSource.allow).toList();
    String scopeOf(PurifyRule r) => r.bookId == null
        ? S.purifyScopeLabelAll
        : bookId != null
        ? S.purifyScopeLabelBook
        : S.purifyScopeLabelOf(titles[r.id]);

    Widget header(String text, [String? hint]) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          if (hint != null) Text(hint, style: theme.textTheme.bodySmall),
        ],
      ),
    );

    Widget empty(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(text, style: theme.textTheme.bodySmall),
    );

    Widget ruleTile(PurifyRule r, {String? scope}) => ListTile(
      title: Text(r.pattern, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: scope == null ? null : Text(scope),
      leading: Switch(
        value: r.enabled,
        onChanged: settings.purify
            ? (v) => unawaited(repo.setEnabled(r.id, v))
            : null,
      ),
      trailing: IconButton(
        tooltip: S.purifyDelete,
        icon: const Icon(Icons.delete_outline),
        onPressed: () => unawaited(repo.delete(r.id)),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(S.purifyRules)),
      body: ListView(
        children: [
          SwitchListTile(
            title: Text(S.purifyEnabled),
            subtitle: Text(S.purifyEnabledHint),
            value: settings.purify,
            onChanged: (v) => unawaited(
              ref
                  .read(readerSettingsProvider.notifier)
                  .change((s) => s.copyWith(purify: v)),
            ),
          ),
          const Divider(height: 1),
          header(S.purifyBuiltin),
          for (final b in builtinRules)
            SwitchListTile(
              title: Text(_builtinNames[b.id]?.$1 ?? b.id),
              subtitle: Text(_builtinNames[b.id]?.$2 ?? ''),
              value: !rules.disabledBuiltins.contains(b.id),
              onChanged: settings.purify
                  ? (v) => unawaited(repo.setEnabled(b.id, v))
                  : null,
            ),
          if (bookId != null) ...[
            header(S.purifyAuto, S.purifyAutoHint),
            if (auto.isEmpty) empty(S.purifyAutoEmpty),
            for (final r in auto) ruleTile(r),
          ],
          header(S.purifyUser),
          if (user.isEmpty) empty(S.purifyUserEmpty),
          for (final r in user) ruleTile(r, scope: scopeOf(r)),
          if (allowed.isNotEmpty) ...[
            header(S.purifyAllowed),
            for (final r in allowed) ruleTile(r, scope: scopeOf(r)),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
