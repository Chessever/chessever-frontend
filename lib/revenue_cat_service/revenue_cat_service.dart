import 'dart:async';

import 'package:chessever2/services/code_version.dart';
import 'package:chessever2/services/restart_safety.dart';
import 'package:chessever2/revenue_cat_service/billing_account_queue.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Result of a purchase attempt
class PurchaseAttemptResult {
  final bool success;
  final bool wasCancelled;
  final bool isPending;

  /// The purchase began with the store's free trial: nothing was paid yet.
  final bool startedTrial;
  final String? errorMessage;

  const PurchaseAttemptResult({
    required this.success,
    this.wasCancelled = false,
    this.isPending = false,
    this.startedTrial = false,
    this.errorMessage,
  });

  factory PurchaseAttemptResult.success({bool startedTrial = false}) =>
      PurchaseAttemptResult(success: true, startedTrial: startedTrial);

  factory PurchaseAttemptResult.cancelled() =>
      const PurchaseAttemptResult(success: false, wasCancelled: true);

  factory PurchaseAttemptResult.pending(String message) => PurchaseAttemptResult(
    success: false,
    isPending: true,
    errorMessage: message,
  );

  factory PurchaseAttemptResult.error(String message) =>
      PurchaseAttemptResult(success: false, errorMessage: message);
}

/// Classification of an error thrown during a subscription purchase:
/// whether the reader actually cancelled, whether the store is holding a
/// normal pending payment (cash, bank approval), the canonical error code for
/// telemetry, and a plain sentence the paywall can show.
@immutable
class PurchaseErrorClassification {
  const PurchaseErrorClassification({
    required this.isCancelled,
    this.isPending = false,
    required this.errorCode,
    required this.userMessage,
  });

  final bool isCancelled;
  final bool isPending;
  final String errorCode;
  final String userMessage;
}

const kPurchaseFallbackMessage =
    'Could not complete the purchase. Please try again.';

/// Sorts a thrown purchase error into cancellation vs actionable failure
/// without matching broad substrings like "user" that swallow real Play
/// Billing errors (for example PurchaseNotAllowedError).
PurchaseErrorClassification classifyPurchaseError(Object error) {
  PurchasesErrorCode? code;
  if (error is PurchasesErrorCode) {
    code = error;
  } else if (error is PlatformException) {
    try {
      final parsed = PurchasesErrorHelper.getErrorCode(error);
      if (parsed != PurchasesErrorCode.unknownError) code = parsed;
    } catch (_) {
      code = null;
    }
    if (code == null) {
      if (error.code == 'PURCHASE_CANCELLED') {
        code = PurchasesErrorCode.purchaseCancelledError;
      } else {
        final msg = (error.message ?? '').toLowerCase();
        if (msg.contains('cancelled') || msg.contains('canceled')) {
          code = PurchasesErrorCode.purchaseCancelledError;
        }
      }
    }
  } else if (error is TimeoutException) {
    return const PurchaseErrorClassification(
      isCancelled: false,
      errorCode: 'TimeoutException',
      userMessage:
          'No connection to the store. Check your connection and try again.',
    );
  } else if (error is StateError) {
    if (error.message == 'Sign in before making a purchase.') {
      return const PurchaseErrorClassification(
        isCancelled: false,
        errorCode: 'account_required',
        userMessage: 'Sign in before making a purchase.',
      );
    }
    if (error.message == 'Account changed. Please try again.') {
      return const PurchaseErrorClassification(
        isCancelled: false,
        errorCode: 'account_changed',
        userMessage: 'Account changed. Please try again.',
      );
    }
  }

  if (code == PurchasesErrorCode.purchaseCancelledError) {
    return const PurchaseErrorClassification(
      isCancelled: true,
      errorCode: 'purchaseCancelledError',
      userMessage: '',
    );
  }

  if (code == PurchasesErrorCode.paymentPendingError) {
    return const PurchaseErrorClassification(
      isCancelled: false,
      isPending: true,
      errorCode: 'paymentPendingError',
      userMessage:
          'Your payment is pending. Premium will unlock once the store approves it.',
    );
  }

  final canonicalCode = code != null
      ? code.name
      : error is PlatformException
      ? RevenueCatService._storeErrorCode(error)
      : error.runtimeType.toString();

  final message = switch (code) {
    PurchasesErrorCode.networkError ||
    PurchasesErrorCode.offlineConnectionError ||
    PurchasesErrorCode.apiEndpointBlocked ||
    PurchasesErrorCode.productRequestTimeout =>
      'No connection to the store. Check your connection and try again.',
    PurchasesErrorCode.purchaseNotAllowedError ||
    PurchasesErrorCode.insufficientPermissionsError ||
    PurchasesErrorCode.ineligibleError =>
      'Purchases are not allowed on this store account or device.',
    PurchasesErrorCode.productAlreadyPurchasedError =>
      'You already own this plan. Tap Restore to unlock Premium.',
    PurchasesErrorCode.receiptAlreadyInUseError ||
    PurchasesErrorCode.receiptInUseByOtherSubscriberError ||
    PurchasesErrorCode.purchaseBelongsToOtherUser =>
      'This subscription is already linked to another ChessEver account.',
    PurchasesErrorCode.operationAlreadyInProgressError =>
      'A purchase is already in progress. Please wait a moment.',
    PurchasesErrorCode.storeProblemError ||
    PurchasesErrorCode.productNotAvailableForPurchaseError ||
    PurchasesErrorCode.configurationError =>
      'The store could not complete this purchase right now. Please try again.',
    _ => kPurchaseFallbackMessage,
  };

  return PurchaseErrorClassification(
    isCancelled: false,
    errorCode: canonicalCode,
    userMessage: message,
  );
}

