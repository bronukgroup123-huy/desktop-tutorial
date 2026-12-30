import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/providers.dart';
import '../../core/app_clock.dart';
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
      ref.invalidate(billingPendingProvider);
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
  bool _running = false, _rerun = false;
  int _pendingAttempt = 0, _verificationRevision = 0;
  String? _owner;

  bool get _foreground => mounted &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _resume());
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    if (_foreground) _timer = Timer(delay, () => unawaited(_resume()));
  }

  Future<void> _pendingChanged() async {
    // Operation notifications must not cause a GET for every button press.
    // Only a newly written pending marker starts the background retry timer.
    if (!_foreground || _running) return;
    try {
      final c = ref.read(billingCoordinatorProvider);
      final s = c.session();
      if (c.busy || s == null) return;
      final pending = await c.readPending(s.id);
      s.guard();
      if (_verificationRevision != c.verificationRevision) {
        _verificationRevision = c.verificationRevision;
        if (c.lastVerifiedOwner == s.id && c.lastVerifiedStatus != null) {
          final delay = billingExpiryDelay(c.lastVerifiedStatus!, clock.now());
          _timer?.cancel();
          if (delay != null) _schedule(delay);
        }
      }
      if (_foreground && pending && !_running) {
        _pendingAttempt = 0;
        _schedule(pendingBillingDelay(_pendingAttempt++));
      }
    } catch (_) {}
  }

  Future<void> _resume({bool reset = false}) async {
    if (!_foreground) return;
    if (_running) {
      if (reset) _rerun = true;
      return;
    }
    _timer?.cancel();
    _running = true;
    var retryNeeded = false;
    try {
      final c = ref.read(billingCoordinatorProvider);
      final s = c.session();
      if (reset || _owner != s?.id) _pendingAttempt = 0;
      _owner = s?.id;
      if (s == null) {
        await c.closeIfUnregistered();
        return;
      }
      s.guard();
      if (c.busy) {
        _schedule(const Duration(seconds: 2));
        return;
      }
      retryNeeded = await c.readPending(s.id);
      if (retryNeeded) {
        s.guard();
        await c.resume(onlyPending: true);
        s.guard();
        if (await c.readPending(s.id)) {
          s.guard();
          _schedule(pendingBillingDelay(_pendingAttempt++));
          return;
        }
      }
      if (!_foreground) return;
      _pendingAttempt = 0;
      _verificationRevision = c.verificationRevision;
      // One authoritative status read on foreground entry or near expiry.
      final wasPro = ref.read(meProvider).valueOrNull?.isPro == true;
      retryNeeded = wasPro;
      ref.invalidate(billingStatusProvider);
      final status = await ref.read(billingStatusProvider.future);
      s.guard();
      if (!_foreground) return;
      if (wasPro != status.isPro) await c.refreshApp();
      s.guard();
      if (status.state == 'pending' && c.allowsStore(status)) {
        await c.writePending(s.id, true);
        s.guard();
        ref.invalidate(billingPendingProvider);
        _schedule(pendingBillingDelay(_pendingAttempt++));
        return;
      }
      final delay = billingExpiryDelay(status, clock.now());
      if (delay != null) _schedule(delay);
    } catch (_) {
      // Pending/expiry recovery must survive transport errors without a tight loop.
      if (retryNeeded) _schedule(pendingBillingDelay(_pendingAttempt++));
    } finally {
      _running = false;
      if (_rerun) {
        _rerun = false;
        if (_foreground) unawaited(_resume(reset: true));
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_resume(reset: true));
    } else {
      _timer?.cancel();
    }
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
      (_, _) => unawaited(_resume(reset: true)),
    );
    ref.listen(billingCoordinatorProvider, (_, _) => unawaited(_pendingChanged()));
    return widget.child;
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
