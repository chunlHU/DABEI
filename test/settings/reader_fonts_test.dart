import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dabeidushu/features/settings/font_file.dart';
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

  test('字体清单：十几种免费字体，编号、名字不重复，大小、校验码、名字小图都有，按分类排好', () {
    expect(readerFonts.length, greaterThanOrEqualTo(19));
    expect(readerFonts.map((f) => f.id).toSet(), hasLength(readerFonts.length));
    expect(
      readerFonts.map((f) => f.name).toSet(),
      hasLength(readerFonts.length),
    );
    for (final f in readerFonts) {
      expect(f.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(f.bytes, greaterThan(1000000));
      expect(f.urls.first, startsWith('https://registry.npmmirror.com/'));
      // 中文文件名要转义
      expect(f.urls.every((u) => Uri.parse(u).toString() == u), isTrue);
      expect(['OFL', 'IPA', 'PD', 'Free'], contains(f.license));
      expect(f.user, isFalse);
      expect(
        File('assets/fonts/names/${f.id}.png').existsSync(),
        isTrue,
        reason: '${f.name} 缺名字小图（tools/fonts/make_name_images.py）',
      );
    }
    expect(
      readerFontOf('huiwenfang')!.urls.first,
      endsWith('/files/%E6%B1%87%E6%96%87%E4%BB%BF%E5%AE%8B.ttf'),
    );
    // 分类不交叉：宋、楷、黑、其他依次排（"我的"是用户自己添加的）
    final groups = readerFonts.map((f) => f.group.index).toList();
    expect(groups, [...groups]..sort());
    for (final g in FontGroup.values) {
      if (g == FontGroup.mine) continue;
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

  group('自己添加字体', () {
    tearDown(() => userFonts = const []);

    String copyInter() {
      final path = '${dir.path}/picked.tmp';
      File('assets/fonts/Inter-Latin.ttf').copySync(path);
      return path;
    }

    test('读出字体名，复制进来，加载后能选；重启后还在；删掉就没了', () async {
      final loaded = <(String, int)>[];
      final s = store(loaded: loaded);
      final f = await s.addUserFont(copyInter(), fallbackName: 'x.ttf');
      expect(f.user, isTrue);
      expect(f.name, 'Inter');
      expect(f.group, FontGroup.mine);
      expect(f.file, startsWith('user/'));
      expect(f.file, endsWith('.ttf'));
      expect(s.isReady(f), isTrue);
      expect(loaded.single.$1, f.family);
      expect(readerFontOf(f.id)?.name, 'Inter');
      expect(allFonts.last.id, f.id);

      // 同一个文件再加一次：还是那个
      final again = await s.addUserFont(copyInter());
      expect(again.id, f.id);
      expect(userFonts, hasLength(1));

      // 新的 FontStore（重启）从 fonts.json 读回来
      userFonts = const [];
      store();
      expect(readerFontOf(f.id)?.name, 'Inter');

      await s.remove(f);
      expect(readerFontOf(f.id), isNull);
      expect(File(s.fileOf(f)).existsSync(), isFalse);
      userFonts = const [];
      store();
      expect(userFonts, isEmpty);
    });

    test('不是字体、加载不进来：不添加', () async {
      final s = store();
      final txt = File('${dir.path}/a.ttf')..writeAsStringSync('不是字体' * 10);
      await expectLater(
        s.addUserFont(txt.path),
        throwsA(isA<FontFileError>().having((e) => e.tooLarge, '太大', false)),
      );
      final bad = FontStore(
        dir.path,
        loader: (_, _) async => throw Exception('坏了'),
      );
      await expectLater(
        bad.addUserFont(copyInter()),
        throwsA(isA<FontFileError>()),
      );
      expect(userFonts, isEmpty);
      expect(
        Directory('${dir.path}/user')
            .listSync()
            .whereType<File>()
            .where((f) => !f.path.endsWith('.json')),
        isEmpty,
      );
    });

    test('文件头和名字', () {
      final inter = File('assets/fonts/Inter-Latin.ttf').readAsBytesSync();
      final info = FontFileInfo.parse(inter)!;
      expect(info.extension, '.ttf');
      expect(info.name, 'Inter');
      final otto = Uint8List.fromList([
        0x4F,
        0x54,
        0x54,
        0x4F,
        ...List.filled(20, 0),
      ]);
      expect(FontFileInfo.parse(otto)?.extension, '.otf');
      expect(FontFileInfo.parse(otto)?.name, isNull);
      expect(
        FontFileInfo.parse(Uint8List.fromList(List.filled(40, 7))),
        isNull,
      );
      expect(FontFileInfo.parse(Uint8List(3)), isNull);
    });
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
