import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai_client.dart' show AiClient, AiError, describeHttpError;
import 'ai_config.dart';

/// 画好的一张图
class AiPicture {
  const AiPicture(this.bytes);

  final Uint8List bytes;

  /// 文件扩展名（按文件头认：服务商可能给 PNG，也可能给 JPEG）
  String get extension {
    if (bytes.length > 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length > 12 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    return 'png';
  }
}

/// 调用用户自己配置的画图模型：上传一张照片和一段提示词，按风格重画一张（图生图）。
///
/// 和问答一样不用 SDK，dart:io 直接发 HTTPS。照片只发给用户选的服务商；
/// 阿里百炼只返回图片链接（在它自己的存储上），再从那个链接下载。只在用户点"生成"时请求。
class AiImageClient {
  AiImageClient(this.config, {HttpClient Function()? httpClient})
    : _newClient = httpClient ?? HttpClient.new;

  final AiConfig config;
  final HttpClient Function() _newClient;

  /// 画一张图要等多久（服务商排队时会更久）
  static const timeout = Duration(seconds: 180);

  /// [photo] 是照片（JPEG / PNG），[mime] 是它的类型
  Future<AiPicture> restyle({
    required Uint8List photo,
    required String mime,
    required String prompt,
  }) async {
    if (!config.ready) throw const AiError('还没有设置视觉模型：先在 设置 → AI 助手 里添加');
    final image = 'data:$mime;base64,${base64Encode(photo)}';
    final preset = aiPresetById(config.preset).id;
    final base = _base();
    final ark = preset != 'bailian-image';
    var model = ark ? arkModelId(config.model) : config.model.trim();
    (String, Map<String, Object?>) request(String model) => ark
        ? ('/images/generations', arkImageBody(model, image, prompt))
        : (
            '/services/aigc/multimodal-generation/generation',
            bailianImageBody(model, image, prompt),
          );
    var (path, body) = request(model);
    final uri = Uri.tryParse('$base$path');
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const AiError('接口地址不对，应该是 https:// 开头的网址');
    }
    String text;
    try {
      text = await _send(uri, body, model);
    } on _NoModel {
      // 火山方舟：模型名不对时向它要一份可用的模型清单，能对上的换成那个再试一次
      final available = ark ? await _seedreamModels() : const <String>[];
      final better = arkModelId(config.model, available);
      if (available.contains(better) && better != model) {
        model = better;
        (path, body) = request(model);
        text = await _send(uri, body, model);
      } else {
        throw AiError(_noModelMessage(model, available, ark));
      }
    }
    _usedModel = model;
    return switch (preset) {
      'bailian-image' => AiPicture(await _download(parseBailianImage(text))),
      _ => switch (parseArkImage(text)) {
        (final Uint8List bytes, _) => AiPicture(bytes),
        (_, final String url) => AiPicture(await _download(url)),
        _ => throw const AiError('服务商没有返回图片，请换个提示词再试'),
      },
    };
  }

  /// 上一次实际用的模型名（照着控制台模型名填的，会换成 Model ID）：调用方可以存回设置
  String? get usedModel => _usedModel;
  String? _usedModel;

