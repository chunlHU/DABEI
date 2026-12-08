import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'ai_config.dart';

/// 对话里的一条消息
class AiMessage {
  const AiMessage(this.role, this.content);

  /// user / assistant
  final String role;
  final String content;

  bool get fromUser => role == 'user';

  Map<String, Object?> toJson() => {'role': role, 'content': content};

  factory AiMessage.fromJson(Map<String, Object?> j) =>
      AiMessage(j['role'] as String? ?? 'user', j['content'] as String? ?? '');
}

/// 请求失败：[message] 直接给用户看
class AiError implements Exception {
  const AiError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 调用用户自己配置的模型，一段一段地返回回答（流式，边生成边显示）。
///
/// 不用任何 SDK：两种接口都是一个 HTTPS 请求加 SSE（`data: ...` 一行一个事件），用 dart:io 直接写，
/// 不新增依赖。只在用户提问、测试连接时发请求。
class AiClient {
  AiClient(this.config, {HttpClient Function()? httpClient})
    : _newClient = httpClient ?? HttpClient.new;

  final AiConfig config;
  final HttpClient Function() _newClient;

  /// 上一次 [chat] 服务商报告的用量（没报告时为 null，由调用方按字数估算）
  AiUsage? get usage => _input == null && _output == null
      ? null
      : AiUsage(requests: 1, input: _input ?? 0, output: _output ?? 0);
  int? _input;
  int? _output;

  /// 两次收到数据之间最多等多久（模型思考得久，给宽一点）
  static const idleTimeout = Duration(seconds: 90);

  /// Claude 的回答上限；兼容 OpenAI 的接口不传，用各家自己的默认值（各家上限不同，传大了会报错）
  static const anthropicMaxTokens = 16000;

  String _base() {
    var base = config.baseUrl.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  void _auth(HttpClientRequest req) {
    final key = config.apiKey.trim();
    switch (config.api) {
      case AiApi.openai:
        if (key.isNotEmpty) {
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
        }
      case AiApi.anthropic:
        req.headers
          ..set('x-api-key', key)
          ..set('anthropic-version', '2026-10-21');
    }
  }

  Uri _endpoint() {
    final base = _base();
    final path = switch (config.api) {
      AiApi.openai => '/chat/completions',
      AiApi.anthropic => base.endsWith('/v1') ? '/messages' : '/v1/messages',
    };
    final uri = Uri.tryParse('$base$path');
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const AiError('接口地址不对，应该是 https:// 开头的网址');
    }
    return uri;
  }

  Map<String, Object?> _body(String system, List<AiMessage> messages) =>
      switch (config.api) {
        AiApi.openai => {
          'model': config.model.trim(),
          'stream': true,
          if (aiPresetById(config.preset).streamUsage)
            'stream_options': {'include_usage': true},
          'messages': [
            {'role': 'system', 'content': system},
            for (final m in messages) m.toJson(),
          ],
        },
        AiApi.anthropic => {
          'model': config.model.trim(),
          'max_tokens': anthropicMaxTokens,
          'stream': true,
          'system': system,
          'messages': [for (final m in messages) m.toJson()],
          // 安全分类器拒答时，由服务端自动换一个模型接着回答（只有新模型支持这个参数）
          if (_supportsFallbacks) 'fallbacks': 'default',
        },
      };

  bool get _supportsFallbacks {
    final m = config.model.trim();
    return const [
      'claude-opus-5-5',
      'claude-opus-5',
      'claude-sonnet-5-5',
      'claude-fable-5-1',
      'claude-fable-5-2',
    ].contains(m);
  }

  /// 问一次，逐段返回回答。取消订阅时请求会被中断。
  Stream<String> chat({
    required String system,
    required List<AiMessage> messages,
  }) => _send(_body(system, messages));

  /// 带一张图片问一次（PDF 框选摘录的"AI 誊写"）。模型要能看图，不能看图的服务商会报错
  Stream<String> chatWithImage({
    required String system,
    required String prompt,
    required Uint8List png,
  }) {
    final data = base64Encode(png);
    final content = switch (config.api) {
      AiApi.openai => [
        {
          'type': 'image_url',
          'image_url': {'url': 'data:image/png;base64,$data'},
        },
        {'type': 'text', 'text': prompt},
      ],
      AiApi.anthropic => [
        {
          'type': 'image',
          'source': {'type': 'base64', 'media_type': 'image/png', 'data': data},
        },
        {'type': 'text', 'text': prompt},
      ],
    };
    final body = _body(system, const []);
    (body['messages']! as List).add({'role': 'user', 'content': content});
    return _send(body);
  }

