import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'premium_paywall_view.dart';
export 'premium_paywall_view.dart'
    show PaywallTrigger, PlanType, switchInStoreHint, switchPlanLabel;
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_ads.dart';
import 'package:chessever2/widgets/paywall/rewarded_premium/rewarded_access_ui.dart';
import 'dart:async';
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show FlutterView;
import 'package:flutter/foundation.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/free_trial.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/paywall/manage_subscription_sheet.dart';
import 'package:chessever2/widgets/paywall/subscription_notice.dart'
    show openStoreSubscriptions;
import 'package:chessever2/services/appsflyer_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/premium_celebration_overlay.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:chessever2/utils/own_web_page.dart';

/// The action a Premium gate resumes once the viewer is entitled: whatever
/// they tapped before the paywall opened (open the archived game, apply the
/// locked filter, step to the earlier day).
typedef PremiumResume = FutureOr<void> Function();

/// Shown instead of a paywall when nobody could say whether the reader already
/// has Premium ([SubscriptionState.unverified]).
const kPremiumUnverifiedMessage =
    "Couldn't check your Premium. Check your connection and try again.";

/// The answer to a restore that found no Premium.
const kNothingToRestore = 'No purchases found to restore';

String? _paywallErrorMessage(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  if (trimmed.startsWith('PlatformException(') ||
      trimmed.startsWith('Exception:') ||
      trimmed.startsWith('Bad state:') ||
      trimmed.contains('StackTrace')) {
    return kPurchaseFallbackMessage;
  }
  return trimmed;
}

/// Longest identifier the upgrade hand-off forwards to analytics.
const int _kPaywallIdMaxLength = 64;
final RegExp _paywallFeatureIdPattern = RegExp(r'^[a-z][a-z0-9_]*$');
final RegExp _paywallReturnToPattern = RegExp(
  r'^[a-z][a-z0-9_]*(/[a-z][a-z0-9_]*)*$',
);

/// [featureId] as the paywall analytics may carry it: a fixed snake_case
/// identifier ('miniatures_archive'), or null. Anything else (a name, an
/// email, a uuid, a FIDE id) is dropped instead of sent, so a careless caller
/// can never leak user or player data into the checkout funnel.
@visibleForTesting
String? paywallFeatureIdForAnalytics(String? featureId) =>
    _fixedIdentifier(featureId, _paywallFeatureIdPattern);

/// [returnTo] as the paywall analytics may carry it: a fixed route-like name
/// ('for_you/discovery/most_liked'), or null. Same rule as
/// [paywallFeatureIdForAnalytics].
@visibleForTesting
String? paywallReturnToForAnalytics(String? returnTo) =>
    _fixedIdentifier(returnTo, _paywallReturnToPattern);

String? _fixedIdentifier(String? value, RegExp pattern) {
  if (value == null) return null;
  if (value.length > _kPaywallIdMaxLength) return null;
  return pattern.hasMatch(value) ? value : null;
}

/// Hands a confirmed entitlement back to the feature that asked for it: runs
/// [onEntitled] and returns `true`.
///
/// [after] is what still covers the originating screen, the purchase
/// celebration. It stays until the reader closes it, so both the action and
/// the answer wait: most gates pass no [onEntitled] and open their page on
/// `true`, which would land over the celebration and leave it for Back to
/// find. When [context] is gone there is no feature left to return to, so the
/// action is skipped.
@visibleForTesting
Future<bool> resumePremiumAction(
  BuildContext context, {
  PremiumResume? onEntitled,
  Future<void>? after,
}) async {
  if (after != null) {
    try {
      await after;
    } catch (_) {
      // A celebration that failed to show must not strand the action.
    }
  }
  if (onEntitled == null || !context.mounted) return true;
  await onEntitled();
  return true;
}

