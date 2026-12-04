import 'dart:math' show Random;
import 'package:chessever2/screens/chessboard/video/video_stream.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chessever2/repository/gamebase/collections/collection_search_query.dart';
import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:dio/dio.dart';

import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/pgn_file_intake_service.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

export 'package:chessever2/repository/gamebase/collections/collections_models.dart';

/// A collection game with either safe browse metadata or an authorized PGN.
/// Browse models must be resolved through fetchPlayableGames before board use.
@immutable
class CollectionGame {
  const CollectionGame({required this.card, required this.game});

  /// The game as the API lists it: its section, order and player keys.
  final CollectionGameCard card;
  final GamesTourModel game;

  String get id => card.id;
  String? get sectionId => card.sectionId;

  /// Browse-only: structured metadata, never PGN, comments or variations.
  static CollectionGame? fromPreviewCard(CollectionGameCard card) {
    card = card.withoutPgn();
    if (card.id.isEmpty) return null;
    PlayerCard side(CollectionPlayerSide data) => PlayerCard(
      name: data.name,
      title: data.title ?? '',
      rating: data.elo ?? 0,
      federation: data.fed ?? '',
      countryCode: data.fed ?? '',
      fideId: int.tryParse(data.fideId ?? ''),
      gamebasePlayerId: data.playerId,
      team: null,
    );
    return CollectionGame(
      card: card,
      game: GamesTourModel(
        gameId: card.id,
        source: GameSource.localAnalysis,
        isCollectionGame: true,
        whitePlayer: side(card.white),
        blackPlayer: side(card.black),
        whiteTimeDisplay: '--:--',
        blackTimeDisplay: '--:--',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: switch (card.result) {
          '1-0' => GameStatus.whiteWins,
          '0-1' => GameStatus.blackWins,
          '1/2-1/2' => GameStatus.draw,
          _ => GameStatus.ongoing,
        },
        roundId: card.roundTag ?? '',
        tourId: card.event ?? '',
        fen: card.finalFen,
        lastMove: card.lastMove,
        boardNr: card.board,
        gameDay: card.playedOn,
        lastMoveTime: card.playedAt,
        eco: card.eco,
        openingName: card.opening,
      ),
    );
  }

  /// Null when the card has no PGN or the PGN cannot be read at all.
  static CollectionGame? fromCard(CollectionGameCard card) {
    final pgn = card.pgn;
    if (card.id.isEmpty || pgn == null || pgn.trim().isEmpty) return null;
    try {
      return CollectionGame(
        card: card,
        game: hydrateCollectionGameCard(
          card,
          collectionGameModel(card.id, pgn),
        ),
      );
    } catch (e) {
      debugPrint('[Collections] game ${card.id} unreadable: $e');
      return null;
    }
  }
}

/// [pgn] as the game card models it. The card draws the final position, so
/// the mainline is played out to it; the board replays [pgn] itself.
@visibleForTesting
GamesTourModel collectionGameModel(String id, String pgn) {
  final base = chessGameToImportedGamesTourModel(ChessGame.fromPgn(id, pgn));
  // The shared PGN mapper already hydrates the card's final position and
  // metadata. Keep the exact source text for annotations and board replay.
  return base.copyWith(pgn: pgn);
}

/// Import enrichment belongs to the structured card. Keep the original PGN
/// byte-for-byte for replay, while using verified player links on the cards.
GamesTourModel hydrateCollectionGameCard(
  CollectionGameCard card,
  GamesTourModel game,
) {
  PlayerCard side(CollectionPlayerSide data, PlayerCard parsed) =>
      parsed.copyWith(
        name:
            RegExp(
              r'^(white|black|\?|nn|n\.\s?n\.?)?$',
              caseSensitive: false,
            ).hasMatch(data.name.trim())
            ? null
            : data.name,
        title: data.title,
        rating: data.elo != null && data.elo! > 0 ? data.elo : null,
        federation: data.fed,
        countryCode: data.fed,
        fideId: int.tryParse(data.fideId ?? ''),
        gamebasePlayerId: data.playerId,
      );
  final author = card.annotator?.trim();
  final label = author == null || author.isEmpty ? 'Video analysis' : author;
  // Only the playable response may supply attachments. withoutPgn deliberately
  // drops videoUrl too; do not enrich a public preview with protected links.
  final attachments = EventVideoStream.readList([
    if (card.pgn?.trim().isNotEmpty == true && card.videoUrl != null)
      {
        'id': 'collection-video',
        'kind': 'analysis',
        'url': card.videoUrl,
        'label': label.length > 100 ? label.substring(0, 100) : label,
        if (author != null && author.isNotEmpty) 'authorName': author,
      },
  ]).where((stream) => stream.source.platform == VideoPlatform.youtube);
  return game.copyWith(
    collectionVideoStreams: List.unmodifiable(attachments),
    isCollectionGame: true,
    whitePlayer: side(card.white, game.whitePlayer),
    blackPlayer: side(card.black, game.blackPlayer),
    boardNr: card.board,
    gameDay: card.playedOn,
    eco: card.eco,
    openingName: card.opening,
  );
}

/// One run of games under one header of the Games tab: a round, a part, a
/// chapter, or the games in no section ([section] null).
@immutable
class CollectionGameGroup {
  const CollectionGameGroup({
    required this.section,
    required this.games,
    required this.offset,
    this.depth = 0,
  });

  /// Null for the games in no section.
  final CollectionSection? section;

