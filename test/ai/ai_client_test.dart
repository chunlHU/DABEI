import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/features/ai/ai_client.dart';
import 'package:dabeidushu/features/ai/ai_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('解析流式回答', () {
    test('兼容 OpenAI：取 delta.content，[DONE] 结束', () {
      expect(
        parseSseLine(
          AiApi.openai,
          'data: {"choices":[{"delta":{"content":"你好"}}]}',
        ),
        '你好',
      );
      expect(
        parseSseLine(AiApi.openai, 'data: {"choices":[{"delta":{}}]}'),
        isNull,
      );
      expect(parseSseLine(AiApi.openai, ': keep-alive'), isNull);
      expect(parseSseLine(AiApi.openai, 'data: [DONE]'), same(sseDone));
    });

    test('Claude：只取文字片段，message_stop 结束，拒答时报错', () {
      expect(
        parseSseLine(
          AiApi.anthropic,
          'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"好"}}',
        ),
        '好',
      );
      expect(
        parseSseLine(
          AiApi.anthropic,
          'data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"..."}}',
        ),
        isNull,
      );
      expect(parseSseLine(AiApi.anthropic, 'event: message_stop'), isNull);
      expect(
        parseSseLine(AiApi.anthropic, 'data: {"type":"message_stop"}'),
        same(sseDone),
      );
      expect(
        () => parseSseLine(
          AiApi.anthropic,
          'data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}',
        ),
        throwsA(isA<AiError>()),
      );
      expect(
        () => parseSseLine(
          AiApi.anthropic,
          'data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}',
        ),
        throwsA(
          isA<AiError>().having(
            (e) => e.message,
            'message',
            contains('Overloaded'),
          ),
        ),
      );
    });

    test('HTTP 错误翻成看得懂的话', () {
      expect(
        describeHttpError(401, '{"error":{"message":"invalid key"}}'),
        'API Key 不对或没有权限（401）：invalid key',
      );
      expect(describeHttpError(402, ''), contains('余额不足'));
      expect(describeHttpError(503, '<html>'), startsWith('服务商那边出错了'));
    });
  });

  group('请求', () {
    late HttpServer server;
    late List<(HttpHeaders, Map<String, Object?>, String)> seen;
    var status = 200;
    var modelList = '';
    var reply = <String>[];

    setUp(() async {
      seen = [];
      status = 200;
      modelList = '';
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final body = await utf8.decoder.bind(req).join();
        seen.add((
          req.headers,
          body.isEmpty
              ? const <String, Object?>{}
              : (jsonDecode(body) as Map).cast<String, Object?>(),
          req.uri.path,
        ));
        req.response.statusCode = status;
        if (req.method == 'GET' && status == 200) {
          req.response.headers.contentType = ContentType.json;
          req.response.write(modelList);
        } else if (status != 200) {
          req.response.write('{"error":{"message":"bad"}}');
        } else {
          req.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          for (final l in reply) {
            req.response.write('$l\n\n');
            await req.response.flush();
          }
        }
        await req.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    String base([String path = '']) => 'http://127.0.0.1:${server.port}$path';

    test('兼容 OpenAI：Bearer Key、系统提示放在第一条，逐段返回', () async {
      reply = [
        'data: {"choices":[{"delta":{"role":"assistant"}}]}',
        'data: {"choices":[{"delta":{"content":"罗辑"}}]}',
        'data: {"choices":[{"delta":{"content":"是面壁者"}}]}',
        'data: [DONE]',
      ];
      final c = AiClient(
        AiConfig(baseUrl: base('/v1/'), model: 'm', apiKey: 'sk-1'),
      );
      final out = await c
          .chat(system: '系统', messages: const [AiMessage('user', '罗辑是谁')])
          .toList();
      expect(out.join(), '罗辑是面壁者');
      final (h, body, path) = seen.single;
      expect(path, '/v1/chat/completions');
      expect(h.value('authorization'), 'Bearer sk-1');
      expect(body['stream'], isTrue);
      expect((body['messages']! as List).first, {
        'role': 'system',
        'content': '系统',
      });
    });

    test('Claude：x-api-key、版本头、system 单独放，新模型带上拒答兜底', () async {
      reply = [
        'event: message_start\ndata: {"type":"message_start","message":{}}',
        'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"好的"}}',
        'data: {"type":"message_stop"}',
      ];
      final c = AiClient(
        AiConfig(
          preset: 'claude',
          api: AiApi.anthropic,
          baseUrl: base(),
          model: 'claude-opus-5-5',
          apiKey: 'k',
        ),
      );
      expect(await c.test(), '好的');
      final (h, body, path) = seen.single;
      expect(path, '/v1/messages');
      expect(h.value('x-api-key'), 'k');
      expect(h.value('anthropic-version'), isNotNull);
      expect(h.value('anthropic-beta'), contains('server-side-fallback'));
      expect(body['system'], isNotEmpty);
      expect(body['fallbacks'], 'default');
      expect(body['max_tokens'], AiClient.anthropicMaxTokens);
    });

    test(
      '用量：DeepSeek 等要 stream_options，读最后一段里的 usage；不确定支持的服务商不加这个参数',
      () async {
        reply = [
          'data: {"choices":[{"delta":{"content":"好"}}]}',
          'data: {"choices":[],"usage":{"prompt_tokens":1200,"completion_tokens":35}}',
          'data: [DONE]',
        ];
        final c = AiClient(
          AiConfig(baseUrl: base(), model: 'deepseek-chat', apiKey: 'k'),
        );
        await c
            .chat(system: 's', messages: const [AiMessage('user', 'q')])
            .toList();
        expect(seen.last.$2['stream_options'], {'include_usage': true});
        expect(c.usage!.input, 1200);
        expect(c.usage!.output, 35);
        expect(c.usage!.estimated, isFalse);

        // Kimi：不加 stream_options；用量放在 choices[0].usage 里也认
        reply = [
          'data: {"choices":[{"delta":{"content":"好"},"usage":{"prompt_tokens":9,"completion_tokens":2}}]}',
          'data: [DONE]',
        ];
        final k = AiClient(
          AiConfig(preset: 'kimi', baseUrl: base(), model: 'm', apiKey: 'k'),
        );
        await k
            .chat(system: 's', messages: const [AiMessage('user', 'q')])
            .toList();
        expect(seen.last.$2.containsKey('stream_options'), isFalse);
        expect((k.usage!.input, k.usage!.output), (9, 2));

        // 没报用量：null（由聊天窗口按字数估算）
        reply = [
          'data: {"choices":[{"delta":{"content":"好"}}]}',
          'data: [DONE]',
        ];
        final n = AiClient(
          AiConfig(preset: 'custom', baseUrl: base(), model: 'm', apiKey: 'k'),
        );
        await n
            .chat(system: 's', messages: const [AiMessage('user', 'q')])
            .toList();
        expect(n.usage, isNull);
      },
    );

    test('用量：Claude 的输入在 message_start（含缓存），输出在 message_delta', () async {
      reply = [
        'data: {"type":"message_start","message":{"usage":{"input_tokens":100,"cache_read_input_tokens":20,"output_tokens":1}}}',
        'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"好"}}',
        'data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":30}}',
        'data: {"type":"message_stop"}',
      ];
      final c = AiClient(
        AiConfig(
          preset: 'claude',
          api: AiApi.anthropic,
          baseUrl: base(),
          model: 'claude-haiku-5-5',
          apiKey: 'k',
        ),
      );
      await c
          .chat(system: 's', messages: const [AiMessage('user', 'q')])
          .toList();
      expect((c.usage!.input, c.usage!.output), (120, 30));
    });

    test('获取模型列表：GET /models 带 Key，按名字排好；服务商不提供时说清楚', () async {
      modelList =
          '{"data":[{"id":"qwen-plus"},{"id":"qwen-max"},{"id":"qwen-plus"}]}';
      final c = AiClient(
        AiConfig(baseUrl: base('/v1'), model: 'm', apiKey: 'k'),
      );
      expect(await c.listModels(), ['qwen-max', 'qwen-plus']);
      final (h, _, path) = seen.last;
      expect(path, '/v1/models');
      expect(h.value('authorization'), 'Bearer k');

      final claude = AiClient(
        AiConfig(
          api: AiApi.anthropic,
          baseUrl: base(),
          model: 'm',
          apiKey: 'k',
        ),
      );
      await claude.listModels();
      expect(seen.last.$3, '/v1/models');
      expect(seen.last.$1.value('x-api-key'), 'k');

      status = 404;
      await expectLater(
        c.listModels(),
        throwsA(
          isA<AiError>().having((e) => e.message, 'message', contains('手动')),
        ),
      );
    });

    test('服务器报错时给出原因', () async {
      status = 401;
      final c = AiClient(AiConfig(baseUrl: base(), model: 'm', apiKey: 'x'));
      await expectLater(
        c.chat(system: '', messages: const [AiMessage('user', 'hi')]).toList(),
        throwsA(
          isA<AiError>().having((e) => e.message, 'message', contains('bad')),
        ),
      );
    });

    test('没填 Key 时不发请求', () async {
      final c = AiClient(AiConfig(baseUrl: base(), model: 'm'));
      await expectLater(
        c.chat(system: '', messages: const []).toList(),
        throwsA(isA<AiError>()),
      );
      expect(seen, isEmpty);
    });
  });
}
