import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';

/// 我的 → 常见问题：问题一条一条列出来，点开看回答。
/// 内容写在文案里（三种语言），以后改问答只改 strings_zh_hans.dart / strings_en.dart。
class FaqPage extends StatelessWidget {
  const FaqPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final qs = S.faqQuestions, as = [...S.faqAnswers];
    if (Platform.isIOS) {
      // 第 4 条（换手机、重装）和第 8 条（听书没声音）的回答讲的是安卓的做法
      as[3] = S.faqDataIos;
      as[7] = S.faqTtsIos;
    }
    return Scaffold(
      appBar: AppBar(title: Text(S.aboutFaq)),
      body: ListView(
        padding: tabletListPadding(
          context,
          const EdgeInsets.fromLTRB(20, 8, 20, 32),
        ),
        children: [
          Material(
            color: p.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: p.hairline, width: hairlineWidth * 1.5),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < qs.length && i < as.length; i++) ...[
                  if (i > 0) const Divider(height: hairlineWidth, indent: 16),
                  Theme(
                    // 展开时不画上下两条分隔线（外面已经有了）
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      expandedAlignment: Alignment.centerLeft,
                      title: Text(
                        qs[i],
                        style: TextStyle(fontSize: 15, color: p.ink),
                      ),
                      children: [
                        Text(
                          as[i],
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.6,
                            color: p.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
