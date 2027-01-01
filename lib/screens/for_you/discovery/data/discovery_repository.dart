import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/gamebase/miniatures/miniatures_models.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/tour/tour_repository.dart';
import 'package:chessever2/screens/chessboard/game_review/saved_game_report.dart';
import 'package:chessever2/screens/for_you/discovery/data/missed_chance_topic.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';
import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/screens/library/miniatures/miniatures_access.dart';
import 'package:chessever2/screens/library/utils/gamebase_game_to_games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:chessever2/utils/time_control_bonus.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final discoveryRepositoryProvider = Provider.autoDispose<DiscoveryRepository>((
  ref,
) {
  return DiscoveryRepository(
    client: () => Supabase.instance.client,
    games: ref.watch(gameRepositoryProvider),
    tours: ref.watch(tourRepositoryProvider),
    gamebase: ref.watch(gamebaseRepositoryProvider),
  );
});

/// Games per ranking page. One extra aggregate row detects the next page.
const int kMostLikedLimit = 12;

/// How far back Analyzed Games looks. The hourly report prewarm annotates
/// the strongest finished games of a rolling day, so three days holds a few
/// dozen of them.
const Duration kAnalyzedGamesWindow = Duration(days: 3);

/// Read-only data behind the Discovery page. Every method stands alone so a
/// failing section never takes another one down with it.
class DiscoveryRepository {
  DiscoveryRepository({
    required this.client,
    required this.games,
    required this.tours,
    required this.gamebase,
  });

  final SupabaseClient Function() client;
  final GameRepository games;
  final TourRepository tours;
  final GamebaseRepository gamebase;

  // -------------------------------------------------------------- Most Liked

  /// The community ranking for [query] (one calendar day, week, month or
  /// year), resolved to real games.
  ///
  /// A backend without the ranking function answers
  /// [MostLikedResult.notLive], and a refused Premium window answers
  /// [MostLikedResult.premiumRequired]; every other failure is thrown for
  /// the section to show.
  Future<MostLikedResult> fetchMostLiked(
    MostLikedQuery query, {
    int limit = kMostLikedLimit,
    MostLikedCursor? after,
  }) async {
    final pageSize = limit.clamp(1, 49);
    final window = query.window;
    Object? rows;
    var legacyPreview = false;
    try {
      rows = await client().rpc(
        'most_liked_ranking_page',
        params: {
          'p_from': window.from.toUtc().toIso8601String(),
          'p_to': window.to.toUtc().toIso8601String(),
          'p_limit': pageSize + 1,
          if (after != null) ...{
            'p_after_likes': after.likes,
            'p_after_game_id': after.gameId,
          },
        },
      );
    } catch (e) {
      switch (classifyMostLikedError(e)) {
        case MostLikedFailure.missingFunction:
          if (after != null) return const MostLikedResult.notLive();
          // Support a rolling deployment while the additive RPC is installed.
          try {
            rows = await client().rpc(
              'most_liked_ranking_preview',
              params: {
                'p_from': window.from.toUtc().toIso8601String(),
                'p_to': window.to.toUtc().toIso8601String(),
                'p_limit': pageSize,
              },
            );
            legacyPreview = true;
          } catch (fallbackError) {
            if (classifyMostLikedError(fallbackError) ==
                MostLikedFailure.missingFunction) {
              return const MostLikedResult.notLive();
            }
            rethrow;
          }
        case MostLikedFailure.premiumRequired:
          return const MostLikedResult.premiumRequired();
        case MostLikedFailure.other:
          rethrow;
      }
    }

    final ranked = parseMostLikedRows(rows);
    final counts = ranked.take(pageSize).toList();
    if (counts.isEmpty) return const MostLikedResult.ranked([]);

    final gamesById = await _resolveGames(
      counts.map((c) => c.gameId).toList(growable: false),
    );
    final eventNames = await _eventNames(gamesById.values);
    return MostLikedResult.ranked(
      assembleMostLikedEntries(
        counts: counts,
        gamesById: gamesById,
        eventNamesByTourId: eventNames,
        rankOffset: after?.rank ?? 0,
      ),
      nextCursor: !legacyPreview && ranked.length > pageSize
          ? (
              likes: counts.last.likes,
              gameId: counts.last.gameId,
              rank: (after?.rank ?? 0) + counts.length,
            )
          : null,
    );
  }

