import 'dart:async';
import 'dart:io';

import 'package:dabeidushu/features/notes/note_audio.dart';

/// 假的录音 / 播放 / 合成：录音就是写一个小文件，合成把文字写进文件。
class FakeNoteAudio implements NoteAudio {
  FakeNoteAudio({this.allowMic = true, this.synthOk = true});

  /// 申请权限时用户点不点"允许"
  bool allowMic;
  bool synthOk;
  bool granted = false;
  int permissionRequests = 0;
  String? recordingTo;
  final synthesized = <String>[];

  @override
  Future<bool> micPermission({bool request = true}) async {
    if (request && !granted) {
      permissionRequests++;
      granted = allowMic;
    }
    return granted;
  }

  @override
  Future<void> startRecording(String absPath) async {
    File(absPath)
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(256, 7));
    recordingTo = absPath;
  }

  @override
  Future<void> stopRecording() async => recordingTo = null;

  @override
  Future<void> cancelRecording() async {
    final f = recordingTo == null ? null : File(recordingTo!);
    if (f != null && f.existsSync()) f.deleteSync();
    recordingTo = null;
  }

  @override
  Stream<double> get level => const Stream.empty();

  @override
  NotePlayback player() => _FakePlayback();

  @override
  Future<int?> synthesize(String text, String absPath) async {
    if (!synthOk) return null;
    File(absPath)
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    synthesized.add(text);
    return 1500;
  }
}

class _FakePlayback implements NotePlayback {
  @override
  Future<Duration?> open(String absPath) async => const Duration(seconds: 3);
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration to) async {}
  @override
  Stream<Duration> get position => const Stream.empty();
  @override
  Stream<bool> get playing => const Stream.empty();
  @override
  Future<void> dispose() async {}
}
