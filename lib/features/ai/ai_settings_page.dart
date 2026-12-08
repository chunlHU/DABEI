import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';
import '../../app/pills.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/resource_kind.dart';
import 'ai_client.dart';
import 'ai_config.dart';

/// 单独的"AI 助手"设置页（聊天窗口、笔记卡片里"去设置"进来的）；内容和 设置 → AI 助手 展开后一样
class AiSettingsPage extends StatelessWidget {
  const AiSettingsPage({super.key, this.client});

  /// 测试里换成假的
  final AiClient Function(AiConfig config)? client;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(S.aiSetTitle)),
    body: ListView(
      padding: tabletListPadding(
        context,
        const EdgeInsets.fromLTRB(20, 4, 20, 32),
      ),
      children: [AiSettingsBody(client: client)],
    ),
  );
}

/// AI 助手的设置："语言模型"（问答用）和"视觉模型"（笔记卡片画图用）两个列表，
/// 哪个是默认、各用了多少，添加 / 编辑 / 删除；附带笔记全文的开关；
/// 底部是设置教程和"开启后会发送哪些内容"的说明（默认折叠）。
/// 设置页里直接展开在"AI 助手"一类下面，不用再点进一层。
class AiSettingsBody extends ConsumerWidget {
  const AiSettingsBody({super.key, this.client});

  /// 测试里换成假的
  final AiClient Function(AiConfig config)? client;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.palette;
    final s = ref.watch(aiSettingsProvider);
    final notifier = ref.read(aiSettingsProvider.notifier);
    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
      child: Text(t, style: Theme.of(context).textTheme.titleSmall),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label(S.aiMyModels),
        if (s.chatModels.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              S.aiNoModels,
              style: TextStyle(fontSize: 13, height: 1.6, color: pal.inkSoft),
            ),
          ),
        for (final m in s.chatModels)
          _ModelTile(
            model: m,
            isDefault: m.id == s.active.id,
            onTap: () => notifier.setDefault(m.id),
            onEdit: () => _edit(context, m),
            onDelete: () => _delete(context, ref, m),
            onResetUsage: () => notifier.resetUsage(m.id),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _edit(context, null),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(S.aiAddModel),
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
          value: s.includeNotes,
          onChanged: notifier.setIncludeNotes,
        ),
        // 问这本书时防不防剧透：按资源类型分开设（小说要防，论文、网页要全文）
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(S.aiSpoilerGuard, style: const TextStyle(fontSize: 16)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 10),
          child: Text(
            S.aiSpoilerGuardHint,
            style: TextStyle(fontSize: 12.5, height: 1.5, color: pal.inkFaint),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final k in ResourceKind.values)
              SelectPill(
                label: builtinLabel(k.label),
                selected: s.guardsSpoilers(k),
                onTap: () => notifier.setSpoilerGuard(k, !s.guardsSpoilers(k)),
              ),
          ],
        ),
        // 不防剧透时每次都带上大段正文：提醒一下额度
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1, right: 6),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: pal.inkFaint,
                ),
              ),
              Expanded(
                child: Text(
                  S.aiSpoilerGuardCost,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: pal.inkFaint,
                  ),
                ),
              ),
            ],
          ),
        ),
        // 浮着的小按钮：不想要时关掉，"我的"页里多一行入口
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(S.aiShowFab),
          subtitle: Text(
            S.aiShowFabHint,
            style: TextStyle(fontSize: 12.5, color: pal.inkFaint),
          ),
          value: s.showFab,
          onChanged: notifier.setShowFab,
        ),
        // 画图模型：笔记卡片的"AI 定制"用
        label(S.aiImageModels),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            s.imageModels.isEmpty ? S.aiNoImageModels : S.aiImageModelsHint,
            style: TextStyle(fontSize: 13, height: 1.6, color: pal.inkSoft),
          ),
        ),
        for (final m in s.imageModels)
          _ModelTile(
            model: m,
            isDefault: m.id == s.activeImage?.id,
            onTap: () => notifier.setDefault(m.id),
            onEdit: () => _edit(context, m),
            onDelete: () => _delete(context, ref, m),
            onResetUsage: () => notifier.resetUsage(m.id),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _edit(context, null, image: true),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(S.aiAddImageModel),
          ),
        ),
        const SizedBox(height: 10),
        // 教程和说明默认折叠：设置好以后很少再看，不占地方
        _Fold(
          title: S.aiGuideTitle,
          style: Theme.of(context).textTheme.titleSmall,
          child: _Guide(
            title: S.aiGuideExample,
            steps: S.aiGuideSteps,
            footer: S.aiGuideOthers,
          ),
        ),
        _Fold(
          title: S.aiImageGuideTitle,
          style: Theme.of(context).textTheme.titleSmall,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Guide(title: S.aiImageGuideArk, steps: S.aiImageGuideArkSteps),
              const SizedBox(height: 10),
              _Guide(
                title: S.aiImageGuideBailian,
                steps: S.aiImageGuideBailianSteps,
                footer: S.aiImageGuideCost,
              ),
            ],
          ),
        ),
        _Fold(
          title: S.aiPrivacyTitle,
          style: TextStyle(
            fontSize: 13,
            fontWeight: AppWeights.semibold,
            color: pal.inkSoft,
          ),
          child: Text(
            '${S.aiPrivacy(s.chatModels.isEmpty ? '' : s.active.host)}\n'
            '${S.aiImagePrivacy(s.activeImage?.host ?? '')}',
            style: TextStyle(fontSize: 11.5, height: 1.7, color: pal.inkFaint),
          ),
        ),
      ],
    );
  }

  void _edit(BuildContext context, AiConfig? m, {bool image = false}) =>
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AiModelPage(model: m, client: client, image: image),
          ),
        ),
      );

  Future<void> _delete(BuildContext context, WidgetRef ref, AiConfig m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(S.aiDeleteConfirm(m.label)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.aiDelete),
          ),
        ],
      ),
    );
    if (ok == true) ref.read(aiSettingsProvider.notifier).remove(m.id);
  }
}