  /// 0 for a top-level section, 1 for a part's chapter.
  final int depth;

  /// This group's games, in order. Empty only for a part whose games all sit
  /// in its chapters (the part's header still leads them).
  final List<CollectionGame> games;

  /// Where [games] start in the whole ordered list (the board's prev/next).
  final int offset;
}

/// The Games tab's layout: [games] grouped under the [sections] tree in its
/// order (a part, then its chapters), games in no section (or in a section
/// the tree does not know) last. Sections without games are left out, so a
/// player filter leaves only the headers that still lead a game.
///
/// The groups' games, concatenated, are the order the board steps through.
List<CollectionGameGroup> groupCollectionGames(
  List<CollectionSection> sections,
  List<CollectionGame> games, {
  bool preserveGameOrder = false,
}) {
  if (preserveGameOrder) return _groupsInGameOrder(sections, games);
  final bySection = <String, List<CollectionGame>>{};
  final known = <String>{};
  void index(List<CollectionSection> nodes) {
    for (final s in nodes) {
      known.add(s.id);
      index(s.children);
    }
  }

  index(sections);
  final unsorted = <CollectionGame>[];
  for (final g in games) {
    final id = g.sectionId;
    if (id != null && known.contains(id)) {
      (bySection[id] ??= []).add(g);
    } else {
      unsorted.add(g);
    }
  }
  for (final list in bySection.values) {
    if (!preserveGameOrder) _sortByOrderIndex(list);
  }

  final groups = <CollectionGameGroup>[];
  var offset = 0;
  bool hasGames(CollectionSection s) =>
      (bySection[s.id]?.isNotEmpty ?? false) || s.children.any(hasGames);
  void walk(List<CollectionSection> nodes, int depth) {
    for (final s in nodes) {
      if (!hasGames(s)) continue;
      final own = bySection[s.id] ?? const <CollectionGame>[];
      groups.add(
        CollectionGameGroup(
          section: s,
          depth: depth,
          games: own,
          offset: offset,
        ),
      );
      offset += own.length;
      walk(s.children, depth + 1);
    }
  }

  walk(sections, 0);
  if (unsorted.isNotEmpty) {
    // A book without author chapters still has the tournament's round cards.
    // Use event + date + round, never a guessed publication date or midnight
    // labelled as a known start time. Preserve first appearance and file order.
    final buckets = <String, List<CollectionGame>>{};
    for (final game in unsorted) {
      final card = game.card;
      final date = _collectionGameDay(game);
      final event =
          _collectionTag(card.event) ?? _collectionTag(game.game.tourId) ?? '';
      final round =
          _collectionTag(card.roundTag) ??
          _collectionTag(game.game.roundId) ??
          '';
      final key =
          '${event.toLowerCase()}|${date?.toIso8601String() ?? ''}|$round';
      (buckets[key] ??= []).add(game);
    }
    for (final entry in buckets.entries) {
      final bucket = entry.value;
      final first = bucket.first;
      final event =
          _collectionTag(first.card.event) ?? _collectionTag(first.game.tourId);
      final round =
          _collectionTag(first.card.roundTag) ??
          _collectionTag(first.game.roundId);
      final label = event ?? 'Other games';
      final instants =
          bucket.map((g) => g.card.playedAt).whereType<DateTime>().toList()
            ..sort();
      groups.add(
        CollectionGameGroup(
          section: CollectionSection(
            id: 'collection-auto-${entry.key}',
            kind: CollectionSectionKind.round,
            label: label,
            title: round != null ? 'Round $round' : null,
            startsOn: _collectionGameDay(first),
            startsAt: instants.firstOrNull,
            gameCount: bucket.length,
          ),
          games: bucket,
          offset: offset,
        ),
      );
      offset += bucket.length;
    }
  }
  return groups;
}

/// A selected sort is authoritative across chapters and dates. Keep
/// contiguous runs in the server's order, repeating a header when needed,
/// rather than moving an earlier game behind another chapter's later game.
List<CollectionGameGroup> _groupsInGameOrder(
  List<CollectionSection> sections,
  List<CollectionGame> games,
) {
  final paths = <String, List<CollectionSection>>{};
  void index(List<CollectionSection> nodes, List<CollectionSection> ancestors) {
    for (final section in nodes) {
      final path = [...ancestors, section];
      paths[section.id] = path;
      index(section.children, path);
    }
  }

  index(sections, const []);
  String runKey(CollectionGame game) {
    if (paths.containsKey(game.sectionId)) return 'section:${game.sectionId}';
    final event =
        _collectionTag(game.card.event) ??
        _collectionTag(game.game.tourId) ??
        '';
    final round =
        _collectionTag(game.card.roundTag) ??
        _collectionTag(game.game.roundId) ??
        '';
    return '${event.toLowerCase()}|${_collectionGameDay(game)?.toIso8601String() ?? ''}|$round';
  }

  final groups = <CollectionGameGroup>[];
  var offset = 0;
  var parents = <CollectionSection>[];
  while (offset < games.length) {
    final start = offset;
    final key = runKey(games[start]);
    while (offset < games.length && runKey(games[offset]) == key) {
      offset++;
    }
    final run = games.sublist(start, offset);
    final path = paths[run.first.sectionId];
    if (path == null) {
      parents = [];
      final fallback = groupCollectionGames(const [], run).single;
      groups.add(
        CollectionGameGroup(
          section: fallback.section,
          games: run,
          offset: start,
        ),
      );
      continue;
    }
    final nextParents = path.take(path.length - 1).toList();
    for (var depth = 0; depth < nextParents.length; depth++) {
      if (depth >= parents.length ||
          parents[depth].id != nextParents[depth].id) {
        groups.add(
          CollectionGameGroup(
            section: nextParents[depth],
            depth: depth,
            games: const [],
            offset: start,
          ),
        );
      }
    }
    parents = nextParents;
    groups.add(
      CollectionGameGroup(
        section: path.last,
        depth: path.length - 1,
        games: run,
        offset: start,
      ),
    );
  }
  return groups;
}

