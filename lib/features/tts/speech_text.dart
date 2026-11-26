/// 朗读前的中文文本预处理。
///
/// 系统朗读引擎直接读原文常常很难听：数字读成一个个数位、年份读成"一千九百九十八年"、
/// 书名号和引号被读出来或者停顿怪异、公式符号不读或乱读、生僻读音读错。
/// 这里把一句原文改写成"念出来应该是什么样"的文字再交给引擎——只影响读出来的声音，不改书的内容。
///
/// 处理顺序（顺序有讲究，前面的结果不会被后面的规则误改）：
/// 1. 字符整理：全角数字字母转半角、去掉图片占位和零宽字符、千位分隔符
/// 2. 公式：LaTeX（\frac、\sqrt、上标下标、希腊字母）
/// 3. 网址、邮箱 → "网址""邮箱"
/// 4. 带格式的数字：日期、时间、百分数、分数、范围、货币、单位、上标
/// 5. 其余的数字：年份逐位读、长串号码逐位读、"2个"读"两个"、小数、版本号、普通整数
/// 6. 符号：数学符号、希腊字母、装饰符号
/// 7. 标点：书名号、引号、括号、破折号、省略号、间隔号、重复标点、空格
/// 8. 容易读错的词：生僻姓氏、古地名、成语里的特殊读音（用同音字代替）
String speechText(String input) {
  var s = _normalizeChars(input);
  // 成对的 $…$、或者带反斜杠的才当公式（单个 $ 是美元）
  if (s.contains(r'\') || RegExp(r'\$[^$]+\$').hasMatch(s)) s = _latex(s);
  s = _urls(s);
  s = _formattedNumbers(s);
  s = _plainNumbers(s);
  s = _symbols(s);
  s = _punctuation(s);
  s = _lexicon(s);
  return s;
}

// ---------------- 读数字 ----------------

const _digits = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九'];

/// 逐位读：1998 → 一九九八，13800138000 → 一三八零零一三八零零零
String readDigits(String digits) => [
  for (final c in digits.split(''))
    if (int.tryParse(c) case final d?) _digits[d] else c,
].join();

/// 读整数：10 → 十，105 → 一百零五，10010 → 一万零一十，2000 → 两千，20000 → 两万。
/// 太长的（超过 16 位）逐位读。
String readInteger(String digits) {
  final t = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  if (t.length > 16) return readDigits(t);
  final n = BigInt.parse(t);
  if (n == BigInt.zero) return '零';
  // 每四位一组，从高到低
  final groups = <int>[];
  var rest = t;
  while (rest.isNotEmpty) {
    final cut = rest.length > 4 ? rest.length - 4 : 0;
    groups.insert(0, int.parse(rest.substring(cut)));
    rest = rest.substring(0, cut);
  }
  const units = ['', '万', '亿', '万亿'];
  final out = StringBuffer();
  var needZero = false;
  for (var i = 0; i < groups.length; i++) {
    final g = groups[i];
    final unit = units[groups.length - 1 - i];
    if (g == 0) {
      if (out.isNotEmpty) needZero = true;
      continue;
    }
    if (out.isNotEmpty && (needZero || g < 1000)) out.write('零');
    needZero = false;
    final leading = out.isEmpty;
    // 两万、两亿（这一组就是 2、又是最高的一组）
    if (leading && g == 2 && unit.isNotEmpty) {
      out.write('两$unit');
      continue;
    }
    out
      ..write(_group(g, leading: leading))
      ..write(unit);
  }
  return out.toString();
}

/// 一组四位数（0 < n < 10000）
String _group(int n, {required bool leading}) {
  final ds = n.toString().padLeft(4, '0').split('').map(int.parse).toList();
  const pos = ['千', '百', '十', ''];
  final out = StringBuffer();
  var zero = false;
  var started = false;
  for (var i = 0; i < 4; i++) {
    final d = ds[i];
    if (d == 0) {
      if (started) zero = true;
      continue;
    }
    if (zero) out.write('零');
    zero = false;
    if (i == 2 && d == 1 && !started && leading) {
      // 十、十五（不读"一十五"）
      out.write('十');
    } else if (i == 0 && d == 2 && !started && leading) {
      // 两千
      out.write('两千');
    } else {
      out
        ..write(_digits[d])
        ..write(pos[i]);
    }
    started = true;
  }
  return out.toString();
}

/// 读小数：3.14 → 三点一四，0.5 → 零点五
String readDecimal(String s) {
  final parts = s.split('.');
  final whole = readInteger(parts[0].isEmpty ? '0' : parts[0]);
  if (parts.length < 2 || parts[1].isEmpty) return whole;
  return '$whole点${readDigits(parts[1])}';
}

/// 读一个数（整数或小数）
String readNumber(String s) =>
    s.contains('.') ? readDecimal(s) : readInteger(s);

// ---------------- 1. 字符整理 ----------------

String _normalizeChars(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0xFF10 && r <= 0xFF19 || // ０-９
        r >= 0xFF21 && r <= 0xFF3A || // Ａ-Ｚ
        r >= 0xFF41 && r <= 0xFF5A) {
      // ａ-ｚ
      b.writeCharCode(r - 0xFEE0);
    } else if (r == 0xFFFC || // 图片占位
        r == 0x200B ||
        r == 0x200C ||
        r == 0x200D ||
        r == 0xFEFF ||
        r == 0x00AD) {
      continue;
    } else if (r == 0x3000) {
      b.write(' ');
    } else {
      b.writeCharCode(r);
    }
  }
  var t = b.toString();
  // 数字之间的全角符号：１２：３０、３．１４、５％、３－５
  t = t.replaceAllMapped(RegExp(r'(\d)\s*([：．％－～／＋])\s*(?=\d|$|[^\d])'), (m) {
    final c = switch (m[2]) {
      '：' => ':',
      '．' => '.',
      '％' => '%',
      '－' => '-',
      '～' => '~',
      '／' => '/',
      _ => '+',
    };
    return '${m[1]}$c';
  });
  t = t.replaceAll('％', '%').replaceAll('＋', '+').replaceAll('＝', '=');
  // 千位分隔符：1,234,567 → 1234567
  t = t.replaceAllMapped(
    RegExp(r'(?<![\d.])(\d{1,3}(?:,\d{3})+)(?![\d,])'),
    (m) => m[1]!.replaceAll(',', ''),
  );
  return t;
}

