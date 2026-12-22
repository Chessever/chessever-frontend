import 'package:purchases_flutter/purchases_flutter.dart'
    show Package, PackageType, Store;

/// Where a Premium subscription is billed.
enum PlanStore {
  appStore,
  macAppStore,
  playStore,

  /// Stripe, bought on chessever.com or the desktop app.
  web,

  /// Given, not bought by the reader: a gift year claimed on chessever.com or
  /// a RevenueCat promotional grant. Nothing bills it and it never renews.
  promotional,

  /// Premium is confirmed but the source does not say where it is billed
  /// (an offline grant, an older backend row).
  unknown,
}

/// How often the plan bills.
enum PlanPeriod { monthly, quarterly, annual, lifetime, unknown }

/// What the entitlement sources say about the active Premium product. Kept on
/// [SubscriptionState] beside the rest of the entitlement; null when nothing
/// live named a product (free, or Premium from the offline cache only).
class SubscribedPlanInfo {
  const SubscribedPlanInfo({
    required this.store,
    this.productId,
    this.productPlanId,
    this.interval,
    this.nonExpiring = false,
    this.expiresAt,
    this.willRenew,
  });

  final PlanStore store;

  /// RevenueCat `productIdentifier`, or the backend's `product_id`.
  final String? productId;

  /// Google Play base plan (`productPlanIdentifier`), when the store has one.
  final String? productPlanId;

  /// The backend's billing `interval` ('month', 'year'), when known.
  final String? interval;

  /// The entitlement has no expiry: a lifetime purchase or grant.
  final bool nonExpiring;

  /// When this product's own period ends, and whether it renews then. Access
  /// can last longer: a gift year on top of a store subscription.
  final DateTime? expiresAt;
  final bool? willRenew;

  @override
  bool operator ==(Object other) =>
      other is SubscribedPlanInfo &&
      other.store == store &&
      other.productId == productId &&
      other.productPlanId == productPlanId &&
      other.interval == interval &&
      other.nonExpiring == nonExpiring &&
      other.expiresAt == expiresAt &&
      other.willRenew == willRenew;

  @override
  int get hashCode => Object.hash(
    store,
    productId,
    productPlanId,
    interval,
    nonExpiring,
    expiresAt,
    willRenew,
  );
}

/// [PlanStore] for a RevenueCat entitlement's store.
PlanStore planStoreFromRevenueCat(Store store) => switch (store) {
  Store.appStore => PlanStore.appStore,
  Store.macAppStore => PlanStore.macAppStore,
  Store.playStore => PlanStore.playStore,
  Store.stripe || Store.rcBilling => PlanStore.web,
  Store.promotional => PlanStore.promotional,
  _ => PlanStore.unknown,
};

/// [PlanStore] for the `entitlement` function's `provider`.
PlanStore planStoreFromProvider(String? provider) =>
    switch (provider?.toLowerCase()) {
      'apple' => PlanStore.appStore,
      'google' => PlanStore.playStore,
      'stripe' => PlanStore.web,
      _ => PlanStore.unknown,
    };

/// The store this device buys through, or null where nothing can be bought.
PlanStore? deviceStoreFor({
  required bool isIOS,
  required bool isAndroid,
  required bool isMacOS,
}) {
  if (isIOS) return PlanStore.appStore;
  if (isAndroid) return PlanStore.playStore;
  if (isMacOS) return PlanStore.macAppStore;
  return null;
}

/// "App Store", "Google Play", "web": the words after "Subscribed via".
String planStoreLabel(PlanStore store) => switch (store) {
  PlanStore.appStore => 'App Store',
  PlanStore.macAppStore => 'Mac App Store',
  PlanStore.playStore => 'Google Play',
  PlanStore.web => 'web',
  PlanStore.promotional => 'a gift',
  PlanStore.unknown => 'another store',
};

/// A subscriber's plan as the paywall and the manage sheet show it.
class CurrentPlan {
  const CurrentPlan({
    required this.store,
    required this.period,
    required this.deviceStore,
    this.productId,
    this.expiresAt,
    this.willRenew = true,
    this.accessUntil,
  });

  final PlanStore store;
  final PlanPeriod period;

  /// When Premium itself ends, which can be later than this plan: a gift year
  /// starts when the store plan before it ends.
  final DateTime? accessUntil;

  /// The store this device buys through (null: none).
  final PlanStore? deviceStore;
  final String? productId;
  final DateTime? expiresAt;
  final bool willRenew;

  bool get isLifetime => period == PlanPeriod.lifetime;

  /// Given to the reader: no store bills it, so there is nothing to manage.
  bool get isComplimentary => store == PlanStore.promotional;

  /// Billed by the store this device buys through. On Apple devices that does
  /// not prove the device's Apple Account is the one billed, nor that this
  /// app sold the plan (see [switchesInStore]).
  bool get isSameStore =>
      deviceStore != null &&
      store == deviceStore &&
      store != PlanStore.unknown &&
      store != PlanStore.promotional;

  /// Plans can be switched here: same store, recurring, and the paywall
  /// knows which plan is the current one.
  bool get canSwitch =>
      isSameStore &&
      productId != null &&
      (period == PlanPeriod.monthly ||
          period == PlanPeriod.quarterly ||
          period == PlanPeriod.annual);

  /// The change is made on Apple's subscriptions page, never by a purchase in
  /// the app: a purchase made with another Apple Account than the billed one,
  /// or for a plan the Mac app sold, would start a second subscription.
  /// Google Play is told which subscription it replaces, so it changes here.
  bool get switchesInStore => canSwitch && store != PlanStore.playStore;

