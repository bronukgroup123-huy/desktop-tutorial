import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cat_clip.dart';
import 'cat_clips.g.dart';

/// Кімнати, де живе кіт (PO 2026-12-17: поки три).
enum CatRoom { profile, porch, library }

/// Кімната в одиницях ролика (ref): ширина й де може лежати сплячий кіт (середина видимої частини).
/// Розмір кота в усіх кімнатах однаковий (чверть ширини), тож ширина кімнати — 1 / 0,00058 ref.
class CatRoomPlan {
  const CatRoomPlan({required this.minCenter, required this.maxCenter, required this.home, this.width = kCatRoomWidth});

  final double width;
  final double minCenter;
  final double maxCenter;

  /// Улюблене місце: біля буржуйки, на килимку перед дверима, на плетеному килимку.
  final double home;
}

/// Скільки пікселів екрана на одиницю ролика — на одиницю ширини кімнати.
const kCatScale = 0.00058;
const kCatRoomWidth = 1 / kCatScale;

const kCatRooms = <CatRoom, CatRoomPlan>{
  // біля буржуйки праворуч (правий край сплячого — 0,95 ширини)
  CatRoom.profile: CatRoomPlan(minCenter: 330, maxCenter: 1431, home: 1431),
  // на килимку перед дверима
  CatRoom.porch: CatRoomPlan(minCenter: 300, maxCenter: 1430, home: 491),
  // посередині плетеного килимка під шафою
  CatRoom.library: CatRoomPlan(minCenter: 300, maxCenter: 1430, home: 879),
};

/// Кадр, який треба намалювати: кліп, номер кадру, точка кота на підлозі (ref) і куди дивиться.
@immutable
class CatPose {
  const CatPose(this.clip, this.frame, this.x, {required this.facingLeft});

  final CatClipId clip;
  final int frame;
  final double x;
  final bool facingLeft;
}

/// Відрізок життя кота: кліп від початку до кінця, або один нерухомий кадр ([hold]) якийсь час,
/// або «у дорозі» між кімнатами ([room] == null).
@immutable
class CatStep {
  const CatStep({
    required this.start,
    required this.dur,
    required this.episode,
    this.room,
    this.clip,
    this.x = 0,
    this.facingLeft = false,
    this.hold,
  });

  /// Мілісекунди від епохи.
  final int start;
  final int dur;
  final int episode;
  final CatRoom? room;
  final CatClipId? clip;
  final double x;
  final bool facingLeft;
  final int? hold;

  int get end => start + dur;
  bool get away => room == null;
  bool get sleeping => clip == CatClipId.sleep && hold != null;
  bool get still => hold != null || away;

  CatStep copy({int? start, double? x, int? episode}) => CatStep(
        start: start ?? this.start,
        dur: dur,
        episode: episode ?? this.episode,
        room: room,
        clip: clip,
        x: x ?? this.x,
        facingLeft: facingLeft,
        hold: hold,
      );

  Map<String, Object?> toJson() => {
        's': start,
        'd': dur,
        'e': episode,
        if (room != null) 'r': room!.name,
        if (clip != null) 'c': clip!.name,
        'x': x,
        'l': facingLeft,
        if (hold != null) 'h': hold,
      };

  static CatStep fromJson(Map<String, Object?> j) => CatStep(
        start: j['s']! as int,
        dur: j['d']! as int,
        episode: j['e']! as int,
        room: j['r'] == null ? null : CatRoom.values.byName(j['r']! as String),
        clip: j['c'] == null ? null : CatClipId.values.byName(j['c']! as String),
        x: (j['x']! as num).toDouble(),
        facingLeft: j['l']! as bool,
        hold: j['h'] as int?,
      );
}

/// Де зберегти життя кота між запусками.
abstract class CatLifeStore {
  Future<String?> read();
  Future<void> write(String value);
}

class _PrefsStore implements CatLifeStore {
  static const _key = 'cat_life_v1';

  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String value) async => (await SharedPreferences.getInstance()).setString(_key, value);
}

