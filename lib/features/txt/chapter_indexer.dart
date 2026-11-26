import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../purify/ad_score.dart';
import 'chapter_rules.dart';
import 'codec/decoders.dart';
import 'codec/txt_encoding.dart';
import 'txt_reader.dart';

/// 一个章节：[start, end) 是原文件中的字节范围。
class TxtChapter {
  TxtChapter(this.title, this.level, this.start, [this.end = 0]);

  final String title;

  /// 1 = 卷 / 部 / 集，2 = 章，3 = 超长章节切出来的后续分块（目录里不显示）
  final int level;

  bool get isBlock => level == blockLevel;

  static const blockLevel = 3;
  final int start;
  int end;

  @override
  String toString() => 'TxtChapter($title, L$level, $start-$end)';
}

class TxtIndex {
  const TxtIndex(
    this.chapters, {
    required this.fallback,
    this.repeatedLines = const [],
  });

  final List<TxtChapter> chapters;

  /// 在很多章节里重复出现的短行（每章末尾的"求月票"之类），自动生成净化规则
  final List<String> repeatedLines;

  /// 没识别出章节，按约 1 万字切分成"第 N 节"。
  final bool fallback;

  /// 包含 [offset] 的章节下标。
  int chapterAt(int offset) {
    var lo = 0, hi = chapters.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (chapters[mid].start <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }
}

/// 后台生成目录时发出的事件。
sealed class IndexEvent {
  const IndexEvent();
}

class IndexProgress extends IndexEvent {
  const IndexProgress(this.scannedBytes, this.totalBytes, this.found);

  final int scannedBytes;
  final int totalBytes;
  final int found;
}

class IndexDone extends IndexEvent {
  const IndexDone(this.index, this.elapsed);

  final TxtIndex index;
  final Duration elapsed;
}

class IndexFailed extends IndexEvent {
  const IndexFailed(this.error);

  final String error;
}

/// 生成目录用到的显示文字（由调用方从 strings.dart 传入）。
class IndexLabels {
  const IndexLabels({required this.preamble, required this.section});

  /// 第一章之前的内容（书名、简介等）
  final String preamble;

  /// 兜底分节的标题，参数是从 1 开始的序号
  final String Function(int n) section;
}

/// 在后台 Isolate 中生成目录，不阻塞界面。
Stream<IndexEvent> indexInBackground(TxtSource src, IndexLabels labels) {
  final controller = StreamController<IndexEvent>();
  final port = ReceivePort();
  port.listen((msg) {
    if (msg is IndexEvent) controller.add(msg);
    if (msg is IndexDone || msg is IndexFailed) {
      port.close();
      unawaited(controller.close());
    }
  });
  Isolate.spawn<_Job>(
    _isolateMain,
    _Job(src, labels, port.sendPort),
  ).catchError((Object e) {
    controller.add(IndexFailed('$e'));
    port.close();
    unawaited(controller.close());
    return Isolate.current;
  });
  return controller.stream;
}

class _Job {
  const _Job(this.src, this.labels, this.port);

