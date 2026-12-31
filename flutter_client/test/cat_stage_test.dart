import 'package:flutter/material.dart';
import 'package:flutter_client/features/cat/cat_clip.dart';
import 'package:flutter_client/features/cat/cat_clips.g.dart';
import 'package:flutter_client/features/cat/cat_life.dart';
import 'package:flutter_client/features/cat/cat_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Кіт на сцені кімнати (PO 2026-12-17): кіт один — у кімнаті лише тоді, коли живе тут; спить нерухомо;
/// третій дотик будить (подарунок) — і кіт іде; кіт, що йде, від дотику нявкає.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  const t0 = 1797000000000;
  var now = t0;
  late CatLife life;
  late List<Offset> woke;
  String? note;

  setUp(() {
    now = t0;
    life = CatLife(now: () => now, seed: 4);
    note = null;
  });

  Widget stage(WidgetTester tester, {CatRoom room = CatRoom.profile, bool reduce = false}) {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    woke = [];
    return MediaQuery(
      data: MediaQueryData(size: const Size(412, 900), disableAnimations: reduce),
      child: MaterialApp(
        home: Scaffold(
          body: Stack(children: [
            Positioned(
              left: 0,
              top: 300,
              width: 412,
              height: 400,
              child: CabinCatStage(
                room: room,
                life: life,
                scale: 412 * kCatScale,
                ground: 330,
                load: (_) async => throw StateError('без картинок у тесті'),
                onWake: (at) async {
                  woke.add(at);
                  return note;
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  CabinCatStageState state(WidgetTester tester) => tester.state<CabinCatStageState>(find.byType(CabinCatStage));

  Offset body(WidgetTester tester) =>
      tester.renderObject<RenderBox>(find.byType(CabinCatStage)).localToGlobal(state(tester).sleepingBody()!.center);

  Future<void> wait(WidgetTester tester, int ms) async {
    for (var left = ms; left > 0; left -= 100) {
      now += 100;
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('сплячий кіт біля буржуйки нерухомий: жодного годинника кадрів', (tester) async {
    life.debugSleepIn(CatRoom.profile, at: now);
    await tester.pumpWidget(stage(tester));
    final s = state(tester);
    expect(s.pose!.clip, CatClipId.sleep);
    final b = s.sleepingBody()!;
    expect(b.width, inInclusiveRange(412 * 0.2, 412 * 0.3), reason: 'кіт — чверть ширини');
    expect(b.right, closeTo(412 * 0.95, 4), reason: 'біля буржуйки');
    expect(b.bottom, greaterThan(330), reason: 'на підлозі');
    expect(s.ticking, isFalse);
    expect(cabinCatClock.isRunning, isFalse);
    final before = s.pose!;
    await wait(tester, 5000);
    expect((s.pose!.clip, s.pose!.frame, s.pose!.x), (before.clip, before.frame, before.x));
  });

  testWidgets('cat frame clock stops during app pause, and restarts on return', (tester) async {
    life.debugSleepIn(CatRoom.profile, at: now);
    await tester.pumpWidget(stage(tester));
    await tester.tapAt(body(tester));
    await tester.pump();
    expect(cabinCatClock.isRunning, isTrue);
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    var ticks = 0;
    void count() => ticks++;
    cabinCatClock.addListener(count);
    addTearDown(() => cabinCatClock.removeListener(count));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(milliseconds: 250));
    debugPrint('Cat clock ticks during 250 ms paused: $ticks');
    expect(ticks, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(cabinCatClock.isRunning, isTrue);
    await tester.pump(const Duration(milliseconds: 250));
    expect(ticks, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('кіт в іншій кімнаті — тут його немає', (tester) async {
    life.debugSleepIn(CatRoom.porch, at: now);
    await tester.pumpWidget(stage(tester));
    expect(state(tester).pose, isNull);
    expect(state(tester).catRect(), isNull);
  });

  testWidgets('перші два дотики — ворушиться й знову застигає; третій — прокидається, дарує (раз) і йде', (tester) async {
    life.debugSleepIn(CatRoom.profile, at: now);
    await tester.pumpWidget(stage(tester));
    final s = state(tester);
    await tester.tapAt(body(tester));
    await tester.pump();
    expect(s.pose!.clip, CatClipId.stir);
    expect(s.ticking, isTrue, reason: 'ворушиться — кадри йдуть');
    await wait(tester, 2000);
    expect(s.pose!.clip, CatClipId.sleep, reason: 'знову спить');
    expect(s.ticking, isFalse);
    await tester.tapAt(body(tester));
    await tester.pump();
    expect(woke, isEmpty);
    final at = body(tester);
    await tester.tapAt(at);
    await tester.pump();
    expect(woke, hasLength(1));
    expect((woke.single - at).distance, lessThan(40), reason: 'спори летять від кота');
    await wait(tester, 300);
    expect(s.pose!.clip, CatClipId.wake);
    // прокинувся — іде геть: за кілька десятків секунд кота в кімнаті немає
    await wait(tester, 30000);
    expect(s.pose, isNull);
    expect(life.roomAt(now), isNot(CatRoom.profile));
    expect(woke, hasLength(1));
  });

  testWidgets('дотик повз кота — не кіт; дотики з паузою понад 6 с — рахунок спочатку', (tester) async {
    life.debugSleepIn(CatRoom.profile, at: now);
    await tester.pumpWidget(stage(tester));
    final s = state(tester);
    await tester.tapAt(const Offset(40, 650));
    await tester.pump();
    expect(s.taps, 0);
    await tester.tapAt(body(tester));
    await tester.pump();
    await tester.tapAt(body(tester));
    await tester.pump();
    expect(s.taps, 2);
    await wait(tester, 7000);
    await tester.tapAt(body(tester));
    await tester.pump();
    expect(s.taps, 1);
    expect(woke, isEmpty);
  });

  testWidgets('подарунка немає — підпис над котом і зникає', (tester) async {
    note = 'Сьогодні кіт уже приніс подарунок';
    life.debugSleepIn(CatRoom.profile, at: now);
    await tester.pumpWidget(stage(tester));
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(body(tester));
      await tester.pump();
    }
    await tester.pump();
    expect(find.text('Сьогодні кіт уже приніс подарунок'), findsOneWidget);
    await wait(tester, kCatNoteFor.inMilliseconds + 200);
    expect(find.text('Сьогодні кіт уже приніс подарунок'), findsNothing);
  });

  testWidgets('кіт, що йде, від дотику раз нявкає; подарунка немає', (tester) async {
    life.debugSleepIn(CatRoom.profile, at: now);
    life.wake(CatRoom.profile, now);
    await tester.pumpWidget(stage(tester));
    final s = state(tester);
    // дочекатися кроку
    var guard = 0;
    while (s.pose?.clip != CatClipId.walk && guard++ < 200) {
      await wait(tester, 100);
    }
    expect(s.pose!.clip, CatClipId.walk);
    final r = s.catRect()!;
    final box = tester.renderObject<RenderBox>(find.byType(CabinCatStage));
    await tester.tapAt(box.localToGlobal(r.center));
    await tester.pump();
    expect(life.steps.any((x) => x.clip == CatClipId.meow), isTrue);
    guard = 0;
    while (s.pose?.clip != CatClipId.meow && guard++ < 100) {
      await wait(tester, 100);
    }
    expect(s.pose!.clip, CatClipId.meow);
    expect(woke, isEmpty);
  });

  testWidgets('кіт сам прокидається й заходить/виходить — годинник кадрів лише поки рухається', (tester) async {
    life.debugSleepIn(CatRoom.profile, at: now, forMs: 1000);
    await tester.pumpWidget(stage(tester));
    final s = state(tester);
    expect(s.ticking, isFalse);
    await wait(tester, 1500);
    expect(s.pose!.clip, CatClipId.wake, reason: 'прокинувся сам');
    expect(s.ticking, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(cabinCatClock.isRunning, isFalse, reason: 'немає сцени — годинник стоїть');
  });

  testWidgets('«Зменшити анімацію»: годинник кадрів не йде, дотики так само будять', (tester) async {
    life.debugSleepIn(CatRoom.profile, at: now);
    await tester.pumpWidget(stage(tester, reduce: true));
    final s = state(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(body(tester));
      await tester.pump();
    }
    expect(woke, hasLength(1));
    await wait(tester, 2000);
    expect(cabinCatClock.isRunning, isFalse);
    expect(s.pose, isNull, reason: 'встає й іде — без руху: просто зникає');
  });

  testWidgets('кнопка для читача екрана — на сплячому коті, не менше 48×48', (tester) async {
    final h = tester.ensureSemantics();
    life.debugSleepIn(CatRoom.profile, at: now);
    await tester.pumpWidget(stage(tester));
    expect(find.bySemanticsLabel('Кіт спить'), findsOneWidget);
    final r = tester.getRect(find.bySemanticsLabel('Кіт спить'));
    expect(r.width, greaterThanOrEqualTo(48));
    expect(r.height, greaterThanOrEqualTo(48));
    h.dispose();
  });

  test('кліпи з інструмента: стики поз і рух', () {
    expect(kCatClips.keys, containsAll(CatClipId.values));
    for (final c in kCatClips.values) {
      expect(c.ms.length, c.move.length, reason: c.asset);
      expect(c.frames, greaterThan(10), reason: c.asset);
    }
    expect(kCatClips[CatClipId.walk]!.distance, greaterThan(300));
    expect(kCatClips[CatClipId.stir]!.distance, 0);
    expect(kCatClips[CatClipId.wash]!.distance, 0);
    expect(kCatClips[CatClipId.lie]!.distance, 0);
    // прокидається на місці: рух — лише коли вже йде (останні кадри)
    final wake = kCatClips[CatClipId.wake]!;
    final firstMove = wake.move.indexWhere((m) => m > 0);
    expect(firstMove, greaterThan(wake.frames ~/ 2), reason: 'не «пролітає», поки встає');
  });
}