/// Життя кота (PO 2026-12-17): кіт один і завжди лише в одній кімнаті; живе сам — спить (нерухомо),
/// прокидається, проходиться, сідає, вмивається, лягає, іде в іншу кімнату. Розклад залежить лише від часу,
/// тож відкрита вкладка показує, що кіт робить саме зараз, а після перезапуску він там, де мав би бути.
///
/// Втручаються лише дотики: третій дотик до сплячого будить його (і він іде в іншу кімнату), дотик до кота,
/// що йде, — він раз нявкає.
class CatLife extends ChangeNotifier {
  CatLife({int Function()? now, int? seed, CatLifeStore? store, this.clips = kCatClips})
      : _now = now ?? (() => clock.now().millisecondsSinceEpoch),
        _seed = seed ?? math.Random().nextInt(1 << 30),
        _store = store;

  /// Спільне життя на весь застосунок (зберігається між запусками).
  static CatLife get instance => _override ?? (_shared ??= CatLife(store: _PrefsStore())..restore());
  static CatLife? _shared;
  static CatLife? _override;

  /// Для тестів: своє життя з керованим часом.
  @visibleForTesting
  static set debugInstance(CatLife? life) => _override = life;

  final Map<CatClipId, CatClip> clips;
  final int Function() _now;
  final CatLifeStore? _store;
  int _seed;
  final List<CatStep> _steps = [];
  int _episode = 0;

  /// Скільки вперед розписано життя.
  static const _ahead = 10 * 60 * 1000;

  /// Після довгої відсутності (застосунок закрито) — не прокручуємо кожен крок, а починаємо зі сну.
  static const _gapReset = 2 * 60 * 60 * 1000;

  int now() => _now();

  /// Для тестів і налагодження.
  List<CatStep> get steps => List.unmodifiable(_steps);

  CatClip _c(CatClipId id) => clips[id]!;

  // ---------- збереження ----------

  /// Поки читаємо збережене — нічого не записуємо (інакше чистий аркуш перезапише кота з минулого запуску).
  bool _restoring = false;

  Future<void> restore() async {
    final store = _store;
    if (store == null) return;
    _restoring = true;
    try {
      final raw = await store.read();
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, Object?>;
      final steps = (j['steps']! as List).map((e) => CatStep.fromJson((e as Map).cast<String, Object?>())).toList();
      if (steps.isEmpty) return;
      _seed = j['seed']! as int;
      _episode = j['episode']! as int;
      _steps
        ..clear()
        ..addAll(steps);
      notifyListeners();
    } catch (_) {
      // зіпсоване збереження — живемо з чистого аркуша
    } finally {
      _restoring = false;
    }
  }

  String toJsonString() => jsonEncode({'seed': _seed, 'episode': _episode, 'steps': [for (final s in _steps) s.toJson()]});

  void _save() {
    final store = _store;
    if (store == null || _restoring) return;
    store.write(toJsonString()).catchError((_) {});
  }

  // ---------- розклад ----------

  /// Крок, що триває в момент [t] (розклад дописується за потреби).
  CatStep stepAt(int t) {
    _ensure(t);
    // з кінця: зазвичай питають про «зараз»
    for (var i = _steps.length - 1; i >= 0; i--) {
      if (_steps[i].start <= t) return _steps[i];
    }
    return _steps.first;
  }

  int _indexAt(int t) {
    _ensure(t);
    for (var i = _steps.length - 1; i >= 0; i--) {
      if (_steps[i].start <= t) return i;
    }
    return 0;
  }

  /// Де кіт у момент [t] (null — у дорозі між кімнатами).
  CatRoom? roomAt(int t) => stepAt(t).room;

  /// Коли закінчиться поточний крок.
  int nextChange(int t) => stepAt(t).end;

  void _ensure(int t) {
    if (_steps.isEmpty || t - _steps.last.end > _gapReset) {
      _fresh(t);
    }
    var changed = false;
    while (_steps.last.end < t + _ahead) {
      _nextEpisode();
      changed = true;
    }
    // старе вже не потрібне
    final keepFrom = t - 60 * 1000;
    while (_steps.length > 2 && _steps[1].end < keepFrom) {
      _steps.removeAt(0);
      changed = true;
    }
    if (changed) _save();
  }

