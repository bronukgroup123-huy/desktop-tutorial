import 'dart:async';
import 'package:flutter/foundation.dart';

/// Only the API returned by our own server grants or describes access.
class BillingStatus {
  const BillingStatus({
    required this.registered,
    required this.isPro,
    required this.salesEnabled,
    required this.canBuy,
    required this.state,
    required this.features,
    required this.benefits,
    this.source,
    this.validUntil,
    this.willRenew = false,
    this.checking = false,
    this.testMode = false,
    this.testAllowed = false,
  });
  final bool registered, isPro, salesEnabled, canBuy, willRenew, checking;
  final bool testMode, testAllowed;
  final String state;
  final String? source;
  final DateTime? validUntil;
  final List<String> features, benefits;

  factory BillingStatus.fromJson(Object? raw) {
    final j = raw as Map<String, dynamic>;
    final registered = j['registered'] == true;
    final pro = registered && j['is_pro'] == true;
    final sales = j['sales_enabled'] == true;
    final features =
        (j['features'] as List?)?.whereType<String>() ?? const <String>[];
    final benefits =
        (j['benefits'] as List?)
            ?.whereType<Map>()
            .map((b) => b['label'])
            .whereType<String>() ??
        const <String>[];
    return BillingStatus(
      registered: registered,
      isPro: pro,
      salesEnabled: sales,
      canBuy: registered && sales && !pro && j['can_buy'] == true,
      state: j['state'] as String? ?? 'expired',
      source: pro ? j['source'] as String? : null,
      validUntil: DateTime.tryParse(j['valid_until'] as String? ?? ''),
      willRenew: j['will_renew'] == true,
      checking: j['sync_status'] == 'checking',
      testMode: j['billing_test_mode'] == true,
      testAllowed: j['billing_test_allowed'] == true,
      features: List.unmodifiable(pro ? features : const <String>[]),
      benefits: List.unmodifiable(benefits),
    );
  }
}

class ProOffer {
  const ProOffer({
    required this.id,
    required this.label,
    required this.price,
    required this.period,
    required this.renews,
    required this.native,
  });
  final String id, label, price, period;
  final bool renews;
  // Opaque handle to the exact store option. No claims, prices or IDs sent to our API.
  final Object native;
}

enum PurchaseOutcome {
  completed,
  cancelled,
  pending,
  alreadyPurchased,
  foreign,
  unavailable,
  notFound,
}

abstract class ProStore {
  bool get available;
  Future<void> identify(String userId, void Function() guard);
  Future<List<ProOffer>> offers();
  Future<PurchaseOutcome> buy(ProOffer offer);
  Future<PurchaseOutcome> restore();
  Future<void> close();
}

class BillingSession {
  const BillingSession(this.id, this.guard);
  final String id;
  final void Function() guard;
}

/// A single app-wide operation lock. Never change RevenueCat identity while an
/// earlier purchase/restore is in flight, even when UI or Supabase user changes.
class BillingCoordinator extends ChangeNotifier {
  BillingCoordinator({
    required this.store,
    required this.session,
    required this.readStatus,
    required this.syncStatus,
    required this.readPending,
    required this.writePending,
    required this.refreshApp,
    this.stagingBuild = false,
  });
  final ProStore store;
  final bool stagingBuild;
  bool allowsStore(BillingStatus status) =>
      status.testMode == stagingBuild && (!stagingBuild || status.testAllowed);
  final BillingSession? Function() session;
  final Future<BillingStatus> Function() readStatus, syncStatus;
  final Future<bool> Function(String) readPending;
  final Future<void> Function(String, bool) writePending;
  final Future<void> Function() refreshApp;
  bool _busy = false;
  bool get busy => _busy;
  bool _disposed = false;