  Stream<String> _send(Map<String, Object?> body) async* {
    if (!config.ready) throw const AiError('还没有设置 AI：先在 设置 → AI 助手 里填好');
    final uri = _endpoint();
    _input = null;
    _output = null;
    final client = _newClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 20);
    try {
      HttpClientResponse res;
      try {
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
        _auth(req);
        if (config.api == AiApi.anthropic && _supportsFallbacks) {
          req.headers.set('anthropic-beta', 'server-side-fallback-2026-07-01');
        }
        req.add(utf8.encode(jsonEncode(body)));
        res = await req.close();
      } on SocketException {
        throw const AiError('连不上服务器，请检查网络和接口地址');
      } on HandshakeException {
        throw const AiError('安全连接失败，请检查接口地址');
      } on HttpException {
        throw const AiError('连不上服务器，请检查网络和接口地址');
      } on TimeoutException {
        throw const AiError('连接超时，请检查网络');
      }
      if (res.statusCode != 200) {
        final body = await res
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 10), onTimeout: () => '');
        throw AiError(describeHttpError(res.statusCode, body));
      }
      final lines = res
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(idleTimeout);
      try {
        await for (final line in lines) {
          if (line.contains('"usage"')) {
            final u = parseSseUsage(config.api, line);
            if (u.input != null) _input = u.input;
            if (u.output != null) _output = u.output;
          }
          final text = parseSseLine(config.api, line);
          if (text == null) continue;
          if (identical(text, sseDone)) break;
          if (text.isNotEmpty) yield text;
        }
      } on TimeoutException {
        throw const AiError('等了太久没有回应，请稍后再试');
      } on HttpException {
        throw const AiError('回答到一半断开了，请重试');
      } on SocketException {
        throw const AiError('回答到一半断开了，请重试');
      }
    } finally {
      client.close(force: true);
    }
  }

  /// 向服务商要它的模型清单（设置页"获取模型列表"）：兼容 OpenAI 的是 `GET /models`，
  /// Claude 是 `GET /v1/models`。只在用户点按钮时请求，只发给用户填的接口地址。
  Future<List<String>> listModels() async {
    final base = _base();
    final path = switch (config.api) {
      AiApi.openai => '/models',
      AiApi.anthropic => base.endsWith('/v1') ? '/models' : '/v1/models',
    };
    final uri = Uri.tryParse('$base$path');
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const AiError('接口地址不对，应该是 https:// 开头的网址');
    }
    final client = _newClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final HttpClientResponse res;
      final String body;
      try {
        final req = await client.getUrl(uri);
        _auth(req);
        res = await req.close();
        body = await res
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 30));
      } on SocketException {
        throw const AiError('连不上服务器，请检查网络和接口地址');
      } on HandshakeException {
        throw const AiError('安全连接失败，请检查接口地址');
      } on HttpException {
        throw const AiError('连不上服务器，请检查网络和接口地址');
      } on TimeoutException {
        throw const AiError('连接超时，请检查网络');
      }
      if (res.statusCode != 200) {
        throw AiError(
          res.statusCode == 404
              ? '这家服务商不提供模型清单，请按它的文档手动填写模型名'
              : describeHttpError(res.statusCode, body),
        );
      }
      return parseModelList(body);
    } finally {
      client.close(force: true);
    }
  }

  /// 测试连接：问一句很短的话，能收到回答就算通了。返回回答的开头。
  Future<String> test() async {
    final buf = StringBuffer();
    await for (final t in chat(
      system: '只回答"好的"两个字。',
      messages: const [AiMessage('user', '你好')],
    )) {
      buf.write(t);
      if (buf.length > 40) break;
    }
    if (buf.isEmpty) throw const AiError('连上了，但没有收到回答，请检查模型名');
    return buf.toString();
  }
}

/// SSE 结束标记（OpenAI 的 `[DONE]`、Claude 的 `message_stop`）
const sseDone = '\u0000done';