/// Show the premium paywall sheet, upgrading guests to a full account first.
/// Returns `true` if the user already has Premium or successfully subscribes.
///
/// [trigger] selects the scene and the headline; other entry points use
/// settings.
///
/// [featureId] names the feature or CTA that asked for Premium
/// ('most_liked_rankings') and [returnTo] the surface the caller resumes on
/// once entitled ('for_you/discovery/most_liked'), so the checkout funnel
/// knows where each upgrade started. Both reach the paywall analytics event
/// only, never RevenueCat or payment metadata, and must be fixed identifiers:
/// anything shaped like user, player or account data is dropped.
///
/// [onEntitled] resumes the intended action after a confirmed purchase or
/// restore (the sheet closes first), or straight away for a viewer who turns
/// out to be entitled already. See [resumePremiumAction].
Future<bool> showPremiumPaywallSheet({
  required BuildContext context,
  String? featureId,
  String? returnTo,
  PremiumResume? onEntitled,
  bool allowRewarded = true,
  PaywallTrigger trigger = PaywallTrigger.settings,
}) async {
  final rewardedContainer = allowRewarded
      ? ProviderScope.containerOf(context, listen: false)
      : null;
  if (rewardedContainer?.read(rewardedAdsAvailableProvider) ?? false) {
    final container = rewardedContainer!;
    final subscription = container.read(subscriptionProvider);
    if (subscription.isLoading || subscription.unverified) {
      await container.read(subscriptionProvider.notifier).refresh();
      if (!context.mounted) return false;
    }
    if (container.read(premiumAccessProvider)) {
      return resumePremiumAction(context, onEntitled: onEntitled);
    }
    if (container.read(subscriptionProvider).unverified) {
      showAppSnack(context, kPremiumUnverifiedMessage);
      return false;
    }
    // One paywall for a double tap.
    if (_paywallOpen && !await _paywallJustClosed()) return false;
    if (!context.mounted) return false;
    Telemetry.log(TelemetryEvents.paywallViewed, {
      'paywall_kind': 'rewarded_choice',
      'trigger': trigger.name,
      'feature_id': ?paywallFeatureIdForAnalytics(featureId),
      'is_expired': false,
    });
    return _openPaywall(
      context,
      trigger: trigger,
      featureId: featureId,
      returnTo: returnTo,
      onEntitled: onEntitled,
      offerAd: true,
    );
  }
  if (_paywallOpen && !await _paywallJustClosed()) return false;
  if (!context.mounted) return false;
  final check = _checkBuyer(context, trigger: trigger, featureId: featureId);
  // The check takes the store and the server a second or more. A reader the
  // app knows to be free sees the paywall at once, and it ends there.
  final knownFree = _knownFree(context);
  if (!knownFree) {
    _paywallOpen = true;
    final _Buyer buyer;
    try {
      buyer = await check;
    } finally {
      _paywallOpen = false;
    }
    if (!context.mounted) return buyer == _Buyer.premium;
    switch (buyer) {
      case _Buyer.premium:
        return resumePremiumAction(context, onEntitled: onEntitled);
      case _Buyer.stopped:
        return false;
      case _Buyer.unknown:
        showAppSnack(context, kPremiumUnverifiedMessage);
        return false;
      case _Buyer.ready:
        break;
    }
  }
  _logCheckoutIntent(featureId, returnTo);
  return _openPaywall(
    context,
    trigger: trigger,
    featureId: featureId,
    returnTo: returnTo,
    onEntitled: onEntitled,
    check: knownFree ? check : null,
  );
}

/// A paywall is up, or on its way. Over before the page or the action behind
/// it starts: that can stay for long, and ask for Premium again.
bool _paywallOpen = false;

/// A link or an alert closes the paywall, or the sign-in a guest sees before
/// it, and asks for its own in the same breath: the closed one gets a moment
/// to report back before it is taken for one that is up.
Future<bool> _paywallJustClosed() async {
  await Future<void>.delayed(Duration.zero);
  return !_paywallOpen;
}

/// Forgets a paywall a failed test left open, so the next test can show one.
@visibleForTesting
void debugResetPaywall() => _paywallOpen = false;

/// AppsFlyer's checkout funnel. Counted where the reader turns to buying: as
/// the paywall opens, or at "Get Premium" on one that offers an ad too.
void _logCheckoutIntent(String? featureId, String? returnTo) => unawaited(
  AppsflyerService.instance.logInitiatedCheckout(
    featureId: paywallFeatureIdForAnalytics(featureId),
    returnTo: paywallReturnToForAnalytics(returnTo),
  ),
);

enum _Buyer {
  /// A full account without Premium: it can buy.
  ready,

  /// Has Premium already.
  premium,

  /// Did not sign in.
  stopped,

  /// Nobody could say whether they have Premium.
  unknown,
}

/// What must hold before anything is sold: a full account (a guest signs in
/// here) and no Premium on it yet.
Future<_Buyer> _checkBuyer(
  BuildContext context, {
  required PaywallTrigger trigger,
  String? featureId,
}) async {
  final initialUser = Supabase.instance.client.auth.currentUser;
  if (initialUser == null || initialUser.isAnonymous) {
    Telemetry.log(TelemetryEvents.paywallViewed, {
      'paywall_kind': 'sign_in_gate',
      'trigger': trigger.name,
      'feature_id': ?paywallFeatureIdForAnalytics(featureId),
    });
    final authenticated = await showAuthUpgradeSheet(
      context: context,
      title: 'Sign in to get Premium',
      message:
          'Choose an account so your subscription can be restored on every device.',
      completeSignInInSheet: true,
    );
    if (!authenticated || !context.mounted) return _Buyer.stopped;

    final authenticatedUser = Supabase.instance.client.auth.currentUser;
    if (authenticatedUser == null || authenticatedUser.isAnonymous) {
      return _Buyer.stopped;
    }

    // Guest sessions are already identified to RevenueCat by their Supabase
    // uid. Switch to the upgraded account before opening checkout so the
    // purchase is never attached to the temporary guest identity.
    if (initialUser?.isAnonymous == true) {
      await RevenueCatService().logOut();
    }
    await RevenueCatService().logIn(authenticatedUser.id);
  }
  // Refresh the newly authenticated RevenueCat customer before offering a
  // purchase. The direct CustomerInfo check covers App Store / Play Store;
  // isSubscribed also checks the shared backend entitlement used by Stripe.
  final revenueCat = RevenueCatService();
  final customerInfo = await revenueCat.syncPurchases();
  // The Premium entitlement only: a store purchase of anything else (a
  // collection product, which sits on no entitlement today) is not Premium.
  final hasStoreEntitlement =
      customerInfo?.entitlements.active.containsKey(
        RevenueCatService.premiumEntitlement,
      ) ==
      true;
  // The app's own verdict counts too: a subscriber whose live checks fail
  // (offline, an outage) keeps the Premium the last confirmation granted,
  // and must never meet a paywall that sells the plan they are on.
  final verdict = hasStoreEntitlement
      ? true
      : await revenueCat.checkSubscribed();
  final hasActiveSubscription =
      verdict == true || (context.mounted && subscribedInApp(context));
  if (hasActiveSubscription) return _Buyer.premium;
  if (!context.mounted) return _Buyer.stopped;

  // Every check failed and this phone remembers no Premium (a reinstall): the
  // reader may well be a subscriber, so they are not sold the plan again.
  if (verdict == null && customerInfo == null) return _Buyer.unknown;

  return _Buyer.ready;
}