/// 列表里的一个模型：名字、发给谁、用量；点一下设为默认，右边菜单编辑 / 用量清零 / 删除
class _ModelTile extends StatelessWidget {
  const _ModelTile({
    required this.model,
    required this.isDefault,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onResetUsage,
  });

  final AiConfig model;
  final bool isDefault;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onResetUsage;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final u = model.usage;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: isDefault ? pal.accentWash : pal.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: isDefault ? pal.accent : pal.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
            child: Row(
              children: [
                Icon(
                  isDefault
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 20,
                  color: isDefault ? pal.accent : pal.inkFaint,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              model.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15),
                            ),
                          ),
                          if (isDefault) ...[
                            const SizedBox(width: 6),
                            Text(
                              S.aiDefault,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: pal.accent,
                                fontWeight: AppWeights.semibold,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        u.requests == 0
                            ? S.aiNoUsage
                            : model.isImage
                            ? S.aiImageUsage(u.requests)
                            : S.aiUsage(
                                u.requests,
                                formatTokens(u.total),
                                formatTokens(u.input),
                                formatTokens(u.output),
                                u.estimated,
                              ),
                        style: TextStyle(fontSize: 12, color: pal.inkSoft),
                      ),
                      if (!model.ready)
                        Text(
                          S.aiModelIncomplete,
                          style: TextStyle(fontSize: 12, color: pal.inkSoft),
                        ),
                    ],
                  ),
                ),
                PopupMenuButton<int>(
                  icon: Icon(Icons.more_vert_rounded, color: pal.inkSoft),
                  onSelected: (v) => switch (v) {
                    0 => onEdit(),
                    1 => onResetUsage(),
                    _ => onDelete(),
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 0, child: Text(S.aiEdit)),
                    if (u.requests > 0)
                      PopupMenuItem(value: 1, child: Text(S.aiResetUsage)),
                    PopupMenuItem(value: 2, child: Text(S.aiDelete)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// token 数：一万以下照写，以上按"万"（英文按 K / M）
String formatTokens(int n) => formatWan(n);

/// 点标题展开 / 收起的一段（默认收起）
class _Fold extends StatefulWidget {
  const _Fold({required this.title, required this.child, this.style});

  final String title;
  final TextStyle? style;
  final Widget child;

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(child: Text(widget.title, style: widget.style)),
                Icon(
                  _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 20,
                  color: pal.inkSoft,
                ),
              ],
            ),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: widget.child,
          ),
      ],
    );
  }
}

/// 设置教程：一步一步的编号列表，可以带标题和最后的补充说明
class _Guide extends StatelessWidget {
  const _Guide({required this.steps, this.title, this.footer});

