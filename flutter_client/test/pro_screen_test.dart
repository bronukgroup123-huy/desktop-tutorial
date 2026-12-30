import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/auth_repository.dart';
import 'package:flutter_client/features/pro/billing.dart';
import 'package:flutter_client/features/pro/pro_providers.dart';
import 'package:flutter_client/features/pro/pro_screen.dart';
import 'pro_billing_test.dart' show Harness, status;

class _Auth implements AuthRepository {
  _Auth(this.isGuest);
  @override
  final bool isGuest;
  @override
  String? get userId => 'a';
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  int links = 0;
  @override
  Future<void> linkGoogle({required String redirectTo}) async {
    links++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _screen(
  Harness h,
  _Auth auth,
  BillingStatus state, {
  bool pending = false,
  double font = 1,
}) {
  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      billingCoordinatorProvider.overrideWith((_) => h.c),
      billingStatusProvider.overrideWith((_) async => state),
      billingPendingProvider.overrideWith((_) async => pending),
    ],
    child: MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(font)),
        child: const ProScreen(reason: 'Додаткові ділянки'),
      ),
    ),
  );
}

void main() {
  testWidgets('guest can inspect description and link identity; no payment', (
    tester,
  ) async {
    final h = Harness(), auth = _Auth(true);
    await tester.pumpWidget(_screen(h, auth, status(registered: false)));
    await tester.pumpAndSettle();
    expect(find.text('Додаткові ділянки'), findsOneWidget);
    expect(find.text('Увійдіть, щоб купити'), findsOneWidget);
    expect(find.text('Показати ціни Google Play'), findsNothing);
    await tester.tap(find.text('Увійдіть, щоб купити'));
    await tester.pumpAndSettle();
    expect(auth.links, 1);
    expect(h.store.bought, 0);
  });
  testWidgets(
    'sales disabled and unconfirmed payment cannot display purchase',
    (tester) async {
      final h = Harness();
      await tester.pumpWidget(
        _screen(h, _Auth(false), status(sales: false), pending: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Нові покупки зараз вимкнено.'), findsOneWidget);
      expect(
        find.text('Підтверджуємо покупку. Не оплачуйте повторно.'),
        findsOneWidget,
      );
      expect(find.text('Показати ціни Google Play'), findsNothing);
      expect(find.text('Перевірити покупку'), findsOneWidget);
    },
  );
  testWidgets(
    'server-confirmed Pro on small screen and large text is scrollable',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final h = Harness();
      await tester.pumpWidget(
        _screen(h, _Auth(false), status(pro: true), font: 2),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ваш Pro активний'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Керувати підпискою'), 100);
      expect(tester.takeException(), isNull);
    },
  );
}
