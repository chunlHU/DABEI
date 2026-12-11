import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/app_info.dart';
import 'app/app_restart.dart';
import 'app/first_frame_gate.dart';
import 'app/strings.dart';
import 'data/app_paths.dart';
import 'data/update_guard.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 打包的 Inter 字体的许可证（SIL OFL 1.1），在"开源许可"里列出
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Inter',
    ], await rootBundle.loadString('assets/fonts/Inter-OFL.txt'));
  });
  // PDF 渲染用的 PDFium 是编译好的原生库（不是 Dart 包），它和它带的库的许可证单独列出
  LicenseRegistry.addLicense(_pdfiumLicenses);
  // 注意：用户同意隐私政策之前，不得在这里初始化任何会采集数据的 SDK。
  final String base;
  try {
    base = (await getApplicationSupportDirectory()).path;
  } catch (_) {
    // 极少见：系统给不出 App 私有目录（存储故障）。不白屏，给一句能看懂的话
    runApp(const _StartupError());
    return;
  }
  // 上次备份 / 恢复到一半 App 被关掉时留下的暂存文件夹：删掉（现在的数据没动过）
  _cleanUp(base);
  // 新版本第一次启动：打开数据库（可能升级表结构）之前先复制一份
  UpdateGuard.run(base, appBuild);
  // 颜色模式、界面语言读出来再画第一帧（不先白一下再变黑）
  FirstFrameGate.hold(waitFor: 2);
  runApp(
    // 从备份恢复后整个 App 重新来过（重新打开数据库）
    AppRestart(
      builder: (key) => ProviderScope(
        key: key,
        overrides: [appPathsProvider.overrideWithValue(AppPaths(base))],
        child: const DabeiApp(),
      ),
    ),
  );
}

void _cleanUp(String base) {
  for (final name in ['.restore', '.backup']) {
    try {
      final d = Directory(p.join(base, name));
      if (d.existsSync()) d.deleteSync(recursive: true);
    } on FileSystemException {
      // 删不掉下次再删
    }
  }
}

/// 启动失败时的兜底页：没有主题、没有路由，只显示一句提示
class _StartupError extends StatelessWidget {
  const _StartupError();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFFF7F5F0),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              S.startupStorageError,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, color: Color(0xFF333333)),
            ),
          ),
        ),
      ),
    );
  }
}

/// PDFium 及其自带的第三方库的许可证（assets/licenses/pdfium/，文件名就是库名）
/// 读一份许可证文本。上游的许可证文件偶尔不是 UTF-8（FreeType 的是 Latin-1 的 ©），
/// 按 UTF-8 严格解码会抛异常，整个许可页只剩一行报错：认不出的字节换成替换字符，内容照常显示。
Future<String> loadLicenseText(String path) async {
  final data = await rootBundle.load(path);
  return utf8.decode(Uint8List.sublistView(data), allowMalformed: true);
}

Stream<LicenseEntry> _pdfiumLicenses() async* {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final files = manifest.listAssets().where(
    (a) => a.startsWith('assets/licenses/pdfium/'),
  );
  for (final path in files) {
    final name = path.split('/').last.split('.').first;
    final package = switch (name) {
      'pdfium' => 'PDFium',
      'pdfium-binaries' => 'PDFium（pdfium-binaries 构建）',
      _ => 'PDFium · $name',
    };
    yield LicenseEntryWithLineBreaks([package], await loadLicenseText(path));
  }
}
