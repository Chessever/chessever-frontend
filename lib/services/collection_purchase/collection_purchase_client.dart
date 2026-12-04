import 'dart:async';

import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The app side of the `collection-purchase` edge function (CONTRACT §3.2):
/// every request is a POST of `{action, ...}`, sent with the reader's own
/// session. The function prices, records and grants; the app only asks.

/// The function's slug, as deployed (verify_jwt=false; it authenticates the
/// bearer itself).
const String kCollectionPurchaseFunction = 'collection-purchase';

/// One answer of the function: its HTTP status and decoded JSON body.
@immutable
class CollectionPurchaseReply {
  const CollectionPurchaseReply(this.status, this.body);

  final int status;
  final Object? body;
}

/// Sends one request body and returns the reply, whatever its status. A
/// reply that never arrived (offline) throws.
typedef CollectionPurchaseTransport =
    Future<CollectionPurchaseReply> Function(Map<String, dynamic> body);

/// The app's [CollectionPurchaseTransport]: the Supabase functions client,
/// which sends the signed-in session as the bearer.
Future<CollectionPurchaseReply> supabaseCollectionPurchaseTransport(
  Map<String, dynamic> body,
) async {
  try {
    final response = await Supabase.instance.client.functions
        .invoke(kCollectionPurchaseFunction, body: body)
        .timeout(const Duration(seconds: 20));
    return CollectionPurchaseReply(response.status, response.data);
  } on FunctionsFetchException catch (e) {
    throw CollectionPurchaseException(
      'network',
      status: 0,
      message: '${e.details ?? 'Network error'}',
    );
  } on FunctionException catch (e) {
    return CollectionPurchaseReply(e.status, e.details);
  } on TimeoutException {
    throw const CollectionPurchaseException(
      'network',
      status: 0,
      message: 'The purchase service did not answer in time.',
    );
  }
}

/// A refusal of the function, by its `code`: `already_owned`,
/// `not_for_sale`, `premium_included`, `sales_closed`, `sign_in_required`,
/// or `network` when no answer arrived.
@immutable
class CollectionPurchaseException implements Exception {
  const CollectionPurchaseException(this.code, {this.status, this.message});

  final String code;
  final int? status;
  final String? message;

  bool get alreadyOwned => code == 'already_owned';
  bool get notForSale => code == 'not_for_sale';
  bool get salesClosed => code == 'sales_closed';

  /// A Premium member asked to buy a premium_or_paid collection: their
  /// subscription already opens it (CONTRACT §11.1).
  bool get premiumIncluded => code == 'premium_included';
  bool get signInRequired => code == 'sign_in_required';

  /// No answer, or one a retry may change (a server error, a rate limit).
  bool get isTransient {
    final s = status;
    return code == 'network' ||
        s == null ||
        s == 0 ||
        s == 408 ||
        s == 429 ||
        s >= 500;
  }

  @override
  String toString() =>
      'CollectionPurchaseException($code, status: $status'
      '${message == null ? '' : ', $message'})';
}

/// `{id, slug, title, cover_url}`: the collection an answer is about.
@immutable
class CollectionPurchaseRef {
  const CollectionPurchaseRef({
    required this.id,
    required this.slug,
    required this.title,
    this.coverUrl,
  });

  final String id;
  final String slug;
  final String title;
  final String? coverUrl;

  static CollectionPurchaseRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final slug = _text(raw['slug']) ?? id;
    if (slug == null) return null;
    return CollectionPurchaseRef(
      id: id ?? '',
      slug: slug,
      title: _text(raw['title']) ?? '',
      coverUrl: _text(raw['cover_url']),
    );
  }
}

/// A store product at one ladder price: `{product_id, usd_cents}`.
@immutable
class CollectionPurchasePrice {
  const CollectionPurchasePrice({
    required this.productId,
    required this.usdCents,
  });

  final String productId;
  final int usdCents;

  static CollectionPurchasePrice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['product_id']);
    final cents = _int(raw['usd_cents']);
    if (id == null || cents == null) return null;
    return CollectionPurchasePrice(productId: id, usdCents: cents);
  }
}

/// A store purchase no collection claimed yet, spendable on a collection at
/// its [productId]: `{purchase_id, product_id}`.
@immutable
class CollectionPurchaseCredit {
  const CollectionPurchaseCredit({
    required this.purchaseId,
    required this.productId,
  });

  final String purchaseId;
  final String productId;