  final String? title;
  final List<String> steps;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.raised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                title!,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: AppWeights.semibold,
                  color: pal.ink,
                ),
              ),
            ),
          for (final (i, step) in steps.indexed)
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
                      style: const TextStyle(fontSize: 13.5, height: 1.55),
                    ),
                  ),
                ],
              ),
            ),
          if (footer != null)
            Text(
              footer!,
              style: TextStyle(fontSize: 12.5, height: 1.6, color: pal.inkSoft),
            ),
        ],
      ),
    );
  }
}

/// 添加 / 编辑一个模型：选服务商（接口地址自动填好）、点选或获取模型、填 Key、测试连接、保存。
class AiModelPage extends ConsumerStatefulWidget {
  const AiModelPage({super.key, this.model, this.client, this.image = false});

  /// 编辑哪个；null 时是添加
  final AiConfig? model;

  /// 添加的是画图模型（编辑时看 [model] 本身）
  final bool image;

  /// 测试里换成假的
  final AiClient Function(AiConfig config)? client;

  @override
  ConsumerState<AiModelPage> createState() => _AiModelPageState();
}

class _AiModelPageState extends ConsumerState<AiModelPage> {
  late AiConfig _c =
      widget.model ??
      (widget.image
          ? const AiConfig().withPreset(aiImagePresets.first)
          : const AiConfig());

  /// 画图模型：没有"获取模型列表"和"测试连接"（试一次就要画一张，按张收费）
  bool get _image => _c.isImage;
  late final _url = TextEditingController(text: _c.baseUrl);
  late final _model = TextEditingController(text: _c.model);
  late final _key = TextEditingController(text: _c.apiKey);
  bool _showKey = false;
  bool _editUrl = false;
  bool _testing = false;
  bool _fetching = false;