// ---------------- 2. 公式 ----------------

const _greek = {
  'alpha': '阿尔法',
  'beta': '贝塔',
  'gamma': '伽马',
  'delta': '德尔塔',
  'epsilon': '艾普西龙',
  'zeta': '泽塔',
  'eta': '伊塔',
  'theta': '西塔',
  'lambda': '兰姆达',
  'mu': '缪',
  'nu': '纽',
  'xi': '克西',
  'pi': '派',
  'rho': '柔',
  'sigma': '西格玛',
  'tau': '陶',
  'phi': '斐',
  'chi': '凯',
  'psi': '普西',
  'omega': '欧米伽',
  'Delta': '德尔塔',
  'Sigma': '西格玛',
  'Omega': '欧米伽',
  'Pi': '派',
};

String _latex(String s) {
  var t = s.replaceAll(r'$', ' ');
  // \frac{a}{b} → b分之a（可以嵌套一层）
  for (var i = 0; i < 3; i++) {
    t = t.replaceAllMapped(
      RegExp(r'\\[dt]?frac\s*\{([^{}]*)\}\s*\{([^{}]*)\}'),
      (m) => '${m[2]}分之${m[1]}',
    );
  }
  t = t.replaceAllMapped(RegExp(r'\\sqrt\s*\{([^{}]*)\}'), (m) => '根号${m[1]}');
  const words = {
    'times': '×',
    'cdot': '×',
    'div': '÷',
    'pm': '±',
    'leq': '≤',
    'le': '≤',
    'geq': '≥',
    'ge': '≥',
    'neq': '≠',
    'ne': '≠',
    'approx': '≈',
    'infty': '∞',
    'sum': '求和',
    'int': '积分',
    'lim': '极限',
    'log': 'log',
    'ln': 'ln',
    'sin': 'sin',
    'cos': 'cos',
    'tan': 'tan',
    'rightarrow': '→',
    'to': '→',
    'in': '∈',
  };
  t = t.replaceAllMapped(RegExp(r'\\([A-Za-z]+)'), (m) {
    final w = m[1]!;
    return ' ${_greek[w] ?? words[w] ?? ''} ';
  });
  // 上标：x^{2} → x^2（后面统一读"的平方"）；下标：x_{1} → x1
  t = t.replaceAllMapped(RegExp(r'\^\{([^{}]*)\}'), (m) => '^${m[1]}');
  t = t.replaceAllMapped(RegExp(r'_\{([^{}]*)\}'), (m) => m[1]!);
  t = t.replaceAllMapped(RegExp(r'([A-Za-z])_(\w)'), (m) => '${m[1]}${m[2]}');
  t = t.replaceAll(RegExp(r'[{}]'), '').replaceAll('\\', '');
  return t;
}

