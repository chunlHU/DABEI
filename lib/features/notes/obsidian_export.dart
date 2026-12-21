import '../../data/database.dart';
import '../bookshelf/library.dart';
import '../purify/purifier.dart' show objectCharacter;
import 'note_labels.dart';
import 'note_repository.dart';
import 'note_sheet.dart' show formatDuration;
import 'paper_meta.dart';

// 导出到 Obsidian：一个文件夹，每本书一个文件、每条笔记一个文件，笔记之间用 [[链接]] 连起来。
// 这里只生成文件内容（方便测试）；打包、保存、分享在 note_export.dart。

/// 导出包里的根文件夹（解压后用 Obsidian 打开这个文件夹）
const vaultRoot = '大备读书笔记';

/// 导出用的一本书的信息
class ExportBook {
  const ExportBook({required this.book, this.percent});

  final Book book;

  /// 阅读进度（0–1）
  final double? percent;
}

/// 导出包里的一个文件
typedef VaultFile = ({String path, String content});

/// 一条不在这次导出里的关联：[note] 是导出的那条，[other] 是没导出的那条（关联的方向不限）
typedef BrokenLink = ({NoteWithBook note, NoteWithBook other});

String _two(int v) => v.toString().padLeft(2, '0');
String _dateTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';
}

/// 文件名里不能有的字符（Windows、安卓、Obsidian 链接里不认的）
String safeFileName(String s) {
  final t = s
      .replaceAll(RegExp(r'[\\/:*?"<>|#^\[\]\n\r\t]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return t.isEmpty ? '未命名' : t;
}

/// YAML 里的字符串（加引号、转义）
String _yaml(String s) =>
    '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

String _head(String s, int n) => s.length > n ? s.substring(0, n) : s;

String _quoteText(Note n) =>
    n.quote.replaceAll(objectCharacter, '').replaceAll('\r', '').trim();

/// 列表、关联里显示的一行：原文开头；PDF 笔记是页码（加上原文誊写的开头）
String _labelOf(Note n) {
  final q = _quoteText(n).replaceAll('\n', ' ');
  if (!(n.anchor?.isPdfImage ?? false)) return q;
  return q.isEmpty ? _pdfLabel(n) : '${_pdfLabel(n)} $q';
}

/// PDF 笔记的原文是图片：导出包里放在"附件"文件夹，笔记里嵌进去
String vaultImagePath(Note n) => '$vaultRoot/附件/${n.id}.png';

/// PDF 笔记（原文是图片）的说法："第 3 页 · 摘录"
String _pdfLabel(Note n) {
  final page = (n.anchor?.pdf?.page ?? 0) + 1;
  final tag = n.tagList.firstOrNull;
  return tag == null ? '第 $page 页' : '第 $page 页 · $tag';
}

/// 一条笔记的文件名（不带 .md）："书名 · 原文开头 (编号前 6 位)"。
/// 原文选定后不会变，所以每次导出文件名都一样，再导出到同一个文件夹会覆盖成新的，链接不会断。
/// PDF 笔记的原文誊写以后还会改：用页码起名
String noteFileName(Note n, Book? book) {
  final head = n.anchor?.isPdfImage ?? false
      ? _pdfLabel(n)
      : _quoteText(n).replaceAll('\n', ' ');
  final short = head.length > 16 ? head.substring(0, 16) : head;
  final title = book?.title ?? '笔记';
  return safeFileName('$title · $short (${_head(n.id, 6)})');
}

/// 一本书的文件名（不带 .md）；同名的书后面加指纹前几位区分
Map<String, String> bookFileNames(Iterable<Book> books) {
  final byName = <String, List<Book>>{};
  for (final b in books) {
    (byName[safeFileName(b.title)] ??= []).add(b);
  }
  return {
    for (final MapEntry(key: name, value: list) in byName.entries)
      for (final b in list)
        b.id: list.length == 1 ? name : '$name (${_head(b.fingerprint, 6)})',
  };
}

/// 这次导出的笔记里，有哪些关联的另一头不在这次导出里（导出前提醒）
List<BrokenLink> brokenLinks({
  required List<NoteWithBook> notes,
  required List<NoteLink> links,
  required Map<String, NoteWithBook> everything,
}) {
  final ids = {for (final n in notes) n.note.id};
  final byId = {for (final n in notes) n.note.id: n};
  final out = <BrokenLink>[];
  final seen = <(String, String)>{};
  for (final l in links) {
    for (final (mine, theirs) in [
      (l.fromNote, l.toNote),
      (l.toNote, l.fromNote),
    ]) {
      if (!ids.contains(mine) || ids.contains(theirs)) continue;
      final other = everything[theirs];
      if (other == null || !seen.add((mine, theirs))) continue;
      out.add((note: byId[mine]!, other: other));
    }
  }
  return out;
}

/// 生成导出包里的文件：每本书一个、每条笔记一个。
///
/// [links] 是全部有效的关联；导出的笔记"链接到"的笔记都写成 [[链接]]——另一头这次没导出时，
/// Obsidian 里显示成没连上的链接，以后把那条也导出到同一个文件夹就自动连上（文件名每次都一样）。
/// [everything] 用来找没导出的那条笔记的文件名。[chapterOf] 返回笔记所在的章节名（笔记里存了快照的优先用快照）。
List<VaultFile> buildVault({
  required List<NoteWithBook> notes,
  required Map<String, ExportBook> books,
  required List<NoteLink> links,
  required Map<String, NoteWithBook> everything,
  required DateTime now,
  String? Function(Note note)? chapterOf,
}) {
  final bookNames = bookFileNames([
    for (final b in books.values) b.book,
    for (final n in everything.values)
      if (n.book != null && !books.containsKey(n.book!.id)) n.book!,
  ]);
  String fileOf(NoteWithBook n) => noteFileName(n.note, n.book);
  String chapter(Note n) => n.anchor?.chapter ?? chapterOf?.call(n) ?? '';
  final outgoing = <String, List<String>>{};
  for (final l in links) {
    (outgoing[l.fromNote] ??= []).add(l.toNote);
  }
  final files = <VaultFile>[];

  // 每条笔记
  for (final item in notes) {
    final n = item.note;
    final b = item.book;
    final a = n.anchor;
    final out = StringBuffer()..writeln('---');
    out.writeln('id: ${n.id}');
    if (b != null) {
      out.writeln(
        'book: ${_yaml('[[${bookNames[b.id] ?? safeFileName(b.title)}]]')}',
      );
      if ((b.author ?? '').trim().isNotEmpty) {
        out.writeln('author: ${_yaml(b.author!.trim())}');
      }
      out.writeln('fingerprint: ${b.fingerprint}');
      if (PaperMeta.decode(b.paperMeta)?.effectiveCitekey case final key?) {
        out.writeln('citekey: ${_yaml(key)}');
      }
    }
    if (a?.pdf case final pdf?) out.writeln('page: ${pdf.page + 1}');
    final ch = chapter(n);
    if (ch.isNotEmpty) out.writeln('chapter: ${_yaml(ch)}');
    if (a?.percent case final p?) {
      out.writeln('position: ${(p * 100).toStringAsFixed(1)}%');
    }
    if (n.tagList.isNotEmpty) {
      out.writeln('tags: [${n.tagList.map(_yaml).join(', ')}]');
    }
    if (NoteColor.of(n.color) case final c?) out.writeln('color: ${c.label}');
    out.writeln('kind: ${n.noteKind == NoteKind.voice ? '语音笔记' : '文字笔记'}');
    if (n.noteKind == NoteKind.voice && (n.audioMs ?? 0) > 0) {
      out.writeln(
        'audio: ${formatDuration(Duration(milliseconds: n.audioMs!))}（录音只保存在手机上）',
      );
    }
    out
      ..writeln('created: ${_dateTime(n.createdAt)}')
      ..writeln('updated: ${_dateTime(n.updatedAt)}')
      ..writeln('---')
      ..writeln();
    if (a?.isPdfImage ?? false) {
      // 原文是图片：嵌进来；原文誊写（有的话）接在下面
      out
        ..writeln('![[${vaultImagePath(n).substring(vaultRoot.length + 1)}]]')
        ..writeln();
    }
    final quote = _quoteText(n);
    if (quote.isNotEmpty) {
      for (final line in quote.split('\n')) {
        out.writeln('> ${line.trim()}');
      }
      out.writeln();
    }
    if (n.hasText) {
      out
        ..writeln(n.body!.trim())
        ..writeln();
    }
    final targets = [
      for (final id in outgoing[n.id] ?? const <String>[]) ?everything[id],
    ];
    if (targets.isNotEmpty) {
      out
        ..writeln('## 关联')
        ..writeln();
      for (final t in targets) {
        final label = _labelOf(t.note);
        final short = label.length > 24 ? '${label.substring(0, 24)}…' : label;
        out.writeln(
          '- [[${fileOf(t)}|${short.replaceAll('|', ' ').replaceAll(']]', '')}]]',
        );
      }
      out.writeln();
    }
    files.add((
      path: '$vaultRoot/笔记/${fileOf(item)}.md',
      content: out.toString(),
    ));
  }

  // 每本书：书的信息 + 按章节列出这本书导出的笔记
  final byBook = <String, List<NoteWithBook>>{};
  for (final n in notes) {
    (byBook[n.note.bookId] ??= []).add(n);
  }
  for (final MapEntry(key: bookId, value: list) in byBook.entries) {
    final info = books[bookId];
    final b = info?.book;
    if (b == null) continue;
    final name = bookNames[b.id] ?? safeFileName(b.title);
    list.sort((x, y) {
      final (a1, a2, a3) = x.note.anchor?.sortKey ?? (0, 0, 0);
      final (b1, b2, b3) = y.note.anchor?.sortKey ?? (0, 0, 0);
      if (a1 != b1) return a1.compareTo(b1);
      if (a2 != b2) return a2.compareTo(b2);
      return a3.compareTo(b3);
    });
    final paper = PaperMeta.decode(b.paperMeta);
    final out = StringBuffer()
      ..writeln('---')
      ..writeln('title: ${_yaml(paper?.title ?? b.title)}');
    if ((b.author ?? '').trim().isNotEmpty) {
      out.writeln('author: ${_yaml(b.author!.trim())}');
    }
    // 文献信息（论文）：作者、年份、期刊、DOI、citekey……和 Zotero 导出的属性同名
    if (paper != null) {
      for (final MapEntry(:key, :value) in paper.frontmatter().entries) {
        if (key == 'title') continue;
        out.writeln(
          value is List
              ? '$key: [${value.map((v) => _yaml('$v')).join(', ')}]'
              : '$key: ${_yaml('$value')}',
        );
      }
    }
    out
      ..writeln('fingerprint: ${b.fingerprint}')
      ..writeln('format: ${b.format.toUpperCase()}');
    if (b.tagList.isNotEmpty) {
      out.writeln('tags: [${b.tagList.map(_yaml).join(', ')}]');
    }
    if (info?.percent case final p?) {
      out.writeln('progress: ${(p * 100).clamp(0, 100).floor()}%');
    }
    out
      ..writeln('notes: ${list.length}')
      ..writeln('exported: ${_dateTime(now.millisecondsSinceEpoch)}')
      ..writeln('---')
      ..writeln()
      ..writeln('# ${b.title}')
      ..writeln();
    if (paper != null) {
      out
        ..writeln('> ${paper.citation()}')
        ..writeln();
      // 和 Zotero Integration / Citations 插件生成的文献笔记（默认文件名 @citekey）连起来
      if (paper.effectiveCitekey case final key?) {
        out
          ..writeln('文献：[[@$key]]')
          ..writeln();
      }
    }
    String? last;
    for (final item in list) {
      final ch = chapter(item.note);
      if (ch.isNotEmpty && ch != last) {
        out
          ..writeln()
          ..writeln('## $ch')
          ..writeln();
        last = ch;
      }
      final q = _labelOf(item.note);
      final short = q.length > 30 ? '${q.substring(0, 30)}…' : q;
      out.writeln(
        '- [[${fileOf(item)}|${short.replaceAll('|', ' ').replaceAll(']]', '')}]]',
      );
    }
    out
      ..writeln()
      ..writeln('---')
      ..writeln('导出自「大备读书」 · ${_dateTime(now.millisecondsSinceEpoch)}');
    files.add((path: '$vaultRoot/书/$name.md', content: out.toString()));
  }
  return files;
}
