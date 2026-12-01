import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the phone remembers of its own collection purchases, per account,
/// so a purchase the server has not credited yet is never lost:
///
/// * unclaimed pairs: an intent and, once the store answered, its
///   transaction, written before the claim is sent and dropped once it is
///   granted (or refused for good). A payment the store holds as pending has
///   an intent and no transaction yet.
/// * confirmed transactions: the store transaction ids the server has
///   credited, so a start only asks the server to reconcile for a
///   collection purchase it has not seen confirmed here.

/// One persisted purchase still to be credited.
@immutable
class UnclaimedCollectionPurchase {
  const UnclaimedCollectionPurchase({
    required this.userId,
    required this.intentId,
    required this.productId,
    required this.collection,
    required this.createdAt,
    this.transactionId,
  });

  final String userId;
  final String intentId;
  final String productId;

  /// The collection's slug (or id), for the confirm after a late grant.
  final String collection;
  final DateTime createdAt;

  /// Null while the store holds the payment as pending.
  final String? transactionId;

  UnclaimedCollectionPurchase withTransaction(String id) =>
      UnclaimedCollectionPurchase(
        userId: userId,
        intentId: intentId,
        productId: productId,
        collection: collection,
        createdAt: createdAt,
        transactionId: id,
      );

  Map<String, Object?> toJson() => {
    'user_id': userId,
    'intent_id': intentId,
    'product_id': productId,
    'collection': collection,
    'created_at': createdAt.toUtc().toIso8601String(),
    if (transactionId != null) 'transaction_id': transactionId,
  };

  static UnclaimedCollectionPurchase? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final user = raw['user_id'];
    final intent = raw['intent_id'];
    final product = raw['product_id'];
    final collection = raw['collection'];
    final created = DateTime.tryParse('${raw['created_at']}');
    if (user is! String ||
        intent is! String ||
        product is! String ||
        collection is! String ||
        created == null) {
      return null;
    }
    final txn = raw['transaction_id'];
    return UnclaimedCollectionPurchase(
      userId: user,
      intentId: intent,
      productId: product,
      collection: collection,
      createdAt: created,
      transactionId: txn is String && txn.isNotEmpty ? txn : null,
    );
  }
}

/// A key-value store: SharedPreferences in the app, a map in tests.
abstract interface class CollectionPurchaseStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class SharedPreferencesCollectionPurchaseStorage
    implements CollectionPurchaseStorage {
  const SharedPreferencesCollectionPurchaseStorage();

  @override
  Future<String?> read(String key) async =>
      (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> write(String key, String value) async {
    await (await SharedPreferences.getInstance()).setString(key, value);
  }
}

@visibleForTesting
class MemoryCollectionPurchaseStorage implements CollectionPurchaseStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

class CollectionPurchaseStore {
  CollectionPurchaseStore({
    CollectionPurchaseStorage? storage,
    DateTime Function()? now,
  }) : _storage = storage ?? const SharedPreferencesCollectionPurchaseStorage(),
       _now = now ?? DateTime.now;

  final CollectionPurchaseStorage _storage;
  final DateTime Function() _now;

  static const String unclaimedKey = 'collection_purchase_unclaimed_v1';
  static const String confirmedKey = 'collection_purchase_confirmed_v1';

  /// A pair older than this is given up: the server's reconcile and the
  /// store webhook have long had their chance, and the reader can restore.
  static const Duration unclaimedLife = Duration(days: 30);

  /// At most this many confirmed transaction ids are kept per account.
  static const int confirmedCap = 200;

  Future<List<UnclaimedCollectionPurchase>> _all() async {
    final raw = await _storage.read(unclaimedKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      final cutoff = _now().subtract(unclaimedLife);
      return [
        for (final item in list)
          if (UnclaimedCollectionPurchase.fromJson(item) case final p?
              when p.createdAt.isAfter(cutoff))
            p,
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<UnclaimedCollectionPurchase> all) => _storage.write(
    unclaimedKey,
    jsonEncode([for (final p in all) p.toJson()]),
  );

  /// [userId]'s purchases still to be credited, oldest first.
  Future<List<UnclaimedCollectionPurchase>> unclaimed(String userId) async => [
    for (final p in await _all())
      if (p.userId == userId) p,
  ];

  /// Remembers [purchase], replacing an earlier entry for its intent.
  Future<void> remember(UnclaimedCollectionPurchase purchase) async {
    final all = await _all()
      ..removeWhere((p) => p.intentId == purchase.intentId);
    await _save([...all, purchase]);
  }

  /// Forgets the purchase of [intentId] (granted, or refused for good).
  Future<void> forget(String intentId) async {
    final all = await _all();
    final kept = [
      for (final p in all)
        if (p.intentId != intentId) p,
    ];
    if (kept.length != all.length) await _save(kept);
  }

  Future<Map<String, List<String>>> _confirmed() async {
    final raw = await _storage.read(confirmedKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return {};
      return {
        for (final e in map.entries)
          if (e.key is String && e.value is List)
            e.key as String: [
              for (final id in e.value as List)
                if (id is String) id,
            ],
      };
    } catch (_) {
      return {};
    }
  }

  /// The store transactions [userId]'s server ledger is known to hold.
  Future<Set<String>> confirmedTransactions(String userId) async =>
      ((await _confirmed())[userId] ?? const <String>[]).toSet();

  /// Notes [transactionIds] as credited for [userId].
  Future<void> confirm(String userId, Iterable<String> transactionIds) async {
    final ids = transactionIds.where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return;
    final map = await _confirmed();
    final list = [...?map[userId]];
    for (final id in ids) {
      if (!list.contains(id)) list.add(id);
    }
    map[userId] = list.length > confirmedCap
        ? list.sublist(list.length - confirmedCap)
        : list;
    await _storage.write(confirmedKey, jsonEncode(map));
  }
}

final collectionPurchaseStoreProvider = Provider<CollectionPurchaseStore>(
  (ref) => CollectionPurchaseStore(),
);