/// 解析一行 SSE：返回这一行带来的文字；不是文字的事件返回 null，结束返回 [sseDone]；出错时抛 [AiError]。
String? parseSseLine(AiApi api, String line) {
  if (!line.startsWith('data:')) return null;
  final data = line.substring(5).trim();
  if (data.isEmpty) return null;
  if (data == '[DONE]') return sseDone;
  Object? j;
  try {
    j = jsonDecode(data);
  } on FormatException {
    return null;
  }
  if (j is! Map) return null;
  final err = j['error'];
  if (err != null) {
    throw AiError('模型返回错误：${err is Map ? err['message'] ?? err : err}');
  }
  switch (api) {
    case AiApi.openai:
      final choices = j['choices'];
      if (choices is! List || choices.isEmpty) return null;
      final c = choices.first;
      if (c is! Map) return null;
      final delta = c['delta'];
      final text = delta is Map ? delta['content'] : null;
      return text is String ? text : null;
    case AiApi.anthropic:
      switch (j['type']) {
        case 'content_block_delta':
          final d = j['delta'];
          if (d is Map && d['type'] == 'text_delta' && d['text'] is String) {
            return d['text'] as String;
          }
          return null;
        case 'message_delta':
          final d = j['delta'];
          if (d is Map && d['stop_reason'] == 'refusal') {
            throw const AiError('模型拒绝回答这个问题');
          }
          return null;
        case 'message_stop':
          return sseDone;
      }
      return null;
  }
}

/// 一行 SSE 里的用量：兼容 OpenAI 的在 `usage`（有的服务商放在 `choices[0].usage`）里，
/// Claude 的输入在 `message_start`、输出在 `message_delta`。都是累计值，后来的覆盖前面的
({int? input, int? output}) parseSseUsage(AiApi api, String line) {
  const none = (input: null, output: null);
  if (!line.startsWith('data:')) return none;
  Object? j;
  try {
    j = jsonDecode(line.substring(5).trim());
  } on FormatException {
    return none;
  }
  if (j is! Map) return none;
  int? n(Object? v) => v is num ? v.toInt() : null;
  switch (api) {
    case AiApi.openai:
      var u = j['usage'];
      if (u is! Map) {
        final c = j['choices'];
        if (c is List && c.isNotEmpty && c.first is Map) {
          u = (c.first as Map)['usage'];
        }
      }
      if (u is! Map) return none;
      return (input: n(u['prompt_tokens']), output: n(u['completion_tokens']));
    case AiApi.anthropic:
      final Object? u = switch (j['type']) {
        'message_start' => (j['message'] as Map?)?['usage'],
        'message_delta' => j['usage'],
        _ => null,
      };
      if (u is! Map) return none;
      final input = n(u['input_tokens']);
      return (
        input: input == null
            ? null
            : input +
                  (n(u['cache_creation_input_tokens']) ?? 0) +
                  (n(u['cache_read_input_tokens']) ?? 0),
        output: n(u['output_tokens']),
      );
  }
}

/// 模型清单（`{"data": [{"id": ...}, ...]}`）里的模型名，按名字排好
List<String> parseModelList(String body) {
  Object? j;
  try {
    j = jsonDecode(body);
  } on FormatException {
    throw const AiError('服务商返回的模型清单看不懂，请手动填写模型名');
  }
  final data = j is Map ? j['data'] ?? j['models'] : j;
  if (data is! List) throw const AiError('服务商返回的模型清单看不懂，请手动填写模型名');
  final out = <String>{
    for (final m in data)
      if (m is Map && m['id'] is String && (m['id'] as String).isNotEmpty)
        m['id'] as String
      else if (m is String && m.isNotEmpty)
        m,
  }.toList()..sort();
  return out;
}

/// HTTP 错误码翻成用户看得懂的话（附上服务商返回的原因）
String describeHttpError(int status, String body) {
  String? reason;
  try {
    final j = jsonDecode(body);
    if (j is Map) {
      final e = j['error'];
      reason = switch (e) {
        Map() => '${e['message'] ?? ''}',
        String() => e,
        _ => j['message'] as String?,
      };
    }
  } on FormatException {
    reason = null;
  }
  reason = reason?.trim();
  if (reason != null && reason.length > 200) {
    reason = '${reason.substring(0, 200)}…';
  }
  final head = switch (status) {
    400 => '请求被拒绝，可能是模型名不对',
    401 || 403 => 'API Key 不对或没有权限',
    402 => '账户余额不足',
    404 => '接口地址或模型名不对',
    429 => '请求太频繁或额度用完了，稍后再试',
    >= 500 => '服务商那边出错了，稍后再试',
    _ => '请求失败',
  };
  return reason == null || reason.isEmpty
      ? '$head（$status）'
      : '$head（$status）：$reason';
}
