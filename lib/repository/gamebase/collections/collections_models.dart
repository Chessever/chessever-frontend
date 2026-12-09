import 'package:chessever2/repository/library/library_game_event.dart';
import 'package:flutter/foundation.dart';

/// Models for the gamebase Collections API (`/api/collections…`): curated
/// sets of annotated games from a tournament, a book or an analysis.
/// The ChessEver team uploads them in the chessever.com admin
/// console (Content > Collections); the app only reads published ones.
///
/// Every parser here tolerates nulls, wrong scalar types and unknown keys, so
/// a field the backend adds later (or leaves null) never breaks the list.

/// What a collection holds.
enum CollectionKind {
  /// Annotated games from one tournament.
  event,

  /// The games of a book.
  book,

  /// An author's selected analysis games.
  analysis;

  String get apiValue => name;

  static CollectionKind parse(Object? raw) =>
      switch (raw?.toString().trim().toLowerCase()) {
        'book' => CollectionKind.book,
        'analysis' => CollectionKind.analysis,
        _ => CollectionKind.event,
      };
}

/// Who may read a collection's games.
enum CollectionAccess {
  /// Everyone.
  free,

  /// Premium subscribers only; everyone else sees the cover, the credits and
  /// the table of contents, and the paywall.
  premium;

  /// The value the server applies when a row has none of its own: every
  /// collection, book or event, is Premium (gamebase 1.16.0). An unknown value
  /// reads as Premium too, so a later server value never opens a collection
  /// by accident. [kind] is kept for callers; it no longer decides.
  static CollectionAccess parse(Object? raw, [CollectionKind? kind]) {
    return switch (raw?.toString().trim().toLowerCase()) {
      'free' => CollectionAccess.free,
      _ => CollectionAccess.premium,
    };
  }
}

/// Who may read a collection, as the server's `offer.mode` says it (gamebase
/// 1.17.0, Trello #1457). The legacy [CollectionAccess] only knows free and
/// Premium; a paid collection reads as Premium there, so an old build never
/// opens one by accident.
enum CollectionMode {
  /// Everyone, with no popup.
  free,

  /// Premium members, or a watched ad. The default.
  premium,

  /// Premium members read it; everyone else may buy it at one price, or
  /// subscribe (CONTRACT §11.1). Never opened by an ad.
  premiumOrPaid,

  /// Buyers only, at one price, Premium members included.
  paid,

  /// Buyers only, with a lower price for Premium members.
  paidDiscount;

  /// The wire value (`premium_or_paid`, `paid_discount`).
  String get apiValue => switch (this) {
    CollectionMode.premiumOrPaid => 'premium_or_paid',
    CollectionMode.paidDiscount => 'paid_discount',
    _ => name,
  };

  /// Sold separately: it has a price, a buyer keeps it, and an ad never
  /// opens it. [premiumOrPaid] is one of these, but a Premium subscriber
  /// reads it without buying ([includedWithPremium]).
  bool get isPaid =>
      this == CollectionMode.paid ||
      this == CollectionMode.paidDiscount ||
      this == CollectionMode.premiumOrPaid;

  /// A Premium subscription opens it with nothing to pay.
  bool get includedWithPremium => this == CollectionMode.premiumOrPaid;

  /// Null for a value this build does not know: the caller keeps the legacy
  /// access, which reads anything unknown as Premium.
  static CollectionMode? tryParse(Object? raw) =>
      switch (raw?.toString().trim().toLowerCase()) {
        'free' => CollectionMode.free,
        'premium' => CollectionMode.premium,
        'premium_or_paid' => CollectionMode.premiumOrPaid,
        'paid' => CollectionMode.paid,
        'paid_discount' => CollectionMode.paidDiscount,
        _ => null,
      };
}

/// One rung of the price ladder: tier n costs `999 + (n-1)*1000` US cents,
/// sold as the store product `col_<cents padded to 4>`. The server names
/// all three; the app never computes a price.
@immutable
class CollectionPrice {
  const CollectionPrice({
    required this.tier,
    required this.productId,
    required this.usdCents,
  });

  final int tier;
  final String productId;
  final int usdCents;

  /// "$29.99": the list price in US dollars, for the catalog's plain text.
  /// The buy popup shows the store's own localized price instead.
  String get usdText {
    final dollars = usdCents ~/ 100;
    final cents = (usdCents % 100).toString().padLeft(2, '0');
    return '\$$dollars.$cents';
  }

  /// Null unless every field is present and sane.
  static CollectionPrice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final tier = _nullableInt(raw['tier']);
    final productId = _nullableString(raw['productId']);
    final cents = _nullableInt(raw['usdCents']);
    if (tier == null || productId == null || cents == null || cents <= 0) {
      return null;
    }
    return CollectionPrice(tier: tier, productId: productId, usdCents: cents);
  }

  @override
  bool operator ==(Object other) =>
      other is CollectionPrice &&
      other.tier == tier &&
      other.productId == productId &&
      other.usdCents == usdCents;

  @override
  int get hashCode => Object.hash(tier, productId, usdCents);
}

/// What a collection costs and to whom (`offer` on summaries and details
/// read with `offers=<channel>`). The same for every viewer.
@immutable
class CollectionOffer {
  const CollectionOffer({required this.mode, this.price, this.premiumPrice});

  final CollectionMode mode;

  /// The full price; null unless [mode] is paid.
  final CollectionPrice? price;

  /// The Premium members' price; null unless [mode] is
  /// [CollectionMode.paidDiscount].
  final CollectionPrice? premiumPrice;

  /// Null when there is no offer, or its mode is one this build does not
  /// know (the legacy access then decides, reading it as Premium).
  static CollectionOffer? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final mode = CollectionMode.tryParse(raw['mode']);
    if (mode == null) return null;
    return CollectionOffer(
      mode: mode,
      price: mode.isPaid ? CollectionPrice.fromJson(raw['price']) : null,
      premiumPrice: mode == CollectionMode.paidDiscount
          ? CollectionPrice.fromJson(raw['premiumPrice'])
          : null,
    );
  }
}

/// Which price the server would charge this viewer (detail only). A display
/// hint: the purchase function decides the price.
enum CollectionViewerPrice {
  full,
  premium;

  static CollectionViewerPrice? tryParse(Object? raw) =>
      switch (raw?.toString().trim().toLowerCase()) {
        'full' => CollectionViewerPrice.full,
        'premium' => CollectionViewerPrice.premium,
        _ => null,
      };
}

/// Which readers may do one thing with a collection's games (one half of
/// [CollectionCopyRules]). A reader in several groups may when any of them
/// may. A field the server leaves out keeps the default: nobody (CONTRACT
/// §12 — a book with no stored rules never opens copy or save by default).
@immutable
class CollectionGroupRule {
  const CollectionGroupRule({
    this.free = false,
    this.premium = false,
    this.buyers = false,
  });

  /// Every other signed-in reader who can read the collection.
  final bool free;

  /// Readers with a Premium subscription (a rewarded session counts as free).
  final bool premium;

  /// Readers who bought the collection.
  final bool buyers;

  /// The default when the collection sets nothing: nobody may copy or
  /// save through this rule (CONTRACT §12, restricted by default).
  static const CollectionGroupRule none = CollectionGroupRule();

  /// Buyers only, for callers that offer it as an explicit choice. Never a
  /// default: a rule nobody set is [none].
  static const CollectionGroupRule buyersOnly = CollectionGroupRule(
    buyers: true,
  );