/// Whether the app has settled that a full account has no Premium.
bool _knownFree(BuildContext context) {
  final user = Supabase.instance.client.auth.currentUser;
  if (user == null || user.isAnonymous) return false;
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    if (!container.exists(subscriptionProvider)) return false;
    final state = container.read(subscriptionProvider);
    return !state.isSubscribed && !state.isLoading && !state.unverified;
  } catch (_) {
    return false;
  }
}

/// Opens the paywall. True once the reader has Premium: bought, restored, or
/// ten minutes of it for an ad ([offerAd]).
///
/// [check] is [_checkBuyer] still on its way: the paywall waits for it before
/// it sells anything, and lets in a subscriber it finds.
Future<bool> _openPaywall(
  BuildContext context, {
  required PaywallTrigger trigger,
  String? featureId,
  String? returnTo,
  PremiumResume? onEntitled,
  bool offerAd = false,
  Future<_Buyer>? check,
}) async {
  AnalyticsService.instance.trackEventDetached(
    "paywall_shown",
    properties: {"trigger": trigger.name, "with_ad": offerAd},
  );
  final handoff = _PaywallHandoff(check: check);
  // The paywall slides on the sheet spring every sheet rides
  // (showGlassModalBottomSheet), over the glass scrim; its own surface is
  // the paywall's.
  _paywallOpen = true;
  final bool? result;
  try {
    result = await showGlassModalBottomSheet<bool>(
      context: context,
      // Save flow / chess board sheets host their own nested Navigator
      // (smooth_sheets PagedSheet). Without rootNavigator:true the paywall
      // is pushed inside that nested scope and gets clipped to the host
      // sheet's bounds. Route via the root navigator so it spans the screen.
      useRootNavigator: true,
      isScrollControlled: true,
      // The art runs under the status bar; the view keeps its controls clear.
      constraints: ResponsiveHelper.bottomSheetConstraints,
      // A swipe would take the paywall from under an ad that is loading.
      enableDrag: !offerAd,
      builder: (_) => _PremiumPaywallSheet(
        hostContext: context,
        handoff: handoff,
        trigger: trigger,
        offerAd: offerAd,
        featureId: featureId,
        returnTo: returnTo,
      ),
    );
  } finally {
    _paywallOpen = false;
  }
  if (result != true) {
    AnalyticsService.instance.trackEventDetached(
      "paywall_dismissed",
      properties: {"trigger": trigger.name},
    );
    return false;
  }
  if (!context.mounted) return true;
  return resumePremiumAction(
    context,
    onEntitled: onEntitled,
    after: handoff.celebration,
  );
}

/// Whether the app's subscription state already holds Premium (a rewarded-ad
/// grant does not count).
@visibleForTesting
bool subscribedInApp(BuildContext context) {
  try {
    return ProviderScope.containerOf(
      context,
      listen: false,
    ).read(subscriptionProvider).isSubscribed;
  } catch (_) {
    return false;
  }
}

/// The paywall for a subscriber, from Manage subscription: their plan marked
/// "Current plan" and not buyable, the other plan a switch when their store
/// can change it here, Lifetime and other stores with no buy button.
/// [select] preselects a plan (the one the switch button named).
Future<void> showPremiumPlansSheet(
  BuildContext context, {
  PlanType? select,
}) async {
  Telemetry.log(TelemetryEvents.paywallViewed, {
    'paywall_kind': 'current_plan',
    'trigger': PaywallTrigger.settings.name,
  });
  await showGlassModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    // The art runs under the status bar; the view keeps its controls clear.
    constraints: ResponsiveHelper.bottomSheetConstraints,
    builder: (_) => _PremiumPaywallSheet(
      hostContext: context,
      trigger: PaywallTrigger.settings,
      initialPlan: select,
      overManageSheet: true,
    ),
  );
}

/// Guard that checks subscription and shows paywall if needed.
/// Returns true if user has premium or just subscribed.
/// Note: Requires authentication first - shows auth upgrade sheet if user is anonymous.
/// [featureId], [returnTo] and [onEntitled] are handed to the paywall as-is;
/// see [showPremiumPaywallSheet]. A subscriber skips the paywall, so
/// [onEntitled] runs straight away.
Future<bool> requirePremiumGuard(
  BuildContext context,
  WidgetRef ref, {
  String? featureId,
  String? returnTo,
  PremiumResume? onEntitled,
}) async {
  if (kDebugMode && !RewardedAdsConfig.available) {
    return resumePremiumAction(context, onEntitled: onEntitled);
  }

  if (RewardedAdsConfig.available) {
    return showPremiumPaywallSheet(
      context: context,
      featureId: featureId,
      returnTo: returnTo,
      onEntitled: onEntitled,
    );
  }
  // First ensure user is authenticated (not anonymous)
  final isAuthenticated = await requireFullAuthGuard(context);
  if (!isAuthenticated) return false;

  final subscriptionState = ref.read(subscriptionProvider);
  if (!context.mounted) return subscriptionState.isSubscribed;
  if (subscriptionState.isSubscribed) {
    return resumePremiumAction(context, onEntitled: onEntitled);
  }

  return await showPremiumPaywallSheet(
    context: context,
    featureId: featureId,
    returnTo: returnTo,
    onEntitled: onEntitled,
  );
}

