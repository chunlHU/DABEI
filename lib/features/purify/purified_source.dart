import '../reader/render/content.dart';
import 'purifier.dart';

/// 在章节来源外面包一层净化：每章读出来时按当前规则净化（原文件和缓存的原文都不改）。
class PurifiedSource implements SectionSource {
  PurifiedSource(this.inner, [this.purifier]);

  final SectionSource inner;

  /// 换了规则或开关后改这里，再让分页器重新读取（[BookPager.update] 的 contentChanged）
  Purifier? purifier;

  @override
  int get sectionCount => inner.sectionCount;

  @override
  Future<SectionContent> sectionContent(int i) async {
    final c = await inner.sectionContent(i);
    return purifier?.apply(c) ?? c;
  }
}
