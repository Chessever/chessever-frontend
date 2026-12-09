/// How an author offers their own collection and who may take its PGN off
/// the board (CONTRACT §8, §10 and §11), as the phone's Library publishing
/// screen reads and sets it.
///
/// Library publication never writes these (§2.5). They are read and set on
/// the console route for that one collection, `GET` / `PATCH
/// /api/superadmin/collections/:id`, plus `GET .../:id/games` for each
/// game's copy level, through the same gamebase proxy and member bearer as
/// the rest of the app. Gamebase decides who may set what: the owning
/// publisher on their own book, a superadmin on any.
///
/// Copy edits and offer edits are sent as separate PATCHes: a body holding
/// only `copyRules`, `gameCopy` and/or `gameAccess` keeps a published book
/// published (§10.2), while a mode or price change sends it back to review
/// (§11.3).
/// Ported from the desktop app's `collection_offer_publisher.dart` and the
/// console's per-game control (`superadmin-collections.ts`).
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/repository/gamebase/gamebase_connection.dart';

// ---------------------------------------------------------------------------
// The price ladder (CONTRACT §1)
// ---------------------------------------------------------------------------

/// The ladder's rungs: tier 1 ($9.99) to tier 40 ($399.99).
const int kCollectionLadderTiers = 40;

bool isCollectionLadderTier(int? tier) =>
    tier != null && tier >= 1 && tier <= kCollectionLadderTiers;

/// `999 + (t-1)*1000` US cents.
int collectionTierUsdCents(int tier) => 999 + (tier - 1) * 1000;

/// "$29.99" for tier 3.
String collectionTierLabel(int tier) {
  final cents = collectionTierUsdCents(tier);
  return '\$${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
}

// ---------------------------------------------------------------------------
// Wire shapes
// ---------------------------------------------------------------------------

/// The wire value of a copy level (`"full"`, `"moves"`, `"none"`).
String collectionCopyLevelWire(CollectionCopyLevel level) => level.name;

Map<String, bool> _groupJson(CollectionGroupRule rule) => {
  'free': rule.free,
  'premium': rule.premium,
  'buyers': rule.buyers,
};

/// `copyRules` as gamebase takes it: the whole object, both sub-objects,
/// all six booleans, the collection's `analysis` (`none` is not a
/// collection level and is sent as `full`), and the §12 top switch
/// (`access`) with its `scope` — always sent, so a restricted book keeps
/// its stored groups, scope and analysis exactly as they were.
Map<String, Object> collectionCopyRulesJson(CollectionCopyRules rules) => {
  'access': rules.access.apiValue,
  'scope': rules.scope.apiValue,
  'copy': _groupJson(rules.copy),
  'save': _groupJson(rules.save),
  'analysis': rules.analysis == CollectionCopyLevel.moves ? 'moves' : 'full',
};

/// The PATCH body for a copy-rules change: `copyRules` and nothing else.
Map<String, Object?> collectionCopyRulesBody(CollectionCopyRules rules) => {
  'copyRules': collectionCopyRulesJson(rules),
};

/// Gamebase takes at most this many `gameCopy` entries in one PATCH.
const int kGameCopyMaxEntries = 500;

/// The PATCH bodies giving every game of [gameIds] one copy level: each
/// `{gameCopy: {<id>: level}}` with at most [kGameCopyMaxEntries] entries.
/// A null [level] is "Book default": it removes the game's entry so it
/// follows the collection again. Duplicate and empty ids are dropped.
List<Map<String, Object?>> collectionGameCopyBodies(
  Iterable<String> gameIds,
  CollectionCopyLevel? level,
) {
  final ids = <String>{
    for (final id in gameIds)
      if (id.trim().isNotEmpty) id,
  }.toList();
  final wire = level == null ? null : collectionCopyLevelWire(level);
  return [
    for (var start = 0; start < ids.length; start += kGameCopyMaxEntries)
      {
        'gameCopy': <String, Object?>{
          for (final id in ids.skip(start).take(kGameCopyMaxEntries)) id: wire,
        },
      },
  ];
}

/// The wire value of a per-game access (`"restricted"`, `"buyers"` or
/// `"everyone"`, CONTRACT §12).
String collectionGameAccessWire(CollectionGameAccess access) => access.apiValue;

