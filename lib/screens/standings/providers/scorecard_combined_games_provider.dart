import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/repository/supabase/tour/tour_repository.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_round_sections.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A direct Home player tap bypasses board navigation and must resolve the
/// saved Combined selection from the tapped game's event, not the last route.
final homeScorecardCombinedCategoriesProvider = FutureProvider.autoDispose
    .family<CombinedCategories, String>((ref, tourId) async {
      final events = ref.watch(groupBroadcastRepositoryProvider);
      final tours = ref.watch(tourRepositoryProvider);
      final prefs = ref.watch(combinedCategoryPrefsProvider.notifier);
      final mapping = await events.getTourToGroupBroadcastMapping([tourId]);
      final groupId = mapping[tourId];
      if (groupId == null) return CombinedCategories.none;
      await prefs.ensureLoaded(groupId);
      if (!prefs.isSelected(groupId)) return CombinedCategories.none;
      final eventTours = await tours.getTourByGroupId(groupId);
      final categories = CombinedCategories.fromTours([
        for (final tour in eventTours)
          TourModel(tour: tour, roundStatus: RoundStatus.ongoing),
      ]);
      return categories.canCombine ? categories : CombinedCategories.none;
    });

typedef CombinedScorecardGames = ({
  List<GamesTourModel> games,
  Map<String, String> stageLabels,
  Map<String, String> roundNames,
  bool complete,
  bool loading,
});

extension CombinedScorecardPresentation on CombinedScorecardGames {
  List<GamesTourModel> gamesForDisplay({required bool fromHome}) =>
      fromHome && loading ? const [] : games;
}

/// Uses complete, unfiltered catalogs, not search results or preview boards.
final combinedScorecardGamesProvider = Provider.autoDispose
    .family<CombinedScorecardGames, CombinedCategories>((ref, categories) {
      final gamesByTour = <String, List<GamesTourModel>>{};
      var complete = true;
      var pending = false;
      for (final category in categories.items) {
        final id = category.tourId;
        final full = ref.watch(
          completeGamesTourProvider(
            id,
          ).select((a) => (hasValue: a.hasValue, hasError: a.hasError)),
        );
        final models = ref.watch(combinedTourGamesProvider(id));
        final value = models.valueOrNull;
        if (!full.hasValue || value == null) {
          complete = false;
          pending |= !full.hasError && !models.hasError;
          continue;
        }
        gamesByTour[id] = value;
      }
      final rounds = ref.watch(
        combinedRoundsProvider(combinedRoundsKey(categories.tourIds)),
      );
      return assembleCombinedScorecardGames(
        categories: categories,
        gamesByTour: gamesByTour,
        roundsByTour: rounds.valueOrNull ?? const {},
        complete: complete && rounds.hasValue,
        loading: pending || (!rounds.hasValue && rounds.isLoading),
      );
    });

/// Stable player identity key for player-scoped scorecard game selectors.
@immutable
class ScoreCardPlayerKey {
  const ScoreCardPlayerKey({required this.name, this.fideId});

  final String name;
  final int? fideId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScoreCardPlayerKey &&
          other.fideId == fideId &&
          other.name == name;

  @override
  int get hashCode => Object.hash(fideId, name);
}

/// Player-scoped slice of tournament games whose equality is driven by a
/// lightweight structural signature of ONLY this player's games (ignoring
/// clock ticks and unrelated boards in the tournament).
@immutable
class ScoreCardPlayerGamesSlice {
  const ScoreCardPlayerGamesSlice({
    required this.games,
    required this.visiblePools,
    required this.signature,
    this.stageLabels = const {},
    this.roundNames = const {},
    this.complete = true,
    this.isLoading = false,
    this.hasData = true,
  });

  final List<GamesTourModel> games;
  final Set<String> visiblePools;
  final String signature;
  final Map<String, String> stageLabels;
  final Map<String, String> roundNames;
  final bool complete;
  final bool isLoading;
  final bool hasData;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScoreCardPlayerGamesSlice &&
          other.signature == signature &&
          other.complete == complete &&
          other.isLoading == isLoading &&
          other.hasData == hasData;

  @override
  int get hashCode => Object.hash(signature, complete, isLoading, hasData);
}

class _ScoreCardHash {
  int _h1 = 0x811c9dc5;
  int _h2 = 0x01000193;

  void addInt(int value) {
    final v = value & 0xffffffff;
    _h1 = ((_h1 ^ v) * 0x01000193) & 0xffffffff;
    _h2 = (((_h2 << 5) + _h2 + v) ^ (_h2 >> 13)) & 0xffffffff;
  }

  void addNullableInt(int? value) {
    if (value == null) {
      addInt(0x7fffffff);
      return;
    }
    addInt(1);
    addInt(value);
  }

