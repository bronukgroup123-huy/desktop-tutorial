import 'dart:ffi';
import 'dart:io' show File, Platform;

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

/// Номер цього ввімкнення телефону: після перезавантаження — інший. `null` — дізнатися не вдалося.
String? bootId() => _bootId;

final String? _bootId = () {
  try {
    final id = File('/proc/sys/kernel/random/boot_id').readAsStringSync().trim();
    return id.isEmpty ? null : id;
  } catch (_) {
    return null;
  }
}();

/// Час вимірів походу, на який не впливає переведення годинника телефону. Час самого виміру ([TrackPoint.t]) буває за
/// годинником телефону, а буває від супутника — після переведення змінюється лише перший.
///
/// Відлік зберігається разом із походом ([toJson]): після перезапуску застосунку нові виміри лягають на ту саму шкалу,
/// а час давніх не змінюється. Телефон перезавантажили — шкалу продовжує його годинник, але ніколи не назад.
class HikeClock {
  HikeClock({
    required DateTime Function() wall,
    required Duration? Function() boot,
    String? Function() id = bootId,
    Object? saved,
  })  : _wall = wall,
        _boot = boot,
        _id = id,
        _saved = _Saved.parse(saved) {
    _lag = _saved?.lag ?? Duration.zero;
  }

  final DateTime Function() _wall;
  final Duration? Function() _boot;
  final String? Function() _id;
  final _Saved? _saved;
  ({DateTime wall, Duration boot})? _start;
  bool _resumed = false;

  /// На скільки час вимірів відстає від нашого — звичайна затримка або різниця між супутником і годинником телефону.
  late Duration _lag;

  static const _noise = Duration(seconds: 5);

  /// Час від увімкнення телефону відомий: вік вимірів не залежить від годинника, який можна перевести.
  bool get steady => _boot() != null;

  /// Відлік попереднього запуску застосунку триває без перерви: телефон не перезавантажували.
  bool get resumed {
    now();
    return _resumed;
  }

  /// Зараз за годинником, який був на телефоні на початку запису.
  DateTime now() {
    final boot = _boot();
    if (boot == null) return _wall();
    final start = _start ??= _begin(boot);
    return start.wall.add(boot - start.boot);
  }

  ({DateTime wall, Duration boot}) _begin(Duration boot) {
    final s = _saved;
    if (s == null) return (wall: _wall(), boot: boot);
    _resumed = s.id != null && s.id == _id() && boot >= s.boot;
    if (_resumed) return (wall: s.at, boot: s.boot);
    final at = _wall().subtract(s.moved);
    return (wall: at.isBefore(s.at) ? s.at : at, boot: boot);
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

  /// Відлік на цю мить; `null` — зберігати нічого.
  Map<String, Object?>? toJson() {
    final boot = _boot();
    if (boot == null) return null;
    final at = now();
    return {
      'at': at.millisecondsSinceEpoch,
      'boot': boot.inMilliseconds,
      'boot_id': _id(),
      'moved': _wall().difference(at).inMilliseconds,
      'lag': _lag.inMilliseconds,
    };
  }
}

/// Відлік, збережений попереднім запуском: [at] на шкалі походу відповідає [boot] від увімкнення телефону; [moved] — на
/// скільки годинник телефону тоді відрізнявся від шкали.
class _Saved {
  const _Saved(this.at, this.boot, this.id, this.moved, this.lag);

  final DateTime at;
  final Duration boot;
  final String? id;
  final Duration moved;
  final Duration lag;

  static _Saved? parse(Object? j) {
    if (j is! Map) return null;
    final at = j['at'], boot = j['boot'], moved = j['moved'], lag = j['lag'], id = j['boot_id'];
    if (at is! int || boot is! int || moved is! int || lag is! int) return null;
    return _Saved(DateTime.fromMillisecondsSinceEpoch(at), Duration(milliseconds: boot), id is String ? id : null,
        Duration(milliseconds: moved), Duration(milliseconds: lag));
  }
}
