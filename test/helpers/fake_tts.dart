import 'dart:async';

import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/tts/listen_audio.dart';
import 'package:dabeidushu/features/tts/listen_controller.dart';
import 'package:dabeidushu/features/tts/tts_engine.dart';

/// 假的朗读引擎：每一句等测试调 [finish] 才算读完。
class FakeTtsEngine implements TtsEngine {
  FakeTtsEngine({this.chinese = true, this.failing = false});

  bool chinese;

  /// 每一句都马上出错
  bool failing;
  final spoken = <String>[];
  final configs = <(double, TtsVoice?, String?)>[];
  int stops = 0;
  Completer<bool>? _c;
  void Function(int start)? _progress;

  /// 引擎报告：正在读这一段的第 [start] 个字
  void progress(int start) => _progress?.call(start);

  bool get speaking => _c != null && !_c!.isCompleted;

  /// 正在读的这一句读完了
  void finish() => _c?.complete(true);

  @override
  Future<bool> hasChinese() async => chinese;

  @override
  Future<List<TtsVoice>> chineseVoices() async => const [
    TtsVoice('zh-cn-x-a', 'zh-CN'),
    TtsVoice('zh-cn-x-b', 'zh-CN'),
  ];

  @override
  Future<List<TtsEngineInfo>> engines() async => const [
    TtsEngineInfo('com.xiaomi.mibrain.speech'),
    TtsEngineInfo('com.google.android.tts'),
  ];

  @override
  Future<String?> defaultEngine() async => 'com.xiaomi.mibrain.speech';

  @override
  Future<void> configure({
    required double rate,
    TtsVoice? voice,
    String? engine,
  }) async => configs.add((rate, voice, engine));

  @override
  Future<bool> speak(String text, {void Function(int start)? onProgress}) {
    spoken.add(text);
    _progress = onProgress;
    if (failing) return Future.value(false);
    final c = _c = Completer<bool>();
    return c.future;
  }

  /// 预告过的下一段
  final prepared = <String>[];
  int releases = 0;

  @override
  Future<void> prepare(String text) async => prepared.add(text);

  @override
  Future<void> release() async => releases++;

  @override
  Future<void> stop() async {
    stops++;
    final c = _c;
    if (c != null && !c.isCompleted) c.complete(false);
  }

  @override
  Future<int?> synthesizeToFile(String text, String absPath) async => 1000;
}

/// 假的书：几章文字；[chapterOf] 给出每一节属于哪一章（超长章节切成几块时相同）。
class FakeListenBook implements ListenBook {
  FakeListenBook(List<List<String>> sections, {List<int>? chapterOf})
    : chapterOf = chapterOf ?? [for (var i = 0; i < sections.length; i++) i] {
    var offset = 0;
    for (var i = 0; i < sections.length; i++) {
      final start = offset;
      final blocks = <ContentBlock>[];
      for (final t in sections[i]) {
        blocks.add(TextBlock(offset: offset, text: t));
        offset += t.length * 3 + 1;
      }
      contents.add(
        SectionContent(index: i, start: start, end: offset, blocks: blocks),
      );
    }
  }

  final contents = <SectionContent>[];
  final List<int> chapterOf;

  @override
  Future<SectionContent> content(int section) async => contents[section];

  @override
  Future<ContinueAt?> after(SectionContent c) async =>
      c.index + 1 < contents.length ? (section: c.index + 1, from: null) : null;

  @override
  Future<int?> sectionBefore(SectionContent c) async =>
      c.index > 0 ? c.index - 1 : null;

  @override
  bool sameChapter(SectionContent a, SectionContent b) =>
      chapterOf[a.index] == chapterOf[b.index];
}

/// 什么都不做的后台播放（组件测试里没有 audio_service）。
class FakeListenMedia implements ListenMedia {
  final chapters = <String?>[];
  int attached = 0;
  int detached = 0;

  @override
  Future<void> attach(
    ListenController c, {
    required String book,
    String? author,
    String? chapter,
  }) async => attached++;

  @override
  void setChapter({required String book, String? author, String? chapter}) =>
      chapters.add(chapter);

  @override
  Future<void> detach(ListenController c) async => detached++;
}
