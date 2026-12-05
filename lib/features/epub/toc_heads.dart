import '../reader/render/content.dart';
import '../txt/chapter_rules.dart';
import 'epub_book.dart';
import 'xhtml_converter.dart';

/// 按目录找出章节标题：目录项指向的位置后面几段里，文字和目录标题对得上的那一段。
///
/// 有的书把好几章放在一个文件里（只有第一章在文件开头），有的书章节名前面还有书名、
/// 插图之类，章节名也不一定用 `<h1>`–`<h3>`；只看"文件开头的标题"会漏掉它们。
/// 找到的段落按章节标题显示（标题样式不是默认时加装饰），不在文件开头的从新的一页开始。
ConvertedChapter markTocHeads(
  ConvertedChapter ch,
  Iterable<EpubTocEntry> entries,
) {
  if (entries.isEmpty) return ch;
  final blocks = List<ContentBlock>.of(ch.blocks);
  var changed = false;
  for (final e in entries) {
    final target = _norm(e.title);
    if (target.isEmpty) continue;
    final at = e.fragment == null ? 0 : ch.anchors[e.fragment];
    if (at == null) continue;
    var i = 0;
    while (i < blocks.length && blocks[i].offset < at) {
      i++;
    }
    // 往后看几段：跳过空段、图片、书名之类的短行；碰到长段落（正文）就停
    for (var seen = 0; i < blocks.length && seen < 5; i++) {
      final b = blocks[i];
      if (b is! TextBlock) continue;
      seen++;
      if (b.style.role == BlockRole.title && b.style.chapterHead) break;
      final text = _norm(b.text);
      if (text.isEmpty) {
        seen--;
        continue;
      }
      if (text.length > target.length + 40) break;
      var parts = 0;
      if (text == target ||
          (text.startsWith(target) && matchTitle(b.text) != null)) {
        parts = 1;
      } else if (target.startsWith(text) &&
          i + 1 < blocks.length &&
          blocks[i + 1] is TextBlock &&
          text + _norm((blocks[i + 1] as TextBlock).text) == target) {
        // "第一章" 和 "掉进兔子洞" 分成了两段
        parts = 2;
      }
      if (parts == 0) continue;
      // 文件开头已经是章节标题（按原来的规则就会装饰）时不用改
      final first = blocks.indexWhere((x) => x is TextBlock);
      if (i == first && b.style.role == BlockRole.title) break;
      for (var k = 0; k < parts; k++) {
        final x = blocks[i + k] as TextBlock;
        blocks[i + k] = TextBlock(
          offset: x.offset,
          text: x.text,
          runs: x.runs,
          style: k == 0
              ? x.style.asTitle(
                  chapterHead: true,
                  breakBefore: at > 0 && i > first,
                )
              : x.style.asTitle(),
        );
      }
      changed = true;
      break;
    }
  }
  return changed ? ConvertedChapter(blocks, ch.anchors, ch.length) : ch;
}

/// 比较标题用：去掉空白和标点，英文转小写
String _norm(String s) =>
    s.replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '').toLowerCase();
