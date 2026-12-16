import 'package:flutter/material.dart';
import 'package:flutter_client/features/cat/cat_brain.dart';
import 'package:flutter_client/features/cat/cat_clip.dart';
import 'package:flutter_client/features/cat/cat_clips.g.dart';
import 'package:flutter_client/features/cat/cat_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Кіт на сцені кімнати (PO 2026-12-16): три дотики будять, подарунок — від кота; дотики повз кота — не його.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late List<Offset> woke;
  String? note;

  Widget stage(WidgetTester tester, {bool reduce = false}) {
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
                scale: 412 * 0.00058,
                ground: 330,
                sleepRight: 412 * 0.95,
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

  Offset catCenter(WidgetTester tester) {
    final s = tester.state<CabinCatStageState>(find.byType(CabinCatStage));
    return tester.renderObject<RenderBox>(find.byType(CabinCatStage)).localToGlobal(s.catRect()!.center);
  }

  testWidgets('сплячий кіт — праворуч, біля буржуйки, на підлозі', (tester) async {
    await tester.pumpWidget(stage(tester));
    final s = tester.state<CabinCatStageState>(find.byType(CabinCatStage));
    final r = s.catRect()!;
    expect(s.brain!.mood, CatMood.sleeping);
    expect(s.brain!.pose.clip, CatClipId.sleep);
    final sleepSpan = (kCatSleepSpan.$2 - kCatSleepSpan.$1) * 412 * 0.00058;
    expect(sleepSpan, inInclusiveRange(412 * 0.2, 412 * 0.3), reason: 'кіт — чверть ширини');
    expect(r.right, lessThanOrEqualTo(412 + 20));
    expect(r.bottom, greaterThan(330), reason: 'стоїть на підлозі');
  });

  testWidgets('перші два дотики — ворушиться; третій — прокидається й дарує (раз)', (tester) async {
    await tester.pumpWidget(stage(tester));
    final s = tester.state<CabinCatStageState>(find.byType(CabinCatStage));
    await tester.tapAt(catCenter(tester));
    await tester.pump();
    expect(s.brain!.mood, CatMood.stirring);
    await tester.tapAt(catCenter(tester));
    await tester.pump();
    expect(woke, isEmpty);
    final at = catCenter(tester);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 100));
    expect(woke, hasLength(1));
    expect((woke.single - at).distance, lessThan(80), reason: 'спори летять від кота');
    expect(s.brain!.mood, CatMood.waking);
    // ще дотики, поки прокидається — нового подарунка немає
    await tester.tapAt(catCenter(tester));
    await tester.pump(const Duration(milliseconds: 100));
    expect(woke, hasLength(1));
  });

  testWidgets('дотик повз кота — не кіт', (tester) async {
    await tester.pumpWidget(stage(tester));
    final s = tester.state<CabinCatStageState>(find.byType(CabinCatStage));
    await tester.tapAt(const Offset(40, 650));
    await tester.pump();
    expect(s.brain!.mood, CatMood.sleeping);
    expect(s.brain!.taps, 0);
  });

  testWidgets('подарунка немає — підпис над котом і зникає', (tester) async {
    note = 'Сьогодні кіт уже приніс подарунок';
    await tester.pumpWidget(stage(tester));
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(catCenter(tester));
      await tester.pump();
    }
    await tester.pump();
    expect(find.text('Сьогодні кіт уже приніс подарунок'), findsOneWidget);
    await tester.pump(kCatNoteFor + const Duration(milliseconds: 100));
    expect(find.text('Сьогодні кіт уже приніс подарунок'), findsNothing);
    note = null;
  });

  testWidgets('кіт іде, поки годинник іде; «зменшити анімацію» — стоїть', (tester) async {
    await tester.pumpWidget(stage(tester));
    final s = tester.state<CabinCatStageState>(find.byType(CabinCatStage));
    expect(cabinCatClock.isRunning, isTrue);
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(catCenter(tester));
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 1));
    expect(s.brain!.pose.clip, CatClipId.wake);
    await tester.pumpWidget(const SizedBox());
    expect(cabinCatClock.isRunning, isFalse, reason: 'немає сцени — годинник стоїть');

    await tester.pumpWidget(stage(tester, reduce: true));
    expect(cabinCatClock.isRunning, isFalse);
  });

  test('кліпи з інструмента: стики поз і рух', () {
    expect(kCatClips.keys, containsAll(CatClipId.values));
    for (final c in kCatClips.values) {
      expect(c.ms.length, c.move.length, reason: c.asset);
      expect(c.frames, greaterThan(10), reason: c.asset);
    }
    expect(kCatClips[CatClipId.walk]!.distance, greaterThan(300));
    expect(kCatClips[CatClipId.sleep]!.distance, 0, reason: 'спить на місці');
    expect(kCatClips[CatClipId.stir]!.distance, 0);
    expect(kCatClips[CatClipId.wash]!.distance, 0);
    expect(kCatClips[CatClipId.lie]!.distance, 0);
    // прокидається на місці: рух — лише коли вже йде (останні кадри)
    final wake = kCatClips[CatClipId.wake]!;
    final firstMove = wake.move.indexWhere((m) => m > 0);
    expect(firstMove, greaterThan(wake.frames ~/ 2), reason: 'не «пролітає», поки встає');
  });
}
