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
  letter,

  /// AI 定制：自己的照片让画图模型按风格重画，铺在上面；字由 App 排在下面的纸面上（不让 AI 写字：
  /// 模型写中文常出错，也保证"大备读书"一定在）
  ai;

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

/// 用户选的卡片样式：版式、配色、字体（null = 跟界面的标题字体）、背景图片（App 里的相对路径）；
/// AI 定制另有：风格、改过的提示词（null = 用风格自带的），和这次的原照片、画好的图（都是相对路径）。
/// 照片和画好的图只在这次生成卡片时用（不存下来）：下次打开先看示例效果，照片那里是空的，
/// 不会把上次的照片、上次画的图又带出来。
class NoteCardStyle {
  const NoteCardStyle({
    this.template = CardTemplate.classic,
    this.palette = CardPalette.noteId,
    this.fontId,
    this.photo,
    this.aiPhoto,
    this.aiImage,
    this.aiPreset = 'oil',
    this.aiPrompt,
  });

  final CardTemplate template;
  final String palette;
  final String? fontId;
  final String? photo;
  final String? aiPhoto;
  final String? aiImage;
  final String aiPreset;
  final String? aiPrompt;

  NoteCardStyle copyWith({
    CardTemplate? template,
    String? palette,
    String? fontId,
    bool clearFont = false,
    String? photo,
    bool clearPhoto = false,
    String? aiPhoto,
    bool clearAiPhoto = false,
    String? aiImage,
    bool clearAiImage = false,
    String? aiPreset,
    String? aiPrompt,
    bool clearAiPrompt = false,
  }) => NoteCardStyle(
    template: template ?? this.template,
    palette: palette ?? this.palette,
    fontId: clearFont ? null : (fontId ?? this.fontId),
    photo: clearPhoto ? null : (photo ?? this.photo),
    aiPhoto: clearAiPhoto ? null : (aiPhoto ?? this.aiPhoto),
    aiImage: clearAiImage ? null : (aiImage ?? this.aiImage),
    aiPreset: aiPreset ?? this.aiPreset,
    aiPrompt: clearAiPrompt ? null : (aiPrompt ?? this.aiPrompt),
  );

  /// 生成时用的风格描述：改过的，或者风格自带的
  String get aiStylePrompt => aiPrompt ?? aiCardPresetOf(aiPreset).prompt;

  Map<String, dynamic> toJson() => {
    'template': template.name,
    'palette': palette,
    'font': fontId,
    'photo': photo,
    'aiPreset': aiPreset,
    'aiPrompt': aiPrompt,
  };

