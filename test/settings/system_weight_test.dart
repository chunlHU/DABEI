import 'package:dabeidushu/app/theme.dart';
import 'package:dabeidushu/features/settings/system_weight.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(
    () =>
        AppWeights.follow(AppWeights.fallback, level: AppWeights.defaultLevel),
  );

  test('界面字重：以系统字重为底，三档（细 = 系统、标准 +70、粗 +170）；笔记卡片一直是细的', () {
    // 默认：测不出系统字重（330）、标准档
    expect(AppWeights.thin.value, 330);
    expect(AppWeights.regular.value, 400);
    expect(AppWeights.follow(380), isTrue, reason: '系统字重变了');
    expect(AppWeights.thin.value, 380);
    expect(AppWeights.regular.value, 450);
    expect(AppWeights.medium.value, 570);
    expect(AppWeights.semibold.value, 680);
    expect(AppWeights.follow(380), isFalse, reason: '没变');
    AppWeights.follow(380, level: 0);
    expect(AppWeights.regular.value, 380);
    AppWeights.follow(380, level: 2);
    expect(AppWeights.regular.value, 550);
    expect(AppWeights.thin.value, 380, reason: '笔记卡片不跟档位');
    // 很粗的系统字重：不超过 900
    AppWeights.follow(700, level: 2);
    expect(AppWeights.semibold.value, 900);
  });

  test('测不出系统字重时按默认值', () {
    expect(const SystemWeight().effective, AppWeights.fallback);
    expect(const SystemWeight(detected: 360).effective, 360);
  });
}