  void addNullableNum(num? value) {
    if (value == null) {
      addInt(0x7ffffffe);
      return;
    }
    addInt(2);
    addInt(value.hashCode);
  }

  void addBool(bool value) => addInt(value ? 1 : 0);

  void addString(String? value) {
    if (value == null) {
      addInt(0x7ffffffd);
      return;
    }
    final len = value.length;
    addInt(len);
    for (var i = 0; i < len; i++) {
      addInt(value.codeUnitAt(i));
    }
  }

  String finish(int count) =>
      '$count:${_h1.toRadixString(16)}:${_h2.toRadixString(16)}';
}

void _hashPlayerCard(_ScoreCardHash hash, PlayerCard card) {
  hash
    ..addString(card.name)
    ..addString(card.title)
    ..addInt(card.rating)
    ..addNullableInt(card.fideId)
    ..addString(card.countryCode)
    ..addString(card.team)
    ..addNullableNum(card.customPoints);
}

/// Lightweight signature over a player's scorecard games, deliberately
/// excluding live clock ticks and unrelated boards.
String scoreCardGamesSignature(
  List<GamesTourModel> games, {
  Set<String> visiblePools = const {},
  Map<String, String> stageLabels = const {},
  bool complete = true,
  bool isLoading = false,
  bool hasData = true,
}) {
  final hash = _ScoreCardHash()
    ..addBool(complete)
    ..addBool(isLoading)
    ..addBool(hasData);
  for (final pool in visiblePools.toList()..sort()) {
    hash.addString(pool);
  }
  hash.addInt(stageLabels.length);
  for (final entry in stageLabels.entries) {
    hash
      ..addString(entry.key)
      ..addString(entry.value);
  }
  for (final game in games) {
    hash
      ..addInt(0x1f)
      ..addString(game.gameId)
      ..addString(game.roundId)
      ..addString(game.roundSlug)
      ..addString(game.tourId)
      ..addString(game.tourSlug)
      ..addInt(game.gameStatus.index)
      ..addBool(game.hasStarted)
      ..addBool(game.isDoubleForfeit)
      ..addNullableInt(game.boardNr)
      ..addString(game.fen)
      ..addString(game.lastMove)
      ..addString(game.timeControl)
      ..addString(game.timeControlText)
      ..addString(game.fideTimeControl)
      ..addString(game.sectionName);
    _hashPlayerCard(hash, game.whitePlayer);
    _hashPlayerCard(hash, game.blackPlayer);
  }
  return hash.finish(games.length);
}

typedef _SamePlayerFn =
    bool Function(String? name1, String? name2, {int? fideId1, int? fideId2});

ScoreCardPlayerGamesSlice _buildPlayerGamesSlice({
  required List<GamesTourModel> allGames,
  required ScoreCardPlayerKey player,
  required _SamePlayerFn isSamePlayer,
  Map<String, String> stageLabels = const {},
  Map<String, String> roundNames = const {},
  bool complete = true,
  bool isLoading = false,
  bool hasData = true,
}) {
  final playerGames = <GamesTourModel>[];
  final playerTourIds = <String>{};
  for (final game in allGames) {
    final matches =
        isSamePlayer(
          game.whitePlayer.name,
          player.name,
          fideId1: game.whitePlayer.fideId,
          fideId2: player.fideId,
        ) ||
        isSamePlayer(
          game.blackPlayer.name,
          player.name,
          fideId1: game.blackPlayer.fideId,
          fideId2: player.fideId,
        );
    if (matches) {
      playerGames.add(game);
      playerTourIds.add(game.tourId);
    }
  }
  final visiblePools = <String>{};
  if (playerTourIds.isNotEmpty) {
    for (final game in allGames) {
      if (!playerTourIds.contains(game.tourId)) continue;
      final pool = scorecardFormatForGame(
        game,
        roundName: roundNames[game.roundId],
        stageName:
            stageLabels[game.tourId] ??
            (game.tourSlug?.toLowerCase().contains('tiebreak') == true
                ? game.tourSlug
                : null),
      );
      if (pool != null) {
        visiblePools.add(pool);
        if (visiblePools.length >= scorecardRatingPools.length) break;
      }
    }
  }
  final signature = scoreCardGamesSignature(
    playerGames,
    visiblePools: visiblePools,
    stageLabels: stageLabels,
    complete: complete,
    isLoading: isLoading,
    hasData: hasData,
  );
  return ScoreCardPlayerGamesSlice(
    games: playerGames,
    visiblePools: visiblePools,
    signature: signature,
    stageLabels: stageLabels,
    roundNames: roundNames,
    complete: complete,
    isLoading: isLoading,
    hasData: hasData,
  );
}