// ---------------- 3. 网址、邮箱 ----------------

String _urls(String s) => s
    .replaceAll(RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'), '邮箱')
    .replaceAll(
      RegExp(
        r'(?:https?://|www\.)[^\s\u4e00-\u9fff，。！？、；：”’）】》]+',
        caseSensitive: false,
      ),
      '网址',
    );

// ---------------- 4. 带格式的数字 ----------------

const _units = <String, String>{
  'km/h': '公里每小时',
  'm/s': '米每秒',
  'km²': '平方公里',
  'm²': '平方米',
  'm2': '平方米',
  '㎡': '平方米',
  'm³': '立方米',
  'm3': '立方米',
  'km': '公里',
  'cm': '厘米',
  'mm': '毫米',
  'kg': '千克',
  'mg': '毫克',
  'ml': '毫升',
  'mL': '毫升',
  'min': '分钟',
  '℃': '摄氏度',
  '°C': '摄氏度',
  '°F': '华氏度',
  '°': '度',
  'm': '米',
  'g': '克',
  'L': '升',
  'h': '小时',
  's': '秒',
};

/// 单位（按长度从长到短，免得 km 被当成 k + m）
final _unitPattern =
    (_units.keys.toList()..sort((a, b) => b.length.compareTo(a.length)))
        .map(RegExp.escape)
        .join('|');

const _num = r'\d+(?:\.\d+)?';

String _formattedNumbers(String s) {
  var t = s;
  // 日期：2026-11-22、2026/11/22、2026.11.22
  t = t.replaceAllMapped(
    RegExp(r'(?<!\d)(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?![\d.])'),
    (m) {
      final mo = int.parse(m[2]!), d = int.parse(m[3]!);
      if (mo < 1 || mo > 12 || d < 1 || d > 31) return m[0]!;
      return '${readDigits(m[1]!)}年${readInteger(m[2]!)}月${readInteger(m[3]!)}日';
    },
  );
  // 时间：8:05、12:30:45；不像时间的是比分 3:2
  t = t.replaceAllMapped(
    RegExp(r'(?<![\d.])(\d{1,2}):(\d{2})(?::(\d{2}))?(?![\d.])'),
    (m) {
      final h = int.parse(m[1]!), mi = int.parse(m[2]!);
      if (h > 24 || mi > 59) {
        return '${readInteger(m[1]!)}比${readInteger(m[2]!)}';
      }
      final hour = h == 2 ? '两' : readInteger(m[1]!);
      final minute = mi == 0
          ? ''
          : mi < 10
          ? '零${_digits[mi]}分'
          : '${readInteger(m[2]!)}分';
      final second = m[3] == null ? '' : '${readInteger(m[3]!)}秒';
      return '$hour点$minute$second';
    },
  );
  t = t.replaceAllMapped(
    RegExp(r'(?<![\d.])(\d+):(\d+)(?![\d.])'),
    (m) => '${readInteger(m[1]!)}比${readInteger(m[2]!)}',
  );
  // 百分数（可以是范围）：20%-30%、20-30%、3.5%
  t = t.replaceAllMapped(
    RegExp('($_num)%?\\s*[-~～—–]\\s*($_num)%'),
    (m) => '百分之${readNumber(m[1]!)}到百分之${readNumber(m[2]!)}',
  );
  t = t.replaceAllMapped(RegExp('($_num)%'), (m) => '百分之${readNumber(m[1]!)}');
  t = t.replaceAllMapped(RegExp('($_num)‰'), (m) => '千分之${readNumber(m[1]!)}');
  // 货币：¥100、$5.5（读成"一百元""五点五美元"）
  t = t.replaceAllMapped(
    RegExp('([¥￥\$€£])\\s*($_num)'),
    (m) =>
        '${readNumber(m[2]!)}${switch (m[1]) {
          '\$' => '美元',
          '€' => '欧元',
          '£' => '英镑',
          _ => '元',
        }}',
  );
  // 上标：x^2、10^3、a²、b³
  t = t.replaceAllMapped(RegExp(r'\^(-?\w+)'), (m) => _power(m[1]!));
  t = t.replaceAll('²', '的平方').replaceAll('³', '的立方');
  // 分数：1/2 → 二分之一（分子比分母小、都不大时才算分数）
  t = t.replaceAllMapped(RegExp(r'(?<![\d./])(\d{1,3})/(\d{1,4})(?![\d./])'), (
    m,
  ) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!);
    if (b == 0 || a >= b) {
      return '${readInteger(m[1]!)}，${readInteger(m[2]!)}';
    }
    return '${readInteger(m[2]!)}分之${readInteger(m[1]!)}';
  });
  // 数字 + 单位：5km、36.5℃、30°
  t = t.replaceAllMapped(
    RegExp('(?<![A-Za-z])($_num)\\s*($_unitPattern)(?![A-Za-z²³])'),
    (m) => '${m[1]}${_units[m[2]]}',
  );
  // 负数：-5、−3.2（前面不是数字、字母）
  final formula = RegExp(r'[=<>≤≥≈±×÷]').hasMatch(t);
  if (!formula) {
    t = t.replaceAllMapped(
      RegExp('(?<![\\dA-Za-z)）])[-−]($_num)'),
      (m) => '负${m[1]}',
    );
  }
  // 范围：3-5、3~5、1990—2000（式子里的减号读"减"）
  t = t.replaceAllMapped(
    RegExp('(?<![\\d.])($_num)\\s*([-~～—–−])\\s*($_num)(?![\\d.])'),
    (m) {
      final a = m[1]!, b = m[3]!;
      final after = m.end < m.input.length ? m.input[m.end] : '';
      // 年份范围：1990—2000年 → 一九九零到二零零零年
      if (a.length == 4 && b.length == 4 && after == '年') {
        return '${readDigits(a)}到${readDigits(b)}';
      }
      // 电话号码 010-12345678：逐位读，中间停一下
      if (a.startsWith('0') && a.length > 1 || b.length >= 7) {
        return '${readDigits(a)}，${readDigits(b)}';
      }
      final isMinus = formula && (m[2] == '-' || m[2] == '−');
      return '$a${isMinus ? '减' : '到'}$b';
    },
  );
  return t;
}

