import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:flutter_client/features/safety/hike/hike_geo.dart';

final class _Timespec extends Struct {
  @Long()
  external int seconds;
  @Long()
  external int nanoseconds;
}

/// CLOCK_BOOTTIME: час від увімкнення телефону разом зі сном. Переведення годинника його не змінює; `Stopwatch` не
/// підходить, бо стоїть, поки телефон спить.
const _bootClock = 7;

Duration? Function()? _openBootClock() {
  if (!Platform.isAndroid && !Platform.isLinux) return null;
  try {
    final libc = DynamicLibrary.process();
    final read = libc.lookupFunction<Int32 Function(Int32, Pointer<_Timespec>), int Function(int, Pointer<_Timespec>)>('clock_gettime');
    final malloc = libc.lookupFunction<Pointer<Void> Function(Size), Pointer<Void> Function(int)>('malloc');
    final t = malloc(sizeOf<_Timespec>()).cast<_Timespec>(); // одна комірка на весь час роботи застосунку
    if (t == nullptr) return null;
    return () => read(_bootClock, t) == 0
        ? Duration(seconds: t.ref.seconds, microseconds: t.ref.nanoseconds ~/ 1000)
        : null;
  } catch (_) {
    return null;
  }
}

final _boot = _openBootClock();

/// Час від увімкнення телефону; `null` — дізнатися не вдалося.
Duration? bootTime() => _boot?.call();

/// Час вимірів походу, на який не впливає переведення годинника телефону. Час самого виміру ([TrackPoint.t]) буває за
/// годинником телефону, а буває від супутника — після переведення змінюється лише перший.
class HikeClock {
  HikeClock({required DateTime Function() wall, required Duration? Function() boot})
      : _wall = wall,
        _boot = boot;

  final DateTime Function() _wall;
  final Duration? Function() _boot;
  ({DateTime wall, Duration boot})? _start;

  /// На скільки час вимірів відстає від нашого — звичайна затримка або різниця між супутником і годинником телефону.
  Duration _lag = Duration.zero;

  static const _noise = Duration(seconds: 5);

  /// Зараз за годинником, який був на телефоні на початку запису.
  DateTime now() {
    final boot = _boot();
    if (boot == null) return _wall();
    final start = _start ??= (wall: _wall(), boot: boot);
    return start.wall.add(boot - start.boot);
  }

  /// Той самий вимір, але з часом за годинником початку запису: увесь похід — на одній шкалі.
  TrackPoint settle(TrackPoint p) {
    final at = now(), moved = _wall().difference(at);
    var t = p.t;
    if (moved.abs() > _noise) {
      final back = p.t.subtract(moved);
      if ((at.difference(back) - _lag).abs() < (at.difference(p.t) - _lag).abs()) t = back;
    }
    _lag = at.difference(t);
    return (lat: p.lat, lng: p.lng, t: t, acc: p.acc);
  }
}
