import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/match_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/match_play_schedule.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';

/// The exact, flattened structure painted by the regular tournament Games
/// list. Dropdown jumps, visible-round tracking, and game anchoring all consume
/// this same model so headers and collapsed knockout matches cannot make their
/// index arithmetic drift apart.
@immutable
class GamesTourFlattenedLayout {
  const GamesTourFlattenedLayout({
    required this.entries,
    required this.orderedGames,
    required this.matchGroupsByRound,
    required this.roundHeaderIndices,
    required this.gameItemIndices,
  });

  static const empty = GamesTourFlattenedLayout(
    entries: <GamesTourLayoutEntry>[],
    orderedGames: <GamesTourModel>[],
    matchGroupsByRound: <String, Map<String, List<GamesTourModel>>>{},
    roundHeaderIndices: <String, int>{},
    gameItemIndices: <String, int>{},
  );

  final List<GamesTourLayoutEntry> entries;
  final List<GamesTourModel> orderedGames;
  final Map<String, Map<String, List<GamesTourModel>>> matchGroupsByRound;
  final Map<String, int> roundHeaderIndices;
  final Map<String, int> gameItemIndices;

  int get itemCount => entries.length;

  GamesTourLayoutEntry? entryAt(int index) {
    if (index < 0 || index >= entries.length) return null;
    return entries[index];
  }

  int? roundHeaderIndex(String roundId) => roundHeaderIndices[roundId];

  int? itemIndexForGameId(String gameId) => gameItemIndices[gameId];

  String? firstGameIdAt(int itemIndex) {
    final entry = entryAt(itemIndex);
    return entry is GamesTourGameRowEntry ? entry.game1.gameId : null;
  }

  String? roundIdAt(int itemIndex) => entryAt(itemIndex)?.roundId;

  int? itemIndexForOrderedGameIndex(int gameIndex) {
    if (gameIndex < 0 || gameIndex >= orderedGames.length) return null;
    return itemIndexForGameId(orderedGames[gameIndex].gameId);
  }
}

sealed class GamesTourLayoutEntry {
  const GamesTourLayoutEntry({required this.roundId});

  final String? roundId;
}

final class GamesTourMatchFormatHeaderEntry extends GamesTourLayoutEntry {
  const GamesTourMatchFormatHeaderEntry(this.matchHeader)
    : super(roundId: null);

  final MatchHeaderModel matchHeader;
}

final class GamesTourRoundHeaderEntry extends GamesTourLayoutEntry {
  GamesTourRoundHeaderEntry({required this.round, required this.roundGames})
    : super(roundId: round.id);

  final GamesAppBarModel round;
  final List<GamesTourModel> roundGames;
}

/// One real source block inside a generated Combined round.
final class GamesTourSourceHeaderEntry extends GamesTourLayoutEntry {
  const GamesTourSourceHeaderEntry({
    required String roundId,
    required this.label,
    this.isExpanded = true,
  }) : super(roundId: roundId);

  final bool isExpanded;

  final String label;
}

class GamesTourSourceSection {
  const GamesTourSourceSection({
    required this.roundId,
    required this.label,
    required this.games,
  });
  final String roundId;
  final String label;
  final List<GamesTourModel> games;
}

final class GamesTourMatchHeaderEntry extends GamesTourLayoutEntry {
  const GamesTourMatchHeaderEntry({
    required String roundId,
    required this.matchHeader,
  }) : super(roundId: roundId);

  final MatchHeaderModel matchHeader;
}

final class GamesTourGameRowEntry extends GamesTourLayoutEntry {
  const GamesTourGameRowEntry({
    required String roundId,
    required this.game1,
    required this.globalIndex1,
    this.game2,
    this.globalIndex2,
    this.fixedBottomSide1,
    this.fixedBottomSide2,
    this.anchorIsWhite1,
    this.anchorIsWhite2,
    this.matchPlayMatch,
    this.matchPlayGameIds,
    required this.isLastInSection,
  }) : super(roundId: roundId);

