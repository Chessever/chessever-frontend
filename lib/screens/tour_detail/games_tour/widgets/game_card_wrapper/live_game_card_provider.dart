import 'dart:async';
import 'package:chessever2/providers/event_video_provider.dart';

import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever2/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/tour_game_snapshot_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever2/utils/time_control_bonus.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Stores the base game model for each game, keyed by gameId.
/// Auto-disposes once no visible card/provider is observing the game.
final baseGameProvider = StateProvider.autoDispose
    .family<GamesTourModel?, String>((ref, gameId) => null);

/// Full positions for visible archived Gamebase boards.
///
/// `/api/event` intentionally returns lightweight game summaries without FEN
/// or moves. Reuse the existing per-game fetch only while a board card is
/// visible instead of downloading every game in a large event up front.
final hydratedGamebaseCardProvider = FutureProvider.autoDispose.family<
  GamesTourModel,
  GamesTourModel
>((ref, game) async {
  if (!shouldHydrateGamebaseCard(game)) return game;

  final fullGame = await ref.watch(gameWithPgnByIdProvider(game.gameId).future);
  final fullPgn =
      fullGame == null
          ? null
          : selectGamebaseBoardPgn(rawPgn: fullGame.pgn, data: fullGame.data);
  return hydrateGamebaseCardPosition(game, fullPgn);
});

/// Provider that combines the base game model with real-time updates from the stream.
/// This is used by game cards to show live updates without entering the game screen.
///
/// Keyed by gameId only (not baseGame) so that polling-triggered rebuilds of the
/// parent widget don't recreate the provider and disrupt the Supabase stream.
///
/// Multi-game surfaces should pass a shared game-id batch key for the
/// currently rendered context. Focused board views keep their single-game
/// stream; cards without an explicit/context key do not open hidden round-wide
/// subscriptions.
final liveGameCardProvider =
    AutoDisposeProvider.family<GamesTourModel?, String>((ref, gameId) {
      return _watchMergedLiveGame(
        ref: ref,
        params: LiveGameWatchParams(gameId: gameId),
        mode: _LiveGameMergeMode.full,
      );
    });

@immutable
class LiveGameWatchParams {
  const LiveGameWatchParams({
    required this.gameId,
    this.batchKey,
    this.streamEnabled = true,
  });

  final String gameId;
  final LiveGamesBatchKey? batchKey;
  final bool streamEnabled;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LiveGameWatchParams &&
            other.gameId == gameId &&
            other.batchKey == batchKey &&
            other.streamEnabled == streamEnabled;
  }

  @override
  int get hashCode => Object.hash(gameId, batchKey, streamEnabled);
}

final scopedLiveGameCardProvider =
    AutoDisposeProvider.family<GamesTourModel?, LiveGameWatchParams>((
      ref,
      params,
    ) {
      return _watchMergedLiveGame(
        ref: ref,
        params: params,
        mode: _LiveGameMergeMode.full,
      );
    });

final liveGamePositionProvider =
    AutoDisposeProvider.family<GamesTourModel?, LiveGameWatchParams>((
      ref,
      params,
    ) {
      return _watchMergedLiveGame(
        ref: ref,
        params: params,
        mode: _LiveGameMergeMode.position,
      );
    });

final liveGameClockProvider =
    AutoDisposeProvider.family<GamesTourModel?, LiveGameWatchParams>((
      ref,
      params,
    ) {
      return _watchMergedLiveGame(
        ref: ref,
        params: params,
        mode: _LiveGameMergeMode.clock,
      );
    });

enum _LiveGameMergeMode { full, position, clock }

const int kLiveContextBatchSize = 25;

LiveGamesBatchKey? liveContextBatchKeyForGame({
  required GamesTourModel game,
  required List<GamesTourModel> contextGames,
  required String scopePrefix,
  int batchSize = kLiveContextBatchSize,
}) {
  if (!shouldSubscribeToLiveGame(game)) return null;
  return liveBatchKeysForGames(
    games: contextGames,
    scopePrefix: scopePrefix,
    batchSize: batchSize,
  )[game.gameId];
}

