import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Feature-level tests verify the actual route and reason, without starting a
/// store or API. ProScreen itself is exercised with fake billing providers.
Widget withProRoute(Widget home) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, __) => home),
      GoRoute(
        path: '/pro',
        builder: (_, state) => Scaffold(
          key: const ValueKey('pro-route'),
          appBar: AppBar(title: const Text('Pro')),
          body: Text(state.uri.queryParameters['reason'] ?? ''),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  return MaterialApp.router(routerConfig: router);
}