  /// Whether [plan]'s package is this plan.
  bool isPackage(Package? package) {
    if (package == null) return false;
    return switch (period) {
      PlanPeriod.monthly => package.packageType == PackageType.monthly,
      PlanPeriod.quarterly => package.packageType == PackageType.threeMonth,
      PlanPeriod.annual => package.packageType == PackageType.annual,
      _ => false,
    };
  }

  /// "Subscribed via App Store".
  String get viaLabel => 'Subscribed via ${planStoreLabel(store)}';

  /// "Renews Jan 12, 2027" / "Ends Jan 12, 2027"; null for lifetime or when
  /// the date is unknown.
  String? get renewalLine {
    if (isLifetime) return null;
    final at = expiresAt;
    if (at == null) return null;
    if (willRenew) return 'Renews ${formatPlanDate(at)}';
    final until = accessUntil;
    final continues =
        until != null && until.difference(at) > const Duration(days: 1);
    return 'Ends ${formatPlanDate(at)}'
        '${continues ? ', Premium continues until ${formatPlanDate(until)}' : ''}';
  }

  /// "Annual", "Monthly", "3-month", "Lifetime", or null when unknown.
  String? get periodLabel => switch (period) {
    PlanPeriod.monthly => 'Monthly',
    PlanPeriod.quarterly => '3-month',
    PlanPeriod.annual => 'Annual',
    PlanPeriod.lifetime => 'Lifetime',
    PlanPeriod.unknown => null,
  };
}

/// The subscriber's [CurrentPlan], or null for a reader without Premium (a
/// rewarded-ad grant is not Premium here: it lives on its own provider).
///
/// [products] are the offering's packages, used to read the period of a
/// store product id; [deviceStore] is where this device buys. [expiresAt] and
/// [willRenew] are the access as a whole, for a [plan] that names no dates.
CurrentPlan? resolveCurrentPlan({
  required bool isSubscribed,
  required SubscribedPlanInfo? plan,
  required List<Package> products,
  required PlanStore? deviceStore,
  DateTime? expiresAt,
  bool willRenew = true,
}) {
  if (!isSubscribed) return null;
  if (plan == null) {
    return CurrentPlan(
      store: PlanStore.unknown,
      period: PlanPeriod.unknown,
      deviceStore: deviceStore,
      expiresAt: expiresAt,
      willRenew: willRenew,
    );
  }
  return CurrentPlan(
    store: plan.store,
    period: _periodOf(plan, products),
    deviceStore: deviceStore,
    productId: plan.productId,
    expiresAt: plan.willRenew == null ? expiresAt : plan.expiresAt,
    willRenew: plan.willRenew ?? willRenew,
    accessUntil: expiresAt,
  );
}

PlanPeriod _periodOf(SubscribedPlanInfo plan, List<Package> products) {
  final id = plan.productId?.toLowerCase();
  if (plan.nonExpiring || (id != null && id.contains('lifetime'))) {
    return PlanPeriod.lifetime;
  }
  final productId = plan.productId;
  if (productId != null) {
    for (final package in products) {
      if (!_samePlanProduct(package.storeProduct.identifier, plan)) continue;
      final fromPackage = switch (package.packageType) {
        PackageType.monthly => PlanPeriod.monthly,
        PackageType.threeMonth => PlanPeriod.quarterly,
        PackageType.annual => PlanPeriod.annual,
        PackageType.lifetime => PlanPeriod.lifetime,
        _ => null,
      };
      if (fromPackage != null) return fromPackage;
    }
  }
  final fromInterval = _periodFromWord(plan.interval?.toLowerCase());
  if (fromInterval != null) return fromInterval;
  final fromPlanId = _periodFromWord(plan.productPlanId?.toLowerCase());
  if (fromPlanId != null) return fromPlanId;
  return _periodFromWord(id) ?? PlanPeriod.unknown;
}

/// A store product id against the entitlement's product. Google Play
/// packages read `subscription:base-plan`; the entitlement carries the two
/// halves apart.
bool _samePlanProduct(String storeIdentifier, SubscribedPlanInfo plan) {
  final productId = plan.productId;
  if (productId == null) return false;
  if (storeIdentifier == productId) return true;
  final basePlan = plan.productPlanId;
  if (basePlan != null && storeIdentifier == '$productId:$basePlan') {
    return true;
  }
  // A Play entitlement may carry `subscription:base-plan` itself.
  return productId.contains(':') && storeIdentifier == productId;
}

PlanPeriod? _periodFromWord(String? word) {
  if (word == null || word.isEmpty) return null;
  if (word.contains('lifetime')) return PlanPeriod.lifetime;
  if (word.contains('three_month') ||
      word.contains('three-month') ||
      word.contains('quarter') ||
      word == 'p3m') {
    return PlanPeriod.quarterly;
  }
  if (word == 'year' ||
      word == 'p1y' ||
      word.contains('annual') ||
      word.contains('yearly')) {
    return PlanPeriod.annual;
  }
  if (word == 'month' || word == 'p1m' || word.contains('monthly')) {
    return PlanPeriod.monthly;
  }
  return null;
}

/// The id Google Play's product change replaces: the subscription id, without
/// its base plan.
String playSubscriptionId(String productId) => productId.split(':').first;

/// "Jan 12, 2027".
String formatPlanDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = date.toLocal();
  return '${months[local.month - 1]} ${local.day}, ${local.year}';
}
