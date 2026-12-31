// B3.10c: «Навчання» — модулі з сервера, вибір «на бали / тренування», три типи питань, розбір, скарга (ADR-023).
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/quiz.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/quiz_repository.dart';
import 'package:flutter_client/features/cat/cat_clip.dart';
import 'package:flutter_client/features/cat/cat_life.dart';
import 'package:flutter_client/features/cat/cat_stage.dart';
import 'package:flutter_client/features/learn/learn_screen.dart';
import 'package:flutter_client/features/learn/library_scene.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'data/fake_adapter.dart';
import 'profile_test.dart' show FakeMe, registered;
import 'safety_test.dart' show frames;

Map<String, dynamic> mod(String id, int pos, String status, {String? next, int? best}) => {
      'id': id, 'position': pos, 'title': 'Модуль $id', 'summary': 'Про $id', 'points': 10, 'status': status,
      'best_percent': best, 'next_scored_at': next, 'questions_per_attempt': 3, 'pass_percent': 80,
    };

Map<String, dynamic> overview({String appStatus = 'open', String? next, String? guest}) => {
      'modules': [mod('app', 1, appStatus, next: next, best: appStatus == 'passed' ? 90 : null), mod('forest', 2, 'locked'), mod('weather', 3, 'soon')],
      'passed_count': appStatus == 'passed' ? 1 : 0,
      'total': 7,
      'certified_at': null,
      'disclaimer_label': 'Тест навчає, але не дає дозволу їсти знайдені гриби',
      'guest_label': guest,
    };

const attempt = {
  'attempt_id': '11111111-2222-4333-8444-555555555555',
  'practice': false,
  'questions': [
    {'id': 'app_q1', 'kind': 'single', 'prompt': 'Одна відповідь?', 'options': [{'id': 'a', 'text': 'Так'}, {'id': 'b', 'text': 'Ні'}]},
    {'id': 'app_q2', 'kind': 'multi', 'prompt': 'Усі правильні?', 'options': [{'id': 'a', 'text': 'Перше'}, {'id': 'b', 'text': 'Друге'}, {'id': 'c', 'text': 'Третє'}]},
    {'id': 'app_q3', 'kind': 'order', 'prompt': 'Порядок?', 'options': [{'id': 'x', 'text': 'Крок X'}, {'id': 'y', 'text': 'Крок Y'}]},
  ],
};

final result = {
  'correct': 2, 'total': 3, 'percent': 66, 'pass_percent': 80, 'passed': false, 'critical_failed': false,
  'points_awarded': 0, 'certified_now': false, 'practice': false,
  'result_label': 'Не зараховано: 2 з 3 (66 %), потрібно 80 %. Наступна спроба на бали — через добу',
  'review': [
    {'id': 'app_q1', 'kind': 'single', 'prompt': 'Одна відповідь?', 'options': [{'id': 'a', 'text': 'Так'}, {'id': 'b', 'text': 'Ні'}],
     'chosen': ['a'], 'correct': ['b'], 'is_correct': false, 'critical': false, 'explanation': 'Бо ні.', 'source': 'ADR-014'},
  ],
};

