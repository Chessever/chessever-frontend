// repositories/game_repository.dart
import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/utils/event_time_control.dart';
import 'package:chessever2/utils/time_control_bonus.dart';
import 'package:chessever2/repository/supabase/base_repository.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/utils/postgrest_or.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final gameRepositoryProvider = AutoDisposeProvider<GameRepository>((ref) {
  return GameRepository();
});

/// Chess title prefixes that may appear before player names
const _chessTitlePrefixes = [
  'GM ',
  'IM ',
  'FM ',
  'CM ',
  'NM ',
  'WGM ',
  'WIM ',
  'WFM ',
  'WCM ',
  'WNM ',
];

/// Strips chess title prefix from a player name if present.
/// e.g., "GM Nakamura, Hikaru" -> "Nakamura, Hikaru"
String _stripTitlePrefix(String playerName) {
  final trimmed = playerName.trim();
  for (final prefix in _chessTitlePrefixes) {
    if (trimmed.startsWith(prefix)) {
      return trimmed.substring(prefix.length).trim();
    }
  }
  return trimmed;
}

int? _parseRpcInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

@immutable
class TourGameSafetyNetSnapshot {
  const TourGameSafetyNetSnapshot({
    required this.id,
    this.roundId,
    this.roundSlug,
    this.status,
    this.players,
    this.boardNr,
    this.hasBegun = false,
  });

  factory TourGameSafetyNetSnapshot.fromJson(Map<String, dynamic> json) {
    return TourGameSafetyNetSnapshot(
      id: json['id'] as String,
      roundId: json['round_id'] as String?,
      roundSlug: json['round_slug'] as String?,
      status: json['status'] as String?,
      players: (json['players'] as List?)
          ?.map((p) => Player.fromJson(Map<String, dynamic>.from(p as Map)))
          .toList(growable: false),
      boardNr: (json['board_nr'] as num?)?.toInt(),
      hasBegun: json['last_move_time'] != null,
    );
  }

  final String id;
  final String? roundId;
  final String? roundSlug;
  final String? status;
  final List<Player>? players;
  final int? boardNr;

  /// It has a move. Not part of [differsFrom]: the roster does not follow moves.
  final bool hasBegun;

  bool differsFrom(Games game) =>
      (status != null && status != game.status) ||
      roundId != game.roundId ||
      roundSlug != game.roundSlug ||
      (boardNr != null && boardNr != game.boardNr) ||
      (players != null &&
          jsonEncode(
                players!.map((p) => (p.toJson()..remove('clock'))).toList(),
              ) !=
              jsonEncode(
                game.players
                    ?.map((p) => (p.toJson()..remove('clock')))
                    .toList(),
              ));

  Games mergeInto(Games game) => game.copyWith(
    roundId: roundId,
    roundSlug: roundSlug,
    status: status,
    players: players,
    boardNr: boardNr,
  );
}

const String _gameListSelectColumns = '''
          id,
          round_id,
          round_slug,
          tour_id,
          tour_slug,
          name,
          fen,
          pgn,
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
            avg_elo,
            tc:info->>tc,
            fide_tc:info->>fideTC,
            fide_tc_legacy:info->>fideTc,
            section_name:name,
            group_broadcasts!tours_group_broadcast_id_fkey(time_control)
          )
        ''';

/// [_gameListSelectColumns] without `pgn` and `search`: what the Feed ranks
/// on. Movetext is fetched afterwards for the games it picks.
/// Tour slugs of online series, for [GameRepository.getFeedCandidateGames]'s
/// over-the-board read. The Feed's `feedIsOnlineEvent` is the full rule and
/// still runs on every row; this only keeps the bulk off the wire.
const List<String> _onlineTourSlugPatterns = [
  '%titled-tuesday%',
  '%freestyle%',
  '%thursday%',
  '%collegiate-chess-league%',
  '%online%',
  '%bullet%',
  '%brawl%',
  '%titled-arena%',
  '%chess-com%',
  '%lichess%',
];

const String _feedCandidateSelectColumns = '''
          id,
          round_id,
          round_slug,
          tour_id,
          tour_slug,
          name,
          fen,
          players,
          last_move,
          status,
          lichess_id,
          player_white,
          player_black,
          date_start,
          time_start,
          board_nr,
          last_move_time,
          game_day,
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

/// Same column list as [_gameListSelectColumns], with what filtering by speed
/// needs ([wherePlayedAt]).
const String _gameListSelectColumnsAtSpeed = '''
          id,
          round_id,
          round_slug,
          tour_id,
          tour_slug,
          name,
          fen,
          pgn,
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
            avg_elo,
            tc:info->>tc,
            fide_tc:info->>fideTC,
            fide_tc_legacy:info->>fideTc,
            section_name:name,
            group_broadcasts!tours_group_broadcast_id_fkey(time_control)
          ),
          $playedAtColumns
        ''';

/// Lightweight projection for list/search surfaces. The full PGN is intentionally
/// excluded here; board navigation, save-to-folder, share, and GIF paths hydrate
/// it on demand through getGameWithPGN/getGamePgn.
const String _gameListPreviewSelectColumns = '''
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

/// [_gameListPreviewSelectColumns] with what says whether the event is played
/// online ([Games.playedOnline]).
const String _headToHeadSelectColumns = '''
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
            location:info->>location,
            group_broadcasts!tours_group_broadcast_id_fkey(time_control)
          )
        ''';

/// Same projection as [_gameListPreviewSelectColumns], with what filtering by
/// speed needs ([wherePlayedAt]).
const String _gameListPreviewSelectColumnsAtSpeed = '''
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
          ),
          $playedAtColumns
        ''';

/// What puts two players' games of one day in order ([DayPlace.roundStart]).
const String _roundStartColumn =
    'day_place:rounds!games_round_id_fkey(starts_at)';

/// What puts the Favorites list's games of one day in order ([DayPlace]).
const String _dayPlaceColumns =
    'day_place:rounds!games_round_id_fkey(starts_at,tours!rounds_tour_id_fkey('
    'group_broadcasts!tours_group_broadcast_id_fkey(id,max_avg_elo)))';

const int _tourGamesFetchPageSize = 1000;

/// PostgREST answers at most 1000 rows per request whatever `limit` asks for,
/// so a day wider than this is read in successive ranges.
const int _currentSmartGamesPageSize = 1000;

/// Legacy default for the public range helper. Complete smart-event reads
/// pass their own expanding boundary and never silently truncate a day.
const int _currentSmartGamesDayReadCap = 8000;

const Duration _currentSmartLiveMaxAge = Duration(hours: 8);

/// PostgREST `in` lists this long stay inside typical URL limits.
const int _smartEventInFilterChunkSize = 40;

/// Status values the Live chip (and the live-game clock predicates) count as
/// still running. Completed must exclude these — `.neq('status', '*')` alone
/// lets `ongoing` / `live` through as finished games.
const List<String> smartEventLiveGameStatuses = ['*', 'ongoing', 'live'];

@visibleForTesting
bool smartEventGameStatusIsLive(String? status) {
  final value = status?.trim().toLowerCase();
  return value == '*' || value == 'ongoing' || value == 'live';
}

@visibleForTesting
bool smartEventGameStatusIsCompleted(String? status) {
  if (status == null || status.trim().isEmpty) return false;
  return !smartEventGameStatusIsLive(status);
}

/// List projection for one smart-collection day. PGN is omitted so first paint
/// is not waiting on megabytes of movetext; the board hydrates it on open.
/// Broadcast identity travels with the row so About / Standings do not need a
/// second round-trip through `group_broadcasts_current`.
const String _smartEventDaySelectColumns = '''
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
            name,
            avg_elo,
            tc:info->>tc,
            fide_tc:info->>fideTC,
            fide_tc_legacy:info->>fideTc,
            section_name:name,
            group_broadcasts!tours_group_broadcast_id_fkey(
              id,
              name,
              max_avg_elo,
              time_control,
              date_start,
              date_end
            )
          )
        ''';

/// One whole day of a smart collection.
///
/// Smart collections paginate by day, never inside one: a day is either fully
/// loaded or not loaded at all, so [games] is every in-scope game on [day].
class CurrentSmartEventDayPage {
  const CurrentSmartEventDayPage({
    required this.day,
    required this.games,
    required this.nextDay,
    this.nextDayIsBoundary = false,
  });

  final DateTime day;
  final List<Games> games;

  /// Next older day that holds candidate games, or null when history ends.
  /// With [nextDayIsBoundary], this is instead an exclusive upper boundary
  /// to resolve on demand, allowing loaded games to display immediately.
  final DateTime? nextDay;

  /// Opt-in cursor shape. Existing callers keep receiving a resolved day.
  final bool nextDayIsBoundary;

  bool get hasMore => nextDay != null;
}

/// `game_day` is a `date` column and is the day key the UI groups on, so it is
/// the pagination cursor. Formats it the way PostgREST compares dates.
String formatSmartEventDay(DateTime day) {
  return '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

/// The day rows of a Repertoire feed, read through `repertoire_games`.
///
/// [_smartEventDaySelectColumns] with every other column the feed's filters
/// and orders name ([_applyCurrentSmartEventPredicates], the filter chain,
/// the day order): `is_mirror` and `player_max_rating`, and the rounds the
/// started-round filter reads. PostgREST 12.2 builds an RPC's result from
/// the selected columns only, so a filter or an order on a column left out
/// answers 400 (`42703`); later documentation filters on unselected columns
/// too. Selecting them all is valid on both, and should a server still
/// reject the request, the feed reads by ECO code alone
/// ([repertoireRpcRejected]).
const String _repertoireDaySelectColumns =
    '$_smartEventDaySelectColumns,\n'
    'is_mirror,\n'
    'player_max_rating,\n'
    'rounds!games_round_id_fkey!inner(starts_at)';

/// What a Repertoire refresh reads first of a day ([RepertoireRowStamp]):
/// whether a game is new or changed, plus every column the feed's filters
/// name ([_repertoireDaySelectColumns]). A search names five more; with
/// event time controls, the broadcast's control is read to apply them.
/// `players` (about 210 characters a row) carries the names and ratings a
/// relay corrects on a game that no longer moves.
@visibleForTesting
String repertoireStampSelectColumns({
  required bool search,
  required bool timeControls,
}) => [
  'id',
  'tour_id',
  'is_mirror',
  'status',
  'last_move',
  'last_move_time',
  'last_clock_white',
  'last_clock_black',
  'player_max_rating',
  'players',
  'game_day',
  'date_start',
  'lichess_id',
  'eco',
  if (search) ...['name', 'player_white', 'player_black', 'opening_name'],
  'rounds!games_round_id_fkey!inner(starts_at)',
  if (timeControls)
    'tours!games_tour_id_fkey('
        'fide_tc:info->>fideTC,fide_tc_legacy:info->>fideTc,'
        'group_broadcasts!tours_group_broadcast_id_fkey(time_control))',
].join(',');

/// How many ids one refresh read of full rows names: a short URL.
const int _repertoireIdChunkSize = 100;

/// One game of a Repertoire day as a refresh first reads it: enough to tell
/// a new or changed game from the one already loaded, never the game.
@immutable
class RepertoireRowStamp {
  const RepertoireRowStamp({
    required this.id,
    this.status,
    this.lastMoveTime,
    this.gameDay,
    this.timeControl,
    this.players = '',
  });

  factory RepertoireRowStamp.fromJson(Map<dynamic, dynamic> row) {
    DateTime? time(Object? raw) =>
        raw is String ? DateTime.tryParse(raw) : null;
    final players = row['players'];
    return RepertoireRowStamp(
      id: row['id'] as String,
      status: row['status'] as String?,
      lastMoveTime: time(row['last_move_time']),
      gameDay: time(row['game_day']),
      timeControl: _speedOfSection(row['tours']),
      players: players is List
          ? _playersMark([
              for (final player in players)
                if (player is Map)
                  Player.fromJson(Map<String, dynamic>.from(player)),
            ])
          : '',
    );
  }

  factory RepertoireRowStamp.ofGame(Games game) => RepertoireRowStamp(
    id: game.id,
    status: game.status,
    lastMoveTime: game.lastMoveTime,
    gameDay: game.gameDay,
    timeControl: game.timeControl,
    players: _playersMark(game.players ?? const []),
  );

  /// The players as a card shows them, read through [Player.fromJson] on
  /// both sides so a stamp and a decoded game agree: name, title, rating,
  /// FIDE id and federation, never the clock (it moves with the game).
  static String _playersMark(List<Player> players) => [
    for (final player in players)
      '${player.name}~${player.title}~${player.rating}~'
          '${player.fideId}~${player.fed}',
  ].join(';');

  final String id;
  final String? status;
  final DateTime? lastMoveTime;
  final DateTime? gameDay;

  /// The broadcast's time control, read only when the feed is narrowed by
  /// one.
  final String? timeControl;

  /// The players' names, titles, ratings, FIDE ids and federations: a relay
  /// corrects these on a game whose status and last move stay the same.
  final String players;

  /// Equal for two reads of the same game exactly when its status, its last
  /// move, its day and its players are the same. A change to any other
  /// column alone (the event's name, the opening's name) reaches a loaded
  /// card at the next full read: a pull, or a reload.
  String get key =>
      '${status ?? ''}|'
      '${lastMoveTime?.toUtc().microsecondsSinceEpoch ?? ''}|'
      '${gameDay == null ? '' : formatSmartEventDay(gameDay!)}|'
      '$players';
}

/// What a refresh read of full rows by id brought back.
class RepertoireGamesById {
  const RepertoireGamesById({required this.games, required this.rejected});

  static const none = RepertoireGamesById(games: [], rejected: {});

  /// The rows that pass every filter of the feed, as a day read sorts them.
  final List<Games> games;

  /// Ids read again that the feed's own filters now leave out (time
  /// control, result, rating). An id asked for that is in neither set was
  /// not on the day any more.
  final Set<String> rejected;
}

/// The arguments of `repertoire_games` for [match] on the inclusive UTC game
/// days [from]..[to]. Every list always travels, empty when it holds
/// nothing: the request is a POST, so they go as JSON arrays in its body.
/// `p_unindexed_eco_codes` lists, for the games the server has not indexed,
/// the codes of the named lines matched by position.
@visibleForTesting
Map<String, dynamic> repertoireGamesRpcParams(
  RepertoireMatch match, {
  required DateTime from,
  required DateTime to,
}) => {
  'p_position_keys': match.positionKeys,
  'p_eco_codes': match.ecoCodes,
  'p_unindexed_eco_codes': match.unindexedEcoCodes,
  'p_day_from': formatSmartEventDay(from),
  'p_day_to': formatSmartEventDay(to),
};

/// What a Repertoire feed asks a server without the position RPCs:
/// [extraFilter] with the ECO codes of every opening, named lines included,
/// exactly the query builds up to 39.34.1 send. Null when no opening is
/// saved: an ECO query has nothing to ask for, and must never ask for all.
@visibleForTesting
GameFilter? repertoireEcoOnlyFilter(
  RepertoireMatch match,
  GameFilter? extraFilter,
) {
  final codes = match.fallbackEcoCodes;
  if (codes.isEmpty) return null;
  return (extraFilter ?? GameFilter()).copyWith(
    eco: GameEcoFilter.anyOf([
      for (final code in codes) GameEcoFilter(code: code),
    ]),
  );
}

/// PostgREST (`PGRST202`) or Postgres (`42883`) knows no such function: the
/// server predates an additive RPC. Every other failure is a real one.
bool _isMissingFunction(PostgrestException error) =>
    error.code == 'PGRST202' || error.code == '42883';

/// Whether [error], the answer to a Repertoire read through
/// `repertoire_games` or `repertoire_newest_day`, says this server cannot
/// take the request as it is built: it has no such function (`PGRST202`, or
/// `42883` naming one of the two, never a helper missing inside one), or it
/// rejects the request's shape (`PGRST100` parse, `PGRST200` relationship,
/// `PGRST203` overload, `42703` column). The feed then reads by ECO code
/// alone. A timeout (`57014`), a network failure and every other error are
/// real ones and propagate.
@visibleForTesting
bool repertoireRpcRejected(PostgrestException error) => switch (error.code) {
  'PGRST202' || 'PGRST100' || 'PGRST200' || 'PGRST203' || '42703' => true,
  '42883' =>
    error.message.contains('repertoire_games') ||
        error.message.contains('repertoire_newest_day'),
  _ => false,
};

/// Whether this session's Repertoire feeds read by ECO code alone, as a
/// server without the position feed answered
/// ([GameRepository.repertoireRpcsMissing]). Rebuilds what watches it when
/// that changes: on a fallback, and when a later read is answered again.
final repertoireRpcsMissingProvider = Provider.autoDispose<bool>((ref) {
  final missing = GameRepository.repertoireRpcsMissingListenable;
  void changed() => ref.invalidateSelf();
  missing.addListener(changed);
  ref.onDispose(() => missing.removeListener(changed));
  return missing.value;
});

/// Average of the two structured player ratings. Both sides must be rated —
/// a 2600 paired with an unrated player is not a GM game. Matches desktop.
int gameStructuredAverageRating(Games game) {
  final players = game.players;
  if (players == null || players.length < 2) return 0;

  final whiteElo = players.first.rating;
  final blackElo = players[1].rating;
  if (whiteElo <= 0 || blackElo <= 0) return 0;
  return (whiteElo + blackElo) ~/ 2;
}

@visibleForTesting
bool shouldFetchAnotherTourGamesPage(
  int fetchedCount, {
  int pageSize = _tourGamesFetchPageSize,
}) {
  return fetchedCount == pageSize;
}

/// Maps a `GameFilter` to the named-parameter map consumed by the Supabase
/// RPCs (`get_distinct_dates_for_*`, etc). Keeps the mapping in one place so
/// every server-side query layers in the same filters.
Map<String, dynamic> _gameFilterRpcParams(GameFilter? filter) {
  final params = <String, dynamic>{};
  if (filter == null) return params;

  // Live / completed
  switch (filter.live) {
    case GameLiveFilter.live:
      params['p_status'] = 'live';
      break;
    case GameLiveFilter.completed:
      params['p_status'] = 'completed';
      break;
    case GameLiveFilter.all:
      break;
  }

  // Result
  switch (filter.result) {
    case GameResultFilter.whiteWins:
      params['p_result'] = '1-0';
      break;
    case GameResultFilter.blackWins:
      params['p_result'] = '0-1';
      break;
    case GameResultFilter.draw:
      params['p_result'] = '1/2';
      break;
    case GameResultFilter.all:
      break;
  }

  // Time control → DB tag on group_broadcasts
  final tc = _timeControlDbValue(filter.timeControl);
  if (tc != null) params['p_time_control'] = tc;

  // Year range — only send when narrowed
  if (filter.minYear != GameFilter.defaultMinYear) {
    params['p_min_year'] = filter.minYear;
  }
  if (filter.maxYear < DateTime.now().year) {
    params['p_max_year'] = filter.maxYear;
  }

  // Rating range — only send when narrowed
  if (filter.minRating > GameFilter.defaultMinRating) {
    params['p_min_rating'] = filter.minRating;
  }
  if (filter.maxRating < GameFilter.absoluteMaxRating) {
    params['p_max_rating'] = filter.maxRating;
  }

  // ECO prefix
  if (!filter.eco.isAll && !filter.eco.hasMultiplePrefixes) {
    params['p_eco'] = filter.eco.ecoPrefixes.single;
  }

  // Color (white / black side)
  switch (filter.color) {
    case GameColorFilter.white:
      params['p_color'] = 'white';
      break;
    case GameColorFilter.black:
      params['p_color'] = 'black';
      break;
    case GameColorFilter.all:
      break;
  }
  return params;
}

/// The parameters of `get_live_game_ids` for a scope, or null when the scope
/// is empty (no tours, no parsable FIDE id, a blank country): nothing in it
/// can be in play.
///
/// [filter] maps as the Favorites and Countrymen RPCs map it
/// ([_gameFilterRpcParams]), with two differences that match what those
/// lists query: ECO goes as the exact codes (`p_eco_codes`, as
/// [applyEcoFilterToSupabaseQuery] filters), and a country's rating floor
/// is its [minElo] raised to the filter's minimum, always sent, as the
/// Countrymen list sends it (`player_max_rating >= floor`).
@visibleForTesting
Map<String, dynamic>? liveGameIdsRpcParams({
  List<String>? tourIds,
  List<String>? fideIds,
  String? countryCode,
  int minElo = 0,
  GameFilter? filter,
}) {
  final params = <String, dynamic>{};
  if (tourIds != null) {
    final ids = {
      for (final id in tourIds)
        if (id.trim().isNotEmpty) id.trim(),
    }.toList()..sort();
    if (ids.isEmpty) return null;
    params['p_tour_ids'] = ids;
  }
  if (fideIds != null) {
    final ids = {
      for (final id in fideIds) ?int.tryParse(id.trim()),
    }.where((id) => id > 0).toList()..sort();
    if (ids.isEmpty) return null;
    params['p_fide_ids'] = ids;
  }
  final filterParams = _gameFilterRpcParams(filter)..remove('p_eco');
  if (filter != null && !filter.eco.isAll) {
    filterParams['p_eco_codes'] = filter.eco.exactEcoCodes;
  }
  if (countryCode != null) {
    final code = countryCode.trim().toUpperCase();
    if (code.isEmpty) return null;
    params['p_country_code'] = code;
    final floor = filter == null
        ? minElo
        : (minElo > filter.minRating ? minElo : filter.minRating);
    filterParams['p_min_rating'] = floor;
  }
  return {...params, ...filterParams};
}

/// [playedSpeed] of a `tours` embed with its event's.
String? _speedOfSection(Object? tour) {
  if (tour is! Map) return null;
  final event = tour['group_broadcasts'];
  return playedSpeed(
    section: (tour['fide_tc'] ?? tour['fide_tc_legacy']) as String?,
    event: event is Map ? event['time_control'] as String? : null,
  );
}

String? _timeControlDbValue(GameTimeControlFilter tc) {
  switch (tc) {
    case GameTimeControlFilter.classical:
      return 'standard';
    case GameTimeControlFilter.rapid:
      return 'rapid';
    case GameTimeControlFilter.blitz:
      return 'blitz';
    case GameTimeControlFilter.all:
      return null;
  }
}

@visibleForTesting
dynamic applyEcoFilterToSupabaseQuery(dynamic query, GameEcoFilter eco) {
  if (eco.isAll) return query;
  final codes = eco.exactEcoCodes;
  if (codes.length == 1) {
    return query.eq('eco', codes.single);
  }
  return query.inFilter('eco', codes);
}

/// Status values that map to GameResultFilter.draw on the games table. The
/// table is denormalized and historic rows use any of these three encodings.
const List<String> _drawStatusValues = ['1/2', '1/2-1/2', '½-½'];

DateTime _todayUtc([DateTime? now]) {
  final nowUtc = (now ?? DateTime.now()).toUtc();
  return DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day);
}

