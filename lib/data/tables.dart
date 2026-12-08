import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

// 本地数据模型。
//
// 约定：
// - 时间一律存 Unix 毫秒（int），便于同步时跨设备比较（Last-Writer-Wins）。
// - 需要同步的表使用 uuid 字符串主键 + updatedAt + 软删除 deletedAt。
// - TXT 的位置一律是"原文件字节偏移量"，与编码、分章、净化无关。
// - 上线前 schemaVersion 可以随意调整；第一次发布之后，任何改动都必须写迁移。

/// 书籍。fingerprint 用于去重和跨设备匹配同一本书。
@DataClassName('Book')
class Books extends Table {
  TextColumn get id => text()();
  TextColumn get fingerprint => text().unique()();

  /// `txt` 或 `epub`
  TextColumn get format => text()();
  TextColumn get title => text()();
  TextColumn get author => text().nullable()();
  TextColumn get coverPath => text().nullable()();

  /// 本机没有文件（只有云端书单）时为空。
  TextColumn get filePath => text().nullable()();
  IntColumn get fileSize => integer()();

  /// TXT 编码（如 `gb18030`、`utf-8`），EPUB 为空。
  TextColumn get encoding => text().nullable()();

  /// TXT 分章规则 id，为空表示自动。
  TextColumn get chapterRule => text().nullable()();
  TextColumn get groupId => text().nullable()();

  /// 标签（JSON 字符串数组，比如 ["科幻","小说"]）；第一个是主标签，书脊视图按它分组。跟着账号同步。
  TextColumn get tags => text().withDefault(const Constant('[]'))();

  /// 自己设的阅读状态：reading（在读）/ unread（未读）/ done（读完）；
  /// 为空时按进度算（没打开过是未读，98% 以上是读完）。跟着账号同步。
  TextColumn get readState => text().nullable()();

  /// 文献信息（JSON：标题、作者、年份、期刊、DOI、citekey 等，见 `PaperMeta`），导出笔记时写进 Obsidian 的属性。
  /// 主要给 PDF 论文用；为空表示没填过。跟着账号同步
  TextColumn get paperMeta => text().nullable()();

