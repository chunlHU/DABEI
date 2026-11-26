import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';

import '../tts/tts_engine.dart';

/// 语音笔记的录音、播放和文字合成语音。都在本机完成，不联网。
/// 抽成接口，组件测试里换成假的。
abstract class NoteAudio {
  /// 有没有麦克风权限；[request] 为 true 时没有就向系统申请。
  Future<bool> micPermission({bool request = true});

  /// 开始录音到 [absPath]（AAC，.m4a）。
  Future<void> startRecording(String absPath);

  /// 停止录音。
  Future<void> stopRecording();

  /// 放弃录音（删掉文件）。
  Future<void> cancelRecording();

  /// 录音时的音量（0–1），画音量条用。
  Stream<double> get level;

  /// 新建一个播放器（用完 [NotePlayback.dispose]）。
  NotePlayback player();

  /// 用系统朗读引擎把 [text] 合成到 [absPath]（.wav），返回时长（毫秒）；失败返回 null。
  Future<int?> synthesize(String text, String absPath);
}

abstract class NotePlayback {
  /// 打开音频文件，返回时长。
  Future<Duration?> open(String absPath);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  Stream<Duration> get position;

  /// 正在播放（播完了为 false）
  Stream<bool> get playing;
  Future<void> dispose();
}

/// 真实实现：record（录音）、just_audio（播放）、系统朗读引擎（合成，和听书共用）。
class PluginNoteAudio implements NoteAudio {
  PluginNoteAudio(this._engine);

  /// 和听书共用的朗读引擎（文字转语音）
  final TtsEngine _engine;
  AudioRecorder? _recorder;

  AudioRecorder get _rec => _recorder ??= AudioRecorder();

  @override
  Future<bool> micPermission({bool request = true}) =>
      _rec.hasPermission(request: request);

  @override
  Future<void> startRecording(String absPath) async {
    await Directory(File(absPath).parent.path).create(recursive: true);
    await _rec.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 64000,
        sampleRate: 22050,
        numChannels: 1,
      ),
      path: absPath,
    );
  }

  @override
  Future<void> stopRecording() async {
    await _rec.stop();
  }

  @override
  Future<void> cancelRecording() => _rec.cancel();

  @override
  Stream<double> get level => _rec
      .onAmplitudeChanged(const Duration(milliseconds: 120))
      // 分贝（约 -60 到 0）换成 0–1
      .map((a) => ((a.current + 60) / 60).clamp(0.0, 1.0));

  @override
  NotePlayback player() => _JustAudioPlayback();

  @override
  Future<int?> synthesize(String text, String absPath) =>
      _engine.synthesizeToFile(text, absPath);
}

class _JustAudioPlayback implements NotePlayback {
  final _p = AudioPlayer();

  @override
  Future<Duration?> open(String absPath) => _p.setFilePath(absPath);

  @override
  Future<void> play() async {
    // 播完了再点：从头放
    if (_p.processingState == ProcessingState.completed) {
      await _p.seek(Duration.zero);
    }
    unawaited(_p.play());
  }

  @override
  Future<void> pause() => _p.pause();

  @override
  Future<void> seek(Duration to) => _p.seek(to);

  @override
  Stream<Duration> get position => _p.positionStream;

  @override
  Stream<bool> get playing => _p.playerStateStream.map(
    (s) => s.playing && s.processingState != ProcessingState.completed,
  );

  @override
  Future<void> dispose() => _p.dispose();
}

final noteAudioProvider = Provider<NoteAudio>(
  (ref) => PluginNoteAudio(ref.watch(ttsEngineProvider)),
);
