import 'dart:async';

import 'package:flutter_client/core/app_clock.dart' as clk;
import 'package:flutter/material.dart';

/// Віконце хатинки (PO 2026-12-13): краєвид за порою року й порою доби — за годинником телефона того, хто
/// дивиться (і у своєму профілі, і в профілі друга). Ліхтар світить від вечора до ранку.

enum CabinSeason { winter, spring, summer, autumn }

enum CabinDayPart { day, evening, night }

CabinSeason cabinSeasonOf(DateTime t) => switch (t.month) {
      12 || 1 || 2 => CabinSeason.winter,
      3 || 4 || 5 => CabinSeason.spring,
      6 || 7 || 8 => CabinSeason.summer,
      _ => CabinSeason.autumn,
    };

// Схід і захід сонця по місяцях (години за місцевим часом, приблизно для України).
const _sunrise = [7.9, 7.3, 6.4, 6.2, 5.2, 4.8, 5.0, 5.7, 6.5, 7.3, 7.1, 7.8];
const _sunset = [16.4, 17.2, 18.0, 19.8, 20.6, 21.1, 21.0, 20.3, 19.2, 18.0, 16.3, 16.0];

/// Пора доби: вечір — година до й після заходу (і світанок), ніч — пізніше, решта — день.
CabinDayPart cabinDayPartOf(DateTime t) {
  final h = t.hour + t.minute / 60;
  final rise = _sunrise[t.month - 1], set = _sunset[t.month - 1];
  if (h >= set + 1 || h < rise - 0.75) return CabinDayPart.night;
  if (h >= set - 1 || h < rise + 0.5) return CabinDayPart.evening;
  return CabinDayPart.day;
}

/// Ліхтар світить, щойно настає вечір, і до ранку.
bool cabinLanternLit(DateTime t) => cabinDayPartOf(t) != CabinDayPart.day;

String cabinWindowAsset(DateTime t) => 'assets/profile/window/window_${cabinSeasonOf(t).name}_${cabinDayPartOf(t).name}.webp';

/// Розмір картинки віконця (усі 12 — однакові).
const kCabinWindowAspect = 372 / 500;

/// Час для хатинки: оновлюється раз на 5 хвилин, поки хатинка на екрані (лише якщо пора доби змінилась —
/// перебудова). [clock] — для тестів і вітрини.
class CabinClock extends StatefulWidget {
  const CabinClock({super.key, this.clock, required this.builder});

  final DateTime Function()? clock;
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<CabinClock> createState() => _CabinClockState();
}

class _CabinClockState extends State<CabinClock> with WidgetsBindingObserver {
  late DateTime _now = _read();
  Timer? _timer;
  bool _visible = false;
  bool _foreground = true;

  bool _isForeground(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  DateTime _read() => (widget.clock ?? clk.clock.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
  }

  void _refresh() {
    final now = _read();
    if (cabinWindowAsset(now) != cabinWindowAsset(_now)) setState(() => _now = now);
  }

  void _sync() {
    if (!_visible || !_foreground) {
      _timer?.cancel();
      _timer = null;
    } else if (_timer == null) {
      // No stale season/day-part when returning after a long absence.
      _refresh();
      _timer = Timer.periodic(const Duration(minutes: 5), (_) => _refresh());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _isForeground(state);
    _sync();
  }

  @override
  void didUpdateWidget(CabinClock old) {
    super.didUpdateWidget(old);
    if (widget.clock != old.clock) _now = _read();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now);
}

/// Віконце: рама з краєвидом за порою року й доби.
class CabinWindow extends StatelessWidget {
  const CabinWindow({super.key, required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final asset = cabinWindowAsset(now);
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: kCabinWindowAspect,
        child: Image.asset(asset, key: ValueKey('cabin-window:$asset'), fit: BoxFit.contain, gaplessPlayback: true),
      ),
    );
  }
}
