import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// 平板上 PDF 旁边的笔记栏：展开、折叠成一窄列小卡片、收起（只留边上一个小把手）
enum PdfNotesMode { open, folded, closed }

/// 笔记栏展开时显示什么：笔记卡片列表、白板（这本书的一块手写白板）、按目录排的大纲。
/// 三种用的是同一份笔记
enum PdfNotesView { cards, board, outline }

/// PDF 阅读页自己的设置（所有 PDF 共用，只存本机，不同步：手机和平板各用各的）。
/// 背景色用阅读设置里的主题（和 TXT / EPUB 同一个）。
class PdfPrefs {
  const PdfPrefs({
    this.scroll = false,
    this.horizontal = false,
    this.toolsExpanded = true,
    this.toolsVertical = true,
    this.toolOpacity = 0.7,
    this.notesLeft = false,
    this.tintPages = true,
    this.autoSpeed = 4,
    this.notesRatio = 0.36,
    this.notesMode = PdfNotesMode.open,
    this.notesModePortrait = PdfNotesMode.folded,
    this.notesPageOnly = true,
    this.notesView = PdfNotesView.cards,
    this.boardFingerScroll = false,
  });

  /// 翻页方式：false = 左右一页一页翻，true = 上下连续滚动
  final bool scroll;

  /// 连续滚动时左右滑（一页接一页横着排）；false 是上下滚
  final bool horizontal;

  /// 页面底部的编辑工具：展开成一排按钮，还是收成一个小圆钮（点开再展开）
  final bool toolsExpanded;

  /// 编辑工具在页面右边竖着一列；false 是在底下横着一行
  final bool toolsVertical;

  /// 编辑工具按钮的不透明度（0.3–1）
  final double toolOpacity;

  /// 平板横屏时笔记栏在左边（默认在右边）
  final bool notesLeft;

  /// 页面的白底换成背景色（黑字换成主题的字色）：夜间主题下页面不再是一大块白
  final bool tintPages;

  /// 自动阅读速度（1–10）：上下滚动时每秒滚多少，左右翻页时隔几秒翻一页
  final int autoSpeed;

  /// 笔记栏展开时占整个宽度的比例（拖动中间的分隔线调整）
  final double notesRatio;

  /// 平板横屏 / 竖屏时笔记栏的样子（竖屏默认折叠，页面大一些）
  final PdfNotesMode notesMode;
  final PdfNotesMode notesModePortrait;

  /// 笔记栏只列当前页的笔记（翻页时跟着换）；false 列出整本书的
  final bool notesPageOnly;

  /// 笔记栏显示卡片、白板还是大纲
  final PdfNotesView notesView;

  /// 白板上手指只用来滑动（手掌按钮）：用手写笔写字时手掌碰到屏幕不会画出线
  final bool boardFingerScroll;

  static const minOpacity = 0.3;
  static const minNotesRatio = 0.22;
  static const maxNotesRatio = 0.6;

  PdfNotesMode notesModeFor({required bool portrait}) =>
      portrait ? notesModePortrait : notesMode;

  /// 上下连续时每秒滚多少逻辑像素
  double get scrollPerSecond => 6.0 * autoSpeed;

  /// 左右翻页时每页停几秒
  Duration get pageInterval =>
      Duration(milliseconds: (120000 / (autoSpeed + 2)).round());

  PdfPrefs copyWith({
    bool? scroll,
    bool? horizontal,
    bool? toolsExpanded,
    bool? toolsVertical,
    double? toolOpacity,
    bool? notesLeft,
    bool? tintPages,
    int? autoSpeed,
    double? notesRatio,
    PdfNotesMode? notesMode,
    PdfNotesMode? notesModePortrait,
    bool? notesPageOnly,
    PdfNotesView? notesView,
    bool? boardFingerScroll,
  }) => PdfPrefs(
    scroll: scroll ?? this.scroll,
    horizontal: horizontal ?? this.horizontal,
    toolsExpanded: toolsExpanded ?? this.toolsExpanded,
    toolsVertical: toolsVertical ?? this.toolsVertical,
    toolOpacity: toolOpacity ?? this.toolOpacity,
    notesLeft: notesLeft ?? this.notesLeft,
    tintPages: tintPages ?? this.tintPages,
    autoSpeed: autoSpeed ?? this.autoSpeed,
    notesRatio: notesRatio ?? this.notesRatio,
    notesMode: notesMode ?? this.notesMode,
    notesModePortrait: notesModePortrait ?? this.notesModePortrait,
    notesPageOnly: notesPageOnly ?? this.notesPageOnly,
    notesView: notesView ?? this.notesView,
    boardFingerScroll: boardFingerScroll ?? this.boardFingerScroll,
  );

