import 'dart:async';

import 'package:flutter/foundation.dart';

import '../reader/render/content.dart';
import 'sentences.dart';
import 'speech_text.dart';
import 'tts_engine.dart';

/// 正在读的一句在书里的位置（高亮、自动翻页、"回到朗读处"用）。
class ListenSpan {
  const ListenSpan({
    required this.section,
    required this.offset,
    required this.start,
    required this.end,
    required this.length,
  });

  /// 读这一句时那一章的序号（[SectionContent.index]）
  final int section;

  /// 段落位置和段内起止（止点不含）
  final int offset;
  final int start;
  final int end;

  /// 这一段显示出来的字数（排版变了时按比例换算）
  final int length;

  ParaPosition get position => ParaPosition(offset, start, length);

  @override
  bool operator ==(Object other) =>
      other is ListenSpan &&
      other.section == section &&
      other.offset == offset &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(section, offset, start, end);

  @override
  String toString() => 'ListenSpan($section, $offset, $start–$end)';
}

/// 听书要用到的书籍内容（阅读页实现：TXT / EPUB 各自知道怎么找下一章）。
abstract class ListenBook {
  /// 第 [section] 章（已按当前规则净化，和页面上显示的一样）
  Future<SectionContent> content(int section);

  /// [c] 读完了接着读哪里：章节序号，以及从哪个段落位置读起（null 从头读）；全书读完返回 null。
  /// （TXT 临时首屏读完时，下一章可能和读过的部分重叠，要从 [ContinueAt.from] 接着读）
  Future<ContinueAt?> after(SectionContent c);

  /// [c] 的上一章序号；到头了返回 null
  Future<int?> sectionBefore(SectionContent c);

  /// 是不是同一章（超长章节切成的几块算同一章；"读完本章"定时用）
  bool sameChapter(SectionContent a, SectionContent b);
}

/// 接着读的位置：第 [section] 章，从段落位置 [from] 开始（null 从头）。
typedef ContinueAt = ({int section, int? from});

enum ListenState { stopped, playing, paused }

/// 听书。
///
/// 一次交给朗读引擎一整段（从正在读的这一句到这一段末尾，最多 [maxUtterance] 字）：引擎能按整段的语气连着读，
/// 不会每句都停一下、重新起音（一句一句交给引擎时，句与句之间会有停顿和爆音）。
/// 正在读哪一句：引擎报告读到第几个字时按它走；不报告的引擎按估算的语速推算。
/// 读完一段接着下一段、下一章；暂停后从这一句开头接着读；定时关闭。
class ListenController extends ChangeNotifier {
  ListenController(this.engine, this.book);

  final TtsEngine engine;
  final ListenBook book;

  /// 一次交给引擎的最多字数（太长的段落在句子之间分开）
  static const maxUtterance = 500;

  /// 不报告进度的引擎：多久推算一次读到哪一句
  static const estimateEvery = Duration(milliseconds: 250);

  /// 连续出错这么多段就停下
  static const maxErrors = 3;

  ListenState _state = ListenState.stopped;
  ListenState get state => _state;
  bool get playing => _state == ListenState.playing;
  bool get active => _state != ListenState.stopped;

  /// 正在读（暂停时是接下来要读）的一句
  ListenSpan? get span => _span;
  ListenSpan? _span;

  /// 这一句的文字（锁屏上显示）
  String? get sentenceText => _sentence?.text;

  /// 正在读的这一章（通知栏显示章节名用）
  SectionContent? get content => _content;

  /// 本章要读的字数、已经读过的字数（锁屏进度条）
  int get chapterChars => _prefix.isEmpty ? 0 : _prefix.last;
  int get charsDone => _i < _prefix.length ? _prefix[_i] : chapterChars;

  /// 估算的朗读速度（字 / 秒，已乘上语速）；读完一段会按实际用时校准
  double get charsPerSecond => _baseCps * _rate;
  double _baseCps = 4.5;

  /// 读完全书了
  bool get finished => _finished;
  bool _finished = false;

  /// 朗读引擎连续出错，停下了
  bool get failed => _failed;
  bool _failed = false;