  final GamesTourModel game1;
  final int globalIndex1;
  final GamesTourModel? game2;
  final int? globalIndex2;
  final Side? fixedBottomSide1;
  final Side? fixedBottomSide2;

  /// Set only for boards of a match-play match: whether the match's side A
  /// has White on that board. Compact cards keep A on the left and mark each
  /// player's colour; null leaves the card exactly as every other event.
  final bool? anchorIsWhite1;
  final bool? anchorIsWhite2;

  /// Match play only: the match this row belongs to (its header, game 1
  /// first) and the ids of the match's listed boards in render order. The
  /// list reads them for the match's time-control dividers
  /// (`match_time_controls.dart`). Null for every other row.
  final MatchHeaderModel? matchPlayMatch;
  final List<String>? matchPlayGameIds;
  final bool isLastInSection;
}

GamesTourFlattenedLayout buildGamesTourFlattenedLayout({
  required List<GamesAppBarModel> rounds,
  required Map<String, List<GamesTourModel>> gamesByRound,
  required GamesListViewMode mode,
  required Map<String, bool> matchExpansionState,
  required Map<String, bool> roundExpansionState,
  required bool isKnockoutTournament,
  required GameDisplayMode displayMode,
  bool isSearchMode = false,
  Map<String, List<GamesTourSourceSection>> sourceSectionsByRound = const {},
  Map<String, bool> sourceExpansionState = const {},
  MatchHeaderModel? matchFormatHeader,
  Map<String, DateTime?> roundStartTimesById = const <String, DateTime?>{},
  Map<String, List<TournamentPlayer>> sourceStandingsByTourId = const {},
  // Knockout rounds' full membership when [gamesByRound] holds a subset (a
  // search). Match-play matches read their gate, side A, score and order
  // from here; [gamesByRound] then only decides which rows show.
  Map<String, List<GamesTourModel>> fullGamesByRound = const {},
  Map<String, List<Map<String, dynamic>>> matchSchedulesByTourId = const {},
  // The server's games in play (`get_live_game_ids`). The list's rows keep
  // the moves they loaded with, so a knockout game that began since reads as
  // a 0-move shell; this keeps it first in its match, left in the grid.
  Set<String> inPlayGameIds = const <String>{},
}) {
  final entries = <GamesTourLayoutEntry>[];
  final orderedGames = <GamesTourModel>[];
  final matchGroupsByRound = <String, Map<String, List<GamesTourModel>>>{};
  final roundHeaderIndices = <String, int>{};
  final gameItemIndices = <String, int>{};
  final isGrid = mode == GamesListViewMode.chessBoardGrid;

  if (matchFormatHeader != null) {
    entries.add(GamesTourMatchFormatHeaderEntry(matchFormatHeader));
  }

  for (final round in rounds) {
    final roundGames = gamesByRound[round.id] ?? const <GamesTourModel>[];
    if (roundGames.isEmpty && !sourceSectionsByRound.containsKey(round.id)) {
      continue;
    }

    final isKnockoutRound = _isKnockoutRound(isKnockoutTournament, round);
    // Match play (a source round holding several games of one pairing, e.g.
    // Speed Chess Championship) is decided per match from the round's FULL
    // membership: a search hands over only its hits, and side A, the score
    // and the match order must not move with them. A match-play match orders
    // its games by their place in the match and anchors on game 1's White.
    // Every other match keeps the recency order and the highest-rated bottom
    // player, and a stage with no match-play match takes the legacy path
    // untouched.
    final fullRoundGames =
        isKnockoutRound
            ? (fullGamesByRound[round.id] ?? roundGames)
            : roundGames;
    final sequentialRounds = isKnockoutRound
        ? _totalChessRoundVisibility(
            fullRoundGames.isEmpty ? roundGames : fullRoundGames,
            inPlayGameIds: inPlayGameIds,
          )
        : null;
    final matchPlayKeys =
        isKnockoutRound
            ? KnockoutMatchDetector.matchPlayMatchKeys(
              isKnockoutTournament: isKnockoutTournament,
              games: fullRoundGames,
            )
            : const <String>{};
    final ownRoundStartsById =
        matchPlayKeys.isEmpty
            ? const <String, DateTime?>{}
            : <String, DateTime?>{
              for (final roundId
                  in KnockoutMatchDetector.singleMatchSourceRoundIds(
                    fullRoundGames,
                  ))
                roundId: roundStartTimesById[roundId],
            };
    final visibleGameIds =
        identical(fullRoundGames, roundGames)
            ? null
            : <String>{for (final game in roundGames) game.gameId};
    bool isVisible(GamesTourModel game) =>
        visibleGameIds == null || visibleGameIds.contains(game.gameId);
    final matchStarts = <String, DateTime?>{
      if (matchPlayKeys.isNotEmpty)
        for (final entry in KnockoutMatchDetector.groupByMatches(fullRoundGames).entries)
          if (matchPlayKeys.contains(entry.key))
            entry.key: matchPlayStartsAt(
              entry.value,
              schedulesByTourId: matchSchedulesByTourId,
              ownRoundStartsById: ownRoundStartsById,
            ),
    };
    final matches = !isKnockoutRound
        ? const <String, List<GamesTourModel>>{}
        : matchPlayKeys.isEmpty
        ? _orderMatchesByRecencyDesc(
            KnockoutMatchDetector.groupByMatches(roundGames),
            roundStartTimesById,
            inPlayGameIds: inPlayGameIds,
          )
        : KnockoutMatchDetector.orderMatchPlayMatches(
            <String, List<GamesTourModel>>{
              for (final entry in KnockoutMatchDetector.groupByMatches(
                fullRoundGames,
              ).entries)
                if (entry.value.any(isVisible))
                  entry.key: matchPlayKeys.contains(entry.key)
                      ? KnockoutMatchDetector.orderMatchPlayGamesChronologically(
                          entry.value,
                        )
                      : entry.value.where(isVisible).toList(),
            },
            ownRoundStartsById: ownRoundStartsById,
            scheduledStartsByMatchKey: matchStarts,
            matchPlayKeys: matchPlayKeys,
            legacyRecency: (games) =>
                matchupRecency(games, roundStartTimesById),
          );
    // The chronological grouping in `matches` still supplies the headers.
    final displayMatches = <String, List<GamesTourModel>>{};
    for (final entry in matches.entries) {
      final ordered = matchPlayKeys.contains(entry.key)
          ? KnockoutMatchDetector.orderMatchPlayGamesForDisplay(
              entry.value,
            ).where(isVisible).toList()
          : KnockoutMatchDetector.orderMatchGamesLatestFirst(
              entry.value,
              inPlayGameIds: inPlayGameIds,
            );
      if (sequentialRounds == null) {
        displayMatches[entry.key] = ordered;
        continue;
      }
      final (playedRounds, nextRound, betweenRounds) = sequentialRounds;
      final nextGame = ordered
          .where((game) => game.roundId == nextRound)
          .firstOrNull;
      final played = ordered
          .where((game) => playedRounds.contains(game.roundId))
          .toList();
      // In the two-board grid, preview the next published game beside the
      // one being played. Between rounds the next game leads as usual.
      final showNextBesideLive =
          !betweenRounds &&
          isGrid &&
          played.isNotEmpty &&
          KnockoutMatchDetector.isKnockoutGameLive(
            played.first,
            inPlayGameIds: inPlayGameIds,
          );
      displayMatches[entry.key] = [
        if (betweenRounds && nextGame != null) nextGame,
        if (showNextBesideLive && nextGame != null) ...[
          played.first,
          nextGame,
          ...played.skip(1),
        ] else
          ...played,
      ];
    }
    if (isKnockoutRound) {
      matchGroupsByRound[round.id] = displayMatches;
    }

    final orderedRoundGames =
        isKnockoutRound
            ? <GamesTourModel>[
              for (final matchGames in displayMatches.values) ...matchGames,
            ]
            : roundGames;
    if (sequentialRounds != null && orderedRoundGames.isEmpty) continue;
    final roundStartIndex = orderedGames.length;
    orderedGames.addAll(orderedRoundGames);

    roundHeaderIndices[round.id] = entries.length;
    entries.add(
      GamesTourRoundHeaderEntry(
        round: round,
        roundGames: sequentialRounds == null ? roundGames : orderedRoundGames,
      ),
    );

    final sources = sourceSectionsByRound[round.id];
    if (sources != null) {
      for (final source in sources) {
        roundHeaderIndices[source.roundId] = roundHeaderIndices[round.id]!;
      }
    }

    final isRoundExpanded =
        isSearchMode ? true : (roundExpansionState[round.id] ?? true);
    if (!isRoundExpanded) continue;

    if (!isKnockoutRound) {
      if (sources != null) {
        var offset = 0;
        for (final source in sources) {
          entries.add(
            GamesTourSourceHeaderEntry(
              roundId: source.roundId,
              label: source.label,
              isExpanded:
                  isSearchMode ||
                  (sourceExpansionState[source.roundId] ?? true),
            ),
          );
          if (isSearchMode || (sourceExpansionState[source.roundId] ?? true)) {
            _appendGameRows(
              entries: entries,
              gameItemIndices: gameItemIndices,
              roundId: source.roundId,
              games: source.games,
              globalIndices: List.generate(
                source.games.length,
                (index) => roundStartIndex + offset + index,
              ),
              isGrid: isGrid,
            );
          }
          offset += source.games.length;
        }
      } else {
        _appendGameRows(
          entries: entries,
          gameItemIndices: gameItemIndices,
          roundId: round.id,
          games: roundGames,
          globalIndices: List<int>.generate(
            roundGames.length,
            (index) => roundStartIndex + index,
            growable: false,
          ),
          isGrid: isGrid,
        );
      }
      continue;
    }

    var matchOffset = 0;
    for (final matchEntry in matches.entries) {
      final matchKey = matchEntry.key;
      final chronologicalGames = matchEntry.value;
      final matchGames = displayMatches[matchKey]!;
      if (sequentialRounds != null && matchGames.isEmpty) continue;
      final isMatchPlay = matchPlayKeys.contains(matchKey);
      final matchHeader = KnockoutMatchDetector.createMatchHeader(
        matchKey,
        chronologicalGames,
        // Display the matchup's kickoff. Activity still orders played
        // matches, but neither its last move nor the shared stage start is a
        // matchup's start time.
        playedAt: isMatchPlay
            ? matchStarts[matchKey]
            : matchupRecency(chronologicalGames, roundStartTimesById),
        sourceStandingsByTourId: sourceStandingsByTourId,
        isMatchPlay: isMatchPlay,
      );
      entries.add(
        GamesTourMatchHeaderEntry(roundId: round.id, matchHeader: matchHeader),
      );

      final isMatchExpanded =
          isSearchMode
              ? true
              : resolveMatchExpansionState(matchExpansionState, matchKey);
      if (isMatchExpanded) {
        final visibleGames = <GamesTourModel>[];
        final globalIndices = <int>[];
        for (var index = 0; index < matchGames.length; index++) {
          final game = matchGames[index];
          if (!_shouldShowGame(displayMode, game)) continue;
          visibleGames.add(game);
          globalIndices.add(roundStartIndex + matchOffset + index);
        }

        _appendGameRows(
          entries: entries,
          gameItemIndices: gameItemIndices,
          roundId: round.id,
          games: visibleGames,
          globalIndices: globalIndices,
          isGrid: isGrid,
          fixedBottomPlayerName:
              isMatchPlay ? null : _highestRatedPlayerName(matchGames),
          anchorIsWhiteByGameId:
              isMatchPlay
                  ? KnockoutMatchDetector.matchPlayAnchorIsWhiteByGameId(
                    chronologicalGames,
                  )
                  : null,
          matchPlayMatch: isMatchPlay ? matchHeader : null,
        );
      }

      matchOffset += matchGames.length;
    }
  }

  return GamesTourFlattenedLayout(
    entries: List<GamesTourLayoutEntry>.unmodifiable(entries),
    orderedGames: List<GamesTourModel>.unmodifiable(orderedGames),
    matchGroupsByRound:
        Map<String, Map<String, List<GamesTourModel>>>.unmodifiable(
          matchGroupsByRound,
        ),
    roundHeaderIndices: Map<String, int>.unmodifiable(roundHeaderIndices),
    gameItemIndices: Map<String, int>.unmodifiable(gameItemIndices),
  );
}