/// What became of a collection product purchase
/// ([RevenueCatService.purchaseCollectionProduct]). A collection product is
/// a consumable on no entitlement: success is a store transaction, never an
/// entitlement, and ownership is the server ledger's to grant.
sealed class CollectionStorePurchase {
  const CollectionStorePurchase();
}

/// The store charged the reader. [transactionId] is the store's id for it
/// (empty in the rare answer that carries none: the server reconciles it).
final class CollectionStorePurchased extends CollectionStorePurchase {
  const CollectionStorePurchased({
    required this.transactionId,
    required this.productId,
  });

  final String transactionId;
  final String productId;
}

/// The reader backed out of the store's sheet.
final class CollectionStoreCancelled extends CollectionStorePurchase {
  const CollectionStoreCancelled();
}

/// The store holds the payment for approval (Ask to Buy, a slow method):
/// "Your payment is pending. It unlocks when the store approves it."
final class CollectionStorePending extends CollectionStorePurchase {
  const CollectionStorePending();
}

/// The store still holds an earlier purchase of this product unfinished
/// (Play's ITEM_ALREADY_OWNED until a consumable is consumed): sync, ask
/// the server to reconcile, then try once more.
final class CollectionStoreAlreadyPurchased extends CollectionStorePurchase {
  const CollectionStoreAlreadyPurchased();
}

/// Anything else, by its store error [code].
final class CollectionStoreFailed extends CollectionStorePurchase {
  const CollectionStoreFailed(this.code, [this.message]);

  final String code;
  final String? message;
}

/// Collection products are on the price ladder: `col_` and the price in
/// cents (`col_0999` ... `col_39999`).
bool isCollectionProductId(String id) => RegExp(r'^col_\d{4,5}$').hasMatch(id);

/// Outcome of an offerings fetch. The paywall must distinguish these: only
/// [OfferingsFetchStatus.empty] means "there is genuinely nothing to sell".
enum OfferingsFetchStatus {
  /// Packages were returned.
  success,

  /// `Purchases.configure` has not completed yet. Transient — retry when
  /// [RevenueCatService.onSdkStateChanged] fires.
  notConfigured,

  /// The store was reachable but returned no current offering / no packages.
  empty,

  /// Every attempt threw (offline, store outage, SDK error).
  failure,
}

@immutable
class OfferingsFetch {
  const OfferingsFetch._(this.status, this.packages, this.errorMessage);

  const OfferingsFetch.success(List<Package> packages)
    : this._(OfferingsFetchStatus.success, packages, null);

  const OfferingsFetch.notConfigured()
    : this._(OfferingsFetchStatus.notConfigured, const [], null);

  const OfferingsFetch.empty()
    : this._(OfferingsFetchStatus.empty, const [], null);

  const OfferingsFetch.failure(String? errorMessage)
    : this._(OfferingsFetchStatus.failure, const [], errorMessage);

  final OfferingsFetchStatus status;
  final List<Package> packages;
  final String? errorMessage;

  bool get isSuccess => status == OfferingsFetchStatus.success;

  /// True when retrying later could plausibly succeed.
  bool get isRetryable =>
      status == OfferingsFetchStatus.notConfigured ||
      status == OfferingsFetchStatus.failure;
}

