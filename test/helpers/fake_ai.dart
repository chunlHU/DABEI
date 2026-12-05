import 'dart:async';

import 'package:dabeidushu/features/ai/ai_client.dart';
import 'package:dabeidushu/features/ai/ai_config.dart';

/// 不联网的 AI：记下收到的系统提示和对话，按 [reply] 一段一段地回答
class FakeAiClient extends AiClient {
  FakeAiClient(
    super.config,
    this.log, {
    this.reply = const ['好的。'],
    this.models = const [],
    this.onList,
  });

  final FakeAiLog log;
  final List<String> reply;

  /// "获取模型列表"返回的清单
  final List<String> models;
  final void Function()? onList;

  @override
  Future<List<String>> listModels() async {
    onList?.call();
    return models;
  }

  @override
  Stream<String> chat({
    required String system,
    required List<AiMessage> messages,
  }) async* {
    log.systems.add(system);
    log.messages.add(messages);
    for (final r in reply) {
      await Future<void>.delayed(Duration.zero);
      yield r;
    }
  }
}

class FakeAiLog {
  final systems = <String>[];
  final messages = <List<AiMessage>>[];
}

const fakeAiConfig = AiConfig(
  id: 'm1',
  baseUrl: 'https://api.deepseek.com',
  model: 'deepseek-chat',
  apiKey: 'sk-test',
);

/// 存了一个模型（[fakeAiConfig]）的设置
AiSettings fakeAiSettings([AiConfig c = fakeAiConfig]) =>
    AiSettings(models: [c], defaultId: c.id);