/// Gamebase takes at most this many `gameAccess` entries in one PATCH.
const int kGameAccessMaxEntries = 500;

/// The PATCH bodies giving every game of [gameIds] one access: each
/// `{gameAccess: {<id>: access}}` with at most [kGameAccessMaxEntries]
/// entries. A null [access] removes the game's entry (which then reads
/// as restricted). Duplicate and empty ids are dropped.
List<Map<String, Object?>> collectionGameAccessBodies(
  Iterable<String> gameIds,
  CollectionGameAccess? access,
) {
  final ids = <String>{
    for (final id in gameIds)
      if (id.trim().isNotEmpty) id,
  }.toList();
  final wire = access == null ? null : collectionGameAccessWire(access);
  return [
    for (var start = 0; start < ids.length; start += kGameAccessMaxEntries)
      {
        'gameAccess': <String, Object?>{
          for (final id in ids.skip(start).take(kGameAccessMaxEntries))
            id: wire,
        },
      },
  ];
}

/// The PATCH body for a mode or price change: the offer triple only.
Map<String, Object?> collectionOfferBody(CollectionOfferSettings settings) => {
  'access': settings.mode.apiValue,
  'priceTier': settings.sentPriceTier,
  'premiumPriceTier': settings.sentPremiumPriceTier,
};

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

/// Every mode an author can choose, in the order the screen lists them.
const List<CollectionMode> kCollectionOfferModes = [
  CollectionMode.free,
  CollectionMode.premium,
  CollectionMode.premiumOrPaid,
  CollectionMode.paid,
  CollectionMode.paidDiscount,
];

/// A collection's offer and copy rules as the console reads them.
@immutable
class CollectionOfferSettings {
  const CollectionOfferSettings({
    required this.mode,
    this.priceTier,
    this.premiumPriceTier,
    this.copyRules = const CollectionCopyRules(),
    this.paidEnabled = false,
    this.status,
  });

  final CollectionMode mode;

  /// The ladder tier readers pay. Only a sold mode has one.
  final int? priceTier;

  /// The exclusive Premium price. Only [CollectionMode.paidDiscount].
  final int? premiumPriceTier;

  final CollectionCopyRules copyRules;

  /// Whether gamebase sells collections at all (`COLLECTIONS_PAID_ENABLED`).
  final bool paidEnabled;

  /// The book's status as the console saw it (`draft`, `published`, …).
  final String? status;

  bool get isPublished => status == 'published';

  /// Reads the console's collection detail (`mode`, `priceTier`,
  /// `premiumPriceTier`, `paidEnabled`, `copyRules`). A server from before
  /// the modes sends `access` only.
  factory CollectionOfferSettings.fromConsoleJson(Map<String, dynamic> json) {
    final mode =
        CollectionMode.tryParse(json['mode']) ??
        CollectionMode.tryParse(json['accessOverride']) ??
        CollectionMode.tryParse(json['access']) ??
        CollectionMode.premium;
    int? tier(Object? raw) {
      final value = raw is num ? raw.toInt() : null;
      return isCollectionLadderTier(value) ? value : null;
    }

    return CollectionOfferSettings(
      mode: mode,
      priceTier: mode.isPaid ? tier(json['priceTier']) : null,
      premiumPriceTier: mode.hasPremiumPrice
          ? tier(json['premiumPriceTier'])
          : null,
      copyRules:
          CollectionCopyRules.fromJson(json['copyRules']) ??
          const CollectionCopyRules(),
      paidEnabled: json['paidEnabled'] == true,
      status: json['status'] is String ? json['status'] as String : null,
    );
  }

  CollectionOfferSettings copyWith({
    CollectionMode? mode,
    int? Function()? priceTier,
    int? Function()? premiumPriceTier,
    CollectionCopyRules? copyRules,
  }) => CollectionOfferSettings(
    mode: mode ?? this.mode,
    priceTier: priceTier == null ? this.priceTier : priceTier(),
    premiumPriceTier: premiumPriceTier == null
        ? this.premiumPriceTier
        : premiumPriceTier(),
    copyRules: copyRules ?? this.copyRules,
    paidEnabled: paidEnabled,
    status: status,
  );