  /// 从服务商拿到的模型清单
  List<String>? _fetched;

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
    // 火山方舟画图：照着控制台填的模型名（Doubao-Seedream-5.5）换成 Model ID
    model: _c.preset == 'ark-image'
        ? arkModelId(_model.text)
        : _model.text.trim(),
    apiKey: _key.text.trim(),
  );

  AiClient _client(AiConfig c) => (widget.client ?? AiClient.new)(c);

  void _pick(AiPreset x) {
    if (x.id == _c.preset) return;
    setState(() {
      _c = _current.withPreset(x);
      _url.text = x.baseUrl;
      _model.text = x.model;
      _key.clear();
      _result = null;
      _fetched = null;
      _editUrl = false;
    });
  }

  void _pickModel(String m) => setState(() {
    _model.text = m;
    _result = null;
  });

  bool _saved = false;

  void _save() {
    final c = _current;
    if (c.baseUrl.isEmpty || c.model.isEmpty) {
      setState(() => _result = (false, S.aiNeedUrl));
      return;
    }
    _store(c);
    unawaited(Toaster.of(context).show(S.aiSaved));
    Navigator.of(context).pop();
  }

  /// 新加的设为默认（刚设置好的多半就是想用的）；编辑的保持原来是不是默认
  void _store(AiConfig c) {
    _saved = true;
    ref
        .read(aiSettingsProvider.notifier)
        .put(c, makeDefault: widget.model == null);
  }

  /// 改了没保存就返回：填好了能用的直接保存（Key 只存在本机，不用再问一次）；没填完的不存
  void _onPop() {
    if (_saved) return;
    final c = _current;
    final old = widget.model;
    final changed =
        old == null ||
        c.preset != old.preset ||
        c.api != old.api ||
        c.baseUrl != old.baseUrl ||
        c.model != old.model ||
        c.apiKey != old.apiKey;
    if (changed && c.ready && (old != null || c.apiKey.isNotEmpty)) _store(c);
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
      final reply = await _client(c).test();
      if (!mounted) return;
      setState(() => _result = (true, S.aiTestOk(reply.trim())));
    } catch (e) {
      if (!mounted) return;
      setState(() => _result = (false, e is AiError ? e.message : '$e'));
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _fetch() async {
    final c = _current;
    if (c.baseUrl.isEmpty) {
      setState(() => _result = (false, S.aiNeedUrl));
      return;
    }
    if (c.apiKey.isEmpty && aiPresetById(c.preset).needsKey) {
      setState(() => _result = (false, S.aiFetchNeedKey));
      return;
    }
    setState(() {
      _fetching = true;
      _result = null;
    });
    try {
      final list = await _client(c).listModels();
      if (!mounted) return;
      setState(() {
        _fetched = list;
        if (list.isEmpty) _result = (false, S.aiFetchedNone);
      });
      if (list.isNotEmpty) {
        final m = await _chooseFrom(list);
        if (m != null && mounted) _pickModel(m);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _result = (false, e is AiError ? e.message : '$e'));
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  /// 服务商的模型可能有上百个：放在一个能搜索的列表里选
  Future<String?> _chooseFrom(List<String> list) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (_) =>
            _ModelChooser(models: list, current: _model.text.trim()),
      );

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final preset = aiPresetById(_c.preset);
    final custom = preset.id == 'custom';
    final image = _image;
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
    final small = TextStyle(fontSize: 12.5, height: 1.55, color: pal.inkSoft);
    final models = <String>{
      ...preset.models,
      if (widget.model != null && widget.model!.preset == preset.id)
        widget.model!.model,
    }.where((m) => m.isNotEmpty).toList();
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _onPop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            image
                ? (widget.model == null
                      ? S.aiAddImageModel
                      : S.aiEditImageModel)
                : (widget.model == null ? S.aiAddModel : S.aiEditModel),
          ),
          actions: [TextButton(onPressed: _save, child: Text(S.aiSave))],
        ),
        body: ListView(
          padding: tabletListPadding(
            context,
            const EdgeInsets.fromLTRB(20, 4, 20, 32),
          ),
          children: [
            label(S.aiProvider),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final x in image ? aiImagePresets : aiPresets)
                  SelectPill(
                    label: x.name,
                    selected: x.id == _c.preset,
                    onTap: () => _pick(x),
                  ),
              ],
            ),
            // 接口地址：选了服务商就自动填好，收起来；"其他"才需要自己填
            if (custom) ...[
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
            if (custom || _editUrl) ...[
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: deco(S.aiBaseUrl, hint: 'https://api.xxx.com/v1'),
                onChanged: (_) => setState(() {
                  _result = null;
                  _fetched = null;
                }),
              ),
              if (custom)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(S.aiCustomUrlHint, style: small),
                ),
            ] else
              Row(
                children: [
                  Expanded(child: Text(S.aiUrlAuto(_url.text), style: small)),
                  TextButton(
                    onPressed: () => setState(() => _editUrl = true),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(S.aiUrlChange),
                  ),
                ],
              ),
            const SizedBox(height: 14),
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
            if (preset.keySite != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(S.aiKeyWhere(preset.keySite!), style: small),
              ),
            label(S.aiModel),
            if (models.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in models)
                      SelectPill(
                        label: m,
                        selected: _model.text.trim() == m,
                        onTap: () => _pickModel(m),
                      ),
                  ],
                ),
              ),
            TextField(
              controller: _model,
              autocorrect: false,
              decoration: deco(S.aiModel, hint: S.aiModelManual),
              onChanged: (_) => setState(() => _result = null),
            ),
            if (!image)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _fetching ? null : _fetch,
                  icon: const Icon(Icons.cloud_download_outlined, size: 18),
                  label: Text(
                    _fetching
                        ? S.aiFetchingModels
                        : _fetched == null || _fetched!.isEmpty
                        ? S.aiFetchModels
                        : S.aiFetchedModels(_fetched!.length),
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.only(top: image ? 8 : 0),
              child: Text(
                image ? S.aiImageModelHint : S.aiModelHint,
                style: small,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (!image) ...[
                  OutlinedButton(
                    onPressed: _testing ? null : _test,
                    child: Text(_testing ? S.aiTesting : S.aiTest),
                  ),
                  const SizedBox(width: 12),
                ],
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
          ],
        ),
      ),
    );
  }
}

/// 从服务商拿到的模型清单里选一个（可以搜索）
class _ModelChooser extends StatefulWidget {
  const _ModelChooser({required this.models, required this.current});

  final List<String> models;
  final String current;

  @override
  State<_ModelChooser> createState() => _ModelChooserState();
}

class _ModelChooserState extends State<_ModelChooser> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final mq = MediaQuery.of(context);
    final shown = [
      for (final m in widget.models)
        if (_q.isEmpty || m.toLowerCase().contains(_q.toLowerCase())) m,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SizedBox(
        height: mq.size.height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: TextField(
                autocorrect: false,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  hintText: S.aiModelSearch,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _q = v.trim()),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (_, i) => ListTile(
                  dense: true,
                  title: Text(shown[i]),
                  trailing: shown[i] == widget.current
                      ? Icon(Icons.check_rounded, color: pal.accent)
                      : null,
                  onTap: () => Navigator.pop(context, shown[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