  math.Random get _rng => math.Random(_seed * 7919 + _episode);

  /// Видима середина сплячого кота ↔ точка кота.
  double _center(double x, bool left) {
    final mid = (kCatSleepSpan.$1 + kCatSleepSpan.$2) / 2;
    return left ? x - mid : x + mid;
  }

  double _anchor(double center, bool left) {
    final mid = (kCatSleepSpan.$1 + kCatSleepSpan.$2) / 2;
    return left ? center + mid : center - mid;
  }

  /// Сон — 1,5–4 хв (PO 2026-12-17: збалансовано — і спить, і ходить, і сидить).
  int _sleepMs(math.Random r) => (90 + r.nextInt(150)) * 1000;

  /// Перший запуск або після довгої відсутності: кіт уже спить у якійсь кімнаті.
  void _fresh(int t) {
    _steps.clear();
    _episode++;
    final r = _rng;
    final room = CatRoom.values[r.nextInt(CatRoom.values.length)];
    final plan = kCatRooms[room]!;
    final left = r.nextBool();
    final center = r.nextDouble() < 0.6 ? plan.home : plan.minCenter + r.nextDouble() * (plan.maxCenter - plan.minCenter);
    final slept = r.nextInt(60 * 1000);
    _steps.add(CatStep(
      start: t - slept,
      dur: _sleepMs(r) + slept,
      episode: _episode,
      room: room,
      clip: CatClipId.sleep,
      hold: 0,
      x: _anchor(center, left),
      facingLeft: left,
    ));
  }

  void _nextEpisode() {
    final last = _steps.last;
    if (last.away) {
      _arrive(last.end, from: last.x.round());
    } else {
      _wakeUp(last.end, leave: false);
    }
  }

  /// Крок за кроком: додає кліп від [t], повертає кінець і нову точку.
  (int, double) _play(List<CatStep> out, int t, CatRoom room, CatClipId id, double x, bool left) {
    final c = _c(id);
    out.add(CatStep(start: t, dur: c.totalMs, episode: _episode, room: room, clip: id, x: x, facingLeft: left));
    return (t + c.totalMs, x + (left ? -c.distance : c.distance));
  }

  /// Сідає (з кроку), сидить, вмивається, лягає й засинає.
  int _settle(List<CatStep> out, int t, CatRoom room, double x, bool left, math.Random r) {
    var (tt, xx) = _play(out, t, room, CatClipId.sit, x, left);
    final sit = _c(CatClipId.sit);
    final still = (4 + r.nextInt(9)) * 1000;
    out.add(CatStep(start: tt, dur: still, episode: _episode, room: room, clip: CatClipId.sit, hold: sit.frames - 1, x: xx, facingLeft: left));
    tt += still;
    for (var i = 1 + r.nextInt(2); i > 0; i--) {
      (tt, _) = _play(out, tt, room, CatClipId.wash, xx, left);
    }
    (tt, _) = _play(out, tt, room, CatClipId.lie, xx, left);
    final sleep = _sleepMs(r);
    out.add(CatStep(start: tt, dur: sleep, episode: _episode, room: room, clip: CatClipId.sleep, hold: 0, x: xx, facingLeft: left));
    return tt + sleep;
  }