String? _collectionTag(String? value) {
  final tag = value?.trim();
  return tag == null || tag.isEmpty || tag == '?' || tag == 'import_preview'
      ? null
      : tag;
}

DateTime? _collectionGameDay(CollectionGame game) {
  final day =
      game.card.playedOn ?? game.game.gameDay ?? game.card.playedAt?.toUtc();
  return day == null ? null : DateTime(day.year, day.month, day.day);
}

/// A book's games with the most recently played first. A book lists what its
/// author filed, in filing order; the reader wants the latest game on top.
/// Games on one day keep the later start first, then the book's own order.
/// A game with no known day goes last.
List<CollectionGame> collectionGamesNewestFirst(List<CollectionGame> games) {
  if (games.length < 2) return games;
  final indexed = [
    for (var i = 0; i < games.length; i++)
      (i, _collectionGameDay(games[i]), games[i]),
  ];
  indexed.sort((a, b) {
    final dayA = a.$2;
    final dayB = b.$2;
    if (dayA == null || dayB == null) {
      if (dayA != null) return -1;
      if (dayB != null) return 1;
      return a.$1.compareTo(b.$1);
    }
    final byDay = dayB.compareTo(dayA);
    if (byDay != 0) return byDay;
    final atA = a.$3.card.playedAt;
    final atB = b.$3.card.playedAt;
    if (atA != null && atB != null) {
      final byStart = atB.compareTo(atA);
      if (byStart != 0) return byStart;
    }
    return a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed) entry.$3];
}

/// The selector's games and board navigation share the same membership. An
/// ancestor header keeps a chapter's context without including sibling games.
List<CollectionGameGroup> selectCollectionGameGroups(
  List<CollectionGameGroup> groups,
  String selected,
) {
  final byId = {
    for (final g in groups)
      if (g.section != null) g.section!.id: g,
  };
  final picked = byId[selected]?.section;
  if (selected == 'all' || picked == null) return groups;
  final included = <String>{};
  void include(CollectionSection section) {
    included.add(section.id);
    for (final child in section.children) {
      include(child);
    }
  }

  include(picked);
  final ancestors = <String>{};
  var parent = picked.parentId;
  while (parent != null && ancestors.add(parent)) {
    parent = byId[parent]?.section?.parentId;
  }
  var offset = 0;
  return [
    for (final group in groups)
      if (included.contains(group.section?.id) ||
          ancestors.contains(group.section?.id))
        () {
          final games = included.contains(group.section?.id)
              ? group.games
              : const <CollectionGame>[];
          final filtered = CollectionGameGroup(
            section: group.section,
            depth: group.depth,
            games: games,
            offset: offset,
          );
          offset += games.length;
          return filtered;
        }(),
  ];
}

void _sortByOrderIndex(List<CollectionGame> games) {
  if (games.length < 2) return;
  // Stable: equal orderIndex keeps the server's order.
  final indexed = [for (var i = 0; i < games.length; i++) (i, games[i])];
  indexed.sort((a, b) {
    final byOrder = a.$2.card.orderIndex.compareTo(b.$2.card.orderIndex);
    return byOrder != 0 ? byOrder : a.$1.compareTo(b.$1);
  });
  games
    ..clear()
    ..addAll([for (final e in indexed) e.$2]);
}

/// The signed-in viewer's session token, or null (signed out, or Supabase
/// not initialised, as in tests). Gamebase verifies it to decide whether a
/// Premium collection's games are theirs to read.
Future<String?> collectionsSessionToken() {
  final GoTrueClient auth;
  try {
    auth = Supabase.instance.client.auth;
  } catch (_) {
    return Future.value(null);
  }
  return freshSessionToken(
    current: () => auth.currentSession,
    changes: auth.onAuthStateChange,
  );
}

/// How long [freshSessionToken] waits for the SDK to replace a spent token.
const Duration kSessionTokenRefreshWait = Duration(seconds: 4);

/// The [current] session's access token, never a spent one when a fresh one
/// is on its way.
///
/// A token that has run out (or runs out within [margin], as it travels) is
/// refused by the server, and a Premium viewer would read as locked. That
/// happens when the app comes back from the background and asks before the
/// SDK's own resume refresh has landed. The SDK is the one refresh
/// authority (the app never refreshes a session itself: two refreshers
/// revoke the whole session), so this waits up to [wait] for the SDK to
/// announce a live session on [changes], then sends whatever it holds.
Future<String?> freshSessionToken({
  required Session? Function() current,
  required Stream<AuthState> changes,
  Duration wait = kSessionTokenRefreshWait,
  Duration margin = const Duration(seconds: 5),
  DateTime Function() now = DateTime.now,
}) async {
  bool spent(Session s) {
    final expiresAt = s.expiresAt;
    if (expiresAt == null) return false;
    return now()
        .add(margin)
        .isAfter(DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000));
  }

  var session = current();
  if (session != null && spent(session)) {
    try {
      // The stream replays what it already said: only a session that is
      // live now ends the wait.
      await changes
          .where((state) {
            final s = state.session;
            return s != null && !spent(s);
          })
          .first
          .timeout(wait);
    } catch (_) {
      // No refresh in time (offline, or the app is about to sign out): the
      // server says so, and the page offers a retry.
    }
    session = current();
  }
  final token = session?.accessToken;
  return token == null || token.isEmpty ? null : token;
}

