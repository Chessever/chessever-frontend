import 'dart:async';
import 'dart:io' show Platform;

import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/offline_premium_cache.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/appsflyer_service.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart'
    show
        CustomerInfo,
        EntitlementInfo,
        Package,
        PackageType,
        Store,
        SubscriptionOption;
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

final subscriptionProvider =
    StateNotifierProvider<SubscriptionNotifier, SubscriptionState>((ref) {
      final notifier = SubscriptionNotifier();
      // Register global callback for app resume sync
      RevenueCatService().onAppResumeCallback = notifier.syncAndRefresh;
      // `Purchases.configure` runs unawaited during startup, so this notifier
      // is usually built BEFORE the SDK is ready and its first offerings fetch
      // no-ops. Re-run it the moment configure lands.
      RevenueCatService().onSdkStateChanged = notifier.onSdkStateChanged;
      ref.onDispose(() {
        RevenueCatService().onAppResumeCallback = null;
        RevenueCatService().onSdkStateChanged = null;
        // Note: notifier.dispose() is called automatically by StateNotifier
      });
      return notifier;
    });

/// The store this device buys Premium through (null where it buys nothing).
/// Overridden in tests.
final deviceStoreProvider = Provider<PlanStore?>((ref) {
  if (kIsWeb) return null;
  return deviceStoreFor(
    isIOS: Platform.isIOS,
    isAndroid: Platform.isAndroid,
    isMacOS: Platform.isMacOS,
  );
});

/// The subscriber's plan, or null without Premium. A rewarded-ad grant is not
/// Premium here, so its reader keeps a buyable paywall.
final currentPlanProvider = Provider<CurrentPlan?>((ref) {
  final state = ref.watch(subscriptionProvider);
  return resolveCurrentPlan(
    isSubscribed: state.isSubscribed,
    plan: state.plan,
    products: state.products,
    deviceStore: ref.watch(deviceStoreProvider),
    expiresAt: state.expirationDate,
    willRenew: state.willRenew,
  );
});

/// The Premium product a live entitlement from RevenueCat names.
SubscribedPlanInfo planFromEntitlement(EntitlementInfo entitlement) =>
    SubscribedPlanInfo(
      store: planStoreFromRevenueCat(entitlement.store),
      productId: entitlement.productIdentifier,
      productPlanId: entitlement.productPlanIdentifier,
      nonExpiring: entitlement.expirationDate == null,
      expiresAt: DateTime.tryParse(entitlement.expirationDate ?? ''),
      // RevenueCat also reports a failed payment as "will not renew". The
      // store is still trying the card: that plan is not cancelled.
      willRenew:
          entitlement.store != Store.promotional &&
          (entitlement.willRenew ||
              (entitlement.billingIssueDetectedAt != null &&
                  entitlement.unsubscribeDetectedAt == null)),
    );

/// The Premium product the `entitlement` function names, or null when it
/// reports no active Premium.
SubscribedPlanInfo? planFromBackend(BackendEntitlementSnapshot? backend) {
  if (backend == null || !backend.isActive) return null;
  final productId = backend.productId;
  return SubscribedPlanInfo(
    store: backend.isComplimentary
        ? PlanStore.promotional
        : planStoreFromProvider(backend.provider),
    productId: productId,
    interval: backend.interval,
    nonExpiring: backend.expiresAt == null,
    expiresAt: backend.expiresAt,
    willRenew: backend.willRenew,
  );
}

/// The plan to show when both sources name one. RevenueCat's, which names the
/// store precisely, with its own dates: the backend may be reporting another
/// plan, such as a gift year that outlasts a store subscription.
///
/// When both name the same product the backend's lifecycle is the fresher one,
/// and it knows the billing interval of a web (Stripe) plan, which RevenueCat
/// carries only as a `prod_...` id. A grant gives way to a plan the reader
/// bought, and a cancelled plan to one that renews, so they are always led to
/// what they pay for next.
SubscribedPlanInfo? mergePlanSources(
  SubscribedPlanInfo? local,
  BackendEntitlementSnapshot? backend,
) {
  final remote = planFromBackend(backend);
  if (local == null || remote == null) return local ?? remote;
  if (_sameProduct(local.productId, remote.productId)) {
    return SubscribedPlanInfo(
      store: local.store,
      productId: local.productId,
      productPlanId: local.productPlanId,
      interval: local.store == PlanStore.web ? remote.interval : null,
      nonExpiring: local.nonExpiring,
      expiresAt: remote.expiresAt,
      willRenew: remote.willRenew,
    );
  }
  // Lifetime outranks a dated plan, whichever source knows of it.
  if (remote.nonExpiring || remote.interval == 'lifetime') return remote;
  final remoteWasBought =
      remote.store != PlanStore.promotional &&
      remote.store != PlanStore.unknown;
  if (!remoteWasBought || local.nonExpiring) return local;
  final remoteBillsNext = local.willRenew == false && remote.willRenew == true;
  return local.store == PlanStore.promotional || remoteBillsNext
      ? remote
      : local;
}

/// Google Play may name the subscription alone or `subscription:base-plan`.
bool _sameProduct(String? a, String? b) =>
    a != null && b != null && playSubscriptionId(a) == playSubscriptionId(b);

class SubscriptionNotifier extends StateNotifier<SubscriptionState> {
  final RevenueCatService _revenueCat;
  Timer? _periodicSyncTimer;
  Timer? _expirationTimer;

