import 'dart:async';

import 'package:dabeidushu/features/tts/tts_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 让排队的异步操作跑完
Future<void> flush() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// 模拟 flutter_tts 安卓插件：speak 读完才回复；stop 先回复自己，
  /// 然后才把被停下的那一句回复成 0（安卓真机上的回调就是这个顺序；处理不对时会在点"下一句"后自动暂停）
  late List<Completer<int>> pending;
  setUp(() {
    pending = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'speak':
          final c = Completer<int>();
          pending.add(c);
          return c.future;
        case 'stop':
          final stopped = List.of(pending);
          pending.clear();
          Timer(Duration.zero, () {
            for (final c in stopped) {
              if (!c.isCompleted) c.complete(0);
            }
          });
          return 1;
        default:
          return 1;
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('停下后被停的那一句迟到的回复，不会把新的一句当成结束 / 出错', () async {
    final e = SystemTtsEngine();
    final first = e.speak('第一句。');
    await flush();
    await e.stop();
    bool? second;
    unawaited(e.speak('第二句。').then((v) => second = v));
    await flush();
    expect(await first, isFalse);
    expect(second, isNull, reason: '第二句还在读，不能因为第一句迟到的回复而结束');
    pending.single.complete(1);
    await flush();
    expect(second, isTrue);
  });

  test('引擎报告的进度只交给正在读的那一段', () async {
    final e = SystemTtsEngine();
    final got = <int>[];
    unawaited(e.speak('甲乙丙。丁戊己。', onProgress: got.add));
    await flush();
    Future<void> report(String text, int start) =>
        messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('speak.onProgress', {
              'text': text,
              'start': '$start',
              'end': '${start + 1}',
              'word': text[start],
            }),
          ),
          (_) {},
        );
    await report('甲乙丙。丁戊己。', 4);
    await report('上一段的文字', 2);
    expect(got, [4]);
  });
}
