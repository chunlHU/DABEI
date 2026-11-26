import 'dart:math';
import 'dart:typed_data';

import 'package:dabeidushu/features/txt/codec/decoders.dart';
import 'package:dabeidushu/features/txt/codec/encoding_detector.dart';
import 'package:dabeidushu/features/txt/codec/txt_encoding.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';

const _sampleSize = 64 * 1024;

DetectedEncoding _detect(Uint8List bytes) => detectEncoding(
  Uint8List.sublistView(bytes, 0, min(bytes.length, _sampleSize)),
  complete: bytes.length <= _sampleSize,
);

int _lineEnd(Uint8List b, int from, TxtEncoding enc) {
  if (enc.unitSize == 2) {
    final le = enc == TxtEncoding.utf16le;
    for (var i = from; i + 1 < b.length; i += 2) {
      if ((le ? b[i] : b[i + 1]) == 0x0A && (le ? b[i + 1] : b[i]) == 0) {
        return i;
      }
    }
    return b.length;
  }
  final i = b.indexOf(0x0A, from);
  return i < 0 ? b.length : i;
}

void main() {
  group('编码识别：全部测试样本', () {
    for (final name in TxtFixtures.names()) {
      test(name, () {
        final bytes = TxtFixtures.bytes(name);
        final exp = TxtFixtures.expected(name);
        final detected = _detect(bytes);
        expect(detected.encoding.id, exp['detect'], reason: '$name 编码识别错误');

        // 用识别出的编码解码全文：不能有乱码替换符
        final text = decodeBytes(detected.encoding, bytes, detected.bomLength);
        expect(text.contains('�'), isFalse, reason: '$name 解码后出现替换符');

        // 每个章节偏移量处解码出来的整行，就是期望的标题
        for (final c in TxtFixtures.chapters(name)) {
          final off = c['offset'] as int;
          final line = decodeBytes(
            detected.encoding,
            bytes,
            off,
            _lineEnd(bytes, off, detected.encoding),
          );
          expect(line.trim(), c['title'], reason: '$name 第 ${c['line']} 行');
        }
      });
    }
  });

  test('GB18030 四字节字符（扩展 A 区、表情）能正确解码', () {
    final text = decodeBytes(
      TxtEncoding.gb18030,
      TxtFixtures.bytes('gb18030_ext_chars'),
    );
    for (final ch in ['䶮', '㐀', '䴓', '€', '😀']) {
      expect(text.contains(ch), isTrue, reason: '缺少 $ch');
    }
  });

  test('UTF-8 样本在字符中间截断时：允许末尾半个字符', () {
    final b = TxtFixtures.bytes('utf8_boundary_64k');
    final head = Uint8List.sublistView(b, 0, _sampleSize);
    expect(isValidUtf8(head, allowTruncatedTail: true), isTrue);
    expect(isValidUtf8(head), isFalse);
  });

  test('UTF-8 校验拒绝超长编码和代理区', () {
    expect(isValidUtf8(Uint8List.fromList([0xC0, 0xAF])), isFalse);
    expect(isValidUtf8(Uint8List.fromList([0xED, 0xA0, 0x80])), isFalse);
    expect(isValidUtf8(Uint8List.fromList([0xE4, 0xB8, 0xAD])), isTrue); // 中
  });

  test('GB18030 解码：0x80 为欧元符号，残缺字节替换为 U+FFFD', () {
    expect(decodeBytes(TxtEncoding.gb18030, Uint8List.fromList([0x80])), '€');
    expect(
      decodeBytes(TxtEncoding.gb18030, Uint8List.fromList([0xD6, 0xD0, 0xB9])),
      '中�',
    );
    // 4 字节：0x81308130 = U+0080；0x90308130 = U+10000
    expect(
      decodeBytes(
        TxtEncoding.gb18030,
        Uint8List.fromList([0x81, 0x30, 0x81, 0x30]),
      ).codeUnitAt(0),
      0x80,
    );
    expect(
      decodeBytes(
        TxtEncoding.gb18030,
        Uint8List.fromList([0x90, 0x30, 0x81, 0x30]),
      ).runes.first,
      0x10000,
    );
  });

  test('UTF-8 坏字节替换为 U+FFFD，不抛异常', () {
    expect(
      decodeBytes(
        TxtEncoding.utf8,
        Uint8List.fromList([0x61, 0xE4, 0xB8, 0x62]),
      ),
      'a\uFFFDb',
    );
  });

  test('Big5 解码', () {
    // 「中文」= A4A4 A4E5
    expect(
      decodeBytes(
        TxtEncoding.big5,
        Uint8List.fromList([0xA4, 0xA4, 0xA4, 0xE5]),
      ),
      '中文',
    );
  });
}