final _totalChessGameNumber = RegExp(r'^game-(\d+)(?:-|$)');

/// Played rounds and the next published round in a Total Chess stage.
/// Whether the stage is between rounds depends on every board, including
/// those hidden by search.
(Set<String>, String?, bool)? _totalChessRoundVisibility(
  List<GamesTourModel> games, {
  Set<String> inPlayGameIds = const <String>{},
}) {
  if (games.isEmpty ||
      !const {'qEXour3L', '6PTzCQFL'}.contains(games.first.tourId)) {
    return null;
  }
  final byRound = <String, List<GamesTourModel>>{};
  final slots = <String, int>{};
  for (final game in games) {
    final slug = game.roundSlug ?? '';
    final slot = slug == 'armageddon'
        ? 15
        : int.tryParse(_totalChessGameNumber.firstMatch(slug)?.group(1) ?? '');
    if (slot != null) slots[game.roundId] = slot;
    (byRound[game.roundId] ??= []).add(game);
  }
  if (slots.isEmpty) return null;

  final knownRounds = slots.keys.toList()
    ..sort((a, b) => slots[a]!.compareTo(slots[b]!));
  bool isFinished(GamesTourModel game) =>
      game.isDoubleForfeit || game.effectiveGameStatus.isFinished;
  final played = knownRounds
      .where(
        (id) => byRound[id]!.any(
          (game) =>
              game.isDoubleForfeit ||
              KnockoutMatchDetector.knockoutGameStarted(
                game,
                inPlayGameIds: inPlayGameIds,
              ),
        ),
      )
      .toList();
  final latestSlot = slots[played.lastOrNull] ?? 0;
  final allFinished = played.every((id) => byRound[id]!.every(isFinished));
  final next = knownRounds.where((id) => slots[id]! > latestSlot).firstOrNull;
  return (
    {...played, ...byRound.keys.where((id) => !slots.containsKey(id))},
    next,
    allFinished,
  );
}