  /// The tiers this offer actually sends: a mode keeps only the prices it
  /// has, so switching from a sold mode to Premium clears them.
  int? get sentPriceTier => mode.isPaid ? priceTier : null;
  int? get sentPremiumPriceTier =>
      mode.hasPremiumPrice ? premiumPriceTier : null;

  /// What is wrong with the offer, in the author's words, or null. Mirrors
  /// gamebase's `invalid_offer` check so nothing is sent that it refuses.
  String? get problem {
    if (mode.isPaid && !paidEnabled) {
      return 'Selling collections is not open yet. Choose Free or Premium.';
    }
    if (mode.isPaid && !isCollectionLadderTier(priceTier)) {
      return 'Choose a price.';
    }
    if (mode.hasPremiumPrice) {
      final premium = premiumPriceTier;
      if (!isCollectionLadderTier(premium)) return 'Choose the Premium price.';
      if (premium! >= priceTier!) {
        return 'The Premium price must be lower than the price.';
      }
    }
    return null;
  }

  /// Whether [other] offers the book the same way (mode and prices).
  bool sameOfferAs(CollectionOfferSettings other) =>
      other.mode == mode &&
      other.sentPriceTier == sentPriceTier &&
      other.sentPremiumPriceTier == sentPremiumPriceTier;
}

extension CollectionModeOffer on CollectionMode {
  /// Only [CollectionMode.paidDiscount] has an exclusive Premium price.
  bool get hasPremiumPrice => this == CollectionMode.paidDiscount;
}

/// One game of the book as the console lists it, with its copy level and
/// (CONTRACT §12) who may copy it.
@immutable
class CollectionCopyGame {
  const CollectionCopyGame({
    required this.id,
    required this.label,
    required this.copy,
    this.override,
    this.access = CollectionGameAccess.restricted,
    this.accessOverride,
  });

  /// `collection_game.id`, the key of `gameCopy` and `gameAccess`.
  final String id;

  /// "Carlsen – Caruana, 1-0".
  final String label;

  /// The level the game has now (its own, else the book's).
  final CollectionCopyLevel copy;

  /// The game's own level, or null when it follows the book.
  final CollectionCopyLevel? override;

  /// Who may copy this game now (its own `gameAccess` entry, else
  /// restricted: a missing entry never opens a game).
  final CollectionGameAccess access;

  /// The game's own `gameAccess` entry, or null when it has none.
  final CollectionGameAccess? accessOverride;

  /// Null for a row with no id, or when the server sent neither a copy
  /// level (`copy` / `copyOverride`) nor an access (`access` /
  /// `accessOverride`): an older gamebase, which shows no control then.
  /// A row with only one of the two keeps the other at its default: an
  /// access-only row's copy level is `none` until the server sends one —
  /// never a permissive default (CONTRACT §12).
  static CollectionCopyGame? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.trim().isEmpty) return null;
    final override = CollectionCopyLevel.parse(json['copyOverride']);
    final copy = CollectionCopyLevel.parse(json['copy']);
    final accessOverride = CollectionGameAccess.tryParse(
      json['accessOverride'],
    );
    final access = CollectionGameAccess.tryParse(json['access']);
    if (override == null &&
        copy == null &&
        accessOverride == null &&
        access == null) {
      return null;
    }
    String name(Object? side) {
      final raw = side is Map ? side['name'] : null;
      final text = raw is String ? raw.trim() : '';
      return text.isEmpty ? '?' : text;
    }

    final result = json['result'] is String
        ? (json['result'] as String).trim()
        : '';
    final kind = json['entryKind'];
    final players = '${name(json['white'])} – ${name(json['black'])}';
    final label = kind == 'diagram'
        ? 'Diagram'
        : kind == 'text'
        ? 'Text'
        : result.isEmpty || result == '*'
        ? players
        : '$players, $result';
    return CollectionCopyGame(
      id: id,
      label: label,
      copy: override ?? copy ?? CollectionCopyLevel.none,
      override: override,
      access: accessOverride ?? access ?? CollectionGameAccess.restricted,
      accessOverride: accessOverride,
    );
  }

  /// This game after [level] was written (null: back to the book's).
  CollectionCopyGame withOverride(
    CollectionCopyLevel? level,
    CollectionCopyLevel bookLevel,
  ) => CollectionCopyGame(
    id: id,
    label: label,
    copy: level ?? bookLevel,
    override: level,
    access: access,
    accessOverride: accessOverride,
  );

  /// This game after [access] was written for it (null: no entry, which
  /// reads as restricted).
  CollectionCopyGame withAccessOverride(CollectionGameAccess? access) =>
      CollectionCopyGame(
        id: id,
        label: label,
        copy: copy,
        override: override,
        access: access ?? CollectionGameAccess.restricted,
        accessOverride: access,
      );
}