  Map<String, Object?> toJson() => {
    'scroll': scroll,
    'horizontal': horizontal,
    'toolsExpanded': toolsExpanded,
    'toolsVertical': toolsVertical,
    'toolOpacity': toolOpacity,
    'notesLeft': notesLeft,
    'tintPages': tintPages,
    'autoSpeed': autoSpeed,
    'notesRatio': notesRatio,
    'notesMode': notesMode.name,
    'notesModePortrait': notesModePortrait.name,
    'notesPageOnly': notesPageOnly,
    'notesView': notesView.name,
    'boardFingerScroll': boardFingerScroll,
  };

  factory PdfPrefs.fromJson(Map<String, Object?> j) {
    const d = PdfPrefs();
    bool b(String k, bool def) => j[k] is bool ? j[k]! as bool : def;
    PdfNotesMode mode(String k, PdfNotesMode def) =>
        PdfNotesMode.values.asNameMap()[j[k]] ?? def;
    return PdfPrefs(
      scroll: b('scroll', d.scroll),
      horizontal: b('horizontal', d.horizontal),
      toolsExpanded: b('toolsExpanded', d.toolsExpanded),
      toolsVertical: b('toolsVertical', d.toolsVertical),
      toolOpacity: ((j['toolOpacity'] as num?)?.toDouble() ?? d.toolOpacity)
          .clamp(minOpacity, 1.0),
      notesLeft: b('notesLeft', d.notesLeft),
      tintPages: b('tintPages', d.tintPages),
      autoSpeed: ((j['autoSpeed'] as num?)?.toInt() ?? d.autoSpeed).clamp(
        1,
        10,
      ),
      notesRatio: ((j['notesRatio'] as num?)?.toDouble() ?? d.notesRatio).clamp(
        minNotesRatio,
        maxNotesRatio,
      ),
      notesMode: mode('notesMode', d.notesMode),
      notesModePortrait: mode('notesModePortrait', d.notesModePortrait),
      notesPageOnly: b('notesPageOnly', d.notesPageOnly),
      notesView: PdfNotesView.values.asNameMap()[j['notesView']] ?? d.notesView,
      boardFingerScroll: b('boardFingerScroll', d.boardFingerScroll),
    );
  }
}

class PdfPrefsController extends Notifier<PdfPrefs> {
  static const key = 'pdf.view';

  @override
  PdfPrefs build() {
    unawaited(_load());
    return const PdfPrefs();
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    if (raw == null || !ref.mounted) return;
    try {
      state = PdfPrefs.fromJson(
        (jsonDecode(raw) as Map).cast<String, Object?>(),
      );
    } on Object {
      // 读不懂就用默认的
    }
  }

  Future<void> change(PdfPrefs Function(PdfPrefs) edit) async {
    state = edit(state);
    await ref
        .read(bookRepositoryProvider)
        .setSetting(key, jsonEncode(state.toJson()));
  }
}

final pdfPrefsProvider = NotifierProvider<PdfPrefsController, PdfPrefs>(
  PdfPrefsController.new,
);

/// 这本 PDF 从右往左读（左右翻页、左右连续时；上下连续不分左右）。
/// 每本书各记各的（同一个人既读横排论文也读竖排漫画、古籍），默认从左往右；只存本机
class PdfRtlController extends AsyncNotifier<bool> {
  PdfRtlController(this.bookId);

  final String bookId;

  static String keyOf(String bookId) => 'pdf.rtl.$bookId';

  @override
  Future<bool> build() async =>
      await ref.read(bookRepositoryProvider).getSetting(keyOf(bookId)) == '1';

  Future<void> set(bool rtl) async {
    if (state.value == rtl) return;
    state = AsyncData(rtl);
    final repo = ref.read(bookRepositoryProvider);
    await (rtl
        ? repo.setSetting(keyOf(bookId), '1')
        : repo.deleteSetting(keyOf(bookId)));
  }
}

final pdfRtlProvider =
    AsyncNotifierProvider.family<PdfRtlController, bool, String>(
      PdfRtlController.new,
    );
