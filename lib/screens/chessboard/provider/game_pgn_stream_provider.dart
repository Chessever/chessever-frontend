import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/repository/supabase/game/live_catch_up.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/utils/owned_stream.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The one look for lost changes that every open stream below shares.
final liveCatchUpProvider = Provider<LiveCatchUp>((ref) {
  final catchUp = LiveCatchUp(
    readMarks: (ids) =>
        ref.read(gameStreamRepositoryProvider).fetchLiveGameMarks(ids),
    readRows: (ids) =>
        ref.read(gameStreamRepositoryProvider).fetchLiveGameRows(ids),
    onFinalRow: (row, status) {
      final corrected = liveFinalRowProvider(row.gameId);
      if (ref.exists(corrected)) {
        ref.read(corrected.notifier).state = (row: row, status: status);
      }
    },
    isCovered: (gameId) =>
        ref.exists(liveRoundRowsProvider) &&
        ref.read(liveRoundRowsProvider).covers(gameId),
    isForeground: () => switch (WidgetsBinding.instance.lifecycleState) {
      null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
      _ => false,
    },
  );
  ref.onDispose(catchUp.dispose);
  return catchUp;
});

/// A finished game's row when the server had more than the result, with the
/// status it corrects. Its cards left the live stream with the result.
final liveFinalRowProvider = StateProvider.autoDispose
    .family<({LiveGameUpdate row, String? status})?, String>(
      (ref, gameId) => null,
    );

/// Comprehensive game updates stream for live data (FEN, PGN, clocks, status).
///
/// Focused board views may use a single-game stream. Multi-game broadcast
/// surfaces must use [gameUpdatesBatchStreamProvider] so they do not exceed
/// Supabase's channel limits.
final gameUpdatesStreamProvider =
    AutoDisposeStreamProvider.family<Map<String, dynamic>?, String>((
      ref,
      gameId,
    ) {
      // Board pages are built and disposed while swiping; see [ownedStream].
      return ownedStream(
        ref,
        ref
            .read(liveCatchUpProvider)
            .follow(
              open: () => ref
                  .read(gameStreamRepositoryProvider)
                  .subscribeToGameUpdates(gameId),
              toRows: (row) => {
                if (row != null)
                  gameId: LiveGameUpdate.fromLegacyMap(gameId, row),
              },
              fromRows: (rows) => rows[gameId]?.toLegacyMap(),
            ),
      );
    });

final liveGameUpdateStreamProvider =
    AutoDisposeStreamProvider.family<LiveGameUpdate?, String>((ref, gameId) {
      return ownedStream(
        ref,
        ref
            .read(liveCatchUpProvider)
            .follow(
              open: () => ref
                  .read(gameStreamRepositoryProvider)
                  .subscribeToLiveGameUpdate(gameId),
              toRows: (row) => {gameId: ?row},
              fromRows: (rows) => rows[gameId],
            ),
      );
    });

@immutable
class LiveGamesBatchKey {
  LiveGamesBatchKey({
    required this.scopeId,
    required Iterable<String> gameIds,
    this.roundId,
    this.tourId,
  }) : gameIds = List.unmodifiable(
         gameIds.where((id) => id.isNotEmpty).toSet().toList()..sort(),
       );

  final String scopeId;
  final List<String> gameIds;
  final String? roundId;
  final String? tourId;

  bool get isScopedFilter =>
      (roundId != null && roundId!.isNotEmpty) ||
      (tourId != null && tourId!.isNotEmpty);

  bool contains(String gameId) {
    return gameIds.contains(gameId) || (isScopedFilter && gameId.isNotEmpty);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LiveGamesBatchKey) return false;
    if (other.scopeId != scopeId ||
        other.roundId != roundId ||
        other.tourId != tourId ||
        other.gameIds.length != gameIds.length) {
      return false;
    }
    for (var i = 0; i < gameIds.length; i++) {
      if (gameIds[i] != other.gameIds[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(scopeId, roundId, tourId, Object.hashAll(gameIds));
}

final gameUpdatesBatchStreamProvider =
    AutoDisposeStreamProvider.family<
      Map<String, LiveGameUpdate>,
      LiveGamesBatchKey
    >((ref, key) {
      final repository = ref.read(gameStreamRepositoryProvider);
      final roundId = key.roundId?.trim();
      final tourId = key.tourId?.trim();
      Stream<LiveRows> open() {
        if (roundId != null && roundId.isNotEmpty) {
          return repository.subscribeToLiveGameUpdatesForRound(roundId);
        }
        if (tourId != null && tourId.isNotEmpty) {
          return repository.subscribeToLiveGameUpdatesForTour(tourId);
        }
        return repository.subscribeToLiveGameUpdatesBatch(key.gameIds);
      }

      // Cards scroll out before a slow initial snapshot; see [ownedStream].
      return ownedStream(
        ref,
        // Nothing to follow: that stream ends at once and stays closed.
        key.gameIds.isEmpty && !key.isScopedFilter
            ? open()
            : ref
                  .read(liveCatchUpProvider)
                  .follow(
                    open: open,
                    toRows: (rows) => rows,
                    fromRows: (rows) => rows,
                    onlyCards: true,
                  ),
      );
    });