/// The console refused or could not be reached.
class CollectionCopySettingsException implements Exception {
  const CollectionCopySettingsException(
    this.message, {
    this.code,
    this.statusCode,
  });

  final String message;
  final String? code;
  final int? statusCode;

  /// The account cannot set these at all (not the owner).
  bool get notAllowed =>
      code == 'not_superadmin' || code == 'forbidden' || statusCode == 403;

  /// This build's proxy or server does not carry the route yet.
  bool get unavailable =>
      code == 'route_not_allowed' ||
      code == 'method_not_allowed' ||
      code == 'not_configured';

  @override
  String toString() =>
      'CollectionCopySettingsException($code, $statusCode): $message';
}

/// The author's words for a console refusal.
CollectionCopySettingsException collectionCopySettingsErrorFrom(
  int? statusCode,
  Object? payload, {
  required bool saving,
}) {
  final raw = payload is Map ? payload['error'] : null;
  final code = raw is String
      ? raw
      : raw is Map
      ? raw['code']?.toString()
      : null;
  final said = raw is Map ? raw['message'] : null;
  final message = switch (code) {
    'route_not_allowed' || 'method_not_allowed' =>
      'This is not available in the app yet. Set it at chessever.com/account.',
    'not_superadmin' =>
      'Your account cannot set this yet. Ask ChessEver to make you a '
          'publisher.',
    'forbidden_field' =>
      saving
          ? 'ChessEver sets the mode and price of this collection for now. '
                'Nothing else was changed.'
          : 'ChessEver sets how this collection is offered for now.',
    'paid_disabled' =>
      'Selling collections is not open yet. Choose Free or Premium.',
    'invalid_offer' =>
      said is String && said.trim().isNotEmpty
          ? said.trim()
          : 'Check the prices: the Premium price must be lower.',
    'taken_down' =>
      'ChessEver took this collection down. Ask ChessEver to restore it.',
    _ => switch (statusCode) {
      401 => 'Your session expired. Sign in again to continue.',
      403 => 'You do not have permission to change this collection.',
      404 => 'This collection is not on ChessEver yet. Save it first.',
      400 || 422 =>
        said is String && said.trim().isNotEmpty && said.length <= 240
            ? said.trim()
            : "ChessEver couldn't accept these settings.",
      _ =>
        saving
            ? "Couldn't save. Your choices are still here. Retry when "
                  'connected.'
            : "Couldn't load these settings. Retry when connected.",
    },
  };
  return CollectionCopySettingsException(
    message,
    code: code,
    statusCode: statusCode,
  );
}

// ---------------------------------------------------------------------------
// Client
// ---------------------------------------------------------------------------

/// One console request: [path] below `/api/superadmin/collections/<id>`
/// ('' or '/games'). Answers the decoded envelope.
typedef CollectionConsoleRequest =
    Future<Map<String, dynamic>?> Function({
      required String method,
      required String bookId,
      required String path,
      Map<String, Object?>? body,
      Map<String, Object>? query,
    });

class CollectionCopySettingsClient {
  CollectionCopySettingsClient({required this.request});

  /// Sends one console request (a stand-in in tests).
  final CollectionConsoleRequest request;

  static final RegExp _id = RegExp(r'^[0-9a-fA-F-]{36}$');

  /// The games list's largest page.
  static const int gamesPageSize = 200;

  Future<CollectionOfferSettings> load(String bookId) async {
    final data = await _send(bookId, 'GET', '');
    if (data is! Map) {
      throw const CollectionCopySettingsException(
        "Couldn't read this collection's settings.",
      );
    }
    return CollectionOfferSettings.fromConsoleJson(
      Map<String, dynamic>.from(data),
    );
  }

