import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/app_transitions.dart';

import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/navigation/main_navigation_screen.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart';

import 'support/memory_store.dart';

/// Навігаційна панель (PO 2026-12-13/14): напівпрозора; у «Профілі» — прозорий коричневий градієнт, і хатинка просвічує
/// крізь неї лише на самій вкладці (не на екранах, відкритих у ній). Кнопки ті самі.
void main() {
  final builds = <String, int>{};
  Widget app(PageDepthObserver profileStack,
      {PageDepthObserver? recognizeStack, PageDepthObserver? safetyStack, PageDepthObserver? forecastStack}) {
    final recognize = recognizeStack ?? PageDepthObserver();
    final safety = safetyStack ?? PageDepthObserver();
    final forecast = forecastStack ?? PageDepthObserver();
    Widget page(String name) => Builder(
          builder: (c) => Scaffold(
            key: ValueKey('page-$name'),
            body: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextButton(
                  key: ValueKey('open-$name'),
                  onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => Scaffold(body: Text('inner-$name')))),
                  child: Text(name),
                ),
                TextButton(
                  key: ValueKey('room-$name'),
                  onPressed: () => Navigator.of(c).push(seeThroughRoute(Scaffold(body: Text('room-$name')))),
                  child: const Text('room'),
                ),
                // залежить від MediaQuery, як більшість екранів: рахує перебудови вкладки
                Builder(builder: (c) {
                  MediaQuery.of(c);
                  builds[name] = (builds[name] ?? 0) + 1;
                  return const SizedBox();
                }),
              ]),
            ),
          ),
        );
    final router = GoRouter(
      initialLocation: '/profile',
      routes: [
        StatefulShellRoute(
          builder: (context, state, shell) => MainNavigationScreen(navigationShell: shell),
          navigatorContainerBuilder: tabBranches,
          branches: [
            for (final n in ['forecast', 'map', 'recognize', 'safety'])
              StatefulShellBranch(
                observers: [if (n == 'recognize') recognize, if (n == 'safety') safety, if (n == 'forecast') forecast],
                routes: [GoRoute(path: '/$n', builder: (c, s) => page(n))],
              ),
            StatefulShellBranch(observers: [profileStack], routes: [GoRoute(path: '/profile', builder: (c, s) => page('profile'))]),
          ],
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(MemoryStore()),
        profileStackObserverProvider.overrideWithValue(profileStack),
        recognizeStackObserverProvider.overrideWithValue(recognize),
        safetyStackObserverProvider.overrideWithValue(safety),
        forecastStackObserverProvider.overrideWithValue(forecast),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  Scaffold shell(WidgetTester tester) =>
      tester.widget<Scaffold>(find.ancestor(of: find.byKey(const ValueKey('main-nav-bar')), matching: find.byType(Scaffold)).first);
  // нижній край сторінки: під панеллю (до низу екрана) чи над нею
  double bottomOf(WidgetTester tester, Finder f) => tester.getRect(find.ancestor(of: f, matching: find.byType(Scaffold)).first).bottom;
  double screen(WidgetTester tester) => tester.view.physicalSize.height / tester.view.devicePixelRatio;
  BoxDecoration bar(WidgetTester tester) =>
      tester.widget<Container>(find.byKey(const ValueKey('main-nav-bar'))).decoration! as BoxDecoration;

  testWidgets('профіль: пергаментна напівпрозора панель, хатинка під нею лише на самій вкладці', (tester) async {
    final o = PageDepthObserver();
    await tester.pumpWidget(app(o));
    await tester.pumpAndSettle();
    expect(o.depth.value, 1);
    expect(bottomOf(tester, find.byKey(const ValueKey('open-profile'))), screen(tester), reason: 'хатинка під панеллю');
    expect(bar(tester), navBarDecoration(profile: true));
    final g = bar(tester).gradient! as LinearGradient;
    expect(g.colors.every((c) => c.a < 1), isTrue);
    expect(g.colors.first.a, lessThan(g.colors.last.a), reason: 'верх панелі, що межує з хатинкою, прозоріший');
    expect(bar(tester).border, isNull, reason: 'без кромки — хатинка плавно перетікає в панель');

    await tester.tap(find.byKey(const ValueKey('open-profile')));
    await tester.pumpAndSettle();
    expect(find.text('inner-profile'), findsOneWidget);
    expect(o.depth.value, 2);
    expect(bottomOf(tester, find.text('inner-profile')), screen(tester) - 72, reason: 'на відкритих екранах нічого не ховається під панеллю');
    expect(shell(tester).backgroundColor, kProfileNavUnderlay);
    expect(bar(tester), navBarDecoration(profile: true));

    Navigator.of(tester.element(find.text('inner-profile'))).pop();
    await tester.pumpAndSettle();
    expect(o.depth.value, 1);
    expect(bottomOf(tester, find.byKey(const ValueKey('open-profile'))), screen(tester));
  });

  testWidgets('кімнати хатинки (магазин, «Спори»): картина просвічує крізь панель і там (PO 2026-12-15)', (tester) async {
    final o = PageDepthObserver();
    await tester.pumpWidget(app(o));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-profile')));
    await tester.pumpAndSettle();
    expect(find.text('room-profile'), findsOneWidget);
    expect(o.depth.value, 2);
    expect(o.seeThrough.value, isTrue);
    expect(bottomOf(tester, find.text('room-profile')), screen(tester));

    Navigator.of(tester.element(find.text('room-profile'))).push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('deeper'))));
    await tester.pumpAndSettle();
    expect(o.seeThrough.value, isFalse, reason: 'звичайний екран поверх кімнати — нічого не ховається під панеллю');
    expect(bottomOf(tester, find.text('deeper')), screen(tester) - 72);

    Navigator.of(tester.element(find.text('deeper'))).pop();
    await tester.pumpAndSettle();
    expect(o.seeThrough.value, isTrue);
    expect(bottomOf(tester, find.text('room-profile')), screen(tester));
  });

  testWidgets('панель у «Профілі» прозоріша: верх зовсім прозорий, низ — не щільніший за 0.7 (PO 2026-12-15)', (tester) async {
    final g = navBarDecoration(profile: true).gradient! as LinearGradient;
    expect(g.colors.first.a, 0);
    expect(g.colors.last.a, lessThanOrEqualTo(0.7));
  });

  testWidgets('профіль: більші непрозорі значки, кремові підписи, активна вкладка виділена', (tester) async {
    await tester.pumpWidget(app(PageDepthObserver()));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const ValueKey('nav-icon-profile'))).width, kProfileNavIcon);
    expect(find.ancestor(of: find.byKey(const ValueKey('nav-icon-map')), matching: find.byType(Opacity)), findsNothing,
        reason: 'значки непрозорі');
    Color label(String t) => tester.widget<Text>(find.text(t)).style!.color!;
    expect(label('Профіль'), kProfileNavLabelActive);
    expect(label('Карта'), kProfileNavLabel);
    final idle = tester.widget<SvgPicture>(find.byKey(const ValueKey('nav-icon-map'))).colorFilter;
    expect(idle, ColorFilter.matrix(saturationMatrix(kProfileNavIdleSaturation)));
    expect(tester.widget<SvgPicture>(find.byKey(const ValueKey('nav-icon-profile'))).colorFilter, isNull,
        reason: 'активна вкладка — у повному кольорі');
    expect(tester.takeException(), isNull);
  });

  testWidgets('інші вкладки: трохи прозора біла панель, значки такі ж великі, як у «Профілі» (PO 2026-12-22)', (tester) async {
    await tester.pumpWidget(app(PageDepthObserver()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Карта'));
    await tester.pumpAndSettle();
    expect(bottomOf(tester, find.byKey(const ValueKey('open-map'))), screen(tester) - 72, reason: 'сторінка над панеллю');
    expect(bar(tester), navBarDecoration(profile: false));
    expect(bar(tester).color!.a, lessThan(1));
    for (final l in ['Прогноз', 'Карта', 'Розпізнати', 'Безпека', 'Профіль']) {
      expect(find.text(l), findsOneWidget);
    }
    expect(tester.getSize(find.byKey(const ValueKey('nav-icon-map'))).width, kProfileNavIcon);
    expect(find.ancestor(of: find.byKey(const ValueKey('nav-icon-map')), matching: find.byType(Opacity)), findsNothing,
        reason: 'значки непрозорі на всіх вкладках');
    expect(tester.widget<SvgPicture>(find.byKey(const ValueKey('nav-icon-map'))).colorFilter, isNull,
        reason: 'активна вкладка — у повному кольорі');
    expect(tester.widget<Text>(find.text('Карта')).style!.color, AppTheme.orange);
  });

  testWidgets('«Розпізнати»: прозора мутно-зелена панель, мох під нею лише на самій вкладці (PO 2026-12-20)', (tester) async {
    final r = PageDepthObserver();
    await tester.pumpWidget(app(PageDepthObserver(), recognizeStack: r));
    await tester.pumpAndSettle();
    BackdropFilter frost() => tester.widget<BackdropFilter>(find.byKey(const ValueKey('main-nav-frost')));
    expect(frost().enabled, isFalse, reason: 'у «Профілі» без розмиття');
    await tester.tap(find.text('Розпізнати'));
    await tester.pumpAndSettle();
    expect(frost().enabled, isTrue, reason: 'мутне скло — розмиття під панеллю');
    expect(bar(tester), kRecognizeNavDecoration);
    final g = bar(tester).gradient! as LinearGradient;
    expect(g.colors.every((c) => c.a < 1), isTrue, reason: 'прозора');
    expect(g.colors.every((c) => c.g > c.r && c.g > c.b), isTrue, reason: 'зелена');
    expect(g.colors.first.a, lessThan(g.colors.last.a));
    expect(bottomOf(tester, find.byKey(const ValueKey('open-recognize'))), screen(tester), reason: 'мох під панеллю');
    // підписи світлі, значки великі, як у «Профілі»
    expect(tester.widget<Text>(find.text('Розпізнати')).style!.color, kProfileNavLabelActive);
    expect(tester.widget<Text>(find.text('Карта')).style!.color, kRecognizeNavLabel);
    expect(tester.getSize(find.byKey(const ValueKey('nav-icon-map'))).width, kProfileNavIcon);

    await tester.tap(find.byKey(const ValueKey('open-recognize')));
    await tester.pumpAndSettle();
    expect(r.depth.value, 2);
    expect(bottomOf(tester, find.text('inner-recognize')), screen(tester) - 72, reason: 'історія/камера — над панеллю');
    Navigator.of(tester.element(find.text('inner-recognize'))).pop();
    await tester.pumpAndSettle();
    expect(bottomOf(tester, find.byKey(const ValueKey('open-recognize'))), screen(tester));

    await tester.tap(find.text('Карта'));
    await tester.pumpAndSettle();
    expect(frost().enabled, isFalse);
    expect(bar(tester), navBarDecoration(profile: false));
  });

  testWidgets('«Безпека»: розмите темно-зелене скло, мапа під ним лише на самій вкладці (PO 2026-12-21)', (tester) async {
    final s = PageDepthObserver();
    await tester.pumpWidget(app(PageDepthObserver(), safetyStack: s));
    await tester.pumpAndSettle();
    BackdropFilter frost() => tester.widget<BackdropFilter>(find.byKey(const ValueKey('main-nav-frost')));
    await tester.tap(find.text('Безпека'));
    await tester.pumpAndSettle();
    expect(frost().enabled, isTrue);
    expect(bar(tester), kSafetyNavDecoration);
    final g = bar(tester).gradient! as LinearGradient;
    expect(g.colors.every((c) => c.a < 1), isTrue, reason: 'прозора');
    expect(g.colors.every((c) => c.g > c.r && c.g > c.b), isTrue, reason: 'зелена');
    expect(g.colors.first.a, lessThan(g.colors.last.a));
    expect(bottomOf(tester, find.byKey(const ValueKey('open-safety'))), screen(tester), reason: 'мапа під панеллю');
    expect(tester.widget<Text>(find.text('Безпека')).style!.color, kProfileNavLabelActive);
    expect(tester.widget<Text>(find.text('Карта')).style!.color, kRecognizeNavLabel);
    // SOS, компас, довідки — над панеллю
    await tester.tap(find.byKey(const ValueKey('open-safety')));
    await tester.pumpAndSettle();
    expect(s.depth.value, 2);
    expect(bottomOf(tester, find.text('inner-safety')), screen(tester) - 72);
  });

  testWidgets('перехід між вкладками не перебудовує інші вкладки (PERF, PO 2026-12-15)', (tester) async {
    final o = PageDepthObserver();
    await tester.pumpWidget(app(o));
    await tester.pumpAndSettle();
    for (final t in ['Прогноз', 'Карта', 'Безпека']) {
      await tester.tap(find.text(t));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Профіль'));
    await tester.pumpAndSettle();
    final before = Map.of(builds);
    // туди й назад між «Профілем» (хатинка під панеллю) та іншими вкладками
    for (final t in ['Карта', 'Профіль', 'Прогноз', 'Профіль', 'Безпека', 'Профіль']) {
      await tester.tap(find.text(t));
      await tester.pumpAndSettle();
    }
    for (final n in ['forecast', 'map', 'safety', 'profile']) {
      expect(builds[n], before[n], reason: 'вкладка «$n» не перебудовується від переходів між вкладками');
    }
    // і відкрита в «Профілі» сторінка не зачіпає інші вкладки
    await tester.tap(find.byKey(const ValueKey('open-profile')));
    await tester.pumpAndSettle();
    expect(builds['map'], before['map']);
  });

  // PO 2026-12-20: «Перехід між вкладками зроби більш плавним і швидким».
  testWidgets('вкладки перетікають за 150 мс: посередині видно обидві, натискає лише нова', (tester) async {
    await tester.pumpWidget(app(PageDepthObserver()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Прогноз'));
    await tester.pump(); // нова вкладка малює перший кадр під старою
    await tester.pump(); // розчинення стартує
    await tester.pump(kTabFade ~/ 2);
    // профіль (попередня, згори) тане, прогноз — під ним
    expect(find.byKey(const ValueKey('page-profile')), findsOneWidget);
    expect(find.byKey(const ValueKey('page-forecast')), findsOneWidget);
    final fades = tester
        .widgetList<FadeTransition>(find.ancestor(of: find.byKey(const ValueKey('page-profile')), matching: find.byType(FadeTransition)))
        .map((f) => f.opacity.value);
    expect(fades.any((v) => v > 0 && v < 1), isTrue, reason: '$fades');
    final ignoring = tester.widgetList<IgnorePointer>(
        find.ancestor(of: find.byKey(const ValueKey('page-profile')), matching: find.byType(IgnorePointer)));
    expect(ignoring.any((w) => w.ignoring), isTrue, reason: 'стара вкладка не ловить дотики під час переходу');
    await tester.pump(kTabFade);
    await tester.pump();
    expect(find.byKey(const ValueKey('page-profile')), findsNothing);
    expect(find.byKey(const ValueKey('page-forecast')), findsOneWidget);
  });

  testWidgets('«Менше анімації» — вкладка змінюється одразу', (tester) async {
    await tester.pumpWidget(MediaQuery(data: const MediaQueryData(disableAnimations: true), child: app(PageDepthObserver())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Прогноз'));
    await tester.pump();
    expect(find.byKey(const ValueKey('page-profile')), findsNothing);
    expect(find.byKey(const ValueKey('page-forecast')), findsOneWidget);
  });

  testWidgets('екрани всередині вкладок відкриваються швидше: 220 мс, назад 180 мс', (tester) async {
    final b = AppTheme.lightTheme.pageTransitionsTheme.builders[TargetPlatform.android]!;
    expect(b, isA<QuickPageTransitionsBuilder>());
    expect(b.transitionDuration, const Duration(milliseconds: 220));
    expect(b.reverseTransitionDuration, const Duration(milliseconds: 180));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('inner')))),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 230));
    expect(tester.hasRunningAnimations, isFalse, reason: 'перехід завершився за 220 мс');
    expect(find.text('inner'), findsOneWidget);
  });

  testWidgets('нова вкладка — одразу знизу й з дотиками; стара згори розчиняється лише після першого кадру нової',
      (tester) async {
    await tester.pumpWidget(app(PageDepthObserver()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Прогноз'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Профіль'));
    await tester.pump();
    // перший кадр: стара (прогноз) ще повністю видима згори — під нею нова вже намальована
    double opacityOf(String page) => tester
        .widgetList<FadeTransition>(find.ancestor(of: find.byKey(ValueKey('page-$page')), matching: find.byType(FadeTransition)))
        .map((f) => f.opacity.value)
        .reduce((a, b) => a * b);
    expect(opacityOf('forecast'), 1.0);
    expect(opacityOf('profile'), 1.0);
    final stack = tester.widget<Stack>(find.ancestor(of: find.byKey(const ValueKey('page-forecast')), matching: find.byType(Stack)).first);
    expect((stack.children.last.key! as ValueKey<int>).value, 0, reason: 'попередня вкладка — згори стосу');
    // посередині переходу нова вкладка вже ловить дотики
    await tester.pump();
    await tester.pump(kTabFade ~/ 2);
    expect(opacityOf('forecast'), inExclusiveRange(0.0, 1.0));
    await tester.tap(find.byKey(const ValueKey('open-profile')));
    await tester.pumpAndSettle();
    expect(find.text('inner-profile'), findsOneWidget);
  });

  testWidgets('«Прогноз»: розмите коричнево-зелене скло, лісова підстилка під ним лише на самій вкладці (UI-048)',
      (tester) async {
    final f = PageDepthObserver();
    await tester.pumpWidget(app(PageDepthObserver(), forecastStack: f));
    await tester.pumpAndSettle();
    BackdropFilter frost() => tester.widget<BackdropFilter>(find.byKey(const ValueKey('main-nav-frost')));
    await tester.tap(find.text('Прогноз'));
    await tester.pumpAndSettle();
    expect(frost().enabled, isTrue);
    expect(bar(tester), kForecastNavDecoration);
    final g = bar(tester).gradient! as LinearGradient;
    expect(g.colors.every((c) => c.a < 1), isTrue, reason: 'прозора');
    expect(g.colors.every((c) => c.r > c.b && c.g > c.b), isTrue, reason: 'коричнево-зелена (землиста)');
    expect(g.colors.first.a, lessThan(g.colors.last.a));
    expect(bottomOf(tester, find.byKey(const ValueKey('open-forecast'))), screen(tester), reason: 'фон під панеллю');
    expect(tester.widget<Text>(find.text('Карта')).style!.color, kRecognizeNavLabel);

    await tester.tap(find.byKey(const ValueKey('open-forecast')));
    await tester.pumpAndSettle();
    expect(f.depth.value, 2);
    expect(bottomOf(tester, find.text('inner-forecast')), screen(tester) - 72, reason: 'відкриті екрани — над панеллю');
  });
}