/// Reads published collections from the gamebase API. Everyone may read
/// the list, the covers and the tables of contents; a Premium collection's
/// games and players need an entitled session, sent as [accessToken]'s
/// bearer. Nothing here writes: superadmins edit collections on
/// chessever.com.
class CollectionsRepository {
  CollectionsRepository(this._api, {FutureOr<String?> Function()? accessToken})
    : _accessToken = accessToken ?? collectionsSessionToken;

  final GamebaseRepository _api;
  final FutureOr<String?> Function() _accessToken;

  /// The list endpoint's page cap.
  static const int listPageSize = 100;

  /// The games endpoint's page cap.
  static const int gamesPageSize = 200;

  /// Pages fetched at once after the first one tells the total.
  static const int _parallelPages = 4;

  /// A ceiling on pages, so a server that keeps reporting more never loops.
  static const int _maxPages = 100;

  /// Slugs whose reads ask the server to judge the viewer's Premium anew,
  /// with how many holds each has (see [holdFreshAccess]).
  final Map<String, int> _freshHolds = {};

  /// Makes [slug]'s reads skip the "not Premium" answer the server keeps
  /// for a few seconds, until the returned release runs (once; a second
  /// call does nothing). The Premium confirm holds it around each re-check,
  /// so a purchase opens the book on the first read that can see it.
  VoidCallback holdFreshAccess(String slug) {
    _freshHolds[slug] = (_freshHolds[slug] ?? 0) + 1;
    var released = false;
    return () {
      if (released) return;
      released = true;
      final left = (_freshHolds[slug] ?? 1) - 1;
      if (left > 0) {
        _freshHolds[slug] = left;
      } else {
        _freshHolds.remove(slug);
      }
    };
  }

  /// Whether [slug]'s reads are held fresh right now.
  @visibleForTesting
  bool isFreshAccess(String slug) => _freshHolds.containsKey(slug);

  /// Every published collection, in the team's order.
  Future<List<Collection>> fetchCollections() async {
    final items = await _allPages<Collection>(
      pageSize: listPageSize,
      fetch: (offset) async {
        final page = await _api.getCollections(
          limit: listPageSize,
          offset: offset,
        );
        return (page.items, page.total);
      },
    );
    final seen = <String>{};
    return [
      for (final c in items)
        if (seen.add(c.slug)) c,
    ];
  }

  /// One collection with its About text, section tree, bound events and,
  /// for a Premium one, the server's verdict for this viewer.
  Future<Collection> fetchCollection(String slug) async {
    // Read before the token wait: a hold covers the reads it started.
    final fresh = isFreshAccess(slug);
    return _api.getCollection(slug, bearer: await _accessToken(), fresh: fresh);
  }

  /// Browse requests never ask for protected PGN. Older servers still gate
  /// this metadata endpoint; preserve that refusal instead of a payload fallback.
  Future<List<CollectionGame>> fetchGames(String slug) =>
      _fetchGames(slug, includePgn: false);

  /// Protected content, requested only by the gated opening action.
  Future<List<CollectionGame>> fetchPlayableGames(String slug) =>
      _fetchGames(slug, includePgn: true);

  Future<List<CollectionGame>> _fetchGames(
    String slug, {
    required bool includePgn,
  }) async {
    final fresh = isFreshAccess(slug);
    final bearer = await _accessToken();
    final cards = await _allPages<CollectionGameCard>(
      pageSize: gamesPageSize,
      fetch: (offset) async {
        final page = await _api.getCollectionGames(
          slug,
          includePgn: includePgn,
          limit: gamesPageSize,
          offset: offset,
          bearer: bearer,
          fresh: fresh,
        );
        return (page.items, page.total);
      },
    );
    final seen = <String>{};
    return [
      for (final card in cards)
        if (seen.add(card.id))
          ?(includePgn
              ? CollectionGame.fromCard(card)
              : CollectionGame.fromPreviewCard(card)),
    ];
  }

  /// The Today stories' games of [slug] for [day] (`yyyy-MM-dd`, the
  /// reader's own date), each card with its PGN, in the order the stories
  /// read them: the latest game, then the day's picks. The server picks them
  /// and answers every reader alike, so a guest's and a free reader's
  /// stories are a Premium reader's. No account is needed: a guest's session,
  /// or none, gets the same answer.
  ///
  /// Null when the server predates that read (it refuses it with a 400, or
  /// knows no such route): the caller picks the games itself and reads
  /// their PGNs with [fetchPgnsOf], where the viewer may.
  Future<List<CollectionGameCard>?> fetchStoryGames(
    String slug, {
    required String day,
  }) async {
    try {
      final page = await _api.getCollectionStoryGames(
        slug,
        day: day,
        bearer: await _accessToken(),
      );
      return page.items;
    } on CollectionsRequestException catch (error) {
      if (error.statusCode == 400 || error.statusCode == 404) return null;
      rethrow;
    }
  }