  final TxtSource src;
  final IndexLabels labels;
  final SendPort port;
}

void _isolateMain(_Job job) {
  final sw = Stopwatch()..start();
  try {
    var lastReport = 0;
    final index = scanChapters(
      job.src,
      job.labels,
      onProgress: (scanned, found) {
        if (scanned - lastReport >= 8 << 20) {
          lastReport = scanned;
          job.port.send(IndexProgress(scanned, job.src.length, found));
        }
      },
    );
    job.port.send(IndexDone(index, sw.elapsed));
  } catch (e) {
    job.port.send(IndexFailed('$e'));
  }
}

/// 同步扫描整个文件生成目录（在 Isolate 里调用；单元测试也直接用它）。
///
/// 只有长度不超过标题上限的短行才会被解码，长段落直接跳过，所以很快。
TxtIndex scanChapters(
  TxtSource src,
  IndexLabels labels, {
  void Function(int scannedBytes, int found)? onProgress,
}) {
  final enc = src.encoding;
  final unit = enc.unitSize;
  final bytesPerChar = enc == TxtEncoding.utf8 ? 3 : 2;
  final maxTitleBytes = (maxTitleChars + 10) * bytesPerChar;
  // 兜底分节：大约每 1 万字记一个段落边界
  final markBytes = 10000 * (enc == TxtEncoding.utf8 ? 3 : 2);
  const chunkSize = 1 << 20;

  final candidates = <_Cand>[];
  final marks = <int>[];
  var lastMark = src.bomLength;
  final repeats = _RepeatSampler(src.bomLength, src.length);

  final raf = File(src.path).openSync();
  try {
    raf.setPositionSync(src.bomLength);
    final buf = Uint8List(chunkSize + maxTitleBytes + 8);
    var filePos = src.bomLength; // buf[0] 对应的文件位置
    var filled = 0;
    var skipping = false; // 当前这一行太长，不可能是标题

    void consider(int s, int e) {
      var end = e;
      if (end - unit >= s) {
        if (unit == 1 && buf[end - 1] == 0x0D) end--;
        final crLE =
            enc == TxtEncoding.utf16le &&
            buf[end - 2] == 0x0D &&
            buf[end - 1] == 0;
        final crBE =
            enc == TxtEncoding.utf16be &&
            buf[end - 2] == 0 &&
            buf[end - 1] == 0x0D;
        if (crLE || crBE) end -= 2;
      }
      if (end <= s) return;
      final line = decodeBytes(enc, buf, s, end);
      final m = matchTitle(line);
      if (m != null) {
        candidates.add(_Cand(line.trim(), m, filePos + s));
        repeats.chapterStart(filePos + s);
      } else {
        repeats.line(line);
      }
    }

    while (true) {
      final n = raf.readIntoSync(buf, filled, filled + chunkSize);
      final end = filled + n;
      final eof = n == 0;
      var ls = 0;
      final limit = end - (end & (unit - 1));
      for (var i = 0; i + unit <= limit; i += unit) {
        final nl = unit == 1
            ? buf[i] == 0x0A
            : (enc == TxtEncoding.utf16le
                  ? buf[i] == 0x0A && buf[i + 1] == 0
                  : buf[i] == 0 && buf[i + 1] == 0x0A);
        if (!nl) continue;
        if (!skipping && i - ls <= maxTitleBytes) consider(ls, i);
        skipping = false;
        ls = i + unit;
        final lineStart = filePos + ls;
        if (lineStart - lastMark >= markBytes) {
          marks.add(lineStart);
          lastMark = lineStart;
        }
      }
      if (eof) {
        if (!skipping && end - ls <= maxTitleBytes) consider(ls, end);
        break;
      }
      final rem = end - ls;
      if (rem > maxTitleBytes) {
        skipping = true;
        filePos += end;
        filled = 0;
      } else {
        buf.setRange(0, rem, buf, ls);
        filePos += ls;
        filled = rem;
      }
      onProgress?.call(filePos, candidates.length);
    }
  } finally {
    raf.closeSync();
  }

  final index = _postProcess(src, labels, candidates, marks);
  return TxtIndex(
    index.chapters,
    fallback: index.fallback,
    repeatedLines: repeats.result(),
  );
}

/// 重复行抽样统计：按文件位置把全书分成 [_windows] 段，每段抽一章，
/// 统计这些章里的短行；在 30% 以上的抽样章节里都出现的行判为重复广告。
/// 只记抽样章节里的短行，200 MB 的书也只占很少内存。
class _RepeatSampler {
  _RepeatSampler(int start, int end)
    : _next = start,
      _step = ((end - start) / _windows).ceil().clamp(1, 1 << 62);

  static const _windows = 60;
  static const _minChars = 6;
  static const _maxChars = 50;
  static const _ratio = 0.3;
  static final _hasWord = RegExp(r'[\p{L}\p{N}]', unicode: true);