void main() {
  // кіт (PO 2026-12-17) — один на весь застосунок; у тесті — свій, з нерухомим часом
  const catNow = 1797000000000;
  late CatLife catLife;
  setUp(() {
    catLife = CatLife(now: () => catNow, seed: 1);
    CatLife.debugInstance = catLife;
  });
  tearDown(() => CatLife.debugInstance = null);
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late List<RequestOptions> sent;

  Widget app(Map<String, dynamic> ov, {bool guestUser = false}) {
    final (api, adapter) = makeClient((r) {
      if (r.method == 'GET') return FakeResponse(200, {'data': ov});
      if (r.path.endsWith('/attempts')) {
        final b = (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, dynamic>;
        return FakeResponse(200, {'data': {...attempt, 'practice': b['practice'] == true}});
      }
      if (r.path.endsWith('/submit')) return FakeResponse(200, {'data': result});
      return const FakeResponse(200, {'data': {'reported': true}});
    });
    sent = adapter.requests;
    return ProviderScope(
      overrides: [
        quizRepositoryProvider.overrideWithValue(QuizRepository(api)),
        // акаунт — у гостя кота немає
        meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), if (guestUser) 'is_guest': true}))),
      ],
      child: const MaterialApp(home: LearnScreen()),
    );
  }

  Map<String, dynamic> bodyOf(RequestOptions r) => (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, dynamic>;

  Future<void> big(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
  }

  test('Моделі: статуси, невідомий статус — «готується»', () {
    final o = QuizOverview.fromJson(overview());
    expect(o.modules.map((m) => m.status), [QuizModuleStatus.open, QuizModuleStatus.locked, QuizModuleStatus.soon]);
    expect(QuizModuleStatus.parse('щось'), QuizModuleStatus.soon);
    final a = QuizAttempt.fromJson(attempt);
    expect(a.questions.map((q) => q.kind), [QuizKind.single, QuizKind.multi, QuizKind.order]);
    final r = QuizResult.fromJson(result);
    expect([r.passed, r.review.single.textOf('b')], [false, 'Ні']);
  });

  testWidgets('library book textures decode at physical book width', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(overview()));
    await frames(tester);
    final covers = tester.widgetList<Image>(find.descendant(
      of: find.byType(LibraryScene),
      matching: find.byWidgetPredicate((w) {
        if (w is! Image) return false;
        final image = w.image;
        final source = image is ResizeImage ? image.imageProvider : image;
        return source is AssetImage && source.assetName.startsWith('assets/learn/book_');
      }),
    )).toList();
    expect(covers, hasLength(3));
    final unbounded = covers.where((image) => image.image is! ResizeImage).length;
    debugPrint('Library unbounded book decodes: $unbounded / ${covers.length}');
    expect(unbounded, 0);
    for (final cover in covers) {
      final image = cover.image as ResizeImage;
      final element = find.byWidget(cover);
      final physicalWidth = (tester.getSize(element).width * 2).ceil();
      expect(image.width, physicalWidth);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Модулі: прогрес, відкритий / закритий / готується; закритий не відкривається', (tester) async {
    await big(tester);
    await tester.pumpWidget(app(overview()));
    await frames(tester);
    // бібліотека: табличка на шафі, книги-модулі, записка в нижній полиці
    expect(find.text('Пройдено 0 з 7'), findsOneWidget);
    expect(find.text('Тест навчає, але не дає дозволу їсти знайдені гриби'), findsOneWidget);
    expect(find.text('Модуль app'), findsOneWidget, reason: 'назва — тисненням на обкладинці');
    expect(find.text('I'), findsOneWidget);
    // закритий — замок і «чому», без кнопок
    expect(find.descendant(of: find.byKey(const ValueKey('learn-module-forest')), matching: find.byType(Image)), findsNWidgets(2));
    expect(find.descendant(of: find.byKey(const ValueKey('learn-module-app')), matching: find.byType(Image)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('learn-module-forest')));
    await frames(tester);
    expect(find.text('Спершу пройдіть попередній модуль'), findsOneWidget);
    expect(find.byKey(const ValueKey('learn-start-practice')), findsNothing);
    Navigator.of(tester.element(find.byKey(const ValueKey('learn-closed')))).pop();
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('learn-module-weather')));
    await frames(tester);
    expect(find.text('Готується'), findsOneWidget);
    expect(find.byKey(const ValueKey('learn-start-practice')), findsNothing);
  });

  testWidgets('Бібліотека: сім книг — 3 / 2 / 2 на полицях; пройдений — печатка, відкритий — закладка', (tester) async {
    expect(libraryRows(7), [3, 2, 2]);
    expect(libraryRows(3), [3]);
    expect(libraryRows(9), [3, 3, 3]);
    final rects = libraryBookRects(7);
    expect(rects.length, 7);
    // книги не налазять одна на одну й стоять на полицях шафи
    for (var i = 0; i < rects.length; i++) {
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].overlaps(rects[j]), isFalse, reason: '$i/$j');
      }
    }
    expect(rects.map((r) => r.bottom).toSet(), {559.0, 844.0, 1147.0});

    await big(tester);
    final ov = overview(appStatus: 'passed');
    (ov['modules'] as List).add(mod('ethics', 4, 'open'));
    await tester.pumpWidget(app(ov));
    await frames(tester);
    expect(find.text('Пройдено 1 з 7'), findsOneWidget);
    Iterable<String> assets(String id) => tester
        .widgetList<Image>(find.descendant(of: find.byKey(ValueKey('learn-module-$id')), matching: find.byType(Image)))
        .map((i) {
          // The book cover is resized to its displayed physical width.
          // Keep asserting the exact source asset, seal, lock and ribbon.
          final provider = i.image;
          return ((provider is ResizeImage ? provider.imageProvider : provider) as AssetImage).assetName;
        });
    expect(assets('app'), contains(kLibrarySeal));
    expect(assets('forest'), contains(kLibraryPadlock));
    expect(assets('ethics'), isNot(contains(kLibraryPadlock)));
    // закладка — лише в відкритого модуля (звисає з полиці під книгою)
    expect(find.image(const AssetImage(kLibraryRibbon)), findsOneWidget);
  });

  testWidgets('Бібліотека: кіт, коли він тут, спить на килимку під шафою; три дотики будять', (tester) async {
    await big(tester);
    catLife.debugSleepIn(CatRoom.library, at: catNow);
    await tester.pumpWidget(app(overview()));
    await frames(tester);
    final stage = tester.widget<CabinCatStage>(find.byType(CabinCatStage));
    expect(stage.onWake, isNotNull, reason: 'подарунок можна знайти й у бібліотеці');
    final cat = tester.state<CabinCatStageState>(find.byType(CabinCatStage));
    final box = tester.renderObject<RenderBox>(find.byType(CabinCatStage));
    final r = cat.sleepingBody()!;
    // килимок — під шафою (низ шафи ≈ 1400 з 1846 рядків картини), посередині
    expect(r.top, greaterThan(box.size.height * 1400 / 1846 - 30));
    expect(r.center.dx, closeTo(box.size.width / 2, box.size.width * 0.12));
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(box.localToGlobal(r.center));
      await tester.pump();
    }
    expect(catLife.stepAt(catNow).clip, CatClipId.wake);
  });

  testWidgets('Гість: кота в бібліотеці немає зовсім', (tester) async {
    await big(tester);
    catLife.debugSleepIn(CatRoom.library, at: catNow);
    await tester.pumpWidget(app(overview(guest: 'Бали за тести — після входу'), guestUser: true));
    await frames(tester);
    expect(find.byType(CabinCatStage), findsNothing);
  });

  testWidgets('На бали: три типи питань → здача з відповідями → підсумок сервера, розбір, скарга', (tester) async {
    await big(tester);
    await tester.pumpWidget(app(overview()));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('learn-module-app')));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('learn-start-scored')));
    await frames(tester);
    expect(bodyOf(sent.firstWhere((r) => r.path.endsWith('/attempts'))), {'module_id': 'app', 'practice': false});

    // 1: одна відповідь — «Далі» неактивна, доки нічого не вибрано
    expect(find.text('Одна відповідь?'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('quiz-next'))).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('quiz-option-app_q1-a')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('quiz-next')));
    await tester.pump();
    // 2: усі правильні — дві відповіді
    await tester.tap(find.byKey(const ValueKey('quiz-option-app_q2-a')));
    await tester.tap(find.byKey(const ValueKey('quiz-option-app_q2-c')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('quiz-next')));
    await tester.pump();
    // 3: порядок — як показано; «Здати»
    expect(find.text('Перетягніть у правильному порядку'), findsOneWidget);
    expect(find.text('Здати'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quiz-next')));
    await frames(tester);

    final submit = sent.firstWhere((r) => r.path.endsWith('/submit'));
    expect(submit.path, '/v1-quiz/attempts/11111111-2222-4333-8444-555555555555/submit');
    expect(bodyOf(submit), {'answers': {'app_q1': ['a'], 'app_q2': ['a', 'c'], 'app_q3': ['x', 'y']}});
    expect(find.byKey(const ValueKey('quiz-result-label')), findsOneWidget);
    expect(find.textContaining('Не зараховано: 2 з 3'), findsOneWidget);
    expect(find.text('Ваша відповідь: Так'), findsOneWidget);
    expect(find.text('Правильно: Ні'), findsOneWidget);
    expect(find.text('Бо ні.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quiz-report-app_q1')));
    await frames(tester);
    await tester.enterText(find.byKey(const ValueKey('quiz-report-comment')), 'Неточне формулювання');
    await tester.tap(find.byKey(const ValueKey('quiz-report-send')));
    await frames(tester);
    final rep = sent.firstWhere((r) => r.path.endsWith('/report'));
    expect([rep.path, bodyOf(rep)], ['/v1-quiz/questions/app_q1/report', {'comment': 'Неточне формулювання'}]);
    expect(find.text('Дякуємо! Перевіримо це питання'), findsOneWidget);
  });

  testWidgets('Пауза після невдалої спроби — лише тренування з поясненням; гість — лише тренування', (tester) async {
    await big(tester);
    final later = clock.now().add(const Duration(hours: 5)).toUtc().toIso8601String();
    await tester.pumpWidget(app(overview(next: later)));
    await frames(tester);
    await tester.tap(find.byKey(const ValueKey('learn-module-app')));
    await frames(tester);
    expect(find.byKey(const ValueKey('learn-start-scored')), findsNothing);
    expect(find.byKey(const ValueKey('learn-wait')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('learn-start-practice')));
    await frames(tester);
    expect(bodyOf(sent.firstWhere((r) => r.path.endsWith('/attempts'))), {'module_id': 'app', 'practice': true});
    expect(find.text('Тренування'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(overview(guest: 'Бали за тести — після входу')));
    await frames(tester);
    expect(find.byKey(const ValueKey('learn-guest')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('learn-module-app')));
    await frames(tester);
    expect(find.byKey(const ValueKey('learn-start-scored')), findsNothing);
    expect(find.byKey(const ValueKey('learn-start-practice')), findsOneWidget);
  });
}