  /// The PGNs of [ids] alone, by game id: the Today stories' replays on a
  /// server from before [fetchStoryGames].
  ///
  /// With [order], every game's id in the order the browse read listed them
  /// (the server's own order), only the short stretches of that order that
  /// hold [ids] are asked for: a book's newest games may sit anywhere in
  /// it, and reading every page with its moves to find fifteen of them
  /// would cost megabytes on a phone's data. Any id those stretches miss
  /// (the collection changed between the two reads), and every id when
  /// there is no [order], is looked for page by page from the start, a read
  /// that stops as soon as every id is found.
  ///
  /// Gated by the server exactly like [fetchPlayableGames]; ask only for a
  /// collection whose detail says this viewer may read its games.
  Future<Map<String, String>> fetchPgnsOf(
    String slug,
    Set<String> ids, {
    List<String>? order,
  }) async {
    if (ids.isEmpty) return const {};
    final fresh = isFreshAccess(slug);
    final bearer = await _accessToken();
    final found = <String, String>{};
    Future<CollectionGamesPage> read(int offset, int limit) =>
        _api.getCollectionGames(
          slug,
          includePgn: true,
          limit: limit,
          offset: offset,
          bearer: bearer,
          fresh: fresh,
        );
    void take(List<CollectionGameCard> items) {
      for (final card in items) {
        final pgn = card.pgn;
        if (pgn != null && ids.contains(card.id)) found[card.id] = pgn;
      }
    }

    if (order != null) {
      final windows = pgnWindows(order, ids);
      for (var i = 0; i < windows.length; i += _parallelPages) {
        final pages = await Future.wait([
          for (final w in windows.skip(i).take(_parallelPages))
            read(w.offset, w.limit),
        ]);
        for (final page in pages) {
          take(page.items);
        }
      }
      if (found.length == ids.length) return found;
    }
    var offset = 0;
    for (var page = 0; page < _maxPages; page++) {
      final result = await read(offset, gamesPageSize);
      take(result.items);
      offset += result.items.length;
      if (found.length == ids.length ||
          result.items.isEmpty ||
          offset >= result.total) {
        break;
      }
    }
    return found;
  }

  /// The stretches of [order] to read for [ids]' PGNs: each id with
  /// [slack] games either side (the browse read drops a repeated or an
  /// id-less card, which shifts the ids after it by one), stretches less
  /// than [join] games apart read as one, none longer than a page.
  @visibleForTesting
  static List<({int offset, int limit})> pgnWindows(
    List<String> order,
    Set<String> ids, {
    int slack = 2,
    int join = 8,
  }) {
    final at = [
      for (var i = 0; i < order.length; i++)
        if (ids.contains(order[i])) i,
    ];
    final windows = <({int offset, int limit})>[];
    int? start;
    var end = 0;
    for (final i in at) {
      final from = i > slack ? i - slack : 0;
      final to = i + slack + 1;
      if (start != null && from - end < join && to - start <= gamesPageSize) {
        if (to > end) end = to;
        continue;
      }
      if (start != null) windows.add((offset: start, limit: end - start));
      start = from;
      end = to;
    }
    if (start != null) windows.add((offset: start, limit: end - start));
    return windows;
  }

  Future<List<CollectionGame>> searchGames(
    String slug,
    CollectionSearchQuery search, {
    String? playerKey,
  }) async {
    final fresh = isFreshAccess(slug);
    final bearer = await _accessToken();
    final cards = await _allPages<CollectionGameCard>(
      pageSize: gamesPageSize,
      fetch: (offset) async {
        final page = await _api.getCollectionGames(
          slug,
          search: search,
          playerKey: playerKey,
          includePgn: false,
          limit: gamesPageSize,
          offset: offset,
          bearer: bearer,
          fresh: fresh,
        );
        return (page.items, page.total);
      },
    );
    final seen = <String>{};
    return [
      for (final card in cards)
        if (seen.add(card.id)) ?CollectionGame.fromPreviewCard(card),
    ];
  }

  Future<({List<CollectionAuthor> items, int total})> searchAuthors(
    CollectionSearchQuery query,
    int offset,
  ) => _api.searchCollectionAuthors(search: query, offset: offset);

  /// Public opening metadata stays available even when game access is gated.
  Future<List<CollectionOpening>> fetchOpenings({String? slug}) =>
      _allPages<CollectionOpening>(
        pageSize: listPageSize,
        fetch: (offset) async {
          final page = await _api.getCollectionOpenings(
            slug: slug,
            limit: listPageSize,
            offset: offset,
          );
          return (page.items, page.total);
        },
      );

  Future<List<Collection>> fetchBooksForOpening(String eco) =>
      _allPages<Collection>(
        pageSize: listPageSize,
        fetch: (offset) async {
          final page = await _api.getBooksForOpening(
            eco,
            limit: listPageSize,
            offset: offset,
          );
          return (page.items, page.total);
        },
      );

  Future<List<CollectionGame>> fetchGamesForOpening(
    String slug,
    String eco,
  ) async {
    final bearer = await _accessToken();
    final fresh = isFreshAccess(slug);
    final cards = await _allPages<CollectionGameCard>(
      pageSize: gamesPageSize,
      fetch: (offset) async {
        final page = await _api.getCollectionGames(
          slug,
          eco: eco,
          includePgn: false,
          limit: gamesPageSize,
          offset: offset,
          bearer: bearer,
          fresh: fresh,
        );
        return (page.items, page.total);
      },
    );
    final seen = <String>{};
    return [
      for (final card in cards)
        if (seen.add(card.id)) ?CollectionGame.fromPreviewCard(card),
    ];
  }

