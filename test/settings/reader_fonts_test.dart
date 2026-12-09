import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dabeidushu/features/settings/reader_fonts.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter/services.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late HttpServer server;
  final body = List<int>.generate(50000, (i) => i % 251);
  final hits = <String>[];

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dabei_fonts_');
    hits.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      hits.add(req.uri.path);
      if (req.uri.path.startsWith('/down')) {
        req.response.statusCode = 503;
      } else {
        req.response.add(body);
      }
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  ReaderFont font({String? sha}) => ReaderFont(
    id: 'kai',
    name: '测试楷体',
    short: '楷体',
    package: 'x',
    version: '1',
    file: 'Test-Regular.ttf',
    bytes: body.length,
    sha256: sha ?? sha256.convert(body).toString(),
    style: '测试',
    group: FontGroup.kai,
  );

  FontStore store({List<String>? urls, List<(String, int)>? loaded}) =>
      FontStore(
        dir.path,
        urlsOf: (_) => urls ?? ['http://127.0.0.1:${server.port}/font.ttf'],
        loader: (family, Uint8List bytes) async =>
            loaded?.add((family, bytes.length)),
      );

  test('下载、核对、加载；第一个地址不通就换下一个', () async {
    final loaded = <(String, int)>[];
    final s = store(
      urls: [
        'http://127.0.0.1:${server.port}/down/font.ttf',
        'http://127.0.0.1:${server.port}/font.ttf',
      ],
      loaded: loaded,
    );
    final f = font();
    expect(s.status(f).stage, FontStage.absent);
    expect(await s.ensureLoaded(f), isFalse, reason: '没下载不能加载');
    expect(await s.install(f), isTrue);
    expect(hits, ['/down/font.ttf', '/font.ttf']);
    expect(s.isReady(f), isTrue);
    expect(s.status(f).stage, FontStage.ready);
    expect(File(s.fileOf(f)).lengthSync(), body.length);

    expect(await s.ensureLoaded(f), isTrue);
    expect(await s.ensureLoaded(f), isTrue);
    expect(loaded, [('dabei_kai', body.length)], reason: '只加载一次');
    expect(s.isLoaded(f), isTrue);
  });

  test('校验码不对：不留文件，显示失败原因', () async {
    final s = store();
    final f = font(sha: 'deadbeef');
    expect(await s.install(f), isFalse);
    expect(s.isReady(f), isFalse);
    expect(s.status(f).stage, FontStage.failed);
    expect(s.status(f).error, contains('不完整'));
    expect(dir.listSync(), isEmpty);
  });

  test('都连不上：失败，可以重试', () async {
    final s = store(urls: ['http://127.0.0.1:${server.port}/down/a.ttf']);
    expect(await s.install(font()), isFalse);
    expect(s.status(font()).stage, FontStage.failed);
  });

  test('删除', () async {
    final s = store();
    final f = font();
    await s.install(f);
    await s.remove(f);
    expect(s.isReady(f), isFalse);
    expect(s.status(f).stage, FontStage.absent);
  });

  test('字体清单：十几种开源字体，编号、短名不重复，大小和校验码都有，按分类排好', () {
    expect(readerFonts.length, greaterThanOrEqualTo(12));
    expect(readerFonts.map((f) => f.id).toSet(), hasLength(readerFonts.length));
    expect(
      readerFonts.map((f) => f.short).toSet(),
      hasLength(readerFonts.length),
    );
    for (final f in readerFonts) {
      expect(f.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(f.bytes, greaterThan(1000000));
      expect(f.urls.first, startsWith('https://registry.npmmirror.com/'));
      expect(['OFL', 'IPA'], contains(f.license));
    }
    // 分类不交叉：宋、楷、黑、其他依次排
    final groups = readerFonts.map((f) => f.group.index).toList();
    expect(groups, [...groups]..sort());
    for (final g in FontGroup.values) {
      expect(readerFonts.where((f) => f.group == g), isNotEmpty);
    }
    // 老版本存的三种编号还认得
    for (final id in ['song', 'kai', 'fang']) {
      expect(readerFontOf(id), isNotNull);
    }
    expect(readerFontOf('song')?.name, '思源宋体');
    expect(readerFontOf(null), isNull);
    expect(readerFontOf('nope'), isNull);
  });

  group('阅读设置：字体和间距档', () {
    test('字体存取', () {
      const s = ReaderSettings(fontId: 'kai');
      final back = ReaderSettings.fromJson(s.toJson());
      expect(back.fontId, 'kai');
      expect(back.copyWith(clearFont: true).fontId, isNull);
      expect(const ReaderSettings().fontId, isNull);
    });

    test('字体加载好了才用在排版里', () {
      const s = ReaderSettings(fontId: 'kai');
      expect(s.typography(Brightness.light).fontFamily, isNull);
      expect(
        s.typography(Brightness.light, fontFamily: 'dabei_kai').fontFamily,
        'dabei_kai',
      );
    });

    test('三档间距', () {
      expect(const ReaderSettings().spacingPreset, 1, reason: '默认是标准');
      for (var i = 0; i < 3; i++) {
        final (l, p) = ReaderSettings.spacingPresets[i];
        expect(
          const ReaderSettings()
              .copyWith(lineHeight: l, paragraphSpacing: p)
              .spacingPreset,
          i,
        );
      }
      expect(
        const ReaderSettings().copyWith(lineHeight: 2.4).spacingPreset,
        isNull,
        reason: '细调过的不属于任何一档',
      );
    });
  });
}
