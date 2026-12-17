import 'package:flutter_client/features/cat/cat_clip.dart';
import 'package:flutter_client/features/cat/cat_clips.g.dart';
import 'package:flutter_client/features/cat/cat_life.dart';
import 'package:flutter_test/flutter_test.dart';

/// Життя кота (PO 2026-12-17): один кіт, лише в одній кімнаті; спить нерухомо; живе сам — спить, ходить, сидить;
/// подарунок — лише коли розбудили (і тоді він іде в іншу кімнату); кіт, що йде, від дотику нявкає.
void main() {
  const t0 = 1797000000000; // грудень 2026
  var now = t0;
  CatLife life({int seed = 7}) => CatLife(now: () => now, seed: seed);

  setUp(() => now = t0);

  double visibleCenter(CatPose p) {
    const mid = (193.0 + 608.4) / 2;
    return p.facingLeft ? p.x - mid : p.x + mid;
  }

  test('спершу кіт уже спить — в одній кімнаті, нерухомо', () {
    final l = life();
    final rooms = [for (final r in CatRoom.values) if (l.poseAt(r, now) != null) r];
    expect(rooms, hasLength(1));
    final p = l.poseAt(rooms.single, now)!;
    expect(p.clip, CatClipId.sleep);
    // через 30 с — той самий кадр і місце: сон нерухомий
    final later = l.poseAt(rooms.single, now + 30000)!;
    expect((later.clip, later.frame, later.x), (p.clip, p.frame, p.x));
    expect(l.animatingIn(rooms.single, now), isFalse, reason: 'годинник кадрів не потрібен');
  });

  test('шість годин життя: завжди не більше однієї кімнати; спить, ходить, сидить — збалансовано', () {
    for (final seed in [1, 2, 3]) {
      final l = life(seed: seed);
      final time = <String, int>{'sleep': 0, 'sit': 0, 'walk': 0, 'away': 0};
      final visits = <CatRoom>{};
      CatRoom? prev;
      var moves = 0;
      const step = 500;
      for (var t = t0; t < t0 + 6 * 3600 * 1000; t += step) {
        final here = [for (final r in CatRoom.values) if (l.poseAt(r, t) != null) r];
        expect(here.length, lessThanOrEqualTo(1), reason: 'кіт один');
        final s = l.stepAt(t);
        if (s.away) {
          time['away'] = time['away']! + step;
        } else if (s.sleeping) {
          time['sleep'] = time['sleep']! + step;
        } else if (s.clip == CatClipId.walk || s.clip == CatClipId.wake || s.clip == CatClipId.meow) {
          time['walk'] = time['walk']! + step;
        } else {
          time['sit'] = time['sit']! + step;
        }
        if (here.isNotEmpty) {
          visits.add(here.single);
          if (prev != null && here.single != prev) moves++;
          prev = here.single;
        }
      }
      final total = time.values.fold(0, (a, b) => a + b);
      double part(String k) => time[k]! / total;
      expect(visits, CatRoom.values.toSet(), reason: 'буває в усіх трьох кімнатах (seed $seed)');
      expect(moves, greaterThan(15), reason: 'переходить між кімнатами (seed $seed)');
      expect(part('sleep'), inInclusiveRange(0.45, 0.8), reason: 'спить ($seed): $time');
      expect(part('sit'), greaterThan(0.06), reason: 'сидить, вмивається ($seed): $time');
      expect(part('walk'), greaterThan(0.02), reason: 'ходить ($seed): $time');
    }
  });

  test('спить лише на підлозі кімнати; заходить і виходить за край', () {
    final l = life(seed: 5);
    final t1 = t0 + 3 * 3600 * 1000;
    l.stepAt(t1);
    for (final s in l.steps) {
      if (s.sleeping) {
        final plan = kCatRooms[s.room]!;
        final c = visibleCenter(CatPose(CatClipId.sleep, 0, s.x, facingLeft: s.facingLeft));
        expect(c, inInclusiveRange(plan.minCenter - 1, plan.maxCenter + 1));
      }
    }
    // перед дорогою — крок, що закінчується за краєм; після дороги — перший крок з-за краю
    final walk = kCatClips[CatClipId.walk]!;
    final steps = l.steps;
    for (var i = 1; i < steps.length - 1; i++) {
      if (!steps[i].away) continue;
      final before = steps[i - 1];
      final endX = before.x + (before.facingLeft ? -walk.distance : walk.distance);
      expect(before.facingLeft ? endX - walk.left <= 0 : endX + walk.left >= kCatRoomWidth, isTrue, reason: 'пішов за край');
      final after = steps[i + 1];
      expect(after.clip, CatClipId.walk);
      expect(after.room, isNot(before.room), reason: 'в іншу кімнату');
      final hidden = after.facingLeft ? after.x - walk.left - walk.width >= kCatRoomWidth : after.x + walk.left + walk.width <= 0;
      expect(hidden, isTrue, reason: 'з-за краю');
    }
  });

  test('розбудили — прокидається й іде в іншу кімнату; не спить — будити нічого', () {
    final l = life();
    final room = CatRoom.values.firstWhere((r) => l.poseAt(r, now) != null);
    expect(l.wake(CatRoom.values.firstWhere((r) => r != room), now), isFalse, reason: 'кота там немає');
    expect(l.wake(room, now), isTrue);
    expect(l.poseAt(room, now + 100)!.clip, CatClipId.wake);
    expect(l.wake(room, now + 100), isFalse, reason: 'вже не спить');
    // далі — лише крок до краю й дорога, без «вмощується знову» в цій кімнаті
    var t = now;
    while (!l.stepAt(t).away) {
      final s = l.stepAt(t);
      expect(s.room, room);
      expect([CatClipId.wake, CatClipId.walk, CatClipId.meow], contains(s.clip));
      t = s.end;
    }
    final next = l.stepAt(l.stepAt(t).end);
    expect(next.room, isNot(room));
  });

  test('дотик до кота, що йде, — раз нявкає; решта розкладу зсувається, сідає на підлозі', () {
    final l = life(seed: 11);
    // знайти момент, коли кіт іде кімнатою (ще не останнє коло)
    var t = now;
    CatStep? s;
    for (; t < now + 3 * 3600 * 1000; t += 250) {
      final x = l.stepAt(t);
      final i = l.steps.indexOf(x);
      if (x.clip == CatClipId.walk && i + 1 < l.steps.length && l.steps[i + 1].clip == CatClipId.walk) {
        s = x;
        break;
      }
    }
    expect(s, isNotNull);
    final room = s!.room!;
    expect(l.meow(room, t), isTrue);
    expect(l.meow(room, t + 10), isFalse, reason: 'раз за прогулянку');
    final meow = l.stepAt(s.end);
    expect(meow.clip, CatClipId.meow);
    // розклад суцільний: кожен крок починається там, де закінчився попередній
    for (var i = 1; i < l.steps.length; i++) {
      expect(l.steps[i].start, l.steps[i - 1].end);
    }
  });

  test('збереження: після перезапуску — той самий кіт там само', () {
    final a = life(seed: 3);
    a.stepAt(now + 20 * 60 * 1000);
    final saved = a.toJsonString();
    final b = CatLife(now: () => now, store: _Mem(saved));
    return b.restore().then((_) {
      for (var t = now; t < now + 15 * 60 * 1000; t += 777) {
        for (final r in CatRoom.values) {
          final pa = a.poseAt(r, t), pb = b.poseAt(r, t);
          expect(pb?.clip, pa?.clip);
          expect(pb?.frame, pa?.frame);
          expect(pb?.x, pa?.x);
        }
      }
    });
  });

  test('застосунок довго закритий — кіт просто спить у якійсь кімнаті', () {
    final l = life();
    l.stepAt(now);
    now += 2 * 24 * 3600 * 1000;
    final here = [for (final r in CatRoom.values) if (l.poseAt(r, now) != null) r];
    expect(here, hasLength(1));
    expect(l.poseAt(here.single, now)!.clip, CatClipId.sleep);
    expect(l.steps.length, lessThan(80), reason: 'не прокручує дві доби кроків');
  });

  test('«Зменшити анімацію»: той, що йде, — не видно; сідає / вмивається — сидить', () {
    final l = life(seed: 9);
    var sawHidden = false, sawSitting = false;
    for (var t = now; t < now + 3 * 3600 * 1000; t += 500) {
      final s = l.stepAt(t);
      if (s.away) continue;
      final p = l.poseAt(s.room!, t, still: true);
      if (s.clip == CatClipId.walk) {
        expect(p, isNull);
        sawHidden = true;
      }
      if (s.clip == CatClipId.wash) {
        expect(p!.clip, CatClipId.sit);
        expect(p.frame, kCatClips[CatClipId.sit]!.frames - 1);
        sawSitting = true;
      }
    }
    expect(sawHidden && sawSitting, isTrue);
  });
}

class _Mem implements CatLifeStore {
  _Mem(this.value);
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String v) async => value = v;
}
