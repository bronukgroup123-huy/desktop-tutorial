import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/auth_repository.dart';
import 'package:flutter_client/features/auth/auth_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth implements AuthRepository {
  var guestCalls = 0;
  var googleCalls = 0;
  Completer<void> operation = Completer<void>();

  @override
  Future<void> signInAsGuest() {
    guestCalls++;
    return operation.future;
  }

  @override
  Future<void> signInWithGoogle({required String redirectTo}) {
    googleCalls++;
    return operation.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'rapid sign-in taps cannot start competing requests; another attempt is allowed after completion',
    (tester) async {
      final auth = _Auth();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(auth)],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();
      final guest = find.text('Продовжити без реєстрації');
      final google = find.text('Увійти через Google');
      await tester.tap(guest);
      await tester.tap(guest);
      await tester.tap(google);
      debugPrint(
        'PERF rapid sign-in guest=${auth.guestCalls} google=${auth.googleCalls}',
      );
      auth.operation.complete();
      await tester.pumpAndSettle();
      expect([auth.guestCalls, auth.googleCalls], [1, 0]);
      auth.operation = Completer<void>();
      await tester.tap(google);
      expect(auth.googleCalls, 1);
      auth.operation.complete();
      await tester.pumpAndSettle();
    },
  );
}