  /// Заходить у кімнату з-за краю, іде до місця, сідає… засинає.
  void _arrive(int t, {required int from}) {
    _episode++;
    final r = _rng;
    final rooms = [for (final room in CatRoom.values) if (room.index != from) room];
    final room = rooms[r.nextInt(rooms.length)];
    final plan = kCatRooms[room]!;
    final fromLeft = r.nextBool();
    final left = !fromLeft;
    final center = r.nextDouble() < 0.6 ? plan.home : plan.minCenter + r.nextDouble() * (plan.maxCenter - plan.minCenter);
    final dest = _anchor(center, left);
    final walk = _c(CatClipId.walk);
    final sit = _c(CatClipId.sit).distance;
    // з-за краю: полотно кроку повністю поза кімнатою
    double startFor(int n) => left ? dest + sit + n * walk.distance : dest - sit - n * walk.distance;
    bool hidden(double x) => left ? x - walk.left - walk.width >= plan.width : x + walk.left + walk.width <= 0;
    var n = 0;
    while (!hidden(startFor(n))) {
      n++;
    }
    final out = <CatStep>[];
    var x = startFor(n);
    var tt = t;
    for (var i = 0; i < n; i++) {
      (tt, x) = _play(out, tt, room, CatClipId.walk, x, left);
    }
    _settle(out, tt, room, x, left, r);
    _steps.addAll(out);
  }

  /// Прокидається: проходиться кімнатою й знову вмощується — або (немає куди / [leave]) іде в іншу кімнату.
  void _wakeUp(int t, {required bool leave}) {
    final sleep = _steps.last;
    final room = sleep.room!;
    final plan = kCatRooms[room]!;
    _episode++;
    final r = _rng;
    final left = sleep.facingLeft;
    final walk = _c(CatClipId.walk);
    final out = <CatStep>[];
    var (tt, x) = _play(out, t, room, CatClipId.wake, sleep.x, left);
    final strolls = _steps.reversed.takeWhile((s) => s.room == room).where((s) => s.clip == CatClipId.wake).length;
    if (!leave && strolls < 2 && r.nextDouble() < 0.6) {
      final sit = _c(CatClipId.sit).distance;
      final fits = [
        for (var n = 0; n <= 3; n++)
          if (_center(x + (left ? -1 : 1) * (n * walk.distance + sit), left) case final c when c >= plan.minCenter && c <= plan.maxCenter) n,
      ];
      if (fits.isNotEmpty) {
        final n = fits[r.nextInt(fits.length)];
        for (var i = 0; i < n; i++) {
          (tt, x) = _play(out, tt, room, CatClipId.walk, x, left);
        }
        _settle(out, tt, room, x, left, r);
        _steps.addAll(out);
        return;
      }
    }
    // іде геть — за край кімнати
    bool gone(double x) => left ? x - walk.left <= 0 : x + walk.left >= plan.width;
    while (!gone(x)) {
      (tt, x) = _play(out, tt, room, CatClipId.walk, x, left);
    }
    // у дорозі; x — звідки (номер кімнати), щоб не повернутися туди ж
    out.add(CatStep(start: tt, dur: (30 + r.nextInt(60)) * 1000, episode: _episode, x: room.index.toDouble()));
    _steps.addAll(out);
  }

  /// Для тестів і знімків екрана: кіт зараз спить у [room] (на улюбленому місці або [center]).
  @visibleForTesting
  void debugSleepIn(CatRoom room, {required int at, bool facingLeft = true, double? center, int forMs = 3 * 60 * 1000}) {
    _steps.clear();
    _episode++;
    final plan = kCatRooms[room]!;
    _steps.add(CatStep(
      start: at,
      dur: forMs,
      episode: _episode,
      room: room,
      clip: CatClipId.sleep,
      hold: 0,
      x: _anchor(center ?? plan.home, facingLeft),
      facingLeft: facingLeft,
    ));
    notifyListeners();
  }

  // ---------- що малювати ----------

