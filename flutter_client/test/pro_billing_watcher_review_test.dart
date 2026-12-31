import 'package:flutter/widgets.dart';
import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/pro/billing.dart';
import 'package:flutter_client/features/pro/pro_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data/me_offline_test.dart' show FakeAuth;
import 'profile_test.dart' show FakeMe, registered;
import 'pro_billing_test.dart' show Harness;

class _RegisteredAuth extends FakeAuth {
  _RegisteredAuth() : super('a');
  @override
  bool get isGuest => false;
}

void main() {
  testWidgets('stable paid access is not polled every thirty seconds', (
    tester,
  ) async {
    final h = Harness();
    final paid = BillingStatus.fromJson({
      'registered': true,
      'is_pro': true,
      'valid_until': clock
          .now()
          .add(const Duration(hours: 2))
          .toIso8601String(),
    });
    var reads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_RegisteredAuth()),
          authStateProvider.overrideWith(
            (_) => const Stream<AuthState>.empty(),
          ),
          billingCoordinatorProvider.overrideWith((_) => h.c),
          billingStatusProvider.overrideWith((_) async {
            reads++;
            return paid;
          }),
          billingPendingProvider.overrideWith((_) async => false),
          meProvider.overrideWith(
            () => FakeMe(Me.fromJson({...registered(), 'is_pro': true})),
          ),
        ],
        child: const ProBillingWatcher(child: SizedBox.shrink()),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 30));
      await tester.pump();
    }
    expect(reads, 1);
    expect(h.syncs, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('free foreground status is read once per entry without rebuilding child', (
    tester,
  ) async {
    final h = Harness();
    final fakeMe = FakeMe(Me.fromJson(registered()));
    var reads = 0, builds = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_RegisteredAuth()),
          authStateProvider.overrideWith((_) => const Stream<AuthState>.empty()),
          billingCoordinatorProvider.overrideWith((_) => h.c),
          billingStatusProvider.overrideWith((_) async {
            reads++;
            return h.read;
          }),
          billingPendingProvider.overrideWith((_) async => false),
          meProvider.overrideWith(() => fakeMe),
        ],
        child: ProBillingWatcher(child: Builder(builder: (_) {
          builds++;
          return const SizedBox.shrink();
        })),
      ),
    );
    await tester.pump();
    expect(reads, 1);
    final initialBuilds = builds;
    for (var i = 0; i < 3; i++) {
      fakeMe.replace(Me.fromJson({...registered(), 'rating': i}));
      await tester.pump();
    }
    await tester.pump(const Duration(minutes: 5));
    expect(reads, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 5));
    expect(reads, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(reads, 2);
    expect(builds, initialBuilds);
    expect(h.syncs, 0);
    debugPrint('PERF billing reads=$reads app child rebuilds=${builds-initialBuilds}');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pending verifies with growing delays and stops in background', (
    tester,
  ) async {
    final h = Harness();
    h.pending['a'] = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_RegisteredAuth()),
          authStateProvider.overrideWith(
            (_) => const Stream<AuthState>.empty(),
          ),
          billingCoordinatorProvider.overrideWith((_) => h.c),
          billingStatusProvider.overrideWith((_) async => h.read),
          billingPendingProvider.overrideWith(
            (_) async => h.pending['a'] ?? false,
          ),
          meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
        ],
        child: const ProBillingWatcher(child: SizedBox.shrink()),
      ),
    );
    await tester.pump();
    expect(h.syncs, 1);
    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(h.syncs, 2);
    await tester.pump(const Duration(seconds: 30));
    expect(h.syncs, 2);
    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(h.syncs, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 5));
    expect(h.syncs, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(h.syncs, 4);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