  /// The end date that was already past and has been asked about.
  DateTime? _syncedPastEnd;

  /// In-flight offerings fetch, so concurrent callers share one request.
  Future<void>? _productsFetch;

  /// How often to sync with RevenueCat when app stays open (1 hour)
  static const _periodicSyncInterval = Duration(hours: 1);

  /// Pending offer-code redemption metadata, if the user just opened a
  /// redemption flow. Used to attribute the resulting entitlement transition
  /// to the redemption when the customer-info listener fires.
  _PendingRedemption? _pendingRedemption;

  /// Window for matching an entitlement activation to a pending redemption.
  /// Beyond this, we assume the activation came from elsewhere (cross-device
  /// purchase sync, manual restore, etc.) and don't double-attribute.
  static const _redemptionWindow = Duration(minutes: 30);

  final OfflinePremiumCache _offlineCache;
  final String? Function() _currentUserId;
  String? _stateAccount;
  BackendEntitlementSnapshot? _backendSnapshot;

  /// The plan RevenueCat's last CustomerInfo named. It names the store
  /// precisely (App Store and Mac App Store apart), so it wins over the
  /// backend's provider.
  SubscribedPlanInfo? _localPlan;

  String? _beginAccountRead() {
    final account = _currentUserId();
    if (account != _stateAccount) {
      _stateAccount = account;
      _backendSnapshot = null;
      _localPlan = null;
      _offlineGrantUserId = null;
      _remembered = null;
      _pendingRedemption = null;
      _verdictSettled = false;
      _expirationTimer?.cancel();
      state = SubscriptionState(
        products: state.products,
        isLoadingProducts: state.isLoadingProducts,
        productsError: state.productsError,
      );
    }
    return account;
  }

  bool _ownsAccount(String? account) =>
      mounted && _stateAccount == account && _currentUserId() == account;

  /// The user whose Premium currently stands on [OfflinePremiumCache] alone,
  /// because neither RevenueCat nor the `entitlement` function could answer.
  /// Null when the state came from a live source.
  String? _offlineGrantUserId;

  /// The last confirmation [_rememberPremium] wrote. Read before the store,
  /// whose write may still be in flight when a RevenueCat update and the
  /// first live check land together.
  ({String userId, OfflinePremiumSnapshot snapshot})? _remembered;

  /// Set once the first live check has been written, so the startup seed
  /// from [OfflinePremiumCache] never overwrites a live answer.
  bool _verdictSettled = false;

  /// Mark that the user just initiated a code redemption. Call before
  /// presenting the iOS sheet or launching the Android Play Store deep link.
  void markRedemptionPending({required String source, String? code}) {
    _pendingRedemption = _PendingRedemption(
      source: source,
      code: code,
      initiatedAt: DateTime.now(),
    );
    debugPrint('🎟️ Redemption pending: $source');
  }

  /// The parameters exist for tests; the app builds it with none.
  SubscriptionNotifier({
    RevenueCatService? revenueCat,
    OfflinePremiumCache? offlineCache,
    String? Function()? currentUserId,
  }) : _revenueCat = revenueCat ?? RevenueCatService(),
       _offlineCache = offlineCache ?? const OfflinePremiumCache(),
       _currentUserId = currentUserId ?? _supabaseUserId,
       super(SubscriptionState()) {
    _stateAccount = _currentUserId();
    _revenueCat.setCustomerInfoListener((customerInfo) {
      _updateStateFromCustomerInfo(customerInfo);
    });
    // The SDK may already be ready if this notifier is built late (e.g. the
    // paywall is the first thing to read it). Cover that case too.
    if (_revenueCat.isSdkReady) onSdkStateChanged();
    _initialize();
    unawaited(_seedOfflinePremium());
    _startPeriodicSync();
  }

  /// Without a connection the live checks take seconds to fail, and a reader
  /// who opens a Premium surface meanwhile must not meet the paywall. Stand
  /// the last confirmed Premium in until they answer.
  Future<void> _seedOfflinePremium() async {
    final offline = await _offlinePremium();
    if (offline == null || !mounted || _verdictSettled || state.isSubscribed) {
      return;
    }
    _grantOffline(offline.userId, offline.snapshot);
  }

