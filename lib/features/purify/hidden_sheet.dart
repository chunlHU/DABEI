import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../reader/render/content.dart';

/// 点"广"字标记弹出的面板：显示被隐藏的原文；返回 true 表示读者选了"这不是广告"。
Future<bool?> showHiddenSheet(BuildContext context, HiddenText hidden) =>
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(S.hiddenTitle, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(S.hiddenHint, style: theme.textTheme.bodySmall),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * 0.4,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: SelectableText(hidden.text),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(S.hiddenRestore),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(S.close),
                ),
              ],
            ),
          ),
        );
      },
    );
