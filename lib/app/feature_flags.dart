/// 功能开关。
///
/// 第一版免费、不接入支付，但为以后的 Pro 功能预留开关。
abstract final class FeatureFlags {
  static const bool isPro = false;

  /// PDF 卡片阅读（按阅读顺序切成卡片）：还在打磨，这一阶段只提供原页阅读。
  /// 代码和测试都留着；打开后 PDF 底部菜单会出现"原页 / 卡片"切换。不是常量：测试里打开。
  static bool pdfCards = false;
}