  static String? _supabaseUserId() {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  /// The signed-in reader's last confirmed Premium, when it still holds.
  Future<({String userId, OfflinePremiumSnapshot snapshot})?>
  _offlinePremium() async {
    final userId = _currentUserId();
    if (userId == null) return null;
    final remembered = _remembered;
    final snapshot = remembered?.userId == userId
        ? remembered!.snapshot
        : await _offlineCache.read(userId);
    if (userId != _currentUserId() ||
        snapshot == null ||
        !snapshot.honoredAt(DateTime.now())) {
      return null;
    }
    return (userId: userId, snapshot: snapshot);
  }

  void _grantOffline(
    String userId,
    OfflinePremiumSnapshot snapshot, {
    bool? isLoading,
    String? managementUrl,
  }) {
    _offlineGrantUserId = userId;
    state = state.copyWith(
      isSubscribed: true,
      isLoading: isLoading,
      expirationDate: snapshot.expiresAt,
      provider: snapshot.provider,
      willRenew: snapshot.willRenew,
      managementUrl: managementUrl,
      plan: state.plan ?? snapshot.plan,
    );
  }

  /// Records a live Premium confirmation for the next offline launch.
  void _rememberPremium() {
    if (!state.isSubscribed || _offlineGrantUserId != null) return;
    final userId = _currentUserId();
    if (userId == null || _stateAccount != userId) return;
    final snapshot = OfflinePremiumSnapshot(
      verifiedAt: DateTime.now(),
      expiresAt: state.expirationDate,
      provider: state.provider,
      willRenew: state.willRenew,
      plan: state.plan,
    );
    _remembered = (userId: userId, snapshot: snapshot);
    unawaited(_offlineCache.write(userId, snapshot));
  }

  /// A reachable `entitlement` function said no: the next offline launch
  /// must not grant Premium either.
  void _forgetPremium() {
    final userId = _currentUserId();
    if (userId == null) return;
    if (_remembered?.userId == userId) _remembered = null;
    unawaited(_offlineCache.clear(userId));
  }

  /// Writes one live check's answer. When neither source vouches for
  /// Premium and the `entitlement` function never answered (offline, outage
  /// or timeout), the last confirmed Premium stands in, so a subscriber keeps
  /// it without a connection.
  Future<void> _applyVerdict(
    CustomerInfo? customerInfo,
    BackendEntitlementSnapshot? backendEntitlement,
    String? account,
  ) async {
    if (!_ownsAccount(account)) return;
    _backendSnapshot = backendEntitlement;
    final localSnapshot = _readLocalSnapshot(customerInfo);
    if (customerInfo != null) _localPlan = localSnapshot.plan;

    final merged = _mergeBackendEntitlement(
      isSubscribed: localSnapshot.isSubscribed,
      expirationDate: localSnapshot.expirationDate,
      willRenew: localSnapshot.willRenew,
      provider: localSnapshot.provider,
      inBillingGracePeriod: localSnapshot.inBillingGracePeriod,
      billingIssueDetectedAt: localSnapshot.billingIssueDetectedAt,
      backendEntitlement: backendEntitlement,
    );

    final offline = !merged.isSubscribed && backendEntitlement == null
        ? await _offlinePremium()
        : null;
    if (!_ownsAccount(account)) return;
    _verdictSettled = true;

    if (offline != null) {
      _grantOffline(
        offline.userId,
        offline.snapshot,
        isLoading: false,
        managementUrl: localSnapshot.managementUrl,
      );
      return;
    }

    _offlineGrantUserId = null;
    state = state.copyWith(
      replaceEntitlement: true,
      isSubscribed: merged.isSubscribed,
      isLoading: false,
      unverified:
          account != null && customerInfo == null && backendEntitlement == null,
      expirationDate: merged.expirationDate,
      managementUrl: localSnapshot.managementUrl,
      willRenew: merged.willRenew,
      provider: merged.provider,
      inBillingGracePeriod: merged.inBillingGracePeriod,
      billingIssueDetectedAt: merged.billingIssueDetectedAt,
      plan: merged.isSubscribed
          ? mergePlanSources(localSnapshot.plan, backendEntitlement)
          : null,
    );

    if (merged.isSubscribed) {
      _rememberPremium();
      // Schedule expiration check if subscribed
      if (merged.expirationDate != null) _scheduleExpirationCheck();
    } else if (backendEntitlement != null) {
      _forgetPremium();
    }
  }

  /// Called when `Purchases.configure` completes. Loads the offerings the
  /// constructor could not.
  void onSdkStateChanged() {
    if (state.products.isNotEmpty) return;
    unawaited(_reloadProductsAfterCurrentFetch());
  }

  Future<void> _reloadProductsAfterCurrentFetch() async {
    // Configuration can finish in the same turn as the constructor's initial
    // not-configured fetch. Let that no-op unwind, then start a real request.
    final inFlight = _productsFetch;
    if (inFlight != null) await inFlight;
    if (!mounted || state.products.isNotEmpty) return;
    await loadProducts(force: true);
  }

  /// Fetch offerings into state. Safe to call repeatedly — concurrent calls
  /// collapse onto the in-flight fetch so a burst of paywall opens does not
  /// stampede the store.
  Future<void> loadProducts({bool force = false}) async {
    if (!force && state.products.isNotEmpty) return;

    final inFlight = _productsFetch;
    if (inFlight != null) return inFlight;

    final fetch = _doLoadProducts();
    _productsFetch = fetch;
    try {
      await fetch;
    } finally {
      _productsFetch = null;
    }
  }

  Future<void> _doLoadProducts() async {
    state = state.copyWith(isLoadingProducts: true, clearProductsError: true);
    final result = await _revenueCat.fetchProducts();
    if (!mounted) return;

    switch (result.status) {
      case OfferingsFetchStatus.success:
        final hasMonthly = result.packages.any(
          (package) => package.packageType == PackageType.monthly,
        );
        final hasAnnual = result.packages.any(
          (package) => package.packageType == PackageType.annual,
        );
        final hasCompleteCatalog = hasMonthly && hasAnnual;
        state = state.copyWith(
          products: result.packages,
          isLoadingProducts: false,
          productsError: hasCompleteCatalog
              ? null
              : 'Some subscription plans are unavailable. Please try again.',
          clearProductsError: hasCompleteCatalog,
        );
      case OfferingsFetchStatus.notConfigured:
        // Not an error the user can act on — configure is still in flight and
        // [onSdkStateChanged] will call us back. Keep the skeleton, no error.
        state = state.copyWith(
          isLoadingProducts: false,
          clearProductsError: true,
        );
      case OfferingsFetchStatus.empty:
        state = state.copyWith(
          isLoadingProducts: false,
          productsError: 'No subscription plans are available right now.',
        );
      case OfferingsFetchStatus.failure:
        state = state.copyWith(
          isLoadingProducts: false,
          productsError:
              "Couldn't load plans. Check your connection and try again.",
        );
    }
  }

  @override
  void dispose() {
    _periodicSyncTimer?.cancel();
    _expirationTimer?.cancel();
    super.dispose();
  }

  /// Start periodic sync timer to catch expirations while app stays open
  void _startPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = Timer.periodic(_periodicSyncInterval, (_) {
      debugPrint('⏰ Periodic subscription sync triggered');
      syncAndRefresh();
    });
  }

