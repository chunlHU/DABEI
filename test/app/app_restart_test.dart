import 'package:dabeidushu/app/app_restart.dart';
import 'package:dabeidushu/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 从备份恢复时整个 App 重新来过
void main() {
  var built = 0;
  var disposed = 0;
  final counter = Provider<int>((ref) {
    ref.onDispose(() => disposed++);
    return ++built;
  });

  Widget app() => AppRestart(
    builder: (key) => ProviderScope(
      key: key,
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        home: Consumer(
          builder: (context, ref, _) => Text('第 ${ref.watch(counter)} 次'),
        ),
      ),
    ),
  );

  setUp(() {
    built = 0;
    disposed = 0;
  });

  testWidgets('先拆掉旧界面（数据库随之关闭）再换文件，然后重新搭起来并提示', (tester) async {
    await tester.pumpWidget(app());
    expect(find.text('第 1 次'), findsOneWidget);

    var disposedDuringWork = -1;
    final state = tester.state<AppRestartState>(find.byType(AppRestart));
    final done = state.run(
      busyText: '正在恢复…',
      work: () async => disposedDuringWork = disposed,
      message: () => '已恢复备份',
      failed: () => '恢复没成功',
    );
    await tester.pump();
    expect(find.text('正在恢复…'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await done;
    await tester.pump(const Duration(milliseconds: 500));
    expect(disposedDuringWork, 1, reason: '换文件时旧的已经关掉了');
    expect(find.text('第 2 次'), findsOneWidget, reason: '重新打开');
    expect(find.text('已恢复备份'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('换文件出错：照样重新搭起来，提示没成功', (tester) async {
    await tester.pumpWidget(app());
    final state = tester.state<AppRestartState>(find.byType(AppRestart));
    final errors = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = errors.add;
    final done = state.run(
      busyText: '正在恢复…',
      work: () async => throw StateError('换文件失败'),
      message: () => '已恢复备份',
      failed: () => '恢复没成功',
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await done;
    await tester.pump(const Duration(milliseconds: 500));
    FlutterError.onError = old;
    expect(errors, hasLength(1));
    expect(find.text('第 2 次'), findsOneWidget);
    expect(find.text('恢复没成功'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