  /// Only a real `true` or `false` counts; anything else keeps the default.
  static CollectionGroupRule fromJson(Object? raw) {
    if (raw is! Map) return none;
    bool read(String key, bool fallback) =>
        raw[key] is bool ? raw[key] as bool : fallback;
    return CollectionGroupRule(
      free: read('free', false),
      premium: read('premium', false),
      buyers: read('buyers', false),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CollectionGroupRule &&
      other.free == free &&
      other.premium == premium &&
      other.buyers == buyers;

  @override
  int get hashCode => Object.hash(free, premium, buyers);
}

/// What a copy of a collection game holds (contract section 10): what Copy
/// PGN, share, export, save to Library and like carry off the board. The
/// same for every reader; who may copy or save at all is section 8's
/// [Collection.canCopy] and [Collection.canSave].
enum CollectionCopyLevel {
  /// The game as published: moves, comments, variations, NAGs.
  full,

  /// The headers and the main line only (`movesOnlyPgn`).
  moves,

  /// Nothing: copy and save are off for this game for every reader.
  none;

  /// `"full"`, `"moves"` or `"none"`; null for anything else (a server
  /// that does not say, or a level this build does not know).
  static CollectionCopyLevel? parse(Object? raw) =>
      switch (raw is String ? raw.trim().toLowerCase() : null) {
        'full' => CollectionCopyLevel.full,
        'moves' => CollectionCopyLevel.moves,
        'none' => CollectionCopyLevel.none,
        _ => null,
      };
}

/// Whether a collection's PGN may leave the board at all (CONTRACT §12):
/// `copyRules.access`. Every collection is [restricted] until its owner
/// opens it; a value that is missing, null or one this build does not know
/// reads as [restricted], so nothing ever opens by accident.
enum CollectionPgnAccess {
  /// Nobody but the owner and ChessEver copies, exports or saves the games.
  restricted,

  /// The copy groups (or each game's [CollectionGameAccess]) decide.
  open;

  String get apiValue => switch (this) {
    CollectionPgnAccess.restricted => 'restricted',
    CollectionPgnAccess.open => 'open',
  };

  static CollectionPgnAccess parse(Object? raw) =>
      (raw is String ? raw.trim().toLowerCase() : null) == 'open'
      ? CollectionPgnAccess.open
      : CollectionPgnAccess.restricted;
}

/// What decides who may copy an open collection (`copyRules.scope`): its
/// copy groups ([collection]) or each game's own [CollectionGameAccess]
/// ([perGame]). Missing or unknown reads as [collection].
enum CollectionCopyScope {
  collection,
  perGame;

  /// The wire value. Writers must emit `"perGame"` (camelCase); readers
  /// accept any case ([parse] lowercases).
  String get apiValue => switch (this) {
    CollectionCopyScope.collection => 'collection',
    CollectionCopyScope.perGame => 'perGame',
  };

  static CollectionCopyScope parse(Object? raw) =>
      (raw is String ? raw.trim().toLowerCase() : null) == 'pergame'
      ? CollectionCopyScope.perGame
      : CollectionCopyScope.collection;
}

/// Who may copy one game of a collection whose scope is
/// [CollectionCopyScope.perGame] (`metadata.gameAccess`, CONTRACT §12). A
/// game with no entry is [restricted].
enum CollectionGameAccess {
  /// Nobody but the owner and ChessEver.
  restricted,

  /// Readers who bought the collection.
  buyers,

  /// Every reader who can read the collection.
  everyone;

  String get apiValue => switch (this) {
    CollectionGameAccess.restricted => 'restricted',
    CollectionGameAccess.buyers => 'buyers',
    CollectionGameAccess.everyone => 'everyone',
  };

  /// Null for anything that is not one of the three wire values.
  static CollectionGameAccess? tryParse(Object? raw) =>
      switch (raw is String ? raw.trim().toLowerCase() : null) {
        'restricted' => CollectionGameAccess.restricted,
        'buyers' => CollectionGameAccess.buyers,
        'everyone' => CollectionGameAccess.everyone,
        _ => null,
      };
}

/// Who may copy a collection's games (Copy PGN, share or export the PGN)
/// and who may save them (like, save to Library): `copyRules` on a detail,
/// with the server's defaults filled in. The app shows it; what this reader
/// may do is the server's answer ([Collection.canCopy], [Collection.canSave]).
///
/// [access] is the top switch (CONTRACT §12): while it is restricted the
/// groups and [scope] are kept but nobody else copies or saves.
@immutable
class CollectionCopyRules {
  const CollectionCopyRules({
    this.copy = CollectionGroupRule.none,
    this.save = CollectionGroupRule.none,
    this.analysis = CollectionCopyLevel.full,
    this.access = CollectionPgnAccess.restricted,
    this.scope = CollectionCopyScope.collection,
  });

  final CollectionGroupRule copy;
  final CollectionGroupRule save;

  /// What a copy of a game with no level of its own holds: `full` or
  /// `moves` (`none` is not a collection level, and reads as `full`).
  final CollectionCopyLevel analysis;

  /// Whether the PGN may leave the board at all. Restricted by default.
  final CollectionPgnAccess access;

  /// The copy groups or each game's access decide (only when [isOpen]).
  final CollectionCopyScope scope;

  bool get isOpen => access == CollectionPgnAccess.open;

  /// Open, and each game says who may copy it.
  bool get isPerGame => isOpen && scope == CollectionCopyScope.perGame;

  /// Null when the server sent no rules (an older gamebase, or a list row).
  static CollectionCopyRules? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return CollectionCopyRules(
      copy: CollectionGroupRule.fromJson(raw['copy']),
      save: CollectionGroupRule.fromJson(raw['save']),
      analysis:
          CollectionCopyLevel.parse(raw['analysis']) ==
              CollectionCopyLevel.moves
          ? CollectionCopyLevel.moves
          : CollectionCopyLevel.full,
      access: CollectionPgnAccess.parse(raw['access']),
      scope: CollectionCopyScope.parse(raw['scope']),
    );
  }

  CollectionCopyRules copyWith({
    CollectionGroupRule? copy,
    CollectionGroupRule? save,
    CollectionCopyLevel? analysis,
    CollectionPgnAccess? access,
    CollectionCopyScope? scope,
  }) => CollectionCopyRules(
    copy: copy ?? this.copy,
    save: save ?? this.save,
    analysis: analysis ?? this.analysis,
    access: access ?? this.access,
    scope: scope ?? this.scope,
  );

  @override
  bool operator ==(Object other) =>
      other is CollectionCopyRules &&
      other.copy == copy &&
      other.save == save &&
      other.analysis == analysis &&
      other.access == access &&
      other.scope == scope;

  @override
  int get hashCode => Object.hash(copy, save, analysis, access, scope);
}

/// The copy level of [card] in [collection]: `none` while the collection's
/// PGN is restricted (CONTRACT §12 — restricted wins over the card's own
/// level, so an older server's `copy: "full"` cannot reopen it), else the
/// card's own `copy` (the server's effective level for this viewer), else
/// the collection's `copyRules.analysis`. A card with no level of its own
/// fails closed to `none` in two cases: no rules were sent at all (no
/// verdict — §12), and under a per-game scope (which readers may copy that
/// game is the game's own answer, and a server that does not give it has
/// not opened the game). Collection content with neither a card level nor
/// rules never copies at full by default.
CollectionCopyLevel collectionGameCopyLevel(
  CollectionGameCard card, [
  Collection? collection,
]) {
  final rules = collection?.copyRules;
  if (rules != null && !rules.isOpen) return CollectionCopyLevel.none;
  final own = card.copy;
  if (own != null) return own;
  if (rules == null || rules.isPerGame) return CollectionCopyLevel.none;
  return rules.analysis;
}

/// [collectionGameCopyLevel] for each of [cards], by game id: the map a
/// collection's board resolves each game's copy level from.
Map<String, CollectionCopyLevel> collectionGameCopyLevels(
  Iterable<CollectionGameCard> cards, [
  Collection? collection,
]) => {
  for (final card in cards)
    if (card.id.isNotEmpty) card.id: collectionGameCopyLevel(card, collection),
};

/// What a node of a collection's section tree stands for.
enum CollectionSectionKind {
  /// One round of an event, dated by [CollectionSection.startsOn].
  round,