String _power(String e) => switch (e) {
  '2' => '的平方',
  '3' => '的立方',
  _ => '的$e次方',
};

// ---------------- 5. 其余的数字 ----------------

/// "2"后面跟这些量词时读"两"：2个 → 两个，2点 → 两点
const _liangBefore =
    '个只本条张件位名次天辆双对种回块根把首匹头台部碗杯瓶句段页篇份岁倍斤公里千克克升家门所遍趟场座间颗粒枚封盘桌支棵朵堆排周星期小时分钟秒年万亿点';

/// 后面跟这些字时，长串数字也按数量读（不是号码）
const _quantityAfter = '万亿元块角人个次本字米千克公里岁年天倍';

String _plainNumbers(String s) {
  var t = s;
  // 版本号：1.2.3 → 一点二点三
  t = t.replaceAllMapped(
    RegExp(r'(?<![\d.])\d+(?:\.\d+){2,}(?![\d.])'),
    (m) => m[0]!.split('.').map(readInteger).join('点'),
  );
  // 90后、00后、80年代（两位）
  t = t.replaceAllMapped(
    RegExp(r'(?<![\d.])(\d{2})(后|年代)'),
    (m) => m[2] == '后' ? '${readDigits(m[1]!)}后' : '${readInteger(m[1]!)}年代',
  );
  return t.replaceAllMapped(RegExp(r'(?<![\d.])(\d+)(?:\.(\d+))?(?![\d])'), (
    m,
  ) {
    final whole = m[1]!;
    final frac = m[2];
    final after = t.length > m.end ? t[m.end] : '';
    final after2 = t.length > m.end + 1 ? t.substring(m.end, m.end + 2) : '';
    if (frac != null) return readDecimal('$whole.$frac');
    // 年份逐位读：1998年 → 一九九八年
    if (whole.length == 4 && after == '年') return readDigits(whole);
    // 0 开头的编号：007、010
    if (whole.length > 1 && whole.startsWith('0')) return readDigits(whole);
    // 长串数字（电话、QQ、编号）逐位读；后面是数量单位时照常读
    if (whole.length >= 7 &&
        (after.isEmpty || !_quantityAfter.contains(after))) {
      return readDigits(whole);
    }
    // 2个 → 两个（"2年级""2号""2楼""2月""2日"照常读"二"）
    if (whole == '2' &&
        after.isNotEmpty &&
        _liangBefore.contains(after) &&
        after2 != '年级' &&
        after2 != '分之') {
      return '两';
    }
    return readInteger(whole);
  });
}