/// Player-scoped view of [combinedScorecardGamesProvider]: ignores moves on
/// other boards and live clock ticks.
final scoreCardCombinedPlayerSliceProvider = Provider.autoDispose
    .family<
      ScoreCardPlayerGamesSlice,
      ({
        CombinedCategories categories,
        ScoreCardPlayerKey player,
        bool fromHome,
      })
    >((ref, args) {
      final playerUtils = ref.read(playerUtilsProvider);
      return ref.watch(
        combinedScorecardGamesProvider(args.categories).select((combined) {
          final display = combined.gamesForDisplay(fromHome: args.fromHome);
          return _buildPlayerGamesSlice(
            allGames: display,
            player: args.player,
            isSamePlayer: playerUtils.isSamePlayerWithFideId,
            stageLabels: combined.stageLabels,
            roundNames: combined.roundNames,
            complete: combined.complete,
            isLoading: combined.loading && display.isEmpty,
            hasData: display.isNotEmpty,
          );
        }),
      );
    });

/// Player-scoped view of the open broadcast tournament's merged games:
/// watches narrow loading flags and filters [mergedTournamentGamesProvider]
/// down to this player's games so unrelated board moves and clock ticks never
/// rebuild `_ScoreCardPage`.
final scoreCardMergedPlayerSliceProvider = Provider.autoDispose
    .family<ScoreCardPlayerGamesSlice, ScoreCardPlayerKey>((ref, player) {
      final playerUtils = ref.read(playerUtilsProvider);
      final screenState = ref.watch(
        gamesTourScreenProvider.select(
          (a) => (isLoading: a.isLoading, hasError: a.hasError),
        ),
      );
      final selectedTourId = ref.watch(
        tourDetailScreenProvider.select(
          (s) => s.valueOrNull?.aboutTourModel.id,
        ),
      );
      final tourLoading =
          selectedTourId != null &&
          ref.watch(
            completeGamesTourProvider(
              selectedTourId,
            ).select((s) => s.isLoading),
          );
      if (screenState.isLoading) {
        return const ScoreCardPlayerGamesSlice(
          games: [],
          visiblePools: {},
          signature: 'loading',
          isLoading: true,
          hasData: false,
        );
      }
      if (screenState.hasError) {
        return const ScoreCardPlayerGamesSlice(
          games: [],
          visiblePools: {},
          signature: 'error',
          isLoading: false,
          hasData: false,
        );
      }
      return ref.watch(
        mergedTournamentGamesProvider.select(
          (merged) => _buildPlayerGamesSlice(
            allGames: merged,
            player: player,
            isSamePlayer: playerUtils.isSamePlayerWithFideId,
            isLoading: tourLoading,
            hasData: merged.isNotEmpty,
          ),
        ),
      );
    });

/// Player-scoped view of [categoryGamesProvider] for non-selected Combined
/// categories.
final scoreCardCategoryPlayerSliceProvider = Provider.autoDispose
    .family<
      ScoreCardPlayerGamesSlice,
      ({String tourId, ScoreCardPlayerKey player})
    >((ref, args) {
      final playerUtils = ref.read(playerUtilsProvider);
      return ref.watch(
        categoryGamesProvider(args.tourId).select((async) {
          final games = async.valueOrNull;
          if (games == null) {
            return ScoreCardPlayerGamesSlice(
              games: const [],
              visiblePools: const {},
              signature: async.isLoading ? 'loading' : 'error',
              isLoading: async.isLoading,
              hasData: false,
            );
          }
          return _buildPlayerGamesSlice(
            allGames: games,
            player: args.player,
            isSamePlayer: playerUtils.isSamePlayerWithFideId,
            isLoading: false,
            hasData: games.isNotEmpty,
          );
        }),
      );
    });

bool _rawGameMatchesPlayer(
  Games game,
  ScoreCardPlayerKey player,
  _SamePlayerFn isSamePlayer,
) {
  final players = game.players;
  if (players == null || players.length < 2) return false;
  for (var i = 0; i < 2; i++) {
    final p = players[i];
    if (isSamePlayer(
      p.name,
      player.name,
      fideId1: p.fideId,
      fideId2: player.fideId,
    )) {
      return true;
    }
  }
  return false;
}

