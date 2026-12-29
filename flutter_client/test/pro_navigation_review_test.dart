import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_client/features/pro/pro_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/main.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data/fake_adapter.dart';
import 'support/memory_store.dart';

class _EmptyMe extends MeNotifier {
  @override
  Future<Me?> build() async => null;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('background API failures never navigate to the paywall in MyApp', (tester) async {
    late BuildContext home;
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (context, _) {
        home = context;
        return const Scaffold(body: Text('SOS'));
      }),
      GoRoute(path: '/pro', builder: (_, _) => const Scaffold(body: Text('Pro'))),
    ]);
    addTearDown(router.dispose);
    final (api, _) = makeClient((_) => const FakeResponse(403, {'error': 'pro_required'}));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        goRouterProvider.overrideWithValue(router),
        apiClientProvider.overrideWithValue(api),
        authStateProvider.overrideWith((_) => const Stream<AuthState>.empty()),
        meProvider.overrideWith(_EmptyMe.new),
        localStoreProvider.overrideWithValue(MemoryStore()),
      ],
      child: const MyApp(),
    ));
    await tester.pumpAndSettle();
    for (final path in ['/v1-analysis', '/v1-guardian', '/v1-wave-alerts']) {
      final expectation = expectLater(api.post(path, body: const <String, dynamic>{}), throwsA(isA<ApiException>()));
      await tester.pump(const Duration(milliseconds: 50));
      await expectation;
      await tester.pumpAndSettle();
      expect(find.text('SOS'), findsOneWidget);
      expect(find.text('Pro'), findsNothing);
    }
    openPro(home, 'explicit user action');
    await tester.pumpAndSettle();
    expect(find.text('Pro'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    api.dispose();
  });

  testWidgets('a double foreground action pushes only one Pro screen in a shell', (tester) async {
    late BuildContext home;
    late BuildContext paywall;
    final router = GoRouter(routes: [
      ShellRoute(
        builder: (_, _, child) => child,
        routes: [
          GoRoute(path: '/', builder: (context, _) {
            home = context;
            return const Scaffold(body: Text('home'));
          }),
        ],
      ),
      GoRoute(path: '/pro', builder: (context, _) {
        paywall = context;
        return const Scaffold(body: Text('Pro'));
      }),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    openPro(home, 'one');
    openPro(home, 'two');
    await tester.pumpAndSettle();
    expect(find.text('Pro'), findsOneWidget);
    // An imperative push leaves the URL at the shell location. Neither a
    // delayed action from the shell nor an action while the paywall is
    // already visible may add another page.
    openPro(home, 'late');
    openPro(paywall, 'already open');
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(router.canPop(), isFalse);
    openPro(home, 'another');
    await tester.pumpAndSettle();
    expect(find.text('Pro'), findsOneWidget);
    router.go('/');
    await tester.pumpAndSettle();
    openPro(home, 'after redirect');
    await tester.pumpAndSettle();
    expect(find.text('Pro'), findsOneWidget);
  });

  testWidgets('late response from covered screen cannot obscure safety dialog', (tester) async {
    late BuildContext home;
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (context, _) {
        home = context;
        return const Scaffold(body: Text('home'));
      }),
      GoRoute(path: '/pro', builder: (_, _) => const Scaffold(body: Text('Pro'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    showDialog<void>(context: home, builder: (_) => const AlertDialog(title: Text('SOS')));
    await tester.pumpAndSettle();
    openPro(home, 'late response');
    await tester.pumpAndSettle();
    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('Pro'), findsNothing);
  });
  testWidgets('root SOS modal also covers a shell navigator', (tester) async {
    late BuildContext home;
    final router = GoRouter(routes: [
      ShellRoute(
        builder: (_, _, child) => child,
        routes: [
          GoRoute(path: '/', builder: (context, _) {
            home = context;
            return const Scaffold(body: Text('home'));
          }),
        ],
      ),
      GoRoute(path: '/pro', builder: (_, _) => const Scaffold(body: Text('Pro'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    showDialog<void>(context: home, builder: (_) => const AlertDialog(title: Text('SOS')));
    await tester.pumpAndSettle();
    openPro(home, 'late response');
    await tester.pumpAndSettle();
    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('Pro'), findsNothing);
  });

}