  /// A stage of an event (e.g. a knockout stage).
  stage,

  /// A part of a book; its chapters are its children.
  part,

  /// A chapter of a book, which may open with an intro text.
  chapter,

  /// A kind this build does not know yet, drawn like a round.
  other;

  static CollectionSectionKind parse(Object? raw) {
    return switch (raw?.toString().trim().toLowerCase()) {
      'round' => CollectionSectionKind.round,
      'stage' => CollectionSectionKind.stage,
      'part' => CollectionSectionKind.part,
      'chapter' => CollectionSectionKind.chapter,
      _ => CollectionSectionKind.other,
    };
  }
}

/// The lock reason (and error code) for a session the server did not
/// accept: none was sent, or it was spent or refused.
const String kCollectionLockAuthRequired = 'auth_required';

/// The lock reason (and error code) for a collection sold separately that
/// this viewer has not bought: the buy popup is the way in.
const String kCollectionLockPurchaseRequired = 'purchase_required';

/// A collections request gamebase refused, carrying its own `error.message`.
///
/// [toString] keeps the HTTP status (" (HTTP 404)") so `userFacingError`
/// still classifies it; the UI never shows this text verbatim.
@immutable
class CollectionsRequestException implements Exception {
  const CollectionsRequestException(this.message, {this.statusCode, this.code});

  final String message;
  final int? statusCode;

  /// The envelope's machine-readable `error.code` ("premium_required",
  /// "auth_required", "access_check_unavailable", ...), when it has one.
  final String? code;

  /// The server kept a Premium collection's games from this viewer: no
  /// entitlement ("premium_required"), or no account to check
  /// ("auth_required"). A reason to show the paywall, never an error.
  bool get isPremiumGate =>
      code == 'premium_required' || code == kCollectionLockAuthRequired;

  /// The gate is the session: none was sent, or the server refused it.
  bool get isSignInGate => code == kCollectionLockAuthRequired;

  /// The collection is sold separately and this viewer has not bought it
  /// ("purchase_required"): a reason to show the buy popup, never an error.
  /// It arrives even for a row that carried no `offer` (a Feed row).
  bool get isPurchaseGate => code == kCollectionLockPurchaseRequired;

  /// The server could not reach the entitlement check just now. The viewer
  /// may well be entitled, so this is a retry, not a paywall.
  bool get isAccessCheckUnavailable => code == 'access_check_unavailable';

  @override
  String toString() =>
      statusCode == null ? message : '$message (HTTP $statusCode)';
}

/// The `data` payload of a gamebase `{status, data}` envelope. Throws a
/// [CollectionsRequestException] with the server's own message on
/// `{status: "error"}`, and a [FormatException] on a body that is not an
/// envelope at all. [statusCode] is the HTTP status the body came with.
Object? unwrapCollectionsEnvelope(Object? body, {int? statusCode}) {
  if (body is! Map) {
    throw const FormatException('Unexpected collections response format');
  }
  if (body['status'] == 'error') {
    final error = body['error'];
    final message = error is Map
        ? _nullableString(error['message'])
        : _nullableString(error);
    throw CollectionsRequestException(
      message ?? 'Collections request failed',
      statusCode: statusCode,
      code: error is Map ? _nullableString(error['code']) : null,
    );
  }
  return body['data'];
}

/// One collection: a list row (`CollectionSummary`) or, when read by slug,
/// the full `CollectionDetail` with [about] and the [sections] tree.
@immutable
class Collection {
  const Collection({
    required this.id,
    required this.slug,
    required this.kind,
    required this.title,
    this.subtitle,
    this.author,
    this.authorId,
    this.annotator,
    this.authorBio,
    this.annotatorBio,
    this.coverUrl,
    this.location,
    this.dateStart,
    this.dateEnd,
    this.publisher,
    this.publishedYear,
    this.sortOrder = 0,
    this.publishedAt,
    this.gameCount = 0,
    this.viewCount = 0,
    this.starCount = 0,
    this.sectionCount = 0,
    this.annotatedCount = 0,
    this.plyTotal = 0,
    this.players = const [],
    this.ecos = const [],
    this.contentVersion,
    this.updatedAt,
    this.about,
    this.foreword,
    this.sections = const [],
    this.unsortedCount = 0,
    CollectionAccess? access,
    this.contentLocked,
    this.lockReason,
    this.eventCount = 0,
    this.bookCount,
    this.events = const [],
    this.note,
    this.linkId,
    this.matchedGameCount,
    this.offer,
    this.owned,
    this.viewerPrice,
    this.copyRules,
    this.canCopy = false,
    this.canSave = false,
  }) : access = access ?? CollectionAccess.premium;

  final String id;

  /// The API key of the collection: every read after the list is by slug.
  final String slug;
  final CollectionKind kind;
  final String title;

  /// One line under the title: where and when, or a book's edition.
  final String? subtitle;

  /// The book's author (for an event, whoever the team credits).
  final String? author;

  /// Public catalog identity of the verified author, when supplied by the API.
  final String? authorId;

  /// Who annotated the games.
  final String? annotator;

  /// Optional editorial biographies. Only supplied facts are shown; a
  /// missing biography is never filled with an inferred player identity.
  final String? authorBio;
  final String? annotatorBio;
  final String? coverUrl;

  /// Where an event was played.
  final String? location;
  final DateTime? dateStart;
  final DateTime? dateEnd;

  /// A book's publisher and year.
  final String? publisher;
  final int? publishedYear;

  final int sortOrder;
  final DateTime? publishedAt;
  final int gameCount;
  final int viewCount;
  final int starCount;
  final int sectionCount;
  final int annotatedCount;
  final int plyTotal;

  /// Display names, most games first (at most 50; the Players tab has all).
  final List<String> players;

  /// Distinct ECO codes of the games.
  final List<String> ecos;
  final String? contentVersion;
  final DateTime? updatedAt;

  /// The About tab's text; blank lines separate paragraphs. Detail only.
  final String? about;

  /// A book's foreword, as its author wrote it; blank lines separate
  /// paragraphs. Null when the book has none, and from a server that does
  /// not send one yet. Detail only.
  final String? foreword;

  /// Rounds / stages of an event, parts (holding chapters) / chapters of a
  /// book, ordered by [CollectionSection.orderIndex]. Detail only.
  final List<CollectionSection> sections;

  /// Games that sit in no section. Detail only.
  final int unsortedCount;

  /// Who may read the games: [CollectionAccess.premium] for books unless the
  /// team opened one up.
  final CollectionAccess access;

  /// The server's verdict for this viewer, on a detail read: true when the
  /// games are closed to them (a Premium collection and no verified
  /// entitlement), false when they may read them. Null when the server did
  /// not say (a list row, or a server from before the Premium gate).
  final bool? contentLocked;

  /// Why the server keeps the games from this viewer, when it does (or
  /// could not tell): the code the games route answers with,
  /// "premium_required", "auth_required" (no session, or one it refused),
  /// "access_check_unavailable". Null when the viewer reads the games, and
  /// from a server that does not say.
  final String? lockReason;

  /// The server refused (or never got) this viewer's session: signing in
  /// again is the way in, not waiting for a purchase to sync.
  bool get lockedForSignIn => lockReason == kCollectionLockAuthRequired;