/// Guard variant for places where WidgetRef is not conveniently available.
/// Returns true if user has premium or just subscribed from paywall.
Future<bool> requirePremiumGuardNoRef(
  BuildContext context, {
  String? featureId,
  String? returnTo,
  PremiumResume? onEntitled,
}) async {
  if (kDebugMode && !RewardedAdsConfig.available) {
    return resumePremiumAction(context, onEntitled: onEntitled);
  }

  if (RewardedAdsConfig.available) {
    return showPremiumPaywallSheet(
      context: context,
      featureId: featureId,
      returnTo: returnTo,
      onEntitled: onEntitled,
    );
  }
  final isAuthenticated = await requireFullAuthGuard(context);
  if (!isAuthenticated) return false;

  final isSubscribed = await RevenueCatService().isSubscribed();
  if (!context.mounted) return isSubscribed;
  if (isSubscribed) {
    return resumePremiumAction(context, onEntitled: onEntitled);
  }

  return await showPremiumPaywallSheet(
    context: context,
    featureId: featureId,
    returnTo: returnTo,
    onEntitled: onEntitled,
  );
}

/// What an open paywall hands back to the gate that opened it: the
/// celebration shown on a confirmed purchase or restore, so a resumed action
/// can wait for it to close. [check] goes the other way (see [_openPaywall]).
class _PaywallHandoff {
  _PaywallHandoff({this.check});

  final Future<_Buyer>? check;
  Future<void>? celebration;
}

class _PremiumPaywallSheet extends StatelessWidget {
  const _PremiumPaywallSheet({
    required this.hostContext,
    this.handoff,
    required this.trigger,
    this.initialPlan,
    this.overManageSheet = false,
    this.offerAd = false,
    this.featureId,
    this.returnTo,
  });
  final BuildContext hostContext;
  final _PaywallHandoff? handoff;
  final PaywallTrigger trigger;
  final PlanType? initialPlan;
  final bool overManageSheet;
  final bool offerAd;
  final String? featureId;
  final String? returnTo;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height,
    child: LayoutBuilder(
      builder: (context, room) => _PaywallContent(
        topInset: paywallTopInset(View.of(context), room.maxHeight),
        hostContext: hostContext,
        handoff: handoff,
        trigger: trigger,
        initialPlan: initialPlan,
        overManageSheet: overManageSheet,
        offerAd: offerAd,
        featureId: featureId,
        returnTo: returnTo,
      ),
    ),
  );
}

/// How far the status bar reaches into a paywall [height] tall. The sheet route
/// takes the top padding away, so this asks the window. An announcement strip
/// stands above the sheet and covers the status bar itself: counted again, it
/// pushed the buttons down and left no room for the players' photos.
double paywallTopInset(FlutterView window, double height) => math.max(
  0,
  window.padding.top / window.devicePixelRatio -
      (window.physicalSize.height / window.devicePixelRatio - height),
);

/// A favorite as the paywall's picture shows them.
@visibleForTesting
NotificationStepPlayer paywallPlayer(FavoritePlayer favorite) =>
    NotificationStepPlayer(
      name: favorite.playerName,
      fideId: favorite.fideId ?? '',
      title: favorite.metadata['title']?.toString(),
      federation: favorite.metadata['countryCode']?.toString(),
      rating: int.tryParse('${favorite.metadata['rating']}'),
    );

/// The plan a paywall opens on: [requested] when given, else the
/// subscriber's own plan (so the button reads "Current plan"), else annual.
@visibleForTesting
PlanType initialPaywallPlan(CurrentPlan? current, {PlanType? requested}) {
  if (requested != null) return requested;
  return switch (current?.period) {
    PlanPeriod.monthly => PlanType.monthly,
    _ => PlanType.annual,
  };
}

class _PaywallContent extends HookConsumerWidget {
  const _PaywallContent({
    required this.topInset,
    required this.hostContext,
    this.handoff,
    required this.trigger,
    this.initialPlan,
    this.overManageSheet = false,
    this.offerAd = false,
    this.featureId,
    this.returnTo,
  });

  final double topInset;
  final PaywallTrigger trigger;

  /// An ad stands beside the purchase. Nobody was asked to sign in on the way
  /// here, since a guest can watch one; buying asks ([_checkBuyer]).
  final bool offerAd;
  final String? featureId;
  final String? returnTo;

  /// Opened from Manage subscription, which closing this sheet returns to.
  final bool overManageSheet;

  final BuildContext hostContext;
  final _PaywallHandoff? handoff;
  final PlanType? initialPlan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subscriptionState = ref.watch(subscriptionProvider);
    // A subscriber sees their plan marked, never a buyable copy of it; a
    // rewarded-ad grant is not a subscription, so its plans stay buyable.
    final currentPlan = ref.watch(currentPlanProvider);
    final selectedPlan = useState<PlanType>(
      initialPaywallPlan(currentPlan, requested: initialPlan),
    );
    final isLoading = useState(false);
    final watching = useState(false);
    // Said on the paywall itself: a snack would lie under it.
    final adProblem = useState<String?>(null);
    final unverified = useState(false);
    final nothingToRestore = useState(false);
    // A guest who signs in to an account with Premium has bought nothing: the
    // paywall closes without the celebration.
    final checkingBuyer = useRef(false);
    final check = useRef(handoff?.check);
    // Off a paywall with an ad, and without a check on its way, the checks
    // were made before it opened.
    final mayBuy = useRef(!offerAd && check.value == null);