// ---------------- 6. 符号 ----------------

const _symbolWords = {
  '=': '等于',
  '≈': '约等于',
  '≠': '不等于',
  '≤': '小于等于',
  '≥': '大于等于',
  '±': '正负',
  '×': '乘',
  '÷': '除以',
  '∞': '无穷大',
  '√': '根号',
  '∑': '求和',
  '∫': '积分',
  '∵': '因为',
  '∴': '所以',
  '∈': '属于',
  '∠': '角',
  '⊥': '垂直于',
  '∥': '平行于',
  '≌': '全等于',
  '∽': '相似于',
  'π': '派',
  'α': '阿尔法',
  'β': '贝塔',
  'γ': '伽马',
  'δ': '德尔塔',
  'Δ': '德尔塔',
  'ε': '艾普西龙',
  'θ': '西塔',
  'λ': '兰姆达',
  'μ': '缪',
  'σ': '西格玛',
  'Σ': '西格玛',
  'φ': '斐',
  'ω': '欧米伽',
  'Ω': '欧米伽',
  '℃': '摄氏度',
  '&': '和',
  '→': '到',
};

/// 装饰用的符号：不读
final _decor = RegExp(
  r'[★☆●○◎◆◇■□▲△▼▽◀▶※♀♂♪♫♬✓✔✗✘✦✧❤♥♡☀☁☂☺☻←↑↓↖↗↘↙⇒⇐⇔↔#@*_|^`~\\{}\[\]<>]',
);

String _symbols(String s) {
  var t = s;
  // 两边是数字、字母的 + - * / < >：读成运算（减号只在式子里，即有等号、不等号时）
  const operand = r'[\dA-Za-z一二三四五六七八九十零百千万亿两点分之]';
  final formula = RegExp(r'[=<>≤≥≈≠]').hasMatch(t);
  t = t.replaceAllMapped(
    RegExp('($operand)\\s*([+*/<>${formula ? '\\-−' : ''}])\\s*(?=$operand)'),
    (m) =>
        '${m[1]}${switch (m[2]) {
          '+' => '加',
          '*' => '乘',
          '/' => '除以',
          '<' => '小于',
          '>' => '大于',
          _ => '减',
        }}',
  );
  t = t.replaceAll('+', '加');
  // 汉字之间的斜杠：和/或 → 和或
  t = t.replaceAllMapped(
    RegExp(r'([\u4e00-\u9fff])/([\u4e00-\u9fff])'),
    (m) => '${m[1]}或${m[2]}',
  );
  // 英文单词里的连字符：well-known → well known
  t = t.replaceAllMapped(
    RegExp(r'([A-Za-z])-([A-Za-z])'),
    (m) => '${m[1]} ${m[2]}',
  );
  for (final e in _symbolWords.entries) {
    t = t.replaceAll(e.key, e.value);
  }
  // 剩下的单独的 % / -：不读
  t = t.replaceAll('%', '').replaceAll('/', ' ');
  return t.replaceAll(_decor, '');
}

// ---------------- 7. 标点 ----------------