  /// How many real-world events the collection is bound to.
  final int eventCount;

  /// How many published books are bound to this event collection, on a
  /// list row. Null when the server did not say (a server from before the
  /// count, or a book's row): unknown, never "no books".
  final int? bookCount;

  /// The events a book is bound to, in the team's order. Detail only.
  final List<CollectionEventRef> events;

  /// The team's line on why this book belongs to the event it was listed
  /// for (`GET /api/collections/for-event` rows only).
  final String? note;

  /// The binding a `for-event` row came through.
  final String? linkId;

  /// Games studying the selected opening, on a for-opening result.
  final int? matchedGameCount;

  /// What it costs and to whom, from a server that knows paid collections
  /// (`offers=<channel>` was sent). Null from an older server, and on a row
  /// built by the app itself: [mode] then comes from [access].
  final CollectionOffer? offer;

  /// Whether this viewer bought it (detail only): null when the server did
  /// not say, or could not check just now.
  final bool? owned;

  /// Which price the server would charge this viewer (detail only).
  final CollectionViewerPrice? viewerPrice;

  /// Who may copy and who may save the games (detail only), with the
  /// server's defaults filled in. Null from a server that does not say.
  final CollectionCopyRules? copyRules;

  /// Whether this viewer may take a game's PGN out of the board (Copy PGN)
  /// (detail only). False when the server said no, could not tell (null), or
  /// did not say: the board then keeps the PGN in, as it always did.
  final bool canCopy;

  /// Whether this viewer may save a game to their Library (detail only).
  /// False when the server said no, could not tell, or did not say.
  final bool canSave;

  /// The collection's PGN is restricted for every reader (CONTRACT §12):
  /// no rules were sent, or their top switch is not open. No rules is no
  /// verdict — a detail from a server of before §12, or a list row, is
  /// restricted too, so a stray `canCopy: true` cannot reopen it. A missing
  /// access inside sent rules also reads as restricted.
  bool get pgnRestricted => copyRules == null || !copyRules!.isOpen;

  /// Whether this viewer may copy, as the board must honour it: the
  /// server's [canCopy], closed locally while the PGN is restricted (no
  /// rules sent is restricted too). The one effective gate every board
  /// egress path (copy, share, export) goes through.
  bool get effectiveCanCopy => canCopy && !pgnRestricted;

  /// Whether this viewer may save, as the board must honour it:
  /// [effectiveCanSave] never goes beyond copy (a saved game becomes the
  /// reader's own Library row, which they can copy and export), and never
  /// past a restricted PGN, even when an older server says it may.
  bool get effectiveCanSave => canSave && effectiveCanCopy;

  /// Save to Library and like on this collection's board.
  bool get canSaveGames => effectiveCanSave;

  /// Who may read it: the offer's mode, or the legacy [access] without one.
  CollectionMode get mode =>
      offer?.mode ??
      (access == CollectionAccess.free
          ? CollectionMode.free
          : CollectionMode.premium);

  /// Sold separately (paid, paid with a Premium discount, or free with
  /// Premium and sold to everyone else).
  bool get isPaid => mode.isPaid;

  /// The server kept this collection's games from the viewer because they
  /// have not bought it.
  bool get lockedForPurchase => lockReason == kCollectionLockPurchaseRequired;

  /// True for a Premium collection, and for one sold separately (whose
  /// legacy access reads Premium too). Gates switch on [mode] instead.
  bool get isPremium => access == CollectionAccess.premium;

  /// This row with the server's verdict replaced: a lock the app learnt
  /// from a refused read (`purchase_required` on a Feed row), a confirmed
  /// purchase, or the copy and save answers of a later read. Everything else
  /// is kept.
  Collection withVerdict({
    bool? contentLocked,
    String? lockReason,
    bool? owned,
    CollectionCopyRules? copyRules,
    bool? canCopy,
    bool? canSave,
  }) => Collection(
    id: id,
    slug: slug,
    kind: kind,
    title: title,
    subtitle: subtitle,
    author: author,
    authorId: authorId,
    annotator: annotator,
    authorBio: authorBio,
    annotatorBio: annotatorBio,
    coverUrl: coverUrl,
    location: location,
    dateStart: dateStart,
    dateEnd: dateEnd,
    publisher: publisher,
    publishedYear: publishedYear,
    sortOrder: sortOrder,
    publishedAt: publishedAt,
    gameCount: gameCount,
    viewCount: viewCount,
    starCount: starCount,
    sectionCount: sectionCount,
    annotatedCount: annotatedCount,
    plyTotal: plyTotal,
    players: players,
    ecos: ecos,
    contentVersion: contentVersion,
    updatedAt: updatedAt,
    about: about,
    foreword: foreword,
    sections: sections,
    unsortedCount: unsortedCount,
    access: access,
    contentLocked: contentLocked ?? this.contentLocked,
    lockReason: lockReason ?? this.lockReason,
    eventCount: eventCount,
    bookCount: bookCount,
    events: events,
    note: note,
    linkId: linkId,
    matchedGameCount: matchedGameCount,
    offer: offer,
    owned: owned ?? this.owned,
    viewerPrice: viewerPrice,
    copyRules: copyRules ?? this.copyRules,
    canCopy: canCopy ?? this.canCopy,
    canSave: canSave ?? this.canSave,
  );

  factory Collection.fromJson(Map<String, dynamic> json) {
    final id = _string(json['id']);
    final kind = CollectionKind.parse(json['kind']);
    final sections = _maps(
      json['sections'],
    ).map(CollectionSection.fromJson).toList(growable: false);
    final events = [
      for (final e in _maps(json['events'])) ?CollectionEventRef.fromJson(e),
    ];
    final locked = json['contentLocked'];
    return Collection(
      id: id,
      slug: _nullableString(json['slug']) ?? id,
      kind: kind,
      title: _nullableString(json['title']) ?? 'Untitled',
      subtitle: _nullableString(json['subtitle']),
      author: _nullableString(json['author']),
      authorId: _nullableString(json['authorId']),
      annotator: _nullableString(json['annotator']),
      authorBio: _nullableString(json['authorBio']),
      annotatorBio: _nullableString(json['annotatorBio']),
      coverUrl: _nullableString(json['coverUrl']),
      location: _nullableString(json['location']),
      dateStart: _day(json['dateStart']),
      dateEnd: _day(json['dateEnd']),
      publisher: _nullableString(json['publisher']),
      publishedYear: _nullableInt(json['publishedYear']),
      sortOrder: _int(json['sortOrder']),
      publishedAt: _timestamp(json['publishedAt']),
      gameCount: _int(json['gameCount']),
      viewCount: _int(json['viewCount']),
      starCount: _int(json['starCount']),
      sectionCount: _int(json['sectionCount']),
      annotatedCount: _int(json['annotatedCount']),
      plyTotal: _int(json['plyTotal']),
      players: _strings(json['players']),
      ecos: _strings(json['ecos']),
      contentVersion: _nullableString(json['contentVersion']),
      updatedAt: _timestamp(json['updatedAt']),
      about: _nullableString(json['about']),
      foreword: _nullableString(json['foreword']),
      sections: _sortedSections(sections),
      unsortedCount: _int(json['unsortedCount']),
      access: CollectionAccess.parse(json['access'], kind),
      contentLocked: locked == null ? null : _bool(locked),
      lockReason: _nullableString(json['lockReason']),
      eventCount: json.containsKey('eventCount')
          ? _int(json['eventCount'])
          : events.length,
      bookCount: _nullableInt(json['bookCount']),
      events: events,
      note: _nullableString(json['note']),
      linkId: _nullableString(json['linkId']),
      matchedGameCount: _nullableInt(json['matchedGameCount']),
      offer: CollectionOffer.fromJson(json['offer']),
      owned: json['owned'] == null ? null : _bool(json['owned']),
      viewerPrice: CollectionViewerPrice.tryParse(json['viewerPrice']),
      copyRules: CollectionCopyRules.fromJson(json['copyRules']),
      // Only a real true opens the action: null (unchecked) and a missing
      // field keep the board closed, as before the rules existed.
      canCopy: json['canCopy'] == true,
      canSave: json['canSave'] == true,
    );
  }
}

/// How the app opens one of a book's events, as the server resolved it.
enum CollectionEventOpenKind {
  /// A ChessEver broadcast: [CollectionEventOpen.groupBroadcastId], with the
  /// tour to land on when known.
  broadcast,

