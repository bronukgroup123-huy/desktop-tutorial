import 'package:flutter/material.dart';
import 'package:flutter_client/features/pro/pro_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('a double foreground action pushes only one Pro screen', (tester) async {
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
    openPro(home, 'one');
    openPro(home, 'two');
    await tester.pumpAndSettle();
    expect(find.text('Pro'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(router.canPop(), isFalse);
    openPro(home, 'another');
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
}
