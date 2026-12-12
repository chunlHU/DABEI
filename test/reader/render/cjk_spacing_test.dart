import 'package:dabeidushu/features/reader/reader_host.dart' show isLatinTitle;
import 'package:dabeidushu/features/reader/render/cjk_spacing.dart';
import 'package:flutter_test/flutter_test.dart';

/// 系统字体里的西文窄引号：0.3 个字宽；省略号 0.8 个字宽
double _narrow(int c) => switch (c) {
  0x2026 => 16,
  0x2014 => 20,
  _ => 6,
};

({Map<int, double> after, double indentExtra}) _run(
  String text, {
  double Function(int)? widthOf,
}) => cjkSpacing(text, em: 20, widthOf: widthOf ?? _narrow);

void main() {
  test('中西文间距：汉字和字母、数字之间留 1/4 字，留在前一个字后面；已经有空格、标点的不加', () {
    final s = _run('共3章，用Flutter写。第 1 段');
    expect(s.after, {0: 5.0, 1: 5.0, 4: 5.0, 11: 5.0});
    expect(_run('第一章：Hello').after, isEmpty, reason: '中间是全角冒号');
  });

  test('引号补成全角：前引号补在前一个字后面，后引号补在自己后面', () {
    // 他说“好的”然后
    final s = _run('他说“好的”然后');
    expect(s.after[1], 14, reason: '“前面补 20 - 6');
    expect(s.after[5], 14, reason: '”后面补');
    expect(s.after.length, 2);
  });

  test('标点挤压：全角标点挨着引号时不补（标点自带半个字的空白）', () {
    expect(_run('他说：“好的。”然后').after, isEmpty);
    expect(_run('“好的”，他说').after, isEmpty, reason: '后引号紧跟逗号');
    expect(_run('真的！”他说').after, isEmpty);
  });

  test('段首的前引号：补在首行缩进上', () {
    final s = _run('“好的。”');
    expect(s.indentExtra, 14);
    expect(s.after, isEmpty);
  });

  test('英文里的引号、撇号不动；字体本来就是全角引号时不补', () {
    expect(_run('He said "OK", don’t worry').after, isEmpty);
    expect(_run('他说“好”', widthOf: (_) => 20).after, isEmpty);
  });

  test('省略号补足一个字宽；破折号够宽不补', () {
    final s = _run('他……走了——吧');
    expect(s.after, {1: 4.0, 2: 4.0});
  });

  test('英文书（书名里没有汉字、假名、韩文）才用 Inter，中文书仍用系统字体', () {
    expect(isLatinTitle('Pride and Prejudice'), isTrue);
    expect(isLatinTitle('1984'), isTrue);
    expect(isLatinTitle('Les Misérables'), isTrue);
    expect(isLatinTitle('星海'), isFalse);
    expect(isLatinTitle('Harry Potter 中文版'), isFalse);
    expect(isLatinTitle('ノルウェイの森'), isFalse);
    expect(isLatinTitle('채식주의자'), isFalse);
  });

  group('英文部分（英文字体、英文字号）', () {
    String marks(String text) {
      final m = latinMask(text);
      if (m == null) return '';
      return [for (final on in m) on ? 'x' : '.'].join();
    }

    test('没有字母和数字的段落不用分开排', () {
      expect(latinMask('他说：“好的。”'), isNull);
      expect(latinMask(''), isNull);
    });

    test('字母、数字是英文；汉字、全角标点不是', () {
      expect(marks('共3章'), '.x.');
      expect(marks('用Flutter写。'), '.xxxxxxx..');
    });

    test('空格、半角标点挨着英文时算英文，夹在汉字中间的不算', () {
      expect(marks('Hello, world.'), 'xxxxxxxxxxxxx');
      expect(marks('用 Flutter 写'), '.xxxxxxxxx.');
      expect(marks('（注:见下）A'), '......x');
    });

    test('引号：英文里的算英文，中文里的不算', () {
      expect(marks('“Hi,” she said'), 'xxxxxxxxxxxxxx');
      expect(marks('他说“OK”然后'), '...xx...');
    });
  });

  test('整段西文：没有汉字和全角标点、至少有一个字母', () {
    expect(isWesternText('“Well,” said he—“it is so.”'), isTrue);
    expect(isWesternText('Chapter 3'), isTrue);
    expect(isWesternText('共3章，用Flutter写'), isFalse);
    expect(isWesternText('Hello，world'), isFalse, reason: '全角逗号');
    expect(isWesternText('1820—1821'), isFalse, reason: '没有字母');
    expect(isWesternText(''), isFalse);
  });
}