  /// A broadcast known only by its slug (`tours.slug`).
  broadcastSlug,

  /// A database (TWIC) event, by its PGN Event name, and its Site when the
  /// server knows one (today it binds a database event by name alone, so
  /// the event opens under its name).
  database,

  /// A curated event collection, by its slug.
  collection,
}

/// Where one of a book's events opens (`CollectionEventRef.open`).
@immutable
class CollectionEventOpen {
  const CollectionEventOpen._({
    required this.kind,
    this.groupBroadcastId,
    this.tourId,
    this.slug,
    this.eventName,
    this.site,
  });

  const CollectionEventOpen.broadcast({
    required String groupBroadcastId,
    String? tourId,
  }) : this._(
         kind: CollectionEventOpenKind.broadcast,
         groupBroadcastId: groupBroadcastId,
         tourId: tourId,
       );

  const CollectionEventOpen.broadcastSlug(String slug)
    : this._(kind: CollectionEventOpenKind.broadcastSlug, slug: slug);

  const CollectionEventOpen.database({required String eventName, String? site})
    : this._(
        kind: CollectionEventOpenKind.database,
        eventName: eventName,
        site: site,
      );

  const CollectionEventOpen.collection(String slug)
    : this._(kind: CollectionEventOpenKind.collection, slug: slug);

  final CollectionEventOpenKind kind;
  final String? groupBroadcastId;
  final String? tourId;

  /// [CollectionEventOpenKind.broadcastSlug]'s tour slug, or
  /// [CollectionEventOpenKind.collection]'s collection slug.
  final String? slug;
  final String? eventName;

  /// [CollectionEventOpenKind.database]'s Site; null when the server binds
  /// the event by its name alone.
  final String? site;

  /// Null for a kind this build does not know, or one missing the id it
  /// needs: the row then shows, but does not open.
  static CollectionEventOpen? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = _nullableString(raw['kind'])?.toLowerCase();
    switch (kind) {
      case 'broadcast':
        final group = _nullableString(raw['groupBroadcastId']);
        final tour = _nullableString(raw['tourId']);
        if (group == null && tour == null) return null;
        return CollectionEventOpen.broadcast(
          // A tour id resolves to its group as well (the deep-link resolver
          // probes both), so a row with only the tour still opens.
          groupBroadcastId: group ?? tour!,
          tourId: tour,
        );
      case 'broadcast_slug':
        final slug = _nullableString(raw['slug']);
        return slug == null ? null : CollectionEventOpen.broadcastSlug(slug);
      case 'database':
        final name = _nullableString(raw['eventName']);
        return name == null
            ? null
            : CollectionEventOpen.database(
                eventName: name,
                site: _nullableString(raw['site']),
              );
      case 'collection':
        final slug = _nullableString(raw['slug']);
        return slug == null ? null : CollectionEventOpen.collection(slug);
    }
    return null;
  }
}

/// One real-world event a book is bound to, as its detail lists it.
@immutable
class CollectionEventRef {
  const CollectionEventRef({
    required this.linkId,
    required this.title,
    this.location,
    this.dateStart,
    this.dateEnd,
    this.imageUrl,
    this.note,
    this.open,
  });

  final String linkId;
  final String title;
  final String? location;
  final DateTime? dateStart;
  final DateTime? dateEnd;
  final String? imageUrl;

  /// The team's caption for the binding.
  final String? note;

  /// Null when the server could not resolve the event to anything the app
  /// opens (the row still shows what the book covers).
  final CollectionEventOpen? open;

  /// Null for a row with neither a link id nor a title.
  static CollectionEventRef? fromJson(Map<String, dynamic> json) {
    final title = _nullableString(json['title']);
    final linkId =
        _nullableString(json['linkId']) ?? _nullableString(json['id']);
    if (title == null || linkId == null) return null;
    return CollectionEventRef(
      linkId: linkId,
      title: title,
      location: _nullableString(json['location']),
      dateStart: _day(json['dateStart']),
      dateEnd: _day(json['dateEnd']),
      imageUrl: _nullableString(json['imageUrl']),
      note: _nullableString(json['note']),
      open: CollectionEventOpen.fromJson(json['open']),
    );
  }
}

/// Every identity one event page is known by, as
/// `GET /api/collections/for-event` takes them: the server expands each
/// through its mirror of the broadcast tables, so a re-minted group or a
/// database twin of the same event still finds the books bound to it.
///
/// Values are trimmed, deduplicated and sorted, so two pages naming the same
/// event share one cache entry; each list keeps at most [maxValues] values of
/// at most [maxLength] characters, as the endpoint accepts.
@immutable
class CollectionEventAnchors {
  CollectionEventAnchors({
    Iterable<String?> groups = const [],
    Iterable<String?> tours = const [],
    Iterable<String?> slugs = const [],
    Iterable<String?> events = const [],
    String? site,
    Iterable<String?> collections = const [],
  }) : groups = _clean(groups),
       tours = _clean(tours),
       slugs = _clean(slugs, lower: true),
       events = _clean(events),
       site = _clip(site),
       collections = _clean(collections);

  static const int maxValues = 20;
  static const int maxLength = 200;

  /// Group broadcast ids (`gb_<tourId>` or a data-hub slug).
  final List<String> groups;

  /// Lichess tour ids.
  final List<String> tours;

  /// Tour slugs (lower case, as `game.broadcast_slug` stores them).
  final List<String> slugs;

  /// PGN Event names of database events.
  final List<String> events;

  /// The database event's Site. It does not narrow [events]: a database
  /// event's books match on its Event name alone. The server reads a Lichess
  /// broadcast URL here as that broadcast's slug, so the database twin of a
  /// broadcast finds the books bound to the broadcast.
  final String? site;

  /// Ids of curated event collections.
  final List<String> collections;

  bool get isEmpty =>
      groups.isEmpty &&
      tours.isEmpty &&
      slugs.isEmpty &&
      events.isEmpty &&
      collections.isEmpty;

  /// The query string, each value repeated under its key.
  Map<String, List<String>> toQuery({
    CollectionKind kind = CollectionKind.book,
  }) {
    return {
      if (groups.isNotEmpty) 'group': groups,
      if (tours.isNotEmpty) 'tour': tours,
      if (slugs.isNotEmpty) 'slug': slugs,
      if (events.isNotEmpty) 'event': events,
      if (events.isNotEmpty && site != null) 'site': [site!],
      if (collections.isNotEmpty) 'collection': collections,
      'kind': [kind.apiValue],
    };
  }

  static List<String> _clean(Iterable<String?> raw, {bool lower = false}) {
    final out = <String>{};
    for (final value in raw) {
      var v = _clip(value);
      if (v == null) continue;
      if (lower) v = v.toLowerCase();
      out.add(v);
    }
    final sorted = out.toList()..sort();
    return List.unmodifiable(sorted.take(maxValues));
  }

