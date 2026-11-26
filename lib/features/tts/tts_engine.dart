import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

/// 系统朗读引擎里的一个发音人。
class TtsVoice {
  const TtsVoice(this.name, this.locale);

  final String name;
  final String locale;

  Map<String, String> toMap() => {'name': name, 'locale': locale};

  @override
  bool operator ==(Object other) =>
      other is TtsVoice && other.name == name && other.locale == locale;

  @override
  int get hashCode => Object.hash(name, locale);
}

/// 手机里装的一个朗读引擎（包名）。
class TtsEngineInfo {
  const TtsEngineInfo(this.id);

  final String id;

  /// 常见引擎的中文名；认不出的用包名的最后一段（太长时截短，面板里放得下）
  String get label {
    final known = _labels[id];
    if (known != null) return known;
    final last = id.split('.').last;
    return last.length > 12 ? '${last.substring(0, 12)}…' : last;
  }

  static const _labels = {
    'com.xiaomi.mibrain.speech': '小米语音引擎',
    'com.miui.voiceassist': '小爱语音引擎',
    'com.google.android.tts': 'Google 语音',
    'com.iflytek.speechcloud': '讯飞语音',
    'com.iflytek.speechsuite': '讯飞语音',
    'com.iflytek.tts': '讯飞语音',
    'com.huawei.hiai': '华为语音引擎',
    'com.huawei.ttsengine': '华为语音引擎',
    'com.hihonor.ttsengine': '荣耀语音引擎',
    'com.vivo.aiengine': 'vivo 语音引擎',
    'com.heytap.speechassist': 'OPPO 语音引擎',
    'com.coloros.speechassist': 'OPPO 语音引擎',
    'com.samsung.SMT': '三星语音引擎',
  };

  @override
  bool operator ==(Object other) => other is TtsEngineInfo && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// 朗读引擎。听书和文字笔记合成语音共用一个。抽成接口，测试里换成假的。
abstract class TtsEngine {
  /// 有没有能用的中文语音
  Future<bool> hasChinese();

  /// 手机里装的朗读引擎；默认用的是哪个
  Future<List<TtsEngineInfo>> engines();
  Future<String?> defaultEngine();

  /// 当前引擎里的中文发音人
  Future<List<TtsVoice>> chineseVoices();

  /// 引擎（null = 系统默认）、语速（1.0 = 正常，0.5–3.0）、发音人（null = 引擎默认）。下一段开始生效。
  Future<void> configure({
    required double rate,
    TtsVoice? voice,
    String? engine,
  });

  /// 读一段，读完返回 true；被 [stop] 打断或出错返回 false。
  /// 读的过程中，引擎支持的话用 [onProgress] 报告正在读这段里的第几个字（不支持的引擎不报告）。
  Future<bool> speak(String text, {void Function(int start)? onProgress});

  /// 停下（正在读的那一段的 [speak] 马上返回 false）。
  Future<void> stop();

  /// 预告接下来要读的一段（需要先合成的引擎可以提前准备，读到时不用等；系统引擎不用管）。
  Future<void> prepare(String text);

  /// 不听了：释放引擎占用的资源。
  Future<void> release();

  /// 把文字合成到音频文件（.wav），返回时长（毫秒）；失败返回 null。文字笔记转语音用。
  Future<int?> synthesizeToFile(String text, String absPath);
}

/// 一次合成 / 朗读的最多字数（安卓 TextToSpeech.getMaxSpeechInputLength 一般是 4000）
const maxSynthLength = 3900;

/// 用 flutter_tts 调系统朗读引擎（安卓 TextToSpeech；iOS AVSpeechSynthesizer，iOS 上还没实测）。
class SystemTtsEngine implements TtsEngine {
  final _tts = FlutterTts();
  Future<void>? _ready;
  String? _engine;

  /// 正在读的那一段：它自己的完成信号、文字、进度回调。
  /// 每一段的完成只结束它自己——停下后上一段迟到的"结束"不会算到下一段头上
  Completer<bool>? _speaking;
  String? _text;
  void Function(int start)? _onProgress;