  static CollectionPurchaseCredit? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final purchase = _text(raw['purchase_id']);
    final product = _text(raw['product_id']);
    if (purchase == null || product == null) return null;
    return CollectionPurchaseCredit(purchaseId: purchase, productId: product);
  }
}

/// The `status` answer: what this reader would pay for a collection here.
@immutable
class CollectionPurchaseStatus {
  const CollectionPurchaseStatus({
    required this.mode,
    required this.owned,
    required this.salesOpen,
    required this.premiumEligible,
    this.premiumIncluded = false,
    this.viewerPrice,
    this.productId,
    this.usdCents,
    this.full,
    this.premium,
    this.credit,
    this.collection,
  });

  /// Null for a mode this build does not know.
  final CollectionMode? mode;
  final bool owned;

  /// The store sells here now (the channel is open and the collection is
  /// published). False shows "Sales are paused", never a dead button.
  final bool salesOpen;

  /// A paid, active Premium subscription: the discount applies.
  final bool premiumEligible;

  /// A premium_or_paid collection this reader's Premium already opens: there
  /// is nothing to buy (CONTRACT §11.1). False from a function that does not
  /// say; its intent then answers 409 `premium_included`.
  final bool premiumIncluded;
  final CollectionViewerPrice? viewerPrice;

  /// The product this reader buys, at [usdCents].
  final String? productId;
  final int? usdCents;
  final CollectionPurchasePrice? full;
  final CollectionPurchasePrice? premium;
  final CollectionPurchaseCredit? credit;
  final CollectionPurchaseRef? collection;

  bool get isForSale => mode?.isPaid ?? false;

  factory CollectionPurchaseStatus.fromJson(Map<String, dynamic> json) =>
      CollectionPurchaseStatus(
        mode: CollectionMode.tryParse(json['mode']),
        owned: json['owned'] == true,
        salesOpen: json['sales_open'] == true,
        premiumEligible: json['premium_eligible'] == true,
        premiumIncluded: json['premium_included'] == true,
        viewerPrice: CollectionViewerPrice.tryParse(json['viewer_price']),
        productId: _text(json['product_id']),
        usdCents: _int(json['usd_cents']),
        full: CollectionPurchasePrice.fromJson(json['full']),
        premium: CollectionPurchasePrice.fromJson(json['premium']),
        credit: CollectionPurchaseCredit.fromJson(json['credit']),
        collection: CollectionPurchaseRef.fromJson(json['collection']),
      );
}

/// The `intent` answer.
sealed class CollectionPurchaseIntent {
  const CollectionPurchaseIntent();
}

/// Buy [productId] in the store, then claim it with [intentId].
final class CollectionIntentCreated extends CollectionPurchaseIntent {
  const CollectionIntentCreated({
    required this.intentId,
    required this.productId,
  });

  final String intentId;
  final String productId;
}

/// Granted without a store charge, from a purchase credit.
final class CollectionIntentGranted extends CollectionPurchaseIntent {
  const CollectionIntentGranted({required this.via, this.collection});

  final String via;
  final CollectionPurchaseRef? collection;
}

/// The `claim` answer.
sealed class CollectionClaimResult {
  const CollectionClaimResult();
}

final class CollectionClaimGranted extends CollectionClaimResult {
  const CollectionClaimGranted(this.collection);

  final CollectionPurchaseRef? collection;
}

/// The store has not reported the transaction to RevenueCat yet (202).
final class CollectionClaimPending extends CollectionClaimResult {
  const CollectionClaimPending();
}

/// The `reconcile` answer.
@immutable
class CollectionReconcileResult {
  const CollectionReconcileResult({
    required this.granted,
    required this.credits,
  });

  final List<CollectionPurchaseRef> granted;
  final int credits;

  bool grants(String slugOrId) => granted.any(
    (c) => c.slug == slugOrId || (c.id.isNotEmpty && c.id == slugOrId),
  );
}

/// The claim's waits between tries while the store reports the purchase:
/// 1, 2, 4, 8 and 16 seconds (CONTRACT §4, step 6).
const List<Duration> kCollectionClaimBackoff = [
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
  Duration(seconds: 8),
  Duration(seconds: 16),
];

class CollectionPurchaseClient {
  CollectionPurchaseClient({
    CollectionPurchaseTransport? transport,
    Future<void> Function(Duration)? sleep,
  }) : _transport = transport ?? supabaseCollectionPurchaseTransport,
       _sleep = sleep ?? Future<void>.delayed;

  final CollectionPurchaseTransport _transport;
  final Future<void> Function(Duration) _sleep;