Map<String, LiveGamesBatchKey> liveBatchKeysForGames({
  required Iterable<GamesTourModel> games,
  required String scopePrefix,
  int batchSize = kLiveContextBatchSize,
}) {
  final result = <String, LiveGamesBatchKey>{};
  if (batchSize <= 0) return result;

  final liveGames = games
      .where(shouldSubscribeToLiveGame)
      .toList(growable: false);
  for (
    var chunkIndex = 0;
    chunkIndex * batchSize < liveGames.length;
    chunkIndex++
  ) {
    final start = chunkIndex * batchSize;
    final rawEnd = start + batchSize;
    final end = rawEnd > liveGames.length ? liveGames.length : rawEnd;
    final chunkGames = liveGames.sublist(start, end);
    if (chunkGames.isEmpty) continue;

    final key = LiveGamesBatchKey(
      scopeId:
          '$scopePrefix:$chunkIndex:${chunkGames.first.gameId}:${chunkGames.last.gameId}',
      gameIds: chunkGames.map((candidate) => candidate.gameId),
    );
    for (final game in chunkGames) {
      result[game.gameId] = key;
    }
  }
  return result;
}

GamesTourModel? _watchMergedLiveGame({
  required Ref ref,
  required LiveGameWatchParams params,
  required _LiveGameMergeMode mode,
}) {
  final baseGame = _watchBaseGame(ref, params.gameId, mode);
  if (baseGame == null) return null;
  final update =
      _watchLiveUpdate(ref, _resolveLiveWatchParams(baseGame, params), mode) ??
      _watchCorrectedResult(ref, baseGame);
  if (update == null) return baseGame;

  final mergedGame = _mergeLiveUpdate(
    baseGame: baseGame,
    update: update,
    mode: mode,
  );
  if (_hasLiveFieldChanges(baseGame, mergedGame)) {
    _storeLatestBaseGame(ref, mergedGame, mode);
  }
  return mergedGame;
}

/// A move the feed lost around the result, found shortly after it. A status
/// that is neither the one it corrects nor its own came later and wins.
LiveGameUpdate? _watchCorrectedResult(Ref ref, GamesTourModel game) {
  if (game.source != GameSource.supabase || !game.gameStatus.isFinished) {
    return null;
  }
  final found = ref.watch(liveFinalRowProvider(game.gameId));
  if (found == null) return null;
  final (:row, :status) = found;
  final isLatest = [row.status, status].any(
    (text) => _parseGameStatus(text, GameStatus.unknown) == game.gameStatus,
  );
  final moved = DateTime.tryParse(row.lastMoveTime ?? '');
  final known = game.lastMoveTime;
  final isOlder = known != null && (moved == null || moved.isBefore(known));
  return isLatest && !isOlder ? row : null;
}

GamesTourModel? _watchBaseGame(
  Ref ref,
  String gameId,
  _LiveGameMergeMode mode,
) {
  return ref
      .watch(
        baseGameProvider(
          gameId,
        ).select((game) => _ProjectedBaseGame.forMode(game, mode)),
      )
      .game;
}

LiveGameUpdate? _watchLiveUpdate(
  Ref ref,
  LiveGameWatchParams params,
  _LiveGameMergeMode mode,
) {
  if (!params.streamEnabled || !ref.watch(shouldStreamProvider)) {
    return null;
  }

  final batchKey = params.batchKey;
  if (batchKey != null) {
    if (!batchKey.contains(params.gameId)) return null;
    final projectedUpdateAsync = ref.watch(
      gameUpdatesBatchStreamProvider(batchKey).select((async) {
        return async.whenData(
          (updates) =>
              _ProjectedLiveGameUpdate.forMode(updates[params.gameId], mode),
        );
      }),
    );
    return projectedUpdateAsync.valueOrNull?.update;
  }
  return null;
}

@immutable
class _ProjectedBaseGame {
  const _ProjectedBaseGame._({required this.game, required this.fields});