class RevenueCatService {
  static String? _supabaseAccount() {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  late final _accountQueue = BillingAccountQueue(_currentAccount);
  final String? Function() _currentAccount;
  final bool Function() _isPermanentAccount;
  void Function(CustomerInfo)? _customerInfoListener;

  Future<T> _forCurrentAccount<T>(
    Future<T> Function() operation, {
    bool requirePermanentAccount = false,
  }) {
    final account = _currentAccount();
    if (account == null ||
        (requirePermanentAccount && !_isPermanentAccount())) {
      return Future.error(StateError('Sign in before making a purchase.'));
    }
    if (requirePermanentAccount) {
      // A purchase: no patch restarts the app under the store's sheet.
      return RestartSafety.instance.during(
        () => _accountQueue.run(account, () => _asAccount(account, operation)),
      );
    }
    return _accountQueue.run(account, () => _asAccount(account, operation));
  }

  Future<T> _asAccount<T>(
    String account,
    Future<T> Function() operation,
  ) async {
    if (await Purchases.appUserID != account) {
      await Purchases.logIn(account);
    }
    if (_currentAccount() != account) {
      throw StateError('Account changed. Please try again.');
    }
    return operation();
  }

  static final RevenueCatService _instance = RevenueCatService._internal();
  factory RevenueCatService() => _instance;
  RevenueCatService._internal()
    : _currentAccount = _supabaseAccount,
      _isPermanentAccount = (() {
        final user = Supabase.instance.client.auth.currentUser;
        return user != null && !user.isAnonymous;
      });

  @visibleForTesting
  RevenueCatService.forTesting(this._currentAccount)
    : _isPermanentAccount = (() => true);

  /// The entitlement identifier for ChessEver premium
  /// Must match the lookup_key in RevenueCat dashboard
  static const String premiumEntitlement = 'Chessever Subscription';

  /// True only after [Purchases.configure] succeeded. ChessEver Test can boot
  /// without a RevenueCat key; every SDK call must no-op until this is true.
  bool _sdkReady = false;
  bool get isSdkReady => _sdkReady;
  Object? _sdkConfigurationError;

  /// The `getOfferings` call still running natively. A timed-out request is
  /// not cancelled (Play Billing can take longer than our timeout to bind on
  /// a cold start), so the next fetch joins it instead of abandoning its
  /// answer and overlapping it with a second store call.
  Future<Offerings>? _offeringsInFlight;

  void Function(CustomerInfo)? _pendingCustomerInfoListener;

  /// Invoked once [markSdkReady] runs. `Purchases.configure` is kicked off
  /// fire-and-forget during startup, so every provider that reads the SDK on
  /// the first frame loses the race and sees an unconfigured SDK. Subscribers
  /// use this to re-run whatever they gave up on.
  void Function()? onSdkStateChanged;

  /// Re-stamp attribution when configuration or the RevenueCat account changes.
  /// Separate from the subscription UI listener so neither replaces the other.
  Future<void> Function()? onAttributionSyncRequested;

  /// Mark the Purchases SDK as configured. Call once after successful
  /// `Purchases.configure` in app startup.
  void markSdkReady() {
    _sdkReady = true;
    _sdkConfigurationError = null;
    final syncAttribution = onAttributionSyncRequested;
    if (syncAttribution != null) unawaited(syncAttribution());
    final pending = _pendingCustomerInfoListener;
    if (pending != null) {
      _pendingCustomerInfoListener = null;
      Purchases.addCustomerInfoUpdateListener(pending);
    }
    try {
      onSdkStateChanged?.call();
    } catch (e) {
      debugPrint('RevenueCatService: SDK state callback failed: $e');
    }
  }

  /// Record a configuration failure so callers see a terminal error instead
  /// of treating the SDK as if startup were still in progress. A late success
  /// clears this through [markSdkReady].
  void markSdkConfigurationFailed(Object error) {
    _sdkReady = false;
    _sdkConfigurationError = error;
    try {
      onSdkStateChanged?.call();
    } catch (callbackError) {
      debugPrint(
        'RevenueCatService: SDK state callback failed: $callbackError',
      );
    }
  }

  /// Callback to be invoked on app resume to sync subscription state.
  /// Set by SubscriptionNotifier to ensure state is updated after sync.
  Future<void> Function()? onAppResumeCallback;

  /// Login user to RevenueCat with their app user ID
  /// Call this when user logs in to your auth system (Supabase)
  Future<void> logIn(String userId) async {
    if (!_sdkReady) return;
    try {
      await _accountQueue.run(userId, () async {
        final result = await Purchases.logIn(userId);
        debugPrint(
          '✅ RevenueCat user logged in: ${result.customerInfo.originalAppUserId}',
        );

        // Capture device identifiers for the RC <> AppsFlyer integration. On
        // iOS this is IDFA (only populated if ATT was granted) + IDFV + IP; on
        // Android this is GAID + Android ID + IP. Idempotent — safe to call on
        // every login.
        try {
          await Purchases.collectDeviceIdentifiers();
        } catch (e) {
          debugPrint('RevenueCatService: collectDeviceIdentifiers failed: $e');
        }
        try {
          await onAttributionSyncRequested?.call();
        } catch (e) {
          debugPrint('RevenueCatService: attribution sync failed: $e');
        }
      });
    } catch (e) {
      debugPrint('❌ RevenueCat login error: $e');
    }
  }

  /// Logout user from RevenueCat
  /// Call this when user logs out of your auth system
  Future<void> logOut() async {
    if (!_sdkReady) return;
    try {
      await _accountQueue.run(_currentAccount(), Purchases.logOut);
      debugPrint('✅ RevenueCat user logged out');
    } catch (e) {
      debugPrint('❌ RevenueCat logout error: $e');
    }
  }

  /// Check if user has active premium subscription
  Future<bool> isSubscribed() async => await checkSubscribed() ?? false;

  /// [isSubscribed], or null when nobody could say: neither the store nor the
  /// `entitlement` function answered. That is not a "no".
  Future<bool?> checkSubscribed() async {
    var storeAnswered = false;
    if (_sdkReady) {
      try {
        final customerInfo = await getCustomerInfo();
        storeAnswered = customerInfo != null;
        // Check for our specific entitlement
        final hasEntitlement =
            customerInfo?.entitlements.active.containsKey(premiumEntitlement) ??
            false;
        if (hasEntitlement) return true;
      } catch (e) {
        debugPrint('Error checking subscription: $e');
      }
    }

    final backendEntitlement = await getBackendEntitlement();
    return backendEntitlement?.isActive ?? (storeAnswered ? false : null);
  }

  /// Get current customer info
  Future<CustomerInfo?> getCustomerInfo() async {
    if (!_sdkReady) return null;
    try {
      final account = _currentAccount();
      if (account == null || await Purchases.appUserID != account) return null;
      final info = await Purchases.getCustomerInfo();
      if (_currentAccount() != account ||
          await Purchases.appUserID != account) {
        return null;
      }
      return info;
    } catch (e) {
      debugPrint('Error getting customer info: $e');
      return null;
    }
  }

  /// Read the Supabase entitlement authority shared by web, desktop, and
  /// mobile. This makes Stripe subscriptions purchased outside the app unlock
  /// mobile while RevenueCat still handles App Store / Play Store purchases.
  Future<BackendEntitlementSnapshot?> getBackendEntitlement() async {
    final session = Supabase.instance.client.auth.currentSession;
    if (session == null) return null;

    try {
      // HARD TIMEOUT — do not remove.
      //
      // This call used to sit inside the same `Future.wait` as the offerings
      // fetch in SubscriptionNotifier._initialize. With no timeout, a hung
      // Edge Function meant `Future.wait` never resolved, so the already-
      // fetched packages were never written to state and the paywall
      // shimmered forever. Regions with poor Supabase connectivity hit this
      // reliably — see Sentry CHESSEVER-XM (521s from India, Retry-After:
      // 120) and CHESSEVER-15J (connection timeouts to the same host).
      //
      // The load is now decoupled, but this call must still be bounded: it
      // gates the entitlement state the whole subscription UI reads.
      final response = await Supabase.instance.client.functions
          .invoke('entitlement', method: HttpMethod.get)
          .timeout(const Duration(seconds: 8));
      if (response.status != 200 || response.data is! Map) {
        debugPrint(
          'Backend entitlement returned ${response.status}: ${response.data}',
        );
        return null;
      }
      return BackendEntitlementSnapshot.fromJson(
        Map<String, dynamic>.from(response.data as Map),
      );
    } catch (e) {
      debugPrint('Error getting backend entitlement: $e');
      return null;
    }
  }

  /// Fetch the current offering's packages.
  ///
  /// Retries with backoff: a single transient failure here used to strand the
  /// paywall on skeleton prices for the whole session, because nothing
  /// re-fetched offerings afterwards. Returns [OfferingsFetch.notConfigured]
  /// when the SDK has not been configured yet — that is a *temporary* state
  /// during startup, not an empty catalog, and callers must retry on
  /// [onSdkStateChanged] rather than treat it as "no products exist".
  Future<OfferingsFetch> fetchProducts({
    int attempts = 3,
    Duration requestTimeout = const Duration(seconds: 5),
  }) async {
    if (!_sdkReady) {
      final configurationError = _sdkConfigurationError;
      return configurationError == null
          ? const OfferingsFetch.notConfigured()
          : OfferingsFetch.failure(
              'RevenueCat configuration failed: $configurationError',
            );
    }

    Object? lastError;
    StackTrace? lastStackTrace;

    for (var attempt = 1; attempt <= attempts; attempt++) {
      try {
        final request = _offeringsInFlight ??= Purchases.getOfferings()
            .whenComplete(() => _offeringsInFlight = null);
        final offerings = await request.timeout(requestTimeout);
        final current = offerings.current;
        if (current != null && current.availablePackages.isNotEmpty) {
          debugPrint('📦 Current offering: ${current.identifier}');
          debugPrint(
            '📦 Available packages: ${current.availablePackages.length}',
          );
          for (final pkg in current.availablePackages) {
            debugPrint(
              '  - ${pkg.packageType}: ${pkg.storeProduct.identifier} @ ${pkg.storeProduct.priceString}',
            );
          }
          return OfferingsFetch.success(current.availablePackages);
        }
        // Reachable but empty. Two very different causes, so keep them
        // distinguishable — this is the branch a device lands in when the
        // STORE returns no products for that particular account (wrong
        // storefront/region, app not installed from Play, sandbox account)
        // even though RevenueCat itself answered fine.
        final hasOffering = current != null;
        debugPrint(
          hasOffering
              ? '⚠️ Current offering "${current.identifier}" has no packages '
                    '— the store returned no products for this account'
              : '⚠️ No current offering returned by RevenueCat',
        );
        unawaited(
          Sentry.captureMessage(
            hasOffering
                ? 'Offering resolved but store returned no products'
                : 'RevenueCat returned no current offering',
            level: SentryLevel.error,
            withScope: (scope) {
              scope.setTag('rc_offerings_error', 'empty');
              scope.setTag('rc_has_current_offering', '$hasOffering');
              if (hasOffering) {
                scope.setTag('rc_offering_id', current.identifier);
              }
            },
          ),
        );
        return const OfferingsFetch.empty();
      } catch (e, stackTrace) {
        lastError = e;
        lastStackTrace = stackTrace;
        debugPrint('Error getting products (attempt $attempt/$attempts): $e');
        // A timed-out method-channel request is still running natively. Do not
        // overlap it with more StoreKit / Play Billing calls.
        if (e is TimeoutException) break;
        if (attempt < attempts) {
          await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
        }
      }
    }

    // Every attempt failed. Surface it — this path is what customers see as a
    // paywall that never loads, and it was previously invisible in production.
    if (lastError != null) {
      final code = _storeErrorCode(lastError);
      if (_deviceSideOfferingsErrors.contains(code)) {
        Sentry.addBreadcrumb(
          Breadcrumb(
            category: 'revenuecat',
            message: 'offerings unavailable: $code',
            level: SentryLevel.warning,
          ),
        );
      } else {
        unawaited(
          Sentry.captureException(
            lastError,
            stackTrace: lastStackTrace,
            withScope: (scope) {
              scope.setTag('rc_offerings_error', code);
              scope.setTag('rc_sdk_ready', '$_sdkReady');
            },
          ),
        );
      }
      return OfferingsFetch.failure('$code: $lastError');
    }
    return const OfferingsFetch.failure(null);
  }

  /// Offerings failures that describe the device or account rather than a
  /// fault we can fix, so they stay breadcrumbs instead of Sentry issues:
  /// Play Billing refusing this user (`PurchaseNotAllowedError`: restricted
  /// or missing Play account, CHESSEVER-1W6/1W7), and the store not answering
  /// within the timeout on a cold start (CHESSEVER-1W8/1WG), which the
  /// in-flight join above and the paywall's own retry already absorb.
  static const Set<String> _deviceSideOfferingsErrors = {
    'PurchaseNotAllowedError',
    'TimeoutException',
  };

  /// Best-effort extraction of the underlying store/SDK error code.
  ///
  /// Every one of these reaches Dart as the same generic `PlatformException`,
  /// so without the code they are indistinguishable in Sentry — yet they mean
  /// completely different things and have different fixes:
  ///
  /// * `STORE_PROBLEM` / `BILLING_UNAVAILABLE` — Play Billing could not bind:
  ///   app not installed from Play (sideloaded), stale Play Store, no Play
  ///   account. Device-side, not ours.
  /// * `CONFIGURATION_ERROR` — SDK key / bundle id / package name mismatch.
  /// * `PRODUCT_NOT_AVAILABLE_FOR_PURCHASE` — store returned no product for
  ///   this account's storefront or region.
  /// * `NETWORK_ERROR` — transient; the retry above usually absorbs it.
  static String _storeErrorCode(Object error) {
    if (error is PlatformException) {
      final details = error.details;
      if (details is Map) {
        final readable = details['readableErrorCode'];
        if (readable is String && readable.isNotEmpty) return readable;
      }
      return error.code;
    }
    if (error is PurchasesErrorCode) return error.name;
    return error.runtimeType.toString();
  }

  /// Back-compat wrapper. Prefer [fetchProducts] — it distinguishes "not
  /// configured yet" and "fetch failed" from "the catalog is empty".
  Future<List<Package>> getProducts() async => (await fetchProducts()).packages;

  /// Which of [productIds] this Apple Account can still take the introductory
  /// offer of. Anything unsure counts as no: Google Play always answers
  /// "unknown", as it lists only the offers a reader can have.
  Future<Set<String>> introOfferEligible(List<String> productIds) async {
    if (!_sdkReady) return const {};
    try {
      final answers = await Purchases.checkTrialOrIntroductoryPriceEligibility(
        productIds,
      ).timeout(const Duration(seconds: 10));
      return {
        for (final MapEntry(:key, :value) in answers.entries)
          if (value.status ==
              IntroEligibilityStatus.introEligibilityStatusEligible)
            key,
      };
    } catch (e) {
      debugPrint('RevenueCatService: intro offer eligibility: $e');
      return const {};
    }
  }

  /// Purchase subscription with proper error handling
  Future<PurchaseAttemptResult> purchaseSubscription(Package package) async {
    return _runPurchase(
      label: package.storeProduct.identifier,
      step: 'purchase',
      plan: package.packageType.name,
      run: () => Purchases.purchase(PurchaseParams.package(package)),
    );
  }

  /// Google Play only: changes the active subscription to [package].
  /// [replacingProductId] names the subscription it replaces (RevenueCat's
  /// product change; Play applies its default replacement mode), so Play
  /// never runs two subscriptions side by side. StoreKit takes no such id: a
  /// purchase from another Apple Account would be a second subscription, so
  /// App Store plans change on Apple's own page.
  Future<PurchaseAttemptResult> changeSubscriptionPlan(
    Package package, {
    required String replacingProductId,
  }) {
    return _runPurchase(
      label: 'change → ${package.storeProduct.identifier}',
      step: 'plan_change',
      plan: package.packageType.name,
      run: () => Purchases.purchase(
        PurchaseParams.package(
          package,
          productChangeInfo: StoreProductChangeInfo(replacingProductId),
        ),
      ),
    );
  }

  /// Android-only. Purchase a specific [SubscriptionOption] (a Google Play
  /// subscription offer attached to a base plan) so a percentage-discount
  /// offer can be applied. Use the matching SubscriptionOption id from
  /// `package.storeProduct.subscriptionOptions` — the base plan itself is
  /// also a SubscriptionOption (`isBasePlan == true`), so this method is
  /// only meaningful when invoking a non-base offer.
  Future<PurchaseAttemptResult> purchaseSubscriptionOption(
    SubscriptionOption option,
  ) async {
    return _runPurchase(
      label: '${option.productId} / offer=${option.id}',
      step: 'offer_purchase',
      plan: option.productId,
      run: () => Purchases.purchase(PurchaseParams.subscriptionOption(option)),
    );
  }

  /// Search across [packages] for a Google Play subscription offer tagged
  /// with [code] (case-insensitive). Returns the matching `(package, option)`
  /// or null if no offer carries that tag.
  ///
  /// Tagging convention: in Play Console, when creating a subscription offer
  /// (eligibility "Developer determined"), add the lowercase code as a tag —
  /// e.g., the offer for code `GOATOTB` is tagged `goatotb`. Tags are exposed
  /// to the SDK as [SubscriptionOption.tags] and survive offer expiration —
  /// when the offer expires or is archived in Play Console, Google stops
  /// returning it, so this lookup naturally fails. No app release is needed
  /// to add, remove, or rotate codes.
  ({Package package, SubscriptionOption option})? findOfferByCode(
    Iterable<Package> packages,
    String code,
  ) {
    final canonical = code.trim().toLowerCase();
    if (canonical.isEmpty) return null;

    for (final package in packages) {
      final options = package.storeProduct.subscriptionOptions;
      if (options == null) continue;
      for (final option in options) {
        if (option.isBasePlan) continue;
        for (final tag in option.tags) {
          if (tag.toLowerCase() == canonical) {
            return (package: package, option: option);
          }
        }
      }
    }
    return null;
  }

  static String _currentStoreTag() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'play_store',
      TargetPlatform.iOS => 'app_store',
      TargetPlatform.macOS => 'mac_app_store',
      _ => 'unknown',
    };
  }

  Future<PurchaseAttemptResult> _runPurchase({
    required String label,
    required String step,
    required String plan,
    required Future<PurchaseResult> Function() run,
  }) async {
    final store = _currentStoreTag();
    void tagPurchaseScope(Scope scope, String errorCode) {
      scope.setTag('rc_purchase_error', errorCode);
      scope.setTag('rc_purchase_store', store);
      scope.setTag('rc_purchase_plan', plan);
      scope.setTag('rc_purchase_step', step);
      scope.setTag('rc_app_version', codeVersion);
    }

    if (!_sdkReady) {
      unawaited(
        Sentry.captureMessage(
          'Subscription purchase attempted before RevenueCat SDK was ready',
          level: SentryLevel.error,
          withScope: (scope) => tagPurchaseScope(scope, 'not_configured'),
        ),
      );
      return PurchaseAttemptResult.error(
        'The store is still starting up. Please try again in a moment.',
      );
    }
    try {
      debugPrint('🛒 Starting purchase for: $label');

      final purchaseResult = await _forCurrentAccount(
        run,
        requirePermanentAccount: true,
      );

      final entitlement =
          purchaseResult.customerInfo.entitlements.active[premiumEntitlement];
      debugPrint('✅ Purchase completed. Active: ${entitlement != null}');

      if (entitlement == null) {
        unawaited(
          Sentry.captureMessage(
            'Subscription purchase completed without activating entitlement',
            level: SentryLevel.error,
            withScope: (scope) => tagPurchaseScope(scope, 'no_entitlement'),
          ),
        );
        return PurchaseAttemptResult.error(
          'Purchase completed, but Premium did not activate yet. Tap Restore or try again.',
        );
      }

      return PurchaseAttemptResult.success(
        startedTrial: entitlement.periodType == PeriodType.trial,
      );
    } catch (e, stackTrace) {
      final classified = classifyPurchaseError(e);
      if (classified.isCancelled) {
        debugPrint('ℹ️ Purchase cancelled by user ($step / $plan)');
        Sentry.addBreadcrumb(
          Breadcrumb(
            category: 'revenuecat',
            message: 'purchase cancelled',
            level: SentryLevel.info,
            data: {
              'step': step,
              'plan': plan,
              'store': store,
              'app_version': codeVersion,
            },
          ),
        );
        return PurchaseAttemptResult.cancelled();
      }
      if (classified.isPending) {
        debugPrint('⏳ Purchase pending ($step / $plan)');
        Sentry.addBreadcrumb(
          Breadcrumb(
            category: 'revenuecat',
            message: 'purchase pending',
            level: SentryLevel.info,
            data: {
              'step': step,
              'plan': plan,
              'store': store,
              'app_version': codeVersion,
            },
          ),
        );
        return PurchaseAttemptResult.pending(classified.userMessage);
      }
      debugPrint('❌ Purchase failed (${classified.errorCode}): $e');
      unawaited(
        Sentry.captureException(
          e,
          stackTrace: stackTrace,
          withScope: (scope) => tagPurchaseScope(scope, classified.errorCode),
        ),
      );
      return PurchaseAttemptResult.error(classified.userMessage);
    }
  }

  /// The store's own listing of one collection product (CONTRACT §4 step
  /// 2), for its localized `priceString`. Never read from offerings:
  /// collection products sit in no offering. Null when the SDK is not ready
  /// or the store does not list it for this account.
  Future<StoreProduct?> loadCollectionProduct(String productId) async {
    if (!_sdkReady) return null;
    try {
      final products = await Purchases.getProducts(
        [productId],
        productCategory: ProductCategory.nonSubscription,
      ).timeout(const Duration(seconds: 10));
      for (final product in products) {
        if (product.identifier == productId) return product;
      }
      return products.length == 1 ? products.single : null;
    } catch (e) {
      debugPrint('RevenueCatService: collection product $productId: $e');
      return null;
    }
  }

  /// Buys one collection product. Not through [_runPurchase], which counts
  /// anything without the Premium entitlement as a failure; a collection
  /// product unlocks nothing in RevenueCat. The reader must hold a
  /// permanent account, as for every purchase.
  Future<CollectionStorePurchase> purchaseCollectionProduct(
    StoreProduct product,
  ) async {
    if (!_sdkReady) return const CollectionStoreFailed('not_configured');
    try {
      final result = await _forCurrentAccount(
        () => Purchases.purchase(PurchaseParams.storeProduct(product)),
        requirePermanentAccount: true,
      );
      return CollectionStorePurchased(
        transactionId: result.storeTransaction.transactionIdentifier,
        productId: result.storeTransaction.productIdentifier,
      );
    } catch (e) {
      return collectionPurchaseOutcomeForError(e);
    }
  }

  /// How a thrown purchase error reads for a collection product.
  @visibleForTesting
  static CollectionStorePurchase collectionPurchaseOutcomeForError(
    Object error,
  ) {
    PurchasesErrorCode? code;
    if (error is PurchasesErrorCode) {
      code = error;
    } else if (error is PlatformException) {
      try {
        code = PurchasesErrorHelper.getErrorCode(error);
      } catch (_) {
        code = null;
      }
      if (code == null || code == PurchasesErrorCode.unknownError) {
        final text = '${error.code} ${error.message}'.toLowerCase();
        if (text.contains('cancel')) return const CollectionStoreCancelled();
      }
    } else if (error is StateError) {
      return CollectionStoreFailed('account', error.message);
    }
    return switch (code) {
      PurchasesErrorCode.purchaseCancelledError =>
        const CollectionStoreCancelled(),
      PurchasesErrorCode.paymentPendingError => const CollectionStorePending(),
      PurchasesErrorCode.productAlreadyPurchasedError =>
        const CollectionStoreAlreadyPurchased(),
      final PurchasesErrorCode c => CollectionStoreFailed(
        c.name,
        error is PlatformException ? error.message : null,
      ),
      null => CollectionStoreFailed(error.runtimeType.toString(), '$error'),
    };
  }

  /// Hands the store's unfinished transactions to RevenueCat (CONTRACT §4:
  /// a collection purchase refused as already purchased). Only on that
  /// error, and only for the signed-in permanent account: the native sync
  /// can move this device's receipts onto it, which [syncPurchases] avoids
  /// for every other path.
  Future<void> syncStoreTransactionsForCollections() async {
    if (!_sdkReady) return;
    try {
      await _forCurrentAccount(
        Purchases.syncPurchases,
        requirePermanentAccount: true,
      );
    } catch (e) {
      debugPrint('RevenueCatService: collection sync failed: $e');
    }
  }

  /// The collection products this account has bought in the store, by
  /// transaction id, from the SDK's cached customer info (no store call).
  Future<Set<String>> collectionTransactionIds() async {
    final info = await getCustomerInfo();
    if (info == null) return const {};
    return {
      for (final t in info.nonSubscriptionTransactions)
        if (isCollectionProductId(t.productIdentifier) &&
            t.transactionIdentifier.isNotEmpty)
          t.transactionIdentifier,
    };
  }

  /// Asks the store for what this account bought; whether Premium is in it.
  /// Throws when the store could not be asked, which is no answer.
  Future<bool> restorePurchases() async {
    if (!_sdkReady) throw StateError('The store is not ready.');
    try {
      final customerInfo = await _forCurrentAccount(
        Purchases.restorePurchases,
        requirePermanentAccount: true,
      );
      final hasEntitlement = customerInfo.entitlements.active.containsKey(
        premiumEntitlement,
      );
      debugPrint('✅ Restore completed. Has entitlement: $hasEntitlement');
      return hasEntitlement;
    } catch (e) {
      debugPrint('❌ Restore error: $e');
      rethrow;
    }
  }

  /// Refresh the signed-in account's subscription status on startup/resume.
  /// Receipt restores stay behind the explicit Restore action: native
  /// syncPurchases can transfer the device's purchases to a different account.
  /// The notifier also refreshes the shared backend entitlement independently.
  Future<CustomerInfo?> syncPurchases() async {
    if (!_sdkReady) return null;
    try {
      // Keep the SDK cache for offline access. getCustomerInfo refreshes stale
      // status without reassigning receipts from the device's store account.
      return await _forCurrentAccount(Purchases.getCustomerInfo);
    } catch (e) {
      debugPrint('❌ RevenueCat sync error: $e');
      return null;
    }
  }

  /// Set up listener for customer info changes
  void setCustomerInfoListener(void Function(CustomerInfo) listener) {
    final previous = _customerInfoListener;
    if (previous != null && _sdkReady) {
      Purchases.removeCustomerInfoUpdateListener(previous);
    }
    // Re-read the current identity. A queued callback can belong to the
    // account that just signed out, even after the SDK has switched users.
    void verifiedListener(CustomerInfo _) {
      unawaited(() async {
        final current = await getCustomerInfo();
        if (current != null) listener(current);
      }());
    }

    _customerInfoListener = verifiedListener;
    if (!_sdkReady) {
      // Provider may construct before configure finishes, or ChessEver Test
      // may intentionally skip RC. Attach later via [markSdkReady].
      _pendingCustomerInfoListener = verifiedListener;
      return;
    }
    Purchases.addCustomerInfoUpdateListener(verifiedListener);
  }

  /// iOS only. Opens Apple's native offer-code redemption sheet.
  /// On Android this is a no-op — codes are redeemed on the Play Store.
  Future<void> presentCodeRedemptionSheet() async {
    if (!_sdkReady) return;
    try {
      await Purchases.presentCodeRedemptionSheet();
    } catch (e) {
      debugPrint('❌ Code redemption sheet error: $e');
    }
  }

  /// Tag the customer record with metadata describing the in-flight code
  /// redemption. RC stores these as customer attributes — they appear in the
  /// RC dashboard and ride along on the webhooks RC fires to integrations
  /// (AppsFlyer, Stripe, Mixpanel), so partner reporting can attribute the
  /// resulting subscription to the correct campaign.
  ///
  /// `affiliateContext` is the parsed AppsFlyer install context
  /// (install_at/af_status plus affiliate_code/campaign/media_source when the
  /// install is non-organic). It is passed in rather than read here so this
  /// layer stays free of AppsFlyer dependencies.
  Future<void> tagRedemptionAttempt({
    required String source,
    String? code,
    Map<String, String>? affiliateContext,
  }) async {
    if (!_sdkReady) return;
    try {
      final attrs = <String, String>{
        'redemption_source': source,
        'redemption_initiated_at': DateTime.now().toUtc().toIso8601String(),
        if (code != null && code.isNotEmpty) 'redemption_code': code,
        if (affiliateContext != null)
          for (final entry in affiliateContext.entries)
            'redemption_${entry.key}': entry.value,
      };
      await Purchases.setAttributes(attrs);
      debugPrint('✅ RevenueCat redemption attributes set: $attrs');
    } catch (e) {
      debugPrint('❌ tagRedemptionAttempt error: $e');
    }
  }
}