  Future<CollectionPurchaseReply> _post(Map<String, dynamic> body) async {
    final reply = await _transport(body);
    if (reply.status >= 200 && reply.status < 300) return reply;
    final data = reply.body;
    final code = data is Map ? _text(data['code']) : null;
    throw CollectionPurchaseException(
      code ?? 'http_${reply.status}',
      status: reply.status,
      message: data is Map ? _text(data['message']) : null,
    );
  }

  static Map<String, dynamic> _map(Object? body) => body is Map
      ? Map<String, dynamic>.from(body)
      : throw const FormatException('Unexpected collection purchase answer');

  /// What [collection] (its slug or id) costs this reader on [channel].
  Future<CollectionPurchaseStatus> status(
    String collection,
    CollectionSalesChannel channel,
  ) async {
    final reply = await _post({
      'action': 'status',
      'collection': collection,
      'channel': channel.apiValue,
    });
    return CollectionPurchaseStatus.fromJson(_map(reply.body));
  }

  /// Opens a purchase of [collection]; may grant it at once from a credit.
  Future<CollectionPurchaseIntent> intent(
    String collection,
    CollectionSalesChannel channel,
  ) async {
    final reply = await _post({
      'action': 'intent',
      'collection': collection,
      'channel': channel.apiValue,
    });
    final json = _map(reply.body);
    if (json['granted'] == true) {
      return CollectionIntentGranted(
        via: _text(json['via']) ?? 'credit',
        collection: CollectionPurchaseRef.fromJson(json['collection']),
      );
    }
    final intentId = _text(json['intent_id']);
    final productId = _text(json['product_id']);
    if (intentId == null || productId == null) {
      throw const FormatException('Intent answer without intent or product');
    }
    return CollectionIntentCreated(intentId: intentId, productId: productId);
  }

  /// One claim of [transactionId] for [intentId].
  Future<CollectionClaimResult> claim(
    String intentId,
    String transactionId,
  ) async {
    final reply = await _post({
      'action': 'claim',
      'intent_id': intentId,
      'transaction_id': transactionId,
    });
    final body = reply.body;
    if (reply.status == 202 || (body is Map && body['pending'] == true)) {
      return const CollectionClaimPending();
    }
    final json = _map(body);
    if (json['granted'] == true) {
      return CollectionClaimGranted(
        CollectionPurchaseRef.fromJson(json['collection']),
      );
    }
    return const CollectionClaimPending();
  }

  /// [claim] until it is granted, waiting [backoff] between tries while it
  /// is pending or no answer came. Pending once the waits are spent; a
  /// refusal is thrown at once.
  Future<CollectionClaimResult> claimWithRetry(
    String intentId,
    String transactionId, {
    List<Duration> backoff = kCollectionClaimBackoff,
  }) async {
    CollectionPurchaseException? lastTransient;
    for (var attempt = 0; attempt <= backoff.length; attempt++) {
      if (attempt > 0) await _sleep(backoff[attempt - 1]);
      try {
        final result = await claim(intentId, transactionId);
        if (result is CollectionClaimGranted) return result;
        lastTransient = null;
      } on CollectionPurchaseException catch (e) {
        if (!e.isTransient) rethrow;
        lastTransient = e;
      }
    }
    // Every try went unanswered: the reader is told the payment went
    // through and the pair stays persisted for the next start.
    if (lastTransient != null) {
      debugPrint('[CollectionPurchase] claim unanswered: $lastTransient');
    }
    return const CollectionClaimPending();
  }

  /// Matches this account's store purchases the ledger has not seen yet.
  Future<CollectionReconcileResult> reconcile(
    CollectionSalesChannel channel,
  ) async {
    final reply = await _post({
      'action': 'reconcile',
      'channel': channel.apiValue,
    });
    final json = _map(reply.body);
    final granted = json['granted'];
    return CollectionReconcileResult(
      granted: [
        if (granted is List)
          for (final item in granted) ?CollectionPurchaseRef.fromJson(item),
      ],
      credits: _int(json['credits']) ?? 0,
    );
  }
}

final collectionPurchaseClientProvider = Provider<CollectionPurchaseClient>(
  (ref) => CollectionPurchaseClient(),
);

String? _text(Object? value) {
  if (value == null) return null;
  final s = value.toString().trim();
  return s.isEmpty ? null : s;
}

int? _int(Object? value) => switch (value) {
  int v => v,
  num v => v.toInt(),
  String v => int.tryParse(v.trim()),
  _ => null,
};