    // Self-heal: offerings are fetched once when SubscriptionNotifier is
    // built, which normally happens on the first frame — BEFORE the
    // fire-and-forget `Purchases.configure` has finished. Losing that race
    // (or hitting one transient Play Billing / StoreKit error) used to leave
    // `products` empty for the whole session, so the paywall showed skeleton
    // prices forever and Continue did nothing. Retry every time it opens.
    useEffect(() {
      if (subscriptionState.products.isEmpty) {
        unawaited(ref.read(subscriptionProvider.notifier).loadProducts());
      }
      return null;
    }, const []);

    // Single source of truth for "subscription activated → close paywall +
    // celebrate". Covers every activation path: direct purchase, restore,
    // offer-code redemption (iOS native sheet), Play Store deferred-return,
    // and backend-side Stripe sync. handlePurchase / handleRestore do NOT
    // also pop or celebrate — duplicating that pop here used to race with
    // them and end up popping the *caller's* sheet (e.g. the Save Analysis
    // sheet underneath), leaving its spinner stuck while the action it
    // gated had already completed.
    ref.listen<SubscriptionState>(subscriptionProvider, (prev, next) {
      if (checkingBuyer.value) return;
      final wasSubscribed = prev?.isSubscribed ?? false;
      if (!wasSubscribed && next.isSubscribed && hostContext.mounted) {
        // The code sheet can still be over the paywall: close it first, or the
        // pop would take it and leave the paywall open under the celebration.
        final paywall = ModalRoute.of(context);
        if (paywall?.isActive ?? false) {
          Navigator.maybeOf(hostContext, rootNavigator: true)
            ?..popUntil((route) => identical(route, paywall))
            ..pop(true);
        }
        final celebration = showPremiumCelebration(hostContext);
        // The gate that opened this sheet resumes its action once the
        // celebration closes (see resumePremiumAction).
        handoff?.celebration = celebration;
        unawaited(celebration);
      }
    });

    // Find monthly and annual packages
    Package? monthlyPackage;
    Package? annualPackage;

    for (final package in subscriptionState.products) {
      if (package.packageType == PackageType.monthly) {
        monthlyPackage = package;
      } else if (package.packageType == PackageType.annual) {
        annualPackage = package;
      }
    }

    final trials = ref.watch(freeTrialsProvider).value ?? const {};
    FreeTrial? trialOf(Package? package) =>
        package == null ? null : trials[package.storeProduct.identifier];

    // Sentry CHESSEVER-1GT: tapping X crashed with "Null check operator used
    // on a null value" — 95 events / 19 users since 2026-05-30, still firing on
    // 34.7.3+3344. `Navigator.maybeOf` was NOT the fix: maybeOf only returns
    // null when no Navigator ancestor exists, it does not survive a DEFUNCT
    // element. It walks ancestors via findRootAncestorStateOfType, which reads
    // StatefulElement.state (`_state!`), and that throws once hostContext's
    // widget is gone — which happens whenever the screen underneath is disposed
    // while the paywall is open. Check mounted first, and fall back to the
    // sheet's own context, which is valid for as long as the sheet is on screen.
    void closePaywall([bool result = false]) {
      final ctx = hostContext.mounted
          ? hostContext
          : (context.mounted ? context : null);
      if (ctx == null) return;
      Navigator.maybeOf(ctx, rootNavigator: true)?.pop(result);
    }

    /// Closes the paywall for a reader who turns out to have Premium.
    void letIn() {
      final paywall = ModalRoute.of(context);
      if (!(paywall?.isActive ?? false)) return;
      Navigator.of(context)
        ..popUntil((route) => identical(route, paywall))
        ..pop(true);
    }

    useEffect(() {
      unawaited(
        check.value?.then((buyer) {
          if (buyer == _Buyer.premium && context.mounted) letIn();
        }, onError: (_) {}),
      );
      return null;
    }, const []);

    /// Whether the store can be asked now.
    Future<bool> readyToBuy() async {
      if (mayBuy.value) return true;
      isLoading.value = true;
      adProblem.value = null;
      unverified.value = false;
      checkingBuyer.value = true;
      var buyer = _Buyer.stopped;
      try {
        final onItsWay = check.value;
        check.value = null;
        buyer =
            await (onItsWay ??
                _checkBuyer(context, trigger: trigger, featureId: featureId));
      } finally {
        checkingBuyer.value = false;
        if (context.mounted) isLoading.value = false;
      }
      if (!context.mounted) return false;
      if (buyer == _Buyer.premium) letIn();
      unverified.value = buyer == _Buyer.unknown;
      // With an ad beside it the paywall can stay up long: asked every time.
      mayBuy.value = !offerAd && buyer == _Buyer.ready;
      return buyer == _Buyer.ready;
    }

    Future<void> handleWatchAd() async {
      if (watching.value || isLoading.value) return;
      watching.value = true;
      adProblem.value = null;
      unverified.value = false;
      final problem = await watchAdForPremium(context, ref);
      if (!context.mounted) return;
      watching.value = false;
      adProblem.value = problem?.text;
      if (problem == null) closePaywall(true);
    }

