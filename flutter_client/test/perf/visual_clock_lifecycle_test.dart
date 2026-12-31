import 'package:flutter/widgets.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'decorative clocks are silent in background and resume with attached viewers',
    (tester) async {
      final clock = FrameClock(20);
      var ticks = 0;
      clock.addListener(() => ticks++);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      clock.attach();
      clock.attach();
      try {
        await tester.pump(const Duration(seconds: 1));
        expect(ticks, 20);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        final before = ticks;
        await tester.pump(const Duration(seconds: 2));
        debugPrint('PERF decorative ticks in 2s background=${ticks - before}');
        expect(ticks - before, 0);
        expect(clock.isRunning, false);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump(const Duration(seconds: 1));
        expect(ticks - before, 20);
        clock.detach();
        expect(clock.isRunning, true);
        clock.detach();
        expect(clock.isRunning, false);
      } finally {
        clock.detach();
        clock.detach();
        clock.dispose();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
    },
  );
}
