import 'dart:convert';

/// 书和笔记的标签存成 JSON 字符串数组。

List<String> decodeTags(String? json) {
  if (json == null || json.isEmpty) return const [];
  try {
    final v = jsonDecode(json);
    if (v is! List) return const [];
    return [
      for (final t in v)
        if (t is String && t.trim().isNotEmpty) t.trim(),
    ];
  } on FormatException {
    return const [];
  }
}

/// 去掉空的、重复的，最多 20 个、每个最多 20 个字（和服务器的限制一致）
String encodeTags(Iterable<String> tags) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in tags) {
    var t = raw.trim();
    if (t.isEmpty) continue;
    if (t.length > 20) t = t.substring(0, 20);
    if (seen.add(t)) out.add(t);
    if (out.length == 20) break;
  }
  return jsonEncode(out);
}

/// 从同步数据里读标签（不是字符串数组时返回 null，表示"没有这个字段"——旧版 App 传来的）
List<String>? tagsFromSync(Object? v) {
  if (v is! List) return null;
  return [
    for (final t in v)
      if (t is String) t,
  ];
}