  int _next;
  final int _step;
  bool _sampling = false;
  var _lines = <String>{};
  final _counts = <String, int>{};
  int _sampled = 0;

  void chapterStart(int pos) {
    _finish();
    if (pos >= _next) {
      _sampling = true;
      while (_next <= pos) {
        _next += _step;
      }
    }
  }

  void line(String raw) {
    if (!_sampling) return;
    final t = raw.trim();
    if (t.length < _minChars || t.length > _maxChars) return;
    if (!_hasWord.hasMatch(t)) return;
    _lines.add(t);
  }

  void _finish() {
    if (!_sampling) return;
    _sampling = false;
    _sampled++;
    for (final t in _lines) {
      _counts[t] = (_counts[t] ?? 0) + 1;
    }
    _lines = <String>{};
  }

  List<String> result() {
    _finish();
    if (_sampled < 5) return const [];
    final need = (_sampled * _ratio).ceil().clamp(3, _sampled);
    return [
      for (final MapEntry(key: t, value: n) in _counts.entries)
        // 在很多章节里重复；或者重复了几次、又有一点广告特征
        if (n >= need || (n >= 3 && adScore(t) >= 1)) t,
    ];
  }
}

class _Cand {
  const _Cand(this.title, this.match, this.start);

  final String title;
  final TitleMatch match;
  final int start;

