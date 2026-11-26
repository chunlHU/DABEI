/// TXT 支持的编码。GBK / GB2312 统一按 GB18030 处理（GB18030 是它们的超集）。
enum TxtEncoding {
  utf8('utf-8', '通用 UTF-8'),
  utf16le('utf-16le', 'UTF-16 LE'),
  utf16be('utf-16be', 'UTF-16 BE'),
  gb18030('gb18030', '简体中文（GBK / GB18030）'),
  big5('big5', '繁体中文（Big5）');

  const TxtEncoding(this.id, this.label);

  /// 存进数据库的标识。
  final String id;

  /// 给用户看的名称（手动切换编码时使用）。
  final String label;

  /// 换行符占几个字节。
  int get unitSize => this == utf16le || this == utf16be ? 2 : 1;

  static TxtEncoding fromId(String id) =>
      values.firstWhere((e) => e.id == id, orElse: () => utf8);
}
