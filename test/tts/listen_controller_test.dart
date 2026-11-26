import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/tts/listen_controller.dart';
import 'package:dabeidushu/features/tts/tts_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_tts.dart';

/// 让排队的异步操作跑完
Future<void> flush() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakeTtsEngine engine;
  late FakeListenBook book;
  late ListenController c;

  setUp(() {
    engine = FakeTtsEngine();
    book = FakeListenBook([
      ['第一章', '甲乙丙丁。戊己庚。', '辛壬癸。'],
      ['第二章', '子丑寅。'],
      ['第三章', '卯辰巳。'],
    ]);
    c = ListenController(engine, book);
  });
  tearDown(() => c.dispose());

  /// 读完正在读的这一段
  Future<void> done() async {
    engine.finish();
    await flush();
  }

  test('一次读一整段（从开始的那一句到段末），前半句不读；读完接着下一段、下一章，读完全书停下', () async {
    final para = book.contents[0].blocks[1];
    await c.start(section: 0, offset: para.offset, char: 2);
    await flush();
    expect(c.playing, isTrue);
    expect(engine.spoken, ['丙丁。戊己庚。'], reason: '整段交给引擎，连着读不断开');
    expect((c.span!.offset, c.span!.start, c.span!.end), (para.offset, 2, 5));
    await done();
    expect(engine.spoken.last, '辛壬癸。');
    await done();
    expect(engine.spoken.last, '第二章', reason: '读完一章接着读下一章');
    expect(c.span!.section, 1);
    await done();
    await done();
    await done();
    expect(engine.spoken.last, '卯辰巳。');
    await done();
    expect(c.finished, isTrue);
    expect(c.state, ListenState.paused);
  });

  test('引擎报告读到第几个字：高亮跟到那一句；暂停后从这一句开头接着读', () async {
    final para = book.contents[0].blocks[1];
    await c.start(section: 0, offset: para.offset);
    await flush();
    expect(engine.spoken.last, '甲乙丙丁。戊己庚。');
    expect(c.span!.start, 0);
    engine.progress(6);
    expect((c.span!.start, c.span!.end), (5, 9), reason: '读到第二句');
    await c.pause();
    await flush();
    expect(engine.speaking, isFalse);
    await c.resume();
    await flush();
    expect(engine.spoken.last, '戊己庚。', reason: '从这一句开头接着读');
  });

  test('停下后上一段迟到的"结束"不算到新的一段头上：连按下一句不会被当成出错而自动暂停', () async {
    await c.start(section: 0, offset: 0);
    await flush();
    for (var i = 0; i < 4; i++) {
      await c.next();
      await flush();
    }
    expect(c.playing, isTrue);
    expect(c.failed, isFalse);
    expect(engine.speaking, isTrue);
  });

  test('上一句 / 下一句，可以跨章', () async {
    await c.start(section: 1, offset: book.contents[1].blocks[0].offset);
    await flush();
    expect(engine.spoken.last, '第二章');
    await c.previous();
    await flush();
    expect(engine.spoken.last, '辛壬癸。', reason: '往前跨到上一章最后一句');
    expect(c.span!.section, 0);
    await c.previous();
    await flush();
    expect(engine.spoken.last, '戊己庚。', reason: '同一段里的上一句');
    await c.next();
    await c.next();
    await flush();
    expect(engine.spoken.last, '第二章');
  });

  testWidgets('引擎不报告进度：按估算的语速推算读到哪一句；读完一段按实际用时校准语速', (tester) async {
    book = FakeListenBook([
      ['一二三四五六七八九十。甲乙丙丁戊己庚辛壬癸。子丑寅卯辰巳午未申酉。'],
    ]);
    c = ListenController(engine, book);
    await c.start(section: 0, offset: 0);
    await tester.pump();
    expect(c.span!.start, 0);
    // 默认约 4.5 字 / 秒：3 秒后读到第二句
    await tester.pump(const Duration(seconds: 3));
    expect(c.span!.start, 11);
    await tester.pump(const Duration(seconds: 3));
    expect(c.span!.start, 22);
    // 实际 10 秒才读完 33 个字：估算的语速往慢里调
    await tester.pump(const Duration(seconds: 4));
    final before = c.charsPerSecond;
    engine.finish();
    await tester.pump();
    expect(c.charsPerSecond, lessThan(before));
    await c.stop();
  });

  test('本章字数、读过的字数（锁屏进度条）；拖进度条跳到那一句', () async {
    await c.start(section: 0, offset: 0);
    await flush();
    expect(c.chapterChars, '第一章甲乙丙丁。戊己庚。辛壬癸。'.length);
    expect(c.charsDone, 0);
    expect(c.sentenceText, '第一章');
    await c.seekChars(9);
    await flush();
    expect(c.sentenceText, '戊己庚。');
    expect(c.charsDone, 8);
    expect(engine.spoken.last, '戊己庚。');
  });

  test('改语速、换发音人、换引擎：马上生效，正在读的这一句重新读', () async {
    await c.start(section: 0, offset: 0);
    await flush();
    await c.setRate(1.5);
    await flush();
    expect(engine.configs.last.$1, 1.5);
    expect(engine.spoken, ['第一章', '第一章']);
    await c.setVoice(const TtsVoice('zh-cn-x-b', 'zh-CN'));
    await flush();
    expect(engine.configs.last.$2?.name, 'zh-cn-x-b');
    await c.setEngine('com.google.android.tts');
    await flush();
    expect(engine.configs.last.$3, 'com.google.android.tts');
    expect(c.voice, isNull, reason: '发音人跟着引擎走');
    await c.setRate(9);
    expect(c.rate, 3.0, reason: '最快 3 倍');
  });

  test('朗读引擎连续出错：停下并标记失败，不会死循环', () async {
    engine.failing = true;
    await c.start(section: 0, offset: 0);
    await flush();
    expect(c.failed, isTrue);
    expect(c.state, ListenState.paused);
    expect(engine.spoken.length, ListenController.maxErrors);
  });

  test('退出听书：清掉位置，引擎停下', () async {
    await c.start(section: 0, offset: 0);
    await flush();
    await c.stop();
    expect(c.state, ListenState.stopped);
    expect(c.span, isNull);
    expect(engine.speaking, isFalse);
  });

  testWidgets('定时 15 分钟：倒计时，到点读完正在读的那一句就停', (tester) async {
    book = FakeListenBook([
      ['甲。'],
      ['乙。'],
    ]);
    c = ListenController(engine, book);
    await c.start(section: 0, offset: 0);
    await tester.pump();
    c.sleepAfter(const Duration(minutes: 15));
    await tester.pump(const Duration(minutes: 14));
    expect(c.sleepLeft, const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    expect(c.playing, isTrue, reason: '这一句还没读完');
    engine.finish();
    await tester.pump();
    expect(c.state, ListenState.paused);
    expect(c.sleepLeft, isNull);
    // 继续时从下一句开始
    await c.resume();
    await tester.pump();
    expect(engine.spoken.last, '乙。');
    await c.stop();
  });

  test('定时"读完本章"：超长章节切成的几块不算换章，读到真正的下一章停在开头', () async {
    book = FakeListenBook(
      [
        ['第一章', '甲。'],
        ['乙。'], // 还是第一章（切出来的第二块）
        ['第二章', '丙。'],
      ],
      chapterOf: [0, 0, 1],
    );
    c = ListenController(engine, book);
    await c.start(section: 0, offset: 0);
    await flush();
    c.sleepAtEndOfChapter();
    await done();
    await done();
    expect(engine.spoken.last, '乙。');
    expect(c.playing, isTrue);
    await done();
    expect(c.state, ListenState.paused);
    expect(c.span!.section, 2, reason: '停在下一章开头，继续就从这里读');
    expect(engine.spoken.last, '乙。');
    expect(c.sleepAtChapterEnd, isFalse);
  });

  test('接着读的下一章和读过的部分重叠（TXT 临时首屏）：从读到的地方接着读，不重复', () async {
    final b = _OverlapBook();
    c = ListenController(engine, b);
    await c.start(section: 0, offset: 0);
    await flush();
    expect(engine.spoken, ['甲。']);
    await done();
    expect(engine.spoken, ['甲。', '乙。'], reason: '正式章节里"甲。"已经读过，跳过');
    expect(c.span!.section, 1);
  });
}

/// 临时首屏只有"甲。"；正式章节从头包含"甲。乙。"
class _OverlapBook implements ListenBook {
  final temp = const SectionContent(
    index: 0,
    start: 0,
    end: 4,
    blocks: [TextBlock(offset: 0, text: '甲。')],
  );
  final real = const SectionContent(
    index: 1,
    start: 0,
    end: 10,
    blocks: [
      TextBlock(offset: 0, text: '甲。'),
      TextBlock(offset: 4, text: '乙。'),
    ],
  );

  @override
  Future<SectionContent> content(int section) async =>
      section == 0 ? temp : real;

  @override
  Future<ContinueAt?> after(SectionContent c) async =>
      c.index == 0 ? (section: 1, from: c.end) : null;

  @override
  Future<int?> sectionBefore(SectionContent c) async => null;

  @override
  bool sameChapter(SectionContent a, SectionContent b) => true;
}