  double get rate => _rate;
  double _rate = 1.0;
  TtsVoice? get voice => _voice;
  TtsVoice? _voice;

  /// 用的朗读引擎（null = 系统默认）
  String? get engineId => _engineId;
  String? _engineId;

  /// 定时关闭：还剩多久；读完本章停
  Duration? get sleepLeft => _sleepLeft;
  Duration? _sleepLeft;
  bool get sleepAtChapterEnd => _sleepAtChapterEnd;
  bool _sleepAtChapterEnd = false;
  Timer? _sleepTimer;
  bool _sleepDue = false;

  SectionContent? _content;
  List<Sentence> _sentences = const [];

  /// 第 k 句之前一共多少字（最后一项是全章字数）
  List<int> _prefix = const [];
  int _i = 0;

  /// 每次打断（暂停、换句、停止）加一：正在等朗读结束的那一轮发现变了就退出
  int _gen = 0;
  int _errors = 0;
  bool _disposed = false;

  Sentence? get _sentence => _i < _sentences.length ? _sentences[_i] : null;

  // ---------------- 对外 ----------------

  /// 从第 [section] 章、段落位置 [offset] 的第 [char] 个字开始读。
  Future<void> start({
    required int section,
    required int offset,
    int char = 0,
  }) async {
    final gen = ++_gen;
    await engine.stop();
    await engine.configure(rate: _rate, voice: _voice, engine: _engineId);
    final c = await book.content(section);
    if (gen != _gen) return;
    _finished = false;
    _failed = false;
    _errors = 0;
    _content = c;
    _setSentences(sentencesOf(c));
    _i = _indexAt(offset, char);
    if (_i >= _sentences.length && !await _advance(gen, auto: false)) {
      if (gen == _gen) _set(ListenState.paused);
      return;
    }
    if (gen != _gen) return;
    _state = ListenState.playing;
    _show();
    unawaited(_loop(gen));
  }

  Future<void> pause() async {
    if (_state != ListenState.playing) return;
    _gen++;
    _set(ListenState.paused);
    await engine.stop();
  }

  /// 继续：从这一句开头读。
  Future<void> resume() async {
    if (_state != ListenState.paused || _sentence == null) return;
    final gen = ++_gen;
    _failed = false;
    _errors = 0;
    _set(ListenState.playing);
    unawaited(_loop(gen));
  }

  Future<void> toggle() => playing ? pause() : resume();

  /// 下一句 / 上一句（通知栏、锁屏、耳机按键、听书面板）。
  Future<void> next() async {
    if (!active) return;
    final gen = ++_gen;
    await engine.stop();
    if (!await _advance(gen, auto: false)) return;
    _restart(gen);
  }

  Future<void> previous() async {
    if (!active) return;
    final gen = ++_gen;
    await engine.stop();
    if (_i > 0) {
      _i--;
    } else {
      var c = _content!;
      while (true) {
        final prev = await book.sectionBefore(c);
        if (gen != _gen) return;
        if (prev == null) break;
        c = await book.content(prev);
        if (gen != _gen) return;
        final ss = sentencesOf(c);
        if (ss.isEmpty) continue;
        _content = c;
        _setSentences(ss);
        _i = ss.length - 1;
        break;
      }
    }
    _restart(gen);
  }

  /// 拖锁屏上的进度条：跳到本章第 [chars] 个字所在的那一句。
  Future<void> seekChars(int chars) async {
    if (!active || _sentences.isEmpty) return;
    final gen = ++_gen;
    await engine.stop();
    var k = 0;
    for (var m = 0; m < _sentences.length; m++) {
      if (_prefix[m] <= chars) k = m;
    }
    _i = k;
    _restart(gen);
  }

  /// 退出听书。
  Future<void> stop() async {
    _gen++;
    _cancelSleep();
    _span = null;
    _content = null;
    _setSentences(const []);
    _set(ListenState.stopped);
    await engine.stop();
  }

  /// 语速（0.5–3.0）：马上生效（正在读的这一句重新读）。
  Future<void> setRate(double rate) async {
    _rate = rate.clamp(0.5, 3.0);
    await _reconfigure();
  }