/// Player-scoped view of [completeGamesTourProvider] for non-broadcast event
/// opens (Home, Countryman, deep link). Filters raw [Games] to the player
/// before converting to [GamesTourModel], avoiding converting hundreds of
/// unrelated boards on live ticks.
final scoreCardTourPlayerSliceProvider = Provider.autoDispose
    .family<
      ScoreCardPlayerGamesSlice,
      ({String tourId, ScoreCardPlayerKey player})
    >((ref, args) {
      final playerUtils = ref.read(playerUtilsProvider);
      return ref.watch(
        completeGamesTourProvider(args.tourId).select((async) {
          final rawGames = async.valueOrNull;
          if (rawGames == null) {
            return ScoreCardPlayerGamesSlice(
              games: const [],
              visiblePools: const {},
              signature: async.isLoading ? 'loading' : 'error',
              complete: false,
              isLoading: async.isLoading,
              hasData: false,
            );
          }
          final playerGames = <GamesTourModel>[];
          final playerTourIds = <String>{};
          for (final raw in rawGames) {
            if (!_rawGameMatchesPlayer(
              raw,
              args.player,
              playerUtils.isSamePlayerWithFideId,
            )) {
              continue;
            }
            try {
              final model = GamesTourModel.fromGame(raw);
              playerGames.add(model);
              playerTourIds.add(model.tourId);
            } catch (_) {
              // Skip malformed rows to keep scorecard resilient.
            }
          }
          final visiblePools = <String>{};
          if (playerTourIds.isNotEmpty) {
            final seenPoolKeys = <Object>{};
            for (final raw in rawGames) {
              if (!playerTourIds.contains(raw.tourId)) continue;
              final key = (
                raw.roundSlug,
                raw.tourSlug,
                raw.fideTimeControl,
                raw.timeControlText,
                raw.timeControl,
                raw.sectionName,
                raw.pgn?.contains('[TimeControl ') == true ? raw.id : null,
              );
              if (!seenPoolKeys.add(key)) continue;
              try {
                final model = GamesTourModel.fromGameIndex(raw);
                final pool = scorecardFormatForGame(
                  model,
                  stageName:
                      model.tourSlug?.toLowerCase().contains('tiebreak') == true
                      ? model.tourSlug
                      : null,
                );
                if (pool != null) {
                  visiblePools.add(pool);
                  if (visiblePools.length >= scorecardRatingPools.length) {
                    break;
                  }
                }
              } catch (_) {}
            }
          }
          final signature = scoreCardGamesSignature(
            playerGames,
            visiblePools: visiblePools,
            complete: true,
            isLoading: false,
            hasData: rawGames.isNotEmpty,
          );
          return ScoreCardPlayerGamesSlice(
            games: playerGames,
            visiblePools: visiblePools,
            signature: signature,
            complete: true,
            isLoading: false,
            hasData: rawGames.isNotEmpty,
          );
        }),
      );
    });

CombinedScorecardGames assembleCombinedScorecardGames({
  required CombinedCategories categories,
  required Map<String, List<GamesTourModel>> gamesByTour,
  required Map<String, List<Round>> roundsByTour,
  required bool complete,
  required bool loading,
}) {
  final mirrors = findMirrorTourIds(
    tourIds: categories.tourIds,
    gamesByTourId: gamesByTour,
    roundsByTourId: roundsByTour,
  );
  final stages = [
    for (final item in categories.items)
      if (!mirrors.contains(item.tourId)) item,
  ];
  final latestPlayedByStage = <String, DateTime>{};
  final originalOrder = <String, int>{};
  for (final (index, stage) in stages.indexed) {
    final id = stage.tourId;
    originalOrder[id] = index;
    final startsByRound = {
      for (final round in roundsByTour[id] ?? const <Round>[])
        round.id: round.startsAt,
    };
    for (final game in gamesByTour[id] ?? const <GamesTourModel>[]) {
      if (!game.hasStarted && !game.gameStatus.isFinished) continue;
      final date = startsByRound[game.roundId] ?? game.bucketDate;
      final latest = latestPlayedByStage[id];
      if (date != null && (latest == null || date.isAfter(latest))) {
        latestPlayedByStage[id] = date;
      }
    }
  }
  // Picker order is not chronological. Upcoming pairings must not move an
  // older stage ahead of a more recently played one.
  stages.sort((a, b) {
    final left = latestPlayedByStage[a.tourId];
    final right = latestPlayedByStage[b.tourId];
    if (left == null && right != null) return 1;
    if (left != null && right == null) return -1;
    if (left != null && right != null) {
      final byDate = right.compareTo(left);
      if (byDate != 0) return byDate;
    }
    return originalOrder[a.tourId]!.compareTo(originalOrder[b.tourId]!);
  });
  final labels = {for (final stage in stages) stage.tourId: stage.label};
  return (
    games: [for (final id in labels.keys) ...?gamesByTour[id]],
    stageLabels: labels,
    roundNames: {
      for (final id in labels.keys)
        for (final round in roundsByTour[id] ?? const <Round>[])
          round.id: round.name,
    },
    complete: complete,
    loading: loading,
  );
}

/// Combined scores must never take a stage's weighted standings total.
bool useScorecardSourceScore({
  required bool combined,
  required int sourcePlayed,
  required int finishedGames,
  required double? sourceScore,
}) => !combined && sourcePlayed >= finishedGames && sourceScore != null;