    Future<void> handlePurchase() async {
      nothingToRestore.value = false;
      final package = selectedPlan.value == PlanType.annual
          ? annualPackage
          : monthlyPackage;

      if (package == null) return;

      if (currentPlan != null) {
        // A subscriber: never buy the plan they are on, and change the
        // other only where their store can (CurrentPlan.canSwitch).
        if (!currentPlan.canSwitch || currentPlan.isPackage(package)) return;
        if (currentPlan.switchesInStore) {
          // Busy until the store's page is up: a second tap opened it twice.
          isLoading.value = true;
          final opened = await openStoreSubscriptions(currentPlan.store);
          if (!context.mounted) return;
          isLoading.value = false;
          if (opened && (ModalRoute.of(context)?.isCurrent ?? false)) {
            closePaywall();
          }
          return;
        }
        isLoading.value = true;
        final result = await ref
            .read(subscriptionProvider.notifier)
            .changePlan(package, currentPlan);
        if (!context.mounted) return;
        isLoading.value = false;
        if (result.success) {
          closePaywall(true);
          final host = hostContext.mounted ? hostContext : null;
          if (host != null) {
            showAppSnack(
              host,
              'Plan change confirmed by ${planStoreLabel(currentPlan.store)}.',
              tone: AppSnackTone.success,
            );
          }
        }
        return;
      }

      if (offerAd) _logCheckoutIntent(featureId, returnTo);
      if (!await readyToBuy()) return;

      AnalyticsService.instance.trackEventDetached(
        "paywall_purchase_started",
        properties: {
          "trigger": trigger.name,
          "plan": selectedPlan.value.name,
          "trial_offered": trialOf(package) != null,
        },
      );
      isLoading.value = true;
      final result = await ref
          .read(subscriptionProvider.notifier)
          .purchaseSubscription(package);
      if (result.success) {
        AnalyticsService.instance.trackEventDetached(
          "paywall_purchase_succeeded",
          properties: {
            "trigger": trigger.name,
            "plan": selectedPlan.value.name,
            "started_trial": result.startedTrial,
          },
        );
      }
      // ref.listen above closes the sheet on success. We only need to
      // unfreeze the button on the cancel / error paths.
      if (context.mounted) isLoading.value = false;
    }

    Future<void> handleRestore() async {
      nothingToRestore.value = false;
      if (!await readyToBuy()) return;
      isLoading.value = true;
      final restored = await ref
          .read(subscriptionProvider.notifier)
          .restorePurchases();
      // ref.listen closes the sheet if the restore actually reactivated
      // a subscription; otherwise the paywall says that nothing was found, or
      // the notifier's error that it could not look.
      if (!context.mounted) return;
      isLoading.value = false;
      nothingToRestore.value = !restored;
    }

    Future<void> handleHaveCode() async {
      if (!await readyToBuy()) return;
      if (Platform.isIOS) {
        // Apple's native sheet — code is entered inside the OS UI, not ours,
        // so we can't capture the actual code value on this platform. We
        // still tag the funnel step and the cached affiliate context so the
        // resulting entitlement transition can be attributed.
        const source = 'ios_native_sheet';
        final affiliate = await AppsflyerService.instance
            .getCachedAttributionContext();
        ref
            .read(subscriptionProvider.notifier)
            .markRedemptionPending(source: source);
        await RevenueCatService().tagRedemptionAttempt(
          source: source,
          affiliateContext: affiliate,
        );
        unawaited(
          AppsflyerService.instance.logRedemptionInitiated(source: source),
        );

        await RevenueCatService().presentCodeRedemptionSheet();
        return;
      }

      // Android: code-gated percentage offers can't be redeemed via the
      // play.google.com/redeem deep link (that path only handles 100%-off
      // promo codes). We collect the code, validate it locally, then launch
      // Google Play Billing with the matching SubscriptionOption (offer
      // token). Attribution happens inside the sheet since that's where we
      // have the actual code.
      if (!context.mounted) return;
      await _showAndroidCodeRedeemSheet(
        context,
        ref,
        monthlyPackage: monthlyPackage,
        annualPackage: annualPackage,
        selectedPlan: selectedPlan.value,
      );
    }

    return PremiumPaywallView(
      topInset: topInset,
      trigger: trigger,
      country: trigger == PaywallTrigger.countrymen
          ? ref.watch(effectiveCountryProvider).valueOrNull?.countryCode
          : null,
      ownCountry: ref.watch(temporaryCountryProvider) == null,
      players: switch (trigger) {
        PaywallTrigger.favorites => [
          for (final player
              in ref.watch(favoritePlayersProviderNew).valueOrNull ??
                  const <FavoritePlayer>[])
            paywallPlayer(player),
        ],
        _ => const [],
      },
      plan: selectedPlan.value,
      annual: annualPackage,
      monthly: monthlyPackage,
      annualTrial: trialOf(annualPackage),
      monthlyTrial: trialOf(monthlyPackage),
      busy: isLoading.value || subscriptionState.isLoading,
      loadingProducts: subscriptionState.isLoadingProducts,
      error: unverified.value
          ? kPremiumUnverifiedMessage
          : _paywallErrorMessage(subscriptionState.error) ??
                (nothingToRestore.value ? kNothingToRestore : null),
      productsError: subscriptionState.productsError,
      onSelect: (plan) {
        selectedPlan.value = plan;
        AnalyticsService.instance.trackEventDetached(
          "paywall_plan_selected",
          properties: {"trigger": trigger.name, "plan": plan.name},
        );
      },
      onPurchase: handlePurchase,
      onRestore: handleRestore,
      onRedeem: handleHaveCode,
      onClose: closePaywall,
      onRetry: () => unawaited(
        ref.read(subscriptionProvider.notifier).loadProducts(force: true),
      ),
      onOpenUrl: _launchUrl,
      ad: !offerAd || currentPlan != null
          ? null
          : PaywallAd(
              onWatch: handleWatchAd,
              watching: watching.value,
              pending: ref.watch(rewardedAccessProvider).pending,
              message: adProblem.value,
            ),
      current: currentPlan,
      onManage: currentPlan == null
          ? null
          : () {
              final host = hostContext.mounted ? hostContext : null;
              closePaywall();
              if (host != null && !overManageSheet) {
                unawaited(showManageSubscriptionSheet(host));
              }
            },
    );
  }
}

