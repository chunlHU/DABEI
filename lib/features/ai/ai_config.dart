import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/app_paths.dart';

/// AI 问答用的接口格式：大多数服务商兼容 OpenAI 的 Chat Completions；Claude 用 Anthropic 的 Messages。
enum AiApi { openai, anthropic }

/// 服务商预设：选一个就填好接口地址和常用模型，用户只要填 API Key。
class AiPreset {
  const AiPreset({
    required this.id,
    required this.name,
    required this.api,
    required this.baseUrl,
    required this.model,
    this.keySite,
    this.needsKey = true,
  });

  final String id;
  final String name;
  final AiApi api;
  final String baseUrl;
  final String model;

  /// 去哪里申请 API Key（设置页里显示）
  final String? keySite;

  /// 不需要 Key 的服务（自己部署、内网转发的）选"其他"
  final bool needsKey;
}

/// 预设的模型名只是常用的默认值，服务商改名、出新模型时用户可以自己改。
const aiPresets = [
  AiPreset(
    id: 'deepseek',
    name: 'DeepSeek',
    api: AiApi.openai,
    baseUrl: 'https://api.deepseek.com',
    model: 'deepseek-chat',
    keySite: 'platform.deepseek.com',
  ),
  AiPreset(
    id: 'qwen',
    name: '通义千问',
    api: AiApi.openai,
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    model: 'qwen-plus',
    keySite: 'bailian.console.aliyun.com',
  ),
  AiPreset(
    id: 'kimi',
    name: 'Kimi',
    api: AiApi.openai,
    baseUrl: 'https://api.moonshot.cn/v1',
    model: 'moonshot-v1-32k',
    keySite: 'platform.moonshot.cn',
  ),
  AiPreset(
    id: 'zhipu',
    name: '智谱 GLM',
    api: AiApi.openai,
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    model: 'glm-4-flash',
    keySite: 'open.bigmodel.cn',
  ),
  AiPreset(
    id: 'siliconflow',
    name: '硅基流动',
    api: AiApi.openai,
    baseUrl: 'https://api.siliconflow.cn/v1',
    model: 'deepseek-ai/DeepSeek-V3',
    keySite: 'cloud.siliconflow.cn',
  ),
  AiPreset(
    id: 'openrouter',
    name: 'OpenRouter',
    api: AiApi.openai,
    baseUrl: 'https://openrouter.ai/api/v1',
    model: 'deepseek/deepseek-chat',
    keySite: 'openrouter.ai',
  ),
  AiPreset(
    id: 'claude',
    name: 'Claude',
    api: AiApi.anthropic,
    baseUrl: 'https://api.anthropic.com',
    model: 'claude-opus-5-5',
    keySite: 'platform.claude.com',
  ),
  // 其他兼容 OpenAI 接口的服务（自己部署的要用 https：安卓默认不允许明文 http）
  AiPreset(
    id: 'custom',
    name: '其他',
    api: AiApi.openai,
    baseUrl: '',
    model: '',
    needsKey: false,
  ),
];

AiPreset aiPresetById(String id) =>
    aiPresets.firstWhere((x) => x.id == id, orElse: () => aiPresets.last);

/// AI 问答的设置。API Key 和其他设置存在同一个文件里，放在 App 私有目录的 `ai/` 下：
/// 不在数据库里，所以不进备份、不跟着账号同步，只在这台手机上。
class AiConfig {
  const AiConfig({
    this.preset = 'deepseek',
    this.api = AiApi.openai,
    this.baseUrl = 'https://api.deepseek.com',
    this.model = 'deepseek-chat',
    this.apiKey = '',
    this.includeNotes = true,
  });

  final String preset;
  final AiApi api;
  final String baseUrl;
  final String model;
  final String apiKey;

  /// 阅读外的问答里带上笔记全文（关掉时只带笔记数量和所属的书）
  final bool includeNotes;

  /// 填好了能用
  bool get ready =>
      baseUrl.trim().isNotEmpty &&
      model.trim().isNotEmpty &&
      (apiKey.trim().isNotEmpty || !aiPresetById(preset).needsKey);

  /// 问答时把内容发给谁（设置页、聊天窗口里告诉用户）
  String get host => Uri.tryParse(baseUrl.trim())?.host ?? '';

  AiConfig copyWith({
    String? preset,
    AiApi? api,
    String? baseUrl,
    String? model,
    String? apiKey,
    bool? includeNotes,
  }) => AiConfig(
    preset: preset ?? this.preset,
    api: api ?? this.api,
    baseUrl: baseUrl ?? this.baseUrl,
    model: model ?? this.model,
    apiKey: apiKey ?? this.apiKey,
    includeNotes: includeNotes ?? this.includeNotes,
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
    'preset': preset,
    'api': api.name,
    'baseUrl': baseUrl,
    'model': model,
    'apiKey': apiKey,
    'includeNotes': includeNotes,
  };

  factory AiConfig.fromJson(Map<String, Object?> j) {
    const d = AiConfig();
    return AiConfig(
      preset: j['preset'] as String? ?? d.preset,
      api: AiApi.values.asNameMap()[j['api']] ?? d.api,
      baseUrl: j['baseUrl'] as String? ?? d.baseUrl,
      model: j['model'] as String? ?? d.model,
      apiKey: j['apiKey'] as String? ?? '',
      includeNotes: j['includeNotes'] as bool? ?? true,
    );
  }
}

/// `ai/` 目录：设置和聊天记录都在这里（不进备份）
String aiDir(AppPaths paths) => paths.abs('ai');

class AiConfigNotifier extends Notifier<AiConfig> {
  File get _file =>
      File(p.join(aiDir(ref.read(appPathsProvider)), 'config.json'));

  @override
  AiConfig build() {
    try {
      final f = _file;
      if (!f.existsSync()) return const AiConfig();
      return AiConfig.fromJson(
        (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>(),
      );
    } catch (_) {
      return const AiConfig();
    }
  }

  void save(AiConfig c) {
    state = c;
    final f = _file;
    f.parent.createSync(recursive: true);
    // 先写临时文件再改名：写到一半退出时不会把 Key 写坏
    final tmp = File('${f.path}.tmp')
      ..writeAsStringSync(jsonEncode(c.toJson()));
    tmp.renameSync(f.path);
  }
}

final aiConfigProvider = NotifierProvider<AiConfigNotifier, AiConfig>(
  AiConfigNotifier.new,
);