String _dateKey(DateTime date) {
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

String _currentLiveDayFilter() {
  final todayUtc = _todayUtc();
  final nextDayUtc = todayUtc.add(const Duration(days: 1));
  final dateStr = _dateKey(todayUtc);

  return 'and(last_move_time.gte.${todayUtc.toIso8601String()},last_move_time.lt.${nextDayUtc.toIso8601String()}),'
      'and(last_move_time.is.null,game_day.eq.$dateStr),'
      'and(last_move_time.is.null,game_day.is.null,date_start.eq.$dateStr)';
}

String _yearLowerBoundFilter(int year) {
  final startUtc = DateTime.utc(year).toIso8601String();
  final dateStr = '$year-01-01';
  return 'game_day.gte.$dateStr,'
      'and(game_day.is.null,last_move_time.gte.$startUtc),'
      'and(game_day.is.null,last_move_time.is.null,date_start.gte.$dateStr)';
}

String _yearUpperBoundFilter(int year) {
  final nextYearUtc = DateTime.utc(year + 1).toIso8601String();
  final nextYearDateStr = '${year + 1}-01-01';
  return 'game_day.lt.$nextYearDateStr,'
      'and(game_day.is.null,last_move_time.lt.$nextYearUtc),'
      'and(game_day.is.null,last_move_time.is.null,date_start.lt.$nextYearDateStr)';
}

const _smartEventSearchColumns = [
  'name',
  'player_white',
  'player_black',
  'eco',
  'opening_name',
];

/// Builds the raw PostgREST `or` expression used by the Games search.
///
/// `.or()` accepts PostgREST grammar rather than plain values, so user text
/// must be quoted. Escaping backslashes first keeps an escaped quote from
/// terminating the value and prevents names such as `Carlsen, Magnus` from
/// being parsed as an extra filter branch.
@visibleForTesting
String buildGameSearchOrFilter(String searchText) {
  return orContains(const ['name', 'eco', 'opening_name'], searchText);
}

/// Adds every server-side predicate shared by Favorites date and search
/// queries. Kept public-for-testing so the complete filter matrix can be
/// verified without issuing thousands of network requests.
@visibleForTesting
dynamic applyFavoritesFilterToSupabaseQuery({
  required dynamic query,
  required GameFilter? filter,
  required List<int> fideIds,
  required String? timeControlDbValue,
}) {
  if (filter == null || !filter.hasActiveFilters) return query;

  switch (filter.live) {
    case GameLiveFilter.live:
      query = query.or('status.is.null,status.eq.*');
      query = query.or(_currentLiveDayFilter());
      break;
    case GameLiveFilter.completed:
      query = query.not('status', 'is', null).neq('status', '*');
      break;
    case GameLiveFilter.all:
      break;
  }

  switch (filter.result) {
    case GameResultFilter.whiteWins:
      query = query.eq('status', '1-0');
      break;
    case GameResultFilter.blackWins:
      query = query.eq('status', '0-1');
      break;
    case GameResultFilter.draw:
      query = query.inFilter('status', _drawStatusValues);
      break;
    case GameResultFilter.all:
      break;
  }

  if (timeControlDbValue != null) {
    query = wherePlayedAt(query, timeControlDbValue);
  }

  if (filter.minRating > GameFilter.defaultMinRating) {
    query = query.gte('player_max_rating', filter.minRating);
  }
  if (filter.maxRating < GameFilter.absoluteMaxRating) {
    query = query.lte('player_max_rating', filter.maxRating);
  }

  query = applyEcoFilterToSupabaseQuery(query, filter.eco);

  if (filter.minYear != GameFilter.defaultMinYear) {
    query = query.or(_yearLowerBoundFilter(filter.minYear));
  }
  if (filter.maxYear < DateTime.now().year) {
    query = query.or(_yearUpperBoundFilter(filter.maxYear));
  }

  if (filter.color != GameColorFilter.all && fideIds.isNotEmpty) {
    final idx = filter.color == GameColorFilter.white ? 0 : 1;
    final ids = fideIds.join(',');
    query = query.filter('players->$idx->>fideId', 'in', '($ids)');
  }
  return query;
}

/// Countrymen counterpart to [applyFavoritesFilterToSupabaseQuery].
@visibleForTesting
dynamic applyCountryFilterToSupabaseQuery({
  required dynamic query,
  required GameFilter? filter,
  required String countryCode,
  required String? timeControlDbValue,
}) {
  if (filter == null || !filter.hasActiveFilters) return query;

  switch (filter.live) {
    case GameLiveFilter.live:
      query = query.or('status.is.null,status.eq.*');
      query = query.or(_currentLiveDayFilter());
      break;
    case GameLiveFilter.completed:
      query = query.not('status', 'is', null).neq('status', '*');
      break;
    case GameLiveFilter.all:
      break;
  }

  switch (filter.result) {
    case GameResultFilter.whiteWins:
      query = query.eq('status', '1-0');
      break;
    case GameResultFilter.blackWins:
      query = query.eq('status', '0-1');
      break;
    case GameResultFilter.draw:
      query = query.inFilter('status', _drawStatusValues);
      break;
    case GameResultFilter.all:
      break;
  }

  if (timeControlDbValue != null) {
    query = wherePlayedAt(query, timeControlDbValue);
  }

  if (filter.minRating > GameFilter.defaultMinRating) {
    query = query.gte('player_max_rating', filter.minRating);
  }
  if (filter.maxRating < GameFilter.absoluteMaxRating) {
    query = query.lte('player_max_rating', filter.maxRating);
  }

  query = applyEcoFilterToSupabaseQuery(query, filter.eco);

  if (filter.minYear != GameFilter.defaultMinYear) {
    query = query.or(_yearLowerBoundFilter(filter.minYear));
  }
  if (filter.maxYear < DateTime.now().year) {
    query = query.or(_yearUpperBoundFilter(filter.maxYear));
  }

  if (filter.color != GameColorFilter.all) {
    final idx = filter.color == GameColorFilter.white ? 0 : 1;
    query = query.eq('players->$idx->>fed', countryCode);
  }
  return query;
}

bool _isSameCalendarDay(DateTime left, DateTime right) {
  return left.year == right.year &&
      left.month == right.month &&
      left.day == right.day;
}

List<DateTime> _filterDatesForLiveFilter(
  List<DateTime> dates,
  GameFilter? filter,
) {
  if (filter?.live != GameLiveFilter.live) return dates;
  final todayUtc = _todayUtc();
  return dates.where((date) => _isSameCalendarDay(date, todayUtc)).toList();
}

class GameRepository extends BaseRepository {
  bool _smartEventDayRpcAvailable = true;

  /// When a Repertoire RPC last met a server that cannot take it
  /// ([repertoireRpcRejected]). For [repertoireRpcsRetryAfter] from then,
  /// across repository instances, Repertoire reads go by ECO code alone
  /// without asking, so a feed that refreshes itself does not ask such a
  /// server again and again. Null asks at the next read.
  static DateTime? _repertoireRpcsRejectedAt;

  static final ValueNotifier<bool> _repertoireRpcsMissing = ValueNotifier(
    false,
  );

  static DateTime Function() _repertoireClock = DateTime.now;

  /// How long a fallback holds before a read asks the RPCs again.
  static const Duration repertoireRpcsRetryAfter = Duration(minutes: 10);

  /// Whether this session's Repertoire feeds are answered by ECO code alone
  /// because the server has no position RPCs: saved positions and named
  /// lines then have no live or recent games. It changes only when a server
  /// answers: true on a fallback, false once a read through the RPCs works.
  static bool get repertoireRpcsMissing => _repertoireRpcsMissing.value;

  /// [repertoireRpcsMissing], for what rebuilds when it changes
  /// ([repertoireRpcsMissingProvider]).
  static ValueListenable<bool> get repertoireRpcsMissingListenable =>
      _repertoireRpcsMissing;

  /// The next Repertoire read asks the RPCs again, however recent the last
  /// fallback: the reader pulled to refresh. What the feeds show changes
  /// only once that read is answered.
  static void retryRepertoireRpcs() => _repertoireRpcsRejectedAt = null;

  /// Whether the next Repertoire read goes by ECO code alone without asking
  /// the RPCs: a server rejected them less than [repertoireRpcsRetryAfter]
  /// ago and no pull has asked for them since ([retryRepertoireRpcs]).
  static bool get repertoireRpcsHeldBack {
    final rejectedAt = _repertoireRpcsRejectedAt;
    return rejectedAt != null &&
        _repertoireClock().difference(rejectedAt) < repertoireRpcsRetryAfter;
  }

  static void _repertoireRpcsAnswered({required bool missing}) {
    _repertoireRpcsRejectedAt = missing ? _repertoireClock() : null;
    _repertoireRpcsMissing.value = missing;
  }

  @visibleForTesting
  static void debugResetRepertoireRpcs({DateTime Function()? clock}) {
    _repertoireRpcsRejectedAt = null;
    _repertoireRpcsMissing.value = false;
    _repertoireClock = clock ?? DateTime.now;
  }

  /// As after a server rejected a Repertoire RPC just now.
  @visibleForTesting
  static void debugRejectRepertoireRpcs() =>
      _repertoireRpcsAnswered(missing: true);

  /// As after a read through the Repertoire RPCs was answered just now.
  @visibleForTesting
  static void debugAnswerRepertoireRpcs() =>
      _repertoireRpcsAnswered(missing: false);

  /// A Repertoire read: [rpc] through the position RPCs, unless a server
  /// rejected them within [repertoireRpcsRetryAfter]; then, or when the
  /// server rejects them now ([repertoireRpcRejected]), [ecoOnly], the read
  /// builds up to 39.34.1 send. An empty [match] asks the RPCs nothing and
  /// is [nothing]. Every other failure propagates.
  Future<T> _repertoireRead<T>(
    RepertoireMatch match, {
    required Future<T> Function() rpc,
    required Future<T> Function() ecoOnly,
    required T nothing,
  }) async {
    if (!repertoireRpcsHeldBack) {
      if (match.isEmpty) return nothing;
      try {
        final result = await rpc();
        _repertoireRpcsAnswered(missing: false);
        return result;
      } on PostgrestException catch (error) {
        if (!repertoireRpcRejected(error)) rethrow;
        _repertoireRpcsAnswered(missing: true);
      }
    }
    return ecoOnly();
  }

  List<int> _parseFideIds(List<String> fideIds) {
    return fideIds.map((id) => int.tryParse(id)).whereType<int>().toList();
  }

  int? _parseFideId(String fideId) => int.tryParse(fideId);

  String _normalizeCountryCode(String countryCode) {
    return countryCode.trim().toUpperCase();
  }

  // Fetch games by round ID
  Future<List<Games>> getGamesByRoundId(String roundId) async {
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('round_id', roundId)
          .order('id', ascending: true);

      final games = (response as List)
          .map((json) => Games.fromJson(json))
          .toList();
      return _deduplicateGames(games);
    });
  }

  /// Every game of an event, with who played whom and how it ended only. The
  /// rows carry nothing else and must not replace a loaded game. With [rounds]
  /// only the games of those.
  Future<List<Games>> getEventResults(
    String tourId, {
    Set<String>? rounds,
  }) => _getTourGames(
    tourId,
    rounds: rounds,
    columns:
        'id,round_id,round_slug,tour_id,tour_slug,status,last_move,players',
  );

  /// Whether any game of an event came with a chess.com rating. At most one
  /// row is read.
  Future<bool> hasOnlineRatings(String tourId) => handleApiCall(() async {
    final rows = await supabase
        .from('games')
        .select('id')
        .eq('tour_id', tourId)
        .or(
          'players->0->>onlineRating.not.is.null,'
          'players->1->>onlineRating.not.is.null',
        )
        .limit(1);
    return rows.isNotEmpty;
  });

  // Full records remain available to callers that need an export/snapshot.
  Future<List<Games>> getGamesByTourId(
    String tourId, {
    int? limit,
    int offset = 0,
  }) => _getTourGames(
    tourId,
    columns: _gameListSelectColumns,
    limit: limit,
    offset: offset,
  );

  /// Complete membership for search, standings and navigation, without keeping
  /// every completed game's move history in the tournament's provider tree.
  /// Live/ambiguous results and missing ratings still need PGN for existing
  /// result, placeholder and standings fallbacks. Card-only position/clock
  /// repairs are hydrated by the mounted card, never guessed from a lean row.
  Future<List<Games>> getTourGamePreviews(
    String tourId, {
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async {
    return handleApiCall(() async {
      final games = <Games>[];
      String? loadedRoundId;
      if (priorityRoundId != null) {
        // The entire round is the sorting unit, never an arbitrary 16 rows.
        // No PGN is needed to publish this first usable roster.
        try {
          var offset = 0;
          while (true) {
            final page = await _getTourPreviewPage(
              tourId,
              offset,
              roundId: priorityRoundId,
            );
            games.addAll(
              page.map((game) => game.copyWith(isPgnDeferred: true)),
            );
            if (!shouldFetchAnotherTourGamesPage(page.length)) break;
            offset += page.length;
          }
          loadedRoundId = priorityRoundId;
        } catch (_) {
          // Metadata can race a round being replaced. Fall back to the complete
          // index; never publish a truncated round if a later page failed.
          games.clear();
        }
        if (games.isNotEmpty) {
          onPriorityRound?.call(List<Games>.unmodifiable(games));
          await afterPriorityRound?.call();
        }
      }
      final fullById = <String, Games>{};
      // Four serial lanes bound snapshot concurrency across page boundaries.
      // A slow page must not hold up independent PGNs from an earlier page.
      final lanes = List.generate(4, (_) => Future<void>.value());
      var nextLane = 0;
      Object? snapshotError;
      StackTrace? snapshotStack;
      void hydrateFallbacks(List<Games> page) {
        final requiredIds = page
            .where(tourIndexNeedsPgn)
            .map((g) => g.id)
            .toList();
        for (final chunk in _chunks(requiredIds, 100)) {
          final lane = nextLane++ % lanes.length;
          lanes[lane] = lanes[lane].then((_) async {
            if (snapshotError != null) return;
            try {
              for (final game in await getGamesByIds(chunk)) {
                fullById[game.id] = game;
              }
            } catch (error, stack) {
              snapshotError ??= error;
              snapshotStack ??= stack;
            }
          });
        }
      }

      var offset = 0;
      try {
        hydrateFallbacks(games);
        while (snapshotError == null) {
          final page = await _getTourPreviewPage(
            tourId,
            offset,
            excludingRoundId: loadedRoundId,
          );
          games.addAll(page);
          hydrateFallbacks(page);
          if (!shouldFetchAnotherTourGamesPage(page.length)) break;
          offset += page.length;
        }
      } finally {
        await Future.wait(lanes);
      }
      if (snapshotError != null) {
        Error.throwWithStackTrace(snapshotError!, snapshotStack!);
      }
      return [
        for (final game in _deduplicateGames(games))
          fullById[game.id] ?? game.copyWith(isPgnDeferred: true),
      ];
    });
  }

  Future<List<Games>> _getTourPreviewPage(
    String tourId,
    int offset, {
    String? roundId,
    String? excludingRoundId,
  }) async {
    var query = supabase
        .from('games')
        .select('$_gameListPreviewSelectColumns,search')
        .eq('tour_id', tourId);
    if (roundId != null) query = query.eq('round_id', roundId);
    if (excludingRoundId != null) {
      query = query.neq('round_id', excludingRoundId);
    }
    final rows = await query
        .order('id', ascending: true)
        .range(offset, offset + _tourGamesFetchPageSize - 1);
    // PostgREST already decoded the JSON. Do not encode every row on the UI
    // isolate only to decode it again in the worker.
    return compute(_decodeGameRowsInIsolate, rows);
  }

  /// Full snapshots for a bounded set of mounted cards. Callers batch ids so
  /// large team-event viewports do not issue one request per board.
  Future<List<Games>> getGamesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    return handleApiCall(() async {
      final rows = await supabase
          .from('games')
          .select('$_gameListSelectColumns,$_dayPlaceColumns')
          .inFilter('id', ids);
      return (rows as List).map((row) => Games.fromJson(row)).toList();
    });
  }

  Future<List<Games>> _getTourGames(
    String tourId, {
    required String columns,
    Set<String>? rounds,
    int? limit,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final jsonList = <Map<String, dynamic>>[];
      var pageOffset = offset;
      var remaining = limit;

      while (true) {
        final pageSize =
            remaining == null || remaining > _tourGamesFetchPageSize
            ? _tourGamesFetchPageSize
            : remaining;
        if (pageSize <= 0) {
          break;
        }

        var query = supabase
            .from('games')
            .select(columns)
            .eq('tour_id', tourId);
        if (rounds != null) {
          // Never "the event without these": the database can walk its whole
          // games table for that.
          query = query.inFilter('round_id', rounds.toList());
        }
        final response = await query
            .order('id', ascending: true)
            .range(pageOffset, pageOffset + pageSize - 1);

        final responseList = response as List;
        jsonList.addAll(responseList.cast<Map<String, dynamic>>());

        if (!shouldFetchAnotherTourGamesPage(
          responseList.length,
          pageSize: pageSize,
        )) {
          break;
        }

        if (remaining != null) {
          remaining -= responseList.length;
          if (remaining <= 0) {
            break;
          }
        }

        pageOffset += responseList.length;
      }

      final games = await compute(_decodeGamesInIsolate, jsonList);

      return games;
    });
  }

  /// One tour channel for result consumers, never one subscription per board.
  /// A null emission requests reconciliation after subscribe/reconnect. Deletes
  /// with only a primary key are recovered by the paginated safety net: Realtime
  /// cannot reliably scope those to a tour. No PGN/move ticks enter provider state.
  Stream<TourGameSafetyNetSnapshot?> watchTourStandingsChanges(String tourId) {
    late final StreamController<TourGameSafetyNetSnapshot?> controller;
    late final RealtimeChannel channel;
    controller = StreamController<TourGameSafetyNetSnapshot?>(
      onListen: () {
        channel = supabase
            .channel('standings-$tourId-${identityHashCode(controller)}')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'games',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'tour_id',
                value: tourId,
              ),
              callback: (payload) {
                if (controller.isClosed) return;
                final row = payload.newRecord;
                if (payload.eventType == PostgresChangeEvent.delete) {
                  if (payload.oldRecord['tour_id'] == tourId) {
                    controller.add(null);
                  }
                } else if (row['tour_id'] == tourId) {
                  controller.add(TourGameSafetyNetSnapshot.fromJson(row));
                }
              },
            )
            .subscribe((status, error) {
              if (controller.isClosed) return;
              if (status == RealtimeSubscribeStatus.subscribed) {
                controller.add(null);
              }
              // The client reconnects; polling remains active during failures.
            });
      },
      onCancel: () => supabase.removeChannel(channel),
    );
    return controller.stream;
  }

  /// Lightweight standings snapshot used by the tournament safety net.
  /// Full game rows contain PGN, FEN, clocks, and joined tour data;
  /// downloading all of that every few seconds caused avoidable UI-isolate
  /// encode/decode and cache work even when nothing changed.
  Future<List<TourGameSafetyNetSnapshot>> getTourGamesSafetyNet(
    String tourId, {
    Set<String>? roundIds,
  }) async {
    return handleApiCall(() async {
      final snapshots = <TourGameSafetyNetSnapshot>[];
      var pageOffset = 0;

      while (true) {
        final games = supabase
            .from('games')
            .select('id,round_id,round_slug,status,players,board_nr,last_move_time')
            .eq('tour_id', tourId);
        final response = await (roundIds == null
                ? games
                : games.inFilter('round_id', roundIds.toList()))
            .order('id', ascending: true)
            .range(pageOffset, pageOffset + _tourGamesFetchPageSize - 1);
        final responseList = response as List;
        snapshots.addAll(
          responseList.map(
            (row) => TourGameSafetyNetSnapshot.fromJson(
              Map<String, dynamic>.from(row as Map),
            ),
          ),
        );

        if (!shouldFetchAnotherTourGamesPage(responseList.length)) break;
        pageOffset += responseList.length;
      }

      return snapshots;
    });
  }

  Future<Games> getGameWithPGN(String gameId) async {
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select()
          .eq('id', gameId)
          .single();

      return Games.fromJson(response);
    });
  }

  // Fetch game by its Supabase UUID (games.id column).
  Future<Games> getGameById(String id) async {
    debugPrint('Fetching game by ID: $id');
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('id', id)
          .single();

      return Games.fromJson(response);
    });
  }

  // Fetch game by Lichess short ID (games.lichess_id column).
  Future<Games> getGameByLichessId(String lichessId) async {
    debugPrint('Fetching game by Lichess ID: $lichessId');
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('lichess_id', lichessId)
          .single();

      return Games.fromJson(response);
    });
  }

  static final _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static final _namespacedCanonicalIdPattern = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9._-]*:[^\s/?#]+$',
  );

  /// ChessEver Direct fallback game id (`<8-char round id>-<base36 hash>`).
  /// Lives in `games.id`, so it must resolve there, not via `lichess_id`.
  static final _directGameIdPattern = RegExp(r'^[A-Za-z0-9]{8}-[A-Za-z0-9]+$');

  /// The game whose games.id is [id], or null when there is none. Unlike
  /// [getGameById] a miss is not an error.
  Future<Games?> findGameById(String id) async {
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('id', id)
          .maybeSingle();
      return response == null ? null : Games.fromJson(response);
    });
  }

  /// Resolves a game from a canonical database ID or a Lichess short ID.
  /// UUID / namespaced / Direct ID → queries games.id
  /// Other (e.g. "4uVwSr9q")       → games.id first, then games.lichess_id
  ///
  /// Share links and game pushes carry games.id, and an 8-character games.id
  /// is not always the game's lichess_id (XBnzfSW7 is lichess q83KAyaw), so a
  /// short id must try games.id before it is read as a Lichess id. Never one
  /// `.or()` query with `.single()`: an id that is also another game's
  /// lichess_id would match two rows and throw.
  Future<Games> getGameByAnyId(String id) async {
    final trimmed = id.trim();
    if (_uuidPattern.hasMatch(trimmed) ||
        _namespacedCanonicalIdPattern.hasMatch(trimmed) ||
        _directGameIdPattern.hasMatch(trimmed)) {
      return getGameById(trimmed);
    }
    final byId = await findGameById(trimmed);
    if (byId != null) return byId;
    return getGameByLichessId(trimmed);
  }

  // Get all games for a specific player by fideId
  Future<List<Games>> getGamesByFideId(String fideId, {int? limit}) async {
    return handleApiCall(() async {
      debugPrint(
        '===== GameRepository: Fetching games for fideId: $fideId =====',
      );

      final fideIdInt = _parseFideId(fideId);
      if (fideIdInt == null) return <Games>[];

      // Query games where the fideId appears in the generated array column
      var query = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_fide_ids', [fideIdInt])
          .eq('is_mirror', false)
          .order('date_start', ascending: false)
          .order('time_start', ascending: false);

      if (limit != null) {
        query = query.limit(limit);
      }

      debugPrint(
        '===== GameRepository: Executing query with limit: $limit =====',
      );
      final response = await query;

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      return games;
    });
  }

  // Get games for a specific player by fideId with pagination
  Future<List<Games>> getGamesByFideIdPaginated(
    String fideId, {
    required int limit,
    required int offset,
  }) async {
    return handleApiCall(() async {
      final fideIdInt = _parseFideId(fideId);
      if (fideIdInt == null) return <Games>[];

      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_fide_ids', [fideIdInt])
          .eq('is_mirror', false)
          .order('date_start', ascending: false)
          .order('time_start', ascending: false)
          .range(offset, offset + limit - 1);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      return games;
    });
  }

  /// A player's newest games by day, without their movetext: `date_start` is
  /// missing on part of the rows, so the day the database keeps decides.
  Future<List<Games>> getLatestGamesOfPlayer(
    int fideId, {
    required int limit,
  }) async {
    return handleApiCall(() async {
      final rows = await supabase
          .from('games')
          .select(_feedCandidateSelectColumns)
          .contains('player_fide_ids', [fideId])
          .eq('is_mirror', false)
          .order('game_day', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(limit);
      final games = await compute(
        _decodeGamesInIsolate,
        (rows as List).cast<Map<String, dynamic>>().toList(),
      );
      return [for (final game in games) game.copyWith(isPgnDeferred: true)];
    });
  }

  // Get all games for a specific player by player name (for players without fideId)
  Future<List<Games>> getGamesByPlayerName(
    String playerName, {
    int? limit,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      // Strip title prefix if present (e.g., "GM Nakamura, Hikaru" -> "Nakamura, Hikaru")
      final normalizedName = _stripTitlePrefix(playerName);

      debugPrint(
        '===== GameRepository: Fetching games for player name: $playerName (normalized: $normalizedName) =====',
      );

      // Query games where player_white or player_black matches the name
      var query = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .or(
            'player_white.eq."$normalizedName",player_black.eq."$normalizedName"',
          )
          .eq('is_mirror', false)
          .order('date_start', ascending: false)
          .order('time_start', ascending: false);

      if (limit != null) {
        query = query.range(offset, offset + limit - 1);
      }

      debugPrint(
        '===== GameRepository: Executing name query with limit: $limit =====',
      );
      final response = await query;

      debugPrint(
        '===== GameRepository: Received ${(response as List).length} games =====',
      );
      final games = (response as List)
          .map((json) => Games.fromJson(json))
          .toList();
      return _deduplicateGames(games);
    });
  }

  // Get games for a specific player by name with pagination (for players without fideId)
  Future<List<Games>> getGamesByPlayerNamePaginated(
    String playerName, {
    required int limit,
    required int offset,
  }) async {
    return handleApiCall(() async {
      // Strip title prefix if present (e.g., "GM Nakamura, Hikaru" -> "Nakamura, Hikaru")
      final normalizedName = _stripTitlePrefix(playerName);

      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .or(
            'player_white.eq."$normalizedName",player_black.eq."$normalizedName"',
          )
          .eq('is_mirror', false)
          .order('date_start', ascending: false)
          .order('time_start', ascending: false)
          .range(offset, offset + limit - 1);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      return games;
    });
  }

  Future<String?> getGamePgn(String gameId) async {
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select('pgn')
          .eq('id', gameId)
          .single()
          // Readers wait for it under a spinner, and the archive is next.
          .timeout(const Duration(seconds: 15));

      return response['pgn'] as String?;
    });
  }

  // Get games where any player has a specific country code
  Future<List<Games>> getGamesByCountryCode(String countryCode) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_feds', [normalizedCode])
          .eq('is_mirror', false)
          .order('id', ascending: true);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      return games;
    });
  }

  // Get "For You" games - personalized feed based on favorited players, country, and high ELO
  // This fetches ALL matching games and sorting/pagination is done in the provider
  Future<List<Games>> getForYouGames({
    List<String>? favoritedFideIds,
    String? countryCode,
    int limit = 50,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      debugPrint('===== GameRepository: Fetching For You games =====');
      debugPrint('Favorited FIDE IDs: $favoritedFideIds');
      debugPrint('Country code: $countryCode');
      debugPrint('Limit: $limit, Offset: $offset');

      // Build the query based on what filters we have
      // If we have favorited players or country code, filter for them
      // Otherwise, just get high ELO games as fallback
      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('is_mirror', false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint('===== GameRepository: Fetched ${games.length} games =====');

      return games;
    });
  }

  // Get games by multiple FIDE IDs (for favorited players) with pagination
  Future<List<Games>> getGamesByMultipleFideIds({
    required List<String> fideIds,
    int limit = 50,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) {
        return <Games>[];
      }

      debugPrint(
        '===== GameRepository: Fetching games for ${fideIdInts.length} FIDE IDs =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .overlaps('player_fide_ids', fideIdInts)
          .eq('is_mirror', false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} games for favorited players =====',
      );

      return games;
    });
  }

  // Get games by country code with pagination
  Future<List<Games>> getGamesByCountryCodePaginated({
    required String countryCode,
    int limit = 50,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      debugPrint(
        '===== GameRepository: Fetching games for country $normalizedCode =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_feds', [normalizedCode])
          .eq('is_mirror', false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} games for country =====',
      );

      return games;
    });
  }

  /// Feed candidates: finished report games, newest first, listing only.
  /// The report predicates match Analyzed Games; parsed mainline validation
  /// in Feed remains the final eligibility check.
  ///
  /// No PGN rides along (the Feed fetches movetext for the few games it
  /// actually shows, in one batch through [getGamePgns]), and the Elo floor
  /// runs on the server against the indexed `player_max_rating`, so a page
  /// is a few kilobytes however strong the day was. [tourIds] narrows to
  /// those tours (the events running now); null reads every tour.
  /// [overTheBoardOnly] leaves out the online series by tour slug (Titled
  /// Tuesday, Freestyle, 3+0 Thursday...), whose evenings otherwise fill
  /// every page.
  Future<List<Games>> getFeedCandidateGames({
    required DateTime since,
    List<String>? tourIds,
    int minRating = 2400,
    bool decisiveOnly = false,
    int limit = 60,
    int offset = 0,
    bool overTheBoardOnly = false,
  }) async {
    return handleApiCall(() async {
      if (tourIds != null && tourIds.isEmpty) return <Games>[];
      dynamic query = supabase
          .from('games')
          .select(_feedCandidateSelectColumns)
          .eq('is_mirror', false)
          .like('pgn', r'%[\%eval %')
          .or(r'pgn.like.%$24%,pgn.ilike.%chessever_annotation%')
          .gte('player_max_rating', minRating)
          .inFilter(
            'status',
            decisiveOnly
                ? const ['1-0', '0-1']
                : const ['1-0', '0-1', '1/2-1/2'],
          )
          .gte('last_move_time', since.toUtc().toIso8601String());
      if (tourIds != null) query = query.inFilter('tour_id', tourIds);
      if (overTheBoardOnly) {
        for (final pattern in _onlineTourSlugPatterns) {
          query = query.not('tour_slug', 'ilike', pattern);
        }
      }
      final response = await query
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);
      final games = <Games>[];
      for (final raw in response as List) {
        try {
          games.add(
            Games.fromJson({
              ...(raw as Map<String, dynamic>),
              'is_pgn_deferred': true,
            }),
          );
        } catch (_) {
          // A row missing its round or tour cannot be drawn; skip it.
        }
      }
      return games;
    });
  }

  /// Movetext for [ids] in one request, by game id. Ids the table does not
  /// know (or whose PGN is empty) are simply absent.
  Future<Map<String, String>> getGamePgns(List<String> ids) async {
    return handleApiCall(() async {
      if (ids.isEmpty) return <String, String>{};
      final response = await supabase
          .from('games')
          .select('id, pgn')
          .inFilter('id', ids);
      return <String, String>{
        for (final row in response as List)
          if ((row['pgn'] as String?)?.trim().isNotEmpty ?? false)
            row['id'] as String: row['pgn'] as String,
      };
    });
  }

  /// Optional Reports categories. Eligibility never depends on this metadata;
  /// the caller checks its PGN hash and result before displaying a category.
  Future<Map<String, Object?>> getFeedGameClassifications(
    List<String> ids,
  ) async {
    if (ids.isEmpty) return const {};
    final rows = await supabase
        .from('games')
        .select('id, report_game_classification')
        .inFilter('id', ids);
    return {
      for (final row in rows)
        row['id'] as String: row['report_game_classification'],
    };
  }

  /// Tours of the events running now (`group_broadcasts_current`) whose
  /// strongest section averages at least [minEventElo], with that average.
  Future<Map<String, int>> getCurrentEventTourElos({
    int minEventElo = 2300,
  }) async {
    return handleApiCall(() async {
      final events = await supabase
          .from('group_broadcasts_current')
          .select('id, max_avg_elo')
          .gte('max_avg_elo', minEventElo);
      final eloByEvent = <String, int>{
        for (final row in events as List)
          row['id'] as String: (row['max_avg_elo'] as num?)?.toInt() ?? 0,
      };
      if (eloByEvent.isEmpty) return <String, int>{};
      final tours = await supabase
          .from('tours')
          .select('id, group_broadcast_id')
          .inFilter('group_broadcast_id', eloByEvent.keys.toList());
      return <String, int>{
        for (final row in tours as List)
          row['id'] as String: eloByEvent[row['group_broadcast_id']] ?? 0,
      };
    });
  }

  /// Get highest ELO games (fallback when no favorites/country)
  /// Only returns games where at least one player has ELO >= minElo (default 2500)
  Future<List<Games>> getHighEloGames({
    int minElo = 2500,
    int limit = 50,
    int offset = 0,
    bool onlyLive = false,
  }) async {
    return handleApiCall(() async {
      debugPrint(
        '===== GameRepository: Fetching high ELO games (>= $minElo) =====',
      );

      // Fetch more games than needed since we filter by ELO in Dart
      // (JSONB nested field filtering is complex in Supabase)
      dynamic query = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('is_mirror', false);

      if (onlyLive) {
        query = query.eq('status', '*');
      }

      // Order by date_start first to group games by day, then by last_move_time
      query = query
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(
            offset,
            offset +
                limit * (onlyLive ? 2 : 3) -
                1, // Fetch extra to compensate for ELO filter
          );

      final response = await query;

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      var games = await compute(_decodeGamesInIsolate, jsonList);

      // Filter games where at least one player has ELO >= minElo
      games = games
          .where((game) {
            if (game.players == null || game.players!.isEmpty) return false;
            return game.players!.any((player) => player.rating >= minElo);
          })
          .take(limit)
          .toList();

      debugPrint(
        '===== GameRepository: Fetched ${games.length} high ELO games (>= $minElo) =====',
      );

      return games;
    });
  }

  /// Get LIVE games (status = '*') - highest priority in For You
  /// These are ongoing games with recent activity
  Future<List<Games>> getLiveGames({int limit = 30, int offset = 0}) async {
    return handleApiCall(() async {
      debugPrint('===== GameRepository: Fetching LIVE games =====');

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('status', '*')
          .eq('is_mirror', false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} LIVE games =====',
      );

      return games;
    });
  }

  /// Get countryman games with minimum ELO filter.
  /// Shows games where at least one player from the country has rating >= minElo.
  ///
  /// The caller is responsible for pagination. This method fetches exactly
  /// `limit` games starting at `offset` with server-side ELO filtering.
  /// Returns: (filteredGames, rawGamesFetched).
  Future<({List<Games> games, int rawFetched})>
  getCountrymanGamesWithMinEloAndRawCount({
    required String countryCode,
    int minElo = 2300,
    int limit = 20,
    int rawOffset = 0,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      debugPrint(
        '===== GameRepository: Fetching countryman games (ELO >= $minElo) for countryCode="$normalizedCode", limit=$limit, rawOffset=$rawOffset =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      // This ensures all games from today appear together, even if some have NULL last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('player_feds', [normalizedCode])
          .eq('is_mirror', false)
          .gte('player_max_rating', minElo)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(rawOffset, rawOffset + limit - 1);

      final rawCount = (response as List).length;
      debugPrint('===== GameRepository: Raw response count: $rawCount =====');

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint('===== GameRepository: Decoded ${games.length} games =====');

      return (games: games, rawFetched: rawCount);
    });
  }

  /// Get countryman games with minimum ELO filter (simple version).
  /// For backwards compatibility - just returns filtered games.
  Future<List<Games>> getCountrymanGamesWithMinElo({
    required String countryCode,
    int minElo = 2300,
    int limit = 50,
    int offset = 0,
  }) async {
    final result = await getCountrymanGamesWithMinEloAndRawCount(
      countryCode: countryCode,
      minElo: minElo,
      limit: limit,
      rawOffset: offset,
    );
    return result.games;
  }

  /// One page of broadcast games between two players ([fideIds], both in the
  /// game: `player_fide_ids @> {a,b}`), newest first, for Versus. Lean rows:
  /// no PGN, which the board fetches when a game is opened.
  ///
  /// [rawFetched] is the number of rows read before duplicates were merged:
  /// a page is the last when it is under [limit].
  Future<({List<Games> games, int rawFetched})> getHeadToHeadGamesPage({
    required List<int> fideIds,
    required int limit,
    required int offset,
  }) async {
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select('$_headToHeadSelectColumns,$_roundStartColumn')
          .contains('player_fide_ids', fideIds)
          .eq('is_mirror', false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .order('id', ascending: true)
          .range(offset, offset + limit - 1);
      final jsonList = (response as List).cast<Map<String, dynamic>>().toList();
      final games = await compute(_decodeGamesInIsolate, jsonList);
      return (
        games: [for (final game in games) game.copyWith(isPgnDeferred: true)],
        rawFetched: jsonList.length,
      );
    });
  }

  /// Get live games for specific players (favorited players who are currently playing)
  Future<List<Games>> getLiveGamesForPlayers({
    required List<String> fideIds,
    int limit = 20,
  }) async {
    return handleApiCall(() async {
      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) return <Games>[];

      debugPrint(
        '===== GameRepository: Fetching LIVE games for ${fideIdInts.length} players =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('status', '*')
          .overlaps('player_fide_ids', fideIdInts)
          .eq('is_mirror', false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(limit);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} LIVE games for players =====',
      );

      return games;
    });
  }

  /// Get live games for favorited events
  Future<List<Games>> getLiveGamesForEvents({
    required List<String> eventIds,
    int limit = 20,
  }) async {
    return handleApiCall(() async {
      if (eventIds.isEmpty) return <Games>[];

      debugPrint(
        '===== GameRepository: Fetching LIVE games for ${eventIds.length} events =====',
      );

      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('status', '*')
          .eq('is_mirror', false)
          .inFilter('tour_id', eventIds)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(limit);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint(
        '===== GameRepository: Fetched ${games.length} LIVE games for events =====',
      );

      return games;
    });
  }

  /// Get top board games from a specific tournament (highest ELO players)
  /// Used to fill up the "For You" feed when there aren't enough personalized games
  Future<List<Games>> getTopBoardGamesByTourId({
    required String tourId,
    int limit = 4,
    Set<String>? excludeGameIds,
  }) async {
    return handleApiCall(() async {
      debugPrint(
        '===== GameRepository: Fetching top $limit board games for tour $tourId =====',
      );

      // Fetch more games than needed since we sort by ELO in Dart
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('tour_id', tourId)
          .order(
            'board_nr',
            ascending: true,
          ) // Lower board number = higher boards
          .limit(limit * 3); // Fetch extra for filtering

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      var games = await compute(_decodeGamesInIsolate, jsonList);

      // Exclude games already in the feed
      if (excludeGameIds != null && excludeGameIds.isNotEmpty) {
        games = games.where((g) => !excludeGameIds.contains(g.id)).toList();
      }

      // Sort by max ELO (highest first) - top boards have highest rated players
      games.sort((a, b) {
        final maxEloA =
            a.players
                ?.map((p) => p.rating)
                .fold<int>(0, (max, r) => r > max ? r : max) ??
            0;
        final maxEloB =
            b.players
                ?.map((p) => p.rating)
                .fold<int>(0, (max, r) => r > max ? r : max) ??
            0;
        return maxEloB.compareTo(maxEloA);
      });

      final result = games.take(limit).toList();

      debugPrint(
        '===== GameRepository: Fetched ${result.length} top board games for tour $tourId =====',
      );

      return result;
    });
  }

  /// Search games using the precomputed `search` tokens column.
  ///
  /// The `games.search` column contains normalized tokens (players, events,
  /// openings, ECO codes, countries, common move strings, etc). This query
  /// matches games that contain all provided tokens.
  Future<List<Games>> searchGamesBySearchTermsPaginated({
    required List<String> terms,
    int limit = 30,
    int offset = 0,
    String? status,
  }) async {
    return handleApiCall(() async {
      final normalizedTerms = terms
          .map((t) => t.trim().toLowerCase())
          .where((t) => t.isNotEmpty)
          .toList();

      if (normalizedTerms.isEmpty) return <Games>[];

      // Build filter chain first (must come before transform operations)
      var query = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .contains('search', normalizedTerms)
          .eq('is_mirror', false);

      if (status != null && status.isNotEmpty) {
        query = query.eq('status', status);
      }

      // Transform operations (order, range) come after filters
      // Order by date_start first to group games by day, then by last_move_time
      final response = await query
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);
      return games;
    });
  }

  /// Search games using flexible text matching on the `name` column.
  /// The `name` column contains "WhitePlayer - BlackPlayer" format.
  /// This uses ILIKE for partial matching (e.g., "carlsen" matches "Carlsen, Magnus").
  ///
  /// Optionally filter by country using the `players` JSONB column.
  Future<List<Games>> searchGamesFlexible({
    required String query,
    String? countryCode,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final trimmedQuery = query.trim();
      if (trimmedQuery.isEmpty && countryCode == null) return <Games>[];

      debugPrint(
        '[GameRepository] searchGamesFlexible: query="$trimmedQuery", countryCode=$countryCode, limit=$limit, offset=$offset',
      );

      // Build the query with ILIKE on the name column
      var dbQuery = supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('is_mirror', false);

      // If we have a text query, use ILIKE on the name column
      if (trimmedQuery.isNotEmpty) {
        dbQuery = dbQuery.ilike('name', '%$trimmedQuery%');
      }

      // If we have a country filter, add it
      if (countryCode != null && countryCode.isNotEmpty) {
        dbQuery = dbQuery.contains('player_feds', [
          _normalizeCountryCode(countryCode),
        ]);
      }

      // Order by date_start first to group games by day, then by last_move_time
      final response = await dbQuery
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final rawCount = (response as List).length;
      debugPrint('[GameRepository] searchGamesFlexible: got $rawCount results');

      final jsonList = response.cast<Map<String, dynamic>>().toList();
      final games = await compute(_decodeGamesInIsolate, jsonList);
      return games;
    });
  }

  /// Search games for a specific country with optional text query.
  /// Returns games where at least one player is from the country AND
  /// optionally matches the search query.
  /// When [filter] is supplied, the active GameFilter is layered onto the
  /// PostgREST query so the search respects the user's current filter set.
  Future<List<Games>> searchCountrymenGames({
    required String countryCode,
    String? query,
    GameFilter? filter,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      final tcDb = _timeControlDbValue(
        filter?.timeControl ?? GameTimeControlFilter.all,
      );
      debugPrint(
        '[GameRepository] searchCountrymenGames: country=$normalizedCode, query=$query, filter=${filter?.hasActiveFilters == true}',
      );

      final selectCols = tcDb != null
          ? _gameListPreviewSelectColumnsAtSpeed
          : _gameListPreviewSelectColumns;

      var dbQuery = supabase
          .from('games')
          .select(selectCols)
          .contains('player_feds', [normalizedCode])
          .eq('is_mirror', false);

      // Add text search if query provided (searches player names, ECO code, and opening name)
      if (query != null && query.trim().isNotEmpty) {
        dbQuery = dbQuery.or(buildGameSearchOrFilter(query));
      }

      dbQuery = applyCountryFilterToSupabaseQuery(
        query: dbQuery,
        filter: filter,
        countryCode: normalizedCode,
        timeControlDbValue: tcDb,
      );

      // Order by date_start first to group games by day, then by last_move_time
      final response = await dbQuery
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      debugPrint(
        '[GameRepository] searchCountrymenGames: raw results = ${(response as List).length}',
      );

      final jsonList = response.cast<Map<String, dynamic>>().toList();
      final games = await compute(_decodeGamesInIsolate, jsonList);

      return _hydratePgnForSecondaryPeriodGames(games);
    });
  }

  /// Search games for favorite players with optional text query.
  /// First filters by FIDE IDs (indexed), then applies text search.
  /// When [filter] is supplied, the active GameFilter is layered onto the
  /// PostgREST query so the search respects the user's current filter set.
  Future<List<Games>> searchFavoritesGames({
    required List<String> fideIds,
    required List<String> playerNames,
    String? query,
    GameFilter? filter,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      debugPrint(
        '[GameRepository] searchFavoritesGames: fideIds=${fideIds.length}, query=$query, offset=$offset, filter=${filter?.hasActiveFilters == true}',
      );

      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) return <Games>[];

      final tcDb = _timeControlDbValue(
        filter?.timeControl ?? GameTimeControlFilter.all,
      );
      final selectCols = tcDb != null
          ? _gameListPreviewSelectColumnsAtSpeed
          : _gameListPreviewSelectColumns;

      var dbQuery = supabase
          .from('games')
          .select('$selectCols,$_dayPlaceColumns')
          .overlaps('player_fide_ids', fideIdInts)
          .eq('is_mirror', false);

      // Add text search if query provided (searches player names, ECO code, and opening name)
      if (query != null && query.trim().isNotEmpty) {
        dbQuery = dbQuery.or(buildGameSearchOrFilter(query));
      }

      dbQuery = applyFavoritesFilterToSupabaseQuery(
        query: dbQuery,
        filter: filter,
        fideIds: fideIdInts,
        timeControlDbValue: tcDb,
      );

      // Order and paginate
      final response = await dbQuery
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      debugPrint(
        '[GameRepository] searchFavoritesGames: results = ${(response as List).length}',
      );

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();
      final games = await compute(_decodeGamesInIsolate, jsonList);

      return _hydratePgnForSecondaryPeriodGames(games);
    });
  }

  /// Get games from multiple tour IDs (for fetching all current events' games)
  /// Returns games ordered by last_move_time descending
  Future<List<Games>> getGamesFromTourIds({
    required List<String> tourIds,
    int limit = 500,
    int offset = 0,
  }) async {
    if (tourIds.isEmpty) {
      return <Games>[];
    }

    debugPrint(
      '[GameRepository] Fetching games from ${tourIds.length} tour IDs (limit: $limit, offset: $offset)',
    );

    try {
      // Use inFilter for multiple tour IDs
      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .inFilter('tour_id', tourIds)
          .eq('is_mirror', false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .range(offset, offset + limit - 1);

      final responseList = response as List<dynamic>;

      if (responseList.isEmpty) {
        debugPrint(
          '[GameRepository] Empty response from getGamesFromTourIds query',
        );
        return <Games>[];
      }

      final jsonList = responseList.cast<Map<String, dynamic>>().toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint(
        '[GameRepository] Fetched ${games.length} games from current events',
      );

      return games;
    } catch (e) {
      debugPrint('[GameRepository] Error in getGamesFromTourIds: $e');
      return <Games>[];
    }
  }

  /// PostgREST caps a response at [_currentSmartGamesPageSize] rows no matter
  /// how large `limit` is, so a day wider than that is walked in successive
  /// ranges. [build] is handed an inclusive row range and returns the query for
  /// it; the walk stops on the first short page. An explicit [cap] throws
  /// rather than presenting a partial set as a complete day.
  ///
  /// The query [build] returns must carry a total order (a unique tiebreaker on
  /// the last `order`), otherwise successive ranges can repeat and skip rows.
  Future<List<dynamic>> _readAllRows(
    Future<dynamic> Function(int from, int to) build, {
    required String label,
    int? cap,
  }) async {
    final rows = <dynamic>[];
    var offset = 0;

    while (true) {
      final range = smartEventReadRange(
        offset,
        cap: cap ?? offset + _currentSmartGamesPageSize,
      );
      if (range == null) break;
      final page = await build(range.from, range.to) as List;
      rows.addAll(page);
      if (page.length < range.to - range.from + 1) return rows;
      offset += page.length;
    }

    throw StateError('$label reached the $cap-row read cap');
  }

  /// Inclusive row range to request once [offset] rows have been read, or null
  /// once [cap] is reached.
  @visibleForTesting
  static ({int from, int to})? smartEventReadRange(
    int offset, {
    int cap = _currentSmartGamesDayReadCap,
  }) {
    if (offset >= cap) return null;
    final remaining = cap - offset;
    final size = remaining < _currentSmartGamesPageSize
        ? remaining
        : _currentSmartGamesPageSize;
    return (from: offset, to: offset + size - 1);
  }

  /// UTC half-open window that a `game_day` corresponds to.
  @visibleForTesting
  static ({String startIso, String endIso}) smartEventDayUtcBounds(
    DateTime day,
  ) {
    final start = DateTime.utc(day.year, day.month, day.day);
    return (
      startIso: start.toIso8601String(),
      endIso: start.add(const Duration(days: 1)).toIso8601String(),
    );
  }

  /// Resolve only tours holding candidate games on this game_day. Metadata
  /// is embedded without a broadcast filter, so the planner starts with the
  /// indexed game predicates instead of every matching event in history.
  /// game_day also preserves games whose round crossed UTC midnight.
  Future<List<String>?> _smartEventTourIdsForDay({
    required DateTime day,
    List<String>? eventTimeControls,
    required bool liveOnly,
    required bool completedOnly,
    int? minGameAverageElo,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    final timeControls = (eventTimeControls ?? const <String>[])
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    if (timeControls.isEmpty) return null;

    final candidateRows = await _readAllRows((from, to) {
      final query = supabase
          .from('games')
          .select("""
              tour_id,
              tours!games_tour_id_fkey(
                fide_tc:info->>fideTC,
                fide_tc_legacy:info->>fideTc,
                group_broadcasts!tours_group_broadcast_id_fkey(time_control)
              ),
              rounds!games_round_id_fkey!inner(starts_at)
            """)
          .eq('game_day', formatSmartEventDay(day));
      return _applyCurrentSmartEventPredicates(
        query,
        liveOnly: liveOnly,
        completedOnly: completedOnly,
        minGameAverageElo: minGameAverageElo,
        searchQuery: searchQuery,
        extraFilter: extraFilter,
      ).order('id', ascending: true).range(from, to);
    }, label: 'smart-event candidate tours on ${formatSmartEventDay(day)}');
    final tourIds = <String>{};
    for (final row in candidateRows) {
      final tourId = row['tour_id'] as String?;
      if (tourId != null &&
          tourId.isNotEmpty &&
          broadcastMatchesTimeControlFilter(
            _speedOfSection(row['tours']),
            timeControls,
          )) {
        tourIds.add(tourId);
      }
    }
    return tourIds.toList(growable: false);
  }

  /// One smart-collection [day] of rows, projected as [columns] and narrowed
  /// by [narrow]: `games` itself, or, for a Repertoire feed, the games
  /// `repertoire_games` matched on that day.
  ///
  /// The RPC's rows take their projection after the filters: postgrest's
  /// `select` hands back a builder with no filter methods. PostgREST reads
  /// the same `select`, filters, `order` and range off either request. A
  /// Repertoire read selects every column it filters or orders on
  /// ([_repertoireDaySelectColumns], [repertoireStampSelectColumns]).
  dynamic _smartEventDayRows(
    String columns, {
    required DateTime day,
    required RepertoireMatch? repertoire,
    required dynamic Function(dynamic rows) narrow,
  }) {
    if (repertoire == null) {
      return narrow(
        supabase
            .from('games')
            .select(columns)
            .eq('game_day', formatSmartEventDay(day)),
      );
    }
    return narrow(
      supabase.rpc(
        'repertoire_games',
        params: repertoireGamesRpcParams(repertoire, from: day, to: day),
      ),
    ).select(columns);
  }

  /// Applies the shared smart-collection row predicates to [query].
  ///
  /// Kept in one place so the day probe and the day fetch can never disagree
  /// about which rows count as in-scope.
  dynamic _applyCurrentSmartEventPredicates(
    dynamic query, {
    required bool liveOnly,
    required bool completedOnly,
    int? minGameAverageElo,
    String? searchQuery,
    GameFilter? extraFilter,
  }) {
    final now = DateTime.now().toUtc();
    var scoped = query
        .eq('is_mirror', false)
        .or(
          'starts_at.is.null,starts_at.lte.${now.toIso8601String()}',
          referencedTable: 'rounds',
        );

    if (liveOnly) {
      final liveCutoffIso = now
          .subtract(_currentSmartLiveMaxAge)
          .toIso8601String();
      scoped = scoped
          .inFilter('status', smartEventLiveGameStatuses)
          .not('last_move', 'is', null)
          .not('last_move_time', 'is', null)
          .not('last_clock_white', 'is', null)
          .not('last_clock_black', 'is', null)
          .gt('last_clock_white', 0)
          .gt('last_clock_black', 0)
          .gte('last_move_time', liveCutoffIso);
    } else if (completedOnly) {
      scoped = scoped
          .not('status', 'is', null)
          .not('status', 'in', smartEventLiveGameStatuses);
    }

    if (minGameAverageElo != null) {
      scoped = scoped.gte('player_max_rating', minGameAverageElo);
    }

    final trimmedQuery = searchQuery?.trim();
    if (trimmedQuery != null && trimmedQuery.isNotEmpty) {
      scoped = scoped.or(
        orContains(_smartEventSearchColumns, trimmedQuery),
      );
    }

    if (extraFilter != null) {
      scoped = _applySmartEventFilterChain(
        query: scoped,
        filter: extraFilter,
        tcDb: null,
        minAverageEloForPrefilter: null,
      );
    }

    return scoped;
  }

  /// One day's smart-collection rows, chunking `tour_id IN (...)` so a
  /// Blitz+Rapid day with hundreds of tours does not truncate the URL.
  Future<List<dynamic>> _readSmartEventDayGameRows({
    required DateTime day,
    required List<String>? tourIds,
    required bool liveOnly,
    required bool completedOnly,
    int? minGameAverageElo,
    String? searchQuery,
    GameFilter? extraFilter,
    RepertoireMatch? repertoire,
  }) async {
    final chunks = tourIds == null
        ? <List<String>?>[null]
        : _chunks(tourIds, _smartEventInFilterChunkSize).toList();
    if (chunks.isEmpty) return const [];

    final rows = <dynamic>[];
    final seenIds = <String>{};
    final label = 'smart-event games on ${formatSmartEventDay(day)}';

    for (final chunk in chunks) {
      final chunkRows = await _readAllRows((from, to) {
        final gamesQuery = _smartEventDayRows(
          repertoire == null
              ? '$_smartEventDaySelectColumns,\nrounds!games_round_id_fkey!inner(starts_at)'
              : _repertoireDaySelectColumns,
          day: day,
          repertoire: repertoire,
          narrow: (query) {
            if (chunk != null) {
              query = query.inFilter('tour_id', chunk);
            }

            return _applyCurrentSmartEventPredicates(
              query,
              liveOnly: liveOnly,
              completedOnly: completedOnly,
              minGameAverageElo: minGameAverageElo,
              searchQuery: searchQuery,
              extraFilter: extraFilter,
            );
          },
        );

        return gamesQuery
            .order('last_move_time', ascending: false, nullsFirst: false)
            .order('player_max_rating', ascending: false, nullsFirst: false)
            .order('id', ascending: true)
            .range(from, to);
      }, label: label);

      for (final row in chunkRows) {
        final id = row is Map ? row['id'] as String? : null;
        if (id != null && !seenIds.add(id)) continue;
        rows.add(row);
      }
    }

    return rows;
  }

  /// Newest smart-collection day that holds candidate games.
  ///
  /// Never returns a future day, and returns the newest day strictly older than
  /// [before] when given. Null means there is nothing left to load.
  Future<DateTime?> getCurrentSmartEventDay({
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    DateTime? before,
    String? searchQuery,
    GameFilter? extraFilter,
    RepertoireMatch? repertoire,
  }) async {
    return handleApiCall(() async {
      // The arguments `get_current_smart_event_day` takes; the Repertoire
      // probe takes the same ones, with its match in place of the ECO codes.
      Map<String, dynamic> dayRpcParams(GameFilter? filter) => {
        'p_before': before == null ? null : formatSmartEventDay(before),
        'p_min_rating': minGameAverageElo,
        'p_max_rating': maxGameAverageElo,
        'p_time_controls': eventTimeControls
            ?.map((value) => value.trim().toLowerCase())
            .toSet()
            .toList(),
        'p_eco_codes': filter == null || filter.eco.isAll
            ? null
            : filter.eco.exactEcoCodes,
        'p_live_only': liveOnly,
        'p_completed_only': completedOnly,
        'p_search': searchQuery?.trim(),
        'p_results': switch (filter?.result) {
          GameResultFilter.whiteWins => const ['1-0'],
          GameResultFilter.blackWins => const ['0-1'],
          GameResultFilter.draw => _drawStatusValues,
          GameResultFilter.all || null => null,
        },
        'p_min_year':
            filter == null || filter.minYear == GameFilter.defaultMinYear
            ? null
            : filter.minYear,
        'p_max_year': filter == null || filter.maxYear >= DateTime.now().year
            ? null
            : filter.maxYear,
        'p_online': switch (filter?.online) {
          GameOnlineFilter.online => true,
          GameOnlineFilter.otb => false,
          GameOnlineFilter.all || null => null,
        },
      };

      if (repertoire == null) {
        return _newestSmartEventDay(
          dayRpcParams: dayRpcParams,
          filter: extraFilter,
          before: before,
          liveOnly: liveOnly,
          completedOnly: completedOnly,
          minGameAverageElo: minGameAverageElo,
          searchQuery: searchQuery,
        );
      }
      return _repertoireRead<DateTime?>(
        repertoire,
        rpc: () async {
          final rawDay = await supabase.rpc(
            'repertoire_newest_day',
            params: {
              ...dayRpcParams(_withoutEco(extraFilter)),
              'p_eco_codes': repertoire.ecoCodes,
              'p_position_keys': repertoire.positionKeys,
              'p_unindexed_eco_codes': repertoire.unindexedEcoCodes,
            },
          );
          if (rawDay == null) return null;
          return DateTime.parse(rawDay as String);
        },
        ecoOnly: () async {
          final filter = repertoireEcoOnlyFilter(repertoire, extraFilter);
          if (filter == null) return null;
          return _newestSmartEventDay(
            dayRpcParams: dayRpcParams,
            filter: filter,
            before: before,
            liveOnly: liveOnly,
            completedOnly: completedOnly,
            minGameAverageElo: minGameAverageElo,
            searchQuery: searchQuery,
          );
        },
        nothing: null,
      );
    });
  }

  /// [getCurrentSmartEventDay] read by [filter]: `get_current_smart_event_day`
  /// with [dayRpcParams], or, on a server without it, `games` itself.
  Future<DateTime?> _newestSmartEventDay({
    required Map<String, dynamic> Function(GameFilter? filter) dayRpcParams,
    required GameFilter? filter,
    required DateTime? before,
    required bool liveOnly,
    required bool completedOnly,
    required int? minGameAverageElo,
    required String? searchQuery,
  }) async {
    if (_smartEventDayRpcAvailable) {
      try {
        final rawDay = await supabase.rpc(
          'get_current_smart_event_day',
          params: dayRpcParams(filter),
        );
        if (rawDay == null) return null;
        return DateTime.parse(rawDay as String);
      } on PostgrestException catch (error) {
        // Keep older environments readable during an additive rollout.
        // Timeouts and real failures must propagate, never look like no games.
        if (!_isMissingFunction(error)) rethrow;
        _smartEventDayRpcAvailable = false;
      }
    }
    final today = _todayUtc();
    dynamic dayQuery = supabase
        .from('games')
        .select('game_day,\nrounds!games_round_id_fkey!inner(starts_at)')
        .not('game_day', 'is', null)
        .lte('game_day', formatSmartEventDay(today));

    if (before != null) {
      dayQuery = dayQuery.lt('game_day', formatSmartEventDay(before));
    }

    dayQuery = _applyCurrentSmartEventPredicates(
      dayQuery,
      liveOnly: liveOnly,
      completedOnly: completedOnly,
      minGameAverageElo: minGameAverageElo,
      searchQuery: searchQuery,
      extraFilter: filter,
    );

    final response = await dayQuery
        .order('game_day', ascending: false, nullsFirst: false)
        .limit(1);

    final rows = response as List;
    if (rows.isEmpty) return null;

    final rawDay = rows.first['game_day'] as String?;
    if (rawDay == null) return null;
    final parsed = DateTime.tryParse(rawDay);
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// Every in-scope smart-collection game on [day], plus the next older day.
  ///
  /// The day is the unit of pagination, so a day arrives whole. GM collections
  /// are not scoped to currently-running broadcasts: they query `games` by
  /// `game_day` globally, which is why a finished open still contributes its
  /// 2500+ boards. Time-control collections resolve that day's tours first.
  Future<CurrentSmartEventDayPage> getCurrentSmartEventGamesOnDay({
    required DateTime day,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
    bool deferNextDayLookup = false,
    RepertoireMatch? repertoire,
  }) async {
    return handleApiCall(() async {
      Future<CurrentSmartEventDayPage> read(
        GameFilter? filter,
        RepertoireMatch? match,
      ) => _smartEventGamesOnDay(
        day: day,
        liveOnly: liveOnly,
        completedOnly: completedOnly,
        minGameAverageElo: minGameAverageElo,
        maxGameAverageElo: maxGameAverageElo,
        eventTimeControls: eventTimeControls,
        searchQuery: searchQuery,
        extraFilter: filter,
        deferNextDayLookup: deferNextDayLookup,
        repertoire: match,
      );
      if (repertoire == null) return read(extraFilter, null);

      final nothing = CurrentSmartEventDayPage(
        day: DateTime(day.year, day.month, day.day),
        games: const <Games>[],
        nextDay: null,
      );
      return _repertoireRead(
        repertoire,
        rpc: () => read(_withoutEco(extraFilter), repertoire),
        ecoOnly: () async {
          final ecoOnly = repertoireEcoOnlyFilter(repertoire, extraFilter);
          return ecoOnly == null ? nothing : read(ecoOnly, null);
        },
        nothing: nothing,
      );
    });
  }

  /// What a Repertoire refresh reads first of [day]: one stamp per game the
  /// feed's day read would list ([RepertoireRowStamp]), through the same
  /// source ([_repertoireRead]: `repertoire_games`, or the ECO-only read)
  /// and the same filters, the time control and a finished-only feed's
  /// status applied as the day read applies them. The rating filters need
  /// the players, which only [getRepertoireGamesByIds] reads.
  Future<List<RepertoireRowStamp>> getRepertoireDayStamps({
    required DateTime day,
    required RepertoireMatch repertoire,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    return handleApiCall(() async {
      final normalizedDay = DateTime(day.year, day.month, day.day);
      final timeControls = (eventTimeControls ?? const <String>[])
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList(growable: false);
      final search = searchQuery?.trim();
      final columns = repertoireStampSelectColumns(
        search: search != null && search.isNotEmpty,
        timeControls: timeControls.isNotEmpty,
      );

      Future<List<RepertoireRowStamp>> read(
        GameFilter? filter,
        RepertoireMatch? match,
      ) async {
        final rows = await _readAllRows(
          (from, to) => _smartEventDayRows(
            columns,
            day: normalizedDay,
            repertoire: match,
            narrow: (query) => _applyCurrentSmartEventPredicates(
              query,
              liveOnly: liveOnly,
              completedOnly: completedOnly,
              minGameAverageElo: minGameAverageElo,
              searchQuery: searchQuery,
              extraFilter: filter,
            ),
          ).order('id', ascending: true).range(from, to),
          label: 'repertoire stamps on ${formatSmartEventDay(normalizedDay)}',
        );
        final seen = <String>{};
        return [
          for (final row in rows)
            if (row is Map && row['id'] is String && seen.add(row['id']))
              RepertoireRowStamp.fromJson(row),
        ].where((stamp) {
          if (timeControls.isNotEmpty &&
              !broadcastMatchesTimeControlFilter(
                stamp.timeControl,
                timeControls,
              )) {
            return false;
          }
          return !completedOnly ||
              smartEventGameStatusIsCompleted(stamp.status);
        }).toList(growable: false);
      }

      return _repertoireRead(
        repertoire,
        rpc: () => read(_withoutEco(extraFilter), repertoire),
        ecoOnly: () async {
          final ecoOnly = repertoireEcoOnlyFilter(repertoire, extraFilter);
          return ecoOnly == null
              ? const <RepertoireRowStamp>[]
              : read(ecoOnly, null);
        },
        nothing: const <RepertoireRowStamp>[],
      );
    });
  }

  /// The full rows of [ids] on [day], for a Repertoire refresh that found
  /// them new or changed ([getRepertoireDayStamps]). The ids were matched
  /// there, so they are read from `games` itself, with the feed's other
  /// filters, a hundred to a request, and then narrowed as the day read
  /// narrows its rows.
  Future<RepertoireGamesById> getRepertoireGamesByIds({
    required DateTime day,
    required Iterable<String> ids,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    final wanted = ids.toSet().toList()..sort();
    if (wanted.isEmpty) return RepertoireGamesById.none;
    return handleApiCall(() async {
      final normalizedDay = DateTime(day.year, day.month, day.day);
      final rows = <Map<String, dynamic>>[];
      for (final chunk in _chunks(wanted, _repertoireIdChunkSize)) {
        final page = await _applyCurrentSmartEventPredicates(
          supabase
              .from('games')
              .select(
                '$_smartEventDaySelectColumns,\nrounds!games_round_id_fkey!inner(starts_at)',
              )
              .eq('game_day', formatSmartEventDay(normalizedDay))
              .inFilter('id', chunk),
          liveOnly: liveOnly,
          completedOnly: completedOnly,
          minGameAverageElo: minGameAverageElo,
          searchQuery: searchQuery,
          extraFilter: _withoutEco(extraFilter),
        );
        rows.addAll((page as List).cast<Map<String, dynamic>>());
      }
      final read = await compute(_decodeGamesInIsolate, rows);
      final games = _smartEventClientFilter(
        read,
        eventTimeControls: eventTimeControls,
        completedOnly: completedOnly,
        minGameAverageElo: minGameAverageElo,
        maxGameAverageElo: maxGameAverageElo,
      )..sort(_compareCurrentSmartGames);
      final kept = {for (final game in games) game.id};
      return RepertoireGamesById(
        games: games,
        rejected: {
          for (final game in read)
            if (!kept.contains(game.id)) game.id,
        },
      );
    });
  }

  /// The match replaces the ECO filter in a Repertoire read.
  static GameFilter? _withoutEco(GameFilter? filter) =>
      filter?.copyWith(eco: GameEcoFilter.all);

  /// What a smart-collection day read keeps of the rows it decoded: the
  /// [eventTimeControls] (when no tour list applied them), a finished-only
  /// feed's results, and the players' average against the rating bounds.
  static List<Games> _smartEventClientFilter(
    List<Games> games, {
    required List<String>? eventTimeControls,
    required bool completedOnly,
    required int? minGameAverageElo,
    required int? maxGameAverageElo,
  }) {
    if (eventTimeControls != null && eventTimeControls.isNotEmpty) {
      games = games
          .where(
            (game) => broadcastMatchesTimeControlFilter(
              game.timeControl,
              eventTimeControls,
            ),
          )
          .toList();
    }

    if (completedOnly) {
      games = games
          .where((game) => smartEventGameStatusIsCompleted(game.status))
          .toList();
    }

    if (minGameAverageElo != null) {
      games = games
          .where(
            (game) => gameStructuredAverageRating(game) >= minGameAverageElo,
          )
          .toList();
    }
    if (maxGameAverageElo != null) {
      games = games.where((game) {
        final avg = gameStructuredAverageRating(game);
        return avg > 0 && avg <= maxGameAverageElo;
      }).toList();
    }
    return games;
  }

  /// One day's read behind [getCurrentSmartEventGamesOnDay]. With
  /// [repertoire] the rows come from `repertoire_games`; without it, from
  /// `games`, as every smart collection reads them.
  Future<CurrentSmartEventDayPage> _smartEventGamesOnDay({
    required DateTime day,
    required bool liveOnly,
    required bool completedOnly,
    required int? minGameAverageElo,
    required int? maxGameAverageElo,
    required List<String>? eventTimeControls,
    required String? searchQuery,
    required GameFilter? extraFilter,
    required bool deferNextDayLookup,
    required RepertoireMatch? repertoire,
  }) async {
    final normalizedDay = DateTime(day.year, day.month, day.day);
    // A Repertoire day is one `repertoire_games` read, its time control
    // applied to the rows: a tour list first would run the position match
    // again for every forty tours.
    final tourIds = repertoire != null
        ? null
        : await _smartEventTourIdsForDay(
            day: normalizedDay,
            eventTimeControls: eventTimeControls,
            liveOnly: liveOnly,
            completedOnly: completedOnly,
            minGameAverageElo: minGameAverageElo,
            searchQuery: searchQuery,
            extraFilter: extraFilter,
          );

    if (tourIds != null && tourIds.isEmpty) {
      return CurrentSmartEventDayPage(
        day: normalizedDay,
        games: const <Games>[],
        nextDay: deferNextDayLookup
            ? normalizedDay
            : await getCurrentSmartEventDay(
                liveOnly: liveOnly,
                completedOnly: completedOnly,
                minGameAverageElo: minGameAverageElo,
                maxGameAverageElo: maxGameAverageElo,
                eventTimeControls: eventTimeControls,
                before: normalizedDay,
                searchQuery: searchQuery,
                extraFilter: extraFilter,
                repertoire: repertoire,
              ),
        nextDayIsBoundary: deferNextDayLookup,
      );
    }

    final response = await _readSmartEventDayGameRows(
      day: normalizedDay,
      tourIds: tourIds,
      liveOnly: liveOnly,
      completedOnly: completedOnly,
      minGameAverageElo: minGameAverageElo,
      searchQuery: searchQuery,
      extraFilter: extraFilter,
      repertoire: repertoire,
    );

    final jsonList = response.cast<Map<String, dynamic>>().toList();
    final games = _smartEventClientFilter(
      await compute(_decodeGamesInIsolate, jsonList),
      // A tour list already holds only tours of the time controls.
      eventTimeControls: tourIds == null ? eventTimeControls : null,
      completedOnly: completedOnly,
      minGameAverageElo: minGameAverageElo,
      maxGameAverageElo: maxGameAverageElo,
    );

    final result = _deduplicateGames(games);
    result.sort(_compareCurrentSmartGames);

    return CurrentSmartEventDayPage(
      day: normalizedDay,
      games: result,
      nextDay: deferNextDayLookup
          ? normalizedDay
          : await getCurrentSmartEventDay(
              liveOnly: liveOnly,
              completedOnly: completedOnly,
              minGameAverageElo: minGameAverageElo,
              maxGameAverageElo: maxGameAverageElo,
              eventTimeControls: eventTimeControls,
              before: normalizedDay,
              searchQuery: searchQuery,
              extraFilter: extraFilter,
              repertoire: repertoire,
            ),
      nextDayIsBoundary: deferNextDayLookup,
    );
  }

  /// Legacy path: smart-event games from a frozen tour-id snapshot.
  ///
  /// Prefer [getCurrentSmartEventGamesOnDay]. Kept for callers that still
  /// hold an explicit tour list. Pages through matching rows up to [limit].
  Future<List<Games>> getSmartEventGamesFromTourIds({
    required List<String> tourIds,
    GameFilter? filter,
    String? query,
    int? minAverageEloForPrefilter,
    int limit = 6000,
    int offset = 0,
  }) async {
    if (tourIds.isEmpty) return <Games>[];

    return handleApiCall(() async {
      final tcDb = _timeControlDbValue(
        filter?.timeControl ?? GameTimeControlFilter.all,
      );
      final baseCols = tcDb != null
          ? _gameListSelectColumnsAtSpeed
          : _gameListSelectColumns;
      // Inner-join rounds so the .or() below evicts parent games whose round
      // hasn't started — mirrors the home Current/For You contract that the
      // most up-to-date row a query may return is a live game, never a
      // pre-uploaded future pairing on a `next_round_start` round.
      final selectCols =
          '$baseCols,\nrounds!games_round_id_fkey!inner(starts_at)';
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final trimmedQuery = query?.trim();

      final jsonList = <Map<String, dynamic>>[];
      var pageOffset = offset;
      var remaining = limit;

      while (remaining > 0) {
        final pageSize = remaining > _tourGamesFetchPageSize
            ? _tourGamesFetchPageSize
            : remaining;

        dynamic dbQuery = supabase
            .from('games')
            .select(selectCols)
            .inFilter('tour_id', tourIds)
            .eq('is_mirror', false)
            .or(
              'starts_at.is.null,starts_at.lte.$nowIso',
              referencedTable: 'rounds',
            );

        if (trimmedQuery != null && trimmedQuery.isNotEmpty) {
          dbQuery = dbQuery.or(
            orContains(_smartEventSearchColumns, trimmedQuery),
          );
        }

        dbQuery = _applySmartEventFilterChain(
          query: dbQuery,
          filter: filter,
          tcDb: tcDb,
          minAverageEloForPrefilter: minAverageEloForPrefilter,
        );

        final response = await dbQuery
            .order('last_move_time', ascending: false, nullsFirst: false)
            .order('game_day', ascending: false, nullsFirst: false)
            .order('date_start', ascending: false, nullsFirst: false)
            .order('player_max_rating', ascending: false, nullsFirst: false)
            .range(pageOffset, pageOffset + pageSize - 1);

        final responseList = response as List;
        jsonList.addAll(responseList.cast<Map<String, dynamic>>());

        if (!shouldFetchAnotherTourGamesPage(
          responseList.length,
          pageSize: pageSize,
        )) {
          break;
        }
        pageOffset += responseList.length;
        remaining -= responseList.length;
      }

      return compute(_decodeGamesInIsolate, jsonList);
    });
  }

  /// Resolve the best tour to open for an event group.
  ///
  /// Priority:
  /// 1) live games with moves
  /// 2) most recently moved game
  /// 3) most recently started round
  /// 4) nearest upcoming round when nothing started yet
  Future<String?> getMostRelevantTourId({required List<String> tourIds}) async {
    if (tourIds.isEmpty) return null;

    try {
      final liveResponse = await supabase
          .from('games')
          .select('tour_id,last_move_time,date_start')
          .inFilter('tour_id', tourIds)
          .eq('is_mirror', false)
          .inFilter('status', ['*', 'ongoing'])
          .not('last_move_time', 'is', null)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .order('date_start', ascending: false, nullsFirst: false)
          .limit(1);

      if (liveResponse.isNotEmpty) {
        final id = liveResponse.first['tour_id'];
        if (id is String && id.isNotEmpty) {
          return id;
        }
      }

      final recentResponse = await supabase
          .from('games')
          .select('tour_id,last_move_time,date_start')
          .inFilter('tour_id', tourIds)
          .eq('is_mirror', false)
          .not('last_move_time', 'is', null)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(1);

      if (recentResponse.isNotEmpty) {
        final id = recentResponse.first['tour_id'];
        if (id is String && id.isNotEmpty) {
          return id;
        }
      }

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final startedRounds = await supabase
          .from('rounds')
          .select(
            'tour_id,starts_at,tours!rounds_tour_id_fkey!inner(is_mirror)',
          )
          .inFilter('tour_id', tourIds)
          .eq('tours.is_mirror', false)
          .not('starts_at', 'is', null)
          .lte('starts_at', nowIso)
          .order('starts_at', ascending: false)
          .limit(1);

      if (startedRounds.isNotEmpty) {
        final id = startedRounds.first['tour_id'];
        if (id is String && id.isNotEmpty) {
          return id;
        }
      }

      final upcomingRounds = await supabase
          .from('rounds')
          .select(
            'tour_id,starts_at,tours!rounds_tour_id_fkey!inner(is_mirror)',
          )
          .inFilter('tour_id', tourIds)
          .eq('tours.is_mirror', false)
          .not('starts_at', 'is', null)
          .gte('starts_at', nowIso)
          .order('starts_at', ascending: true)
          .limit(1);

      if (upcomingRounds.isNotEmpty) {
        final id = upcomingRounds.first['tour_id'];
        if (id is String && id.isNotEmpty) {
          return id;
        }
      }

      return null;
    } catch (e) {
      debugPrint('[GameRepository] Error in getMostRelevantTourId: $e');
      return null;
    }
  }

  Future<Map<String, DateTime>> getLatestLastMoveTimesByRoundIds(
    List<String> roundIds,
  ) async {
    if (roundIds.isEmpty) return <String, DateTime>{};

    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select('round_id,last_move_time')
          .inFilter('round_id', roundIds)
          .not('last_move_time', 'is', null)
          .order('last_move_time', ascending: false, nullsFirst: false);

      final latestByRoundId = <String, DateTime>{};
      for (final row in response as List) {
        final roundId = row['round_id'] as String?;
        final lastMoveTimeRaw = row['last_move_time'] as String?;
        if (roundId == null || roundId.isEmpty || lastMoveTimeRaw == null) {
          continue;
        }
        latestByRoundId.putIfAbsent(
          roundId,
          () => DateTime.parse(lastMoveTimeRaw),
        );
      }

      return latestByRoundId;
    });
  }

  /// When the server last said it has no `get_live_game_ids` (an older
  /// backend): it is not asked again for [_liveGameIdsRecheck].
  static DateTime? _liveGameIdsMissingAt;
  static const Duration _liveGameIdsRecheck = Duration(minutes: 10);

  @visibleForTesting
  static void resetLiveGameIdsAvailability() => _liveGameIdsMissingAt = null;

  /// The ids of the games in play right now (`get_live_game_ids`): a game
  /// in a live round that is fresh (a move within two hours), with a move,
  /// not finished, not a mirror. The one rule "See N live" counts by.
  ///
  /// Scope it to an event's tours ([tourIds]: the selected one, Combined
  /// categories, sibling stages), to the reader's favorite players
  /// ([fideIds], with Favorites' [filter]) or to a federation
  /// ([countryCode], with Countrymen's rating floor [minElo] and [filter]).
  /// An empty scope has nothing in play. The list filters are the ones the
  /// Favorites and Countrymen lists query with, so the ids are games those
  /// lists can show ([liveGameIdsRpcParams]).
  ///
  /// Null when the answer is unknown: the backend has no such function yet
  /// (it ships in an additive migration; old backends degrade to "See
  /// live"), or there is no session (the function is granted to
  /// `authenticated`, which guests are). Other failures throw.
  Future<Set<String>?> getLiveGameIds({
    List<String>? tourIds,
    List<String>? fideIds,
    String? countryCode,
    int minElo = 0,
    GameFilter? filter,
  }) async {
    final params = liveGameIdsRpcParams(
      tourIds: tourIds,
      fideIds: fideIds,
      countryCode: countryCode,
      minElo: minElo,
      filter: filter,
    );
    if (params == null) return <String>{};
    final missingAt = _liveGameIdsMissingAt;
    if (missingAt != null &&
        DateTime.now().difference(missingAt) < _liveGameIdsRecheck) {
      return null;
    }
    if (!_hasSignedInSession) return null;

    return handleApiCall(() async {
      try {
        final response = await supabase.rpc(
          'get_live_game_ids',
          params: params,
        );
        _liveGameIdsMissingAt = null;
        return <String>{
          for (final row in response as List)
            if ((row as Map)['id'] case final String id when id.isNotEmpty) id,
        };
      } on PostgrestException catch (error) {
        // PGRST202 / 42883: no such function (or signature) on this backend.
        if (error.code == 'PGRST202' || error.code == '42883') {
          _liveGameIdsMissingAt = DateTime.now();
          return null;
        }
        // 42501: the session ended between the check and the call.
        if (error.code == '42501') return null;
        rethrow;
      }
    });
  }

  Future<List<String>> getStrictLiveGroupBroadcastIds({
    required List<String> liveRoundIds,
    int staleAfterSeconds = 7200,
  }) async {
    if (liveRoundIds.isEmpty) return const <String>[];

    return handleApiCall(() async {
      final response = await supabase.rpc(
        'get_strict_live_group_broadcast_ids',
        params: {
          'p_live_round_ids': liveRoundIds,
          'p_stale_after_seconds': staleAfterSeconds,
        },
      );

      return [
        for (final row in response as List)
          if ((row as Map)['group_broadcast_id'] case final String id
              when id.isNotEmpty)
            id,
      ];
    });
  }

  /// Both For You RPCs are granted to `authenticated` only (guests are
  /// anonymous users, so they qualify). A refresh landing after sign-out,
  /// while favorites still hold the last user's list as they reload, would
  /// reach PostgREST as anon and fail with "permission denied"
  /// (CHESSEVER-1PT/1WN). There is nothing to personalise without a session.
  bool get _hasSignedInSession => supabase.auth.currentSession != null;

  /// Returns highest-category latest-round top-board game cards for each For You event in one RPC.
  Future<Map<String, List<Games>>> getForYouTopGamesByEventIds({
    required List<String> eventIds,
    int boardsPerEvent = 4,
  }) async {
    if (eventIds.isEmpty || !_hasSignedInSession) {
      return <String, List<Games>>{};
    }

    return handleApiCall(() async {
      final response = await supabase.rpc(
        'get_for_you_top_games',
        params: {'p_event_ids': eventIds, 'p_boards_per_event': boardsPerEvent},
      );

      final gamesByEventId = <String, List<Games>>{};
      for (final item in response as List) {
        final json = Map<String, dynamic>.from(item as Map);
        final eventId = json['event_id'] as String?;
        if (eventId == null || eventId.isEmpty) continue;

        gamesByEventId
            .putIfAbsent(eventId, () => <Games>[])
            .add(Games.fromJson(json));
      }

      return {
        for (final entry in gamesByEventId.entries)
          entry.key: _deduplicateGames(entry.value),
      };
    });
  }

  /// The boards in play in [tourIds]: a move within [activeSince] and a
  /// live status. Only ids, tours and rounds, so Today's live-board check can
  /// run every 20 s while Today is on screen. The same read desktop and
  /// app.chessever.com make (`chessever_frontend_desktop` PR #470).
  Future<List<({String gameId, String tourId, String roundId})>>
  getForYouLiveBoardRefs({
    required List<String> tourIds,
    required DateTime activeSince,
    int limit = 500,
  }) async {
    if (tourIds.isEmpty) {
      return const <({String gameId, String tourId, String roundId})>[];
    }
    return handleApiCall(() async {
      final response = await supabase
          .from('games')
          .select('id, tour_id, round_id')
          .inFilter('tour_id', tourIds)
          .eq('is_mirror', false)
          .inFilter('status', smartEventLiveGameStatuses)
          .gte('last_move_time', activeSince.toUtc().toIso8601String())
          .not('last_move', 'is', null)
          .neq('last_move', '')
          .limit(limit);
      return <({String gameId, String tourId, String roundId})>[
        for (final row in response as List)
          if (row case {
            'id': final String gameId,
            'tour_id': final String tourId,
          })
            (
              gameId: gameId,
              tourId: tourId,
              roundId: (row['round_id'] as String?) ?? '',
            ),
      ];
    });
  }

  /// Returns matching favorite-player FIDE IDs for each For You event in one batched RPC.
  Future<Map<String, List<int>>> getForYouFavoritePlayerFideIdsByEventIds({
    required List<String> eventIds,
    required List<int> favoriteFideIds,
  }) async {
    if (eventIds.isEmpty || favoriteFideIds.isEmpty || !_hasSignedInSession) {
      return <String, List<int>>{};
    }

    return handleApiCall(() async {
      final response = await supabase.rpc(
        'get_for_you_favorite_player_counts',
        params: {'p_event_ids': eventIds, 'p_fide_ids': favoriteFideIds},
      );

      final matchesByEventId = <String, List<int>>{};
      for (final item in response as List) {
        final json = Map<String, dynamic>.from(item as Map);
        final eventId = json['event_id'] as String?;
        if (eventId == null || eventId.isEmpty) continue;

        final fideIds =
            (json['fide_ids'] as List? ?? const [])
                .map(_parseRpcInt)
                .whereType<int>()
                .toSet()
                .toList()
              ..sort();
        matchesByEventId[eventId] = fideIds;
      }

      return matchesByEventId;
    });
  }

  /// Get games for "For You" event cards
  /// Current round = live games with moves, else most recently played,
  /// else earliest upcoming round when nothing has started yet.
  Future<List<Games>> getForYouEventGames({
    required List<String> tourIds,
    int neededCount = 4,
  }) async {
    if (tourIds.isEmpty) return <Games>[];

    try {
      // Step 1: Check for live games first - their round is the "current" round
      final liveResponse = await supabase
          .from('games')
          .select('round_id, last_move_time, date_start')
          .inFilter('tour_id', tourIds)
          .eq('is_mirror', false)
          .inFilter('status', ['*', 'ongoing'])
          .not('last_move_time', 'is', null)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .order('date_start', ascending: false, nullsFirst: false)
          .limit(1);

      Set<String> currentRoundIds = {};

      if (liveResponse.isNotEmpty) {
        // Live games exist - use the most recently active live round
        final liveRoundId = liveResponse.first['round_id'];
        if (liveRoundId is String && liveRoundId.isNotEmpty) {
          currentRoundIds = {liveRoundId};
          debugPrint(
            '[GameRepository] ForYou: Found live round: $currentRoundIds',
          );
        }
      }

      if (currentRoundIds.isEmpty) {
        // No live games - find most recently played round (by last_move_time)
        final recentResponse = await supabase
            .from('games')
            .select('round_id')
            .inFilter('tour_id', tourIds)
            .eq('is_mirror', false)
            .not('last_move_time', 'is', null)
            .order('last_move_time', ascending: false)
            .limit(1);

        if (recentResponse.isNotEmpty) {
          currentRoundIds.add(recentResponse.first['round_id'] as String);
          debugPrint(
            '[GameRepository] ForYou: Most recent round: $currentRoundIds',
          );
        }
      }

      if (currentRoundIds.isEmpty) {
        // No games played yet - use the earliest upcoming round (by starts_at)
        final nowIso = DateTime.now().toUtc().toIso8601String();
        List<dynamic>? roundResponse;
        try {
          roundResponse = await supabase
              .from('rounds')
              .select(
                'id, starts_at, tours!rounds_tour_id_fkey!inner(is_mirror)',
              )
              .inFilter('tour_id', tourIds)
              .eq('tours.is_mirror', false)
              .not('starts_at', 'is', null)
              .gte('starts_at', nowIso)
              .order('starts_at', ascending: true)
              .limit(1);
        } catch (e) {
          debugPrint(
            '[GameRepository] ForYou: Failed to load upcoming rounds ($e)',
          );
        }

        if (roundResponse != null && roundResponse.isNotEmpty) {
          final roundId = roundResponse.first['id'];
          if (roundId is String && roundId.isNotEmpty) {
            currentRoundIds.add(roundId);
            debugPrint(
              '[GameRepository] ForYou: Earliest upcoming round: $currentRoundIds',
            );
          }
        }
      }

      if (currentRoundIds.isEmpty) return <Games>[];

      // Step 2: Fetch games from current round(s), ordered by ELO
      final gamesResponse = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .inFilter('round_id', currentRoundIds.toList())
          .order('player_max_rating', ascending: false, nullsFirst: false)
          .limit(neededCount + 4);

      final games = <Games>[];
      if (gamesResponse.isNotEmpty) {
        final jsonList = gamesResponse
            .cast<Map<String, dynamic>>()
            .toList();
        games.addAll(await compute(_decodeGamesInIsolate, jsonList));
      }

      return games;
    } catch (e) {
      debugPrint('[GameRepository] Error in getForYouEventGames: $e');
      return <Games>[];
    }
  }

  /// Get top live games globally, ordered by recency.
  Future<List<Games>> getTopLiveGames({int limit = 200}) async {
    return handleApiCall(() async {
      // Order by date_start first to group games by day, then by last_move_time
      final response = await supabase
          .from('games')
          .select(_gameListSelectColumns)
          .eq('status', '*')
          .eq('is_mirror', false)
          .order('date_start', ascending: false, nullsFirst: false)
          .order('last_move_time', ascending: false, nullsFirst: false)
          .limit(limit);

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);
      return games;
    });
  }

  /// Get distinct game dates for favorited players.
  /// Returns dates in descending order (most recent first).
  /// When [filter] is supplied, the same predicates that constrain the games
  /// fetch are applied to the date pagination so users don't page through
  /// empty days when, e.g. they've selected "Completed + 1-0 + Classical".
  Future<List<DateTime>> getDistinctDatesForFavorites({
    required List<String> fideIds,
    GameFilter? filter,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) return <DateTime>[];

      debugPrint(
        '[GameRepository] getDistinctDatesForFavorites: fideIds=${fideIdInts.length}',
      );

      final response = await supabase.rpc(
        'get_distinct_dates_for_favorites',
        params: {
          'fide_ids': fideIdInts,
          'limit_count': limit,
          'offset_count': offset,
          ..._gameFilterRpcParams(filter),
        },
      );

      final dates = <DateTime>[];

      for (final row in (response as List)) {
        final dateStr = row['date_start']?.toString();
        if (dateStr == null) continue;
        try {
          dates.add(DateTime.parse(dateStr));
        } catch (e) {
          debugPrint('[GameRepository] Error parsing date: $dateStr');
        }
      }

      final filteredDates = _filterDatesForLiveFilter(
        _filterOutFutureDates(dates),
        filter,
      );
      debugPrint(
        '[GameRepository] getDistinctDatesForFavorites: found ${filteredDates.length} dates',
      );
      return filteredDates;
    });
  }

  /// Drops pairings that have not started from the Favorites and Countrymen
  /// day lists. Broadcasts publish a later round's boards hours early, and on
  /// a two-round day those rows carry today's `game_day`, so without this the
  /// lists show starting-position boards for games still to come. A finished
  /// game keeps its result even when it never recorded a move time.
  static const _startedGameFilter = 'status.neq.*,last_move_time.not.is.null';

  /// Get ALL games by FIDE IDs for a specific date.
  /// No pagination - returns all games for the date.
  /// Server-side filters from [filter] are applied so the result already
  /// matches the active GameFilter without a client-side second pass.
  Future<List<Games>> getGamesByFideIdsAndDate({
    required List<String> fideIds,
    required DateTime date,
    GameFilter? filter,
  }) async {
    return handleApiCall(() async {
      final fideIdInts = _parseFideIds(fideIds);
      if (fideIdInts.isEmpty) return <Games>[];

      final dateStr =
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      final dayStartUtc = DateTime.utc(date.year, date.month, date.day);
      final nextDayUtc = dayStartUtc.add(const Duration(days: 1));
      // Match game_day first (PGN [Date], stable per round), then fall back
      // to last_move_time, then date_start. date_start is the broadcast
      // pairing-upload day and can drift several days from the round day on
      // pre-created multi-round broadcasts (e.g. GCT), so it is only used
      // when game_day and last_move_time are both null on the row.
      final dayFilter =
          'game_day.eq.$dateStr,'
          'and(game_day.is.null,last_move_time.gte.${dayStartUtc.toIso8601String()},last_move_time.lt.${nextDayUtc.toIso8601String()}),'
          'and(game_day.is.null,last_move_time.is.null,date_start.eq.$dateStr)';
      final tcDb = _timeControlDbValue(
        filter?.timeControl ?? GameTimeControlFilter.all,
      );
      debugPrint(
        '[GameRepository] getGamesByFideIdsAndDate: fideIds=${fideIdInts.length}, date=$dateStr, filter=${filter?.hasActiveFilters == true}',
      );

      final selectCols = tcDb != null
          ? _gameListPreviewSelectColumnsAtSpeed
          : _gameListPreviewSelectColumns;

      var dbQuery = supabase
          .from('games')
          .select('$selectCols,$_dayPlaceColumns')
          .overlaps('player_fide_ids', fideIdInts)
          .eq('is_mirror', false)
          .or(dayFilter)
          .or(_startedGameFilter);

      dbQuery = applyFavoritesFilterToSupabaseQuery(
        query: dbQuery,
        filter: filter,
        fideIds: fideIdInts,
        timeControlDbValue: tcDb,
      );

      final response = await dbQuery.order(
        'last_move_time',
        ascending: false,
        nullsFirst: false,
      );

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint(
        '[GameRepository] getGamesByFideIdsAndDate: found ${games.length} games for $dateStr',
      );
      return _hydratePgnForSecondaryPeriodGames(games);
    });
  }

  /// Get distinct game dates for a country.
  /// Returns dates in descending order (most recent first).
  /// When [filter] is supplied, all filter predicates are applied to the
  /// date pagination on the server so pages are dense with matching games.
  /// `filter.minRating` is folded into `minElo` (max of both) because the
  /// RPC already exposes a single rating-floor parameter for this code path.
  Future<List<DateTime>> getDistinctDatesForCountry({
    required String countryCode,
    int minElo = 0,
    GameFilter? filter,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      debugPrint(
        '[GameRepository] getDistinctDatesForCountry: countryCode=$normalizedCode',
      );

      final mergedParams = _gameFilterRpcParams(filter)
        ..remove('p_min_rating'); // folded into min_elo for country RPC
      final effectiveMinElo = (filter == null)
          ? minElo
          : (minElo > filter.minRating ? minElo : filter.minRating);

      final response = await supabase.rpc(
        'get_distinct_dates_for_country',
        params: {
          'country_code': normalizedCode,
          'min_elo': effectiveMinElo,
          'limit_count': limit,
          'offset_count': offset,
          ...mergedParams,
        },
      );

      final dates = <DateTime>[];

      for (final row in (response as List)) {
        final dateStr = row['date_start']?.toString();
        if (dateStr == null) continue;
        try {
          dates.add(DateTime.parse(dateStr));
        } catch (e) {
          debugPrint('[GameRepository] Error parsing date: $dateStr');
        }
      }

      final filteredDates = _filterDatesForLiveFilter(
        _filterOutFutureDates(dates),
        filter,
      );
      debugPrint(
        '[GameRepository] getDistinctDatesForCountry: found ${filteredDates.length} dates',
      );
      return filteredDates;
    });
  }

  List<DateTime> _filterOutFutureDates(List<DateTime> dates) {
    if (dates.isEmpty) return dates;
    final nowUtc = DateTime.now().toUtc();
    final todayUtc = DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day);
    return dates.where((date) {
      final dateUtc = DateTime.utc(date.year, date.month, date.day);
      return !dateUtc.isAfter(todayUtc);
    }).toList();
  }

  /// Get games by country for a specific date.
  /// Returns ALL games for the date (no limit) - the countrymen tab should display
  /// everything your countrymen played on that date.
  /// Server-side filters from [filter] are applied to the PostgREST query.
  Future<List<Games>> getGamesByCountryAndDate({
    required String countryCode,
    required DateTime date,
    int minElo = 0,
    GameFilter? filter,
  }) async {
    return handleApiCall(() async {
      final normalizedCode = _normalizeCountryCode(countryCode);
      final dateStr =
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      final dayStartUtc = DateTime.utc(date.year, date.month, date.day);
      final nextDayUtc = dayStartUtc.add(const Duration(days: 1));
      // Match game_day first (PGN [Date], stable per round), then fall back
      // to last_move_time, then date_start. date_start is the broadcast
      // pairing-upload day and can drift several days from the round day on
      // pre-created multi-round broadcasts (e.g. GCT), so it is only used
      // when game_day and last_move_time are both null on the row.
      final dayFilter =
          'game_day.eq.$dateStr,'
          'and(game_day.is.null,last_move_time.gte.${dayStartUtc.toIso8601String()},last_move_time.lt.${nextDayUtc.toIso8601String()}),'
          'and(game_day.is.null,last_move_time.is.null,date_start.eq.$dateStr)';
      final tcDb = _timeControlDbValue(
        filter?.timeControl ?? GameTimeControlFilter.all,
      );
      final effectiveMinElo = filter == null
          ? minElo
          : (minElo > filter.minRating ? minElo : filter.minRating);
      debugPrint(
        '[GameRepository] getGamesByCountryAndDate: countryCode=$normalizedCode, date=$dateStr, filter=${filter?.hasActiveFilters == true}',
      );

      final selectCols = tcDb != null
          ? _gameListPreviewSelectColumnsAtSpeed
          : _gameListPreviewSelectColumns;

      var dbQuery = supabase
          .from('games')
          .select(selectCols)
          .contains('player_feds', [normalizedCode])
          .eq('is_mirror', false)
          .or(dayFilter)
          .or(_startedGameFilter)
          .gte('player_max_rating', effectiveMinElo);

      dbQuery = applyCountryFilterToSupabaseQuery(
        query: dbQuery,
        filter: filter,
        countryCode: normalizedCode,
        timeControlDbValue: tcDb,
      );

      final response = await dbQuery.order(
        'last_move_time',
        ascending: false,
        nullsFirst: false,
      );

      final jsonList = (response as List)
          .cast<Map<String, dynamic>>()
          .toList();

      final games = await compute(_decodeGamesInIsolate, jsonList);

      debugPrint(
        '[GameRepository] getGamesByCountryAndDate: found ${games.length} games',
      );
      return _hydratePgnForSecondaryPeriodGames(games);
    });
  }

  /// Backfills PGN onto the few rows that need it for the FIDE 40-move time
  /// bonus (Trello #1005).
  ///
  /// The preview projection drops PGN on purpose — finished games average
  /// ~3.6 KB of movetext, so a full page would grow by well over 100 KB. But
  /// the bonus correction has to read a side's clock history to tell whether
  /// the relay already credited the extra time, and guessing without it would
  /// either under-report (the reported bug) or double-count (a worse one).
  ///
  /// Only *ongoing* games from events that actually declare a secondary period
  /// qualify, and their movetext is small (~1.6 KB), so this costs one narrow
  /// round trip on the rare page that contains any.
  Future<List<Games>> _hydratePgnForSecondaryPeriodGames(
    List<Games> games,
  ) async {
    final pending = gameIdsNeedingSecondaryPeriodPgn(games);
    if (pending.isEmpty) return games;

    try {
      final rows = await supabase
          .from('games')
          .select('id,pgn')
          .inFilter('id', pending);
      final pgnById = <String, String>{};
      for (final row in rows as List) {
        final id = row['id'] as String?;
        final pgn = row['pgn'] as String?;
        if (id != null && pgn != null && pgn.isNotEmpty) pgnById[id] = pgn;
      }
      if (pgnById.isEmpty) return games;

      return games.map((game) {
        final pgn = pgnById[game.id];
        return pgn == null ? game : game.copyWith(pgn: pgn);
      }).toList();
    } catch (e) {
      // A clock that is 30 minutes low beats an empty list — fall back to the
      // uncorrected rows rather than failing the whole page.
      debugPrint('[GameRepository] 40-move PGN hydration failed: $e');
      return games;
    }
  }

  dynamic _applySmartEventFilterChain({
    required dynamic query,
    required GameFilter? filter,
    required String? tcDb,
    required int? minAverageEloForPrefilter,
  }) {
    if (filter == null && minAverageEloForPrefilter == null) return query;

    if (filter != null && filter.hasActiveFilters) {
      switch (filter.live) {
        case GameLiveFilter.live:
          query = query.or('status.is.null,status.eq.*');
          query = query.or(_currentLiveDayFilter());
          break;
        case GameLiveFilter.completed:
          query = query.not('status', 'is', null).neq('status', '*');
          break;
        case GameLiveFilter.all:
          break;
      }

      switch (filter.result) {
        case GameResultFilter.whiteWins:
          query = query.eq('status', '1-0');
          break;
        case GameResultFilter.blackWins:
          query = query.eq('status', '0-1');
          break;
        case GameResultFilter.draw:
          query = query.inFilter('status', _drawStatusValues);
          break;
        case GameResultFilter.all:
          break;
      }

      if (tcDb != null) {
        query = wherePlayedAt(query, tcDb);
      }

      query = applyEcoFilterToSupabaseQuery(query, filter.eco);

      if (filter.minYear != GameFilter.defaultMinYear) {
        query = query.or(_yearLowerBoundFilter(filter.minYear));
      }
      if (filter.maxYear < DateTime.now().year) {
        query = query.or(_yearUpperBoundFilter(filter.maxYear));
      }

      switch (filter.online) {
        case GameOnlineFilter.online:
          query = query.not('lichess_id', 'is', null);
          break;
        case GameOnlineFilter.otb:
          query = query.filter('lichess_id', 'is', 'null');
          break;
        case GameOnlineFilter.all:
          break;
      }
    }

    final filterMinRating = filter?.minRating ?? GameFilter.defaultMinRating;
    final safeMinRating =
        minAverageEloForPrefilter != null &&
            minAverageEloForPrefilter > filterMinRating
        ? minAverageEloForPrefilter
        : filterMinRating;
    if (safeMinRating > GameFilter.defaultMinRating) {
      query = query.gte('player_max_rating', safeMinRating);
    }

    return query;
  }
}

