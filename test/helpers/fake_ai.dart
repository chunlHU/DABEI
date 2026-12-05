import 'dart:async';

import 'package:dabeidushu/features/ai/ai_client.dart';
import 'package:dabeidushu/features/ai/ai_config.dart';

/// 不联网的 AI：记下收到的系统提示和对话，按 [reply] 一段一段地回答
class FakeAiClient extends AiClient {
  FakeAiClient(super.config, this.log, {this.reply = const ['好的。']});

  final FakeAiLog log;
  final List<String> reply;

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
  baseUrl: 'https://api.deepseek.com',
  model: 'deepseek-chat',
  apiKey: 'sk-test',
);