  /// Broadcast games first (one batched read of `games`), then whatever is
  /// left through the Gamebase archive, where Miniatures and explorer games
  /// live. An id neither knows is left out.
  Future<Map<String, GamesTourModel>> _resolveGames(List<String> ids) async {
    final byId = <String, GamesTourModel>{};
    try {
      for (final row in await _broadcastGames(ids)) {
        try {
          byId[row.id] = GamesTourModel.fromGame(row);
        } catch (e) {
          // A row without two named players cannot be drawn; skip it.
          talker.debug('[Discovery] skipped unreadable game ${row.id}: $e');
        }
      }
    } catch (e, st) {
      talker.handle(e, st, '[Discovery] most liked games lookup failed');
    }

    final missing = ids.where((id) => !byId.containsKey(id)).toList();
    if (missing.isEmpty) return byId;

    final archived = await Future.wait(
      missing.map((id) async {
        try {
          final game = await gamebase.getGameById(id);
          return game == null ? null : mapGamebaseGameToGamesTourModel(game);
        } catch (_) {
          return null;
        }
      }),
    );
    for (var i = 0; i < missing.length; i++) {
      final game = archived[i];
      if (game != null) byId[missing[i]] = game;
    }
    return byId;
  }

  /// The broadcast rows for [ids], the PGN left out: a finished game's
  /// columns already hold what its card, board preview and My Space
  /// snapshot show. The PGN is read afterwards, in one batch, only for the
  /// rows whose columns fall short ([discoveryGameNeedsPgn]), so every game
  /// comes out as the full read made it. When that second read fails, the
  /// rows stay as they are rather than drop out of the ranking.
  Future<List<Games>> _broadcastGames(List<String> ids) async {
    final rows = [
      for (final raw
          in await client()
              .from('games')
              .select(_gameListColumnsWithoutPgn)
              .inFilter('id', ids))
        Games.fromJson(Map<String, dynamic>.from(raw)),
    ];
    final needPgn = [
      for (final game in rows)
        if (discoveryGameNeedsPgn(game)) game.id,
    ];
    if (needPgn.isEmpty) return rows;

    final pgnById = <String, String>{};
    try {
      final pgnRows = await client()
          .from('games')
          .select('id,pgn')
          .inFilter('id', needPgn);
      for (final raw in pgnRows) {
        final id = raw['id']?.toString();
        final pgn = raw['pgn'];
        if (id != null && pgn is String && pgn.isNotEmpty) pgnById[id] = pgn;
      }
    } catch (e, st) {
      talker.handle(e, st, '[Discovery] most liked PGN fallback failed');
    }
    return [
      for (final game in rows)
        if (pgnById[game.id] case final pgn?) game.copyWith(pgn: pgn) else game,
    ];
  }

