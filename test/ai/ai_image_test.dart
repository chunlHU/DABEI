import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/features/ai/ai_client.dart';
import 'package:dabeidushu/features/ai/ai_config.dart';
import 'package:dabeidushu/features/ai/ai_image_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 一张 1×1 的 PNG
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  group('解析', () {
    test('火山方舟：Base64 直接解出图；只给链接时返回链接；报错带上原因', () {
      final (bytes, url) = parseArkImage(
        jsonEncode({
          'data': [
            {'b64_json': base64Encode(_png)},
          ],
        }),
      );
      expect(bytes, _png);
      expect(url, isNull);
      expect(parseArkImage('{"data":[{"url":"https://x/a.png"}]}'), (
        null,
        'https://x/a.png',
      ));
      expect(
        () => parseArkImage('{"error":{"message":"敏感内容"}}'),
        throwsA(
          isA<AiError>().having((e) => e.message, 'message', contains('敏感内容')),
        ),
      );
    });

    test('阿里百炼：从 output.choices 里取图片链接；只有 code/message 时报错', () {
      expect(
        parseBailianImage(
          '{"output":{"choices":[{"message":{"role":"assistant",'
          '"content":[{"image":"https://oss/x.png"}]}}]}}',
        ),
        'https://oss/x.png',
      );
      expect(
        () => parseBailianImage(
          '{"code":"DataInspectionFailed","message":"图片不合规"}',
        ),
        throwsA(
          isA<AiError>().having((e) => e.message, 'message', contains('图片不合规')),
        ),
      );
    });

    test('认出画好的图的格式', () {
      expect(AiPicture(_png).extension, 'png');
      expect(
        AiPicture(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])).extension,
        'jpg',
      );
    });
  });

  group('请求', () {
    late HttpServer server;
    late List<(String, Map<String, Object?>, String?)> seen;
    var status = 200;
    // 设了时：只有这个模型能用，别的返回 404；还能 GET /models 拿清单
    String? okModel;

    setUp(() async {
      seen = [];
      status = 200;
      okModel = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final body = await utf8.decoder.bind(req).join();
        seen.add((
          '${req.method} ${req.uri.path}',
          body.isEmpty
              ? const <String, Object?>{}
              : (jsonDecode(body) as Map).cast<String, Object?>(),
          req.headers.value('authorization'),
        ));
        req.response.statusCode = status;
        final asked = body.isEmpty ? null : (jsonDecode(body) as Map)['model'];
        if (okModel != null && req.uri.path.endsWith('/models')) {
          req.response.write(
            jsonEncode({
              'data': [
                {'id': 'doubao-seed-1-6-250615'},
                {'id': okModel},
              ],
            }),
          );
        } else if (okModel != null && asked != null && asked != okModel) {
          req.response.statusCode = 404;
          req.response.write(
            '{"error":{"code":"InvalidEndpointOrModel.NotFound","message":'
            '"The model or endpoint $asked does not exist or you do not have access to it."}}',
          );
        } else if (status != 200) {
          req.response.write('{"error":{"message":"bad key"}}');
        } else if (req.uri.path == '/img.png') {
          req.response.add(_png);
        } else if (req.uri.path.endsWith('/images/generations')) {
          req.response.write(
            jsonEncode({
              'data': [
                {'b64_json': base64Encode(_png)},
              ],
            }),
          );
        } else {
          req.response.write(
            jsonEncode({
              'output': {
                'choices': [
                  {
                    'message': {
                      'content': [
                        {'image': 'http://127.0.0.1:${server.port}/img.png'},
                      ],
                    },
                  },
                ],
              },
            }),
          );
        }
        await req.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    AiConfig config(String preset) => AiConfig(
      preset: preset,
      baseUrl: 'http://127.0.0.1:${server.port}/api/v3/',
      model: 'm1',
      apiKey: 'k1',
    );

    test('火山方舟：照片按 data URL 上传，要 Base64、不加水印', () async {
      final pic = await AiImageClient(config('ark-image'))
          .restyle(photo: _png, mime: 'image/png', prompt: '画成油画');
      expect(pic.bytes, _png);
      final (path, body, auth) = seen.single;
      expect(path, 'POST /api/v3/images/generations');
      expect(auth, 'Bearer k1');
      expect(body['model'], 'm1');
      expect(body['prompt'], '画成油画');
      expect(body['image'], 'data:image/png;base64,${base64Encode(_png)}');
      expect(body['response_format'], 'b64_json');
      expect(body['watermark'], isFalse);
    });

    test('阿里百炼：图和指令放在一条消息里，再从返回的链接下载', () async {
      final pic = await AiImageClient(config('bailian-image'))
          .restyle(photo: _png, mime: 'image/png', prompt: '画成水彩');
      expect(pic.bytes, _png);
      expect(seen.map((x) => x.$1), [
        'POST /api/v3/services/aigc/multimodal-generation/generation',
        'GET /img.png',
      ]);
      final body = seen.first.$2;
      final content =
          (((body['input']! as Map)['messages'] as List).single
                  as Map)['content']
              as List;
      expect(content, [
        {'image': 'data:image/png;base64,${base64Encode(_png)}'},
        {'text': '画成水彩'},
      ]);
      expect((body['parameters']! as Map)['watermark'], isFalse);
    });

    test('模型不存在（下线、没开通）时说清楚是哪个模型、怎么改', () async {
      status = 404;
      await expectLater(
        AiImageClient(config('ark-image'))
            .restyle(photo: _png, mime: 'image/png', prompt: 'x'),
        throwsA(
          isA<AiError>().having(
            (e) => e.message,
            'message',
            allOf(contains('"m1"'), contains(aiImagePresets.first.model)),
          ),
        ),
      );
    });

    test('照着控制台填的模型名（Doubao-Seedream-5.5）换成 Model ID', () async {
      final pic = await AiImageClient(
        config('ark-image').copyWith(model: 'Doubao-Seedream-5.5'),
      ).restyle(photo: _png, mime: 'image/png', prompt: 'x');
      expect(pic.bytes, _png);
      expect(seen.single.$2['model'], 'doubao-seedream-5-5-261028');
    });

    test('模型名对不上时，按服务商给的清单找到能用的再试一次', () async {
      okModel = 'doubao-seedream-5-5-270101';
      final client = AiImageClient(
        config('ark-image').copyWith(model: 'doubao-seedream-5.5'),
      );
      final pic = await client.restyle(
        photo: _png,
        mime: 'image/png',
        prompt: 'x',
      );
      expect(pic.bytes, _png);
      expect(seen.map((x) => x.$1), [
        'POST /api/v3/images/generations',
        'GET /api/v3/models',
        'POST /api/v3/images/generations',
      ]);
      expect(client.usedModel, 'doubao-seedream-5-5-270101');
    });

    test('清单里也没有：列出账号能用的画图模型', () async {
      okModel = 'doubao-seedream-5-0-pro-260628';
      await expectLater(
        AiImageClient(config('ark-image').copyWith(model: 'doubao-seedream-9'))
            .restyle(photo: _png, mime: 'image/png', prompt: 'x'),
        throwsA(
          isA<AiError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('doubao-seedream-5-0-pro-260628'),
              isNot(contains('doubao-seed-1-6')),
            ),
          ),
        ),
      );
    });

    test('Key 不对时说清楚', () async {
      status = 401;
      await expectLater(
        AiImageClient(config('ark-image'))
            .restyle(photo: _png, mime: 'image/png', prompt: 'x'),
        throwsA(
          isA<AiError>().having(
            (e) => e.message,
            'message',
            contains('API Key'),
          ),
        ),
      );
    });
  });

  test('Model ID：模型名换成认得的 ID，推理接入点和认不出的原样用', () {
    expect(arkModelId('Doubao-Seedream-5.5'), 'doubao-seedream-5-5-261028');
    expect(
      arkModelId(' doubao-seedream-5.0-pro '),
      'doubao-seedream-5-0-pro-260628',
    );
    expect(
      arkModelId('doubao-seedream-5-5-261028'),
      'doubao-seedream-5-5-261028',
    );
    expect(arkModelId('ep-20261201-abc'), 'ep-20261201-abc');
    expect(arkModelId('my-model'), 'my-model');
    expect(
      arkModelId('doubao-seedream-5.5', ['doubao-seedream-5-5-270101']),
      'doubao-seedream-5-5-270101',
    );
  });

  group('画图模型和问答模型分开', () {
    late Directory dir;
    late ProviderContainer c;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('dabei_ai_image_');
      c = ProviderContainer(
        overrides: [appPathsProvider.overrideWithValue(AppPaths(dir.path))],
      );
    });
    tearDown(() {
      c.dispose();
      dir.deleteSync(recursive: true);
    });

    test('各有各的默认；问答只用问答模型，删掉默认的换成同类的下一个', () {
      final n = c.read(aiSettingsProvider.notifier);
      final chat = n.put(const AiConfig(apiKey: 'a'));
      final img1 = n.put(
        const AiConfig().withPreset(aiImagePresets.first).copyWith(apiKey: 'b'),
      );
      final img2 = n.put(
        const AiConfig().withPreset(aiImagePresets.last).copyWith(apiKey: 'c'),
      );
      var s = c.read(aiSettingsProvider);
      expect(s.active.id, chat.id);
      expect(s.chatModels.map((m) => m.id), [chat.id]);
      expect(s.imageModels.map((m) => m.id), [img1.id, img2.id]);
      // 新加的设为默认
      expect(s.activeImage!.id, img2.id);
      n.setDefault(img1.id);
      s = c.read(aiSettingsProvider);
      expect(s.activeImage!.id, img1.id);
      expect(s.active.id, chat.id);

      n.remove(img1.id);
      s = c.read(aiSettingsProvider);
      expect(s.activeImage!.id, img2.id);
      expect(s.defaultId, chat.id);

      // 存下来再读回来一样
      final again = ProviderContainer(
        overrides: [appPathsProvider.overrideWithValue(AppPaths(dir.path))],
      );
      addTearDown(again.dispose);
      final back = again.read(aiSettingsProvider);
      expect(back.activeImage!.id, img2.id);
      expect(back.active.id, chat.id);
      expect(back.activeImage!.isImage, isTrue);
    });

    test('火山方舟已下线的模型读出来换成现在的默认模型', () {
      final s = AiSettings.fromJson({
        'models': [
          {
            'id': 'm1',
            'preset': 'ark-image',
            'model': 'doubao-seedream-5-0-260128',
            'apiKey': 'k',
          },
          {
            'id': 'm2',
            'preset': 'ark-image',
            'model': 'ep-20261201-abc',
            'apiKey': 'k',
          },
        ],
      });
      expect(s.byId('m1')!.model, aiImagePresets.first.model);
      expect(
        retiredArkImageModels,
        isNot(contains(aiImagePresets.first.model)),
      );
      // 自己填的推理接入点不动
      expect(s.byId('m2')!.model, 'ep-20261201-abc');
    });

    test('只有画图模型时，问答还是"没设置"', () {
      c
          .read(aiSettingsProvider.notifier)
          .put(
            const AiConfig()
                .withPreset(aiImagePresets.first)
                .copyWith(apiKey: 'b'),
          );
      expect(c.read(aiConfigProvider).ready, isFalse);
      expect(c.read(aiImageConfigProvider)!.ready, isTrue);
    });
  });
}