  Future<T> _exclusive<T>(Future<T> Function() work) async {
    if (_busy) throw StateError('billing_busy');
    _busy = true;
    if (!_disposed) notifyListeners();
    try {
      return await work();
    } finally {
      // If sign-out arrived during a native payment, disconnect only after it
      // settles; closing sooner could disrupt the original purchase.
      try {
        if (session() == null) await store.close();
      } catch (_) {}
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> closeIfUnregistered() async {
    if (_busy || session() != null) return;
    await _exclusive(() async {});
  }

  BillingSession _registered() {
    final s = session();
    if (s == null) throw StateError('registration_required');
    s.guard();
    return s;
  }

  Future<List<ProOffer>> loadOffers() => _exclusive(() async {
    final s = _registered();
    if (!store.available) return <ProOffer>[];
    final status = await readStatus();
    s.guard();
    if (!allowsStore(status) || !status.canBuy || await readPending(s.id)) {
      return <ProOffer>[];
    }
    s.guard();
    await store.identify(s.id, s.guard);
    s.guard();
    final offers = await store.offers();
    s.guard();
    return offers;
  });
  Future<PurchaseOutcome> buy(ProOffer offer) => _exclusive(() async {
    final s = _registered();
    if (!store.available) return PurchaseOutcome.unavailable;
    final status = await readStatus();
    s.guard();
    if (!allowsStore(status)) return PurchaseOutcome.unavailable;
    if (!status.canBuy || await readPending(s.id)) {
      return PurchaseOutcome.pending;
    }
    s.guard();
    await store.identify(s.id, s.guard);
    s.guard();
    // Store price/period are shown to the user; do not substitute another option.
    final current = await store.offers();
    s.guard();
    final same = current.where(
      (o) =>
          o.id == offer.id &&
          o.price == offer.price &&
          o.period == offer.period &&
          o.renews == offer.renews,
    );
    if (same.length != 1) return PurchaseOutcome.unavailable;
    // Write before entering Google Play. A process restart never starts a second payment.
    await writePending(s.id, true);
    s.guard();
    final result = await store.buy(same.single);
    s.guard();
    if (result == PurchaseOutcome.cancelled ||
        result == PurchaseOutcome.foreign) {
      await writePending(s.id, false);
      s.guard();
      return result;
    }
    // Even success only means we need server confirmation. Do not inspect SDK entitlement.
    return await _confirm(s);
  });
  Future<PurchaseOutcome> restore() => _exclusive(() async {
    final s = _registered();
    if (!store.available) return PurchaseOutcome.unavailable;
    final status = await readStatus();
    s.guard();
    if (!allowsStore(status)) return PurchaseOutcome.unavailable;
    final hadPending = await readPending(s.id);
    s.guard();
    await store.identify(s.id, s.guard);
    s.guard();
    final result = await store.restore();
    s.guard();
    if (result == PurchaseOutcome.foreign) return result;
    if (result == PurchaseOutcome.cancelled) return result;
    // A restore with no active store candidate still asks our server, but does
    // not manufacture a pending purchase marker for a previously free user.
    if (!hadPending && result == PurchaseOutcome.notFound) {
      final verified = await _confirm(s);
      return verified == PurchaseOutcome.completed
          ? verified
          : PurchaseOutcome.notFound;
    }
    if (!hadPending && result == PurchaseOutcome.unavailable) return result;
    await writePending(s.id, true);
    s.guard();
    return _confirm(s);
  });
  Future<PurchaseOutcome> resume({bool onlyPending = false}) =>
      _exclusive(() async {
        final s = _registered();
        if (onlyPending && !await readPending(s.id)) {
          return PurchaseOutcome.unavailable;
        }
        s.guard();
        return _confirm(s);
      });
  Future<PurchaseOutcome> _confirm(BillingSession s) async {
    try {
      s.guard();
      final verified = await syncStatus();
      s.guard();
      if (verified.isPro && !verified.checking && allowsStore(verified)) {
        await writePending(s.id, false);
        s.guard();
        await refreshApp();
        s.guard();
        return PurchaseOutcome.completed;
      }
      // A previously confirmed right is still server authority, but the purchase may be pending.
      await refreshApp();
      s.guard();
    } catch (_) {
      s.guard();
    }
    return PurchaseOutcome.pending;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
