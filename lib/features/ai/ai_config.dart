import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/app_paths.dart';
import '../../data/resource_kind.dart';

/// AI 问答用的接口格式：大多数服务商兼容 OpenAI 的 Chat Completions；Claude 用 Anthropic 的 Messages。
enum AiApi { openai, anthropic }

/// 服务商预设：选一个就填好接口地址和常用模型，用户只要填 API Key。
class AiPreset {
  const AiPreset({
    required this.id,
    required this.name,
    required this.api,
    required this.baseUrl,
    required this.models,
    this.keySite,
    this.needsKey = true,
    this.streamUsage = false,
    this.image = false,
  });

  final String id;
  final String name;
  final AiApi api;
  final String baseUrl;

  /// 常用模型（第一个是默认）：设置页里直接点选。服务商改名、出新模型时，
  /// 可以点"获取模型列表"从服务商那里拉最新的，也可以手动输入
  final List<String> models;
  String get model => models.isEmpty ? '' : models.first;

  /// 去哪里申请 API Key（设置页里显示）
  final String? keySite;

  /// 不需要 Key 的服务（自己部署、内网转发的）选"其他"
  final bool needsKey;

  /// 流式回答时能用 `stream_options.include_usage` 要用量（有的服务商不认识这个参数会报错，
  /// 只给确定支持的加；其他家多数也会在最后一段里带上用量，照样记）
  final bool streamUsage;

  /// 画图模型（笔记卡片的 AI 定制用）：接口各家不同，见 ai_image_client.dart
  final bool image;
}

const aiPresets = [
  AiPreset(
    id: 'deepseek',
    name: 'DeepSeek',
    api: AiApi.openai,
    baseUrl: 'https://api.deepseek.com',
    models: ['deepseek-chat', 'deepseek-reasoner'],
    keySite: 'platform.deepseek.com',
    streamUsage: true,
  ),
  AiPreset(
    id: 'qwen',
    name: '通义千问',
    api: AiApi.openai,
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    models: ['qwen-plus', 'qwen-max', 'qwen-turbo', 'qwen-long'],
    keySite: 'bailian.console.aliyun.com',
    streamUsage: true,
  ),
  AiPreset(
    id: 'doubao',
    name: '豆包（火山方舟）',
    api: AiApi.openai,
    baseUrl: 'https://ark.cn-beijing.volces.com/api/v3',
    models: ['doubao-seed-1-6-250615', 'doubao-1-5-pro-32k-250115'],
    keySite: 'console.volcengine.com/ark',
    streamUsage: true,
  ),
  AiPreset(
    id: 'kimi',
    name: 'Kimi',
    api: AiApi.openai,
    baseUrl: 'https://api.moonshot.cn/v1',
    models: ['moonshot-v1-32k', 'moonshot-v1-128k', 'kimi-latest'],
    keySite: 'platform.moonshot.cn',
  ),
  AiPreset(
    id: 'zhipu',
    name: '智谱 GLM',
    api: AiApi.openai,
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    models: ['glm-4-flash', 'glm-4-plus', 'glm-4-air'],
    keySite: 'open.bigmodel.cn',
  ),
  AiPreset(
    id: 'hunyuan',
    name: '腾讯混元',
    api: AiApi.openai,
    baseUrl: 'https://api.hunyuan.cloud.tencent.com/v1',
    models: ['hunyuan-turbos-latest', 'hunyuan-lite'],
    keySite: 'console.cloud.tencent.com/hunyuan',
  ),
  AiPreset(
    id: 'siliconflow',
    name: '硅基流动',
    api: AiApi.openai,
    baseUrl: 'https://api.siliconflow.cn/v1',
    models: ['deepseek-ai/DeepSeek-V3', 'Qwen/Qwen2.5-72B-Instruct'],
    keySite: 'cloud.siliconflow.cn',
    streamUsage: true,
  ),
  AiPreset(
    id: 'openrouter',
    name: 'OpenRouter',
    api: AiApi.openai,
    baseUrl: 'https://openrouter.ai/api/v1',
    models: ['deepseek/deepseek-chat', 'openai/gpt-4o-mini'],
    keySite: 'openrouter.ai',
    streamUsage: true,
  ),
  AiPreset(
    id: 'openai',
    name: 'OpenAI',
    api: AiApi.openai,
    baseUrl: 'https://api.openai.com/v1',
    models: ['gpt-4o-mini', 'gpt-4o'],
    keySite: 'platform.openai.com',
    streamUsage: true,
  ),
  AiPreset(
    id: 'gemini',
    name: 'Gemini',
    api: AiApi.openai,
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    models: ['gemini-2.5-flash', 'gemini-2.5-pro'],
    keySite: 'aistudio.google.com',
    streamUsage: true,
  ),
  AiPreset(
    id: 'claude',
    name: 'Claude',
    api: AiApi.anthropic,
    baseUrl: 'https://api.anthropic.com',
    models: ['claude-opus-5-5', 'claude-sonnet-5-5', 'claude-haiku-5-5'],
    keySite: 'platform.claude.com',
  ),
  // 其他兼容 OpenAI 接口的服务（自己部署的要用 https：安卓默认不允许明文 http）
  AiPreset(
    id: 'custom',
    name: '其他',
    api: AiApi.openai,
    baseUrl: '',
    models: [],
    needsKey: false,
  ),
];