  /// Schedule a sync right when the subscription is about to expire
  void _scheduleExpirationCheck() {
    _expirationTimer?.cancel();

    final expirationDate = state.expirationDate;
    if (expirationDate == null || !state.isSubscribed) return;

    final now = DateTime.now();
    final timeUntilExpiration = expirationDate.difference(now);

    // If already expired, sync immediately, but once per end date: a phone
    // whose clock runs ahead hears "still Premium" each time, and asked again
    // at once, without end. The periodic sync goes on asking.
    if (timeUntilExpiration.isNegative) {
      if (_syncedPastEnd == expirationDate) return;
      _syncedPastEnd = expirationDate;
      debugPrint('⚠️ Subscription already expired, syncing now');
      syncAndRefresh();
      return;
    }

    // Schedule sync 1 minute after expiration to catch it promptly
    final syncDelay = timeUntilExpiration + const Duration(minutes: 1);

    // Only schedule if within reasonable timeframe (< 7 days)
    if (syncDelay.inDays < 7) {
      debugPrint(
        '📅 Scheduling expiration check in ${syncDelay.inHours}h ${syncDelay.inMinutes % 60}m',
      );
      _expirationTimer = Timer(syncDelay, () {
        debugPrint('⏰ Expiration timer triggered, syncing subscription status');
        syncAndRefresh();
      });
    }
  }

  /// Each source on its own clock: one that hangs must not cost the answer
  /// the other already gave.
  static Future<T?> _bounded<T>(Future<T?> check) => check
      // A future that can only be non-null refuses a null timeout.
      .then<T?>((answer) => answer)
      .timeout(const Duration(seconds: 12), onTimeout: () => null);