String _punctuation(String s) {
  var t = s;
  // 书名号、引号、方括号：去掉符号，留下文字（不读出来，也不乱停顿）
  t = t.replaceAll(RegExp(r'[《》〈〉“”‘’「」『』〝〞﹁﹂﹃﹄"【】〔〕［］]'), '');
  // 英文的单引号：单词里的（don't）留着，其他的去掉
  t = t.replaceAllMapped(RegExp(r"(?<![A-Za-z])'|'(?![A-Za-z])"), (m) => '');
  // 括号：前后停顿一下
  t = t.replaceAll(RegExp(r'[（(]'), '，').replaceAll(RegExp(r'[）)]'), '，');
  // 破折号、省略号：停顿
  t = t.replaceAll(RegExp(r'[—─–]{1,}|-{2,}'), '，');
  t = t.replaceAll(RegExp(r'…+|\.{3,}|。{3,}|·{3,}'), '，');
  // 间隔号（外国人名、书名里的点）：不读
  t = t.replaceAll(RegExp(r'[·•・‧]'), '');
  // 剩下的单独的减号、波浪号
  t = t.replaceAll(RegExp(r'(?<![A-Za-z])[-−~～](?![A-Za-z])'), '');
  // 空格：汉字之间的去掉，其他的并成一个
  t = t.replaceAll(RegExp(r'\s+'), ' ');
  t = t.replaceAllMapped(
    RegExp(
      r'([\u3000-\u303f\u4e00-\u9fff\uff00-\uffef]) (?=[\u3000-\u303f\u4e00-\u9fff\uff00-\uffef])',
    ),
    (m) => m[1]!,
  );
  // 重复的标点：！！！ → ！，？？ → ？，，， → ，
  t = t.replaceAllMapped(RegExp(r'([！!？?])[！!？?]+'), (m) => m[1]!);
  t = t.replaceAllMapped(RegExp(r'([。.])[。.]+'), (m) => m[1]!);
  t = t.replaceAllMapped(RegExp(r'[，,、；;：:]*([，,、；;：:])'), (m) => m[1]!);
  t = t.replaceAllMapped(RegExp(r'[，,、；;：:]+([。！？!?])'), (m) => m[1]!);
  t = t.replaceAllMapped(RegExp(r'([。！？!?])[，,、；;：:]+'), (m) => m[1]!);
  // 开头的标点、空格；结尾多余的逗号
  t = t.replaceFirst(RegExp(r'^[\s，,、；;：:。.！!？?]+'), '');
  t = t.replaceFirst(RegExp(r'[\s，,、；;：:]+$'), '');
  return t.trim();
}

// ---------------- 8. 容易读错的词 ----------------

/// 容易读错的词：用读音正确的同音字代替（只放不会有歧义的词；以后可以继续加）。
const speechLexicon = {
  // 古代民族、地名、官职
  '单于': '蝉于',
  '可汗': '克寒',
  '吐蕃': '吐播',
  '龟兹': '秋词',
  '月氏': '肉支',
  '大宛': '大冤',
  '阿房宫': '婀旁宫',
  '皋陶': '高摇',
  // 复姓
  '尉迟': '玉迟',
  '万俟': '莫奇',
  '澹台': '谈台',
  '长孙无忌': '掌孙无忌',
  // 人名
  '哪吒': '讷吒',
  '曾国藩': '增国藩',
  '秦桧': '秦会',
  '冒顿': '墨读',
  // 成语、常用词里的特殊读音
  '叶公好龙': '涉公好龙',
  '莘莘学子': '深深学子',
  '呱呱坠地': '孤孤坠地',
  '一骑绝尘': '一季绝尘',
  '一骑红尘': '一季红尘',
  '心宽体胖': '心宽体盘',
  '少不更事': '少不耕事',
  '否极泰来': '痞极泰来',
  '自怨自艾': '自怨自义',
  '戛然而止': '夹然而止',
  '大腹便便': '大腹骈骈',
  '虚与委蛇': '虚与委移',
  '暴虎冯河': '暴虎平河',
  '似的': '是的',
  '薄荷': '簿荷',
  '刽子手': '贵子手',
};

String _lexicon(String s) {
  var t = s;
  for (final e in speechLexicon.entries) {
    if (t.contains(e.key)) t = t.replaceAll(e.key, e.value);
  }
  return t;
}