/// 画图模型的服务商。只接了图生图（上传一张照片、按风格重画）的两家，模型名会随服务商更新，
/// 列出来的是常用的，也可以手动填。
const aiImagePresets = [
  AiPreset(
    id: 'ark-image',
    name: '火山方舟 · 豆包 Seedream',
    api: AiApi.openai,
    baseUrl: 'https://ark.cn-beijing.volces.com/api/v3',
    models: [
      'doubao-seedream-5-5-261028',
      'doubao-seedream-5-0-pro-260628',
      'doubao-seedream-5-0-flash-260915',
    ],
    keySite: 'console.volcengine.com/ark',
    image: true,
  ),
  AiPreset(
    id: 'bailian-image',
    name: '阿里百炼 · 千问图像编辑',
    api: AiApi.openai,
    baseUrl: 'https://dashscope.aliyuncs.com/api/v1',
    models: ['qwen-image-edit-plus', 'qwen-image-edit-max', 'qwen-image-edit'],
    keySite: 'bailian.console.aliyun.com',
    image: true,
  ),
];

/// 火山方舟 2026-11-24 下线的 Seedream 模型：存着这些的换成现在的默认模型（不然只会报"模型不存在"）
const retiredArkImageModels = {
  'doubao-seedream-5-0-260128',
  'doubao-seedream-5-0-lite-260128',
  'doubao-seedream-4-5-251128',
  'doubao-seedream-4-0-250828',
};

/// 控制台列表里显示的是模型名（Doubao-Seedream-5.5），接口要的是 Model ID（doubao-seedream-5-5-261028）。
/// 用户照着列表填了模型名时，换成认得的 Model ID；认不出的、推理接入点（ep- 开头）原样用。
String arkModelId(String input, [Iterable<String> known = const []]) {
  final m = input.trim();
  if (m.isEmpty || m.startsWith('ep-')) return m;
  final key = m.toLowerCase().replaceAll(RegExp(r'[.\s_]+'), '-');
  for (final id in [...known, ...aiImagePresets.first.models]) {
    if (id == key || id.startsWith('$key-')) return id;
  }
  return key == m.toLowerCase() && !m.contains('.') ? m : key;
}

AiPreset aiPresetById(String id) =>
    aiPresets.where((x) => x.id == id).firstOrNull ??
    aiImagePresets.where((x) => x.id == id).firstOrNull ??
    aiPresets.last;

/// 一个模型累计用了多少：提问次数、输入和输出的 token 数。
/// 用服务商返回的数字；服务商没返回时按字数估算，[estimated] 为 true（显示成"约"）。
class AiUsage {
  const AiUsage({
    this.requests = 0,
    this.input = 0,
    this.output = 0,
    this.estimated = false,
  });

  final int requests;
  final int input;
  final int output;
  final bool estimated;

  int get total => input + output;

  AiUsage operator +(AiUsage o) => AiUsage(
    requests: requests + o.requests,
    input: input + o.input,
    output: output + o.output,
    estimated: estimated || o.estimated,
  );

  Map<String, Object?> toJson() => {
    'requests': requests,
    'input': input,
    'output': output,
    if (estimated) 'estimated': true,
  };

  factory AiUsage.fromJson(Object? j) {
    if (j is! Map) return const AiUsage();
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return AiUsage(
      requests: n('requests'),
      input: n('input'),
      output: n('output'),
      estimated: j['estimated'] == true,
    );
  }
}

