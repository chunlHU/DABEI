import '../../data/book_repository.dart';
import '../../data/hidden_books.dart';

/// 退出 App 时正在读的书：下次打开 App 直接回到这本书的阅读页。
///
/// 进阅读页时记下，正常退出阅读页（返回书架）时清掉。App 在阅读页里被关掉
/// （划掉后台、系统回收）时来不及清，下次启动就还在——正好用来回到阅读页。
abstract final class LastReader {
  static const key = 'reader.open';

  static Future<void> opened(BookRepository repo, String bookId) =>
      repo.setSetting(key, bookId);

  /// 退出阅读页。记的已经是别的书（从这本书直接打开了另一本）时不动
  static Future<void> closed(BookRepository repo, String bookId) async {
    if (await repo.getSetting(key) == bookId) await repo.deleteSetting(key);
  }

  /// 启动时要回到的书；书删了、本机没有文件时不回（顺便清掉）。
  /// 隐藏书单里的书也不回：直接打开就绕过了密码
  static Future<String?> toRestore(BookRepository repo) async {
    final id = await repo.getSetting(key);
    if (id == null) return null;
    final book = await repo.byId(id);
    if (book == null ||
        book.filePath == null ||
        (await hiddenFingerprints(repo.db)).contains(book.fingerprint)) {
      await repo.deleteSetting(key);
      return null;
    }
    return id;
  }
}