  static String? _clip(String? value) {
    final v = value?.trim();
    if (v == null || v.isEmpty) return null;
    return v.length > maxLength ? v.substring(0, maxLength) : v;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CollectionEventAnchors &&
          listEquals(groups, other.groups) &&
          listEquals(tours, other.tours) &&
          listEquals(slugs, other.slugs) &&
          listEquals(events, other.events) &&
          site == other.site &&
          listEquals(collections, other.collections);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(groups),
    Object.hashAll(tours),
    Object.hashAll(slugs),
    Object.hashAll(events),
    site,
    Object.hashAll(collections),
  );

  @override
  String toString() => 'CollectionEventAnchors(${toQuery()})';
}

/// The `{books}` payload of `GET /api/collections/for-event`: the published
/// books bound to one event, in the team's order, each with its [note].
List<Collection> collectionsForEventFromJson(Object? data) {
  final items = data is Map ? (data['books'] ?? data['items']) : data;
  return [
    for (final item in _maps(items))
      if (_nullableString(item['id']) != null ||
          _nullableString(item['slug']) != null)
        Collection.fromJson(item),
  ];
}

/// One node of a collection's section tree.
@immutable
class CollectionSection {
  const CollectionSection({
    required this.id,
    required this.kind,
    required this.label,
    this.parentId,
    this.number,
    this.title,
    this.intro,
    this.sourceTag,
    this.startsOn,
    this.startsAt,
    this.orderIndex = 0,
    this.gameCount = 0,
    this.children = const [],
  });

  final String id;
  final String? parentId;
  final CollectionSectionKind kind;

  /// Display label as printed: "Round 5", "Chapter 7", "Part I".
  final String label;

  /// "5", "7", "I", "1.2" as printed.
  final String? number;

  /// "The Pin".
  final String? title;

  /// A chapter's introduction, shown above its games.
  final String? intro;
  final String? sourceTag;

  /// A round's date.
  final DateTime? startsOn;
  final DateTime? startsAt;
  final int orderIndex;

  /// Games directly in this section (not in its children).
  final int gameCount;

  /// Only parts have children (their chapters).
  final List<CollectionSection> children;

  factory CollectionSection.fromJson(Map<String, dynamic> json) {
    final children = _maps(
      json['children'],
    ).map(CollectionSection.fromJson).toList(growable: false);
    final number = _nullableString(json['number']);
    final title = _nullableString(json['title']);
    return CollectionSection(
      id: _string(json['id']),
      parentId: _nullableString(json['parentId']),
      kind: CollectionSectionKind.parse(json['kind']),
      label: _nullableString(json['label']) ?? title ?? number ?? '',
      number: number,
      title: title,
      intro: _nullableString(json['intro']),
      sourceTag: _nullableString(json['sourceTag']),
      startsOn: _day(json['startsOn']),
      startsAt: _timestamp(json['startsAt']),
      orderIndex: _int(json['orderIndex']),
      gameCount: _int(json['gameCount']),
      children: _sortedSections(children),
    );
  }
}

/// One side of a [CollectionGameCard].
@immutable
class CollectionPlayerSide {
  const CollectionPlayerSide({
    required this.name,
    required this.key,
    this.elo,
    this.title,
    this.fed,
    this.fideId,
    this.playerId,
  });

  final String name;

  /// `fide:<id>` or `name:<lower>`; the same key a [CollectionPlayer] has.
  final String key;
  final int? elo;
  final String? title;
  final String? fed;
  final String? fideId;
  final String? playerId;

  /// [fallbackName] stands in for a missing name ("White" / "Black").
  factory CollectionPlayerSide.fromJson(
    Map<String, dynamic> json, {
    String fallbackName = '',
  }) {
    final name = _string(json['name']);
    final fideId = _nullableString(json['fideId']);
    return CollectionPlayerSide(
      name: name.isEmpty ? fallbackName : name,
      key:
          _nullableString(json['key']) ??
          (fideId != null ? 'fide:$fideId' : 'name:${name.toLowerCase()}'),
      elo: _positiveInt(json['elo']),
      title: _nullableString(json['title']),
      fed: _nullableString(json['fed']),
      fideId: fideId,
      playerId: _nullableString(json['playerId']),
    );
  }
}

/// A game of a collection as the games endpoint lists it. [pgn] is only
/// present when the request asked for `include=pgn`.
@immutable
class CollectionGameCard {
  final String? videoUrl;
  final String? videoKey;
  const CollectionGameCard({
    this.videoUrl,
    this.videoKey,
    required this.id,
    required this.white,
    required this.black,
    this.sectionId,
    this.orderIndex = 0,
    this.result = '*',
    this.roundTag,
    this.board,
    this.playedOn,
    this.playedAt,
    this.event,
    this.site,
    this.eco,
    this.opening,
    this.annotator,
    this.startingFen,
    this.finalFen,
    this.lastMove,
    this.plyCount = 0,
    this.commentCount = 0,
    this.nagCount = 0,
    this.variationCount = 0,
    this.hasAnnotations = false,
    this.contentHash,
    this.updatedAt,
    this.pgn,
    this.collectionSlug,
    this.collectionTitle,
    this.copy,
  });

  final String id;

  /// Null for a game in no section (shown last, under the other games).
  final String? sectionId;
  final int orderIndex;
  final CollectionPlayerSide white;
  final CollectionPlayerSide black;

  /// "1-0", "0-1", "1/2-1/2" or "*".
  final String result;
  final String? roundTag;
  final int? board;
  final DateTime? playedOn;
  final DateTime? playedAt;
  final String? event;
  final String? site;
  final String? eco;
  final String? opening;
  final String? annotator;

  /// Null for the standard start.
  final String? startingFen;
  final String? finalFen;

  /// UCI, e.g. "e2e4".
  final String? lastMove;
  final int plyCount;
  final int commentCount;
  final int nagCount;
  final int variationCount;
  final bool hasAnnotations;
  final String? contentHash;
  final DateTime? updatedAt;
  final String? pgn;
  final String? collectionSlug;
  final String? collectionTitle;

  /// The game's effective copy level as the server sends it (`copy`,
  /// contract section 10.1). Null from a server that does not say: see
  /// [collectionGameCopyLevel] for the fallback.
  final CollectionCopyLevel? copy;

  /// Copy of the structured browse metadata without protected PGN.
  CollectionGameCard withoutPgn() => CollectionGameCard(
    videoKey: videoKey,
    id: id,
    white: white,
    black: black,
    sectionId: sectionId,
    orderIndex: orderIndex,
    result: result,
    roundTag: roundTag,
    board: board,
    playedOn: playedOn,
    playedAt: playedAt,
    event: event,
    site: site,
    eco: eco,
    opening: opening,
    annotator: annotator,
    startingFen: startingFen,
    finalFen: finalFen,
    lastMove: lastMove,
    plyCount: plyCount,
    commentCount: commentCount,
    nagCount: nagCount,
    variationCount: variationCount,
    hasAnnotations: hasAnnotations,
    contentHash: contentHash,
    updatedAt: updatedAt,
    collectionSlug: collectionSlug,
    collectionTitle: collectionTitle,
    copy: copy,
  );

  /// Whether [playerKey] (a [CollectionPlayer.key]) played this game.
  bool involves(String playerKey) =>
      white.key == playerKey || black.key == playerKey;

