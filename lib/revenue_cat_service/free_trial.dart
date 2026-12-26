import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart'
    show PeriodUnit, StoreProduct;

/// The free days a store gives a first-time subscriber before the first charge.
@immutable
class FreeTrial {
  const FreeTrial(this.count, this.unit);

  final int count;

  /// 'day', 'month' or 'year'. Weeks are told in days.
  final String unit;

  /// "7-day", for "Start 7-day free trial".
  String get adjective => '$count-$unit';

  /// "7 days", for "7 days free".
  String get duration => '$count $unit${count == 1 ? '' : 's'}';

  static FreeTrial? _of(PeriodUnit unit, int count) {
    if (count <= 0) return null;
    return switch (unit) {
      PeriodUnit.day => FreeTrial(count, 'day'),
      PeriodUnit.week => FreeTrial(count * 7, 'day'),
      PeriodUnit.month => FreeTrial(count, 'month'),
      PeriodUnit.year => FreeTrial(count, 'year'),
      PeriodUnit.unknown => null,
    };
  }
}

/// The trial that buying [product] starts, or null when it charges at once.
///
/// Google Play lists an offer only for those who can have it, and a purchase
/// takes the product's default option, so that option is the answer. The App
/// Store lists its offer for everyone: [appStoreEligible] says whether this
/// Apple Account can still use it.
FreeTrial? freeTrialOf(StoreProduct product, {required bool appStoreEligible}) {
  final option = product.defaultOption;
  if (option != null) {
    final free = option.freePhase;
    final period = free?.billingPeriod;
    if (free == null || period == null) return null;
    // Google counts no cycles (0) for a phase that does not repeat.
    final cycles = free.billingCycleCount ?? 1;
    return FreeTrial._of(period.unit, period.value * (cycles < 1 ? 1 : cycles));
  }
  final intro = product.introductoryPrice;
  if (!appStoreEligible || intro == null || intro.price != 0) return null;
  return FreeTrial._of(
    intro.periodUnit,
    intro.periodNumberOfUnits * intro.cycles,
  );
}

/// The trials this reader can start now, by store product id. Empty until
/// known, so the paywall never promises free days the store may refuse.
final freeTrialsProvider = FutureProvider.autoDispose<Map<String, FreeTrial>>((
  ref,
) async {
  final products = [
    for (final package in ref.watch(
      subscriptionProvider.select((state) => state.products),
    ))
      package.storeProduct,
  ];
  final toCheck = [
    for (final product in products)
      if (product.defaultOption == null &&
          product.introductoryPrice?.price == 0)
        product.identifier,
  ];
  final eligible = toCheck.isEmpty
      ? const <String>{}
      : await RevenueCatService().introOfferEligible(toCheck);
  return {
    for (final product in products)
      product.identifier: ?freeTrialOf(
        product,
        appStoreEligible: eligible.contains(product.identifier),
      ),
  };
});
