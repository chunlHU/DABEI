import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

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

  static const minOpacity = 0.3;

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
  }) => PdfPrefs(
    scroll: scroll ?? this.scroll,
    horizontal: horizontal ?? this.horizontal,
    toolsExpanded: toolsExpanded ?? this.toolsExpanded,
    toolsVertical: toolsVertical ?? this.toolsVertical,
    toolOpacity: toolOpacity ?? this.toolOpacity,
    notesLeft: notesLeft ?? this.notesLeft,
    tintPages: tintPages ?? this.tintPages,
    autoSpeed: autoSpeed ?? this.autoSpeed,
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
  };

  factory PdfPrefs.fromJson(Map<String, Object?> j) {
    const d = PdfPrefs();
    bool b(String k, bool def) => j[k] is bool ? j[k]! as bool : def;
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
