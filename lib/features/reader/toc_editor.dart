import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../bookshelf/shelf_sheets.dart' show askName;
import 'reader_chrome.dart';

/// 目录里一项改过以后的样子：显示的标题、层级（1 起）、藏不藏。
@immutable
class TocEditRow {
  const TocEditRow(this.title, this.level, {this.hidden = false});

  final String title;
  final int level;
  final bool hidden;

  TocEditRow copyWith({String? title, int? level, bool? hidden}) => TocEditRow(
    title ?? this.title,
    level ?? this.level,
    hidden: hidden ?? this.hidden,
  );

  @override
  bool operator ==(Object other) =>
      other is TocEditRow &&
      other.title == title &&
      other.level == level &&
      other.hidden == hidden;

  @override
  int get hashCode => Object.hash(title, level, hidden);
}

/// 用户手动改过的目录（只存本机设置，不同步）：书自带目录的每一项各对应一行，顺序和跳转位置不变。
///
/// 存的时候带上原目录标题的指纹：书换了文件、目录变了（项数或标题对不上）时不再套用，
/// 免得把改过的名字安到别的章上。
class TocEdit {
  const TocEdit(this.rows);

  final List<TocEditRow> rows;

  /// 本地设置的键
  static String keyOf(String bookId) => 'toc.edit.$bookId';

  static const _maxLevel = 6;

  /// 层级的上限（再深的目录也够用，编辑页里也不让再往下）
  static int get maxLevel => _maxLevel;

  String encode(List<String> sourceTitles) => jsonEncode({
    'v': 1,
    'sig': signature(sourceTitles),
    'rows': [
      for (final r in rows) [r.title, r.level, if (r.hidden) 1],
    ],
  });

  /// 读出来；格式不对、或者和现在的目录对不上时返回 null
  static TocEdit? decode(String? raw, List<String> sourceTitles) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['v'] != 1 || j['sig'] != signature(sourceTitles)) {
        return null;
      }
      final list = j['rows'];
      if (list is! List || list.length != sourceTitles.length) return null;
      return TocEdit([
        for (final r in list)
          if (r case [final String t, final int l, ...])
            TocEditRow(t, l.clamp(1, _maxLevel), hidden: r.length > 2)
          else
            throw const FormatException('bad row'),
      ]);
    } on FormatException {
      return null;
    }
  }

  /// 原目录标题的指纹（FNV-1a 32 位；只用来判断目录变没变，不是安全用途）
  static String signature(List<String> titles) {
    var h = 0x811c9dc5;
    void add(int c) {
      h ^= c;
      h = (h * 0x01000193) & 0xffffffff;
    }

    for (final t in titles) {
      for (final c in t.codeUnits) {
        add(c);
      }
      add(0x0a);
    }
    return '${titles.length}-${h.toRadixString(16)}';
  }
}

/// 目录编辑：在目录面板里原地换成这一页（同样高）。改名、调层级、隐藏 / 显示；"恢复原始"回到自动整理的样子。
/// 和目录列表一样画分级的竖线、小圆点，顶上也能"显示到第几级"。
/// 不能增删、挪动条目，跳转位置不变。点"保存"才算数。
class TocEditor extends StatefulWidget {
  const TocEditor({
    super.key,
    required this.rows,
    required this.original,
    required this.onSave,
    required this.onCancel,
  });

  /// 现在显示的样子（改过的，或者自动整理的）
  final List<TocEditRow> rows;

  /// 自动整理的样子（"恢复原始"）
  final List<TocEditRow> original;

  final void Function(List<TocEditRow> rows) onSave;
  final VoidCallback onCancel;

  @override
  State<TocEditor> createState() => _TocEditorState();
}

class _TocEditorState extends State<TocEditor> {
  late List<TocEditRow> _rows = List.of(widget.rows);

  /// "显示到第几级"（null：全部展开）。层级改了以后按新的层级重新折
  int? _shown;

  static const _itemExtent = 46.0;

  bool get _dirty => !_same(_rows, widget.rows);

  static bool _same(List<TocEditRow> a, List<TocEditRow> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _set(int i, TocEditRow r) => setState(() => _rows[i] = r);

  Future<void> _rename(int i) async {
    final t = await askName(
      context,
      S.tocEditRename,
      initial: _rows[i].title,
      hint: '',
      maxLength: 120,
    );
    if (t == null || !mounted) return;
    _set(i, _rows[i].copyWith(title: t));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // 和目录列表一样的分级、竖线和小圆点；藏起来的项也在里面（灰着、划掉），方便再显示出来
    final tree = TocTree([for (final r in _rows) r.level]);
    final collapsed = _shown == null ? <int>{} : tree.collapsedAt(_shown!);
    final visible = tree.visible(collapsed);
    final guides = tree.guides(visible);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  S.tocEdit,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton(
                onPressed: _same(_rows, widget.original)
                    ? null
                    : () => setState(() => _rows = List.of(widget.original)),
                child: Text(S.tocEditRestore),
              ),
              TextButton(onPressed: widget.onCancel, child: Text(S.cancel)),
              FilledButton.tonal(
                onPressed: _dirty ? () => widget.onSave(List.of(_rows)) : null,
                child: Text(S.tocEditSave),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Text(
            S.tocEditHint,
            style: TextStyle(fontSize: 12, color: p.inkSoft),
          ),
        ),
        if (tree.depths > 1)
          TocLevelChips(
            depths: tree.depths,
            selected: (n) => _shown == n,
            onSelected: (n) => setState(() => _shown = n),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: visible.length,
            itemExtent: _itemExtent,
            itemBuilder: (context, k) {
              final i = visible[k];
              final r = _rows[i];
              final depth = tree.depth[i];
              return CustomPaint(
                painter: TocGuides(
                  dotX: tocDotX(depth),
                  lineXs: {
                    for (final e in guides[k].entries) tocDotX(e.key): e.value,
                  },
                  down: tree.hasChildren[i] && !collapsed.contains(i),
                  dot: r.hidden ? p.hairline : p.inkSoft,
                  line: p.hairline,
                ),
                child: Padding(
                  padding: EdgeInsets.only(left: tocDotX(depth) + 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => _rename(i),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              r.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                color: r.hidden ? p.inkFaint : p.ink,
                                decoration: r.hidden
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: S.tocEditLevelUp,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.chevron_left_rounded),
                        onPressed: r.level <= 1
                            ? null
                            : () => _set(i, r.copyWith(level: r.level - 1)),
                      ),
                      IconButton(
                        tooltip: S.tocEditLevelDown,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.chevron_right_rounded),
                        onPressed: r.level >= TocEdit.maxLevel
                            ? null
                            : () => _set(i, r.copyWith(level: r.level + 1)),
                      ),
                      IconButton(
                        tooltip: r.hidden ? S.tocEditShow : S.tocEditHide,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          r.hidden
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 20,
                          color: r.hidden ? p.inkFaint : p.inkSoft,
                        ),
                        onPressed: () => _set(i, r.copyWith(hidden: !r.hidden)),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
