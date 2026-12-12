import 'content.dart';

/// 一章结尾要不要画章末装饰（"本章已读完"、印章、读到哪了）。
///
/// 只有真正读完一段正文才画。不是正文的地方画了反而像出错：
/// - 封面、插图页、整本都是图片的 MOBI（每页一个"章节"）：没有几个字；
/// - 扉页、结尾页（整页上下居中的）、只有几行的献词页；
/// - 目录页：大部分段落就是目录里的章节名；
/// - 版权页：有 ISBN、CIP 这类字样。
///
/// [blocks] 是一整章的内容（超长章节拆成几节时也按整章算，免得最后一小节字少被漏掉），
/// [tocTitles] 是书的目录里的章节名（TXT 没有，传空）。
bool wantsChapterEnd(
  Iterable<ContentBlock> blocks, {
  Iterable<String> tocTitles = const [],
}) {
  final titles = {for (final t in tocTitles) _squash(t)}..remove('');
  var prose = 0;
  var paragraphs = 0;
  var tocLike = 0;
  var allCentered = true;
  final head = StringBuffer();
  for (final b in blocks) {
    if (b is! TextBlock) continue;
    final text = _squash(b.text);
    if (text.isEmpty) continue;
    if (!b.style.centerPage) allCentered = false;
    paragraphs++;
    if (_isTocLine(text, titles)) tocLike++;
    if (b.generated || b.style.role != BlockRole.body) continue;
    prose += text.length;
    if (head.length < 4000) head.write(text);
  }
  if (paragraphs == 0 || allCentered) return false;
  if (prose < minProseChars) return false;
  // 一半以上的段落是目录里的章节名：这是目录页
  if (paragraphs >= 4 && tocLike * 2 >= paragraphs) return false;
  if (_copyright.hasMatch(head.toString())) return false;
  return true;
}

/// 目录页上的一行：就是某个章节名，或者章节名前后带页码、点线（"第一章 风起……3"）
bool _isTocLine(String text, Set<String> titles) {
  if (titles.contains(text)) return true;
  if (text.length > 60 || titles.length > 3000) return false;
  for (final t in titles) {
    if (text.length <= t.length + 12 &&
        (text.startsWith(t) || text.endsWith(t))) {
      return true;
    }
  }
  return false;
}

/// 正文少于这么多字（不算标题）就不是一章正文：封面、扉页、献词、插图页
const minProseChars = 60;

// ISBN、CIP 区分大小写：不区分时英文正文里的 principal、participate 也会命中，
// 整章被当成版权页，章末不画（比较前去掉了空白，词和词连在一起，所以不能按词界判断）
final _copyright = RegExp(r'ISBN|CIP(?![A-Z])|版权所有|侵权必究|图书在版编目');

/// 去掉空白和图片占位符，比较时不受排版影响
String _squash(String s) => s.replaceAll(RegExp(r'[\s　￼]+'), '');
