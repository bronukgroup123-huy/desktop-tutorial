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
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/features/safety/safety_device.dart';
import 'package:flutter_client/features/safety/sos_screen.dart';
import 'data/fake_adapter.dart';
import 'safety_test.dart' show FakeDevice, frames;
import 'support/account.dart';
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

  group('Екран, з якого показали підказку, вже закрито', () {
    late GoRouter router;
    late BuildContext source;
    final branch = GlobalKey<NavigatorState>();

    /// Підказку показано з аркуша, аркуш закрито; повертає кнопку підказки, яку людина ще може торкнутися.
    Future<SnackBarAction> hintFromClosedSheet(WidgetTester tester) async {
      router = GoRouter(routes: [
        ShellRoute(
          navigatorKey: branch,
          builder: (_, _, child) => child,
          routes: [GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('home')))],
        ),
        GoRoute(path: '/pro', builder: (_, _) => const Scaffold(body: Text('Pro'))),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      showModalBottomSheet<void>(
        context: branch.currentContext!,
        useRootNavigator: true,
        builder: (c) {
          source = c;
          return const SizedBox(height: 100, child: Text('аркуш'));
        },
      );
      await tester.pumpAndSettle();
      showProHint(source, 'Доступно в Pro');
      await tester.pump();
      router.routerDelegate.navigatorKey.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(source.mounted, isFalse);
      return tester.widget<SnackBarAction>(find.byType(SnackBarAction));
    }

    testWidgets('нічого не відкрито — «Докладніше» працює', (tester) async {
      (await hintFromClosedSheet(tester)).onPressed();
      await tester.pumpAndSettle();
      expect(find.text('Pro'), findsOneWidget);
    });

    for (final (name, root) in [('у вкладці', false), ('поверх застосунку', true)]) {
      testWidgets('відкрито SOS $name — на оплату не веде', (tester) async {
        final action = await hintFromClosedSheet(tester);
        (root ? router.routerDelegate.navigatorKey : branch)
            .currentState!
            .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const Scaffold(body: Text('SOS'))));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        action.onPressed();
        await tester.pumpAndSettle();
        expect(find.text('SOS'), findsOneWidget);
        expect(find.text('Pro'), findsNothing);
      });
    }

    testWidgets('відкрито діалог — на оплату не веде', (tester) async {
      final action = await hintFromClosedSheet(tester);
      showDialog<void>(context: branch.currentContext!, builder: (_) => const AlertDialog(title: Text('SOS')));
      await tester.pump(const Duration(milliseconds: 300));
      action.onPressed();
      await tester.pumpAndSettle();
      expect(find.text('Pro'), findsNothing);
    });
  });

  testWidgets('SOS відкрився, поки висіла підказка про Pro: підказки немає, на оплату не веде', (tester) async {
    late BuildContext home;
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (context, _) {
        home = context;
        return const Scaffold(body: Text('home'));
      }),
      GoRoute(path: '/pro', builder: (_, _) => const Scaffold(body: Text('Pro'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        safetyDeviceProvider.overrideWithValue(FakeDevice()),
        localStoreProvider.overrideWithValue(MemoryStore()),
        accountOwnerProvider.overrideWith(TestOwner.new),
        meProvider.overrideWith(_EmptyMe.new),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    showProHint(home, 'Доступно в Pro');
    await frames(tester);
    final action = tester.widget<SnackBarAction>(find.byType(SnackBarAction));

    Navigator.of(home, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const SosScreen(sirenOnStart: false)));
    await frames(tester);
    expect(find.byType(SosScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('pro-hint')), findsNothing);
    action.onPressed(); // дотик, що вже був у дорозі
    await frames(tester);
    expect(find.text('Pro'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
