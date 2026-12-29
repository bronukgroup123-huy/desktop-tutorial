import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/features/pro/billing.dart';
import 'package:flutter_client/features/pro/revenuecat_store.dart'
    show billingBuildAllowed;

const offer = ProOffer(
  id: 'seasonal:fixture',
  label: 'Сезонний Pro',
  price: '123 грн',
  period: '3 міс.',
  renews: false,
  native: 'opaque',
);
BillingStatus status({
  bool registered = true,
  bool pro = false,
  bool sales = true,
  bool checking = false,
  bool testMode = false,
  bool testAllowed = false,
}) => BillingStatus(
  registered: registered,
  isPro: registered && pro,
  salesEnabled: sales,
  canBuy: registered && sales && !pro,
  state: pro ? 'active' : 'expired',
  features: const [],
  benefits: const [],
  checking: checking,
  testMode: testMode,
  testAllowed: testAllowed,
);

class FakeStore implements ProStore {
  @override
  bool available = true;
  int bought = 0, identified = 0, restored = 0, closed = 0;
  String? owner;
  Completer<PurchaseOutcome>? deferred;
  PurchaseOutcome outcome = PurchaseOutcome.completed;
  List<ProOffer> availableOffers = [offer];
  @override
  Future<void> identify(String userId, void Function() guard) async {
    guard();
    owner = userId;
    identified++;
  }

  @override
  Future<List<ProOffer>> offers() async => availableOffers;
  @override
  Future<PurchaseOutcome> buy(ProOffer offer) async {
    bought++;
    return deferred == null ? outcome : await deferred!.future;
  }

  @override
  Future<void> close() async {
    closed++;
  }

  @override
  Future<PurchaseOutcome> restore() async {
    restored++;
    return outcome;
  }
}

class Harness {
  Harness({this.staging = false});
  final bool staging;
  final store = FakeStore(), pending = <String, bool>{};
  String? user = 'a';
  int sessionEpoch = 0, syncs = 0, refreshes = 0;
  BillingStatus read = status(), synced = status(checking: true);
  late final BillingCoordinator c = BillingCoordinator(
    store: store,
    stagingBuild: staging,
    session: () {
      final id = user, e = sessionEpoch;
      if (id == null) return null;
      return BillingSession(id, () {
        if (user != id || sessionEpoch != e) {
          throw StateError('session changed');
        }
      });
    },
    readStatus: () async => read,
    syncStatus: () async {
      syncs++;
      return synced;
    },
    readPending: (id) async => pending[id] ?? false,
    writePending: (id, value) async {
      pending[id] = value;
    },
    refreshApp: () async {
      refreshes++;
    },
  );
}

