/// 功能开关。
///
/// 第一版免费、不接入支付，但为以后的 Pro 功能预留开关。
abstract final class FeatureFlags {
  static const bool isPro = false;

  /// 多设备同步：这一版是纯单机版，关着——不联网同步、不登录，
  /// "我的"里只保留登录 / 注册的界面。同步引擎、服务器代码和测试都留着，以后打开这个开关即可。
  /// 不是常量：同步的测试里打开。
  static bool sync = false;

  /// PDF 卡片阅读（按阅读顺序切成卡片）：还在打磨，这一阶段只提供原页阅读。
  /// 代码和测试都留着；打开后 PDF 底部菜单会出现"原页 / 卡片"切换。不是常量：测试里打开。
  static bool pdfCards = false;
}