// Takes the rows as PostgREST decoded them. Callers used to json.encode every
// row (PGN included) on the UI isolate so this could json.decode it again here;
// the maps are sent as they are instead, and strings are shared between
// isolates, not copied.
List<Games> _decodeGamesInIsolate(List<Map<String, dynamic>> rows) {
  final games = rows.map(Games.fromJson).toList();
  return _deduplicateGames(games);
}

List<Games> _decodeGameRowsInIsolate(List<Map<String, dynamic>> rows) =>
    rows.map(Games.fromJson).toList();

/// Ids of the rows a preview page must fetch PGN for so the FIDE 40-move time
/// bonus can be applied without double-counting (Trello #1005).
///
/// Deliberately narrow: only games that are still running, already missing
/// their movetext, and belong to an event whose time control declares a
/// secondary period. Everything else is either already correct or would be a
/// pointless payload.
@visibleForTesting
List<String> gameIdsNeedingSecondaryPeriodPgn(List<Games> games) {
  final ids = <String>[];
  for (final game in games) {
    if (game.pgn != null && game.pgn!.isNotEmpty) continue;
    if (game.status != '*') continue;
    if (parseSecondaryTimePeriod(game.timeControlText) == null) continue;
    ids.add(game.id);
  }
  return ids;
}

/// Removes duplicate games by ID, keeping the first occurrence.
List<Games> _deduplicateGames(List<Games> games) {
  final seen = <String>{};
  return games.where((game) => seen.add(game.id)).toList();
}

