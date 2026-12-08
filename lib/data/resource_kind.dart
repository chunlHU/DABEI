import 'database.dart';

/// 资源类型：书籍、文献（论文、报告）、网页。
///
/// 存在 `books.kind`；没设过时按格式算：HTML 是网页，其他都是书籍（PDF 导入时会问一次）。
/// 文献才有"文献信息"；AI 问答防剧透默认只对书籍开。
enum ResourceKind {
  book('书籍'),
  paper('文献'),
  web('网页');

  const ResourceKind(this.label);

  /// 书架分组用的名字（中文是源头，界面上经 builtinLabel 翻译）
  final String label;

  static ResourceKind of(Book b) => switch (b.kind) {
    'book' => book,
    'paper' => paper,
    'web' => web,
    _ => b.format == 'html' ? web : book,
  };
}
