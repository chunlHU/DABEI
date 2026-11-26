import 'package:dabeidushu/features/purify/purifier.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/txt/chapter_rules.dart';
import 'package:dabeidushu/features/txt/txt_paragraphs.dart';
import 'package:dabeidushu/features/txt/txt_reader.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';

/// 把整个样本读成内容块（像章节标题的段落按标题，标题不参与净化）
Future<List<ContentBlock>> _blocks(String name) async {
  final src = await TxtSource.open('${TxtFixtures.dir}/$name.txt');
  final w = await readTxtRange(src, src.bomLength, src.length);
  final paras = ParagraphTidy().tidy(w.lines);
  return [
    for (final p in paras)
      TextBlock(
        offset: p.offset,
        text: p.text,
        style: matchTitle(p.text) != null ? BlockStyle.title : BlockStyle.body,
      ),
  ];
}

void main() {
  test('内置规则：注入的广告清除 ≥ 95%，段尾广告删掉后正文一字不差，诱饵句一句不删', () async {
    final blocks = await _blocks('ads_injected');
    final exp = TxtFixtures.expected('ads_injected');
    final ads = (exp['ads'] as List).cast<Map<String, dynamic>>();
    final r = Purifier().purify(blocks);
    final removed = r.removed.toSet();
    final textAt = {
      for (final b in blocks.whereType<TextBlock>()) b.offset: b.text,
    };

    var hit = 0;
    final missed = <String>[];
    for (final a in ads) {
      final offset = a['offset'] as int;
      if (a['kind'] == 'line') {
        if (removed.contains(offset)) {
          hit++;
        } else {
          missed.add(a['text'] as String);
        }
      } else {
        // 段尾广告：offset 是所在段落（所在行）的位置
        final para = textAt.keys.lastWhere((o) => o <= offset);
        if (r.edited[para] == (a['clean'] as String).trim()) {
          hit++;
        } else {
          missed.add('${a['text']} → ${r.edited[para]}');
        }
      }
    }
    expect(hit / ads.length, greaterThanOrEqualTo(0.95), reason: '漏掉：$missed');

    // 误删 0：删掉 / 改动的只能是广告
    final adLines = {
      for (final a in ads)
        if (a['kind'] == 'line') a['offset'] as int,
    };
    expect(removed.difference(adLines), isEmpty, reason: '误删整段');
    for (final MapEntry(key: o, value: _) in r.edited.entries) {
      expect(
        ads.any(
          (a) =>
              a['kind'] == 'inline' &&
              textAt.keys.lastWhere((x) => x <= (a['offset'] as int)) == o,
        ),
        isTrue,
        reason: '误改：${textAt[o]}',
      );
    }
    final keep = (exp['keep'] as List).cast<Map<String, dynamic>>();
    final remaining = r.blocks
        .whereType<TextBlock>()
        .map((b) => b.text)
        .toSet();
    for (final k in keep) {
      expect(remaining, contains(k['text']), reason: '诱饵句被删');
    }
  });

  test('内置规则对所有其他样本：一个字都不删（误删 0）', () async {
    for (final name in TxtFixtures.names()) {
      const skip = {'ads_injected', 'ads_repeat', 'empty_file'};
      if (skip.contains(name)) continue;
      final r = Purifier().purify(await _blocks(name));
      expect(r.removed, isEmpty, reason: '$name 误删整段');
      expect(r.edited, isEmpty, reason: '$name 误改：${r.edited.values.take(3)}');
    }
  });

  test('用户规则：选中的文字全书删掉；删完只剩标点的段落整段去掉；段内样式片段跟着移位', () {
    const blocks = <ContentBlock>[
      TextBlock(offset: 0, text: '第一章', style: BlockStyle.title),
      TextBlock(offset: 10, text: '正文一句。【某某书屋】'),
      TextBlock(offset: 30, text: '【某某书屋】'),
      TextBlock(
        offset: 50,
        text: '前面【某某书屋】后面加粗',
        runs: [StyledRun(10, 12, RunStyle(bold: true))],
      ),
    ];
    final p = Purifier(
      rules: const [
        PurifyRule(id: 'u1', pattern: '【某某书屋】', source: RuleSource.user),
      ],
    );
    final r = p.purify(blocks);
    expect(r.removed, [30]);
    final texts = r.blocks.whereType<TextBlock>().map((b) => b.text).toList();
    expect(texts, ['第一章', '正文一句。', '前面后面加粗']);
    final last = r.blocks.last as TextBlock;
    expect(
      last.text.substring(last.runs.single.start, last.runs.single.end),
      '加粗',
    );
    expect(last.offset, 50, reason: '位置不变');
  });

  test('原文本来就只有符号的段落（"※※※""……""* * *"分隔）照常显示，不出错（处理不好整章都显示不出来）', () {
    const blocks = <ContentBlock>[
      TextBlock(offset: 0, text: '※※※'),
      TextBlock(offset: 4, text: '张援朝的儿媳临产了，已经进了分娩室。'),
      TextBlock(offset: 30, text: '……'),
      TextBlock(offset: 33, text: '* * *'),
    ];
    for (final markers in [false, true]) {
      final p = Purifier(showMarkers: markers);
      final r = p.purify(blocks);
      expect(r.blocks, blocks, reason: '一个字都不动');
      final c = p.apply(
        const SectionContent(index: 0, start: 0, end: 40, blocks: blocks),
      );
      expect(c.blocks, blocks);
    }
    // 有用户规则、而这一段只有符号：也不出错，不删
    final p = Purifier(
      rules: const [
        PurifyRule(id: 'u1', pattern: '【某某书屋】', source: RuleSource.user),
      ],
    );
    expect(p.purify(blocks).blocks, blocks);
  });

  test('章节标题不净化；关闭净化时原样返回', () {
    const blocks = <ContentBlock>[
      TextBlock(
        offset: 0,
        text: '第一章 天才一秒记住本站地址：abc.com',
        style: BlockStyle.title,
      ),
      TextBlock(offset: 40, text: '天才一秒记住本站地址：abcdef.com'),
    ];
    expect(Purifier().purify(blocks).removed, [40]);
    expect(Purifier(enabled: false).purify(blocks).blocks, same(blocks));
    expect(
      Purifier(disabledBuiltins: {for (final b in builtinRules) b.id})
          .purify(blocks)
          .removed,
      isEmpty,
    );
  });

  test('安全阀：一条规则在一章删掉超过 20% 的字时不生效', () {
    final blocks = <ContentBlock>[
      for (var i = 0; i < 20; i++)
        TextBlock(offset: i * 100, text: '他说：好的，${'正文' * 20}。'),
    ];
    // 写错的规则：几乎每段都有的"他说"
    final r = Purifier(
      rules: const [
        PurifyRule(id: 'bad', pattern: '他说：好的，', source: RuleSource.user),
      ],
    ).purify(blocks);
    expect(r.edited, isNotEmpty, reason: '删得少时生效');
    final r2 = Purifier(
      rules: [
        PurifyRule(
          id: 'bad',
          pattern: '他说：好的，${'正文' * 20}。',
          source: RuleSource.user,
        ),
      ],
    ).purify(blocks);
    expect(r2.removed, isEmpty, reason: '整章都被删光时不生效');
  });

  test('正则规则写错不会崩溃（忽略这条）', () {
    final p = Purifier(
      rules: const [
        PurifyRule(
          id: 'x',
          pattern: '([',
          isRegex: true,
          source: RuleSource.user,
        ),
      ],
    );
    expect(p.isNoop, isFalse);
    expect(
      p.purify(const [TextBlock(offset: 0, text: '正文')]).blocks.single,
      isA<TextBlock>(),
    );
  });

  test('网址的中文写法、全角点也能认出；普通的小数和英文缩写不算', () {
    final p = Purifier();
    bool removes(String s) =>
        p.purify([TextBlock(offset: 0, text: s)]).removed.isNotEmpty;
    expect(removes('www点abcdef点com 最快更新，无弹窗广告'), isTrue);
    expect(removes('最新章节请访问：ｗｗｗ．abcdef．com'), isTrue);
    expect(removes('圆周率约等于3.14，请记住。'), isFalse);
    expect(removes('Mr. Smith 请访问了我们。'), isFalse);
    expect(removes('他在信里写道：请访问城东的药铺，那里有人等你。'), isFalse);
    expect(const Size(1, 1), isNotNull);
  });

  test('广告特征：不在规则里、也不重复的广告能认出来；对话和叙述句、诱饵句不算', () {
    final p = Purifier();
    bool removes(String s) =>
        p.purify([TextBlock(offset: 0, text: s)]).removed.isNotEmpty;
    for (final ad in [
      '青青书店欢迎您',
      '本店欢迎您，满100减20',
      '淘宝搜索：墨香旗舰店',
      '加微信abc123领取全本',
      '扫码关注，免费阅读全本',
      '★★★本站更新最快★★★',
      '客服电话：13800138000',
      '书友群：123456789',
    ]) {
      expect(removes(ad), isTrue, reason: ad);
    }
    for (final text in [
      '“欢迎光临！”伙计笑着迎上来。',
      '伙计笑着说了一句欢迎光临。',
      '她把那张月票夹在书页之间，说是留个纪念。',
      '书院新开了一个公众号，每天推送一篇旧文章，林远偶尔会翻一翻。',
      '他走进城东的书屋，买了一本旧书。',
      '那年他十八岁，第一次离开家乡。',
    ]) {
      expect(removes(text), isFalse, reason: text);
    }
  });

  test('显示标记：整段广告换成"广"字标记（连着的合成一个），原文保存在标记里', () {
    const blocks = <ContentBlock>[
      TextBlock(offset: 0, text: '正文第一段，平平常常的一句话。'),
      TextBlock(offset: 20, text: '天才一秒记住本站地址：abcdef.com'),
      TextBlock(offset: 50, text: '加入书友QQ群：123456789'),
      TextBlock(offset: 80, text: '正文第二段。'),
    ];
    final r = Purifier(showMarkers: true).purify(blocks);
    expect(r.blocks.map((b) => b.runtimeType), [
      TextBlock,
      HiddenBlock,
      TextBlock,
    ]);
    final h = r.blocks[1] as HiddenBlock;
    expect(h.offset, 20);
    expect(h.hidden.text, '天才一秒记住本站地址：abcdef.com\n加入书友QQ群：123456789');
    expect(r.removed, [20, 50]);
  });

  test('显示标记：段内广告换成一个标记字符，前后正文和样式片段都在', () {
    const text = '前面的正文（最新章节请访问 www.abcdef.com）后面加粗';
    const b = TextBlock(
      offset: 0,
      text: text,
      runs: [StyledRun(text.length - 2, text.length, RunStyle(bold: true))],
    );
    final r = Purifier(showMarkers: true).purify([b]);
    final out = r.blocks.single as TextBlock;
    expect(out.text, '前面的正文$objectCharacter后面加粗');
    final marker = out.runs.firstWhere((x) => x.hidden != null);
    expect(out.text.substring(marker.start, marker.end), objectCharacter);
    expect(marker.hidden!.text, '（最新章节请访问 www.abcdef.com）');
    final bold = out.runs.firstWhere((x) => x.style.bold);
    expect(out.text.substring(bold.start, bold.end), '加粗');
  });

  test('"这不是广告"：恢复的文字以后不再隐藏（整段和段内都算）', () {
    const blocks = <ContentBlock>[
      TextBlock(offset: 0, text: '青青书店欢迎您'),
      TextBlock(offset: 10, text: '前面的正文（最新章节请访问 www.abcdef.com）后面'),
    ];
    final p = Purifier(
      showMarkers: true,
      rules: const [
        PurifyRule(id: 'a1', pattern: '青青书店欢迎您', source: RuleSource.allow),
        PurifyRule(
          id: 'a2',
          pattern: '（最新章节请访问 www.abcdef.com）',
          source: RuleSource.allow,
        ),
      ],
    );
    final r = p.purify(blocks);
    expect(r.removed, isEmpty);
    expect(r.edited, isEmpty);
  });
}
