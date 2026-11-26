/// 同步的一条变更（和服务器 server/src/entities.ts 对应）。
///
/// - [entity]：`book`、`progress`、`note`、`purify_rule`、`shelf_group`
/// - [key]：书和进度用书的指纹（不同手机上同一本书的 id 不一样，指纹一样），其他用 uuid
/// - [updatedAt]：修改时间（Unix 毫秒），新的覆盖旧的
class SyncChange {
  const SyncChange({
    required this.entity,
    required this.key,
    required this.data,
    required this.updatedAt,
    this.deleted = false,
  });

  final String entity;
  final String key;
  final Map<String, dynamic> data;
  final int updatedAt;
  final bool deleted;

  Map<String, dynamic> toJson() => {
    'entity': entity,
    'key': key,
    'data': data,
    'updatedAt': updatedAt,
    'deleted': deleted,
  };

  static SyncChange? fromJson(Object? json) {
    if (json is! Map) return null;
    final entity = json['entity'], key = json['key'], at = json['updatedAt'];
    final data = json['data'];
    if (entity is! String || key is! String || at is! int) return null;
    return SyncChange(
      entity: entity,
      key: key,
      data: data is Map ? Map<String, dynamic>.from(data) : const {},
      updatedAt: at,
      deleted: json['deleted'] == true,
    );
  }

  @override
  String toString() =>
      'SyncChange($entity/$key @$updatedAt${deleted ? ' 删除' : ''})';
}

/// 同步的数据类型
abstract final class SyncEntity {
  static const book = 'book';
  static const progress = 'progress';
  static const note = 'note';
  static const purifyRule = 'purify_rule';
  static const shelfGroup = 'shelf_group';
  static const booklist = 'booklist';

  /// 划线、波浪线、高亮
  static const mark = 'mark';

  /// 笔记之间的关联（双链）
  static const noteLink = 'note_link';

  /// 读完的纸质书
  static const paperBook = 'paper_book';

  /// 应用拉下来的改动时的顺序：先分组和书（笔记、进度要按指纹找到本机的书）
  static const order = [
    shelfGroup,
    book,
    progress,
    note,
    noteLink,
    mark,
    purifyRule,
    booklist,
    paperBook,
  ];
}

/// 上传结果
class PushResult {
  const PushResult({required this.accepted, this.conflicts = const []});

  final int accepted;

  /// 服务器上的更新：本机照着改
  final List<SyncChange> conflicts;
}

/// 拉取的一页
class PullPage {
  const PullPage({
    required this.changes,
    required this.cursor,
    required this.more,
    this.reset = false,
  });

  final List<SyncChange> changes;
  final int cursor;
  final bool more;

  /// 服务器让从头拉（服务器数据被重置过）
  final bool reset;
}

/// 上传、拉取（真实实现是 [SyncApi]，测试里换成内存里的假服务器）。
abstract class SyncTransport {
  Future<PushResult> push(List<SyncChange> changes);
  Future<PullPage> pull(int cursor);
}
