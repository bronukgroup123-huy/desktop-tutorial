import 'dart:math' as math;

import 'package:flutter_client/features/cat/cat_brain.dart';
import 'package:flutter_client/features/cat/cat_clip.dart';
import 'package:flutter_test/flutter_test.dart';

/// Поведінка кота хатинки (PO 2026-12-16): спить біля буржуйки; три дотики будять; іде геть і повертається.
void main() {
  // маленькі кліпи: 4 кадри по 100 мс; крок проходить 40 за коло, «сідає» — 30
  CatClip clip(double moveEach, {int n = 4}) => CatClip(
        asset: 'x',
        left: -50,
        top: -80,
        width: 100,
        height: 90,
        ms: List.filled(n, 100),
        move: List.filled(n, moveEach),
      );
  final clips = {
    CatClipId.walk: clip(10),
    CatClipId.sit: clip(7.5),
    CatClipId.wash: clip(0),
    CatClipId.lie: clip(0),
    CatClipId.sleep: clip(0),
    CatClipId.stir: clip(0),
    CatClipId.wake: clip(5),
    CatClipId.meow: clip(10),
  };
  CatBrain brain() => CatBrain(
        clips: clips,
        sleepX: 500,
        exitX: 100,
        entryX: 700,
        random: math.Random(1),
        awayMin: const Duration(seconds: 1),
        awayMax: const Duration(seconds: 1),
      );

  test('спить; перші два дотики — ворушиться й спить далі, третій — прокидається', () {
    final b = brain();
    expect(b.mood, CatMood.sleeping);
    expect(b.tap(), CatTap.stir);
    expect(b.mood, CatMood.stirring);
    expect(b.pose.clip, CatClipId.stir);
    b.advance(400);
    expect(b.mood, CatMood.sleeping, reason: 'поворушився й знову спить');
    expect(b.tap(), CatTap.stir);
    expect(b.tap(), CatTap.wake);
    b.advance(1);
    expect(b.mood, CatMood.waking);
    expect(b.pose.clip, CatClipId.wake);
    expect(b.pose.x, 500, reason: 'прокидається на своєму місці');
  });

  test('дотики з довгою перервою не накопичуються', () {
    final b = brain();
    b.tap();
    b.tap();
    b.advance(7000);
    expect(b.tap(), CatTap.stir, reason: 'лічба почалась знову');
    expect(b.mood, isNot(CatMood.waking));
  });

  test('прокинувшись, іде ліворуч і зникає за краєм; нявкає від дотику на межі кроку', () {
    final b = brain();
    b
      ..tap()
      ..tap()
      ..tap();
    b.advance(400); // прокинувся (4 кадри по 5)
    expect(b.mood, CatMood.leaving);
    expect(b.pose.clip, CatClipId.walk);
    expect(b.pose.x, 480);
    expect(b.tap(), CatTap.meow);
    expect(b.tap(), CatTap.none, reason: 'вже нявкне');
    b.advance(400);
    expect(b.pose.clip, CatClipId.meow, reason: 'нявкає з пози кроку, коли коло закінчилось');
    b.advance(400);
    expect(b.pose.clip, CatClipId.walk);
    var guard = 0;
    while (b.mood == CatMood.leaving && guard++ < 200) {
      b.advance(100);
    }
    expect(b.mood, CatMood.away);
    expect(b.pose.visible, isFalse);
    expect(b.pose.x, lessThan(100));
    expect(b.tap(), CatTap.none);
  });

  test('повертається з-за краю й лягає рівно на своє місце біля буржуйки', () {
    final b = brain();
    b
      ..tap()
      ..tap()
      ..tap();
    var guard = 0;
    while (b.mood != CatMood.away && guard++ < 500) {
      b.advance(100);
    }
    b.advance(1000);
    expect(b.mood, CatMood.returning);
    expect(b.pose.visible, isTrue);
    expect(b.pose.x, greaterThanOrEqualTo(700), reason: "з'являється за правим краєм");
    final seen = <CatClipId>{};
    guard = 0;
    while (b.mood != CatMood.sleeping && guard++ < 1000) {
      b.advance(100);
      seen.add(b.pose.clip);
    }
    expect(seen, containsAll([CatClipId.sit, CatClipId.wash, CatClipId.lie, CatClipId.sleep]));
    expect(b.pose.x, closeTo(500, 0.001), reason: 'точно на місці сну');
    expect(b.pose.clip, CatClipId.sleep);
  });

  test('поки сідає чи вмивається — дотики нічого не роблять', () {
    final b = brain();
    b
      ..tap()
      ..tap()
      ..tap();
    var guard = 0;
    while (b.mood != CatMood.settling && guard++ < 2000) {
      b.advance(100);
    }
    expect(b.mood, CatMood.settling);
    expect(b.tap(), CatTap.none);
  });
}