  factory CollectionGameCard.fromJson(Map<String, dynamic> json) {
    CollectionPlayerSide side(Object? raw, String fallback) =>
        CollectionPlayerSide.fromJson(
          raw is Map ? Map<String, dynamic>.from(raw) : const {},
          fallbackName: fallback,
        );

    final pgn = json['pgn'];
    return CollectionGameCard(
      videoUrl: _nullableString(json['videoUrl']),
      videoKey: _nullableString(json['videoKey']),
      id: _string(json['id']),
      sectionId: _nullableString(json['sectionId']),
      orderIndex: _int(json['orderIndex']),
      white: side(json['white'], 'White'),
      black: side(json['black'], 'Black'),
      result: _nullableString(json['result']) ?? '*',
      roundTag: _nullableString(json['roundTag']),
      board: _nullableInt(json['board']),
      playedOn: _day(json['playedOn']),
      playedAt: _timestamp(json['playedAt']),
      event: gamebaseRowEventTitle(json),
      site: _nullableString(json['site']),
      eco: _nullableString(json['eco']),
      opening: _nullableString(json['opening']),
      annotator: _nullableString(json['annotator']),
      startingFen: _nullableString(json['startingFen']),
      finalFen: _nullableString(json['finalFen']),
      lastMove: _nullableString(json['lastMove']),
      plyCount: _int(json['plyCount']),
      commentCount: _int(json['commentCount']),
      nagCount: _int(json['nagCount']),
      variationCount: _int(json['variationCount']),
      hasAnnotations: _bool(json['hasAnnotations']),
      contentHash: _nullableString(json['contentHash']),
      updatedAt: _timestamp(json['updatedAt']),
      pgn: pgn is String && pgn.trim().isNotEmpty ? pgn : null,
      collectionSlug: _nullableString(json['collectionSlug']),
      collectionTitle: _nullableString(json['collectionTitle']),
      copy: CollectionCopyLevel.parse(json['copy']),
    );
  }
}

/// One player of a collection and their score in it.
@immutable
class CollectionPlayer {
  const CollectionPlayer({
    required this.key,
    required this.name,
    this.title,
    this.fed,
    this.fideId,
    this.playerId,
    this.bestElo,
    this.games = 0,
    this.wins = 0,
    this.draws = 0,
    this.losses = 0,
    this.aliasKeys = const [],
  });

  /// `fide:<id>` or `name:<lower>`; matches [CollectionPlayerSide.key].
  final String key;
  final String name;
  final String? title;
  final String? fed;
  final String? fideId;
  final String? playerId;
  final int? bestElo;
  final int games;
  final int wins;
  final int draws;
  final int losses;

  /// Keys used by older imported cards before canonical identity hydration.
  final List<String> aliasKeys;

  factory CollectionPlayer.fromJson(Map<String, dynamic> json) {
    final name = _string(json['name']);
    final fideId = _nullableString(json['fideId']);
    return CollectionPlayer(
      key:
          _nullableString(json['key']) ??
          (fideId != null ? 'fide:$fideId' : 'name:${name.toLowerCase()}'),
      name: name,
      title: _nullableString(json['title']),
      fed: _nullableString(json['fed']),
      fideId: fideId,
      playerId: _nullableString(json['playerId']),
      bestElo: _positiveInt(json['bestElo']),
      games: _int(json['games']),
      wins: _int(json['wins']),
      draws: _int(json['draws']),
      losses: _int(json['losses']),
    );
  }

  /// The `{items}` payload of `GET /api/collections/:slug/players`.
  static List<CollectionPlayer> listFromJson(Object? data) {
    final items = data is Map ? data['items'] : data;
    return deduplicateCollectionPlayers([
      for (final item in _maps(items))
        if (_nullableString(item['name']) != null)
          CollectionPlayer.fromJson(item),
    ]);
  }
}

/// Tolerate older servers' split name/FIDE rows while preserving namesakes.
/// Only a unique identity in the same normalized-name group can absorb a
/// missing-id row; filters retain every original card key.
List<CollectionPlayer> deduplicateCollectionPlayers(
  List<CollectionPlayer> players,
) {
  String nameKey(String name) {
    final words =
        name
            .toLowerCase()
            .replaceAll(RegExp(r"[,.'’\-]+"), ' ')
            .trim()
            .split(RegExp(r'\s+'))
          ..sort();
    return words.join(' ');
  }

  final fideByPlayer = <String, Set<String>>{};
  for (final player in players) {
    if (player.playerId != null && player.fideId != null) {
      (fideByPlayer[player.playerId!] ??= {}).add(player.fideId!);
    }
  }
  String? identity(CollectionPlayer player) {
    final linkedIds = fideByPlayer[player.playerId];
    final fide =
        player.fideId ?? (linkedIds?.length == 1 ? linkedIds!.single : null);
    if (fide != null) return 'fide:$fide';
    return player.playerId == null ? null : 'player:${player.playerId}';
  }

  final names = <String, ({Set<String> ids, Set<String> feds})>{};
  for (final player in players) {
    final evidence = names.putIfAbsent(
      nameKey(player.name),
      () => (ids: {}, feds: {}),
    );
    final id = identity(player);
    if (id != null) evidence.ids.add(id);
    if (player.fed != null) evidence.feds.add(player.fed!.trim().toUpperCase());
  }
  String? abbreviatedIdentity(CollectionPlayer player) {
    final words = nameKey(player.name).split(' ');
    if (words.length != 2 ||
        !words.any((word) => word.length == 1) ||
        !words.any((word) => word.length >= 3)) {
      return null;
    }
    final candidates = players
        .where(
          (other) =>
              identity(other) != null &&
              words.every(
                (word) => nameKey(other.name)
                    .split(' ')
                    .any(
                      (token) => word.length == 1
                          ? token.startsWith(word)
                          : token == word,
                    ),
              ),
        )
        .toList();
    final ids = candidates.map(identity).whereType<String>().toSet();
    if (ids.length != 1 ||
        candidates.any(
          (other) =>
              player.fed != null &&
              other.fed != null &&
              player.fed != other.fed,
        )) {
      return null;
    }
    final evidence = candidates.any(
      (other) =>
          (player.fed != null && player.fed == other.fed) ||
          (player.bestElo != null &&
              other.bestElo != null &&
              (player.bestElo! - other.bestElo!).abs() <= 100),
    );
    return evidence ? ids.single : null;
  }

  final grouped = <String, List<CollectionPlayer>>{};
  for (final player in players) {
    final name = nameKey(player.name);
    final ids = names[name]!.ids;
    final feds = names[name]!.feds;
    final id =
        identity(player) ??
        abbreviatedIdentity(player) ??
        (ids.length == 1 && feds.length <= 1 ? ids.single : null);
    final key =
        id ??
        'name:$name${feds.length > 1 ? ':fed:${player.fed?.trim().toUpperCase() ?? 'unknown'}' : ''}';
    (grouped[key] ??= []).add(player);
  }
  return [
    for (final group in grouped.values)
      () {
        final canonical =
            group.where((p) => p.fideId != null).firstOrNull ?? group.first;
        final ratings = group.map((p) => p.bestElo).whereType<int>().toList()
          ..sort();
        return CollectionPlayer(
          key: canonical.key,
          name: canonical.name,
          title:
              canonical.title ??
              group.map((p) => p.title).whereType<String>().firstOrNull,
          fed:
              canonical.fed ??
              group.map((p) => p.fed).whereType<String>().firstOrNull,
          fideId: canonical.fideId,
          playerId:
              canonical.playerId ??
              group.map((p) => p.playerId).whereType<String>().firstOrNull,
          bestElo: ratings.lastOrNull,
          games: group.fold(0, (n, p) => n + p.games),
          wins: group.fold(0, (n, p) => n + p.wins),
          draws: group.fold(0, (n, p) => n + p.draws),
          losses: group.fold(0, (n, p) => n + p.losses),
          aliasKeys: {
            for (final p in group) p.key,
            for (final p in group) ...p.aliasKeys,
          }.toList(),
        );
      }(),
  ];
}