/// Orders the collapsed matchups of a knockout stage so the most recently
/// played matchup card sits on top (descending datetime), matching how a live
/// bracket reads. Matchups with a board still being played outrank everything:
/// in a fast bracket some board finishes every few minutes, and a matchup
/// whose player is mid-think must not keep sinking below just-finished
/// matchups. Below the live tier, each matchup's recency is the LATEST of
/// every signal we hold, because no single one survives all ingestion shapes:
///
/// - source round `starts_at` — the only time-precise signal on bulk-imported
///   finished rounds (their `lastMoveTime` is null and play dates are
///   date-granular, so two matchups on the same day would otherwise tie);
/// - game `lastMoveTime` — actual play time on live-streamed rounds, which
///   outranks a stale scheduled start when a matchup is postponed and the
///   broadcast's `starts_at` is never corrected;
/// - game [GamesTourModel.bucketDate] — date-granular last resort.
///
/// Taking the max is safe: date-only fallbacks sit at midnight and can never
/// beat a same-day scheduled start, while a genuinely later actual-play date
/// always wins. Genuinely undated matchups sink to the bottom. Returns an
/// insertion-ordered map so every downstream consumer (ordered games, match
/// headers, index arithmetic) shares one order.
Map<String, List<GamesTourModel>> _orderMatchesByRecencyDesc(
  Map<String, List<GamesTourModel>> matches,
  Map<String, DateTime?> roundStartTimesById, {
  required Set<String> inPlayGameIds,
}) {
  if (matches.length <= 1) return matches;

  // Live means a board with a move that is not finished: 0-move boards
  // published ahead of their day are not play.
  final hasLiveBoardByKey = <String, bool>{
    for (final entry in matches.entries)
      entry.key: entry.value.any(
        (game) => KnockoutMatchDetector.isKnockoutGameLive(
          game,
          inPlayGameIds: inPlayGameIds,
        ),
      ),
  };
  int firstBoard(List<GamesTourModel> games) {
    var lowest = 1 << 30;
    for (final game in games) {
      final board = game.boardNr;
      if (board != null && board < lowest) lowest = board;
    }
    return lowest;
  }

  // Matches played side by side share source rounds (Total Chess: every
  // "Game N" round holds one board of each match). They keep board order
  // whatever their state; ordering them by state or latest finish moved
  // whichever match ended first or last.
  final matchKeysByRound = <String, Set<String>>{};
  for (final entry in matches.entries) {
    for (final game in entry.value) {
      matchKeysByRound.putIfAbsent(game.roundId, () => <String>{}).add(
        entry.key,
      );
    }
  }
  final roundCountByMatch = <String, int>{};
  for (final keys in matchKeysByRound.values) {
    for (final key in keys) {
      roundCountByMatch[key] = (roundCountByMatch[key] ?? 0) + 1;
    }
  }
  // One board per match in each of several shared rounds. Matches that share
  // a single round file but play at different times (Esports World Cup) keep
  // their recency order.
  final playedSideBySide =
      matchKeysByRound.values.any((keys) => keys.length > 1) &&
      roundCountByMatch.values.every((count) => count > 1);

  final entries =
      matches.entries.toList()..sort((a, b) {
        // Side by side, the event's board order is the order, as in every
        // other round: a match whose game ended first must not drop below
        // the ones still playing (Giri-MVL, board 1).
        if (playedSideBySide) {
          final byBoard = firstBoard(a.value).compareTo(firstBoard(b.value));
          if (byBoard != 0) return byBoard;
        }
        final aLive = hasLiveBoardByKey[a.key]!;
        final bLive = hasLiveBoardByKey[b.key]!;
        if (aLive != bLive) return aLive ? -1 : 1;
        if (aLive) {
          // Matches played at once keep bracket order; ordering them by
          // their last move would swap them on every move.
          final byBoard = firstBoard(a.value).compareTo(firstBoard(b.value));
          if (byBoard != 0) return byBoard;
        }
        final aDate = matchupRecency(a.value, roundStartTimesById);
        final bDate = matchupRecency(b.value, roundStartTimesById);
        if (aDate == null && bDate == null) return a.key.compareTo(b.key);
        if (aDate == null) return 1;
        if (bDate == null) return -1;
        final byDate = bDate.compareTo(aDate);
        return byDate != 0 ? byDate : a.key.compareTo(b.key);
      });

  return <String, List<GamesTourModel>>{
    for (final entry in entries) entry.key: entry.value,
  };
}

