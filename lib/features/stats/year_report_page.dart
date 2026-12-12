import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/providers.dart';
import '../../platform/share_channel.dart';
import '../bookshelf/book_covers.dart';
import 'paper_books.dart';
import 'reading_stats.dart';
import 'year_report.dart';
import 'year_report_styles.dart';

/// 年度阅读报告：选年份、选样式（深色书墙 / 浅色月历书架），预览，存进相册或分享出去。
/// 图是在手机上画的（1080 像素宽的 PNG），不上传。
class YearReportPage extends ConsumerStatefulWidget {
  const YearReportPage({super.key});

  @override
  ConsumerState<YearReportPage> createState() => _YearReportPageState();
}

class _YearReportPageState extends ConsumerState<YearReportPage> {
  final _key = GlobalKey();
  var _style = ReportStyle.wall;
  int? _year;
  var _busy = false;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final sessions = ref.watch(readingSessionsProvider).value ?? const [];
    final shelf = ref.watch(shelfProvider).value ?? const [];
    final paper = ref.watch(paperBooksProvider).value ?? const [];
    final years = reportYears(
      sessions: sessions,
      shelf: shelf,
      paper: paper,
      now: DateTime.now(),
    );
    final year = years.contains(_year) ? _year! : years.first;
    final report = YearReport.of(
      year,
      sessions: sessions,
      shelf: shelf,
      paper: paper,
    );
    return Scaffold(
      appBar: AppBar(title: Text(S.reportTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                for (final st in ReportStyle.values) ...[
                  ChoiceChip(
                    label: Text(S.reportStyleNames[st.index]),
                    selected: st == _style,
                    onSelected: (_) => setState(() => _style = st),
                  ),
                  const SizedBox(width: 8),
                ],
                const Spacer(),
                if (years.length > 1)
                  DropdownButton<int>(
                    value: year,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final y in years)
                        DropdownMenuItem(
                          value: y,
                          child: Text(S.reportYear(y)),
                        ),
                    ],
                    onChanged: (y) => setState(() => _year = y),
                  )
                else
                  Text(
                    S.reportYear(year),
                    style: TextStyle(fontSize: 14, color: pal.inkSoft),
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: Center(
                child: FittedBox(
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x26000000),
                          blurRadius: 18,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: RepaintBoundary(
                      key: _key,
                      // 报告的字号、颜色都是写死的：不跟着手机的字体大小、深浅模式变，存出来的图每次都一样
                      child: MediaQuery.withNoTextScaling(
                        child: switch (_style) {
                          ReportStyle.wall => ReportWall(report: report),
                          ReportStyle.calendar => ReportCalendar(
                            report: report,
                          ),
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => unawaited(_save(report, share: false)),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: Text(S.reportSave),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => unawaited(_save(report, share: true)),
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: Text(S.reportShare),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 封面图片、印章都解码好了再画，免得存下来的图上缺了封面
  Future<void> _precache(YearReport r) async {
    final paths = ref.read(appPathsProvider);
    final choices = ref.read(coverChoicesProvider);
    final files = <String>{
      for (final b in r.finished)
        if (b.item case final item?)
          ?resolveCover(item, choice: choices[item.book.id], paths: paths).file,
    };
    await precacheImage(reportSeal, context);
    for (final f in files) {
      if (!mounted) return;
      if (File(f).existsSync()) {
        await precacheImage(FileImage(File(f)), context);
      }
    }
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<File> _render(YearReport r) async {
    final boundary =
        _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 1080 / reportWidth);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    final file = File(
      p.join(
        Directory.systemTemp.path,
        '${S.reportFileName(r.year)}-${DateTime.now().millisecondsSinceEpoch}.png',
      ),
    );
    await file.writeAsBytes(data!.buffer.asUint8List());
    return file;
  }

  Future<void> _save(YearReport r, {required bool share}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final toast = Toaster.of(context);
    File? file;
    try {
      await _precache(r);
      if (!mounted) return;
      file = await _render(r);
      final ios = SharePlatform.shareSheetOnly;
      if (ios && share) {
        // iOS：分享直接弹分享面板（面板里也有"存储图像"）
        await SharePlatform.share(
          file.path,
          mime: 'image/png',
          title: S.reportShare,
        );
        return;
      }
      final String? uri;
      try {
        uri = await SharePlatform.save(
          file.path,
          p.basename(file.path),
          mime: 'image/png',
          image: true,
        );
      } on PlatformException {
        // iOS：没有允许添加照片
        unawaited(toast.show(S.cardPhotosDenied));
        return;
      }
      if (uri == null) {
        unawaited(toast.show(ios ? S.cardSaveFailed : S.shareUnsupported));
        return;
      }
      if (share) {
        await SharePlatform.share(uri, mime: 'image/png', title: S.reportShare);
      } else {
        unawaited(toast.show(ios ? S.cardSavedPhotos : S.reportSaved));
      }
    } finally {
      // 存进相册、"下载"的是另一份；这里的临时图用完删掉（iOS 分享面板关掉后才走到这里）
      if (file != null) {
        unawaited(file.delete().then((_) {}, onError: (_) {}));
      }
      if (mounted) setState(() => _busy = false);
    }
  }
}
