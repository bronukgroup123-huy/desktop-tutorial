import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/navigation/main_navigation_screen.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart';

import 'support/memory_store.dart';

/// Навігаційна панель (PO 2026-12-13): напівпрозора; у «Профілі» — теплий матовий пергамент, і хатинка просвічує
/// крізь неї лише на самій вкладці (не на екранах, відкритих у ній). Кнопки ті самі.
void main() {
  Widget app(PageDepthObserver profileStack) {
    Widget page(String name) => Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                key: ValueKey('open-$name'),
                onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => Scaffold(body: Text('inner-$name')))),
                child: Text(name),
              ),
            ),
          ),
        );
    final router = GoRouter(
      initialLocation: '/profile',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => MainNavigationScreen(navigationShell: shell),
          branches: [
            for (final n in ['forecast', 'map', 'recognize', 'safety'])
              StatefulShellBranch(routes: [GoRoute(path: '/$n', builder: (c, s) => page(n))]),
            StatefulShellBranch(observers: [profileStack], routes: [GoRoute(path: '/profile', builder: (c, s) => page('profile'))]),
          ],
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(MemoryStore()),
        profileStackObserverProvider.overrideWithValue(profileStack),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  Scaffold shell(WidgetTester tester) =>
      tester.widget<Scaffold>(find.ancestor(of: find.byKey(const ValueKey('main-nav-bar')), matching: find.byType(Scaffold)).first);
  BoxDecoration bar(WidgetTester tester) =>
      tester.widget<Container>(find.byKey(const ValueKey('main-nav-bar'))).decoration! as BoxDecoration;

  testWidgets('профіль: пергаментна напівпрозора панель, хатинка під нею лише на самій вкладці', (tester) async {
    final o = PageDepthObserver();
    await tester.pumpWidget(app(o));
    await tester.pumpAndSettle();
    expect(o.depth.value, 1);
    expect(shell(tester).extendBody, isTrue);
    expect(bar(tester), navBarDecoration(profile: true));
    expect((bar(tester).gradient! as LinearGradient).colors.every((c) => c.a < 1), isTrue);

    await tester.tap(find.byKey(const ValueKey('open-profile')));
    await tester.pumpAndSettle();
    expect(find.text('inner-profile'), findsOneWidget);
    expect(o.depth.value, 2);
    expect(shell(tester).extendBody, isFalse, reason: 'на відкритих екранах нічого не ховається під панеллю');
    expect(shell(tester).backgroundColor, kProfileNavUnderlay);
    expect(bar(tester), navBarDecoration(profile: true));

    Navigator.of(tester.element(find.text('inner-profile'))).pop();
    await tester.pumpAndSettle();
    expect(o.depth.value, 1);
    expect(shell(tester).extendBody, isTrue);
  });

  testWidgets('інші вкладки: просто трохи прозора біла панель, кнопки ті самі', (tester) async {
    await tester.pumpWidget(app(PageDepthObserver()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Прогноз'));
    await tester.pumpAndSettle();
    expect(shell(tester).extendBody, isFalse);
    expect(bar(tester), navBarDecoration(profile: false));
    expect(bar(tester).color!.a, lessThan(1));
    for (final l in ['Прогноз', 'Карта', 'Розпізнати', 'Безпека', 'Профіль']) {
      expect(find.text(l), findsOneWidget);
    }
  });
}
