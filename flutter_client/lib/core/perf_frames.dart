import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Frame-budget measurements, not a guessed FPS. The UI and raster stages are
/// pipelined; use the slower stage for budget breaches and report both stages
/// independently. FrameTiming alone cannot count compositor-dropped frames.
class PerfFrameSummary {
  PerfFrameSummary(Iterable<({int ui, int raster})> samples)
    : _samples = List.unmodifiable(samples);

  final List<({int ui, int raster})> _samples;
  int get count => _samples.length;

  static int percentile(Iterable<int> times, double fraction) {
    final sorted = times.toList()..sort();
    if (sorted.isEmpty) return 0;
    final index = (sorted.length * fraction).ceil().clamp(1, sorted.length) - 1;
    return sorted[index];
  }

  int get uiP90 => percentile(_samples.map((s) => s.ui), .90);
  int get uiP99 => percentile(_samples.map((s) => s.ui), .99);
  int get rasterP90 => percentile(_samples.map((s) => s.raster), .90);
  int get rasterP99 => percentile(_samples.map((s) => s.raster), .99);
  int get frameP90 =>
      percentile(_samples.map((s) => math.max(s.ui, s.raster)), .90);
  int get frameP99 =>
      percentile(_samples.map((s) => math.max(s.ui, s.raster)), .99);

  int overBudget(int microseconds) => _samples
      .where((s) => s.ui > microseconds || s.raster > microseconds)
      .length;
}

/// Activated only by the hidden laboratory. No per-frame rebuild or sampling
/// while disabled; keep a bounded rolling window and inspect only on demand.
class PerfFrameRecorder extends ChangeNotifier with WidgetsBindingObserver {
  PerfFrameRecorder({this.maxSamples = 6000}) : assert(maxSamples > 0);

  final int maxSamples;
  final _samples = Queue<({int ui, int raster})>();
  bool _collecting = false;
  bool get collecting => _collecting;

  PerfFrameSummary get summary => PerfFrameSummary(_samples);

  void start() {
    if (_collecting) return;
    _samples.clear();
    _collecting = true;
    SchedulerBinding.instance.addTimingsCallback(_record);
    WidgetsBinding.instance.addObserver(this);
    notifyListeners();
  }

  void stop() {
    if (!_collecting) return;
    SchedulerBinding.instance.removeTimingsCallback(_record);
    WidgetsBinding.instance.removeObserver(this);
    _collecting = false;
    notifyListeners();
  }

  void reset() {
    stop();
    _samples.clear();
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // End the current visible test rather than mix the resume with its data.
    if (state != AppLifecycleState.resumed) stop();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  void _record(List<FrameTiming> timings) {
    if (!_collecting) return;
    for (final frame in timings) {
      _samples.addLast((
        ui: frame.buildDuration.inMicroseconds,
        raster: frame.rasterDuration.inMicroseconds,
      ));
      if (_samples.length > maxSamples) _samples.removeFirst();
    }
  }
}

final perfFrames = PerfFrameRecorder();
