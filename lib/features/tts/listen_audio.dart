import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'listen_controller.dart';

/// 听书的后台播放：前台服务 + 通知栏 / 锁屏 / 耳机按键控制，
/// 来电、其他 App 播放声音时暂停，结束后接着读；拔耳机暂停。
///
/// audio_service 每个进程只能初始化一次，所以这里是全局唯一的一个，谁在听书就把控制器挂上来。
class ListenAudioHandler extends BaseAudioHandler {
  ListenAudioHandler._();

  static Future<ListenAudioHandler>? _instance;

  /// 第一次听书时才初始化（不拖慢 App 启动）。
  static Future<ListenAudioHandler> instance() => _instance ??= _init();

  static Future<ListenAudioHandler> _init() async {
    final h = await AudioService.init(
      builder: ListenAudioHandler._,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.dabeidushu.app.tts',
        androidNotificationChannelName: '听书',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
    await h._listenSession();
    return h;
  }

  ListenController? _c;
  AudioSession? _session;

  /// 被来电等打断而暂停的（打断结束后自动接着读）
  bool _pausedByInterruption = false;

  /// 开始听一本书：通知栏显示书名、作者、章节名。
  Future<void> attach(
    ListenController c, {
    required String book,
    String? author,
    String? chapter,
  }) async {
    if (!identical(_c, c)) {
      _c?.removeListener(_sync);
      _c = c;
      c.addListener(_sync);
    }
    setChapter(book: book, author: author, chapter: chapter);
    await _session?.setActive(true);
    _sync();
  }

  String _book = '';
  String? _author;
  String? _chapter;

  /// 锁屏上已经显示的那一句、本章字数（变了才更新，免得锁屏一直闪）
  String? _shownText;
  int _shownChars = -1;

  /// 换章时更新锁屏 / 通知栏上的章节名。
  void setChapter({required String book, String? author, String? chapter}) {
    _book = book;
    _author = author;
    _chapter = chapter;
    _shownText = null;
    _sync();
  }

  /// 字数换成锁屏进度条上的时间（按估算的朗读速度）
  Duration _toTime(int chars, ListenController c) => Duration(
    milliseconds: (chars / c.charsPerSecond.clamp(0.5, 50) * 1000).round(),
  );

  /// 退出听书（离开阅读页）。
  Future<void> detach(ListenController c) async {
    if (!identical(_c, c)) return;
    c.removeListener(_sync);
    _c = null;
    _pausedByInterruption = false;
    playbackState.add(
      PlaybackState(processingState: AudioProcessingState.idle),
    );
    await _session?.setActive(false);
  }

  Future<void> _listenSession() async {
    final s = _session = await AudioSession.instance;
    await s.configure(const AudioSessionConfiguration.speech());
    s.interruptionEventStream.listen((e) {
      final c = _c;
      if (c == null) return;
      if (e.begin) {
        // 来电、导航播报、其他 App 放音乐：暂停，记下来
        if (c.playing && e.type != AudioInterruptionType.duck) {
          _pausedByInterruption = true;
          unawaited(c.pause());
        }
      } else {
        if (_pausedByInterruption && e.type == AudioInterruptionType.pause) {
          unawaited(c.resume());
        }
        _pausedByInterruption = false;
      }
    });
    // 拔耳机、断开蓝牙：暂停，不外放
    s.becomingNoisyEventStream.listen((_) {
      _pausedByInterruption = false;
      unawaited(_c?.pause());
    });
  }

  /// 锁屏 / 通知栏：标题是正在读的这一句，下面是章节名和书名；进度条是本章读到哪里。
  void _sync() {
    final c = _c;
    if (c == null) return;
    if (c.playing) _pausedByInterruption = false;
    final text = c.sentenceText;
    final total = c.chapterChars;
    if (text != _shownText || total != _shownChars) {
      _shownText = text;
      _shownChars = total;
      final chapter = _chapter?.isNotEmpty == true ? _chapter! : _book;
      mediaItem.add(
        MediaItem(
          id: '$_book/$chapter',
          title: text == null || text.isEmpty ? chapter : _short(text),
          artist: chapter,
          album: _author == null || _author!.isEmpty
              ? _book
              : '$_book · $_author',
          duration: total > 0 ? _toTime(total, c) : null,
        ),
      );
    }
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          if (c.playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {
          MediaAction.skipToPrevious,
          MediaAction.skipToNext,
          MediaAction.playPause,
          MediaAction.seek,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: c.active
            ? AudioProcessingState.ready
            : AudioProcessingState.idle,
        playing: c.playing,
        // 进度条：这一句开头在本章的位置；播放时系统按 1 倍速往前走，下一句开始时再校正
        updatePosition: _toTime(c.charsDone, c),
        speed: c.playing ? 1.0 : 0.0,
      ),
    );
  }

  /// 锁屏上一行放不下太长的句子
  static String _short(String s) =>
      s.length > 60 ? '${s.substring(0, 60)}…' : s;

  /// 拖锁屏上的进度条：跳到那个位置所在的一句
  @override
  Future<void> seek(Duration position) async {
    final c = _c;
    if (c == null) return;
    await c.seekChars(
      (position.inMilliseconds / 1000 * c.charsPerSecond).round(),
    );
  }

  // ---------------- 通知栏、锁屏、耳机按键 ----------------

  @override
  Future<void> play() async {
    _pausedByInterruption = false;
    await _session?.setActive(true);
    await _c?.resume();
  }

  @override
  Future<void> pause() async {
    _pausedByInterruption = false;
    await _c?.pause();
  }

  @override
  Future<void> skipToNext() async => _c?.next();

  @override
  Future<void> skipToPrevious() async => _c?.previous();

  @override
  Future<void> stop() async {
    await _c?.stop();
    await super.stop();
  }

  /// 从最近任务里划掉 App：停止
  @override
  Future<void> onTaskRemoved() => stop();
}

/// 阅读页用到的后台播放功能（抽成接口，组件测试里换成什么都不做的）。
abstract class ListenMedia {
  Future<void> attach(
    ListenController c, {
    required String book,
    String? author,
    String? chapter,
  });
  void setChapter({required String book, String? author, String? chapter});
  Future<void> detach(ListenController c);
}

/// 真实实现：第一次用到时才初始化 audio_service。
class SystemListenMedia implements ListenMedia {
  @override
  Future<void> attach(
    ListenController c, {
    required String book,
    String? author,
    String? chapter,
  }) async => (await ListenAudioHandler.instance()).attach(
    c,
    book: book,
    author: author,
    chapter: chapter,
  );

  @override
  void setChapter({required String book, String? author, String? chapter}) {
    ListenAudioHandler._instance?.then(
      (h) => h.setChapter(book: book, author: author, chapter: chapter),
    );
  }

  @override
  Future<void> detach(ListenController c) async {
    final h = await ListenAudioHandler._instance;
    await h?.detach(c);
  }
}

final listenMediaProvider = Provider<ListenMedia>((ref) => SystemListenMedia());
