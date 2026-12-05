import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

  /// 两次收到数据之间最多等多久（模型思考得久，给宽一点）
  static const idleTimeout = Duration(seconds: 90);

  /// Claude 的回答上限；兼容 OpenAI 的接口不传，用各家自己的默认值（各家上限不同，传大了会报错）
  static const anthropicMaxTokens = 16000;

  Uri _endpoint() {
    var base = config.baseUrl.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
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
  }) async* {
    if (!config.ready) throw const AiError('还没有设置 AI：先在 设置 → AI 助手 里填好');
    final uri = _endpoint();
    final client = _newClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 20);
    try {
      HttpClientResponse res;
      try {
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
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
            if (_supportsFallbacks) {
              req.headers.set(
                'anthropic-beta',
                'server-side-fallback-2026-07-01',
              );
            }
        }
        req.add(utf8.encode(jsonEncode(_body(system, messages))));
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
