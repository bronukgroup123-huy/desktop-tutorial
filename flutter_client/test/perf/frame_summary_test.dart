import 'package:flutter/widgets.dart';
import 'package:flutter_client/core/perf_frames.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('frame timings report nearest-rank p90/p99 and over-budget counts', () {
    final summary = PerfFrameSummary([
      for (var i = 0; i < 90; i++) (ui: 6000, raster: 7000),
      for (var i = 0; i < 8; i++) (ui: 10000, raster: 16000),
      (ui: 20000, raster: 5000),
      (ui: 1000, raster: 29000),
    ]);
    expect(summary.count, 100);
    expect(summary.frameP90, 7000);
    expect(summary.frameP99, 20000);
    expect(summary.uiP90, 6000);
    expect(summary.uiP99, 10000);
    expect(summary.rasterP90, 7000);
    expect(summary.rasterP99, 16000);
    expect(summary.overBudget(16667), 2);
    expect(summary.overBudget(8333), 10);
    expect(PerfFrameSummary([]).count, 0);
  });

  testWidgets('sampling is off initially and reset releases the registration', (
    tester,
  ) async {
    final recorder = PerfFrameRecorder();
    addTearDown(recorder.dispose);
    expect(recorder.collecting, false);
    recorder.start();
    expect(recorder.collecting, true);
    recorder.reset();
    expect(recorder.collecting, false);
    expect(recorder.summary.count, 0);
    recorder.start();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(recorder.collecting, false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(recorder.collecting, false);
  });
}