  Future<List<String>> fetchAuthors() => _allPages<String>(
    pageSize: listPageSize,
    fetch: (offset) async {
      final page = await _api.getCollectionAuthors(
        offset: offset,
        limit: listPageSize,
      );
      return (page.items, page.total);
    },
  );

  Future<CollectionsPage> searchBooks(
    CollectionSearchQuery query,
    int offset,
  ) => _api.searchCollectionBooks(search: query, offset: offset);

  Future<CollectionOpeningsPage> searchOpenings(
    CollectionSearchQuery query,
    int offset,
  ) => _api.getCollectionOpenings(search: query, offset: offset, limit: 40);

  Future<PublishedGamesBatch> fetchPublishedGames({
    int offset = 0,
    CollectionSearchQuery search = const CollectionSearchQuery(),
  }) async {
    final page = await _api.getPublishedCollectionGames(
      search: search,
      limit: 40,
      offset: offset,
      bearer: await _accessToken(),
    );
    return PublishedGamesBatch(
      games: [for (final card in page.items) ?CollectionGame.fromCard(card)],
      total: page.total,
      nextOffset: offset + page.items.length,
      hasMore: page.items.isNotEmpty && offset + page.items.length < page.total,
    );
  }

  /// Everyone in a collection, most games first, then by name. Gated like
  /// [fetchGames].
  Future<List<CollectionPlayer>> fetchPlayers(String slug) async {
    final fresh = isFreshAccess(slug);
    return _api.getCollectionPlayers(
      slug,
      bearer: await _accessToken(),
      fresh: fresh,
    );
  }

  /// The published books bound to the event [anchors] name, in the team's
  /// order, each carrying the team's note for the binding.
  Future<List<Collection>> fetchBooksForEvent(CollectionEventAnchors anchors) {
    if (anchors.isEmpty) return Future.value(const []);
    return _api.getCollectionsForEvent(anchors);
  }

  /// Reads the first page, then the rest (a few at a time) until the total
  /// the first page reported.
  static Future<List<T>> _allPages<T>({
    required int pageSize,
    required Future<(List<T> items, int total)> Function(int offset) fetch,
  }) async {
    final (first, total) = await fetch(0);
    if (first.isEmpty || first.length >= total) return first;
    // Step by what a page actually returned, in case the server caps lower.
    final step = first.length;
    final offsets = <int>[
      for (var o = step; o < total && o ~/ step < _maxPages; o += step) o,
    ];
    final pages = <int, List<T>>{0: first};
    for (var i = 0; i < offsets.length; i += _parallelPages) {
      final batch = offsets.skip(i).take(_parallelPages).toList();
      final results = await Future.wait([
        for (final o in batch) fetch(o).then((r) => r.$1),
      ]);
      for (var j = 0; j < batch.length; j++) {
        pages[batch[j]] = results[j];
      }
      if (results.any((r) => r.isEmpty)) break;
    }
    final keys = pages.keys.toList()..sort();
    return [for (final k in keys) ...pages[k]!];
  }
}

final collectionsRepositoryProvider = Provider<CollectionsRepository>(
  (ref) => CollectionsRepository(ref.watch(gamebaseRepositoryProvider)),
);

/// Every published collection, in the team's order.
final collectionsProvider = FutureProvider.autoDispose<List<Collection>>(
  (ref) => ref.watch(collectionsRepositoryProvider).fetchCollections(),
);

final collectionOpeningsProvider = FutureProvider.autoDispose
    .family<List<CollectionOpening>, String?>(
      (ref, slug) =>
          ref.watch(collectionsRepositoryProvider).fetchOpenings(slug: slug),
    );

final collectionBooksForOpeningProvider = FutureProvider.autoDispose
    .family<List<Collection>, String>(
      (ref, eco) =>
          ref.watch(collectionsRepositoryProvider).fetchBooksForOpening(eco),
    );

final collectionOpeningContentsProvider = FutureProvider.autoDispose
    .family<CollectionContents, ({String slug, String eco})>((ref, key) async {
      final results = await Future.wait<Object>([
        ref.watch(collectionDetailProvider(key.slug).future),
        ref
            .watch(collectionsRepositoryProvider)
            .fetchGamesForOpening(key.slug, key.eco),
      ]);
      return CollectionContents(
        sections: (results[0] as Collection).sections,
        games: results[1] as List<CollectionGame>,
      );
    });

@immutable
class PublishedGamesBatch {
  const PublishedGamesBatch({
    required this.games,
    required this.total,
    required this.nextOffset,
    required this.hasMore,
  });
  final List<CollectionGame> games;
  final int total;
  final int nextOffset;
  final bool hasMore;
}

/// One collection by slug, with its About text and section tree.
final collectionDetailProvider = FutureProvider.autoDispose
    .family<Collection, String>(
      (ref, slug) =>
          ref.watch(collectionsRepositoryProvider).fetchCollection(slug),
    );

/// One collection's games (with PGN), by slug.
final collectionGamesProvider = FutureProvider.autoDispose
    .family<List<CollectionGame>, String>(
      (ref, slug) => ref.watch(collectionsRepositoryProvider).fetchGames(slug),
    );

/// One collection's players, by slug.
final collectionPlayersProvider = FutureProvider.autoDispose
    .family<List<CollectionPlayer>, String>(
      (ref, slug) =>
          ref.watch(collectionsRepositoryProvider).fetchPlayers(slug),
    );

