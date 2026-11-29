import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// App 私有目录。数据库里只存相对路径（如 `books/xxx.txt`），
/// 因为 iOS 每次更新 App 后沙盒的绝对路径都会变。
class AppPaths {
  const AppPaths(this.base);

  /// Android: /data/user/0/<包名>/files；iOS: Library/Application Support
  final String base;

  static const booksDir = 'books';
  static const coversDir = 'covers';

  /// 语音笔记的录音、文字笔记合成的语音（只存本机）
  static const notesDir = 'notes';

  /// 随时可以删掉重新生成的缓存（PDF 卡片的切分结果、渲染好的卡片图片）；不进备份
  static const cacheDir = 'cache';

  String abs(String relative) => p.join(base, relative);
}

/// 在 main() 里用真实目录覆盖；测试里用临时目录覆盖。
final appPathsProvider = Provider<AppPaths>(
  (ref) => throw UnimplementedError('appPathsProvider 需要在 main() 中初始化'),
);