/// The single recency signal for one matchup: the latest of the source round
/// `starts_at`, actual per-game `lastMoveTime`, and date-granular
/// [GamesTourModel.bucketDate]. Both the collapsed-stage sort and the
/// matchup card's played-at label read from here so what the card shows is
/// exactly what the ordering used.
DateTime? matchupRecency(
  List<GamesTourModel> games,
  Map<String, DateTime?> roundStartTimesById,
) {
  DateTime? latest;
  void consider(DateTime? candidate) {
    if (candidate == null) return;
    final current = latest;
    if (current == null || candidate.isAfter(current)) latest = candidate;
  }

  // Boards not started yet (0-move boards published ahead of their day)
  // carry future dates; they date a matchup only when nothing was played.
  final started =
      games.where(KnockoutMatchDetector.knockoutGameStarted).toList();
  for (final game in started.isEmpty ? games : started) {
    consider(roundStartTimesById[game.roundId]);
    consider(game.lastMoveTime);
    consider(game.bucketDate);
  }
  return latest;
}

void _appendGameRows({
  required List<GamesTourLayoutEntry> entries,
  required Map<String, int> gameItemIndices,
  required String roundId,
  required List<GamesTourModel> games,
  required List<int> globalIndices,
  required bool isGrid,
  String? fixedBottomPlayerName,
  Map<String, bool>? anchorIsWhiteByGameId,
  MatchHeaderModel? matchPlayMatch,
}) {
  assert(games.length == globalIndices.length);
  final matchPlayGameIds = matchPlayMatch == null
      ? null
      : List<String>.unmodifiable([for (final game in games) game.gameId]);
  final step = isGrid ? 2 : 1;
  // Match play puts side A at the bottom of every board, matching the left
  // of the compact card and the top of the match header.
  Side? bottomSide(GamesTourModel game) {
    if (anchorIsWhiteByGameId == null) {
      return _sideForPlayer(game, fixedBottomPlayerName);
    }
    final anchorIsWhite = anchorIsWhiteByGameId[game.gameId];
    if (anchorIsWhite == null) return null;
    return anchorIsWhite ? Side.white : Side.black;
  }

  for (var index = 0; index < games.length; index += step) {
    final secondIndex = index + 1;
    final itemIndex = entries.length;
    final game1 = games[index];
    final game2 =
        isGrid && secondIndex < games.length ? games[secondIndex] : null;
    entries.add(
      GamesTourGameRowEntry(
        roundId: roundId,
        game1: game1,
        globalIndex1: globalIndices[index],
        fixedBottomSide1: bottomSide(game1),
        game2: game2,
        globalIndex2: game2 == null ? null : globalIndices[secondIndex],
        fixedBottomSide2: game2 == null ? null : bottomSide(game2),
        anchorIsWhite1: anchorIsWhiteByGameId?[game1.gameId],
        anchorIsWhite2:
            game2 == null ? null : anchorIsWhiteByGameId?[game2.gameId],
        matchPlayMatch: matchPlayMatch,
        matchPlayGameIds: matchPlayGameIds,
        isLastInSection: index + step >= games.length,
      ),
    );
    gameItemIndices[game1.gameId] = itemIndex;
    if (game2 != null) gameItemIndices[game2.gameId] = itemIndex;
  }
}

