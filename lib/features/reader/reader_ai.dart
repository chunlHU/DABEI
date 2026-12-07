import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../ai/ai_chat_sheet.dart';
import '../ai/ai_context.dart';
import '../ai/ai_data.dart';
import '../ai/ai_dock.dart';
import 'reader_listen.dart';
import 'render/content.dart';

/// 阅读页的 AI 问答：底部菜单里自动阅读小按钮旁边的入口。
///
/// 每次提问时从当前页往前收集已读的正文（用听书的章节来源，和页面上显示的一样，已净化），
/// 只发到当前页为止，不剧透。往前收集有上限：书很长时只取后面一部分，再加上目录和与问题有关的段落。
mixin ReaderAi<T extends ConsumerStatefulWidget> on ReaderListen<T> {
  /// 读到全书的多少（0–1）；TXT / EPUB 阅读页里覆盖
  double? get readPercent => null;

  /// 往前最多看多少节、多少字、多长时间（很长的书只取离当前页近的部分）
  static const maxSections = 400;
  static const maxChars = 1500000;
  static const maxTime = Duration(seconds: 4);

  /// 这本书的问答（在这本书的阅读页里，可以接着问）
  AiChatRequest bookAskRequest() => AiChatRequest(
    scope: AiChatStore.bookScope(bookId),
    title: S.aiAskBook,
    subtitle: '《$bookTitle》',
    bookId: bookId,
    emptyHint: S.aiBookEmpty,
    quick: S.aiBookQuick,
    quickPrompts: S.aiBookQuickPrompts,
    system: (q) async => bookSystemPrompt(await collectBookAsk(), q),
  );

  /// 平板上停靠的对话框（在阅读页外面）：阅读页关掉时把这本书的对话框一起关掉
  AiDockController? _dock;

  /// [toggle]：点的是菜单里的"问这本书"，平板上开着时再点是关掉
  void _openAsk({bool toggle = false}) {
    final r = bookAskRequest();
    _dock ??= ref.read(aiDockProvider.notifier);
    unawaited(showAiChat(context, r, book: r, toggle: toggle));
  }

  /// 平板上点了一下书页：开着 AI 对话框时先把它关掉（这一下不翻页、不呼出菜单）
  bool dismissAiDock() {
    if (ref.read(aiDockProvider) == null) return false;
    ref.read(aiDockProvider.notifier).close();
    return true;
  }

  @override
  void dispose() {
    final dock = _dock, id = bookId;
    // 不能在拆界面的这一帧里改 provider
    if (dock != null) unawaited(Future.microtask(() => dock.closeBook(id)));
    super.dispose();
  }

  VoidCallback askMenuAction() => () {
    setMenu(false);
    _openAsk(toggle: true);
  };

  /// 从书架上的 AI 对话里点了"打开这本书接着问"：书打开后直接弹出这本书的对话
  @override
  void bookOpened() {
    super.bookOpened();
    if (AiChatPanel.pendingBookAsk != bookId) return;
    AiChatPanel.pendingBookAsk = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openAsk();
    });
  }

  /// 这本书到当前页为止读过的内容
  Future<BookAskInfo> collectBookAsk() async {
    final p = pager;
    final page = p?.current;
    if (p == null || page == null) {
      return BookAskInfo(title: bookTitle, author: bookAuthor);
    }
    var c = page.layout.content;
    final end = p.pageEndOffset ?? c.end;
    final reversed = <ReadSection>[ReadSection(_title(c), textOf(c, end: end))];
    final book = createListenBook();
    var chars = reversed.first.text.length;
    var fromStart = true;
    final clock = Stopwatch()..start();
    while (true) {
      final prev = await book.sectionBefore(c);
      if (prev == null) break;
      if (reversed.length >= maxSections ||
          chars >= maxChars ||
          clock.elapsed > maxTime) {
        fromStart = false;
        break;
      }
      c = await book.content(prev);
      final t = textOf(c);
      chars += t.length;
      reversed.add(ReadSection(_title(c), t));
    }
    return BookAskInfo(
      title: bookTitle,
      author: bookAuthor,
      percent: readPercent,
      chapter: _title(page.layout.content),
      sections: reversed.reversed.toList(),
      fromStart: fromStart,
    );
  }

  String? _title(SectionContent c) => listenChapterTitle(c);
}

/// 一节的纯文字（一段一行）；[end] 不为空时只取这个位置之前的段落
String textOf(SectionContent c, {int? end}) {
  final buf = StringBuffer();
  for (final b in c.blocks) {
    if (b is! TextBlock) continue;
    if (end != null && b.offset >= end) break;
    final t = b.text.replaceAll('￼', '').trim();
    if (t.isEmpty) continue;
    if (buf.isNotEmpty) buf.write('\n');
    buf.write(t);
  }
  return buf.toString();
}
