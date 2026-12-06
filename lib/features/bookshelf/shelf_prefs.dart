import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/strings.dart';
import '../../app/strings_en.dart';
import '../../app/strings_zh_hans.dart';
import '../../app/strings_zh_hant.g.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/providers.dart';
import '../../platform/import_channel.dart';
import 'motto_background.dart';
import 'shelf_grouping.dart';
import 'widgets/cover_designs.dart';

// 书架的几项本地设置（不同步）：在读区显示哪些书、封面视图每排多高、书架语录。

/// 在读区显示：本次打开 App 后读过的 / 今天读过的 / 这周读过的
enum ReadingScope { session, today, week }

/// 封面视图每排的高度：等于列表视图两排（大封面）或一排（小封面）。两种视图切换时每排的细线位置不变。
enum GridRow { two, one }

/// 在读区的样子：一排书脊（最近的露出封面），或者一叠卡片（左右滑换书）
enum ReadingStyle { spines, cards }

class ShelfPrefs {
  const ShelfPrefs({
    this.scope = ReadingScope.session,
    this.gridRow = GridRow.two,
    this.style = ReadingStyle.spines,
    this.coverStyle,
  });

  final ReadingScope scope;
  final GridRow gridRow;
  final ReadingStyle style;

  /// 书没有封面时用哪种内置封面；null = 每本书随机一种
  final CoverStyle? coverStyle;

  ShelfPrefs copyWith({
    ReadingScope? scope,
    GridRow? gridRow,
    ReadingStyle? style,
    CoverStyle? coverStyle,
    bool randomCover = false,
  }) => ShelfPrefs(
    scope: scope ?? this.scope,
    gridRow: gridRow ?? this.gridRow,
    style: style ?? this.style,
    coverStyle: randomCover ? null : (coverStyle ?? this.coverStyle),
  );

  Map<String, dynamic> toJson() => {
    'scope': scope.name,
    'gridRow': gridRow.name,
    'style': style.name,
    'coverStyle': coverStyle?.name,
  };

  /// 缺的项、认不出的值用默认的（旧版本存的没有 style）
  factory ShelfPrefs.fromJson(Map<String, dynamic> m) {
    T pick<T extends Enum>(List<T> values, String k, T def) =>
        values.where((v) => v.name == m[k]).firstOrNull ?? def;
    const d = ShelfPrefs();
    return ShelfPrefs(
      scope: pick(ReadingScope.values, 'scope', d.scope),
      gridRow: pick(GridRow.values, 'gridRow', d.gridRow),
      style: pick(ReadingStyle.values, 'style', d.style),
      coverStyle: CoverStyle.values
          .where((v) => v.name == m['coverStyle'])
          .firstOrNull,
    );
  }
}

class ShelfPrefsController extends Notifier<ShelfPrefs> {
  static const key = 'shelf.prefs';

  @override
  ShelfPrefs build() {
    unawaited(_load());
    return const ShelfPrefs();
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    if (raw == null) return;
    try {
      state = ShelfPrefs.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      // 读不懂就用默认的
    }
  }

  Future<void> set(ShelfPrefs p) async {
    state = p;
    await ref
        .read(bookRepositoryProvider)
        .setSetting(key, jsonEncode(p.toJson()));
  }
}

final shelfPrefsProvider = NotifierProvider<ShelfPrefsController, ShelfPrefs>(
  ShelfPrefsController.new,
);

/// 在读区里的书：按 [scope] 选出来，读完的不要，从左到右按打开的先后排（最近打开的在最右边）。
/// [session] 是这次打开 App 后打开过的书（先后顺序）；今日 / 本周按最后打开的时间算（一周从周一开始）。
List<ShelfItem> readingNowItems(
  ReadingScope scope,
  List<ShelfItem> all,
  List<String> session,
  DateTime now,
) {
  bool unfinished(ShelfItem i) => ReadState.of(i) != ReadState.done;
  if (scope == ReadingScope.session) {
    final byId = {for (final i in all) i.book.id: i};
    return [
      for (final id in session)
        if (byId[id] case final i? when unfinished(i)) i,
    ];
  }
  final today = DateTime(now.year, now.month, now.day);
  final from = scope == ReadingScope.today
      ? today
      : today.subtract(Duration(days: today.weekday - DateTime.monday));
  final since = from.millisecondsSinceEpoch;
  return all
      .where((i) => (i.book.lastReadAt ?? 0) >= since && unfinished(i))
      .toList()
    ..sort((a, b) => a.book.lastReadAt!.compareTo(b.book.lastReadAt!));
}

// ---------------- 书架语录 ----------------

/// 书架语录左上角的小头像（预设几种，可以不要）
enum ShelfAvatar {
  leaf(Icons.spa_outlined, Color(0xFF7E9479)),
  cat(Icons.pets_outlined, Color(0xFFA8775E)),
  moon(Icons.nightlight_outlined, Color(0xFF45556A)),
  sun(Icons.wb_sunny_outlined, Color(0xFFAE8F57)),
  coffee(Icons.local_cafe_outlined, Color(0xFF6F5B4B)),
  book(Icons.auto_stories_outlined, Color(0xFF5D7C7A)),
  flower(Icons.local_florist_outlined, Color(0xFF7A6170)),
  mountain(Icons.landscape_outlined, Color(0xFF5E6E7E));