/// The published books bound to one event page, for its About tab. An
/// event with no books, or a request that fails, is an empty list: the
/// books are a companion to the event, never a reason for it to show an
/// error.
final collectionBooksForEventProvider = FutureProvider.autoDispose
    .family<List<Collection>, CollectionEventAnchors>((ref, anchors) async {
      if (anchors.isEmpty) return const [];
      try {
        return await ref
            .watch(collectionsRepositoryProvider)
            .fetchBooksForEvent(anchors);
      } catch (e) {
        debugPrint('[Collections] books for event unavailable: $e');
        return const [];
      }
    });

/// The published books bound to one event collection (by its id), for that
/// collection's Books tab. Unlike [collectionBooksForEventProvider] a
/// failed read stays an error: on a tab of their own, "no books" would be a
/// wrong answer, so the tab says it could not load them and offers a retry.
final collectionBooksOfEventCollectionProvider = FutureProvider.autoDispose
    .family<List<Collection>, String>((ref, collectionId) {
      final anchors = CollectionEventAnchors(collections: [collectionId]);
      if (anchors.isEmpty) return Future.value(const <Collection>[]);
      return ref
          .watch(collectionsRepositoryProvider)
          .fetchBooksForEvent(anchors);
    });

/// Whether [error] is the server keeping a Premium collection's games from
/// this viewer (the paywall, not an error).
bool isCollectionPremiumGate(Object? error) =>
    error is CollectionsRequestException && error.isPremiumGate;

/// The paywall's feature id for a Premium collection: a fixed identifier
/// for the upgrade analytics, never the collection's own name or id.
String collectionPaywallFeatureId(CollectionKind kind) => switch (kind) {
  CollectionKind.book => 'collection_books',
  CollectionKind.event => 'collection_events',
  CollectionKind.analysis => 'collection_analysis',
};

/// Where a collection's paywall resumes: the collection page it opened on.
const String kCollectionPaywallReturnTo = 'collections/collection';

/// What the Games tab draws: the section tree and the games, read together
/// so the list never shows ungrouped and then regroups.
@immutable
class CollectionContents {
  const CollectionContents({required this.sections, required this.games});

  final List<CollectionSection> sections;
  final List<CollectionGame> games;
}

final collectionContentsProvider = FutureProvider.autoDispose
    .family<CollectionContents, String>((ref, slug) async {
      // Both requests start at once; Future.wait handles either one failing.
      final results = await Future.wait<Object>([
        ref.watch(collectionDetailProvider(slug).future),
        ref.watch(collectionGamesProvider(slug).future),
      ]);
      return CollectionContents(
        sections: (results[0] as Collection).sections,
        games: results[1] as List<CollectionGame>,
      );
    });

// Counters update independently of favorite ordering and existing saved rows.
final collectionEngagementCountsProvider =
    StateProvider.family<Map<String, dynamic>?, String>((ref, slug) => null);
final _collectionReaderId = FutureProvider<String>((ref) async {
  final preferences = await SharedPreferences.getInstance();
  final previous = preferences.getString('collection_reader_id');
  if (previous != null) return previous;
  final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  final id =
      '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  await preferences.setString('collection_reader_id', id);
  return id;
});

/// The signed-in permanent account, the only kind that can own a star.
String? _collectionStarAccount() {
  try {
    final user = Supabase.instance.client.auth.currentUser;
    return user == null || user.isAnonymous ? null : user.id;
  } catch (_) {
    return null;
  }
}

/// View and star counts as the server holds them.
///
/// Lives with the container, not a widget: a count answered after its page
/// closed still belongs in the store, and a star the server has not yet
/// confirmed waits here (and on disk) until it is.
class CollectionEngagement {
  CollectionEngagement(
    this._ref, {
    String? Function() account = _collectionStarAccount,
    Future<String?> Function() accessToken = collectionsSessionToken,
  }) : _account = account, // ignore: prefer_initializing_formals
       _accessToken = accessToken; // ignore: prefer_initializing_formals

  final Ref _ref;
  final String? Function() _account;
  final Future<String?> Function() _accessToken;

  /// When this device last heard a slug's counts from its own write. A
  /// catalog read that started before then is older and must not win.
  final _lastWrite = <String, DateTime>{};
  bool _refreshing = false;
  Future<void>? _flush;

  /// The queue when this device has no storage to keep it in.
  final _unsaved = <String, Map<String, bool>>{};

  Future<SharedPreferences?> _preferences() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  static String _pendingKey(String account) =>
      'collection_star_pending_$account';
  static String _backfilledKey(String account) =>
      'collection_star_backfilled_$account';

  void _apply(String slug, Map<String, dynamic> counts) {
    _lastWrite[slug] = DateTime.now();
    _ref.read(collectionEngagementCountsProvider(slug).notifier).state = counts;
  }

  /// Counts opening [collection] as a read. Counts never interrupt reading.
  Future<void> trackRead(Collection collection) async {
    try {
      final id = await _ref.read(_collectionReaderId.future);
      final counts = await _ref
          .read(gamebaseRepositoryProvider)
          .recordCollectionEngagement(collection.slug, {'viewerId': id});
      _apply(collection.slug, counts);
    } catch (_) {
      /* A missed count is not the reader's problem. */
    }
  }

