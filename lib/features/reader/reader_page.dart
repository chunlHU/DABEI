import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../data/book_repository.dart';
import '../../data/providers.dart';
import '../bookshelf/library.dart';
import '../pdf/pdf_reader_view.dart';
import '../settings/reader_settings.dart';
import 'epub_reader_view.dart';
import 'last_reader.dart';
import 'reader_route.dart';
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
  bool _marked = false;
  BookRepository? _repo;

  @override
  void dispose() {
    // 正常退出阅读页：下次打开 App 不用回到这里（App 被关掉时不会走到这里）
    if (_repo case final repo?) {
      unawaited(
        LastReader.closed(repo, widget.bookId).catchError((Object _) {}),
      );
    }
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_marked) return;
    _marked = true;
    // 记下打开时间；书架上的位置不变，放进"本次在读"。
    // 等阅读页滑进来以后再记：底下的书架会跟着更新，放在滑动当中会卡一下
    afterReaderEntered(context, () {
      // 不能在页面构建时改 provider：等这一帧画完
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final repo = ref.read(bookRepositoryProvider);
        _repo = repo;
        unawaited(repo.markOpened(widget.bookId));
        unawaited(LastReader.opened(repo, widget.bookId));
        ref.read(sessionReadsProvider.notifier).opened(widget.bookId);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(bookProvider(widget.bookId));
    final book = async.value;
    if (book == null && async.isLoading) {
      // 书的信息还在读（几毫秒）：先画一张和书页同色的纸，滑进来时不闪一下空白的标题栏
      final s =
          ref.watch(readerSettingsProvider).value ?? const ReaderSettings();
      return ColoredBox(
        color: s.effectiveTheme(Theme.of(context).brightness).background,
      );
    }
    if (book == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(S.readerBookMissing)),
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
      'pdf' => PdfReaderView(
        key: ValueKey(book.id),
        book: book,
        noteId: widget.noteId,
      ),
      _ => TxtReaderView(
        key: ValueKey(book.id),
        book: book,
        noteId: widget.noteId,
      ),
    };
  }
}
