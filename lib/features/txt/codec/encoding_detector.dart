import 'dart:typed_data';

import 'decoders.dart';
import 'txt_encoding.dart';

/// 编码识别结果。
class DetectedEncoding {
  const DetectedEncoding(this.encoding, this.bomLength);

  final TxtEncoding encoding;

  /// 文件开头 BOM 的字节数（正文从这里开始）。
  final int bomLength;

  @override
  String toString() => 'DetectedEncoding(${encoding.id}, bom=$bomLength)';
}

/// 识别 TXT 编码。只需要文件开头一段样本（建议 64 KB）。
///
/// [complete] 表示样本是否就是整个文件；不是整个文件时，允许样本末尾有半个字符。
DetectedEncoding detectEncoding(Uint8List sample, {required bool complete}) {
  // 1. BOM
  if (sample.length >= 3 &&
      sample[0] == 0xEF &&
      sample[1] == 0xBB &&
      sample[2] == 0xBF) {
    return const DetectedEncoding(TxtEncoding.utf8, 3);
  }
  if (sample.length >= 2 && sample[0] == 0xFF && sample[1] == 0xFE) {
    return const DetectedEncoding(TxtEncoding.utf16le, 2);
  }
  if (sample.length >= 2 && sample[0] == 0xFE && sample[1] == 0xFF) {
    return const DetectedEncoding(TxtEncoding.utf16be, 2);
  }

  // 2. 没有 BOM 的 UTF-16（少见）：换行符的 0 字节位置很有规律
  final utf16 = _guessUtf16WithoutBom(sample);
  if (utf16 != null) return DetectedEncoding(utf16, 0);

  // 3. 严格的 UTF-8 校验（纯 ASCII 也算 UTF-8）
  if (isValidUtf8(sample, allowTruncatedTail: !complete)) {
    return const DetectedEncoding(TxtEncoding.utf8, 0);
  }

  // 4. GB18030 与 Big5 各解一遍，比较常用字占比
  final gb = _score(decodeBytes(TxtEncoding.gb18030, sample));
  final big5 = _score(decodeBytes(TxtEncoding.big5, sample));
  return DetectedEncoding(
    big5 > gb ? TxtEncoding.big5 : TxtEncoding.gb18030,
    0,
  );
}

/// 严格校验 UTF-8（拒绝超长编码、代理区、超出 U+10FFFF 的码点）。
bool isValidUtf8(Uint8List b, {bool allowTruncatedTail = false}) {
  var i = 0;
  final n = b.length;
  while (i < n) {
    final c = b[i];
    if (c < 0x80) {
      i++;
      continue;
    }
    int need;
    int min;
    if (c >= 0xC2 && c <= 0xDF) {
      need = 1;
      min = 0x80;
    } else if (c >= 0xE0 && c <= 0xEF) {
      need = 2;
      min = 0x800;
    } else if (c >= 0xF0 && c <= 0xF4) {
      need = 3;
      min = 0x10000;
    } else {
      return false;
    }
    if (i + need >= n) {
      // 样本在一个字符中间截断
      if (!allowTruncatedTail) return false;
      for (var k = i + 1; k < n; k++) {
        if (b[k] & 0xC0 != 0x80) return false;
      }
      return true;
    }
    var cp = c & (0x3F >> need);
    for (var k = 1; k <= need; k++) {
      final cc = b[i + k];
      if (cc & 0xC0 != 0x80) return false;
      cp = (cp << 6) | (cc & 0x3F);
    }
    if (cp < min || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) {
      return false;
    }
    i += need + 1;
  }
  return true;
}

TxtEncoding? _guessUtf16WithoutBom(Uint8List b) {
  if (b.length < 64) return null;
  // 统计 "\n\0"（LE）和 "\0\n"（BE）出现在偶数位置的次数
  var le = 0, be = 0, zerosEven = 0, zerosOdd = 0;
  final n = b.length & ~1;
  for (var i = 0; i < n; i += 2) {
    if (b[i] == 0) zerosEven++;
    if (b[i + 1] == 0) zerosOdd++;
    if (b[i] == 0x0A && b[i + 1] == 0) le++;
    if (b[i] == 0 && b[i + 1] == 0x0A) be++;
  }
  final half = n >> 1;
  // 正常的 8 位编码文本里几乎不会有 0 字节
  if (le >= 2 && zerosOdd > half * 0.05 && zerosEven < half * 0.01) {
    return TxtEncoding.utf16le;
  }
  if (be >= 2 && zerosEven > half * 0.05 && zerosOdd < half * 0.01) {
    return TxtEncoding.utf16be;
  }
  return null;
}

/// 常用字得分：常用字 +1，替换符 / 私用区字符 -3。
int _score(String text) {
  var score = 0;
  for (final r in text.runes) {
    if (r == 0xFFFD || (r >= 0xE000 && r <= 0xF8FF)) {
      score -= 3;
    } else if (r >= 0x4E00 && _common.contains(r)) {
      score++;
    }
  }
  return score;
}

final Set<int> _common = {
  ..._commonSimplified.runes,
  ..._commonTraditional.runes,
};

// 最常用的汉字（简体 / 繁体各约 500 个），用来判断解码结果是否"像中文"。
const _commonSimplified =
    '的一是不了人我在有他这中大来上国个到说们为子和你地出道也时年得就那要下以生会自着去之过家学对可她里后小么心多天而能好都然没日于起还发成事只作当想看文无开手十用主行方又如前所本见经头面公同三已老从动两长知民样现分将外但身些与高意进把法此实回二理美点月明其种声全工己话儿者向情部正名定女问力机给等几很业最间新什打便位因重被走电四第门相次东政海口使教西再平真听世气信北少关并内加化由却代军产入先山五太水万市眼体别处总才场师书比住员九笑性通目华报立马命张活难神数件安表原车白应路期叫死常提感金何更反合放做系计或司利受光王果亲界及今京务制解各任至清物台象记边共风战干接它许八特觉望直服毛林题建南度统色字请交爱让认算论百吃义科怎元社术结六功指思非流每青管夫连远资队跟带花快条院变联言权往展该领传近留红治决周保达办运武半候七必城父强步完革深区即求品士转量空甚众技轻程告江语英基派满式李息写呢识极令黄德收脸钱党倒未持取设始版双历越史商千片容研像找友孩站广改议形委早房音火际则首单据导影失拿网香似斯专石若兵弟谁校读志飞观争究包组造落视济喜离虽坐集编宝谈府拉黑且随格尽剑讲布杀微怕母调局根曾准团段终乐切级克精哪官示冷域';
const _commonTraditional =
    '這來國個說們為時過家學對裡後麼沒於還發當無開動兩長樣現將與進實點種聲話兒問機給幾業間電門東氣聽關內軍產萬體別處總場師書員華報馬張難數車應期題見頭經從後覺邊風戰幹許讓認論義術結條變聯權該領傳紅決達辦運強區轉輕滿識極黃錢黨設雙歷專兵誰讀飛觀爭組視濟離雖編寶談隨盡劍講殺調團終樂級';
