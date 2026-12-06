import 'package:dabeidushu/features/ai/ai_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('小按钮：默认显示、贴右下；开关和拖到的位置能存能读', () {
    const s = AiSettings();
    expect((s.showFab, s.fabLeft, s.fabY), (true, false, 1.0));
    final moved = s.copyWith(showFab: false, fabLeft: true, fabY: 0.3);
    final back = AiSettings.fromJson(moved.toJson());
    expect((back.showFab, back.fabLeft, back.fabY), (false, true, 0.3));
  });

  test('旧版的设置文件没有这几项：按默认；位置超出范围时收回来', () {
    final old = AiSettings.fromJson({'version': 2, 'models': []});
    expect((old.showFab, old.fabLeft, old.fabY), (true, false, 1.0));
    expect(AiSettings.fromJson({'models': [], 'fabY': 3}).fabY, 1.0);
  });

  test('顶栏的短名字：去掉"组织/"前缀；没填模型时用服务商名字', () {
    const c = AiConfig(id: 'a', model: 'deepseek-ai/DeepSeek-V3');
    expect(c.shortLabel, 'DeepSeek-V3');
    const empty = AiConfig(id: 'b', model: '');
    expect(empty.shortLabel, empty.label);
  });
}