  String _noModelMessage(String model, List<String> available, bool ark) =>
      '模型"$model"用不了：可能还没开通、已经下线，或者填的不是 Model ID。'
      '${available.isNotEmpty
          ? '你的账号可用的图片模型有：${available.join('、')}。请'
          : ark
          ? '请在火山方舟控制台点开已开通的模型，复制它的 Model ID（形如 ${aiImagePresets.first.model}），'
          : '请在服务商控制台确认开通的模型名，'}'
      '到 设置 → AI 助手 → 视觉模型 里改成它。';

  /// 火山方舟的模型清单里 Seedream 的 Model ID（拿不到时为空，不报错）
  Future<List<String>> _seedreamModels() async {
    try {
      final ids = await AiClient(
        config.copyWith(api: AiApi.openai),
        httpClient: _newClient,
      ).listModels();
      return [
        for (final id in ids)
          if (id.contains('seedream')) id,
      ];
    } on Object {
      return const [];
    }
  }

  String _base() {
    var base = config.baseUrl.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  Future<String> _send(Uri uri, Map<String, Object?> body, String model) async {
    final client = _newClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final HttpClientResponse res;
      final String text;
      try {
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        final key = config.apiKey.trim();
        if (key.isNotEmpty) {
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
        }
        req.add(utf8.encode(jsonEncode(body)));
        res = await req.close().timeout(timeout);
        text = await res.transform(utf8.decoder).join().timeout(timeout);
      } on SocketException {
        throw const AiError('连不上服务器，请检查网络和接口地址');
      } on HandshakeException {
        throw const AiError('安全连接失败，请检查接口地址');
      } on HttpException {
        throw const AiError('连不上服务器，请检查网络和接口地址');
      } on TimeoutException {
        throw const AiError('等了太久没有画好，请稍后再试');
      }
      // 火山方舟：模型名不对、没开通、已下线都是 404（ModelNotOpen 等也可能是 400 / 403）
      if (res.statusCode == 404 ||
          text.contains('ModelNotOpen') ||
          text.contains('does not exist or you do not have access')) {
        throw const _NoModel();
      }
      if (res.statusCode != 200) {
        throw AiError(describeHttpError(res.statusCode, text));
      }
      return text;
    } finally {
      client.close(force: true);
    }
  }

  /// 下载画好的图（服务商给的临时链接）
  Future<Uint8List> _download(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const AiError('服务商返回的图片链接打不开');
    }
    final client = _newClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        throw AiError('下载图片失败（${res.statusCode}）');
      }
      final b = BytesBuilder(copy: false);
      await res.forEach(b.add).timeout(timeout);
      return b.takeBytes();
    } on AiError {
      rethrow;
    } on TimeoutException {
      throw const AiError('下载图片超时，请检查网络');
    } on Object {
      throw const AiError('下载图片失败，请检查网络');
    } finally {
      client.close(force: true);
    }
  }
}

/// 模型用不了（[AiImageClient.restyle] 里接住，换个模型名再试或者说清楚）
class _NoModel implements Exception {
  const _NoModel();
}

/// 火山方舟的图片生成：传一张参考图，直接要 Base64（不用再去它的存储下载）。
/// 尺寸用"2K"，比例由模型按参考图和提示词定；卡片上铺满时会裁一点边。
Map<String, Object?> arkImageBody(String model, String image, String prompt) =>
    {
      'model': model,
      'prompt': prompt,
      'image': image,
      'size': '2K',
      'response_format': 'b64_json',
      'watermark': false,
    };

/// 阿里百炼的图像编辑：一条消息里放图和指令，不加水印。尺寸不传，跟着原图的比例
Map<String, Object?> bailianImageBody(
  String model,
  String image,
  String prompt,
) => {
  'model': model,
  'input': {
    'messages': [
      {
        'role': 'user',
        'content': [
          {'image': image},
          {'text': prompt},
        ],
      },
    ],
  },
  'parameters': {'negative_prompt': '文字，字母，签名，水印，logo，边框', 'watermark': false},
};

/// 火山方舟的回答：`data[0].b64_json`（或 `url`）
(Uint8List?, String?) parseArkImage(String body) {
  final j = _json(body);
  final err = j['error'];
  if (err != null) {
    throw AiError('模型返回错误：${err is Map ? err['message'] ?? err : err}');
  }
  final data = j['data'];
  if (data is! List || data.isEmpty || data.first is! Map) return (null, null);
  final d = data.first as Map;
  final b64 = d['b64_json'];
  if (b64 is String && b64.isNotEmpty) {
    try {
      return (base64Decode(b64), null);
    } on FormatException {
      throw const AiError('服务商返回的图片看不懂');
    }
  }
  final url = d['url'];
  return (null, url is String && url.isNotEmpty ? url : null);
}

/// 阿里百炼的回答：`output.choices[0].message.content[]` 里的 `image` 链接
String parseBailianImage(String body) {
  final j = _json(body);
  final output = j['output'];
  if (output is Map) {
    final choices = output['choices'];
    if (choices is List && choices.isNotEmpty && choices.first is Map) {
      final content = ((choices.first as Map)['message'] as Map?)?['content'];
      if (content is List) {
        for (final c in content) {
          if (c is Map && c['image'] is String) return c['image'] as String;
        }
      }
    }
  }
  final msg = j['message'];
  if (j['code'] != null && msg is String && msg.isNotEmpty) {
    throw AiError('模型返回错误：$msg');
  }
  throw const AiError('服务商没有返回图片，请换个提示词再试');
}

Map<Object?, Object?> _json(String body) {
  try {
    final j = jsonDecode(body);
    if (j is Map) return j;
  } on FormatException {
    // 下面统一报错
  }
  throw const AiError('服务商返回的内容看不懂');
}

/// 画图用的客户端（测试里换成假的）
final aiImageClientProvider = Provider<AiImageClient Function(AiConfig)>(
  (ref) => AiImageClient.new,
);