@visibleForTesting
Widget paywallPricingForTest({
  required ValueNotifier<PlanType> selectedPlan,
  required Package? monthlyPackage,
  required Package? annualPackage,
}) => ValueListenableBuilder<PlanType>(
  valueListenable: selectedPlan,
  builder: (context, plan, _) => PremiumPaywallView(
    plan: plan,
    annual: annualPackage,
    monthly: monthlyPackage,
    busy: false,
    loadingProducts: false,
    onSelect: (value) => selectedPlan.value = value,
    onPurchase: () {},
    onRestore: () {},
    onRedeem: () {},
    onClose: () {},
    onRetry: () {},
    onOpenUrl: (_) {},
    pricingOnly: true,
  ),
);

/// The 0.97 press on the paywall's cards and buttons, on a snappy spring so
/// it stays interruptible; still under reduced motion.
class _SpringPress extends StatelessWidget {
  const _SpringPress({
    required this.pressed,
    required this.reduceMotion,
    required this.child,
  });

  final bool pressed;
  final bool reduceMotion;
  final Widget child;

  static const _motion = CupertinoMotion.snappy(
    duration: Duration(milliseconds: 240),
    snapToEnd: true,
  );

  @override
  Widget build(BuildContext context) {
    return SingleMotionBuilder(
      motion: reduceMotion ? const Motion.none() : _motion,
      value: pressed ? 0.97 : 1.0,
      builder: (context, scale, child) => Transform.scale(
        // Springs settle a hair short of 1.0; snap so text rasterises
        // crisp at rest.
        scale: (scale - 1).abs() < 0.002 ? 1.0 : scale,
        child: child,
      ),
      child: child,
    );
  }
}

/// Helper function to launch a URL
Future<void> _launchUrl(String url) async {
  final uri = Uri.parse(url);
  // Privacy and Terms are chessever.com pages the app has no route for.
  if (isOwnWebHost(uri)) {
    await openOwnWebPage(uri);
    return;
  }
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

/// Android-only redemption flow. Code-gated percentage offers must be
/// purchased via Google Play Billing with a specific offer token; the
/// /redeem deep link only handles 100%-off promo codes. We validate the
/// code locally, find the matching SubscriptionOption, and launch billing.
Future<void> _showAndroidCodeRedeemSheet(
  BuildContext context,
  WidgetRef ref, {
  required Package? monthlyPackage,
  required Package? annualPackage,
  required PlanType selectedPlan,
}) async {
  await showGlassModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    constraints: ResponsiveHelper.bottomSheetConstraints,
    builder: (_) => _AndroidCodeRedeemSheet(
      parentRef: ref,
      monthlyPackage: monthlyPackage,
      annualPackage: annualPackage,
      selectedPlan: selectedPlan,
    ),
  );
}

class _AndroidCodeRedeemSheet extends HookConsumerWidget {
  const _AndroidCodeRedeemSheet({
    required this.parentRef,
    required this.monthlyPackage,
    required this.annualPackage,
    required this.selectedPlan,
  });

  final WidgetRef parentRef;
  final Package? monthlyPackage;
  final Package? annualPackage;

  /// Plan the user picked on the paywall. When a single code is tagged on
  /// both offers (so one code works for monthly and annual), this drives
  /// which one gets applied — the selected plan's offer is checked first.
  /// If the code is plan-specific (only one offer carries the tag), the
  /// fallback search picks up the other plan's offer, mirroring iOS.
  final PlanType selectedPlan;

  @override
  Widget build(BuildContext context, WidgetRef _) {
    final controller = useTextEditingController();
    final code = useState('');
    final isSubmitting = useState(false);
    final errorMessage = useState<String?>(null);

    Future<void> submit() async {
      if (isSubmitting.value) return;
      errorMessage.value = null;

      final canonical = code.value.trim();
      if (canonical.isEmpty) return;

      // Codes are managed entirely in Play Console: each subscription offer
      // is tagged with its lowercase code (e.g. `goatotb`). We look up the
      // offer by tag against the live store data, so adding, expiring, or
      // rotating codes is a Play Console operation — no app release.
      //
      // When a single code is tagged on both offers (one code → both plans),
      // the user's currently-selected plan wins; if no offer in that plan
      // carries the tag, we fall back to the other plan so a plan-specific
      // code can still override the selection (matches iOS, where ASC custom
      // codes auto-route to whichever subscription they're tied to).
      final preferred = selectedPlan == PlanType.annual
          ? annualPackage
          : monthlyPackage;
      final fallback = selectedPlan == PlanType.annual
          ? monthlyPackage
          : annualPackage;
      final match = RevenueCatService().findOfferByCode([
        if (preferred != null) preferred,
        if (fallback != null) fallback,
      ], canonical);
      if (match == null) {
        errorMessage.value = 'Invalid or expired code.';
        return;
      }

      isSubmitting.value = true;
      try {
        // Stamp attribution before handing off to Play Billing so partner
        // dashboards can see this conversion as a code redemption.
        const source = 'android_offer_token';
        final reportedCode = canonical.toUpperCase();
        final affiliate = await AppsflyerService.instance
            .getCachedAttributionContext();
        parentRef
            .read(subscriptionProvider.notifier)
            .markRedemptionPending(source: source, code: reportedCode);
        await RevenueCatService().tagRedemptionAttempt(
          source: source,
          code: reportedCode,
          affiliateContext: affiliate,
        );
        unawaited(
          AppsflyerService.instance.logRedemptionInitiated(
            source: source,
            code: reportedCode,
          ),
        );

        final result = await parentRef
            .read(subscriptionProvider.notifier)
            .purchaseSubscriptionOption(match.package, match.option);

        if (result.success) {
          // Subscription state listener on the paywall closes both sheets and
          // shows the celebration. Only a sheet it left open is closed here,
          // never the celebration.
          if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
            Navigator.of(context).pop();
          }
        } else if (result.wasCancelled) {
          // User backed out of the Play sheet — leave them on our sheet so
          // they can retry without re-typing the code.
          if (context.mounted) errorMessage.value = null;
        } else {
          if (context.mounted) {
            errorMessage.value =
                result.errorMessage ?? 'Could not apply the discount.';
          }
        }
      } finally {
        if (context.mounted) isSubmitting.value = false;
      }
    }

