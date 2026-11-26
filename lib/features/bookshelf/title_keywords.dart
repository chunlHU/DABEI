/// 书脊上放不下长书名时，先取书名的关键部分：
/// 去掉括号里的说明、"精校版""全集"这类后缀、副标题（冒号、破折号后面的）、书名号；
/// 去掉后什么都不剩时用原来的书名。
String spineTitle(String title) {
  var t = title.trim();
  // 括号里的：（精校版）【完结】[TXT] (修订本)
  t = t.replaceAll(RegExp(r'[（(【\[〔［][^）)】\]〕］]*[）)】\]〕］]'), '');
  // 书名号本身去掉，里面的字留着
  t = t.replaceAll(RegExp(r'[《》〈〉「」『』]'), '');
  // 副标题
  final sub = RegExp(r'\s*(：|:|——|—|--| - |·)\s*').firstMatch(t);
  if (sub != null && sub.start > 0) t = t.substring(0, sub.start);
  // 常见的版本、来源后缀
  const suffixes = [
    '精校版',
    '精校',
    '校对版',
    '完整版',
    '全本',
    '全集',
    '完结',
    '典藏版',
    '修订版',
    '插图本',
    '最新版',
    '珍藏版',
    '足本',
    '无删减',
    'txt',
    'TXT',
    'epub',
    'EPUB',
  ];
  var changed = true;
  while (changed) {
    changed = false;
    for (final s in suffixes) {
      if (t.length > s.length && t.endsWith(s)) {
        t = t.substring(0, t.length - s.length).trimRight();
        changed = true;
      }
    }
    // 末尾的"作者：xxx""by xxx"
    final by = RegExp(r'\s*(作者[:：]?|by\s).*$', caseSensitive: false);
    final m = by.firstMatch(t);
    if (m != null && m.start > 0) {
      t = t.substring(0, m.start);
      changed = true;
    }
  }
  t = t.replaceAll(RegExp(r'[\s_\-·.]+$'), '').trim();
  return t.isEmpty ? title.trim() : t;
}