  /// 资源类型：book（书籍）/ paper（文献）/ web（网页）。为空时按格式算（HTML 是网页，其他是书籍），
  /// 导入 PDF 时问一次。决定书架上"资源类型"怎么分、有没有文献信息、AI 防不防剧透。跟着账号同步
  TextColumn get kind => text().nullable()();
  IntColumn get addedAt => integer()();
  IntColumn get lastReadAt => integer().nullable()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// 最后改这条记录的是哪台设备（App 自己生成的安装编号，不是设备标识）。数据库触发器自动填，
  /// 以后同步时用来区分改动来源、冲突时给副本署名
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// TXT 章节索引（按原文件字节偏移量）。
@DataClassName('ChapterEntry')
@TableIndex(name: 'chapters_book_start', columns: {#bookId, #startByte})
class Chapters extends Table {
  TextColumn get bookId => text()();
  IntColumn get idx => integer()();
  TextColumn get title => text()();

  /// 1 = 卷 / 部 / 集，2 = 章 / 回 / 节
  IntColumn get level => integer()();
  IntColumn get startByte => integer()();
  IntColumn get endByte => integer()();

  @override
  Set<Column<Object>> get primaryKey => {bookId, idx};
}

/// EPUB 目录缓存（导入时解析一次）。
@DataClassName('TocCacheEntry')
class TocCache extends Table {
  TextColumn get bookId => text()();
  TextColumn get json => text()();

  @override
  Set<Column<Object>> get primaryKey => {bookId};
}

/// 阅读进度。locator 为 JSON。
@DataClassName('ReadingProgress')
class Progress extends Table {
  TextColumn get bookId => text()();
  TextColumn get locator => text()();
  RealColumn get percent => real()();
  IntColumn get updatedAt => integer()();
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {bookId};
}

/// 随笔记：框选文字记的笔记。不做高亮、划线、书签。
@DataClassName('Note')
@TableIndex(name: 'notes_book', columns: {#bookId})
class Notes extends Table {
  TextColumn get id => text()();
  TextColumn get bookId => text()();

  /// 最初创建的形式：`text` 或 `voice`。互相转换后另一种形式也会有内容。
  TextColumn get kind => text()();

  /// 笔记位置。
  TextColumn get locator => text()();

  /// 被框住的原文，用于搜索和位置容错。
  TextColumn get quote => text()();

  /// 文字笔记的内容，或语音笔记转写出的文字。
  TextColumn get body => text().nullable()();

  /// 录音文件（App 私有目录内的相对路径）；第一版只存本机，不同步。
  TextColumn get audioPath => text().nullable()();
  IntColumn get audioMs => integer().nullable()();

  /// 类别标签（JSON 字符串数组，比如 ["心得"]）和颜色标签（见 noteColors）。跟着账号同步。
  TextColumn get tags => text().withDefault(const Constant('[]'))();
  TextColumn get color => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// 最后改这条记录的是哪台设备（App 自己生成的安装编号，不是设备标识）。数据库触发器自动填，
  /// 以后同步时用来区分改动来源、冲突时给副本署名
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 净化规则。
@DataClassName('PurifyRule')
class PurifyRules extends Table {
  TextColumn get id => text()();
  TextColumn get pattern => text()();
  BoolColumn get isRegex => boolean()();

  /// `global` 或 `book`
  TextColumn get scope => text()();
  TextColumn get bookId => text().nullable()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();

  /// `builtin` / `user` / `auto`
  TextColumn get source => text()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// 最后改这条记录的是哪台设备（App 自己生成的安装编号，不是设备标识）。数据库触发器自动填，
  /// 以后同步时用来区分改动来源、冲突时给副本署名
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 书架分组。
@DataClassName('ShelfGroup')
class ShelfGroups extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get sort => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// 最后改这条记录的是哪台设备（App 自己生成的安装编号，不是设备标识）。数据库触发器自动填，
  /// 以后同步时用来区分改动来源、冲突时给副本署名
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 书单：一个书单一条记录，[books] 是书的指纹（JSON 数组，不同手机上同一本书指纹相同）。跟着账号同步。
@DataClassName('Booklist')
class Booklists extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get books => text().withDefault(const Constant('[]'))();
  IntColumn get sort => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// 最后改这条记录的是哪台设备（App 自己生成的安装编号，不是设备标识）。数据库触发器自动填，
  /// 以后同步时用来区分改动来源、冲突时给副本署名
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 读完的纸质书：自己录入的书名（必填）、作者（可以以后补），录入即算读完。
/// 只在阅读统计里出现（读完的书、总览的"读过"）。跟着账号同步。
@DataClassName('PaperBook')
class PaperBooks extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get author => text().nullable()();

  /// 读完的时间（录入的时间；以后可以改）
  IntColumn get finishedAt => integer()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// 最后改这条记录的是哪台设备（App 自己生成的安装编号，不是设备标识）
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 划线、波浪线、高亮：只记位置（和笔记一样的 NoteAnchor JSON，起止在同一段里）、样式、颜色，
/// 不存书里的文字。跟着账号同步。
@DataClassName('TextMark')
@TableIndex(name: 'marks_book', columns: {#bookId})
class Marks extends Table {
  TextColumn get id => text()();
  TextColumn get bookId => text()();
  TextColumn get locator => text()();

  /// line（直线）、wave（波浪线）、highlight（高亮）
  TextColumn get style => text()();
  TextColumn get color => text()();

  /// 这次划线在笔记里对应的那条"划线"笔记：一次划线一条笔记，划线分成几截时几截都指向它；
  /// 早期版本划的线为空（打开书翻到那里时补上）
  TextColumn get noteId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// 最后改这条记录的是哪台设备（App 自己生成的安装编号，不是设备标识）。数据库触发器自动填，
  /// 以后同步时用来区分改动来源、冲突时给副本署名
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 笔记之间的关联（双链）：一条有方向的记录——在 [fromNote] 里 @ 了 [toNote]，两边都显示。
/// 只认笔记编号（UUID），改笔记文字、换排版都不会断。删除是软删除；删笔记时它的关联一起删。
@DataClassName('NoteLink')
@TableIndex(name: 'note_links_from', columns: {#fromNote})
@TableIndex(name: 'note_links_to', columns: {#toNote})
class NoteLinks extends Table {
  TextColumn get id => text()();
  TextColumn get fromNote => text()();
  TextColumn get toNote => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  /// 最后改这条的设备
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 阅读记录（阅读统计用）：一次连续阅读一条，写好后不再改。
/// 编号是 UUID（不用自增编号：以后几台手机的记录合在一起时不会撞号）。
@DataClassName('ReadingSession')
@TableIndex(name: 'reading_sessions_started', columns: {#startedAt})
class ReadingSessions extends Table {
  TextColumn get id => text().clientDefault(() => const Uuid().v4())();
  TextColumn get bookId => text()();
  IntColumn get startedAt => integer()();
  IntColumn get durationMs => integer()();

  /// 这一段是在听书
  BoolColumn get listening => boolean().withDefault(const Constant(false))();

  /// 这一段读过的进度（0–1，往回翻不算）。乘以全书字数就是这一段大约读了多少字
  RealColumn get progressDelta => real().withDefault(const Constant(0))();

  /// 最后改这条记录的是哪台设备（App 自己生成的安装编号，不是设备标识）。数据库触发器自动填，
  /// 以后同步时用来区分改动来源、冲突时给副本署名
  TextColumn get deviceId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 本地设置（不同步）。value 为 JSON。
@DataClassName('SettingEntry')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// 待上传的本地变更（同步发件箱）。
@DataClassName('OutboxEntry')
class Outbox extends Table {
  IntColumn get seq => integer().autoIncrement()();
  TextColumn get entity => text()();
  TextColumn get entityId => text()();

  /// `upsert` 或 `delete`
  TextColumn get op => text()();
  TextColumn get payload => text()();
  IntColumn get createdAt => integer()();
}

/// 同步游标等元数据。
@DataClassName('SyncMetaEntry')
class SyncMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}
