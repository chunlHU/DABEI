import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../data/providers.dart';
import '../bookshelf/library.dart';
import '../pdf/pdf_reader_view.dart';
import 'epub_reader_view.dart';
import 'txt_reader_view.dart';

/// 阅读页：TXT 用 [TxtReaderView]，EPUB 用 [EpubReaderView]（都是原生排版）。
class ReaderPage extends ConsumerStatefulWidget {
  const ReaderPage({super.key, required this.bookId, this.noteId});

  final String bookId;

  /// 打开后跳到这条笔记的位置（从全部笔记跳过来）
  final String? noteId;

  @override
  ConsumerState<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends ConsumerState<ReaderPage> {
  @override
  void initState() {
    super.initState();
    // 记下打开时间；书架上的位置不变，放进"本次在读"
    unawaited(ref.read(bookRepositoryProvider).markOpened(widget.bookId));
    // 不能在页面构建时改 provider：等这一帧画完
    final reads = ref.read(sessionReadsProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => reads.opened(widget.bookId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(bookProvider(widget.bookId));
    final book = async.value;
    if (book == null) {
      return Scaffold(
        appBar: AppBar(),
        body: async.isLoading ? null : Center(child: Text(S.readerBookMissing)),
      );
    }
    if (book.filePath == null) {
      // 其他设备同步过来、本机还没导入的书
      return Scaffold(
        appBar: AppBar(title: Text(book.title)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(S.shelfMissingTap, textAlign: TextAlign.center),
          ),
        ),
      );
    }
    return switch (book.format) {
      'epub' => EpubReaderView(
        key: ValueKey(book.id),
        book: book,
        noteId: widget.noteId,
      ),
      // PDF 简化版：只显示页面
      'pdf' => PdfReaderView(key: ValueKey(book.id), book: book),
      _ => TxtReaderView(
        key: ValueKey(book.id),
        book: book,
        noteId: widget.noteId,
      ),
    };
  }
}
