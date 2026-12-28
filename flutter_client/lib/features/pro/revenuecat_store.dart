import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'billing.dart';
import '../../core/supabase_config.dart';

const revenueCatAndroidKey = String.fromEnvironment(
  'REVENUECAT_ANDROID_PUBLIC_SDK_KEY',
);
const isStoreBuild = bool.fromEnvironment('MUSHROOM_RADAR_STORE_BUILD');
const isStagingBillingBuild = bool.fromEnvironment(
  'MUSHROOM_RADAR_STAGING_BILLING_BUILD',
);
const stagingProjectRef = String.fromEnvironment(
  'STAGING_SUPABASE_PROJECT_REF',
);

bool billingBuildAllowed({
  required bool store,
  required bool staging,
  required String projectRef,
  required String url,
}) {
  if (store == staging) return false;
  if (store) return projectRef.isEmpty;
  return RegExp(r'^[a-z0-9]{20}$').hasMatch(projectRef) &&
      (url == 'https://$projectRef.supabase.co' ||
          url == 'https://$projectRef.supabase.co/');
}

bool validAndroidSdkKey(String value) =>
    RegExp(r'^goog_[A-Za-z0-9]+$').hasMatch(value);

class RevenueCatStore implements ProStore {
  @override
  bool get available =>
      !kIsWeb &&
      Platform.isAndroid &&
      billingBuildAllowed(
        store: isStoreBuild,
        staging: isStagingBillingBuild,
        projectRef: stagingProjectRef,
        url: SupabaseConfig.url,
      ) &&
      validAndroidSdkKey(revenueCatAndroidKey);

  @override
  Future<void> identify(String userId, void Function() guard) async {
    if (!available ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
          caseSensitive: false,
        ).hasMatch(userId)) {
      throw StateError('store_unavailable');
    }
    guard();
    final configured = await Purchases.isConfigured;
    guard();
    if (!configured) {
      await Purchases.setLogLevel(LogLevel.error);
      guard();
      final config = PurchasesConfiguration(revenueCatAndroidKey)
        ..appUserID = userId
        ..deviceIdentifierCollectionMode =
            DeviceIdentifierCollectionMode.manualOnly
        ..diagnosticsEnabled = false
        ..pendingTransactionsForPrepaidPlansEnabled = true
        ..shouldShowInAppMessagesAutomatically = false;
      guard();
      await Purchases.configure(config);
    } else {
      final own = await Purchases.appUserID;
      guard();
      // Never logOut (creates an anonymous identity); switch only between registered UUIDs.
      if (own.startsWith(r'$RCAnonymousID:')) {
        throw StateError('unexpected_anonymous_store_identity');
      }
      if (own != userId) {
        guard();
        await Purchases.logIn(userId);
      }
    }
    guard();
    if (await Purchases.appUserID != userId) {
      throw StateError('store_identity_mismatch');
    }
    guard();
  }

  @override
  Future<void> close() async {
    if (available && await Purchases.isConfigured) await Purchases.close();
  }

  @override
  Future<List<ProOffer>> offers() async {
    final offering = (await Purchases.getOfferings()).current;
    if (offering == null) return [];
    final result = <ProOffer>[];
    for (final package in offering.availablePackages) {
      // Owner config: one custom seasonal package "seasonal", and predefined annual.
      final seasonal = package.identifier == 'seasonal';
      final annual = package.packageType == PackageType.annual;
      if (!seasonal && !annual) continue;
      final product = package.storeProduct;
      // Sell only plain base plans; no trials/introductory offers or installment products.
      final options =
          (product.subscriptionOptions ?? const <SubscriptionOption>[])
              .where(
                (o) =>
                    o.isBasePlan &&
                    o.installmentsInfo == null &&
                    o.pricingPhases.length == 1,
              )
              .toList();
      if (options.length != 1) continue;
      final option = options.single, phase = option.fullPricePhase;
      final period = option.billingPeriod;
      if (phase == null ||
          period == null ||
          phase.price.amountMicros <= 0 ||
          period.value <= 0) {
        continue;
      }
      if (annual && period.iso8601 != 'P1Y' && period.iso8601 != 'P12M') {
        continue;
      }
      final renews =
          phase.recurrenceMode == RecurrenceMode.infiniteRecurring &&
          !option.isPrepaid;
      if (!renews && !option.isPrepaid) continue;
      final unit = switch (period.unit.name) {
        'day' => 'дн.',
        'week' => 'тиж.',
        'month' => 'міс.',
        'year' => 'р.',
        _ => null,
      };
      if (unit == null) continue;
      result.add(
        ProOffer(
          id: '${package.identifier}:${option.storeProductId}:${option.id}',
          label: seasonal ? 'Сезонний Pro' : 'Річний Pro',
          price: phase.price.formatted,
          period: '${period.value} $unit',
          renews: renews,
          native: option,
        ),
      );
    }
    return List.unmodifiable(result);
  }

  Future<PurchaseOutcome> _capture(Future<Object?> Function() fn) async {
    try {
      await fn();
      return PurchaseOutcome.completed;
    } on PlatformException catch (e) {
      return switch (PurchasesErrorHelper.getErrorCode(e)) {
        PurchasesErrorCode.purchaseCancelledError => PurchaseOutcome.cancelled,
        PurchasesErrorCode.paymentPendingError => PurchaseOutcome.pending,
        PurchasesErrorCode.productAlreadyPurchasedError =>
          PurchaseOutcome.alreadyPurchased,
        PurchasesErrorCode.receiptAlreadyInUseError ||
        PurchasesErrorCode.receiptInUseByOtherSubscriberError ||
        PurchasesErrorCode.purchaseBelongsToOtherUser =>
          PurchaseOutcome.foreign,
        _ => PurchaseOutcome.unavailable,
      };
    } catch (_) {
      return PurchaseOutcome.unavailable;
    }
  }

  @override
  Future<PurchaseOutcome> buy(ProOffer offer) => _capture(
    () => Purchases.purchase(
      PurchaseParams.subscriptionOption(offer.native as SubscriptionOption),
    ),
  );
  @override
  Future<PurchaseOutcome> restore() async {
    var candidate = false;
    final outcome = await _capture(() async {
      final info = await Purchases.restorePurchases();
      candidate = info.activeSubscriptions.isNotEmpty;
      return info;
    });
    // Store metadata can suggest whether there is anything to restore; access
    // still comes solely from server sync, never from CustomerInfo.
    return outcome == PurchaseOutcome.completed && !candidate
        ? PurchaseOutcome.notFound
        : outcome;
  }
}
