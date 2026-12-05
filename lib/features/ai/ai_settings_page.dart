import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/pills.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import 'ai_client.dart';
import 'ai_config.dart';

/// 设置 → AI 助手：选服务商、填 Key、测试连接。底部有设置教程（以 DeepSeek 为例）和
/// "开启后会发送哪些内容"的说明。
class AiSettingsPage extends ConsumerStatefulWidget {
  const AiSettingsPage({super.key, this.client});

  /// 测试里换成假的
  final AiClient Function(AiConfig config)? client;

  @override
  ConsumerState<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends ConsumerState<AiSettingsPage> {
  late AiConfig _c = ref.read(aiConfigProvider);
  late final _url = TextEditingController(text: _c.baseUrl);
  late final _model = TextEditingController(text: _c.model);
  late final _key = TextEditingController(text: _c.apiKey);
  bool _showKey = false;
  bool _testing = false;

  /// 测试结果：(成功了吗, 说明)
  (bool, String)? _result;

  @override
  void dispose() {
    _url.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  AiConfig get _current => _c.copyWith(
    baseUrl: _url.text.trim(),
    model: _model.text.trim(),
    apiKey: _key.text.trim(),
  );

  bool get _dirty {
    final saved = ref.read(aiConfigProvider);
    final now = _current;
    return now.preset != saved.preset ||
        now.api != saved.api ||
        now.baseUrl != saved.baseUrl ||
        now.model != saved.model ||
        now.apiKey != saved.apiKey ||
        now.includeNotes != saved.includeNotes;
  }

  void _pick(AiPreset x) {
    if (x.id == _c.preset) return;
    setState(() {
      _c = _current.withPreset(x);
      _url.text = x.baseUrl;
      _model.text = x.model;
      _key.clear();
      _result = null;
    });
  }

  void _save({bool quiet = false}) {
    ref.read(aiConfigProvider.notifier).save(_current);
    setState(() {});
    if (!quiet) unawaited(Toaster.of(context).show(S.aiSaved));
  }

  Future<void> _test() async {
    final c = _current;
    if (c.baseUrl.isEmpty || c.model.isEmpty) {
      setState(() => _result = (false, S.aiNeedUrl));
      return;
    }
    setState(() {
      _testing = true;
      _result = null;
    });
    try {
      final reply = await (widget.client ?? AiClient.new)(c).test();
      if (!mounted) return;
      setState(() => _result = (true, S.aiTestOk(reply.trim())));
    } catch (e) {
      if (!mounted) return;
      setState(() => _result = (false, e is AiError ? e.message : '$e'));
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final preset = aiPresetById(_c.preset);
    InputDecoration deco(String label, {String? hint, Widget? suffix}) =>
        InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: const OutlineInputBorder(),
          suffixIcon: suffix,
        );
    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
      child: Text(t, style: Theme.of(context).textTheme.titleSmall),
    );
    return PopScope(
      // 改了没保存就返回：直接保存（Key 只存在本机，不用再问一次）
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _dirty) _save(quiet: true);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(S.aiSetTitle),
          actions: [TextButton(onPressed: _save, child: Text(S.aiSave))],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            label(S.aiProvider),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final x in aiPresets)
                  SelectPill(
                    label: x.name,
                    selected: x.id == _c.preset,
                    onTap: () => _pick(x),
                  ),
              ],
            ),
            if (preset.id == 'custom') ...[
              label(S.aiFormat),
              Wrap(
                spacing: 8,
                children: [
                  for (final a in AiApi.values)
                    SelectPill(
                      label: S.aiFormatNames[a.index],
                      selected: _c.api == a,
                      onTap: () => setState(() => _c = _c.copyWith(api: a)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: deco(S.aiBaseUrl, hint: 'https://'),
              onChanged: (_) => setState(() => _result = null),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _model,
              autocorrect: false,
              decoration: deco(S.aiModel),
              onChanged: (_) => setState(() => _result = null),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _key,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: !_showKey,
              decoration: deco(
                S.aiKey,
                hint: preset.keySite == null
                    ? S.aiKeyHint
                    : '${S.aiKeyHint}（${preset.keySite}）',
                suffix: IconButton(
                  onPressed: () => setState(() => _showKey = !_showKey),
                  icon: Icon(
                    _showKey
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 20,
                  ),
                ),
              ),
              onChanged: (_) => setState(() => _result = null),
            ),
            if (ref.watch(aiConfigProvider).apiKey.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  S.aiKeySaved,
                  style: TextStyle(fontSize: 12, color: pal.inkFaint),
                ),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                OutlinedButton(
                  onPressed: _testing ? null : _test,
                  child: Text(_testing ? S.aiTesting : S.aiTest),
                ),
                const SizedBox(width: 12),
                FilledButton(onPressed: _save, child: Text(S.aiSave)),
              ],
            ),
            if (_result case (final ok, final msg))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      ok
                          ? Icons.check_circle_rounded
                          : Icons.error_outline_rounded,
                      size: 18,
                      color: ok ? pal.accent : pal.inkSoft,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        msg,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: ok ? pal.accent : pal.inkSoft,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(S.aiIncludeNotes),
              subtitle: Text(
                S.aiIncludeNotesHint,
                style: TextStyle(fontSize: 12.5, color: pal.inkFaint),
              ),
              value: _c.includeNotes,
              onChanged: (v) =>
                  setState(() => _c = _c.copyWith(includeNotes: v)),
            ),
            label(S.aiGuideTitle),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: pal.raised,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, step) in S.aiGuideSteps.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 18,
                            height: 18,
                            margin: const EdgeInsets.only(top: 2, right: 8),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: pal.accentWash,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(fontSize: 11, color: pal.accent),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              step,
                              style: const TextStyle(
                                fontSize: 13.5,
                                height: 1.55,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Text(
                    S.aiGuideOthers,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.6,
                      color: pal.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              S.aiPrivacyTitle,
              style: TextStyle(
                fontSize: 12,
                fontWeight: AppWeights.semibold,
                color: pal.inkSoft,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              S.aiPrivacy(_current.host),
              style: TextStyle(
                fontSize: 11.5,
                height: 1.7,
                color: pal.inkFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