  factory _ProjectedBaseGame.forMode(
    GamesTourModel? game,
    _LiveGameMergeMode mode,
  ) {
    if (game == null) {
      return const _ProjectedBaseGame._(game: null, fields: <Object?>[null]);
    }

    return _ProjectedBaseGame._(
      game: game,
      fields: switch (mode) {
        _LiveGameMergeMode.position => <Object?>[
          game.gameId,
          game.pgn,
          game.fen,
          game.lastMove,
          game.lastMoveTime,
          game.gameStatus,
        ],
        _LiveGameMergeMode.clock => <Object?>[
          game.gameId,
          // Clock countdown depends on the side-to-move and move timestamp.
          game.pgn,
          game.fen,
          game.lastMove,
          game.lastMoveTime,
          game.whiteClockCentiseconds,
          game.blackClockCentiseconds,
          game.whiteClockSeconds,
          game.blackClockSeconds,
          game.gameStatus,
        ],
        _LiveGameMergeMode.full => <Object?>[game],
      },
    );
  }

  final GamesTourModel? game;
  final List<Object?> fields;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _ProjectedBaseGame) return false;
    return _fieldsEqual(fields, other.fields);
  }

  @override
  int get hashCode => Object.hashAll(fields);
}

@immutable
class _ProjectedLiveGameUpdate {
  const _ProjectedLiveGameUpdate._({
    required this.update,
    required this.fields,
  });

  factory _ProjectedLiveGameUpdate.forMode(
    LiveGameUpdate? update,
    _LiveGameMergeMode mode,
  ) {
    if (update == null) {
      return const _ProjectedLiveGameUpdate._(
        update: null,
        fields: <Object?>[null],
      );
    }

    return _ProjectedLiveGameUpdate._(
      update: update,
      fields: switch (mode) {
        _LiveGameMergeMode.position => <Object?>[
          update.gameId,
          update.pgn,
          update.fen,
          update.lastMove,
          update.lastMoveTime,
          update.status,
        ],
        _LiveGameMergeMode.clock => <Object?>[
          update.gameId,
          update.pgn,
          update.fen,
          update.lastMove,
          update.lastMoveTime,
          update.lastClockWhite,
          update.lastClockBlack,
          update.status,
        ],
        _LiveGameMergeMode.full => <Object?>[update],
      },
    );
  }

  final LiveGameUpdate? update;
  final List<Object?> fields;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _ProjectedLiveGameUpdate) return false;
    return _fieldsEqual(fields, other.fields);
  }

  @override
  int get hashCode => Object.hashAll(fields);
}