/// 存下来的一个模型：哪家服务商、接口地址、模型、API Key，和它的累计用量。
class AiConfig {
  const AiConfig({
    this.id = '',
    this.preset = 'deepseek',
    this.api = AiApi.openai,
    this.baseUrl = 'https://api.deepseek.com',
    this.model = 'deepseek-chat',
    this.apiKey = '',
    this.usage = const AiUsage(),
  });

  final String id;
  final String preset;
  final AiApi api;
  final String baseUrl;
  final String model;
  final String apiKey;
  final AiUsage usage;

  /// 填好了能用
  bool get ready =>
      baseUrl.trim().isNotEmpty &&
      model.trim().isNotEmpty &&
      (apiKey.trim().isNotEmpty || !aiPresetById(preset).needsKey);

  /// 画图模型（不出现在问答的模型里）
  bool get isImage => aiPresetById(preset).image;

  /// 问答时把内容发给谁（设置页、聊天窗口里告诉用户）
  String get host => Uri.tryParse(baseUrl.trim())?.host ?? '';

  /// 列表里显示的名字：服务商 · 模型
  String get label {
    final p = aiPresetById(preset);
    final who = p.id == 'custom' ? (host.isEmpty ? p.name : host) : p.name;
    return model.isEmpty ? who : '$who · $model';
  }

  /// 聊天窗口顶上显示的短名字：只要模型名，去掉"组织/"前缀；没填模型时用服务商名
  String get shortLabel {
    final m = model.trim();
    if (m.isEmpty) return label;
    final i = m.lastIndexOf('/');
    return i >= 0 && i < m.length - 1 ? m.substring(i + 1) : m;
  }

  AiConfig copyWith({
    String? id,
    String? preset,
    AiApi? api,
    String? baseUrl,
    String? model,
    String? apiKey,
    AiUsage? usage,
  }) => AiConfig(
    id: id ?? this.id,
    preset: preset ?? this.preset,
    api: api ?? this.api,
    baseUrl: baseUrl ?? this.baseUrl,
    model: model ?? this.model,
    apiKey: apiKey ?? this.apiKey,
    usage: usage ?? this.usage,
  );

  /// 换成某个服务商的预设（Key 清空：不同服务商的 Key 不通用）
  AiConfig withPreset(AiPreset x) => copyWith(
    preset: x.id,
    api: x.api,
    baseUrl: x.baseUrl,
    model: x.model,
    apiKey: '',
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'preset': preset,
    'api': api.name,
    'baseUrl': baseUrl,
    'model': model,
    'apiKey': apiKey,
    'usage': usage.toJson(),
  };

  factory AiConfig.fromJson(Map<String, Object?> j) {
    const d = AiConfig();
    return AiConfig(
      id: j['id'] as String? ?? '',
      preset: j['preset'] as String? ?? d.preset,
      api: AiApi.values.asNameMap()[j['api']] ?? d.api,
      baseUrl: j['baseUrl'] as String? ?? d.baseUrl,
      model: j['model'] as String? ?? d.model,
      apiKey: j['apiKey'] as String? ?? '',
      usage: AiUsage.fromJson(j['usage']),
    );
  }
}

/// AI 问答的全部设置：存下来的模型（[models]，其中一个是默认）和"附带笔记全文"开关。
///
/// API Key 和其他设置存在同一个文件里，放在 App 私有目录的 `ai/` 下：
/// 不在数据库里，所以不进备份、不跟着账号同步，只在这台手机上。
class AiSettings {
  const AiSettings({
    this.models = const [],
    this.defaultId,
    this.imageDefaultId,
    this.includeNotes = true,
    this.spoilerGuard = defaultSpoilerGuard,
    this.showFab = true,
    this.fabLeft = false,
    this.fabY = 1,
  });

  /// 书库、书架、笔记页上浮着的 AI 小按钮；关掉时"我的"页里多一行入口
  final bool showFab;

  /// 小按钮贴在左边还是右边（拖动后松手贴到近的一边）
  final bool fabLeft;

  /// 小按钮的高低：0 在最上，1 在最下（按可放的范围算，换手机、横竖屏都在差不多的位置）
  final double fabY;

  /// 全部模型：问答的和画图的放在一起，各有各的默认
  final List<AiConfig> models;
  final String? defaultId;
  final String? imageDefaultId;

  List<AiConfig> get chatModels => [
    for (final m in models)
      if (!m.isImage) m,
  ];

  List<AiConfig> get imageModels => [
    for (final m in models)
      if (m.isImage) m,
  ];

  /// 阅读外的问答里带上笔记全文（关掉时只带笔记数量和所属的书）
  final bool includeNotes;

