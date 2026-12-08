import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import 'paper_meta.dart';

/// 打开一本书的文献信息页。[fromPdf] 不为 null 时有"从 PDF 读取"（读 PDF 自带的文档信息和第一页的 DOI）
Future<void> showPaperMetaPage(
  BuildContext context,
  Book book, {
  Future<PaperMeta> Function()? fromPdf,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => PaperMetaPage(book: book, fromPdf: fromPdf),
  ),
);

/// 文献信息：导出笔记到 Obsidian 时写进属性（标题、作者、年份、期刊、DOI、citekey……）。
/// 可以粘贴一段 BibTeX / RIS 一次填好，也可以一项一项填。
class PaperMetaPage extends ConsumerStatefulWidget {
  const PaperMetaPage({super.key, required this.book, this.fromPdf});

  final Book book;
  final Future<PaperMeta> Function()? fromPdf;

  @override
  ConsumerState<PaperMetaPage> createState() => _PaperMetaPageState();
}

class _PaperMetaPageState extends ConsumerState<PaperMetaPage> {
  late final PaperMeta _initial =
      PaperMeta.decode(widget.book.paperMeta) ?? const PaperMeta();

  late final _title = TextEditingController(text: _initial.title ?? '');
  late final _authors = TextEditingController(
    text: _initial.authors.join('\n'),
  );
  late final _year = TextEditingController(text: _initial.year ?? '');
  late final _journal = TextEditingController(text: _initial.journal ?? '');
  late final _volume = TextEditingController(text: _initial.volume ?? '');
  late final _issue = TextEditingController(text: _initial.issue ?? '');
  late final _pages = TextEditingController(text: _initial.pages ?? '');
  late final _publisher = TextEditingController(text: _initial.publisher ?? '');
  late final _doi = TextEditingController(text: _initial.doi ?? '');
  late final _url = TextEditingController(text: _initial.url ?? '');
  late final _citekey = TextEditingController(text: _initial.citekey ?? '');
  late String? _type = _initial.type;
  bool _reading = false;

  List<TextEditingController> get _all => [
    _title,
    _authors,
    _year,
    _journal,
    _volume,
    _issue,
    _pages,
    _publisher,
    _doi,
    _url,
    _citekey,
  ];

  @override
  void initState() {
    super.initState();
    for (final c in _all) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  PaperMeta get _current => PaperMeta(
    title: _title.text.trim(),
    authors: _authors.text
        .split(RegExp(r'[\n;；]'))
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList(),
    year: _year.text.trim(),
    journal: _journal.text.trim(),
    volume: _volume.text.trim(),
    issue: _issue.text.trim(),
    pages: _pages.text.trim(),
    publisher: _publisher.text.trim(),
    doi: _doi.text.trim(),
    url: _url.text.trim(),
    citekey: _citekey.text.trim(),
    type: _type,
  );

  /// 填进输入框。[overwrite] 为 false 时只补空着的
  void _fill(PaperMeta m, {required bool overwrite}) {
    void set(TextEditingController c, String? v) {
      if (v == null || v.trim().isEmpty) return;
      if (!overwrite && c.text.trim().isNotEmpty) return;
      c.text = v.trim();
    }

    set(_title, m.title);
    set(_authors, m.authors.join('\n'));
    set(_year, m.year);
    set(_journal, m.journal);
    set(_volume, m.volume);
    set(_issue, m.issue);
    set(_pages, m.pages);
    set(_publisher, m.publisher);
    set(_doi, m.doi);
    set(_url, m.url);
    set(_citekey, m.citekey);
    if (m.type != null && (overwrite || _type == null)) _type = m.type;
    setState(() {});
  }

  Future<void> _paste() async {
    final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    final ctl = TextEditingController(
      text: PaperMeta.parse(clip) == null ? '' : clip.trim(),
    );
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.citePasteTitle),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: ctl,
            autofocus: true,
            minLines: 6,
            maxLines: 12,
            style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
            decoration: InputDecoration(
              hintText: S.citePasteHint,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctl.text),
            child: Text(S.citePasteOk),
          ),
        ],
      ),
    );
    ctl.dispose();
    if (text == null || !mounted) return;
    final m = PaperMeta.parse(text);
    if (m == null) {
      unawaited(showToast(context, S.citePasteBad));
      return;
    }
    _fill(m, overwrite: true);
    unawaited(showToast(context, S.citeFilled));
  }

  Future<void> _readPdf() async {
    final read = widget.fromPdf;
    if (read == null) return;
    setState(() => _reading = true);
    PaperMeta? m;
    try {
      m = await read();
    } catch (_) {
      m = null;
    }
    if (!mounted) return;
    setState(() => _reading = false);
    if (m == null || m.isEmpty) {
      unawaited(showToast(context, S.citePdfEmpty));
      return;
    }
    // PDF 里读出来的常常不准：只补空着的
    _fill(m, overwrite: false);
    unawaited(showToast(context, S.citePdfFilled));
  }

  Future<void> _save() async {
    await ref
        .read(bookRepositoryProvider)
        .setPaperMeta(widget.book.id, _current.encode());
    if (!mounted) return;
    unawaited(showToast(context, S.citeSaved));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    InputDecoration deco(String label, {String? hint}) => InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      border: const OutlineInputBorder(),
    );
    Widget field(
      TextEditingController c,
      String label, {
      String? hint,
      int maxLines = 1,
      TextInputType? keyboard,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        minLines: 1,
        maxLines: maxLines,
        keyboardType: keyboard,
        decoration: deco(label, hint: hint),
      ),
    );
    final suggested = _current.suggestedCitekey;
    return Scaffold(
      appBar: AppBar(
        title: Text(S.citeTitle),
        actions: [TextButton(onPressed: _save, child: Text(S.aiSave))],
      ),
      body: ListView(
        padding: tabletListPadding(
          context,
          const EdgeInsets.fromLTRB(20, 8, 20, 32),
        ),
        children: [
          Text(
            S.citeIntro,
            style: TextStyle(fontSize: 12.5, height: 1.55, color: p.inkSoft),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              OutlinedButton.icon(
                onPressed: _paste,
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                label: Text(S.citePaste),
              ),
              if (widget.fromPdf != null)
                OutlinedButton.icon(
                  onPressed: _reading ? null : _readPdf,
                  icon: _reading
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: Text(S.citeFromPdf),
                ),
            ],
          ),
          const SizedBox(height: 16),
          field(_title, S.citeFieldTitle, maxLines: 3),
          field(
            _authors,
            S.citeFieldAuthors,
            hint: S.citeFieldAuthorsHint,
            maxLines: 6,
          ),
          Row(
            children: [
              Expanded(
                child: field(
                  _year,
                  S.citeFieldYear,
                  keyboard: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(flex: 2, child: field(_pages, S.citeFieldPages)),
            ],
          ),
          field(_journal, S.citeFieldJournal, maxLines: 2),
          Row(
            children: [
              Expanded(child: field(_volume, S.citeFieldVolume)),
              const SizedBox(width: 10),
              Expanded(child: field(_issue, S.citeFieldIssue)),
            ],
          ),
          field(_publisher, S.citeFieldPublisher),
          field(_doi, 'DOI', hint: '10.xxxx/xxxxx'),
          field(_url, S.citeFieldUrl, keyboard: TextInputType.url),
          field(
            _citekey,
            'citekey',
            hint: suggested == null ? null : S.citeCitekeyAuto(suggested),
          ),
        ],
      ),
    );
  }
}
