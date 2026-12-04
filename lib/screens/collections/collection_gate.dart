import 'dart:async';

import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/collections/collection_bindings.dart'
    show confirmCollectionPurchase;
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/collections/collections_screen.dart'
    show CollectionCover;
import 'package:chessever2/services/collection_purchase/collection_ownership.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_client.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_flow.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_store.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/paywall/collection_purchase/collection_celebration.dart';
import 'package:chessever2/widgets/paywall/collection_purchase/collection_purchase_choice.dart';
import 'package:chessever2/widgets/paywall/premium_game_access.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The one gate every way into a collection's games goes through (CONTRACT
/// §4, "One gate"): the collection's mode and the server's verdict decide
/// between opening it, the Premium chooser and the buy popup.

/// The way into a collection for this reader.
enum CollectionGate {
  /// Free, or the server already opened it to this reader.
  open,

  /// Premium members (or a watched ad): the existing chooser.
  premium,

  /// Sold separately and not bought: the buy popup.
  purchase,
}

/// [collection]'s gate. A `purchase_required` verdict always means the buy
/// popup, even on a row that carried no offer (a Feed row). A paid
/// collection never opens for an ad, and for Premium only when its mode is
/// [CollectionMode.premiumOrPaid] (CONTRACT §11.1). [ownedIds] (the
/// reader's own ledger) and [subscribed] (a Premium subscription, never a
/// rewarded session) open a list row the server has not judged yet; the
/// server still judges every read.
CollectionGate collectionGateFor(
  Collection collection, {
  Set<String> ownedIds = const {},
  bool subscribed = false,
}) {
  if (collection.lockedForPurchase) return CollectionGate.purchase;
  final mode = collection.mode;
  if (mode == CollectionMode.free) return CollectionGate.open;
  if (collection.contentLocked == false) return CollectionGate.open;
  if (mode.isPaid) {
    final owned =
        collection.owned == true ||
        (collection.id.isNotEmpty && ownedIds.contains(collection.id));
    if (collection.contentLocked != null) return CollectionGate.purchase;
    if (owned) return CollectionGate.open;
    if (subscribed && mode.includedWithPremium) return CollectionGate.open;
    return CollectionGate.purchase;
  }
  return CollectionGate.premium;
}

/// [collectionGateFor] for this reader: their Premium subscription is read
/// ([subscribed]) only for a collection Premium opens with nothing to pay,
/// and only when nothing else opened it.
CollectionGate collectionGateForReader(
  Collection collection, {
  Set<String> ownedIds = const {},
  required bool Function() subscribed,
}) {
  final gate = collectionGateFor(collection, ownedIds: ownedIds);
  if (gate != CollectionGate.purchase || !collection.mode.includedWithPremium) {
    return gate;
  }
  return collectionGateFor(
    collection,
    ownedIds: ownedIds,
    subscribed: subscribed(),
  );
}

/// Whether [collection] is sold separately, by its offer or by the server's
/// `purchase_required` verdict (a row with no offer). Once the server has
/// handed over its games, the reader bought it (or publishes it): the whole
/// collection is theirs, so the past-event gate and the single-game board
/// that stand in for Premium never apply to it.
bool collectionSoldSeparately(Collection collection) =>
    collection.isPaid || collection.lockedForPurchase;

/// Asks the reader for the way into [collection]; true once they may read
/// it. Tests hand in their own.
typedef CollectionAccessRequest =
    Future<bool> Function(BuildContext context, Collection collection);

/// The Premium chooser (Upgrade / Watch ad), as before paid collections.
final collectionPremiumRequestProvider = Provider<CollectionAccessRequest>(
  (ref) =>
      (context, collection) => ensurePremiumGameAccess(
        context,
        featureId: collectionPaywallFeatureId(collection.kind),
        returnTo: kCollectionPaywallReturnTo,
      ),
);

/// The buy popup, then the celebration.
final collectionPurchaseRequestProvider = Provider<CollectionAccessRequest>(
  (ref) => showCollectionPurchaseFor,
);

/// The store the buy popup buys through.
final collectionStoreProvider = Provider<CollectionStore>(
  (ref) => RevenueCatCollectionStore(),
);

/// The way in [collectionGateFor] names for [collection]: true at once when
/// it is open, else whatever its chooser answers.
Future<bool> requestCollectionAccess(
  BuildContext context,
  Collection collection,
) async {
  if (!context.mounted) return false;
  final container = ProviderScope.containerOf(context, listen: false);
  final gate = collectionGateForReader(
    collection,
    subscribed: () => container.read(subscriptionProvider).isSubscribed,
  );
  return switch (gate) {
    CollectionGate.open => true,
    CollectionGate.premium => container.read(collectionPremiumRequestProvider)(
      context,
      collection,
    ),
    CollectionGate.purchase => container.read(
      collectionPurchaseRequestProvider,
    )(context, collection),
  };
}

String? _permanentUserId() {
  try {
    final user = Supabase.instance.client.auth.currentUser;
    return user == null || user.isAnonymous ? null : user.id;
  } catch (_) {
    return null;
  }
}

/// A guest's way to buy: an account first, then RevenueCat on that account
/// (never the guest's), as the Premium paywall does.
Future<bool> _signInToBuy(BuildContext context) async {
  final before = Supabase.instance.client.auth.currentUser;
  final signedIn = await showAuthUpgradeSheet(
    context: context,
    title: 'Sign in to buy',
    message: 'Your collections stay with your account, on every device.',
    completeSignInInSheet: true,
  );
  if (!signedIn) return false;
  final user = Supabase.instance.client.auth.currentUser;
  if (user == null || user.isAnonymous) return false;
  if (before?.isAnonymous == true) await RevenueCatService().logOut();
  await RevenueCatService().logIn(user.id);
  return true;
}

/// Drops what the app holds about [slug] for this reader: their owned ids,
/// and the page's verdict, games and players.
void _refreshAccess(ProviderContainer container, String slug) {
  container
    ..invalidate(ownedCollectionIdsProvider)
    ..invalidate(collectionDetailProvider(slug))
    ..invalidate(collectionGamesProvider(slug))
    ..invalidate(collectionPlayersProvider(slug));
}

/// The app's [CollectionAccessRequest] for a collection sold separately:
/// the buy popup, the confirm, then "It's yours." True once the reader may
/// read it (the celebration closed, or it turned out theirs already).
Future<bool> showCollectionPurchaseFor(
  BuildContext context,
  Collection collection,
) async {
  if (!context.mounted) return false;
  final container = ProviderScope.containerOf(context, listen: false);
  final channel = currentCollectionSalesChannel();
  if (channel == null) {
    showAppSnack(context, 'This collection is sold in the ChessEver app.');
    return false;
  }
  final repository = container.read(collectionsRepositoryProvider);
  final cover = CollectionCover(collection: collection);
  final flow = CollectionPurchaseFlow(
    client: container.read(collectionPurchaseClientProvider),
    store: container.read(collectionStoreProvider),
    ledger: container.read(collectionPurchaseStoreProvider),
    channel: channel,
    userId: _permanentUserId,
  );
  final outcome = await showCollectionPurchaseChoice(
    context,
    collection: collection,
    cover: cover,
    flow: flow,
    confirmAccess: () => confirmCollectionPurchase(repository, collection.slug),
    signIn: _signInToBuy,
    getPremium: (host) => showPremiumPaywallSheet(
      context: host,
      featureId: collectionPaywallFeatureId(collection.kind),
      returnTo: kCollectionPaywallReturnTo,
      allowRewarded: false,
    ),
    subscribed: container.read(subscriptionProvider).isSubscribed,
  );
  if (!context.mounted) return false;
  switch (outcome) {
    case CollectionPurchaseChoiceOutcome.entitled:
      _refreshAccess(container, collection.slug);
      await showCollectionCelebration(
        context,
        collection: collection,
        cover: cover,
      );
      return context.mounted;
    case CollectionPurchaseChoiceOutcome.owned:
    case CollectionPurchaseChoiceOutcome.includedWithPremium:
      _refreshAccess(container, collection.slug);
      return true;
    case CollectionPurchaseChoiceOutcome.notForSale:
      _refreshAccess(container, collection.slug);
      final release = repository.holdFreshAccess(collection.slug);
      try {
        final fresh = await repository.fetchCollection(collection.slug);
        if (!context.mounted) return false;
        final gate = collectionGateForReader(
          fresh,
          subscribed: () => container.read(subscriptionProvider).isSubscribed,
        );
        switch (gate) {
          case CollectionGate.open:
            return true;
          case CollectionGate.premium:
            return await container.read(collectionPremiumRequestProvider)(
              context,
              fresh,
            );
          case CollectionGate.purchase:
            // Still sold here after all: never a second popup in a row.
            return false;
        }
      } catch (_) {
        return false;
      } finally {
        release();
      }
    case CollectionPurchaseChoiceOutcome.dismissed:
      return false;
  }
}

/// Whether the reader owns [collection], by its own detail or their ledger.
bool collectionOwnedBy(Collection collection, Set<String> ownedIds) =>
    collection.owned == true ||
    (collection.id.isNotEmpty && ownedIds.contains(collection.id));

/// The catalog's plain meta for a collection sold separately: "Owned", or
/// its list price ("$29.99"), or "$29.99, free with Premium" when Premium
/// opens it (CONTRACT §11.1). Null for every other collection.
String? collectionOfferLabel(Collection collection, Set<String> ownedIds) {
  if (!collection.isPaid) return null;
  if (collectionOwnedBy(collection, ownedIds)) return 'Owned';
  final price = collection.offer?.price?.usdText;
  if (collection.mode.includedWithPremium) {
    return price == null ? 'Free with Premium' : '$price, free with Premium';
  }
  return price;
}

/// The About header's line: "Owned", "Sold separately, $29.99", with a
/// Premium discount "Sold separately, $29.99 ($19.99 with Premium)", and
/// "$29.99, free with Premium" when Premium opens it.
String? collectionOfferHeadline(Collection collection, Set<String> ownedIds) {
  if (!collection.isPaid) return null;
  if (collectionOwnedBy(collection, ownedIds)) return 'Owned';
  final offer = collection.offer;
  final price = offer?.price;
  if (collection.mode.includedWithPremium) {
    return price == null
        ? 'Free with Premium'
        : '${price.usdText}, free with Premium';
  }
  if (price == null) return 'Sold separately';
  final premium = offer?.premiumPrice;
  return premium == null
      ? 'Sold separately, ${price.usdText}'
      : 'Sold separately, ${price.usdText} (${premium.usdText} with Premium)';
}
