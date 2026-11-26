/// 广告特征打分：不在规则里、也不重复出现的广告（"××店欢迎您""加微信××领取全本"），
/// 靠商业用语、联系方式、装饰符号这些特征认出来。分数越高越像广告。
///
/// 只用来判断短行（整行广告）；对话（带引号）、叙述句会减分，尽量不误判正文。
/// 误判时读者能看到隐藏处的"广"字标记，点开可以恢复（所以可以比内置规则积极一些）。
library;

// 强广告词：正文里几乎不会这么写
const _strong = [
  '欢迎您', '欢迎光临', '竭诚为您', '为您服务', '淘宝', '天猫', '拼多多', '微信号', //
  '加微信', '微信搜索', '加V', '加v', '扫码', '扫一扫', '二维码', '客服', '优惠券',
  '领红包', '代理加盟', '招商加盟', '代充', '兼职', '广告位', '商务合作', '联系方式',
  '联系电话', '官网', '官方网站', '下载APP', 'APP下载', '免费小说', '全文免费', '更新最快',
  '最快更新', '无弹窗', '求收藏', '求推荐票', '求月票', '求打赏', '求订阅', '书友群',
  '读者群', '关注公众号', '微信公众号', '手打首发', '本站',
];

// 弱的词：正文里偶尔也有，单独出现不算
const _weak = [
  '本店', '小店', '店铺', '旗舰店', '专卖店', '京东', '优惠', '折扣', '领取', '充值', //
  '招聘', '赞助', '热线', '书城', '书屋', '书吧', '小说网', '首发', '手打', '月票',
  '推荐票', '收藏', '订阅', '下载',
];

final _phone = RegExp(r'1[3-9]\d{9}');
final _longNumber = RegExp(r'\d{5,}');
final _contactWord = RegExp(r'群|微信|[QqＱ]{2}|电话|热线|客服|[vV][xX]?');
final _decor = RegExp(r'[★☆◆◇■□●○◎※▲△▼▽♥♡❤✿❀【】]');
final _quote = RegExp('[“”「」『』"]');
final _narrative = RegExp('[了着过]');

/// [line] 的广告分数。
int adScore(String line) {
  final t = line.trim();
  if (t.isEmpty) return 0;
  var score = 0;
  var strong = 0;
  for (final w in _strong) {
    if (t.contains(w)) strong++;
  }
  score += strong * 2;
  for (final w in _weak) {
    if (t.contains(w)) score++;
  }
  if (_phone.hasMatch(t)) {
    score += 2;
  } else if (_longNumber.hasMatch(t) && _contactWord.hasMatch(t)) {
    score += 2;
  }
  if (_decor.hasMatch(t)) score++;
  // 对话、叙述句：多半是正文
  if (_quote.hasMatch(t)) score -= 2;
  if (_narrative.hasMatch(t) && t.endsWith('。')) score -= 2;
  return score;
}

/// 整行广告：40 字以内、分数够高。
bool looksLikeAdLine(String line) {
  final t = line.trim();
  return t.isNotEmpty && t.length <= 40 && adScore(t) >= 2;
}
