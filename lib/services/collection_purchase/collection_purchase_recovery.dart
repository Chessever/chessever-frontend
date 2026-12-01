import 'dart:async';

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/services/collection_purchase/collection_ownership.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_client.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_flow.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_store.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Credits, at the start of a session, a collection purchase the server has
/// not seen (CONTRACT §4, "Reconcile at start"): the app died between the
/// store and the claim, the store held the payment for approval, or the
/// claim ran out of tries.
///
/// It costs nothing for almost every reader: the server is asked only when
/// this device persisted an unclaimed purchase, or when the store SDK's
/// cache holds a `col_` transaction this device never saw confirmed. A
/// RevenueCat lookup per launch for the whole install base is what it avoids.
class CollectionPurchaseRecovery {
  CollectionPurchaseRecovery({
    required this.client,
    required this.store,
    required this.ledger,
    required this.channel,
  });

  final CollectionPurchaseClient client;
  final CollectionStore store;
  final CollectionPurchaseStore ledger;
  final CollectionSalesChannel channel;

  /// Runs once for [userId]. True when the server granted anything, so the
  /// caller refreshes what the reader owns.
  Future<bool> run(String userId) async {
    var granted = false;
    var reconcileNeeded = false;
    for (final pair in await ledger.unclaimed(userId)) {
      final txn = pair.transactionId;
      if (txn == null) {
        // Still pending in the store: only the server's reconcile can see
        // it once the store approves.
        reconcileNeeded = true;
        continue;
      }
      try {
        final result = await client.claim(pair.intentId, txn);
        if (result is CollectionClaimGranted) {
          granted = true;
          await ledger.forget(pair.intentId);
          await ledger.confirm(userId, [txn]);
        } else {
          reconcileNeeded = true;
        }
      } on CollectionPurchaseException catch (e) {
        if (e.isTransient) return granted;
        // Refused for good (claimed elsewhere, or not this account's): the
        // reconcile below still matches the transaction if it is unrecorded.
        await ledger.forget(pair.intentId);
        reconcileNeeded = true;
      }
    }

    final seen = await store.collectionTransactionIds();
    final confirmed = await ledger.confirmedTransactions(userId);
    if (seen.difference(confirmed).isNotEmpty) reconcileNeeded = true;
    if (!reconcileNeeded) return granted;

    try {
      final result = await client.reconcile(channel);
      if (result.granted.isNotEmpty) granted = true;
      await ledger.confirm(userId, seen);
      // A pending payment the reconcile settled is no longer pending.
      for (final pair in await ledger.unclaimed(userId)) {
        if (pair.transactionId == null && result.grants(pair.collection)) {
          await ledger.forget(pair.intentId);
        }
      }
    } on CollectionPurchaseException catch (e) {
      debugPrint('[CollectionPurchase] start reconcile refused: $e');
    }
    return granted;
  }
}

/// Builds the recovery for the running app. Tests hand in their own.
final collectionPurchaseRecoveryFactoryProvider =
    Provider<CollectionPurchaseRecovery? Function()>(
      (ref) => () {
        final channel = currentCollectionSalesChannel();
        if (channel == null) return null;
        return CollectionPurchaseRecovery(
          client: ref.read(collectionPurchaseClientProvider),
          store: RevenueCatCollectionStore(),
          ledger: ref.read(collectionPurchaseStoreProvider),
          channel: channel,
        );
      },
    );

/// Watched from the home shell: runs the recovery once per signed-in
/// permanent account, a few seconds after start so it never competes with
/// the first screen.
final collectionPurchaseRecoveryProvider = Provider<void>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.isAnonymous) return;
  var disposed = false;
  final timer = Timer(const Duration(seconds: 6), () async {
    if (disposed) return;
    final recovery = ref.read(collectionPurchaseRecoveryFactoryProvider)();
    if (recovery == null) return;
    try {
      final granted = await recovery.run(user.id);
      if (granted && !disposed) ref.invalidate(ownedCollectionIdsProvider);
    } catch (e) {
      debugPrint('[CollectionPurchase] start recovery failed: $e');
    }
  });
  ref.onDispose(() {
    disposed = true;
    timer.cancel();
  });
});