  Future<void> _initialize({bool force = false}) async {
    final account = _beginAccountRead();
    state = state.copyWith(isLoading: true);

    try {
      // Offerings load on their own track (see [loadProducts]) so a failed
      // or not-yet-configured products fetch can retry without stomping the
      // entitlement state — and vice versa.
      unawaited(loadProducts(force: force));

      // Bounded: a hung call here must never strand `isLoading`. Both
      // futures already swallow their own errors and return null, so the
      // timeout is a last-resort backstop, not the primary guard.
      final (customerInfo, backend) = await (
        _bounded(_revenueCat.getCustomerInfo()),
        _bounded(_revenueCat.getBackendEntitlement()),
      ).wait;
      if (!mounted) return;
      await _applyVerdict(customerInfo, backend, account);
    } catch (e) {
      debugPrint('❌ Subscription initialization error: $e');
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  /// Refresh subscription status (call after auth changes)
  Future<void> refresh({bool force = true}) async {
    final account = _beginAccountRead();
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Offerings load on their own track (see [loadProducts]) so a failed
      // or not-yet-configured products fetch can retry without stomping the
      // entitlement state — and vice versa.
      unawaited(loadProducts(force: force));

      // Bounded: a hung call here must never strand `isLoading`. Both
      // futures already swallow their own errors and return null, so the
      // timeout is a last-resort backstop, not the primary guard.
      final (customerInfo, backend) = await (
        _bounded(_revenueCat.getCustomerInfo()),
        _bounded(_revenueCat.getBackendEntitlement()),
      ).wait;
      if (!mounted) return;
      await _applyVerdict(customerInfo, backend, account);
    } catch (e) {
      debugPrint('❌ Subscription refresh error: $e');
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  _LocalEntitlementSnapshot _readLocalSnapshot(CustomerInfo? customerInfo) {
    if (customerInfo == null) return const _LocalEntitlementSnapshot.empty();

    final entitlement =
        customerInfo.entitlements.active[RevenueCatService.premiumEntitlement];
    final isSubscribed = entitlement != null;

    DateTime? expirationDate;
    bool willRenew = true;
    String? provider;
    DateTime? billingIssueDetectedAt;
    if (entitlement != null) {
      if (entitlement.expirationDate != null) {
        expirationDate = DateTime.tryParse(entitlement.expirationDate!);
      }
      willRenew = entitlement.willRenew;
      provider = switch (entitlement.store) {
        Store.appStore || Store.macAppStore => 'apple',
        Store.playStore => 'google',
        Store.stripe => 'stripe',
        _ => 'revenuecat',
      };
      if (entitlement.billingIssueDetectedAt != null) {
        billingIssueDetectedAt = DateTime.tryParse(
          entitlement.billingIssueDetectedAt!,
        );
      }
    }

    return _LocalEntitlementSnapshot(
      isSubscribed: isSubscribed,
      expirationDate: expirationDate,
      willRenew: willRenew,
      provider: provider,
      managementUrl: customerInfo.managementURL,
      inBillingGracePeriod: billingIssueDetectedAt != null,
      billingIssueDetectedAt: billingIssueDetectedAt,
      plan: entitlement == null ? null : planFromEntitlement(entitlement),
    );
  }

  /// Sync purchases with RevenueCat servers and update local state.
  /// Call this on app resume/foreground to catch expired subscriptions.
  Future<void> syncAndRefresh() async {
    final account = _beginAccountRead();
    try {
      final (customerInfo, backend) = await (
        _bounded(_revenueCat.syncPurchases()),
        _bounded(_revenueCat.getBackendEntitlement()),
      ).wait;
      await _applyVerdict(customerInfo, backend, account);
    } catch (e) {
      debugPrint('❌ Subscription sync error: $e');
    }
  }

  /// Update state from CustomerInfo (used by listener and sync)
  void _updateStateFromCustomerInfo(CustomerInfo customerInfo) {
    if (!mounted) return;
    _beginAccountRead();
    final backend = _backendSnapshot;
    final entitlement =
        customerInfo.entitlements.active[RevenueCatService.premiumEntitlement];
    final isSubscribed = backend?.isActive ?? (entitlement != null);
    _localPlan = entitlement == null ? null : planFromEntitlement(entitlement);

    DateTime? expirationDate;
    bool willRenew = true;
    String? activeProductId;
    DateTime? billingIssueDetectedAt;
    if (entitlement != null) {
      if (entitlement.expirationDate != null) {
        expirationDate = DateTime.tryParse(entitlement.expirationDate!);
      }
      willRenew = entitlement.willRenew;
      activeProductId = entitlement.productIdentifier;
      if (entitlement.billingIssueDetectedAt != null) {
        billingIssueDetectedAt = DateTime.tryParse(
          entitlement.billingIssueDetectedAt!,
        );
      }
    }
    if (backend != null) {
      expirationDate = backend.expiresAt;
      willRenew = backend.willRenew;
      activeProductId = backend.productId;
      billingIssueDetectedAt = backend.billingIssueDetectedAt;
    }

    final previouslySubscribed = state.isSubscribed;
    // Without a live verdict, retain this account's previously verified access.
    final keepsOfflineGrant =
        backend == null &&
        !isSubscribed &&
        _offlineGrantUserId != null &&
        _offlineGrantUserId == _currentUserId();
    if (!keepsOfflineGrant) _offlineGrantUserId = null;
    final nextIsSubscribed =
        isSubscribed ||
        (backend == null &&
            state.isSubscribed &&
            (state.provider == 'stripe' || keepsOfflineGrant));
    state = state.copyWith(
      replaceEntitlement: backend != null || isSubscribed,
      unverified: false,
      isSubscribed: nextIsSubscribed,
      expirationDate: isSubscribed ? expirationDate : state.expirationDate,
      managementUrl: customerInfo.managementURL?.isNotEmpty == true
          ? customerInfo.managementURL
          : state.managementUrl,
      willRenew: isSubscribed ? willRenew : state.willRenew,
      provider:
          backend?.provider ??
          (isSubscribed
              ? _readLocalSnapshot(customerInfo).provider
              : state.provider),
      // Only the RevenueCat-side billing-grace flag survives the listener
      // update. Stripe past_due is re-read by _refreshBackendEntitlement so
      // we don't clobber it here. When this listener fires for a non-RC
      // user, keep the prior backend-derived flag.
      inBillingGracePeriod: isSubscribed
          ? (backend?.inBillingGracePeriod ?? (billingIssueDetectedAt != null))
          : state.inBillingGracePeriod,
      billingIssueDetectedAt: isSubscribed
          ? billingIssueDetectedAt
          : state.billingIssueDetectedAt,
      plan: isSubscribed
          ? mergePlanSources(_localPlan, backend)
          : (backend != null ? null : state.plan),
    );

    // Log subscription status changes for debugging
    if (previouslySubscribed != nextIsSubscribed) {
      debugPrint(
        '🔄 Subscription status changed: $previouslySubscribed → $nextIsSubscribed',
      );
    }

    // Inactive→active transition with a pending redemption means the user
    // just successfully redeemed an offer code. Fire the AppsFlyer completion
    // event with the captured metadata so partner dashboards see the funnel
    // close. Direct purchases go through `purchaseSubscription` and already
    // log via that path, so we'd double-count if we didn't gate on the
    // pending-redemption marker.
    if (!previouslySubscribed && nextIsSubscribed) {
      _maybeAttributeRedemption(activeProductId);
    }

    if (isSubscribed) _rememberPremium();

    // Schedule a check for when subscription expires (if subscribed)
    if (nextIsSubscribed && expirationDate != null) {
      _scheduleExpirationCheck();
    }

    unawaited(_refreshBackendEntitlement());
  }

  _MergedSubscription _mergeBackendEntitlement({
    required bool isSubscribed,
    required DateTime? expirationDate,
    required bool willRenew,
    required String? provider,
    required bool inBillingGracePeriod,
    required DateTime? billingIssueDetectedAt,
    required BackendEntitlementSnapshot? backendEntitlement,
  }) {
    if (backendEntitlement == null) {
      return _MergedSubscription(
        isSubscribed: isSubscribed,
        expirationDate: expirationDate,
        willRenew: willRenew,
        provider: provider,
        inBillingGracePeriod: inBillingGracePeriod,
        billingIssueDetectedAt: billingIssueDetectedAt,
      );
    }

    return _MergedSubscription(
      isSubscribed: backendEntitlement.isActive,
      expirationDate: backendEntitlement.expiresAt,
      willRenew: backendEntitlement.willRenew,
      provider: backendEntitlement.provider ?? provider,
      // A reachable authority provides the current lifecycle across stores.
      inBillingGracePeriod:
          backendEntitlement.isActive &&
          backendEntitlement.inBillingGracePeriod,
      billingIssueDetectedAt: backendEntitlement.billingIssueDetectedAt,
    );
  }

  Future<void> _refreshBackendEntitlement() async {
    final account = _beginAccountRead();
    final backendEntitlement = await _revenueCat.getBackendEntitlement();
    if (!_ownsAccount(account)) return;
    _backendSnapshot = backendEntitlement;
    if (backendEntitlement == null) return;

    if (backendEntitlement.isActive) {
      _offlineGrantUserId = null;
      state = state.copyWith(
        replaceEntitlement: true,
        unverified: false,
        isSubscribed: true,
        expirationDate: backendEntitlement.expiresAt,
        willRenew: backendEntitlement.willRenew,
        provider: backendEntitlement.provider,
        managementUrl: backendEntitlement.provider == 'stripe'
            ? null
            : state.managementUrl,
        inBillingGracePeriod: backendEntitlement.inBillingGracePeriod,
        billingIssueDetectedAt: backendEntitlement.billingIssueDetectedAt,
        plan: mergePlanSources(_localPlan, backendEntitlement),
      );
      _rememberPremium();
      if (backendEntitlement.expiresAt != null) {
        _scheduleExpirationCheck();
      }
      return;
    }

    {
      _offlineGrantUserId = null;
      state = state.copyWith(
        replaceEntitlement: true,
        unverified: false,
        isSubscribed: false,
        willRenew: false,
        provider: backendEntitlement.provider,
        inBillingGracePeriod: false,
        billingIssueDetectedAt: null,
      );
    }
    if (!state.isSubscribed) _forgetPremium();
  }

  void _maybeAttributeRedemption(String? productId) {
    final pending = _pendingRedemption;
    if (pending == null) return;

    final age = DateTime.now().difference(pending.initiatedAt);
    if (age > _redemptionWindow) {
      debugPrint(
        '🎟️ Pending redemption expired (${age.inMinutes}m old), discarding',
      );
      _pendingRedemption = null;
      return;
    }

    debugPrint('🎟️ Attributing redemption: ${pending.source}');
    unawaited(
      AppsflyerService.instance.logRedemptionCompleted(
        source: pending.source,
        code: pending.code,
        productId: productId,
      ),
    );

    // Track the activation funnel without treating the package list price as
    // revenue. RevenueCat's confirmed receipt supplies the actual paid amount.
    if (productId != null) {
      Package? matchedPackage;
      for (final pkg in state.products) {
        if (pkg.storeProduct.identifier == productId) {
          matchedPackage = pkg;
          break;
        }
      }
      if (matchedPackage != null) {
        unawaited(
          AppsflyerService.instance.logSubscriptionPurchase(
            productId: productId,
            price: matchedPackage.storeProduct.price,
            currency: matchedPackage.storeProduct.currencyCode,
            packageType: matchedPackage.packageType.toString(),
          ),
        );
      } else {
        debugPrint(
          '🎟️ No package matched $productId — skipping af_subscribe mirror',
        );
      }
    }

    _pendingRedemption = null;
  }

  /// Tells Amplitude and AppsFlyer of a new subscription. A free trial is its
  /// own event and carries no sale price: nothing was paid yet, and many end
  /// before the first charge.
  ///
  /// The price of a sale is the plan's list price, an upper bound: RevenueCat's
  /// webhook holds what was really paid for a discounted first period.
  void _trackNewSubscription(
    Package package, {
    required bool startedTrial,
    String? offerId,
  }) {
    final product = package.storeProduct;
    final packageType = package.packageType.toString();
    AnalyticsService.instance.trackEventDetached(
      startedTrial ? 'Subscription Trial Started' : 'Subscription Purchased',
      properties: {
        'product_id': product.identifier,
        'package_type': packageType,
        (startedTrial ? 'renewal_price' : 'price'): product.price,
        'currency_code': product.currencyCode,
        'offer_id': ?offerId,
      },
    );
    // Drives partner payout reporting and store-level ROAS dashboards.
    unawaited(
      AppsflyerService.instance.logSubscriptionPurchase(
        productId: product.identifier,
        price: product.price,
        currency: product.currencyCode,
        packageType: packageType,
        isTrial: startedTrial,
      ),
    );
  }

  /// Purchase a subscription package
  /// Returns the result indicating success, cancellation, or error
  Future<PurchaseAttemptResult> purchaseSubscription(Package package) async {
    final account = _beginAccountRead();
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await _revenueCat.purchaseSubscription(package);
      if (!_ownsAccount(account)) {
        return PurchaseAttemptResult.error(
          'Account changed. Please try again.',
        );
      }

      if (result.success) {
        _backendSnapshot = null;
        _offlineGrantUserId = null;
        state = state.copyWith(
          isSubscribed: true,
          isLoading: false,
          provider: 'revenuecat',
        );
        _rememberPremium();

        _trackNewSubscription(package, startedTrial: result.startedTrial);
      } else if (result.wasCancelled) {
        // User cancelled - not an error, just reset loading state
        state = state.copyWith(isLoading: false);
      } else {
        // Actual error occurred
        state = state.copyWith(
          isLoading: false,
          error: result.errorMessage ?? kPurchaseFallbackMessage,
        );
      }

      return result;
    } catch (e) {
      debugPrint('❌ Purchase exception: $e');
      final message = classifyPurchaseError(e).userMessage;
      state = state.copyWith(error: message, isLoading: false);
      return PurchaseAttemptResult.error(message);
    }
  }

  /// Purchase a specific Google Play subscription offer (e.g. a code-gated
  /// 20%-off offer) attached to [package]'s base plan. Mirrors
  /// [purchaseSubscription] for analytics: success activates the entitlement,
  /// fires the same Amplitude/AppsFlyer events, and returns the same result
  /// shape. Android-only — calling on iOS will surface as an error from the
  /// underlying SDK.
  Future<PurchaseAttemptResult> purchaseSubscriptionOption(
    Package package,
    SubscriptionOption option,
  ) async {
    final account = _beginAccountRead();
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await _revenueCat.purchaseSubscriptionOption(option);
      if (!_ownsAccount(account)) {
        return PurchaseAttemptResult.error(
          'Account changed. Please try again.',
        );
      }

      if (result.success) {
        _backendSnapshot = null;
        _offlineGrantUserId = null;
        state = state.copyWith(
          isSubscribed: true,
          isLoading: false,
          provider: 'revenuecat',
        );
        _rememberPremium();

        _trackNewSubscription(
          package,
          startedTrial: result.startedTrial,
          offerId: option.id,
        );
      } else if (result.wasCancelled) {
        state = state.copyWith(isLoading: false);
      } else {
        state = state.copyWith(
          isLoading: false,
          error: result.errorMessage ?? kPurchaseFallbackMessage,
        );
      }

      return result;
    } catch (e) {
      debugPrint('❌ Offer purchase exception: $e');
      final message = classifyPurchaseError(e).userMessage;
      state = state.copyWith(error: message, isLoading: false);
      return PurchaseAttemptResult.error(message);
    }
  }

  /// Switches a Google Play subscriber's plan to [package]. Google Play is
  /// told which subscription it replaces, so no second one starts. Refused
  /// for an App Store plan, which is changed on Apple's own page
  /// ([CurrentPlan.switchesInStore]).
  ///
  /// Not a new subscription: no AppsFlyer purchase event, and the paywall
  /// closes on the returned result (the entitlement was active before).
  Future<PurchaseAttemptResult> changePlan(
    Package package,
    CurrentPlan current,
  ) async {
    final oldProductId = current.productId;
    if (!current.canSwitch || current.switchesInStore || oldProductId == null) {
      return PurchaseAttemptResult.error('This plan cannot be changed here.');
    }
    final account = _beginAccountRead();
    state = state.copyWith(isLoading: true, error: null);
    try {
      final result = await _revenueCat.changeSubscriptionPlan(
        package,
        replacingProductId: playSubscriptionId(oldProductId),
      );
      if (!_ownsAccount(account)) {
        return PurchaseAttemptResult.error(
          'Account changed. Please try again.',
        );
      }
      if (result.success) {
        AnalyticsService.instance.trackEventDetached(
          'Subscription Plan Changed',
          properties: {
            'from_product_id': oldProductId,
            'to_product_id': package.storeProduct.identifier,
            'package_type': package.packageType.toString(),
          },
        );
        state = state.copyWith(isLoading: false);
        unawaited(syncAndRefresh());
      } else if (result.wasCancelled) {
        state = state.copyWith(isLoading: false);
      } else {
        state = state.copyWith(
          isLoading: false,
          error: result.errorMessage ?? kPurchaseFallbackMessage,
        );
      }
      return result;
    } catch (e) {
      debugPrint('❌ Plan change exception: $e');
      final message = classifyPurchaseError(e).userMessage;
      state = state.copyWith(error: message, isLoading: false);
      return PurchaseAttemptResult.error(message);
    }
  }

  /// Whether the account has Premium after asking the store again. When it is
  /// false and the state has an error, that could not be found out.
  Future<bool> restorePurchases() async {
    final account = _beginAccountRead();
    state = state.copyWith(isLoading: true, error: null);

    var asked = true;
    try {
      await _revenueCat.restorePurchases();
    } catch (e) {
      debugPrint('❌ Restore purchases error: $e');
      asked = false;
    }
    if (!_ownsAccount(account)) return false;
    // Also when the store failed: Premium bought on the web is not its to know.
    await refresh(force: false);
    if (!_ownsAccount(account)) return false;
    if (!state.isSubscribed && (!asked || state.unverified)) {
      state = state.copyWith(
        error: 'Could not restore purchases. Please try again.',
      );
    }
    return state.isSubscribed;
  }

  /// Clear error state
  void clearError() {
    state = state.copyWith(error: null);
  }
}

class SubscriptionState {
  final bool isSubscribed;
  final bool isLoading;

