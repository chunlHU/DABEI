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

/// 预设的小头像（我的形象；书架语录左下角也显示它，可以不要）。
/// 以前还有书本、花、山三种，选过的人换成默认的叶子
enum ShelfAvatar {
  leaf(Icons.spa_outlined, Color(0xFF7E9479)),
  cat(Icons.pets_outlined, Color(0xFFA8775E)),
  moon(Icons.nightlight_outlined, Color(0xFF45556A)),
  sun(Icons.wb_sunny_outlined, Color(0xFFAE8F57)),
  coffee(Icons.local_cafe_outlined, Color(0xFF6F5B4B));

  const ShelfAvatar(this.icon, this.color);

  final IconData icon;
  final Color color;

  static ShelfAvatar? of(String? name) =>
      ShelfAvatar.values.where((a) => a.name == name).firstOrNull;
}

/// 书架语录：小头像（null = 不显示）和一句话（没写过时是默认的那句，跟着界面语言变；
/// 也可以不要这句话，只放照片）
class ShelfMotto {
  const ShelfMotto({
    this.avatar = ShelfAvatar.leaf,
    this._text,
    this.hideText = false,
    this.background = MottoBackground.mountain,
    this.photos = const [],
    this.interval = defaultInterval,
    this.photoOpacity = mottoPhotoOpacity,
  });

  final ShelfAvatar? avatar;
  final String? _text;

  /// 不显示这句话（只看背景，比如一张合照）
  final bool hideText;

  /// 背景；选"我的图片"时 [photos] 是图片在 App 里的相对路径（几张时轮流显示）
  final MottoBackground background;
  final List<String> photos;

  /// 几张照片时多久换一张（秒）
  final int interval;

  /// 显示这句话时照片的不透明度（不显示这句话时照片原样铺满）
  final double photoOpacity;

  /// 最多放几张照片
  static const maxPhotos = 9;

  /// 换照片的间隔可选：5 秒、15 秒、30 秒、1 分钟、5 分钟
  static const intervals = [5, 15, 30, 60, 300];
  static const defaultInterval = 15;

  /// 透明度滑杆的范围（太淡就看不出照片了）
  static const minOpacity = 0.1;

  ShelfMotto copyWith({
    ShelfAvatar? avatar,
    bool hideAvatar = false,
    String? text,
    MottoBackground? background,
    List<String>? photos,
    int? interval,
    double? photoOpacity,
  }) => ShelfMotto(
    avatar: hideAvatar ? null : (avatar ?? this.avatar),
    text: text ?? _text,
    hideText: hideText,
    background: background ?? this.background,
    photos: photos ?? this.photos,
    interval: interval ?? this.interval,
    photoOpacity: photoOpacity ?? this.photoOpacity,
  );

  /// 显示的那句话；不显示时是空串
  String get text => hideText ? '' : draft;

  /// 写下的那句话（藏起来了也留着，再打开显示时还是它）
  String get draft => _text ?? S.mottoDefault;

  /// 背景上实际铺的照片（不是"我的图片"时为空）
  List<String> get shownPhotos =>
      background == MottoBackground.photo ? photos : const [];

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
      final photos = [
        for (final x in m['photos'] as List? ?? const [])
          if (x is String) x,
      ];
      // 0.9.7 以前只有一张照片（可能还有 AI 重画的一张，那时铺的是重画的）：
      // 留下铺着的那张，另一张删掉
      if (photos.isEmpty) {
        final ai = str('bgAi'), photo = str('bgPhoto');
        if (ai ?? photo case final shown?) photos.add(shown);
        if (ai != null && photo != null) _delete(photo);
      }
      final interval = (m['interval'] as num?)?.toInt();
      state = ShelfMotto(
        avatar: ShelfAvatar.of(m['avatar'] as String?),
        text: _isDefault(text) ? null : text,
        hideText: m['hideText'] == true,
        background: MottoBackgroundX.of(m['bg'] as String?),
        photos: photos,
        interval: ShelfMotto.intervals.contains(interval)
            ? interval!
            : ShelfMotto.defaultInterval,
        photoOpacity: ((m['opacity'] as num?)?.toDouble() ?? mottoPhotoOpacity)
            .clamp(ShelfMotto.minOpacity, 1.0),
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
      photos: m.photos,
      interval: m.interval,
      photoOpacity: m.photoOpacity,
    );
    // 去掉了的照片：文件删掉
    for (final was in old.photos) {
      if (!state.photos.contains(was)) _delete(was);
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
            'photos': state.photos,
            'interval': state.interval,
            'opacity': state.photoOpacity,
          }),
        );
  }

  void _delete(String rel) {
    final f = File(ref.read(appPathsProvider).abs(rel));
    if (f.existsSync()) f.deleteSync();
  }

  /// 从相册选几张图片做背景（复制到 App 里，最多 [max] 张）；返回相对路径，取消时为空
  Future<List<String>> pickPhotos({int max = ShelfMotto.maxPhotos}) async {
    final paths = ref.read(appPathsProvider);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final rels = <String, String>{};
    final got = await ImportChannel.pickImagesTo((i) {
      final rel = p.join('profile', 'motto_${stamp}_$i');
      rels[paths.abs(rel)] = rel;
      return paths.abs(rel);
    }, max: max);
    return [for (final a in got) ?rels[a]];
  }

  /// 这次选了、但没用上的照片删掉（取消、又去掉了）
  void dropUnsaved(Iterable<String> rels) {
    for (final r in rels) {
      if (!state.photos.contains(r)) _delete(r);
    }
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
