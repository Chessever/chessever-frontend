import 'package:chessever2/repository/supabase/game/live_catch_up.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LiveGameUpdate {
  const LiveGameUpdate({
    required this.gameId,
    this.pgn,
    this.fen,
    this.lastMove,
    this.lastMoveTime,
    this.lastClockWhite,
    this.lastClockBlack,
    this.status,
    this.players,
  });

  factory LiveGameUpdate.fromRow(Map<String, dynamic> row) {
    return LiveGameUpdate(
      gameId: row['id'] as String,
      pgn: row['pgn'] as String?,
      fen: row['fen'] as String?,
      lastMove: row['last_move'] as String?,
      lastMoveTime: row['last_move_time'] as String?,
      lastClockWhite: row['last_clock_white'] as num?,
      lastClockBlack: row['last_clock_black'] as num?,
      status: row['status'] as String?,
      players: row['players'],
    );
  }

  factory LiveGameUpdate.fromLegacyMap(
    String gameId,
    Map<String, dynamic> row,
  ) {
    return LiveGameUpdate(
      gameId: gameId,
      pgn: row['pgn'] as String?,
      fen: row['fen'] as String?,
      lastMove: row['last_move'] as String?,
      lastMoveTime: row['last_move_time'] as String?,
      lastClockWhite: row['last_clock_white'] as num?,
      lastClockBlack: row['last_clock_black'] as num?,
      status: row['status'] as String?,
      players: row['players'],
    );
  }

  final String gameId;
  final String? pgn;
  final String? fen;
  final String? lastMove;
  final String? lastMoveTime;
  final num? lastClockWhite;
  final num? lastClockBlack;
  final String? status;
  final Object? players;

  Map<String, dynamic> toLegacyMap() {
    return {
      'pgn': pgn,
      'fen': fen,
      'last_move': lastMove,
      'last_move_time': lastMoveTime,
      'last_clock_white': lastClockWhite,
      'last_clock_black': lastClockBlack,
      'status': status,
      'players': players,
    };
  }

  bool get hasPositionChange {
    return pgn != null || fen != null || lastMove != null || status != null;
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LiveGameUpdate &&
            other.gameId == gameId &&
            other.pgn == pgn &&
            other.fen == fen &&
            other.lastMove == lastMove &&
            other.lastMoveTime == lastMoveTime &&
            other.lastClockWhite == lastClockWhite &&
            other.lastClockBlack == lastClockBlack &&
            other.status == status;
  }

  @override
  int get hashCode {
    return Object.hash(
      gameId,
      pgn,
      fen,
      lastMove,
      lastMoveTime,
      lastClockWhite,
      lastClockBlack,
      status,
    );
  }
}

/// Repository provider for game streaming.
final gameStreamRepositoryProvider = AutoDisposeProvider<GameStreamRepository>((
  ref,
) {
  return GameStreamRepository();
});

/// Repository for streaming game updates from Supabase Realtime.
class GameStreamRepository {
  /// Whether these games moved on, for [LiveCatchUp]: no notation, one request.
  Future<List<LiveGameMark>> fetchLiveGameMarks(List<String> gameIds) async {
    final rows = await Supabase.instance.client
        .from('games')
        .select('id,status,last_move,last_move_time')
        .inFilter('id', gameIds);
    return [for (final row in rows) LiveGameMark.fromRow(row)];
  }

  /// The columns [LiveGameUpdate] holds, for the games that did.
  Future<List<LiveGameUpdate>> fetchLiveGameRows(List<String> gameIds) async {
    final rows = await Supabase.instance.client
        .from('games')
        .select(
          'id,pgn,fen,last_move,last_move_time,last_clock_white,'
          'last_clock_black,status,players',
        )
        .inFilter('id', gameIds);
    return [for (final row in rows) LiveGameUpdate.fromRow(row)];
  }

  /// Subscribe to PGN updates for a specific game
  Stream<String?> subscribeToPgn(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map((data) => data.isEmpty ? null : data.first['pgn'] as String?);
  }

  /// Subscribe to last move updates for a specific game
  Stream<String?> subscribeToLastMove(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map(
          (data) => data.isEmpty ? null : data.first['last_move'] as String?,
        );
  }

  /// Subscribe to FEN updates for a specific game
  Stream<String?> subscribeToFen(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map((data) => data.isEmpty ? null : data.first['fen'] as String?);
  }

  /// Subscribe to status updates for a specific game
  Stream<String?> subscribeToStatus(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map((data) => data.isEmpty ? null : data.first['status'] as String?);
  }

  /// Comprehensive single-game streaming for focused board views.
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) {
    return subscribeToLiveGameUpdate(
      gameId,
    ).map((update) => update?.toLegacyMap()).distinct(_sameLegacyUpdate);
  }

  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) {
    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('id', gameId)
        .map((data) {
          if (data.isEmpty) return null;
          return LiveGameUpdate.fromRow(data.first);
        })
        .distinct();
  }

  /// One Realtime stream for a small set of visible games.
  ///
  /// Supabase's stream API performs the initial select and then merges
  /// Realtime row changes by primary key. Batching the live games rendered in a
  /// visible context replaces N per-card channels with a few scoped channels
  /// while preserving atomic PGN/FEN/clock/status updates from the same `games`
  /// row.
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) {
    final uniqueIds = gameIds.toSet().toList(growable: false);
    if (uniqueIds.isEmpty) {
      return Stream.value(const <String, LiveGameUpdate>{});
    }

    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .inFilter('id', uniqueIds)
        .map((rows) {
          return {
            for (final row in rows)
              row['id'] as String: LiveGameUpdate.fromRow(row),
          };
        })
        .distinct(_sameLiveGameUpdateBatch);
  }

  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) {
    final id = roundId.trim();
    if (id.isEmpty) {
      return Stream.value(const <String, LiveGameUpdate>{});
    }

    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('round_id', id)
        .map(_rowsToLiveGameUpdateMap)
        .distinct(_sameLiveGameUpdateBatch);
  }

  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) {
    final id = tourId.trim();
    if (id.isEmpty) {
      return Stream.value(const <String, LiveGameUpdate>{});
    }

    return Supabase.instance.client
        .from('games')
        .stream(primaryKey: ['id'])
        .eq('tour_id', id)
        .map(_rowsToLiveGameUpdateMap)
        .distinct(_sameLiveGameUpdateBatch);
  }
}

Map<String, LiveGameUpdate> _rowsToLiveGameUpdateMap(
  List<Map<String, dynamic>> rows,
) {
  return {
    for (final row in rows) row['id'] as String: LiveGameUpdate.fromRow(row),
  };
}

bool _sameLegacyUpdate(
  Map<String, dynamic>? previous,
  Map<String, dynamic>? next,
) {
  if (identical(previous, next)) return true;
  if (previous == null || next == null) return previous == next;
  return previous['pgn'] == next['pgn'] &&
      previous['fen'] == next['fen'] &&
      previous['last_move'] == next['last_move'] &&
      previous['last_move_time'] == next['last_move_time'] &&
      previous['last_clock_white'] == next['last_clock_white'] &&
      previous['last_clock_black'] == next['last_clock_black'] &&
      previous['status'] == next['status'];
}

bool _sameLiveGameUpdateBatch(
  Map<String, LiveGameUpdate> previous,
  Map<String, LiveGameUpdate> next,
) {
  if (identical(previous, next)) return true;
  if (previous.length != next.length) return false;
  for (final entry in previous.entries) {
    if (next[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}