  /// 哪些资源类型问 AI 时防剧透（存 [ResourceKind.name]）：只发读到的地方之前的内容，
  /// 并让模型别说后面的情节。小说要防；论文、网页要的是全文理解，默认不防
  final Set<String> spoilerGuard;

  static const defaultSpoilerGuard = {'book'};

  bool guardsSpoilers(ResourceKind k) => spoilerGuard.contains(k.name);

  /// 提问时用的模型：默认的那个；还没有时是一个没填好的空设置
  AiConfig get active {
    final list = chatModels;
    return list.where((m) => m.id == defaultId).firstOrNull ??
        list.firstOrNull ??
        const AiConfig();
  }

  /// 画图用的模型：默认的那个；一个也没有时为 null
  AiConfig? get activeImage {
    final list = imageModels;
    return list.where((m) => m.id == imageDefaultId).firstOrNull ??
        list.firstOrNull;
  }

  AiConfig? byId(String id) => models.where((m) => m.id == id).firstOrNull;

  AiSettings copyWith({
    List<AiConfig>? models,
    String? defaultId,
    String? imageDefaultId,
    bool? includeNotes,
    Set<String>? spoilerGuard,
    bool? showFab,
    bool? fabLeft,
    double? fabY,
  }) => AiSettings(
    models: models ?? this.models,
    defaultId: defaultId ?? this.defaultId,
    imageDefaultId: imageDefaultId ?? this.imageDefaultId,
    includeNotes: includeNotes ?? this.includeNotes,
    spoilerGuard: spoilerGuard ?? this.spoilerGuard,
    showFab: showFab ?? this.showFab,
    fabLeft: fabLeft ?? this.fabLeft,
    fabY: fabY ?? this.fabY,
  );

  Map<String, Object?> toJson() => {
    'version': 2,
    'models': [for (final m in models) m.toJson()],
    'defaultId': ?defaultId,
    'imageDefaultId': ?imageDefaultId,
    'includeNotes': includeNotes,
    'spoilerGuard': [
      for (final k in ResourceKind.values)
        if (spoilerGuard.contains(k.name)) k.name,
    ],
    'showFab': showFab,
    'fabLeft': fabLeft,
    'fabY': fabY,
  };

  /// 也认得 0.9.4 之前只存一个模型的格式（整个文件就是一个 [AiConfig]）
  factory AiSettings.fromJson(Map<String, Object?> j) {
    final includeNotes = j['includeNotes'] as bool? ?? true;
    final guard = switch (j['spoilerGuard']) {
      final List<Object?> l => {
        for (final k in l)
          if (k is String) k,
      },
      _ => AiSettings.defaultSpoilerGuard,
    };
    final showFab = j['showFab'] as bool? ?? true;
    final fabLeft = j['fabLeft'] as bool? ?? false;
    final fabY = ((j['fabY'] as num?)?.toDouble() ?? 1).clamp(0.0, 1.0);
    final list = j['models'];
    if (list is! List) {
      final old = AiConfig.fromJson(j);
      final keep = old.ready;
      return AiSettings(
        models: keep ? [old.copyWith(id: 'm1')] : const [],
        defaultId: keep ? 'm1' : null,
        includeNotes: includeNotes,
        spoilerGuard: guard,
        showFab: showFab,
        fabLeft: fabLeft,
        fabY: fabY,
      );
    }
    final models = <AiConfig>[];
    for (final (i, m) in list.indexed) {
      if (m is! Map) continue;
      var c = AiConfig.fromJson(m.cast<String, Object?>());
      if (c.preset == 'ark-image' &&
          retiredArkImageModels.contains(c.model.trim())) {
        c = c.copyWith(model: aiImagePresets.first.model);
      }
      models.add(c.id.isEmpty ? c.copyWith(id: 'm${i + 1}') : c);
    }
    return AiSettings(
      models: models,
      defaultId: j['defaultId'] as String?,
      imageDefaultId: j['imageDefaultId'] as String?,
      includeNotes: includeNotes,
      spoilerGuard: guard,
      showFab: showFab,
      fabLeft: fabLeft,
      fabY: fabY,
    );
  }
}

/// `ai/` 目录：设置和聊天记录都在这里（不进备份）
String aiDir(AppPaths paths) => paths.abs('ai');

class AiSettingsNotifier extends Notifier<AiSettings> {
  File get _file =>
      File(p.join(aiDir(ref.read(appPathsProvider)), 'config.json'));