  /// 认不出的值用默认的（以后加了样式、配色，旧数据照样能读）
  factory NoteCardStyle.fromJson(Map<String, dynamic> m) {
    String? str(String k) => m[k] is String ? m[k] as String : null;
    return NoteCardStyle(
      template: CardTemplate.of(str('template')),
      palette: cardPaletteOf(str('palette')).id,
      fontId: str('font'),
      photo: str('photo'),
      aiPreset: aiCardPresetOf(str('aiPreset')).id,
      aiPrompt: str('aiPrompt'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NoteCardStyle &&
      other.template == template &&
      other.palette == palette &&
      other.fontId == fontId &&
      other.photo == photo &&
      other.aiPhoto == aiPhoto &&
      other.aiImage == aiImage &&
      other.aiPreset == aiPreset &&
      other.aiPrompt == aiPrompt;

  @override
  int get hashCode => Object.hash(
    template,
    palette,
    fontId,
    photo,
    aiPhoto,
    aiImage,
    aiPreset,
    aiPrompt,
  );
}

/// AI 定制的风格：[prompt] 是给用户看、可以改的风格描述；发给模型时再加上 [aiCardPromptTail]。
class AiCardPreset {
  const AiCardPreset(this.id, this.prompt);

  final String id;
  final String prompt;

  String get label => S.cardAiPresetNames[aiCardPresets.indexOf(this)];
}

/// 提示词用中文写：两家模型都认中文，用户也看得懂、好改
const aiCardPresets = [
  AiCardPreset('oil', '把这张照片重新画成印象派厚涂油画：笔触厚重，看得见画刀和颜料的肌理，光线温暖，色彩丰富而柔和。'),
  AiCardPreset('watercolor', '把这张照片重新画成水彩绘本插画：透明的水彩晕染，线条轻柔，色彩清新，留白干净。'),
  AiCardPreset('ink', '把这张照片重新画成中国水墨画：以墨色的浓淡干湿表现层次，略施淡彩，笔意简练，有宣纸的质感。'),
  AiCardPreset('anime', '把这张照片重新画成清新的手绘动画风格：柔和的平涂上色，明亮通透的天空和光影，细腻的手绘背景。'),
];

AiCardPreset aiCardPresetOf(String? id) =>
    aiCardPresets.where((x) => x.id == id).firstOrNull ?? aiCardPresets.first;

/// 每个风格都加上的要求：主体不变；四周淡出成纸面（和卡片下面排字的纸接上）；不要字。
const aiCardPromptTail =
    '保留照片里的主体和构图。画在一张米白色的纸上，画面四周自然地淡出到纸面留白。'
    '画面里不要出现任何文字、字母、签名、水印或边框。';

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
      final m = jsonDecode(raw) as Map<String, dynamic>;
      state = NoteCardStyle.fromJson(m);
      // 0.9.7 以前存下了上次的照片和画好的图：现在不留了，文件删掉
      final old = [
        for (final k in ['aiPhoto', 'aiImage'])
          if (m[k] case final String rel) rel,
      ];
      if (old.isNotEmpty) {
        old.forEach(_delete);
        await set(state);
      }
    } on Object {
      // 读不懂就用默认的
    }
  }

  void _delete(String rel) {
    try {
      final f = File(ref.read(appPathsProvider).abs(rel));
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // 删不掉也没关系
    }
  }

  /// 这次的照片、画好的图都不要了（打开、关掉生成卡片时）：文件删掉，照片那里回到空的
  Future<void> clearAi() async {
    // 生成卡片关掉时调（下一个微任务里）：整个 App 已经拆掉了就不用管了
    if (!ref.mounted) return;
    if (state.aiPhoto == null && state.aiImage == null) return;
    await set(state.copyWith(clearAiPhoto: true, clearAiImage: true));
  }

  Future<void> set(NoteCardStyle s) async {
    final old = state;
    state = s;
    // 换了背景图片、照片、画好的图：旧的那张删掉
    for (final (was, now) in [
      (old.photo, s.photo),
      (old.aiPhoto, s.aiPhoto),
      (old.aiImage, s.aiImage),
    ]) {
      if (was == null || was == now) continue;
      _delete(was);
    }
    await ref
        .read(bookRepositoryProvider)
        .setSetting(key, jsonEncode(s.toJson()));
  }

  /// 从相册选一张图片做卡片背景（复制到 App 里）；返回相对路径，取消返回 null
  Future<String?> pickPhoto({String prefix = 'card'}) async {
    final paths = ref.read(appPathsProvider);
    final rel = p.join(
      'profile',
      '${prefix}_${DateTime.now().millisecondsSinceEpoch}',
    );
    return await ImportChannel.pickImageTo(paths.abs(rel)) ? rel : null;
  }

  /// 画好了：换上新图（旧的删掉）；照片那里回到空的（原照片删掉），想再画一张重新选
  Future<void> setAiImage(String rel) =>
      set(state.copyWith(aiImage: rel, clearAiPhoto: true));

  /// 存下画好的图，返回相对路径（换成新的时 [set] 会删掉旧的）
  Future<String> saveAiImage(List<int> bytes, String extension) async {
    final rel = p.join(
      'profile',
      'card_ai_${DateTime.now().millisecondsSinceEpoch}.$extension',
    );
    final f = File(ref.read(appPathsProvider).abs(rel));
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes, flush: true);
    return rel;
  }
}

final noteCardStyleProvider =
    NotifierProvider<NoteCardStyleController, NoteCardStyle>(
      NoteCardStyleController.new,
    );