  /// Records this account's star on [slug] and sends it. A star the server
  /// did not confirm stays queued and is sent again on the next refresh.
  Future<void> setStar(String slug, bool starred) async {
    final account = _account();
    if (account == null) return;
    final preferences = await _preferences();
    final pending = _pending(preferences, account)..[slug] = starred;
    await _store(preferences, account, pending);
    await flushStars();
  }

  /// Sends every star the server has not confirmed yet.
  Future<void> flushStars() =>
      _flush ??= _sendPendingStars().whenComplete(() => _flush = null);

  Future<void> _sendPendingStars() async {
    try {
      final account = _account();
      if (account == null) return;
      final preferences = await _preferences();
      await _queueEarlierStars(preferences, account);
      if (_pending(preferences, account).isEmpty) return;
      final token = await _accessToken();
      if (token == null) return;
      final api = _ref.read(gamebaseRepositoryProvider);
      final failed = <String>{};
      // Re-read each round: a star pressed while this runs joins the queue.
      while (true) {
        final next = _pending(
          preferences,
          account,
        ).entries.where((e) => !failed.contains(e.key)).firstOrNull;
        if (next == null) return;
        var settled = false;
        try {
          final counts = await api.recordCollectionEngagement(
            next.key,
            {'starred': next.value},
            bearer: token,
            star: true,
          );
          _apply(next.key, counts);
          settled = true;
        } catch (e) {
          // A collection that is gone, or a body the server will never
          // take, is dropped. Anything else is tried again later.
          final status = switch (e) {
            DioException() => e.response?.statusCode,
            CollectionsRequestException() => e.statusCode,
            _ => null,
          };
          settled = status == 400 || status == 404;
        }
        if (!settled) {
          failed.add(next.key);
          continue;
        }
        // Only what was sent is settled: a newer press stays queued.
        final pending = _pending(preferences, account);
        if (pending[next.key] == next.value) {
          pending.remove(next.key);
          await _store(preferences, account, pending);
        }
      }
    } catch (_) {
      /* The queue is on disk; the next refresh sends it. */
    }
  }

  /// Stars made before the server counted them, queued once per account.
  Future<void> _queueEarlierStars(
    SharedPreferences? preferences,
    String account,
  ) async {
    if (preferences == null) return;
    if (preferences.getBool(_backfilledKey(account)) ?? false) return;
    final favorites = _ref.read(favoriteEventsProvider).valueOrNull;
    if (favorites == null) return;
    const prefix = 'collection:';
    final pending = _pending(preferences, account);
    for (final favorite in favorites) {
      final slug = favorite.eventId.startsWith(prefix)
          ? favorite.eventId.substring(prefix.length)
          : favorite.metadata['kind'] == 'collection'
          ? favorite.metadata['slug']
          : null;
      if (slug is String && slug.isNotEmpty) {
        pending.putIfAbsent(slug, () => true);
      }
    }
    await _store(preferences, account, pending);
    await preferences.setBool(_backfilledKey(account), true);
  }

  Map<String, bool> _pending(SharedPreferences? preferences, String account) {
    if (preferences == null) return {...?_unsaved[account]};
    try {
      final raw = preferences.getString(_pendingKey(account));
      if (raw == null) return {};
      return {
        for (final entry in (jsonDecode(raw) as Map).entries)
          if (entry.value is bool) entry.key as String: entry.value as bool,
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _store(
    SharedPreferences? preferences,
    String account,
    Map<String, bool> pending,
  ) async {
    if (preferences == null) {
      _unsaved[account] = pending;
    } else if (pending.isEmpty) {
      await preferences.remove(_pendingKey(account));
    } else {
      await preferences.setString(_pendingKey(account), jsonEncode(pending));
    }
  }

  /// Reads every book's counts fresh. The catalog search is the one public
  /// read the server never caches, so this is what other readers did since.
  Future<void> refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      await flushStars();
      final started = DateTime.now();
      final repository = _ref.read(collectionsRepositoryProvider);
      var offset = 0;
      while (true) {
        final page = await repository.searchBooks(
          const CollectionSearchQuery(),
          offset,
        );
        for (final book in page.items) {
          final written = _lastWrite[book.slug];
          if (written != null && written.isAfter(started)) continue;
          final counts = _ref.read(
            collectionEngagementCountsProvider(book.slug).notifier,
          );
          final current = counts.state;
          if (current?['viewCount'] == book.viewCount &&
              current?['starCount'] == book.starCount) {
            continue;
          }
          counts.state = {
            'viewCount': book.viewCount,
            'starCount': book.starCount,
          };
        }
        offset += page.items.length;
        if (page.items.isEmpty || offset >= page.total) break;
      }
    } catch (_) {
      /* The counts on screen stay until the next refresh. */
    } finally {
      _refreshing = false;
    }
  }
}

final collectionEngagementProvider = Provider<CollectionEngagement>(
  CollectionEngagement.new,
);

Future<void> trackCollectionRead(WidgetRef ref, Collection collection) =>
    ref.read(collectionEngagementProvider).trackRead(collection);

final collectionFilteredContentsProvider = FutureProvider.autoDispose
    .family<
      CollectionContents,
      ({String slug, CollectionSearchQuery query, String? player})
    >((ref, key) async {
      final results = await Future.wait<Object>([
        ref.watch(collectionDetailProvider(key.slug).future),
        ref
            .watch(collectionsRepositoryProvider)
            .searchGames(key.slug, key.query, playerKey: key.player),
      ]);
      return CollectionContents(
        sections: (results[0] as Collection).sections,
        games: results[1] as List<CollectionGame>,
      );
    });