  /// Tour names for broadcast games, keyed by tour id. Decoration only: a
  /// failed lookup leaves the event line empty.
  Future<Map<String, String>> _eventNames(
    Iterable<GamesTourModel> games,
  ) async {
    final tourIds = games
        .where((g) => g.source == GameSource.supabase)
        .map((g) => g.tourId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (tourIds.isEmpty) return const {};
    try {
      final rows = await tours.getToursByIds(tourIds);
      return {
        for (final tour in rows)
          if (tour.name.trim().isNotEmpty) tour.id: tour.name.trim(),
      };
    } catch (e, st) {
      talker.handle(e, st, '[Discovery] event names lookup failed');
      return const {};
    }
  }

  // --------------------------------------------------------- Analyzed games

  /// A small recent preview for older Discovery surfaces. The Reports screen
  /// uses [fetchAnalyzedGamesPage] and has no age or total-result limit.
  Future<List<GamesTourModel>> fetchAnalyzedGames({
    int limit = 10,
    DateTime? now,
  }) async {
    if (limit <= 0) return const [];
    final since = (now ?? DateTime.now()).subtract(kAnalyzedGamesWindow);
    final page = await fetchAnalyzedGamesPage(
      pageSize: limit * 3,
      since: since,
    );
    return rankAnalyzedGames(page.items).take(limit).toList(growable: false);
  }

  /// Saved ChessEver reports, newest first, using only existing game columns.
  /// The cursor advances over raw candidates even if none pass PGN validation.
  /// Null timestamps follow dated games; id breaks ties in both groups.
  /// These predicates/order match `games_saved_reports_page_idx`: changing
  /// either requires checking the database plan, not only mocked HTTP tests.
  Future<AnalyzedGamesPage> fetchAnalyzedGamesPage({
    int pageSize = 30,
    AnalyzedGamesCursor? after,
    DateTime? since,
    DateTime? until,
    ReportGameType? gameType,
  }) async {
    if (pageSize <= 0) return const AnalyzedGamesPage(items: []);
    // All keeps its exact existing query, including on older backends. A type
    // reads the same table by tag. `report_games_by_type` is not called: since
    // 2026-10-30 production refuses any filter or order on it (42703), and the
    // fix may not touch the server, so its result and PGN binding are checked
    // per row below (`reportClassificationBinds`) instead.
    var query = client()
        .from('games')
        .select(
          gameType == null
              ? _analyzedGameColumns
              : '$_analyzedGameColumns, report_game_classification',
        )
        .inFilter('status', _kFinalStatuses.toList(growable: false))
        .like('pgn', r'%[\%eval %')
        .or(r'pgn.like.%$24%,pgn.ilike.%chessever_annotation%')
        // A Combined section's copies of its real sections' games.
        .eq('is_mirror', false);
    if (gameType != null) {
      query = query.contains('report_game_classification', {
        'tags': [gameType.key],
      });
    }
    if (since != null) {
      query = query.gte('last_move_time', since.toUtc().toIso8601String());
    }
    if (until != null) {
      query = query.lt('last_move_time', until.toUtc().toIso8601String());
    }
    if (after != null) {
      final time = after.lastMoveTime;
      if (time == null) {
        query = query.isFilter('last_move_time', null).gt('id', after.gameId);
      } else {
        // Quoted PostgREST literals keep punctuation in ids/timestamps from
        // changing the filter grammar. This OR is ANDed with the report filter.
        final timestamp = jsonEncode(time);
        final id = jsonEncode(after.gameId);
        query = query.or(
          'last_move_time.lt.$timestamp,'
          'and(last_move_time.eq.$timestamp,id.gt.$id),'
          'last_move_time.is.null',
        );
      }
    }
    final stopwatch = Stopwatch()..start();
    final List<Map<String, dynamic>> rows;
    try {
      rows = await query
          .order('last_move_time', ascending: false)
          .order('id', ascending: true)
          .limit(pageSize)
          // The list has an explicit Retry action. Bound a stalled connection
          // and avoid repeating unavailable-server requests behind the loader.
          .retry(enabled: false, requestTimeout: const Duration(seconds: 10));
    } catch (error) {
      if (gameType != null &&
          error is PostgrestException &&
          // A backend without the classification column (42703) or, from older
          // builds' point of view, without the function has no type filters.
          (error.code == 'PGRST202' ||
              error.code == '42883' ||
              error.code == '42703')) {
        throw const ReportGameTypesUnavailable();
      }
      final cause = error is PostgrestException
          ? 'database ${error.code ?? 'unknown'}'
          : error.runtimeType.toString();
      talker.warning(
        '[Reports] Page request failed: $cause '
        '(${stopwatch.elapsedMilliseconds} ms)',
      );
      rethrow;
    }

    return _readPage(_mapAnalyzedRows, (
      rows: rows,
      pageSize: pageSize,
      selectedTypes: const {},
      gameType: gameType,
    ));
  }

  /// One Reports page from the database-wide `search_report_games` RPC
  /// (`docs/reports_search_contract.md`). Every filter, the search text and
  /// the keyset cursor run on the server; the returned rows are in contract
  /// order (`last_move_time desc nulls last, id`), so this never sends an
  /// `order=` (a database re-sort is a different order and repeats rows).
  ///
  /// When the RPC is missing (PGRST202 / 42883), All, one type and one UTC
  /// day fall back to the legacy table read with `searchAvailable: false`;
  /// every other query throws [ReportsSearchUnavailable] instead of silently
  /// searching only loaded pages.
  Future<AnalyzedGamesPage> fetchReportGamesPage({
    int pageSize = 30,
    ReportsQuery query = const ReportsQuery(),
    AnalyzedGamesCursor? after,
  }) async {
    if (pageSize <= 0) return const AnalyzedGamesPage(items: []);
    final params = query.toRpcParams(
      limit: pageSize,
      afterTime: after?.lastMoveTime,
      afterId: after?.gameId,
    );
    final stopwatch = Stopwatch()..start();
    final List<Map<String, dynamic>> rows;
    try {
      rows = await client()
          .rpc('search_report_games', params: params)
          .select(_reportGameColumns)
          .retry(enabled: false, requestTimeout: const Duration(seconds: 10));
    } on PostgrestException catch (error) {
      if (_isMissingReportSearchRpc(error)) {
        if (query.canUseLegacyFallback) {
          final type = query.types.isEmpty ? null : query.types.first;
          final day = query.dateFrom;
          final page = await fetchAnalyzedGamesPage(
            pageSize: pageSize,
            after: after,
            gameType: type,
            since: day == null
                ? null
                : DateTime.utc(day.year, day.month, day.day),
            until: day == null
                ? null
                : DateTime.utc(day.year, day.month, day.day + 1),
          );
          return AnalyzedGamesPage(
            items: page.items,
            nextCursor: page.nextCursor,
            storyPlies: page.storyPlies,
            searchAvailable: false,
          );
        }
        throw const ReportsSearchUnavailable();
      }
      final cause = 'database ${error.code ?? 'unknown'}';
      talker.warning(
        '[Reports] RPC request failed: $cause '
        '(${stopwatch.elapsedMilliseconds} ms)',
      );
      rethrow;
    } catch (error) {
      talker.warning(
        '[Reports] RPC request failed: ${error.runtimeType} '
        '(${stopwatch.elapsedMilliseconds} ms)',
      );
      rethrow;
    }
    return _readPage(_mapReportRows, (
      rows: rows,
      pageSize: pageSize,
      selectedTypes: query.types,
      gameType: null,
    ));
  }

  /// White-side engine evaluation after every annotated move of [gameId],
  /// read from its stored PGN. Empty when it carries none. Only the `pgn`
  /// column is read: the curve needs nothing else from the row.
  Future<List<int>> fetchEvalCurve(String gameId) async {
    return parseEvalCurve(await games.getGamePgn(gameId));
  }

  // -------------------------------------------------------------- Miniatures

  /// Today's miniatures from the community index, strongest first. Only
  /// games a free account may open are kept (the Miniatures Today rule), so
  /// nothing on the rail leads to a paywall.
  Future<List<DiscoveryMiniature>> fetchTodayMiniatures({
    int limit = 12,
    DateTime? now,
  }) async => (await fetchTodayMiniaturesDay(limit: limit, now: now)).items;

  /// [fetchTodayMiniatures], with how many miniatures today holds in all:
  /// the index counts the whole day while only the first [limit] are read.
  Future<({List<DiscoveryMiniature> items, int total})>
  fetchTodayMiniaturesDay({int limit = 12, DateTime? now}) async {
    final page = await gamebase.getMiniatures(
      filter: MiniatureGamesFilter.defaultFilter.copyWith(
        window: MiniatureGamesWindow.today,
      ),
      limit: limit,
    );
    final reference = now ?? DateTime.now();
    final items = orderMiniaturesByDayAndAverageRating(page.items)
        .where(
          (item) => !isMiniatureGameLocked(
            item.date,
            isSubscribed: false,
            subscriptionLoading: false,
            now: reference,
          ),
        )
        .map(
          (item) => DiscoveryMiniature(
            game: item.toGamesTourModel(),
            moves: item.finalMoveNumber,
          ),
        )
        .toList(growable: false);
    return (items: items, total: math.max(page.total, items.length));
  }
}

/// Strongest first by the two players' average rating, then most recent,
/// then id, so the order never shuffles between reads.
List<GamesTourModel> rankAnalyzedGames(List<GamesTourModel> games) {
  int avg(GamesTourModel g) => discoveryAverageRating(g) ?? 0;

  final sorted = List<GamesTourModel>.of(games);
  sorted.sort((a, b) {
    final byRating = avg(b).compareTo(avg(a));
    if (byRating != 0) return byRating;
    final at = a.lastMoveTime;
    final bt = b.lastMoveTime;
    if (at != null && bt != null && at != bt) return bt.compareTo(at);
    return a.gameId.compareTo(b.gameId);
  });
  return sorted;
}

/// Statuses a game ends on. Anything else may still be moving, so its
/// columns can trail its PGN.
const Set<String> _kFinalStatuses = {'1-0', '0-1', '1/2-1/2'};

/// Whether the PGN changes anything [GamesTourModel.fromGame] makes of
/// [game] or that is drawn from it afterwards: the card, its board preview
/// ([discoveryHasRealPosition]) and the My Space snapshot
/// (`spaceGameCardParams`). Each place the model falls back to the PGN is
/// checked here: a game still in play, a missing last move, a position the
/// PGN replay would write differently, a clock the columns do not carry, a
/// second time period (topped up from the PGN's clock history) and an
/// unknown opening. A finished game whose columns hold all of it needs no
/// PGN at all.
bool discoveryGameNeedsPgn(Games game) {
  if (!_kFinalStatuses.contains(game.status?.trim())) return true;
  final players = game.players;
  // A row the model refuses anyway: the PGN would not rescue it.
  if (players == null ||
      players.length < 2 ||
      players[0].name.isEmpty ||
      players[1].name.isEmpty) {
    return false;
  }
  final lastMove = game.lastMove?.trim() ?? '';
  if (lastMove.isEmpty) return true;
  if (!_fenShowsMove(game.fen, lastMove)) return true;
  for (final (seconds, player) in [
    (game.lastClockWhite, players[0]),
    (game.lastClockBlack, players[1]),
  ]) {
    final clock = GamesTourModel.normalizeClockSeconds(
      clockSeconds: seconds,
      clockCentiseconds: player.clock,
    );
    if (clock == null) return true;
  }
  if (parseSecondaryTimePeriod(game.timeControlText) != null) return true;
  return !_knownOpening(game.eco) || !_knownOpening(game.openingName);
}

/// Whether [fen] already shows [lastMove] played (the mover's piece on its
/// target square, its origin empty) and is written exactly as a PGN replay
/// writes a position. Only then is the column the very string the model
/// would otherwise take from the PGN's final position, so the lean read and
/// the full one agree to the character.
bool _fenShowsMove(String? fen, String lastMove) {
  final raw = fen?.trim() ?? '';
  if (raw.isEmpty || lastMove.length < 4) return false;
  try {
    final position = Chess.fromSetup(Setup.parseFen(raw));
    if (position.fen != raw) return false;
    final move = Move.parse(lastMove.toLowerCase());
    if (move is! NormalMove) return false;
    final moved = position.board.pieceAt(move.to);
    return moved != null &&
        moved.color == position.turn.opposite &&
        position.board.pieceAt(move.from) == null;
  } catch (_) {
    return false;
  }
}

/// The model's own test for a usable ECO code or opening name.
bool _knownOpening(String? value) {
  final v = value?.trim().toUpperCase() ?? '';
  return v.isNotEmpty && v != '?' && v != 'UNKNOWN';
}

/// The broadcast game list columns, as `GameRepository` selects them, minus
/// the PGN and the `search` terms (neither is read to build a card).
const String _gameListColumnsWithoutPgn = '''
          id,
          round_id,
          round_slug,
          tour_id,
          tour_slug,
          name,
          fen,
          players,
          last_move,
          think_time,
          status,
          lichess_id,
          player_white,
          player_black,
          date_start,
          time_start,
          board_nr,
          last_move_time,
          game_day,
          last_clock_white,
          last_clock_black,
          eco,
          opening_name,
          tours!games_tour_id_fkey(
            avg_elo,
            tc:info->>tc,
            fide_tc:info->>fideTC,
            fide_tc_legacy:info->>fideTc,
            section_name:name,
            group_broadcasts!tours_group_broadcast_id_fkey(time_control)
          )
        ''';

/// A report with no `last_move_time` is listed under its `game_day` (or
/// `date_start`) as a UTC day. `Games.fromJson` parses a bare `YYYY-MM-DD`
/// as local midnight, so east of UTC the card would otherwise group under
/// the day before (contract §6).
GamesTourModel _normalizeUndatedReportDay(
  GamesTourModel game,
  Map<String, dynamic> raw,
) {
  if (raw['last_move_time'] != null) return game;
  final day =
      parseReportDay(raw['game_day'] as String?) ??
      parseReportDay(raw['date_start'] as String?);
  return day == null ? game : game.copyWith(lastMoveTime: day);
}

/// One page of rows as the isolate that reads them gets it.
typedef _ReportRows = ({
  List<Map<String, dynamic>> rows,
  int pageSize,
  Set<ReportGameType> selectedTypes,
  ReportGameType? gameType,
});

/// A page read from its rows, with why any of them was left out: the log
/// belongs to the main isolate.
typedef _ReadPage = ({AnalyzedGamesPage page, List<String> skipped});

/// Reads a page away from the main isolate: every row's PGN is parsed and
/// played through, which for one page is several frames of work. The names of
/// consultation pairs are known to the main isolate alone, so they are put on
/// the games here.
Future<AnalyzedGamesPage> _readPage(
  _ReadPage Function(_ReportRows) read,
  _ReportRows rows,
) async {
  final result = rows.rows.isEmpty
      ? read(rows)
      : await compute(read, rows, debugLabel: 'readReportRows');
  for (final reason in result.skipped) {
    talker.debug('[Discovery] skipped unreadable analyzed game: $reason');
  }
  final page = result.page;
  if (ConsultationPairRegistry.instance.isEmpty) return page;
  return AnalyzedGamesPage(
    items: [for (final game in page.items) _withConsultationPairs(game)],
    storyPlies: page.storyPlies,
    nextCursor: page.nextCursor,
    searchAvailable: page.searchAvailable,
  );
}

GamesTourModel _withConsultationPairs(GamesTourModel game) {
  final registry = ConsultationPairRegistry.instance;
  final white = registry.lookup(game.tourId, game.whitePlayer.name);
  final black = registry.lookup(game.tourId, game.blackPlayer.name);
  if (white == null && black == null) return game;
  return game.copyWith(
    whitePlayer: white == null ? null : game.whitePlayer.copyWith(pair: white),
    blackPlayer: black == null ? null : game.blackPlayer.copyWith(pair: black),
  );
}

/// A miniature is decided between move 3 and move 25, as the Miniatures
/// database says. The stored type has no lower end: a game that was over
/// after a move or two (a late arrival, a wrong pairing) carries it too.
bool _isTooShortForMiniature(Object? pgn) =>
    pgn is String && PgnGame.parsePgn(pgn).moves.mainline().take(5).length < 5;

/// Rows of the plain table read, for one type or for every report.
_ReadPage _mapAnalyzedRows(_ReportRows input) {
  final (:rows, :pageSize, selectedTypes: _, :gameType) = input;
  final finished = <GamesTourModel>[];
  final storyPlies = <String, int>{};
  final skipped = <String>[];
  for (final raw in rows) {
    try {
      if (!_kFinalStatuses.contains(raw['status']) ||
          !hasSavedGameReport(raw['pgn']) ||
          (gameType != null &&
              !reportClassificationBinds(
                raw['report_game_classification'],
                gameType,
                pgn: raw['pgn'],
                status: raw['status'],
              ))) {
        continue;
      }
      final game = _normalizeUndatedReportDay(
        GamesTourModel.fromGame(Games.fromJson(Map<String, dynamic>.from(raw))),
        raw,
      );
      if (!game.gameStatus.isFinished) continue;
      // Topic presentation only: preserve normal reports, stored stories and
      // every other tab. A later useful miss can replace an excluded first.
      final miss = gameType == ReportGameType.missedChance
          ? missedChanceTopicSelection(
              raw['report_game_classification'],
              game.pgn!,
              timeControlText: game.timeControlText,
            )
          : null;
      if (miss != null && !miss.include) continue;
      if (gameType == ReportGameType.miniature &&
          _isTooShortForMiniature(raw['pgn'])) {
        continue;
      }
      finished.add(game);
      final ply = gameType == ReportGameType.missedChance
          ? miss!.ply
          : gameType == null
          ? null
          : reportStoryPly(raw['report_game_classification'], gameType);
      if (ply != null) storyPlies[game.gameId] = ply;
    } catch (e) {
      skipped.add('$e');
    }
  }
  return (
    page: AnalyzedGamesPage(
      items: finished,
      storyPlies: storyPlies,
      nextCursor: rows.length < pageSize
          ? null
          : (
              lastMoveTime: rows.last['last_move_time'] as String?,
              gameId: rows.last['id'] as String,
            ),
    ),
    skipped: skipped,
  );
}

/// Rows of one RPC page: every row the server returns is a report that
/// matches the query. The client keeps only the `hasSavedGameReport`
/// assertion (skip and keep paging), the Missed Chance time-scramble rule
/// per selected tag, and the story ply of the first selected type.
_ReadPage _mapReportRows(_ReportRows input) {
  final (:rows, :pageSize, :selectedTypes, gameType: _) = input;
  final skipped = <String>[];
  final finished = <GamesTourModel>[];
  final storyPlies = <String, int>{};
  for (final raw in rows) {
    try {
      final rawPgn = raw['pgn'];
      if (!hasSavedGameReport(rawPgn)) continue;
      var game = GamesTourModel.fromGame(
        Games.fromJson(Map<String, dynamic>.from(raw)),
      );
      game = _normalizeUndatedReportDay(game, raw);
      if (!game.gameStatus.isFinished) continue;
      int? storyPly;
      if (selectedTypes.isNotEmpty) {
        final classification = raw['report_game_classification'];
        final tags = _classificationTags(classification);
        final carried = [
          for (final type in kReportsTypePriority)
            if (selectedTypes.contains(type) &&
                tags.contains(type.key) &&
                (type != ReportGameType.miniature ||
                    !_isTooShortForMiniature(rawPgn)))
              type,
        ];
        if (carried.isEmpty) continue;
        ({bool include, int? ply})? miss;
        if (carried.contains(ReportGameType.missedChance)) {
          miss = missedChanceTopicSelection(
            classification,
            game.pgn ?? (rawPgn is String ? rawPgn : ''),
            timeControlText: game.timeControlText,
          );
        }
        final onlyMissed =
            carried.length == 1 && carried.first == ReportGameType.missedChance;
        if (onlyMissed) {
          if (miss != null && !miss.include) continue;
          storyPly =
              miss?.ply ??
              reportStoryPly(classification, ReportGameType.missedChance);
        } else {
          for (final type in carried) {
            if (type == ReportGameType.missedChance) {
              if (miss != null && !miss.include) continue;
              storyPly = miss?.ply ?? reportStoryPly(classification, type);
              break;
            }
            storyPly = reportStoryPly(classification, type);
            break;
          }
        }
      }
      finished.add(game);
      if (storyPly != null) storyPlies[game.gameId] = storyPly;
    } catch (e) {
      skipped.add('$e');
    }
  }
  final last = rows.isEmpty ? null : rows.last;
  return (
    page: AnalyzedGamesPage(
      items: finished,
      storyPlies: storyPlies,
      nextCursor: rows.length < pageSize || last == null
          ? null
          : (
              // The raw JSON string, never parsed: a millisecond cursor skips
              // the 34,937 reports with sub-millisecond times (contract §4).
              lastMoveTime: last['last_move_time'] as String?,
              gameId: last['id'] as String,
            ),
    ),
    skipped: skipped,
  );
}

Set<String> _classificationTags(Object? classification) {
  if (classification is! Map) return const {};
  final tags = classification['tags'];
  if (tags is! List) return const {};
  return {
    for (final tag in tags)
      if (tag is String) tag,
  };
}

bool _isMissingReportSearchRpc(PostgrestException error) {
  if (error.code == 'PGRST202') return true;
  if (error.code == '42883') {
    final message = error.message.toLowerCase();
    return message.contains('search_report_games');
  }
  return false;
}

/// What `report_games_by_type` checked on the server: the classification is
/// tagged [type], and its stored result and PGN hash are still this game's.
/// A classification left behind by an edited result or PGN never lists.
bool reportClassificationBinds(
  Object? classification,
  ReportGameType type, {
  required Object? pgn,
  required Object? status,
}) {
  if (classification is! Map || pgn is! String || status is! String) {
    return false;
  }
  final tags = classification['tags'];
  return tags is List &&
      tags.contains(type.key) &&
      classification['result'] == status &&
      classification['pgnHash'] == md5.convert(utf8.encode(pgn)).toString();
}

/// Broadcast card metadata and the existing PGN used to recognize saved reports.
/// The first ply of [type]'s evidence in a stored report classification.
/// `report_games_by_type` only returns classifications bound to the game's
/// exact PGN and result, so the ply indexes that game's own mainline.
int? reportStoryPly(Object? classification, ReportGameType type) {
  if (classification is! Map) return null;
  final evidence = classification['evidence'];
  if (evidence is! List) return null;
  for (final item in evidence) {
    if (item is Map && item['type'] == type.key) {
      final ply = item['fromPly'];
      return ply is int && ply > 0 ? ply : null;
    }
  }
  return null;
}

const String _analyzedGameColumns = '''
          id,
          pgn,
          round_id,
          round_slug,
          tour_id,
          tour_slug,
          name,
          fen,
          players,
          last_move,
          think_time,
          status,
          search,
          lichess_id,
          player_white,
          player_black,
          date_start,
          time_start,
          board_nr,
          last_move_time,
          game_day,
          last_clock_white,
          last_clock_black,
          eco,
          opening_name,
          tours!games_tour_id_fkey(
            name,
            avg_elo,
            tc:info->>tc,
            fide_tc:info->>fideTC,
            fide_tc_legacy:info->>fideTc,
            section_name:name,
            group_broadcasts!tours_group_broadcast_id_fkey(name, time_control)
          )
        ''';

/// Columns of one `search_report_games` row. `report_game_classification`
/// is always read for the story ply of a selected report type; the embed
/// keeps the card's event and time control identical to the table read.
const String _reportGameColumns =
    '$_analyzedGameColumns, report_game_classification';