  @override
  AiSettings build() {
    try {
      final f = _file;
      if (!f.existsSync()) return const AiSettings();
      return AiSettings.fromJson(
        (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>(),
      );
    } catch (_) {
      return const AiSettings();
    }
  }

  void _save(AiSettings s) {
    state = s;
    final f = _file;
    f.parent.createSync(recursive: true);
    // 先写临时文件再改名：写到一半退出时不会把 Key 写坏
    final tmp = File('${f.path}.tmp')
      ..writeAsStringSync(jsonEncode(s.toJson()));
    tmp.renameSync(f.path);
  }

  /// 新增或修改一个模型；[makeDefault] 时设为默认（新加的、只有一个时总是默认）。
  /// 问答模型和画图模型各有各的默认。返回存下的模型
  AiConfig put(AiConfig c, {bool makeDefault = false}) {
    final s = state;
    var id = c.id;
    if (id.isEmpty || s.byId(id) == null) {
      var n = s.models.length + 1;
      while (s.byId('m$n') != null) {
        n++;
      }
      id = id.isEmpty ? 'm$n' : id;
    }
    final saved = c.copyWith(id: id);
    final exists = s.byId(id) != null;
    final models = [
      for (final m in s.models) m.id == id ? saved : m,
      if (!exists) saved,
    ];
    final image = saved.isImage;
    final same = image ? s.imageModels : s.chatModels;
    final current = image ? s.imageDefaultId : s.defaultId;
    final def = makeDefault || same.isEmpty || !exists
        ? id
        : (same.any((m) => m.id == current) ? current! : id);
    _save(
      AiSettings(
        models: models,
        defaultId: image ? s.defaultId : def,
        imageDefaultId: image ? def : s.imageDefaultId,
        includeNotes: s.includeNotes,
        spoilerGuard: s.spoilerGuard,
        showFab: s.showFab,
        fabLeft: s.fabLeft,
        fabY: s.fabY,
      ),
    );
    return saved;
  }

  void remove(String id) {
    final s = state;
    final models = [
      for (final m in s.models)
        if (m.id != id) m,
    ];
    final next = AiSettings(models: models, includeNotes: s.includeNotes);
    _save(
      AiSettings(
        models: models,
        defaultId: s.defaultId == id
            ? next.chatModels.firstOrNull?.id
            : s.defaultId,
        imageDefaultId: s.imageDefaultId == id
            ? next.imageModels.firstOrNull?.id
            : s.imageDefaultId,
        includeNotes: s.includeNotes,
        spoilerGuard: s.spoilerGuard,
        showFab: s.showFab,
        fabLeft: s.fabLeft,
        fabY: s.fabY,
      ),
    );
  }

  void setDefault(String id) {
    final m = state.byId(id);
    if (m == null) return;
    if (m.isImage) {
      if (state.imageDefaultId != id) {
        _save(state.copyWith(imageDefaultId: id));
      }
    } else if (state.defaultId != id) {
      _save(state.copyWith(defaultId: id));
    }
  }

  void setIncludeNotes(bool v) => _save(state.copyWith(includeNotes: v));

  void setSpoilerGuard(ResourceKind k, bool on) => _save(
    state.copyWith(
      spoilerGuard: on
          ? {...state.spoilerGuard, k.name}
          : ({...state.spoilerGuard}..remove(k.name)),
    ),
  );

  void setShowFab(bool v) => _save(state.copyWith(showFab: v));

  /// 拖完小按钮：记下贴在哪一边、多高
  void setFabPosition({required bool left, required double y}) =>
      _save(state.copyWith(fabLeft: left, fabY: y.clamp(0.0, 1.0)));

  /// 记一次提问的用量
  void addUsage(String id, AiUsage u) {
    final m = state.byId(id);
    if (m == null) return;
    put(m.copyWith(usage: m.usage + u));
  }

  void resetUsage(String id) {
    final m = state.byId(id);
    if (m == null) return;
    put(m.copyWith(usage: const AiUsage()));
  }
}

final aiSettingsProvider = NotifierProvider<AiSettingsNotifier, AiSettings>(
  AiSettingsNotifier.new,
);

/// 提问时用的模型（默认的那个）
final aiConfigProvider = Provider<AiConfig>(
  (ref) => ref.watch(aiSettingsProvider).active,
);

/// 画图用的模型（默认的那个）；还没有添加时为 null
final aiImageConfigProvider = Provider<AiConfig?>(
  (ref) => ref.watch(aiSettingsProvider).activeImage,
);