  /// Що кіт робить у кімнаті [room] у момент [t]; null — кота тут немає.
  /// [still] («зменшити анімацію»): без руху — кіт, що йде, не видно; сідає, вмивається, лягає — сидить.
  CatPose? poseAt(CatRoom room, int t, {bool still = false}) {
    final s = stepAt(t);
    if (s.room != room || s.clip == null) return null;
    final c = _c(s.clip!);
    if (s.hold != null) return CatPose(s.clip!, s.hold!, s.x, facingLeft: s.facingLeft);
    if (still) {
      switch (s.clip!) {
        case CatClipId.walk || CatClipId.wake || CatClipId.meow:
          return null;
        case CatClipId.sit:
          return CatPose(CatClipId.sit, c.frames - 1, s.x + (s.facingLeft ? -c.distance : c.distance), facingLeft: s.facingLeft);
        case CatClipId.wash || CatClipId.lie:
          final sit = _c(CatClipId.sit);
          return CatPose(CatClipId.sit, sit.frames - 1, s.x, facingLeft: s.facingLeft);
        case CatClipId.sleep || CatClipId.stir:
          return CatPose(CatClipId.sleep, 0, s.x, facingLeft: s.facingLeft);
      }
    }
    var e = t - s.start;
    var x = s.x;
    var f = 0;
    while (f < c.frames - 1 && e >= c.ms[f]) {
      e -= c.ms[f];
      x += s.facingLeft ? -c.move[f] : c.move[f];
      f++;
    }
    return CatPose(s.clip!, f, x, facingLeft: s.facingLeft);
  }

  /// Чи кіт у [room] зараз рухається (потрібні кадри) — інакше годинник кадрів не потрібен.
  bool animatingIn(CatRoom room, int t) {
    final s = stepAt(t);
    return s.room == room && !s.still;
  }

  // ---------- дотики ----------

  /// Третій дотик до сплячого: прокидається й іде в іншу кімнату. false — кіт не спить у [room].
  bool wake(CatRoom room, int t) {
    final i = _indexAt(t);
    final s = _steps[i];
    if (s.room != room || !s.sleeping) return false;
    _steps
      ..removeRange(i + 1, _steps.length)
      ..[i] = CatStep(start: s.start, dur: math.max(0, t - s.start), episode: s.episode, room: room, clip: CatClipId.sleep, hold: 0, x: s.x, facingLeft: s.facingLeft);
    _wakeUp(t, leave: true);
    _ensure(t);
    _save();
    notifyListeners();
    return true;
  }

  /// Дотик до кота, що йде: після цього кола кроку зупиниться й нявкне (раз за прогулянку).
  /// false — кіт не йде або вже нявкав.
  bool meow(CatRoom room, int t) {
    final i = _indexAt(t);
    final s = _steps[i];
    if (s.room != room || s.clip != CatClipId.walk) return false;
    if (_steps.any((o) => o.episode == s.episode && o.clip == CatClipId.meow)) return false;
    final meow = _c(CatClipId.meow);
    final walk = _c(CatClipId.walk);
    final dir = s.facingLeft ? -1.0 : 1.0;
    // наступні кроки цієї прогулянки: нявкання замість одного кола кроку (якщо є) — кіт сяде майже там само
    final rest = <CatStep>[];
    var j = i + 1;
    while (j < _steps.length && _steps[j].episode == s.episode && !_steps[j].away) {
      rest.add(_steps[j]);
      j++;
    }
    final spare = rest.indexWhere((o) => o.clip == CatClipId.walk);
    var dx = meow.distance;
    if (spare >= 0) {
      rest.removeAt(spare);
      dx -= walk.distance;
    }
    // не сідати за краєм кімнати
    final plan = kCatRooms[room]!;
    final seat = rest.where((o) => o.sleeping).firstOrNull;
    if (seat != null) {
      final c = _center(seat.x + dir * dx, s.facingLeft);
      if (c < plan.minCenter - 120 || c > plan.maxCenter + 120) return false;
    }
    final m = CatStep(start: s.end, dur: meow.totalMs, episode: s.episode, room: room, clip: CatClipId.meow, x: s.x + dir * walk.distance, facingLeft: s.facingLeft);
    final shifted = <CatStep>[m];
    var tt = m.end;
    for (final o in rest) {
      shifted.add(o.copy(start: tt, x: o.x + dir * dx));
      tt += o.dur;
    }
    // решта розкладу зсувається в часі
    final later = <CatStep>[];
    for (var k = j; k < _steps.length; k++) {
      later.add(_steps[k].copy(start: tt));
      tt += _steps[k].dur;
    }
    _steps
      ..removeRange(i + 1, _steps.length)
      ..addAll(shifted)
      ..addAll(later);
    _save();
    notifyListeners();
    return true;
  }
}
