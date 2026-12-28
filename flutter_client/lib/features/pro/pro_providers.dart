import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/providers.dart';
import '../../data/api/session_identity.dart';
import '../../data/local/account_store.dart';
import 'billing.dart';
import 'revenuecat_store.dart';

const proTermsUrl = String.fromEnvironment('PRO_TERMS_URL');
const proPrivacyUrl = String.fromEnvironment('PRO_PRIVACY_URL');
Uri? legalUrl(String value) {
  final u = Uri.tryParse(value);
  return u != null &&
          u.scheme == 'https' &&
          u.host.isNotEmpty &&
          u.userInfo.isEmpty
      ? u
      : null;
}

bool get legalConfigured =>
    legalUrl(proTermsUrl) != null && legalUrl(proPrivacyUrl) != null;
final proStoreProvider = Provider<ProStore>((_) => RevenueCatStore());
final billingCoordinatorProvider = ChangeNotifierProvider<BillingCoordinator>((
  ref,
) {
  final auth = ref.read(authRepositoryProvider),
      api = ref.read(apiClientProvider);
  final store = ref.read(localStoreProvider);
  return BillingCoordinator(
    store: ref.watch(proStoreProvider),
    stagingBuild: isStagingBillingBuild,
    session: () {
      final id = auth.userId;
      if (id == null || auth.isGuest || auth.currentSession == null) {
        return null;
      }
      final token = auth.accessToken;
      if (token == null || sessionIdentity(token) == null) return null;
      final captured = api.captureSessionGuard();
      return BillingSession(id, () {
        captured();
        if (auth.userId != id || auth.isGuest) {
          throw StateError('billing_session_changed');
        }
      });
    },
    readStatus: () async =>
        BillingStatus.fromJson(await api.get('/v1-billing')),
    syncStatus: () async => BillingStatus.fromJson(
      await api.post('/v1-billing/sync', body: const <String, dynamic>{}),
    ),
    readPending: (id) async =>
        (await store.read(
          AccountStore.keyFor(AccountStore.billingPending, id),
        ))?.data ==
        true,
    writePending: (id, value) async {
      final key = AccountStore.keyFor(AccountStore.billingPending, id);
      if (value) {
        await store.write(key, true);
      } else {
        await store.delete(key);
      }
    },
    refreshApp: () async {
      ref.invalidate(billingStatusProvider);
      ref.invalidate(meProvider);
      ref.invalidate(analysisOverviewProvider);
      ref.invalidate(forecastProvider);
      ref.invalidate(picksMapProvider);
      ref.invalidate(guardianProvider);
      ref.invalidate(regionGeometryProvider);
    },
  );
});
final proRequiredProvider = StreamProvider<(String, void Function())>(
  (ref) => ref.watch(apiClientProvider).proRequired,
);
final billingStatusProvider = FutureProvider.autoDispose<BillingStatus>((
  ref,
) async {
  ref.watch(
    authStateProvider.select(
      (s) => (
        s.valueOrNull?.session?.user.id,
        s.valueOrNull?.session?.user.isAnonymous,
      ),
    ),
  );
  final api = ref.watch(apiClientProvider);
  return BillingStatus.fromJson(await api.get('/v1-billing'));
});
final billingPendingProvider = FutureProvider.autoDispose<bool>((ref) async {
  ref.watch(
    authStateProvider.select(
      (s) => (
        s.valueOrNull?.session?.user.id,
        s.valueOrNull?.session?.user.isAnonymous,
      ),
    ),
  );
  final auth = ref.read(authRepositoryProvider);
  final id = auth.userId;
  if (id == null || auth.isGuest) return false;
  return (await ref
              .read(localStoreProvider)
              .read(AccountStore.keyFor(AccountStore.billingPending, id)))
          ?.data ==
      true;
});

/// Keep pending verification alive across process death, closing the paywall and account changes.
class ProBillingWatcher extends ConsumerStatefulWidget {
  const ProBillingWatcher({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<ProBillingWatcher> createState() => _ProBillingWatcherState();
}

class _ProBillingWatcherState extends ConsumerState<ProBillingWatcher>
    with WidgetsBindingObserver {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _resume());
    WidgetsBinding.instance.addPostFrameCallback((_) => _resume());
  }

  Future<void> _resume() async {
    if (!mounted ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed)) {
      return;
    }
    try {
      final auth = ref.read(authRepositoryProvider);
      final coordinator = ref.read(billingCoordinatorProvider);
      if (auth.userId == null || auth.isGuest) {
        await coordinator.closeIfUnregistered();
        return;
      }
      if (coordinator.busy) return;
      await coordinator.resume(onlyPending: true);
      if (!mounted) return;
      // Refresh confirmed server access for an existing Pro user even without
      // a pending purchase. Never use the device clock to determine entitlement.
      final wasPro = ref.read(meProvider).valueOrNull?.isPro == true;
      if (wasPro) {
        final status = await ref.read(billingStatusProvider.future);
        if (mounted && !status.isPro) {
          ref.invalidate(meProvider);
          ref.invalidate(analysisOverviewProvider);
          ref.invalidate(forecastProvider);
          ref.invalidate(guardianProvider);
          ref.invalidate(picksMapProvider);
        }
      }
      if (mounted) {
        ref.invalidate(billingPendingProvider);
        ref.invalidate(billingStatusProvider);
      }
    } catch (_) {
      /* No account/session/network, leave pending intact. */
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_resume());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      authStateProvider.select(
        (s) => (
          s.valueOrNull?.session?.user.id,
          s.valueOrNull?.session?.user.isAnonymous,
        ),
      ),
      (_, __) => unawaited(_resume()),
    );
    return widget.child;
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