  /// Every game of the book, page by page, with its copy level.
  Future<List<CollectionCopyGame>> loadGames(String bookId) async {
    final games = <CollectionCopyGame>[];
    var offset = 0;
    while (true) {
      final data = await _send(
        bookId,
        'GET',
        '/games',
        query: {'limit': gamesPageSize, 'offset': offset},
      );
      final items = data is Map ? data['items'] : null;
      if (items is! List) break;
      for (final item in items) {
        if (item is! Map) continue;
        final game = CollectionCopyGame.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (game != null) games.add(game);
      }
      offset += items.length;
      final total = data is Map && data['total'] is num
          ? (data['total'] as num).toInt()
          : offset;
      if (items.isEmpty || offset >= total) break;
    }
    return games;
  }

  /// Sends only `copyRules`: the book stays published (§10.2).
  Future<void> saveCopyRules(String bookId, CollectionCopyRules rules) =>
      _send(bookId, 'PATCH', '', body: collectionCopyRulesBody(rules));

  /// Sends only the offer triple: a published book goes back to review.
  Future<void> saveOffer(String bookId, CollectionOfferSettings settings) {
    final problem = settings.problem;
    if (problem != null) {
      throw CollectionCopySettingsException(problem, code: 'invalid_offer');
    }
    return _send(bookId, 'PATCH', '', body: collectionOfferBody(settings));
  }

  /// Gives every game of [gameIds] [level] (null: the book default), at
  /// most [kGameCopyMaxEntries] games per PATCH.
  Future<void> setGameCopy(
    String bookId,
    Iterable<String> gameIds,
    CollectionCopyLevel? level,
  ) async {
    for (final body in collectionGameCopyBodies(gameIds, level)) {
      await _send(bookId, 'PATCH', '', body: body);
    }
  }

  /// Gives every game of [gameIds] [access] (null: no entry, restricted),
  /// at most [kGameAccessMaxEntries] games per PATCH.
  Future<void> setGameAccess(
    String bookId,
    Iterable<String> gameIds,
    CollectionGameAccess? access,
  ) async {
    for (final body in collectionGameAccessBodies(gameIds, access)) {
      await _send(bookId, 'PATCH', '', body: body);
    }
  }

  Future<Object?> _send(
    String bookId,
    String method,
    String path, {
    Map<String, Object?>? body,
    Map<String, Object>? query,
  }) async {
    if (!_id.hasMatch(bookId)) {
      throw const CollectionCopySettingsException(
        'Save the collection first, then choose who may copy it.',
        code: 'no_book',
      );
    }
    try {
      final envelope = await request(
        method: method,
        bookId: bookId,
        path: path,
        body: body,
        query: query,
      );
      return envelope?['data'];
    } on DioException catch (error) {
      throw collectionCopySettingsErrorFrom(
        error.response?.statusCode,
        error.response?.data,
        saving: method == 'PATCH',
      );
    }
  }
}

final collectionCopySettingsClientProvider =
    Provider<CollectionCopySettingsClient>((ref) {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 60),
        ),
      );
      ref.onDispose(() => dio.close());
      final connection = GamebaseConnection();
      return CollectionCopySettingsClient(
        request:
            ({
              required method,
              required bookId,
              required path,
              body,
              query,
            }) async {
              String? token;
              try {
                token =
                    Supabase.instance.client.auth.currentSession?.accessToken;
              } catch (_) {}
              if (token == null || token.isEmpty) {
                throw const CollectionCopySettingsException(
                  'Sign in to change who may copy this collection.',
                  code: 'not_configured',
                );
              }
              if (connection.baseUrl.isEmpty) {
                throw const CollectionCopySettingsException(
                  'This is not available in this environment yet.',
                  code: 'not_configured',
                );
              }
              final response = await dio.request<Map<String, dynamic>>(
                '${connection.baseUrl}/api/superadmin/collections/'
                '${Uri.encodeComponent(bookId)}$path',
                data: body,
                queryParameters: query,
                options: Options(
                  method: method,
                  followRedirects: false,
                  headers: {
                    ...connection.headers,
                    'Authorization': 'Bearer $token',
                  },
                ),
              );
              return response.data;
            },
      );
    });