@immutable
class BackendEntitlementSnapshot {
  const BackendEntitlementSnapshot({
    required this.isActive,
    this.provider,
    this.expiresAt,
    this.willRenew = false,
    this.productId,
    this.interval,
    this.status,
    this.inBillingGracePeriod = false,
    this.billingIssueDetectedAt,
  });

  final bool isActive;
  final String? provider;
  final DateTime? expiresAt;
  final bool willRenew;
  final String? productId;

  /// Premium that was given, not bought by the reader: a RevenueCat grant, or
  /// a gift year (`gift_claim` records it as a `stripe` row with an end and no
  /// product, which every plan sold on the web has).
  bool get isComplimentary => _isComplimentary(
    provider: provider,
    productId: productId,
    expiresAt: expiresAt,
  );

  static bool _isComplimentary({
    required String? provider,
    required String? productId,
    required DateTime? expiresAt,
  }) => productId == null
      ? provider == 'stripe' && expiresAt != null
      : productId.startsWith('rc_promo_');

  /// Billing interval of the backend's subscription row ('month', 'year'),
  /// when it records one.
  final String? interval;

  /// Raw lifecycle status from the backend mirror — 'active' / 'trialing' /
  /// 'past_due' / 'canceled' / 'paused'. Kept for callers that want the raw
  /// value; the convenience flag below is derived from it.
  final String? status;