bool _fieldsEqual(List<Object?> a, List<Object?> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool shouldSubscribeToLiveGame(GamesTourModel game) {
  return game.source == GameSource.supabase &&
      game.gameId.isNotEmpty &&
      !game.gameStatus.isFinished;
}

@visibleForTesting
bool shouldHydrateGamebaseCard(GamesTourModel game) {
  if (game.source != GameSource.gamebase ||
      game.gameId.isEmpty ||
      !game.gameStatus.isFinished) {
    return false;
  }

  if (resolveFinalPositionFromPgn(game.pgn) != null) return false;

  final fen = game.fen?.trim();
  if (!isValidGameFen(fen)) return true;
  final board = fen!.split(RegExp(r'\s+')).first;
  return board == 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR';
}

/// Uses the supplied full PGN for both the board and the card preview.
GamesTourModel hydrateGamebaseCardPosition(
  GamesTourModel game,
  String? fullPgn,
) {
  final pgn = fullPgn?.trim();
  final position = resolveFinalPositionFromPgn(pgn);
  if (pgn == null || pgn.isEmpty || position == null) return game;

  return game.copyWith(
    pgn: pgn,
    fen: position.fen,
    lastMove: position.lastMoveUci,
  );
}

GamesTourModel _mergeLiveUpdate({
  required GamesTourModel baseGame,
  required LiveGameUpdate update,
  required _LiveGameMergeMode mode,
}) {
  final includePosition =
      mode == _LiveGameMergeMode.full ||
      mode == _LiveGameMergeMode.position ||
      mode == _LiveGameMergeMode.clock;
  final includeClock =
      mode == _LiveGameMergeMode.full || mode == _LiveGameMergeMode.clock;

  final mergedPgn = includePosition ? update.pgn ?? baseGame.pgn : baseGame.pgn;
  final mergedLastMove =
      includePosition
          ? update.lastMove ?? baseGame.lastMove
          : baseGame.lastMove;
  final mergedStatus =
      includePosition || mode == _LiveGameMergeMode.clock
          ? _parseGameStatus(update.status, baseGame.gameStatus)
          : baseGame.gameStatus;
  final mergedFen =
      includePosition
          ? resolveFreshestGameFen(
            fen: update.fen ?? baseGame.fen,
            pgn: mergedPgn,
            lastMove: mergedLastMove,
          )
          : baseGame.fen;

  var normalizedWhiteClock =
      includeClock
          ? GamesTourModel.normalizeClockSeconds(
            clockSeconds: update.lastClockWhite?.round(),
            clockCentiseconds: baseGame.whiteClockCentiseconds,
          )
          : baseGame.whiteClockSeconds;
  var normalizedBlackClock =
      includeClock
          ? GamesTourModel.normalizeClockSeconds(
            clockSeconds: update.lastClockBlack?.round(),
            clockCentiseconds: baseGame.blackClockCentiseconds,
          )
          : baseGame.blackClockSeconds;

  // Trello #1005: a streamed clock snapshot is the raw relay reading, so it is
  // still missing the move-40 block of time until the source credits it. Apply
  // the same correction the initial model build does, against the merged PGN so
  // the "already credited" check sees the freshest movetext.
  if (includeClock) {
    final period = baseGame.secondaryTimePeriod;
    if (period != null) {
      final corrected = applySecondaryBonusToLiveClocks(
        pgn: mergedPgn,
        whiteSeconds: normalizedWhiteClock,
        blackSeconds: normalizedBlackClock,
        period: period,
      );
      normalizedWhiteClock = corrected.white;
      normalizedBlackClock = corrected.black;
    }
  }

  return baseGame.copyWith(
    pgn: mergedPgn,
    fen: mergedFen ?? baseGame.fen,
    lastMove: mergedLastMove,
    lastMoveTime:
        includePosition && update.lastMoveTime != null
            ? DateTime.tryParse(update.lastMoveTime!)
            : baseGame.lastMoveTime,
    whiteClockSeconds: normalizedWhiteClock ?? baseGame.whiteClockSeconds,
    blackClockSeconds: normalizedBlackClock ?? baseGame.blackClockSeconds,
    gameStatus: mergedStatus,
  );
}

GameStatus _parseGameStatus(String? status, GameStatus fallback) {
  switch (status) {
    case '1-0':
      return GameStatus.whiteWins;
    case '0-1':
      return GameStatus.blackWins;
    case '1/2-1/2':
    case '½-½':
      return GameStatus.draw;
    case '*':
      return GameStatus.ongoing;
    default:
      return fallback;
  }
}

/// Helper that sets the base game and watches the live provider in one call.
/// Returns the live game data, falling back to the base game if not yet available.
GamesTourModel watchLiveGame(
  WidgetRef ref,
  GamesTourModel game, {
  LiveGamesBatchKey? batchKey,
  bool streamEnabled = true,
}) {
  if (!TickerMode.valuesOf(ref.context).enabled) return game;
  _preloadVideo(ref, game);
  game = watchHydratedTourCard(ref, game);
  final current = ref.read(baseGameProvider(game.gameId));
  if (_shouldUseIncomingGame(current, game, allowEqualFreshnessUpdate: false)) {
    Future.microtask(() {
      if (!ref.context.mounted) return;
      try {
        ref.read(baseGameProvider(game.gameId).notifier).state = game;
      } on StateError {
        // The card can be disposed while navigation is in flight.
      }
    });
  }
  final params = _liveWatchParamsForGame(
    game: game,
    batchKey: batchKey,
    streamEnabled: streamEnabled,
  );
  return ref.watch(scopedLiveGameCardProvider(params)) ?? game;
}

/// What the database has for the card of [live] by now, for display only.
///
/// [live] stays what a tap opens, what is shared, and all that ever reaches
/// [baseGameProvider]: the row has no moves. The card's widgets take the row
/// beside the game and draw [withLiveRoundRow].
LiveRoundRow? watchLiveRoundRow(
  WidgetRef ref,
  GamesTourModel live, {
  required LiveGamesBatchKey? batchKey,
  bool streamEnabled = true,
}) {
  if (!streamEnabled ||
      live.source != GameSource.supabase ||
      live.gameId.isEmpty ||
      !_roundIdPattern.hasMatch(live.roundId) ||
      !TickerMode.valuesOf(ref.context).enabled ||
      !ref.watch(shouldStreamProvider)) {
    return null;
  }
  final game = (roundId: live.roundId, gameId: live.gameId);
  if (shouldSubscribeToLiveGame(live)) {
    if (!(batchKey?.contains(live.gameId) ?? false)) return null;
    return ref.watch(liveRoundRowProvider(game));
  }
  // A result can reach the card before its last moves. The card then keeps
  // the row it had; a round nobody watched live is never asked for.
  if (!ref.exists(liveRoundRowsProvider)) return null;
  final rows = ref.read(liveRoundRowsProvider);
  if (rows.rowOf(game.roundId, game.gameId) == null) return null;
  final row = ref.watch(liveRoundRowProvider(game));
  if (row == null || rows.covers(game.gameId)) return row;
  // Nobody asks about a round that is over: a result corrected since stands.
  final isAhead = (plyFromFen(row.row.fen) ?? 0) > (_knownPly(live) ?? 0);
  return isAhead ? row : null;
}

final RegExp _roundIdPattern = RegExp(r'^[\w-]{1,64}$');

/// [live] as its card draws it. See [watchLiveRoundRow].
GamesTourModel withLiveRoundRow(GamesTourModel live, LiveRoundRow? row) =>
    row == null ? live : mergeLiveRoundRow(live, row);

/// The newer of the two: more moves, a later move, or the result. Only a
/// position the database had and withdrew gives way to an earlier one.
@visibleForTesting
GamesTourModel mergeLiveRoundRow(GamesTourModel live, LiveRoundRow roundRow) {
  final row = roundRow.row;
  final fen = row.fen;
  if (!isValidGameFen(fen)) return live;
  final parsed = GameStatus.fromString(row.status);
  final status = parsed == GameStatus.unknown ? live.gameStatus : parsed;
  final movedAt = DateTime.tryParse(row.lastMoveTime ?? '');
  final shownFen = resolveFreshestGameFen(
    fen: live.fen,
    pgn: live.pgn,
    lastMove: live.lastMove,
  );
  final shownPly = _knownPly(live) ?? 0;
  final ply = plyFromFen(fen) ?? 0;
  final samePosition =
      shownFen != null && _fenPositionKey(shownFen) == _fenPositionKey(fen!);

  final withdrawn =
      shownFen != null &&
      liveRoundPositionKeys(
        shownFen,
        live.gameStatus,
      ).any(roundRow.takenBack.contains);
  if (!withdrawn) {
    if (ply < shownPly) return live;
    final shownAt = live.lastMoveTime;
    if (ply == shownPly &&
        movedAt != null &&
        shownAt != null &&
        movedAt.isBefore(shownAt)) {
      return live;
    }
    if (samePosition && live.gameStatus.isFinished && !status.isFinished) {
      return live;
    }
  }

  // Raw relay readings, corrected like the feed's (Trello #1005).
  final clocks = applySecondaryBonusToLiveClocks(
    pgn: live.pgn,
    whiteSeconds: GamesTourModel.normalizeClockSeconds(
      clockSeconds: row.lastClockWhite?.round(),
      clockCentiseconds: live.whiteClockCentiseconds,
    ),
    blackSeconds: GamesTourModel.normalizeClockSeconds(
      clockSeconds: row.lastClockBlack?.round(),
      clockCentiseconds: live.blackClockCentiseconds,
    ),
    period: live.secondaryTimePeriod,
    ply: ply,
  );
  // Notation that goes on after the position, or ends with the same move
  // elsewhere, would be drawn instead of it.
  final notation = resolveFinalPositionFromPgn(live.pgn);
  final keepsPgn =
      samePosition ||
      notation == null ||
      (notation.moveCount < ply &&
          notation.lastMoveUci != row.lastMove?.trim().toLowerCase());
  return live.copyWith(
    fen: fen,
    clearPgn: !keepsPgn,
    isPgnDeferred: keepsPgn ? null : false,
    lastMove: row.lastMove,
    clearLastMove: row.lastMove == null && !samePosition,
    lastMoveTime: movedAt,
    clearLastMoveTime: movedAt == null && !samePosition,
    whiteClockSeconds: clocks.white,
    blackClockSeconds: clocks.black,
    gameStatus: status,
  );
}

String _fenPositionKey(String fen) =>
    fen.trim().split(RegExp(r'\s+')).take(4).join(' ');

GamesTourModel watchLiveGamePosition(
  WidgetRef ref,
  GamesTourModel game, {
  LiveGamesBatchKey? batchKey,
  bool streamEnabled = true,
}) {
  if (!TickerMode.valuesOf(ref.context).enabled) return game;
  _preloadVideo(ref, game);
  game = watchHydratedTourCard(ref, game);
  final positionedGame = watchHydratedGamebaseCard(ref, game);
  _ensureBaseGame(ref, positionedGame);
  final params = _liveWatchParamsForGame(
    game: positionedGame,
    batchKey: batchKey,
    streamEnabled: streamEnabled,
  );
  return ref.watch(liveGamePositionProvider(params)) ?? positionedGame;
}

/// Watches only whether a live game started or finished, ignoring clock ticks
/// and moves after move 1 so outer screens do not rebuild on every move.
GamesTourModel watchLiveGameLifecycle(
  WidgetRef ref,
  GamesTourModel game, {
  LiveGamesBatchKey? batchKey,
  bool streamEnabled = true,
}) {
  if (!TickerMode.valuesOf(ref.context).enabled) return game;
  _preloadVideo(ref, game);
  game = watchHydratedTourCard(ref, game);
  final positionedGame = watchHydratedGamebaseCard(ref, game);
  _ensureBaseGame(ref, positionedGame);
  final params = _liveWatchParamsForGame(
    game: positionedGame,
    batchKey: batchKey,
    streamEnabled: streamEnabled,
  );
  final fallback = (
    positionedGame.hasStarted,
    positionedGame.gameStatus,
    positionedGame.effectiveGameStatus,
  );
  ref.watch(
    liveGamePositionProvider(params).select(
      (live) => live == null
          ? fallback
          : (live.hasStarted, live.gameStatus, live.effectiveGameStatus),
    ),
  );
  return ref.read(liveGamePositionProvider(params)) ?? positionedGame;
}

GamesTourModel watchHydratedGamebaseCard(WidgetRef ref, GamesTourModel game) {
  if (!shouldHydrateGamebaseCard(game)) return game;
  return ref.watch(hydratedGamebaseCardProvider(game)).valueOrNull ?? game;
}

void _preloadVideo(WidgetRef ref, GamesTourModel game) {
  if (game.source != GameSource.supabase || game.tourId.isEmpty) return;
  ref.watch(
    eventVideoScopePreloadProvider(
      EventVideoKey(tourId: game.tourId, roundId: game.roundId),
    ),
  );
}

GamesTourModel watchLiveGameClock(
  WidgetRef ref,
  GamesTourModel game, {
  LiveGamesBatchKey? batchKey,
  bool streamEnabled = true,
}) {
  if (!TickerMode.valuesOf(ref.context).enabled) return game;
  game = watchHydratedTourCard(ref, game);
  _ensureBaseGame(ref, game);
  final params = _liveWatchParamsForGame(
    game: game,
    batchKey: batchKey,
    streamEnabled: streamEnabled,
  );
  return ref.watch(liveGameClockProvider(params)) ?? game;
}

/// Unlike a prefetch-only listener, this watch repaints the card with the
/// authoritative PGN-derived position, clocks and opening when it arrives.
GamesTourModel watchHydratedTourCard(WidgetRef ref, GamesTourModel game) {
  if (!game.isPgnDeferred) {
    final fen = resolveFreshestGameFen(
      fen: game.fen,
      pgn: game.pgn,
      lastMove: game.lastMove,
    );
    return fen == game.fen ? game : game.copyWith(fen: fen);
  }
  final snapshotAsync = ref.watch(tourGameSnapshotProvider(game.gameId));
  // A refresh can carry the previous (still live) snapshot until it succeeds.
  final snapshot = game.gameStatus.isFinished &&
          (snapshotAsync.isLoading || snapshotAsync.hasError)
      ? null
      : snapshotAsync.valueOrNull;
  if (snapshot == null ||
      snapshot.players == null ||
      snapshot.players!.length < 2) {
    // The roster may still hold the pairing position while the final row
    // loads. Keep the moves this card already showed with the new result.
    if (game.gameStatus.isFinished) {
      final last = ref.read(baseGameProvider(game.gameId));
      if (last != null && (_knownPly(last) ?? 0) > (_knownPly(game) ?? 0)) {
        return last.copyWith(gameStatus: game.gameStatus, isPgnDeferred: true);
      }
    }
    return game;
  }
  try {
    return selectFreshestNavigationGame(
      current: game,
      incoming: GamesTourModel.fromGame(snapshot),
    );
  } on ArgumentError {
    return game;
  }
}

LiveGameWatchParams _liveWatchParamsForGame({
  required GamesTourModel game,
  required LiveGamesBatchKey? batchKey,
  required bool streamEnabled,
}) {
  final canStream = shouldSubscribeToLiveGame(game);
  final resolvedBatchKey =
      canStream ? _resolveLiveBatchKey(game, batchKey) : null;
  return LiveGameWatchParams(
    gameId: game.gameId,
    batchKey: resolvedBatchKey,
    streamEnabled: streamEnabled && canStream && resolvedBatchKey != null,
  );
}

LiveGamesBatchKey? _resolveLiveBatchKey(
  GamesTourModel game,
  LiveGamesBatchKey? batchKey,
) {
  if (batchKey != null) return batchKey;
  return null;
}

LiveGameWatchParams _resolveLiveWatchParams(
  GamesTourModel baseGame,
  LiveGameWatchParams params,
) {
  if (!shouldSubscribeToLiveGame(baseGame)) {
    return LiveGameWatchParams(gameId: params.gameId, streamEnabled: false);
  }
  if (params.batchKey != null) return params;
  final resolvedBatchKey = _resolveLiveBatchKey(baseGame, null);
  return LiveGameWatchParams(
    gameId: params.gameId,
    batchKey: resolvedBatchKey,
    streamEnabled: params.streamEnabled && resolvedBatchKey != null,
  );
}

void _ensureBaseGame(WidgetRef ref, GamesTourModel game) {
  final current = ref.read(baseGameProvider(game.gameId));
  if (!_shouldUseIncomingGame(
    current,
    game,
    allowEqualFreshnessUpdate: false,
  )) {
    return;
  }
  Future.microtask(() {
    if (!ref.context.mounted) return;
    try {
      ref.read(baseGameProvider(game.gameId).notifier).state = game;
    } on StateError {
      // The card can be disposed while navigation is in flight.
    }
  });
}

void _storeLatestBaseGame(
  Ref ref,
  GamesTourModel game,
  _LiveGameMergeMode mode,
) {
  // A sibling position/clock write can invalidate this ref before the
  // microtask runs. Keep the original controller and check freshness then.
  final base = ref.read(baseGameProvider(game.gameId).notifier);
  Future.microtask(() {
    if (!base.mounted) return;
    final current = base.state;
    // The clock projection also carries the position. If it won the race,
    // don't restore the old clocks copied by the position-only projection.
    if (mode == _LiveGameMergeMode.position &&
        current != null &&
        current.gameStatus == game.gameStatus &&
        !_hasPositionFieldChanges(current, game)) {
      return;
    }
    if (_shouldUseIncomingGame(
      current,
      game,
      allowEqualFreshnessUpdate: true,
    )) {
      base.state = game;
    }
  });
}

bool _shouldUseIncomingGame(
  GamesTourModel? current,
  GamesTourModel incoming, {
  required bool allowEqualFreshnessUpdate,
}) {
  if (current == null) return true;
  if (current == incoming) return false;

  final currentTime = current.lastMoveTime;
  final incomingTime = incoming.lastMoveTime;
  if (currentTime != null && incomingTime != null) {
    if (incomingTime.isBefore(currentTime)) return false;
    if (incomingTime.isAfter(currentTime)) return true;
  } else if (currentTime != null && incomingTime == null) {
    return false;
  } else if (currentTime == null && incomingTime != null) {
    return true;
  }

  if (current.gameStatus == GameStatus.ongoing &&
      incoming.gameStatus != GameStatus.ongoing) {
    return true;
  }
  if (current.gameStatus != GameStatus.ongoing &&
      incoming.gameStatus == GameStatus.ongoing) {
    return false;
  }

  if ((current.lastMove?.isNotEmpty ?? false) &&
      (incoming.lastMove == null || incoming.lastMove!.isEmpty)) {
    return false;
  }

  if (!_hasPositionFieldChanges(current, incoming)) {
    return _hasLiveFieldChanges(current, incoming) || allowEqualFreshnessUpdate;
  }

  final currentPly = _knownPly(current);
  final incomingPly = _knownPly(incoming);
  if (currentPly != null && incomingPly != null) {
    if (incomingPly < currentPly) return false;
    if (incomingPly > currentPly) return true;
  } else if (currentPly != null && incomingPly == null) {
    return false;
  } else if (currentPly == null && incomingPly != null) {
    return true;
  }

  return allowEqualFreshnessUpdate;
}

bool _hasPositionFieldChanges(GamesTourModel current, GamesTourModel incoming) {
  return current.pgn != incoming.pgn ||
      current.fen != incoming.fen ||
      current.lastMove != incoming.lastMove ||
      current.lastMoveTime != incoming.lastMoveTime;
}

bool _hasLiveFieldChanges(GamesTourModel current, GamesTourModel incoming) {
  return current.pgn != incoming.pgn ||
      current.fen != incoming.fen ||
      current.lastMove != incoming.lastMove ||
      current.lastMoveTime != incoming.lastMoveTime ||
      current.whiteClockSeconds != incoming.whiteClockSeconds ||
      current.blackClockSeconds != incoming.blackClockSeconds ||
      current.gameStatus != incoming.gameStatus;
}

GamesTourModel selectFreshestNavigationGame({
  required GamesTourModel current,
  required GamesTourModel incoming,
}) {
  if (current.gameId != incoming.gameId) return current;
  if (_shouldUseIncomingGame(
    current,
    incoming,
    allowEqualFreshnessUpdate: true,
  )) {
    return incoming;
  }
  return _incomingHasRicherPgn(current, incoming) ? incoming : current;
}

bool _incomingHasRicherPgn(GamesTourModel current, GamesTourModel incoming) {
  final incomingPgnLength = incoming.pgn?.trim().length ?? 0;
  final currentPgnLength = current.pgn?.trim().length ?? 0;
  if (incomingPgnLength <= currentPgnLength) return false;

  final currentTime = current.lastMoveTime;
  final incomingTime = incoming.lastMoveTime;
  if (currentTime != null &&
      incomingTime != null &&
      incomingTime.isBefore(currentTime)) {
    return false;
  }

  final currentPly = _knownPly(current);
  final incomingPly = _knownPly(incoming);
  if (currentPly != null && incomingPly != null && incomingPly < currentPly) {
    return false;
  }
  if (currentPly != null && incomingPly == null) return false;

  return true;
}

int? _knownPly(GamesTourModel game) {
  final pgnPly = resolveFinalPositionFromPgn(game.pgn)?.moveCount;
  final fenPly = plyFromFen(game.fen);
  if (pgnPly == null) return fenPly;
  if (fenPly == null) return pgnPly;
  return pgnPly > fenPly ? pgnPly : fenPly;
}