  Future<void> setVoice(TtsVoice? voice) async {
    _voice = voice;
    await _reconfigure();
  }

  /// 换朗读引擎（发音人跟着引擎走，换了就用新引擎的默认发音人）。
  Future<void> setEngine(String? engineId) async {
    _engineId = engineId;
    _voice = null;
    await _reconfigure();
  }

  /// 定时关闭：[after] 后停（读完那一句再停）；null 取消。
  void sleepAfter(Duration? after) {
    _cancelSleep();
    if (after != null) {
      _sleepLeft = after;
      _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        final left = after - Duration(seconds: t.tick);
        if (left > Duration.zero) {
          _sleepLeft = left;
        } else {
          t.cancel();
          _sleepLeft = Duration.zero;
          _sleepDue = true;
          if (!playing) _sleepNow();
        }
        _notify();
      });
    }
    _notify();
  }

  /// 定时关闭：读完本章停。
  void sleepAtEndOfChapter() {
    _cancelSleep();
    _sleepAtChapterEnd = true;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _gen++;
    _sleepTimer?.cancel();
    unawaited(engine.stop());
    super.dispose();
  }

  // ---------------- 内部 ----------------

  Future<void> _loop(int gen) async {
    while (gen == _gen && _state == ListenState.playing) {
      if (_sentence == null) return;
      final from = _i;
      final (end, text, starts) = _chunk(from);
      // 告诉引擎下一段读什么（需要先合成的引擎可以趁这一段在读时准备）
      if (end < _sentences.length) unawaited(engine.prepare(_chunk(end).$2));
      _show();
      var reported = false;
      var ticks = 0;
      // 引擎不报告读到哪里时，按估算的语速推算正在读哪一句
      final estimate = Timer.periodic(estimateEvery, (t) {
        ticks = t.tick;
        if (reported || gen != _gen) return;
        final secs = t.tick * estimateEvery.inMilliseconds / 1000;
        _moveTo(gen, from, starts, (secs * charsPerSecond).floor());
      });
      // 预处理后没有要读的字（只有符号、图片）：直接跳过
      final ok =
          text.trim().isEmpty ||
          await engine.speak(
            text,
            onProgress: (at) {
              if (gen != _gen) return;
              reported = true;
              _moveTo(gen, from, starts, at);
            },
          );
      estimate.cancel();
      if (gen != _gen || _state != ListenState.playing) return;
      if (ok) {
        _errors = 0;
        _learn(text.length, estimateEvery * ticks);
      } else if (++_errors >= maxErrors) {
        // 朗读引擎一直出错（没装中文语音、被系统停掉等）：停下，阅读页提示
        _failed = true;
        _gen++;
        _set(ListenState.paused);
        return;
      }
      // 这一段读完了（出错的这一段也跳过）
      _i = end - 1;
      if (_sleepDue) {
        await _advance(gen, auto: false);
        _sleepNow();
        return;
      }
      if (!await _advance(gen, auto: true)) return;
    }
  }

  /// 从第 [from] 句开始的这一段：同一段落里接下来的几句，合起来最多 [maxUtterance] 字。
  /// 返回（下一段从第几句开始、要读的文字、每一句在文字里的起点）。
  (int, String, List<int>) _chunk(int from) {
    final block = _sentences[from].block;
    final buf = StringBuffer();
    final starts = <int>[];
    var j = from;
    while (j < _sentences.length && _sentences[j].block == block) {
      // 朗读前的预处理：数字、符号、标点、容易读错的词。
      // 每一句分开处理，所以每一句在这一段里的起点照样对得上（高亮跟着走）
      final t = speechText(_sentences[j].text);
      if (j > from && buf.length + t.length > maxUtterance) break;
      // 英文句子之间补一个空格，中文不用
      if (j > from && t.isNotEmpty && _isLatin(t.codeUnitAt(0))) {
        buf.write(' ');
      }
      starts.add(buf.length);
      buf.write(t);
      j++;
    }
    return (j, buf.toString(), starts);
  }

  static bool _isLatin(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  /// 读到这一段的第 [at] 个字：换到那一句（高亮跟着走）；定时到了在这里停（上一句刚读完）。
  void _moveTo(int gen, int from, List<int> starts, int at) {
    var k = from;
    for (var m = 0; m < starts.length; m++) {
      if (starts[m] <= at) k = from + m;
    }
    if (k == _i || gen != _gen) return;
    _i = k;
    if (_sleepDue) {
      _sleepNow();
      return;
    }
    _show();
  }

  /// 按这一段实际读了多久校准语速（读得太快、太短的不算）。
  void _learn(int chars, Duration took) {
    if (took < const Duration(seconds: 2) || chars < 10) return;
    final measured = chars / (took.inMilliseconds / 1000) / _rate;
    if (measured < 1 || measured > 15) return;
    _baseCps = _baseCps * 0.6 + measured * 0.4;
  }

  /// 换到下一句（这一章读完了换下一章）。到全书末尾、或"读完本章"定时到了返回 false。
  Future<bool> _advance(int gen, {required bool auto}) async {
    if (_i + 1 < _sentences.length) {
      _i++;
      return true;
    }
    final from = _content!;
    var c = from;
    while (true) {
      final next = await book.after(c);
      if (gen != _gen) return false;
      if (next == null) {
        // 全书读完
        _finished = true;
        _cancelSleep();
        _gen++;
        _set(ListenState.paused);
        return false;
      }
      c = await book.content(next.section);
      if (gen != _gen) return false;
      final at = next.from;
      final ss = [
        for (final s in sentencesOf(c))
          if (at == null || s.offset >= at) s,
      ];
      if (ss.isEmpty) continue;
      _content = c;
      _setSentences(ss);
      _i = 0;
      if (auto && _sleepAtChapterEnd && !book.sameChapter(from, c)) {
        _sleepNow();
        return false;
      }
      return true;
    }
  }

  void _restart(int gen) {
    _show();
    if (_state == ListenState.playing) unawaited(_loop(gen));
  }

  Future<void> _reconfigure() async {
    await engine.configure(rate: _rate, voice: _voice, engine: _engineId);
    if (playing) {
      final gen = ++_gen;
      await engine.stop();
      _restart(gen);
    } else {
      _notify();
    }
  }

  /// 定时到了：停下，位置停在接下来要读的那一句（继续时从这里读）。
  void _sleepNow() {
    _cancelSleep();
    _gen++;
    _state = ListenState.paused;
    _show();
    _notify();
    unawaited(engine.stop());
  }

  void _cancelSleep() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepLeft = null;
    _sleepAtChapterEnd = false;
    _sleepDue = false;
  }

  void _setSentences(List<Sentence> ss) {
    _sentences = ss;
    final p = List<int>.filled(ss.length + 1, 0);
    for (var k = 0; k < ss.length; k++) {
      p[k + 1] = p[k] + ss[k].text.length;
    }
    _prefix = p;
  }

  /// 从段落位置 [offset] 第 [char] 个字开始：那一句从这个字读起（前半句在上一页，不重复读）。
  int _indexAt(int offset, int char) {
    for (var k = 0; k < _sentences.length; k++) {
      final s = _sentences[k];
      if (s.offset < offset) continue;
      if (s.offset > offset || s.end > char) {
        if (s.offset == offset && s.start < char) {
          final block = _content!.blocks[s.block] as TextBlock;
          final rest = splitSentences(
            block.text.substring(0, s.end),
            block: s.block,
            offset: s.offset,
            from: char,
          );
          if (rest.isEmpty) return k + 1;
          _setSentences([..._sentences]..[k] = rest.first);
        }
        return k;
      }
    }
    return _sentences.length;
  }

  void _show() {
    final s = _sentence, c = _content;
    if (s == null || c == null) return;
    final block = c.blocks[s.block] as TextBlock;
    _span = ListenSpan(
      section: c.index,
      offset: s.offset,
      start: s.start,
      end: s.end,
      length: block.text.length,
    );
    _notify();
  }

  void _set(ListenState s) {
    _state = s;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