    return Padding(
      // Lift the sheet above the keyboard so the CTA stays tappable.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      // Frosted glass toned to the surface it used to be painted on.
      child: GlassSheet(
        radius: 28.sp,
        tone: context.colors.surface,
        padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 24.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Handle bar
            Center(
              child: Container(
                width: 36.w,
                height: 4.h,
                decoration: BoxDecoration(
                  color: context.colors.textPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2.br),
                ),
              ),
            ),
            SizedBox(height: 20.h),
            Text(
              'Redeem a code',
              style: AppTypography.textLgBold.copyWith(
                color: context.colors.textPrimary,
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              'Enter your code to apply your discount. The Play Store purchase sheet will open with the discounted price.',
              style: AppTypography.textSmRegular.copyWith(
                color: context.textInk(0.6),
              ),
            ),
            SizedBox(height: 16.h),
            TextField(
              controller: controller,
              autofocus: true,
              enabled: !isSubmitting.value,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.go,
              onChanged: (val) {
                code.value = val;
                if (errorMessage.value != null) errorMessage.value = null;
              },
              onSubmitted: (_) => submit(),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                LengthLimitingTextInputFormatter(40),
              ],
              style: AppTypography.textMdMedium.copyWith(
                color: context.colors.textPrimary,
                letterSpacing: 1.2,
              ),
              decoration: InputDecoration(
                hintText: 'XXXXXXXXXX',
                hintStyle: AppTypography.textMdMedium.copyWith(
                  color: context.textInk(0.25),
                  letterSpacing: 1.2,
                ),
                filled: true,
                fillColor: context.colors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.br),
                  borderSide: BorderSide(
                    color: context.colors.textPrimary.withValues(alpha: 0.08),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.br),
                  borderSide: BorderSide(
                    color: context.colors.textPrimary.withValues(alpha: 0.08),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.br),
                  borderSide: BorderSide(
                    color: context.isLightTheme
                        ? context.colors.accentText
                        : kPrimaryColor,
                  ),
                ),
              ),
            ),
            if (errorMessage.value != null) ...[
              SizedBox(height: 8.h),
              Text(
                errorMessage.value!,
                style: AppTypography.textSmMedium.copyWith(
                  color: context.isLightTheme
                      ? context.colors.danger
                      : const Color(0xFFFF6B6B),
                ),
              ),
            ],
            SizedBox(height: 16.h),
            _RedeemButton(
              isEnabled: code.value.trim().isNotEmpty,
              isLoading: isSubmitting.value,
              onTap: submit,
            ),
            SizedBox(height: 8.h),
            TextButton(
              onPressed: isSubmitting.value
                  ? null
                  : () => Navigator.of(context).pop(),
              child: Text(
                'Cancel',
                style: AppTypography.textSmMedium.copyWith(
                  color: context.textInk(0.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RedeemButton extends HookWidget {
  const _RedeemButton({
    required this.isEnabled,
    required this.isLoading,
    required this.onTap,
  });

  final bool isEnabled;
  final bool isLoading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isPressed = useState(false);
    final tappable = isEnabled && !isLoading;

    return GestureDetector(
      onTapDown: tappable ? (_) => isPressed.value = true : null,
      onTapUp: tappable
          ? (_) {
              isPressed.value = false;
              onTap();
            }
          : null,
      onTapCancel: tappable ? () => isPressed.value = false : null,
      child: _SpringPress(
        pressed: isPressed.value,
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        child: AnimatedOpacity(
          opacity: tappable ? 1.0 : 0.5,
          duration: const Duration(milliseconds: 150),
          child: Container(
            width: double.infinity,
            height: 54.h,
            // Solid brand fill, near-black label, no gradient or bloom.
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16.br),
              color: context.colors.brand,
            ),
            child: Center(
              child: isLoading
                  ? SizedBox(
                      width: 24.sp,
                      height: 24.sp,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          context.colors.inkOnAccent,
                        ),
                      ),
                    )
                  : Text(
                      'Apply discount',
                      style: AppTypography.textLgBold.copyWith(
                        color: context.colors.inkOnAccent,
                        letterSpacing: 0.2,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
