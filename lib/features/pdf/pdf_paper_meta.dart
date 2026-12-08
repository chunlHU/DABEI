import '../notes/paper_meta.dart';
import 'engine/pdf_engine.dart';

/// 从 PDF 本身读出文献信息的草稿：文件里记的文档信息（标题、作者、主题、关键词、日期），
/// 加上第一页文字里的 DOI。离线、不联网；很多 PDF 记的是空的或者是排版软件的名字，只当参考。
Future<PaperMeta> readPaperMeta(PdfEngine engine) async {
  final info = await engine.info();
  String? firstText;
  for (var i = 0; i < engine.pageCount && i < 2; i++) {
    try {
      final t = await engine.pageText(i);
      if (t != null) {
        firstText = '${firstText ?? ''}\n${t.text}';
      }
    } catch (_) {
      // 取不到字就算了
    }
  }
  return paperMetaFromPdf(info, firstText);
}

/// 文档信息里明显不是标题、作者的（排版软件填的文件名、"untitled"、"Microsoft Word - xxx.docx"）不要
PaperMeta paperMetaFromPdf(PdfDocInfo info, String? firstPageText) {
  String? clean(String? s) {
    final t = s?.trim();
    if (t == null || t.isEmpty) return null;
    final lower = t.toLowerCase();
    if (lower == 'untitled' ||
        lower == 'unknown' ||
        lower.startsWith('microsoft word') ||
        RegExp(r'\.(docx?|pdf|tex|dvi|indd)$').hasMatch(lower)) {
      return null;
    }
    return t;
  }

  final authors = (clean(info.author) ?? '')
      .split(RegExp(r'\s*(?:;|；|、|\band\b|&)\s*'))
      .map((a) => a.trim())
      .where((a) => a.isNotEmpty)
      .toList();
  final doi =
      findDoi(info.subject) ?? findDoi(info.keywords) ?? findDoi(firstPageText);
  return PaperMeta(
    title: clean(info.title),
    authors: authors,
    year: info.created?.year.toString(),
    doi: doi,
  );
}