  Future<void> _prepare() => _ready ??= () async {
    await _tts.awaitSpeakCompletion(true);
    await _tts.awaitSynthCompletion(true);
    await _tts.setLanguage('zh-CN');
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);
    // 出错时 flutter_tts 不会结束 speak 的等待：自己结束，免得播放卡住
    _tts.setErrorHandler((_) => _finish(_speaking, false));
    _tts.setProgressHandler((text, start, end, word) {
      if (text == _text) _onProgress?.call(start);
    });
  }();

  static void _finish(Completer<bool>? c, bool ok) {
    if (c != null && !c.isCompleted) c.complete(ok);
  }

  @override
  Future<bool> hasChinese() async {
    await _prepare();
    try {
      if (await _tts.isLanguageAvailable('zh-CN') == true) return true;
    } catch (_) {}
    return (await chineseVoices()).isNotEmpty;
  }

  @override
  Future<List<TtsEngineInfo>> engines() async {
    await _prepare();
    try {
      final list = await _tts.getEngines;
      if (list is List) return [for (final e in list) TtsEngineInfo('$e')];
    } catch (_) {}
    return const [];
  }

  @override
  Future<String?> defaultEngine() async {
    await _prepare();
    try {
      final e = await _tts.getDefaultEngine;
      return e == null ? null : '$e';
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<TtsVoice>> chineseVoices() async {
    await _prepare();
    final out = <TtsVoice>[];
    try {
      final voices = await _tts.getVoices;
      if (voices is! List) return out;
      for (final v in voices.whereType<Map<dynamic, dynamic>>()) {
        final name = '${v['name'] ?? ''}';
        final locale = '${v['locale'] ?? ''}';
        final l = locale.toLowerCase().replaceAll('_', '-');
        if (name.isEmpty) continue;
        if (l.startsWith('zh') || l.startsWith('cmn') || l.startsWith('yue')) {
          out.add(TtsVoice(name, locale));
        }
      }
    } catch (_) {}
    out.sort((a, b) => a.name.compareTo(b.name));
    return out;
  }

  @override
  Future<void> configure({
    required double rate,
    TtsVoice? voice,
    String? engine,
  }) async {
    await _prepare();
    if (engine != _engine) {
      final target = engine ?? await defaultEngine();
      if (target != null) await _tts.setEngine(target);
      _engine = engine;
      await _tts.setLanguage('zh-CN');
    }
    // flutter_tts 在安卓上把 0.5 当成正常语速
    await _tts.setSpeechRate((rate * 0.5).clamp(0.1, 2.0));
    if (voice != null) {
      await _tts.setVoice(voice.toMap());
    } else {
      await _tts.setLanguage('zh-CN');
    }
  }

  @override
  Future<bool> speak(
    String text, {
    void Function(int start)? onProgress,
  }) async {
    await _prepare();
    _finish(_speaking, false);
    final c = Completer<bool>();
    _speaking = c;
    _text = text;
    _onProgress = onProgress;
    unawaited(
      _tts
          .speak(text)
          .then(
            (r) => _finish(c, r == 1),
            onError: (Object _) => _finish(c, false),
          ),
    );
    return c.future;
  }

  @override
  Future<void> prepare(String text) async {}

  @override
  Future<void> release() async {}

  @override
  Future<void> stop() async {
    _finish(_speaking, false);
    _onProgress = null;
    _text = null;
    await _tts.stop();
  }

  @override
  Future<int?> synthesizeToFile(String text, String absPath) async {
    await _prepare();
    await Directory(File(absPath).parent.path).create(recursive: true);
    final input = text.length > maxSynthLength
        ? text.substring(0, maxSynthLength)
        : text;
    final r = await _tts.synthesizeToFile(input, absPath, true);
    final f = File(absPath);
    if (r != 1 || !f.existsSync() || f.lengthSync() < 100) return null;
    final p = AudioPlayer();
    try {
      return (await p.setFilePath(absPath))?.inMilliseconds;
    } finally {
      await p.dispose();
    }
  }
}

/// 整个 App 共用一个朗读引擎：手机系统的朗读引擎
final ttsEngineProvider = Provider<TtsEngine>((ref) => SystemTtsEngine());
