import 'dart:typed_data';

/// 用户自己添加的字体文件：看是不是字体（TTF / OTF / TTC），读出字体名。
///
/// 只读文件头和 name 表，不解析字形；真正能不能用，以加载进引擎是否成功为准。
class FontFileInfo {
  const FontFileInfo({required this.extension, this.name});

  /// 存到本地用的扩展名（.ttf / .otf / .ttc）
  final String extension;

  /// 字体里写的名字（优先中文），读不到为 null
  final String? name;

  /// 不是 TTF / OTF / TTC 时返回 null
  static FontFileInfo? parse(Uint8List bytes) {
    if (bytes.length < 12) return null;
    final data = ByteData.sublistView(bytes);
    final tag = data.getUint32(0);
    var offset = 0;
    final String ext;
    if (tag == 0x74746366) {
      // 'ttcf'：字体集合，名字取第一个字体的
      if (bytes.length < 16 || data.getUint32(8) == 0) return null;
      offset = data.getUint32(12);
      ext = '.ttc';
    } else if (tag == 0x4F54544F) {
      ext = '.otf'; // 'OTTO'
    } else if (tag == 0x00010000 || tag == 0x74727565) {
      ext = '.ttf'; // 1.0 或 'true'（老式苹果字体）
    } else {
      return null;
    }
    String? name;
    try {
      name = _familyName(data, offset);
    } catch (_) {
      // name 表坏了也能用，名字用文件名
    }
    return FontFileInfo(extension: ext, name: name);
  }

  static String? _familyName(ByteData data, int fontOffset) {
    final tables = data.getUint16(fontOffset + 4);
    int? nameAt;
    for (var i = 0; i < tables; i++) {
      final rec = fontOffset + 12 + i * 16;
      if (data.getUint32(rec) == 0x6E616D65) {
        nameAt = data.getUint32(rec + 8); // 'name'
        break;
      }
    }
    if (nameAt == null) return null;
    final count = data.getUint16(nameAt + 2);
    final strings = nameAt + data.getUint16(nameAt + 4);
    // 名字的优先顺序：简体中文、繁体中文、英文、其他；同一种语言里"字体族名（16）"比"族名（1）"好，
    // 族名比全名（4）好（全名常带"Regular"）
    String? best;
    var bestScore = -1;
    for (var i = 0; i < count; i++) {
      final rec = nameAt + 6 + i * 12;
      final platform = data.getUint16(rec);
      final lang = data.getUint16(rec + 4);
      final id = data.getUint16(rec + 6);
      final len = data.getUint16(rec + 8);
      final at = strings + data.getUint16(rec + 10);
      if (id != 1 && id != 4 && id != 16) continue;
      // 只读 Unicode 编码的（Windows 平台、Unicode 平台），都是 UTF-16BE
      if (platform != 3 && platform != 0) continue;
      final units = [
        for (var k = 0; k + 1 < len; k += 2) data.getUint16(at + k),
      ];
      final text = String.fromCharCodes(units).trim();
      if (text.isEmpty) continue;
      final langScore = switch (lang) {
        0x0804 || 0x1004 => 300, // 简体（大陆、新加坡）
        0x0404 || 0x0C04 || 0x1404 => 200, // 繁体
        0x0409 => 100,
        _ => 0,
      };
      final idScore = switch (id) {
        16 => 3,
        1 => 2,
        _ => 1,
      };
      final score = langScore + idScore;
      if (score > bestScore) {
        bestScore = score;
        best = text;
      }
    }
    return best;
  }
}