Future<void> until(bool Function() predicate) async {
  for (var i = 0; i < 100 && !predicate(); i++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(predicate(), true);
}

void main() {
  test('billing build flags mutually exclusive and staging project bound', () {
    const ref = 'abcdefghijklmnopqrst';
    const url = 'https://abcdefghijklmnopqrst.supabase.co';
    expect(
      billingBuildAllowed(
        store: false,
        staging: false,
        projectRef: '',
        url: url,
      ),
      false,
    );
    expect(
      billingBuildAllowed(
        store: true,
        staging: true,
        projectRef: ref,
        url: url,
      ),
      false,
    );
    expect(
      billingBuildAllowed(
        store: true,
        staging: false,
        projectRef: '',
        url: url,
      ),
      true,
    );
    expect(
      billingBuildAllowed(
        store: false,
        staging: true,
        projectRef: ref,
        url: url,
      ),
      true,
    );
    expect(
      billingBuildAllowed(
        store: false,
        staging: true,
        projectRef: ref,
        url: 'https://other.supabase.co',
      ),
      false,
    );
  });

  test(
    'staging native store requires matching backend and authorized tester',
    () async {
      final h = Harness(staging: true);
      expect(await h.c.loadOffers(), isEmpty);
      expect(await h.c.restore(), PurchaseOutcome.unavailable);
      expect(await h.c.buy(offer), PurchaseOutcome.unavailable);
      h.read = status(testMode: true);
      expect(await h.c.loadOffers(), isEmpty);
      expect(await h.c.restore(), PurchaseOutcome.unavailable);
      expect(h.store.identified, 0);
      h.read = status(testMode: true, testAllowed: true);
      expect(await h.c.loadOffers(), [offer]);
      expect(h.store.identified, 1);
      final prod = Harness();
      prod.read = status(testMode: true, testAllowed: true);
      expect(await prod.c.loadOffers(), isEmpty);
      expect(await prod.c.restore(), PurchaseOutcome.unavailable);
      expect(prod.store.identified, 0);
    },
  );

  test(
    'successful SDK alone does not grant Pro; marker prevents repeated purchase',
    () async {
      final h = Harness();
      expect(await h.c.buy(offer), PurchaseOutcome.pending);
      expect(h.pending['a'], true);
      expect(h.store.bought, 1);
      expect(await h.c.buy(offer), PurchaseOutcome.pending);
      expect(h.store.bought, 1);
      h.synced = status(pro: true);
      expect(await h.c.resume(onlyPending: true), PurchaseOutcome.completed);
      expect(h.pending['a'], false);
    },
  );
  test(
    'guest, disabled sales, non-store build cannot initialize or purchase',
    () async {
      final h = Harness();
      h.user = null;
      await expectLater(h.c.buy(offer), throwsStateError);
      expect(h.store.identified, 0);
      h.user = 'a';
      h.read = status(sales: false);
      expect(await h.c.buy(offer), PurchaseOutcome.pending);
      expect(h.store.identified, 0);
      h.read = status();
      h.store.available = false;
      expect(await h.c.buy(offer), PurchaseOutcome.unavailable);
      expect(h.store.identified, 0);
    },
  );
  test('double tap and account switch do not apply A purchase to B', () async {
    final h = Harness();
    h.store.deferred = Completer<PurchaseOutcome>();
    final first = h.c.buy(offer);
    await until(() => h.store.bought == 1);
    await expectLater(h.c.buy(offer), throwsStateError);
    h.user = 'b';
    h.sessionEpoch++;
    h.store.deferred!.complete(PurchaseOutcome.completed);
    await expectLater(first, throwsStateError);
    expect(h.syncs, 0);
    expect(h.pending['a'], true);
    expect(h.pending['b'], isNull);
    expect(h.store.owner, 'a');
    h.store.deferred = null;
    expect(await h.c.resume(onlyPending: true), PurchaseOutcome.unavailable);
  });
  test(
    'even same UUID with changed logical session cannot apply old operation',
    () async {
      final h = Harness();
      h.store.deferred = Completer<PurchaseOutcome>();
      final first = h.c.buy(offer);
      await until(() => h.store.bought == 1);
      h.sessionEpoch++;
      h.store.deferred!.complete(PurchaseOutcome.completed);
      await expectLater(first, throwsStateError);
      expect(h.syncs, 0);
    },
  );
  test(
    'explicit cancellation clears marker, uncertain result does not',
    () async {
      final h = Harness();
      h.store.outcome = PurchaseOutcome.cancelled;
      expect(await h.c.buy(offer), PurchaseOutcome.cancelled);
      expect(h.pending['a'], false);
      expect(h.syncs, 0);
      h.store.outcome = PurchaseOutcome.unavailable;
      expect(await h.c.buy(offer), PurchaseOutcome.pending);
      expect(h.pending['a'], true);
    },
  );
  test(
    'foreign receipt does not grant; restore works even with sales disabled',
    () async {
      final h = Harness();
      h.read = status(sales: false);
      h.store.outcome = PurchaseOutcome.foreign;
      expect(await h.c.restore(), PurchaseOutcome.foreign);
      expect(h.syncs, 0);
      h.store.outcome = PurchaseOutcome.completed;
      h.synced = status(pro: true, sales: false);
      expect(await h.c.restore(), PurchaseOutcome.completed);
      expect(h.syncs, 1);
    },
  );
  test('price change cannot launch unseen store terms', () async {
    final h = Harness();
    h.store.availableOffers = [
      const ProOffer(
        id: 'seasonal:fixture',
        label: 'Сезонний Pro',
        price: '144 грн',
        period: '3 міс.',
        renews: false,
        native: 'other',
      ),
    ];
    expect(await h.c.buy(offer), PurchaseOutcome.unavailable);
    expect(h.store.bought, 0);
  });
  test(
    'API status treats missing flags and guest as Free, ignores unverified feature data',
    () {
      final s = BillingStatus.fromJson({
        'registered': false,
        'is_pro': true,
        'sales_enabled': true,
        'can_buy': true,
        'features': ['guardians_3'],
        'benefits': [],
      });
      expect(s.isPro, false);
      expect(s.canBuy, false);
      expect(s.features, isEmpty);
    },
  );
  test(
    'restore without an active purchase does not lock a previously free user forever',
    () async {
      final h = Harness();
      h.store.outcome = PurchaseOutcome.notFound;
      expect(await h.c.restore(), PurchaseOutcome.notFound);
      expect(h.pending['a'], isNot(true));
      expect(h.syncs, 1);
    },
  );
  test(
    'sign-out disconnects native SDK only after an in-flight operation settles',
    () async {
      final h = Harness();
      h.store.deferred = Completer<PurchaseOutcome>();
      final first = h.c.buy(offer);
      await until(() => h.store.bought == 1);
      h.user = null;
      await h.c.closeIfUnregistered();
      expect(h.store.closed, 0);
      h.store.deferred!.complete(PurchaseOutcome.completed);
      await expectLater(first, throwsStateError);
      expect(h.store.closed, 1);
      expect(h.pending['a'], true);
      expect(h.syncs, 0);
    },
  );
  test('foreign restore clears an existing pending marker', () async {
    final h = Harness();
    h.pending['a'] = true;
    h.store.outcome = PurchaseOutcome.foreign;
    expect(await h.c.restore(), PurchaseOutcome.foreign);
    expect(h.pending['a'], false);
  });
  test('definitive absence plus empty store releases pending on restart', () async {
    final h = Harness();
    h.pending['a'] = true;
    h.store.outcome = PurchaseOutcome.notFound;
    h.synced = BillingStatus.fromJson({
      'registered': true, 'is_pro': false, 'sales_enabled': true,
      'can_buy': true, 'state': 'expired', 'sync_status': 'confirmed_absent'
    });
    expect(await h.c.resume(onlyPending: true), PurchaseOutcome.notFound);
    expect(h.pending['a'], false);
  });

}
