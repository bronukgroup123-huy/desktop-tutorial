import 'dart:math' as math;

import 'cat_clip.dart';

/// Що кіт робить зараз.
enum CatMood { sleeping, stirring, waking, leaving, away, returning, settling }

/// Що сталося від дотику.
enum CatTap {
  /// Нічого (кіт зайнятий або його немає).
  none,

  /// Ворушиться, але спить далі (перший і другий дотик).
  stir,

  /// Третій дотик — прокидається (тут нараховується подарунок).
  wake,

  /// Іде — зупиниться й нявкне.
  meow,
}

/// Кадр, який треба намалювати: кліп, номер кадру, точка кота на підлозі (ref) і куди дивиться.
class CatPose {
  const CatPose(this.clip, this.frame, this.x, {required this.facingLeft, required this.visible});

  final CatClipId clip;
  final int frame;
  final double x;
  final bool facingLeft;
  final bool visible;
}

/// Поведінка кота в кімнаті (PO 2026-12-16): спить біля буржуйки; три дотики будять (перші два — лише
/// ворушиться); прокинувшись, іде геть; згодом повертається з-за буржуйки, сідає, вмивається й знову лягає спати.
/// Лише логіка — без картинок: [advance] рухає час, [tap] — дотик, [pose] — що малювати.
///
/// Кіт іде ліворуч (дзеркально): спить праворуч, біля буржуйки, виходить за лівий край.
class CatBrain {
  CatBrain({
    required this.clips,
    required this.sleepX,
    required this.exitX,
    required this.entryX,
    math.Random? random,
    this.tapWindow = const Duration(seconds: 6),
    this.awayMin = const Duration(seconds: 40),
    this.awayMax = const Duration(seconds: 90),
  }) : _random = random ?? math.Random() {
    _x = sleepX;
    _play(CatClipId.sleep, frame: _random.nextInt(clips[CatClipId.sleep]!.frames));
  }

  final Map<CatClipId, CatClip> clips;

  /// Точка сплячого кота біля буржуйки, ref.
  final double sleepX;

  /// Далі цієї точки (ліворуч) кота вже не видно — пішов.
  final double exitX;

  /// Повертаючись, кіт з'являється не ближче цієї точки (праворуч, за краєм).
  final double entryX;

  final Duration tapWindow;
  final Duration awayMin;
  final Duration awayMax;
  final math.Random _random;

  CatMood _mood = CatMood.sleeping;
  late CatClipId _clip;
  int _frame = 0;
  int _inFrame = 0;
  double _x = 0;
  int _taps = 0;
  int _sinceTap = 0;
  int _awayLeft = 0;
  int _washes = 0;
  bool _wantMeow = false;
  bool _wantWake = false;

  CatMood get mood => _mood;

  CatPose get pose => CatPose(_clip, _frame, _x, facingLeft: true, visible: _mood != CatMood.away);

  /// Скільки дотиків уже є до пробудження (0–2).
  int get taps => _taps;

  CatClip get _c => clips[_clip]!;

  void _play(CatClipId id, {int frame = 0}) {
    _clip = id;
    _frame = frame;
    _inFrame = 0;
  }

  /// Дотик до кота.
  CatTap tap() {
    switch (_mood) {
      case CatMood.sleeping:
      case CatMood.stirring:
        _taps++;
        _sinceTap = 0;
        if (_taps >= 3) {
          _taps = 0;
          _wantWake = true;
          return CatTap.wake;
        }
        if (_mood == CatMood.sleeping) {
          _mood = CatMood.stirring;
          _play(CatClipId.stir);
        }
        return CatTap.stir;
      case CatMood.leaving:
        if (_clip == CatClipId.walk && !_wantMeow) {
          _wantMeow = true;
          return CatTap.meow;
        }
        return CatTap.none;
      case CatMood.waking:
      case CatMood.away:
      case CatMood.returning:
      case CatMood.settling:
        return CatTap.none;
    }
  }

  /// Минуло [ms] мілісекунд.
  void advance(int ms) {
    if (_taps > 0) {
      _sinceTap += ms;
      if (_sinceTap > tapWindow.inMilliseconds) _taps = 0;
    }
    if (_mood == CatMood.away) {
      _awayLeft -= ms;
      if (_awayLeft <= 0) _comeBack();
      return;
    }
    // третій дотик — одразу, не чекаючи кінця дихання чи ворушіння
    if (_wantWake && (_clip == CatClipId.sleep || _clip == CatClipId.stir)) {
      _wantWake = false;
      _mood = CatMood.waking;
      _play(CatClipId.wake);
    }
    _inFrame += ms;
    var guard = 0;
    while (_inFrame >= _c.ms[_frame] && guard++ < 1000) {
      _inFrame -= _c.ms[_frame];
      _x -= _c.move[_frame];
      if (_frame + 1 < _c.frames) {
        _frame++;
      } else {
        _clipEnded();
        if (_mood == CatMood.away) return;
      }
    }
  }

  void _clipEnded() {
    switch (_clip) {
      case CatClipId.sleep:
        _play(CatClipId.sleep);
      case CatClipId.stir:
        _mood = CatMood.sleeping;
        _play(CatClipId.sleep);
      case CatClipId.wake:
        _mood = CatMood.leaving;
        _play(CatClipId.walk);
      case CatClipId.meow:
        _play(CatClipId.walk);
      case CatClipId.walk:
        if (_mood == CatMood.leaving) {
          if (_x < exitX) {
            _goAway();
          } else if (_wantMeow) {
            _wantMeow = false;
            _play(CatClipId.meow);
          } else {
            _play(CatClipId.walk);
          }
        } else {
          // повертається: ще коло чи вже сідати (кола пораховано так, щоб сісти точно на місце)
          final sit = clips[CatClipId.sit]!.distance;
          if (_x - sit <= sleepX + 1) {
            _mood = CatMood.settling;
            _play(CatClipId.sit);
          } else {
            _play(CatClipId.walk);
          }
        }
      case CatClipId.sit:
        _washes = 1 + _random.nextInt(2);
        _play(CatClipId.wash);
      case CatClipId.wash:
        if (--_washes > 0) {
          _play(CatClipId.wash);
        } else {
          _play(CatClipId.lie);
        }
      case CatClipId.lie:
        _mood = CatMood.sleeping;
        _play(CatClipId.sleep);
    }
  }

  void _goAway() {
    _mood = CatMood.away;
    _wantMeow = false;
    final span = awayMax.inMilliseconds - awayMin.inMilliseconds;
    _awayLeft = awayMin.inMilliseconds + (span > 0 ? _random.nextInt(span) : 0);
  }

  /// Повертається з-за буржуйки: стільки цілих кіл кроку, щоб після «сідає» опинитися рівно на [sleepX].
  void _comeBack() {
    final loop = clips[CatClipId.walk]!.distance;
    final sit = clips[CatClipId.sit]!.distance;
    final start = sleepX + sit;
    final loops = math.max(1, ((entryX - start) / loop).ceil());
    _x = start + loops * loop;
    _mood = CatMood.returning;
    _play(CatClipId.walk);
  }
}