  /// Nobody could say whether this account has Premium: the last check got no
  /// answer from the store or the `entitlement` function, and this phone
  /// remembers none (a reinstall). [isSubscribed] is false, but it is not a
  /// "no", and a plan must not be sold on it.
  final bool unverified;
  final List<Package> products;

  /// True while an offerings fetch is in flight. Distinct from [isLoading],
  /// which covers entitlement/customer-info work.
  final bool isLoadingProducts;

  /// Set when the last offerings fetch failed in a way the user should be
  /// told about. Null when products loaded, or while a retry is pending.
  /// The paywall renders a retry affordance on this instead of shimmering
  /// forever.
  final String? productsError;

  final String? error;
  final DateTime? expirationDate;
  final String? managementUrl;
  final String? provider;

  /// True if the subscription will auto-renew at the end of the billing period.
  /// False if user has cancelled (but may still have access until expirationDate).
  final bool willRenew;

  /// True when the store reports a failed payment but the entitlement is
  /// still active — i.e. the user is inside the platform's billing-retry
  /// grace window. App Store gives ~16 days, Play ~7 days, Stripe is whatever
  /// retry schedule we configured. Use this to nudge the user to update their
  /// card BEFORE the entitlement flips to expired.
  final bool inBillingGracePeriod;

  /// When the billing issue was first detected (RC reports it on the
  /// EntitlementInfo; Stripe surfaces it via past_due status). Null when no
  /// billing issue. Used purely for display / copy.
  final DateTime? billingIssueDetectedAt;