bool _isKnockoutRound(bool isKnockoutTournament, GamesAppBarModel round) {
  if (!isKnockoutTournament) return false;
  final id = round.id.toLowerCase();
  return id.startsWith('knockout-stage-') || id.startsWith('knockout-round-');
}

bool _shouldShowGame(GameDisplayMode mode, GamesTourModel game) {
  switch (mode) {
    // Focus-on-live is sort-only; finished boards stay visible. Ordering is
    // applied upstream from each board's current effective status.
    case GameDisplayMode.hideFinishedGames:
      return true;
    case GameDisplayMode.showfinishedGame:
      return game.gameStatus.isFinished;
    case GameDisplayMode.all:
      return true;
  }
}

String? _highestRatedPlayerName(List<GamesTourModel> matchGames) {
  if (matchGames.isEmpty) return null;

  final playersByName = <String, ({String name, int rating, int order})>{};
  var order = 0;

  void addPlayer(PlayerCard player) {
    final key = _normalizePlayerName(player.name);
    if (key.isEmpty) return;

    final current = playersByName[key];
    if (current == null) {
      playersByName[key] = (
        name: player.name,
        rating: player.rating,
        order: order++,
      );
      return;
    }

    if (player.rating > current.rating) {
      playersByName[key] = (
        name: player.name,
        rating: player.rating,
        order: current.order,
      );
    }
  }

  for (final game in matchGames) {
    addPlayer(game.whitePlayer);
    addPlayer(game.blackPlayer);
  }
  if (playersByName.isEmpty) return null;

  final players =
      playersByName.values.toList()..sort((left, right) {
        final rating = right.rating.compareTo(left.rating);
        return rating != 0 ? rating : left.order.compareTo(right.order);
      });
  return players.first.name;
}

Side? _sideForPlayer(GamesTourModel game, String? playerName) {
  final normalized = _normalizePlayerName(playerName);
  if (normalized.isEmpty) return null;
  if (_normalizePlayerName(game.whitePlayer.name) == normalized) {
    return Side.white;
  }
  if (_normalizePlayerName(game.blackPlayer.name) == normalized) {
    return Side.black;
  }
  return null;
}

String _normalizePlayerName(String? name) => (name ?? '').trim().toLowerCase();