  int get level => match.level;
  int? get number => match.number;
}

/// 超过这个大小的章节切成几块分别排版（超长章节保护）。
/// 原生排版下分块边界是无缝的，块小一点每次排版更快。
const maxSectionBytes = 128 * 1024;
const _blockBytes = 64 * 1024;

TxtIndex _postProcess(
  TxtSource src,
  IndexLabels labels,
  List<_Cand> all,
  List<int> marks,
) {
  final bytesPerChar = src.encoding == TxtEncoding.utf8 ? 3 : 2;
  int gapLimit(_Cand c) => (50 + c.title.length) * bytesPerChar;

  List<_Cand> clean(List<_Cand> cands) {
    // 1. 目录页：连续 3 个以上标题彼此相隔不到 50 字，是开头的目录列表，只保留最后一个
    //   （列表后面紧接着的正文第一章也在这一串里，所以保留最后一个）
    final noToc = <_Cand>[];
    var i = 0;
    while (i < cands.length) {
      var j = i;
      while (j + 1 < cands.length &&
          cands[j + 1].start - cands[j].start < gapLimit(cands[j])) {
        j++;
      }
      if (j - i + 1 >= 3) {
        noToc.add(cands[j]);
      } else {
        noToc.addAll(cands.sublist(i, j + 1));
      }
      i = j + 1;
    }
    // 2. 相邻两个同级标题相隔不到 50 字（重复的标题行）：保留前一个。
    //    "第一卷"后面紧跟"第一章"是正常结构，不合并。
    final merged = <_Cand>[];
    for (final c in noToc) {
      if (merged.isNotEmpty &&
          merged.last.level == c.level &&
          c.start - merged.last.start < gapLimit(merged.last)) {
        continue;
      }
      merged.add(c);
    }
    // 3. 序号连续性：前后两章序号相连、中间这个却对不上（正文里单独一行的"第三章"），去掉
    return _checkContinuity(merged);
  }

  var chosen = clean([
    for (final c in all)
      if (c.match.kind != TitleKind.numbered) c,
  ]);
  if (chosen.where((c) => c.level == 2).length < 3) {
    // 主规则找不到章节：再试纯数字标题（"1、标题"），要求序号基本连续
    final numbered = clean([
      for (final c in all)
        if (c.match.kind == TitleKind.numbered) c,
    ]);
    if (_mostlySequential(numbered)) chosen = numbered;
  }

  final bodyBytes = src.length - src.bomLength;
  final avgChars = chosen.isEmpty
      ? double.infinity
      : bodyBytes / bytesPerChar / chosen.length;
  if (chosen.length < 3 || avgChars > 50000) {
    // 兜底：按约 1 万字切分
    final starts = [src.bomLength, ...marks];
    final sections = [
      for (var i = 0; i < starts.length; i++)
        TxtChapter(labels.section(i + 1), 2, starts[i]),
    ];
    return TxtIndex(_withEnds(sections, src.length), fallback: true);
  }

  final chapters = [
    for (final c in chosen) TxtChapter(c.title, c.level, c.start),
  ];
  // 第一章之前有不少内容（书名、简介、目录页）时，单独作为一章
  if (chapters.first.start - src.bomLength > 100) {
    chapters.insert(0, TxtChapter(labels.preamble, 2, src.bomLength));
  } else {
    // 否则让第一章从文件开头算起
    final first = chapters.first;
    chapters[0] = TxtChapter(first.title, first.level, src.bomLength);
  }
  _withEnds(chapters, src.length);
  return TxtIndex(_splitLongChapters(chapters, marks), fallback: false);
}

List<_Cand> _checkContinuity(List<_Cand> list) {
  final keep = List.filled(list.length, true);
  var segStart = 0;
  for (var s = 0; s <= list.length; s++) {
    // 每一卷单独检查（很多书每卷重新从第一章编号）
    if (s < list.length && list[s].level != 1) continue;
    final idx = [
      for (var k = segStart; k < s; k++)
        if (list[k].number != null) k,
    ];
    int num(int a) => list[idx[a]].number!;
    for (var a = 0; a < idx.length; a++) {
      final n = num(a);
      if (a > 0 && a + 1 < idx.length) {
        final prev = num(a - 1), next = num(a + 1);
        // 前后两章序号相连，中间这个既不等于前一章也不等于后一章（重复发布的章节保留）
        if (next == prev + 1 && n != prev && n != next) keep[idx[a]] = false;
      } else if (a == 0 && idx.length >= 3) {
        if (num(2) == num(1) + 1 && (n - num(1)).abs() > 5) {
          keep[idx[a]] = false;
        }
      } else if (a == idx.length - 1 && a >= 2) {
        if (num(a - 1) == num(a - 2) + 1 && (n - num(a - 1)).abs() > 5) {
          keep[idx[a]] = false;
        }
      }
    }
    segStart = s + 1;
  }
  return [
    for (var i = 0; i < list.length; i++)
      if (keep[i]) list[i],
  ];
}

bool _mostlySequential(List<_Cand> list) {
  if (list.length < 3) return false;
  var ok = 0;
  for (var i = 1; i < list.length; i++) {
    final a = list[i - 1].number, b = list[i].number;
    if (a != null && b != null && b == a + 1) ok++;
  }
  return ok >= (list.length - 1) * 0.6;
}

/// 超长章节按段落边界切成约 64 KB 的分块，避免一次排版太多内容。
List<TxtChapter> _splitLongChapters(
  List<TxtChapter> chapters,
  List<int> marks,
) {
  if (!chapters.any((c) => c.end - c.start > maxSectionBytes)) return chapters;
  final out = <TxtChapter>[];
  for (final c in chapters) {
    out.add(c);
    if (c.end - c.start <= maxSectionBytes) continue;
    final chapterEnd = c.end; // 下面会改 c.end，先记下来
    var blockStart = c.start;
    var m = _lowerBound(marks, c.start + 1);
    for (; m < marks.length && marks[m] < chapterEnd; m++) {
      final at = marks[m];
      if (at - blockStart >= _blockBytes &&
          chapterEnd - at >= _blockBytes ~/ 2) {
        out.last.end = at;
        out.add(TxtChapter(c.title, TxtChapter.blockLevel, at, chapterEnd));
        blockStart = at;
      }
    }
  }
  return out;
}

int _lowerBound(List<int> a, int v) {
  var lo = 0, hi = a.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (a[mid] < v) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

List<TxtChapter> _withEnds(List<TxtChapter> list, int fileLength) {
  for (var i = 0; i < list.length; i++) {
    list[i].end = i + 1 < list.length ? list[i + 1].start : fileLength;
  }
  return list;
}