  const ShelfAvatar(this.icon, this.color);

  final IconData icon;
  final Color color;

  static ShelfAvatar? of(String? name) =>
      ShelfAvatar.values.where((a) => a.name == name).firstOrNull;
}

/// 书架语录：小头像（null = 不显示）和一句话（没写过时是默认的那句，跟着界面语言变；
/// 也可以不要这句话，只放一张照片）
class ShelfMotto {
  const ShelfMotto({
    this.avatar = ShelfAvatar.leaf,
    this._text,
    this.hideText = false,
    this.background = MottoBackground.mountain,
    this.photo,
    this.aiImage,
    this.aiPreset,
  });

  final ShelfAvatar? avatar;
  final String? _text;

  /// 不显示这句话（只看背景，比如一张合照）
  final bool hideText;

  /// 背景；选"我的图片"时 [photo] 是图片在 App 里的相对路径
  final MottoBackground background;
  final String? photo;

  /// 视觉模型照 [photo] 重画的图（相对路径）；有它时背景用它，原图留着可以换风格重画
  final String? aiImage;

  /// 重画用的风格（笔记卡片 AI 定制的那几种）
  final String? aiPreset;

  ShelfMotto copyWith({
    ShelfAvatar? avatar,
    bool hideAvatar = false,
    String? text,
    MottoBackground? background,
    String? photo,
  }) => ShelfMotto(
    avatar: hideAvatar ? null : (avatar ?? this.avatar),
    text: text ?? _text,
    hideText: hideText,
    background: background ?? this.background,
    photo: photo ?? this.photo,
    aiImage: aiImage,
    aiPreset: aiPreset,
  );

  /// 显示的那句话；不显示时是空串
  String get text => hideText ? '' : draft;

  /// 写下的那句话（藏起来了也留着，再打开显示时还是它）
  String get draft => _text ?? S.mottoDefault;

  /// 背景上实际铺的图：重画过的优先
  String? get shownPhoto => aiImage ?? photo;

  /// 自己写过（不是默认的那句）
  bool get custom => _text != null;

  static const maxLength = 30;
}

class ShelfMottoController extends Notifier<ShelfMotto> {
  static const key = 'shelf.motto';

  @override
  ShelfMotto build() {
    unawaited(_load());
    return const ShelfMotto();
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final text = (m['text'] as String?)?.trim() ?? '';
      String? str(String k) => m[k] is String ? m[k] as String : null;
      state = ShelfMotto(
        avatar: ShelfAvatar.of(m['avatar'] as String?),
        text: _isDefault(text) ? null : text,
        hideText: m['hideText'] == true,
        background: MottoBackgroundX.of(m['bg'] as String?),
        photo: str('bgPhoto'),
        aiImage: str('bgAi'),
        aiPreset: str('aiPreset'),
      );
    } on Object {
      // 读不懂就用默认的
    }
  }

  Future<void> set(ShelfMotto m) async {
    final t = (m._text ?? '').trim();
    final old = state;
    state = ShelfMotto(
      avatar: m.avatar,
      text: _isDefault(t) ? null : t,
      hideText: m.hideText,
      background: m.background,
      photo: m.photo,
      aiImage: m.photo == null ? null : m.aiImage,
      aiPreset: m.aiPreset,
    );
    // 换了图片、重画了：旧的删掉
    for (final (was, now) in [
      (old.photo, state.photo),
      (old.aiImage, state.aiImage),
    ]) {
      if (was != null && was != now) _delete(was);
    }
    await ref
        .read(bookRepositoryProvider)
        .setSetting(
          key,
          jsonEncode({
            'avatar': m.avatar?.name,
            'text': state._text ?? '',
            'hideText': state.hideText,
            'bg': m.background.name,
            'bgPhoto': state.photo,
            'bgAi': state.aiImage,
            'aiPreset': state.aiPreset,
          }),
        );
  }

  void _delete(String rel) {
    final f = File(ref.read(appPathsProvider).abs(rel));
    if (f.existsSync()) f.deleteSync();
  }

  /// 把视觉模型画好的图存进 App（还没用上；确定后由 [set] 记下，取消时调用方删掉）
  Future<String> saveAiImage(List<int> bytes, String ext) async {
    final rel = p.join(
      'profile',
      'motto_ai_${DateTime.now().millisecondsSinceEpoch}.$ext',
    );
    final f = File(ref.read(appPathsProvider).abs(rel));
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes, flush: true);
    return rel;
  }

  /// 从相册选一张图片做背景（复制到 App 里）；返回相对路径，取消返回 null
  Future<String?> pickPhoto() async {
    final paths = ref.read(appPathsProvider);
    final rel = p.join(
      'profile',
      'motto_${DateTime.now().millisecondsSinceEpoch}',
    );
    return await ImportChannel.pickImageTo(paths.abs(rel)) ? rel : null;
  }

  /// 空的、或者是任何一种语言里默认的那句：当成没写过（换语言后跟着变）
  static bool _isDefault(String t) =>
      t.isEmpty ||
      t == const StringsZhHans().mottoDefault ||
      t == const StringsZhHant().mottoDefault ||
      t == const StringsEn().mottoDefault;
}

final shelfMottoProvider = NotifierProvider<ShelfMottoController, ShelfMotto>(
  ShelfMottoController.new,
);