  /// The active Premium product as the live sources name it (store, product,
  /// period). Null without Premium, or when Premium stands on the offline
  /// cache alone. Read it through [currentPlanProvider].
  final SubscribedPlanInfo? plan;

  SubscriptionState({
    this.isSubscribed = false,
    this.isLoading = false,
    this.unverified = false,
    this.products = const [],
    this.isLoadingProducts = false,
    this.productsError,
    this.error,
    this.expirationDate,
    this.managementUrl,
    this.provider,
    this.willRenew = true,
    this.inBillingGracePeriod = false,
    this.billingIssueDetectedAt,
    this.plan,
  });

  SubscriptionState copyWith({
    bool replaceEntitlement = false,
    bool? isSubscribed,
    bool? isLoading,
    bool? unverified,
    List<Package>? products,
    bool? isLoadingProducts,
    String? productsError,
    bool clearProductsError = false,
    String? error,
    DateTime? expirationDate,
    String? managementUrl,
    String? provider,
    bool? willRenew,
    bool? inBillingGracePeriod,
    DateTime? billingIssueDetectedAt,
    SubscribedPlanInfo? plan,
  }) {
    return SubscriptionState(
      isSubscribed: isSubscribed ?? this.isSubscribed,
      isLoading: isLoading ?? this.isLoading,
      unverified: unverified ?? this.unverified,
      products: products ?? this.products,
      isLoadingProducts: isLoadingProducts ?? this.isLoadingProducts,
      productsError: clearProductsError
          ? null
          : (productsError ?? this.productsError),
      error: error,
      expirationDate: replaceEntitlement
          ? expirationDate
          : (expirationDate ?? this.expirationDate),
      managementUrl: replaceEntitlement
          ? managementUrl
          : (managementUrl ?? this.managementUrl),
      provider: replaceEntitlement ? provider : (provider ?? this.provider),
      willRenew: willRenew ?? this.willRenew,
      inBillingGracePeriod: inBillingGracePeriod ?? this.inBillingGracePeriod,
      billingIssueDetectedAt: replaceEntitlement
          ? billingIssueDetectedAt
          : (billingIssueDetectedAt ?? this.billingIssueDetectedAt),
      plan: replaceEntitlement ? plan : (plan ?? this.plan),
    );
  }
}

class _MergedSubscription {
  const _MergedSubscription({
    required this.isSubscribed,
    required this.expirationDate,
    required this.willRenew,
    required this.provider,
    required this.inBillingGracePeriod,
    required this.billingIssueDetectedAt,
  });

  final bool isSubscribed;
  final DateTime? expirationDate;
  final bool willRenew;
  final String? provider;
  final bool inBillingGracePeriod;
  final DateTime? billingIssueDetectedAt;
}

class _LocalEntitlementSnapshot {
  const _LocalEntitlementSnapshot({
    required this.isSubscribed,
    required this.expirationDate,
    required this.willRenew,
    required this.provider,
    required this.managementUrl,
    required this.inBillingGracePeriod,
    required this.billingIssueDetectedAt,
    this.plan,
  });

  const _LocalEntitlementSnapshot.empty()
    : isSubscribed = false,
      expirationDate = null,
      willRenew = true,
      provider = null,
      managementUrl = null,
      inBillingGracePeriod = false,
      billingIssueDetectedAt = null,
      plan = null;

  final bool isSubscribed;
  final DateTime? expirationDate;
  final bool willRenew;
  final String? provider;
  final String? managementUrl;
  final bool inBillingGracePeriod;
  final DateTime? billingIssueDetectedAt;
  final SubscribedPlanInfo? plan;
}

class _PendingRedemption {
  _PendingRedemption({
    required this.source,
    required this.initiatedAt,
    this.code,
  });

  final String source;
  final String? code;
  final DateTime initiatedAt;
}