/// A searchable ECO opening represented in published books. Counts come from
/// indexed game memberships; the position is the opening's core position,
/// never a game's final board.
@immutable
class CollectionOpening {
  const CollectionOpening({
    required this.eco,
    this.name,
    this.fen,
    this.gameCount = 0,
    this.bookCount = 0,
  });

  final String eco;
  final String? name;
  final String? fen;
  final int gameCount;
  final int bookCount;

  factory CollectionOpening.fromJson(Map<String, dynamic> json) =>
      CollectionOpening(
        eco: _string(json['eco']).toUpperCase(),
        name: _nullableString(json['name']),
        fen: _nullableString(json['fen']),
        gameCount: _int(json['gameCount']),
        bookCount: _int(json['bookCount']),
      );
}

@immutable
class CollectionOpeningsPage {
  const CollectionOpeningsPage({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
  });

  final List<CollectionOpening> items;
  final int total;
  final int limit;
  final int offset;

  factory CollectionOpeningsPage.fromJson(Object? data) {
    final map = data is Map ? data : const {};
    final items = [
      for (final item in _maps(map['items']))
        if (RegExp(
          r'^[A-E][0-9]{2}$',
        ).hasMatch(_string(item['eco']).toUpperCase()))
          CollectionOpening.fromJson(item),
    ];
    return CollectionOpeningsPage(
      items: items,
      total: map.containsKey('total') ? _int(map['total']) : items.length,
      limit: _int(map['limit']),
      offset: _int(map['offset']),
    );
  }
}

/// One page of `GET /api/collections`.
@immutable
class CollectionsPage {
  const CollectionsPage({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
  });

  final List<Collection> items;
  final int total;
  final int limit;
  final int offset;

  factory CollectionsPage.fromJson(Object? data) {
    final map = data is Map ? data : const {};
    final items = [
      for (final item in _maps(map['items']))
        if (_nullableString(item['id']) != null ||
            _nullableString(item['slug']) != null)
          Collection.fromJson(item),
    ];
    return CollectionsPage(
      items: items,
      total: map.containsKey('total') ? _int(map['total']) : items.length,
      limit: _int(map['limit']),
      offset: _int(map['offset']),
    );
  }
}

/// One page of `GET /api/collections/:slug/games`.
@immutable
class CollectionGamesPage {
  const CollectionGamesPage({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
  });

  final List<CollectionGameCard> items;
  final int total;
  final int limit;
  final int offset;

  factory CollectionGamesPage.fromJson(Object? data) {
    final map = data is Map ? data : const {};
    final items = [
      for (final item in _maps(map['items']))
        if (_nullableString(item['id']) != null)
          CollectionGameCard.fromJson(item),
    ];
    return CollectionGamesPage(
      items: items,
      total: map.containsKey('total') ? _int(map['total']) : items.length,
      limit: _int(map['limit']),
      offset: _int(map['offset']),
    );
  }
}

List<CollectionSection> _sortedSections(List<CollectionSection> sections) {
  if (sections.length < 2) return sections;
  // Stable: equal orderIndex keeps the server's order.
  final indexed = [for (var i = 0; i < sections.length; i++) (i, sections[i])];
  indexed.sort((a, b) {
    final byOrder = a.$2.orderIndex.compareTo(b.$2.orderIndex);
    return byOrder != 0 ? byOrder : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

Iterable<Map<String, dynamic>> _maps(Object? raw) sync* {
  if (raw is! List) return;
  for (final item in raw) {
    if (item is Map) yield Map<String, dynamic>.from(item);
  }
}

List<String> _strings(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (_nullableString(item) case final String s) s,
  ];
}

String _string(Object? value) => value?.toString().trim() ?? '';

String? _nullableString(Object? value) {
  if (value == null) return null;
  final trimmed = value.toString().trim();
  return trimmed.isEmpty ? null : trimmed;
}

int? _nullableInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

int _int(Object? value) => _nullableInt(value) ?? 0;

/// Ratings: 0 and below mean unrated.
int? _positiveInt(Object? value) {
  final parsed = _nullableInt(value);
  return parsed != null && parsed > 0 ? parsed : null;
}

bool _bool(Object? value) {
  if (value is bool) return value;
  final normalized = value?.toString().trim().toLowerCase();
  return normalized == 'true' || normalized == '1';
}

/// A calendar day (`YYYY-MM-DD`), kept as that local date so it never shifts
/// by a time zone.
DateTime? _day(Object? value) {
  final raw = _nullableString(value);
  if (raw == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return DateTime(year, month, day);
}

DateTime? _timestamp(Object? value) {
  final raw = _nullableString(value);
  return raw == null ? null : DateTime.tryParse(raw);
}

/// A published credit, linked to an account only by the book's verified owner.
@immutable
class CollectionAuthor {
  const CollectionAuthor({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.about,
    this.bookCount = 0,
    this.gameCount = 0,
    this.links = const {},
  });
  final String id;
  final String name;
  final String? avatarUrl;

  /// The author's shared public profile description, independent of a book.
  final String? about;
  final int bookCount;
  final int gameCount;

  /// Where readers find this author outside ChessEver, in [AuthorChannel]
  /// order: only the channels the server served with a usable https link.
  final Map<AuthorChannel, Uri> links;
  bool get hasCatalogIdentity =>
      RegExp(r'^(?:account|credit):[a-f0-9]{32}$').hasMatch(id);
  factory CollectionAuthor.fromJson(Map<String, dynamic> json) =>
      CollectionAuthor(
        id: _nullableString(json['id']) ?? _nullableString(json['name']) ?? '',
        name: _nullableString(json['name']) ?? '',
        avatarUrl: _nullableString(json['avatarUrl']),
        about: _nullableString(json['about']),
        bookCount: _int(json['bookCount']),
        gameCount: _int(json['gameCount']),
        links: AuthorChannel.parseLinks(json['links']),
      );
}

/// A channel an author can link from their page, in the order it shows.
/// [key] is the server's field name (gamebase `AuthorLinks`).
enum AuthorChannel {
  youtube('youtube', 'YouTube', ['youtube.com', 'youtu.be']),
  twitch('twitch', 'Twitch', ['twitch.tv']),
  x('x', 'X', ['x.com', 'twitter.com']),
  instagram('instagram', 'Instagram', ['instagram.com']),
  tiktok('tiktok', 'TikTok', ['tiktok.com']),
  lichess('lichess', 'Lichess', ['lichess.org']),
  chesscom('chesscom', 'Chess.com', ['chess.com']),
  website('website', 'Website', []);

  const AuthorChannel(this.key, this.label, this.hosts);

  final String key;
  final String label;

  /// The sites a link of this kind must be on; empty for any site.
  final List<String> hosts;

  /// The https link [raw] names for this channel, or null when it is not
  /// one: the server checks the same, so this only drops what it never sends.
  /// A bare handle or domain ("@anna", "youtube.com/@anna") gains `https://`
  /// for editors; readers only ever see what the server stored.
  Uri? linkFrom(String raw) {
    var text = raw.trim();
    if (text.isEmpty || text.length > 300) return null;
    if (!text.contains('://')) text = 'https://$text';
    final uri = Uri.tryParse(text);
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
      return null;
    }
    final host = uri.host.toLowerCase().replaceFirst(
      RegExp(r'^(?:www|m)\.'),
      '',
    );
    if (!host.contains('.')) return null;
    if (hosts.isNotEmpty && !hosts.contains(host)) return null;
    return uri;
  }

  static Map<AuthorChannel, Uri> parseLinks(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final channel in values)
        if (raw[channel.key] case final String value)
          if (channel.linkFrom(value) case final uri?) channel: uri,
    };
  }
}