int _compareCurrentSmartGames(Games a, Games b) {
  final aDay = _currentSmartGameDay(a);
  final bDay = _currentSmartGameDay(b);
  final byDay = bDay.compareTo(aDay);
  if (byDay != 0) return byDay;

  final byAverageElo = gameStructuredAverageRating(
    b,
  ).compareTo(gameStructuredAverageRating(a));
  if (byAverageElo != 0) return byAverageElo;

  final byTopElo = _currentSmartGameTopElo(
    b,
  ).compareTo(_currentSmartGameTopElo(a));
  if (byTopElo != 0) return byTopElo;

  final aBoard = a.boardNr;
  final bBoard = b.boardNr;
  if (aBoard != null && bBoard != null) return aBoard.compareTo(bBoard);
  if (aBoard != null) return -1;
  if (bBoard != null) return 1;

  return a.id.compareTo(b.id);
}

DateTime _currentSmartGameDay(Games game) {
  final raw =
      game.gameDay ?? game.lastMoveTime ?? game.dateStart ?? DateTime(0);
  return DateTime(raw.year, raw.month, raw.day);
}

int _currentSmartGameTopElo(Games game) {
  final players = game.players;
  if (players == null || players.isEmpty) return 0;
  return players.fold<int>(
    0,
    (maxRating, player) =>
        player.rating > maxRating ? player.rating : maxRating,
  );
}

Iterable<List<T>> _chunks<T>(List<T> items, int size) sync* {
  for (var start = 0; start < items.length; start += size) {
    final end = start + size < items.length ? start + size : items.length;
    yield items.sublist(start, end);
  }
}

/// Only these rows need move text before any card is mounted. All other
/// completed rows get their full position/clock history on demand.
@visibleForTesting
bool tourIndexNeedsPgn(Games game) {
  if (!const {'1-0', '0-1', '1/2-1/2'}.contains(game.status?.trim())) {
    return true;
  }
  // A result with no move is a forfeit or a board that was not relayed.
  // Only its PGN tells them apart ([Termination "Unplayed"]), and a forfeit
  // must not be rated.
  if (game.lastMove?.trim().isEmpty ?? true) return true;
  // A result with Black to move on move 1 reads as a forfeit after White's
  // first move. Its PGN confirms it, or shows a game that was played while
  // the stored position stood still.
  final fen = game.fen?.trim().split(RegExp(r'\s+'));
  if (fen != null && fen.length >= 6 && fen[1] == 'b' && fen[5] == '1') {
    return true;
  }
  final players = game.players;
  return players == null ||
      players.length < 2 ||
      players.take(2).any((player) => player.rating <= 0);
}