  /// True when the backend reports a payment failure but the entitlement
  /// is still honored (Stripe past_due, App Store/Play billing retry that
  /// propagated through the RC webhook). The UI uses this to prompt the
  /// user to update their card before access ends.
  final bool inBillingGracePeriod;

  /// When the billing failure was first observed by the backend. May be
  /// null when the status flips to past_due without a precise timestamp.
  final DateTime? billingIssueDetectedAt;

  factory BackendEntitlementSnapshot.fromJson(Map<String, dynamic> json) {
    final cancelAt = switch (json['cancel_at']) {
      String s => DateTime.tryParse(s),
      _ => null,
    };
    final status = json['status'] as String?;
    final isActive = json['is_premium'] as bool? ?? false;
    final expiresAt = switch (json['expires_at']) {
      String s => DateTime.tryParse(s),
      _ => null,
    };
    final provider = json['provider'] as String?;
    final productId = json['product_id'] as String?;
    return BackendEntitlementSnapshot(
      isActive: isActive,
      provider: provider,
      expiresAt: expiresAt,
      willRenew:
          (json['will_renew'] as bool?) ??
          (isActive &&
              expiresAt != null &&
              cancelAt == null &&
              !_isComplimentary(
                provider: provider,
                productId: productId,
                expiresAt: expiresAt,
              )),
      productId: productId,
      interval: json['interval'] as String?,
      status: status,
      inBillingGracePeriod: isActive && status == 'past_due',
      billingIssueDetectedAt: switch (json['billing_issue_detected_at']) {
        String s => DateTime.tryParse(s),
        _ => null,
      },
    );
  }
}
