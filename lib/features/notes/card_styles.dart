import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/strings.dart';
import '../../data/app_paths.dart';
import '../../data/providers.dart';
import '../../platform/import_channel.dart';

/// 笔记卡片的样式。都是代码画的（不用图片文件），换配色、换字体都不增加安装包大小。
enum CardTemplate {
  /// 经典：整张一个颜色，头像、昵称、大字（原来那款）
  classic,

  /// 双色：上浅下深两块颜色，中间浮着一张带阴影的卡片（参考双色色卡）
  duo,

  /// 纸页：几张纸错开叠着，带装订孔，左上角放书的封面
  paper,

  /// 浮雕：深色底上凸起一块浅色的牌子，带一枚压进去的圆章
  emboss,

  /// 信笺：浅色信纸、双线边框，右下角一方印章
  letter;

  String get label => S.cardTemplateNames[index];

  static CardTemplate of(String? name) =>
      values.where((t) => t.name == name).firstOrNull ?? CardTemplate.classic;
}

/// 双色配色：[light] 浅色（纸、底），[deep] 深色（字、色块）。
class CardPalette {
  const CardPalette(this.id, this.light, this.deep);

  /// 存在设置里的编号；[note] 是"跟着笔记的颜色"
  final String id;
  final Color light;
  final Color deep;

  /// 浅色上的字：深色再压暗一点（稻草黄配烟雾蓝这种深色不够深的，字也看得清）
  Color get ink {
    final hsl = HSLColor.fromColor(deep);
    return hsl.lightness <= 0.26 ? deep : hsl.withLightness(0.26).toColor();
  }

  /// 深色上的字：浅色再提亮一点
  Color get onDeep => Color.lerp(light, Colors.white, 0.35)!;

  String get label => id == noteId
      ? S.cardPaletteNote
      : S.cardPaletteNames[cardPalettes.indexWhere((x) => x.id == id) - 1];

  static const noteId = 'note';

  /// 跟着笔记颜色：深色是笔记的颜色（调到白字看得清），浅色是米白
  static CardPalette ofNote(Color deep) =>
      CardPalette(noteId, const Color(0xFFF2ECE1), deep);
}

/// 内置的配色（第一个"笔记颜色"的深色在用的时候才知道，这里放的是没选颜色时的鼠尾草绿）
const cardPalettes = [
  CardPalette(CardPalette.noteId, Color(0xFFF2ECE1), Color(0xFF55705D)),
  CardPalette('maple', Color(0xFFE6D8BF), Color(0xFF4E6B4F)), // 米杏配枫绿
  CardPalette('burgundy', Color(0xFFE0D4C6), Color(0xFF540D15)), // 象牙米白配勃艮第红
  CardPalette('straw', Color(0xFFDDBE72), Color(0xFF5F7488)), // 稻草黄配烟雾蓝
  CardPalette('forest', Color(0xFFEADDC3), Color(0xFF24402F)), // 香槟米配森林绿
  CardPalette('mist', Color(0xFFF1EADC), Color(0xFF4F6477)), // 奶油白配雾霾蓝
  CardPalette('ink', Color(0xFFE7E9E4), Color(0xFF262628)), // 月白配墨黑
  CardPalette('cocoa', Color(0xFFE5D8C3), Color(0xFF5B3F32)), // 燕麦配可可
  CardPalette('berry', Color(0xFFEAD6D2), Color(0xFF6B3A4B)), // 雾粉配莓紫
];

CardPalette cardPaletteOf(String? id) =>
    cardPalettes.where((x) => x.id == id).firstOrNull ?? cardPalettes.first;

/// 用户选的卡片样式：版式、配色、字体（null = 跟界面的标题字体）、背景图片（App 里的相对路径）
class NoteCardStyle {
  const NoteCardStyle({
    this.template = CardTemplate.classic,
    this.palette = CardPalette.noteId,
    this.fontId,
    this.photo,
  });

  final CardTemplate template;
  final String palette;
  final String? fontId;
  final String? photo;

  NoteCardStyle copyWith({
    CardTemplate? template,
    String? palette,
    String? fontId,
    bool clearFont = false,
    String? photo,
    bool clearPhoto = false,
  }) => NoteCardStyle(
    template: template ?? this.template,
    palette: palette ?? this.palette,
    fontId: clearFont ? null : (fontId ?? this.fontId),
    photo: clearPhoto ? null : (photo ?? this.photo),
  );

  Map<String, dynamic> toJson() => {
    'template': template.name,
    'palette': palette,
    'font': fontId,
    'photo': photo,
  };

  /// 认不出的值用默认的（以后加了样式、配色，旧数据照样能读）
  factory NoteCardStyle.fromJson(Map<String, dynamic> m) => NoteCardStyle(
    template: CardTemplate.of(m['template'] as String?),
    palette: cardPaletteOf(m['palette'] as String?).id,
    fontId: m['font'] is String ? m['font'] as String : null,
    photo: m['photo'] is String ? m['photo'] as String : null,
  );

  @override
  bool operator ==(Object other) =>
      other is NoteCardStyle &&
      other.template == template &&
      other.palette == palette &&
      other.fontId == fontId &&
      other.photo == photo;

  @override
  int get hashCode => Object.hash(template, palette, fontId, photo);
}

/// 上次用的卡片样式（下次生成卡片接着用），存在本地设置里
class NoteCardStyleController extends Notifier<NoteCardStyle> {
  static const key = 'notes.cardStyle';

  @override
  NoteCardStyle build() {
    unawaited(_load());
    return const NoteCardStyle();
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    if (raw == null) return;
    try {
      state = NoteCardStyle.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      // 读不懂就用默认的
    }
  }

  Future<void> set(NoteCardStyle s) async {
    final old = state.photo;
    state = s;
    // 换了背景图片：旧的那张删掉
    if (old != null && old != s.photo) {
      try {
        final f = File(ref.read(appPathsProvider).abs(old));
        if (f.existsSync()) f.deleteSync();
      } on FileSystemException {
        // 删不掉也没关系
      }
    }
    await ref
        .read(bookRepositoryProvider)
        .setSetting(key, jsonEncode(s.toJson()));
  }

  /// 从相册选一张图片做卡片背景（复制到 App 里）；返回相对路径，取消返回 null
  Future<String?> pickPhoto() async {
    final paths = ref.read(appPathsProvider);
    final rel = p.join(
      'profile',
      'card_${DateTime.now().millisecondsSinceEpoch}',
    );
    return await ImportChannel.pickImageTo(paths.abs(rel)) ? rel : null;
  }
}

final noteCardStyleProvider =
    NotifierProvider<NoteCardStyleController, NoteCardStyle>(
      NoteCardStyleController.new,
    );
