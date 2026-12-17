/// Time-control segments of a match-play match, for the Games tab's match
/// header and the match's game list.
///
/// The rule is `lib/utils/match_time_control_segments.dart` (shared byte for
/// byte with desktop and app.chessever.com). This file only feeds it: each
/// played game's PGN `TimeControl` tag, and side A's points.
///
/// The `games` table has no clock column and lean rows defer finished games'
/// PGN, so the tag is read from the PGN once per game and kept for the
/// session (a game's clock never changes). Only played games of a match the
/// reader has on screen are read, in one request per match. Desktop's twin is
/// `lib/desktop/knockout/match_time_controls.dart`.
library;

import 'dart:collection';

import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/utils/match_time_control_segments.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const int _cacheLimit = 4096;

/// Game id -> PGN `TimeControl` tag, oldest first.
final LinkedHashMap<String, String> _timeControlById =
    LinkedHashMap<String, String>();

void _remember(String id, String timeControl) {
  _timeControlById.remove(id);
  _timeControlById[id] = timeControl;
  while (_timeControlById.length > _cacheLimit) {
    _timeControlById.remove(_timeControlById.keys.first);
  }
}

@visibleForTesting
void resetMatchTimeControlCacheForTesting() => _timeControlById.clear();

@visibleForTesting
void rememberMatchTimeControlForTesting(String id, String timeControl) =>
    _remember(id, timeControl);

/// The `TimeControl` tags of the games in a comma-joined id list. Games whose
/// PGN has no readable tag are left out. A failed read returns what it has.
final matchGameTimeControlsProvider = FutureProvider.autoDispose
    .family<Map<String, String>, String>((ref, idsKey) async {
      final ids = [
        for (final id in idsKey.split(','))
          if (id.isNotEmpty) id,
      ];
      final missing = [
        for (final id in ids)
          if (!_timeControlById.containsKey(id)) id,
      ];
      if (missing.isNotEmpty) {
        try {
          final pgns = await ref
              .read(gameRepositoryProvider)
              .getGamePgns(missing);
          for (final MapEntry(key: id, value: pgn) in pgns.entries) {
            final tag = pgnTimeControlTag(pgn);
            if (tag != null) _remember(id, tag);
          }
        } catch (_) {
          // No segments is the old view; never fail the list over them.
        }
      }
      return {
        for (final id in ids)
          if (_timeControlById[id] case final tag?) id: tag,
      };
    });

bool _isPlayed(GamesTourModel game) =>
    game.effectiveGameStatus.isFinished ||
    KnockoutMatchDetector.matchPlayGameHasMoves(game);

/// The time-control segments of one match-play match, or an empty list.
///
/// [match] must be a match-play header ([MatchHeaderModel.isMatchPlay]):
/// its games are the match, game 1 first, and side A is White of game 1.
/// A game's inline PGN, when the row carries one, is read before anything
/// is fetched. Watches [matchGameTimeControlsProvider] only while a played
/// game's clock is still unknown.
List<MatchTimeControlSegment> watchMatchTimeControlSegments(
  WidgetRef ref,
  MatchHeaderModel match,
) {
  if (!match.isMatchPlay || match.setScores != null) {
    return const <MatchTimeControlSegment>[];
  }
  final chronology = match.games;
  final played = [
    for (final game in chronology)
      if (_isPlayed(game)) game,
  ];
  if (played.length < 2) return const <MatchTimeControlSegment>[];
  final missing = <String>[];
  for (final game in played) {
    if (_timeControlById.containsKey(game.gameId)) continue;
    final inline = pgnTimeControlTag(game.pgn);
    if (inline != null) {
      _remember(game.gameId, inline);
    } else {
      missing.add(game.gameId);
    }
  }
  if (missing.isNotEmpty) {
    missing.sort();
    final fetched = ref
        .watch(matchGameTimeControlsProvider(missing.join(',')))
        .valueOrNull;
    if (fetched == null) return const <MatchTimeControlSegment>[];
  }
  return matchPlayTimeControlSegments(
    chronology: chronology,
    anchorIsWhiteById: KnockoutMatchDetector.matchPlayAnchorIsWhiteByGameId(
      chronology,
    ),
    timeControlOf: (id) => _timeControlById[id],
  );
}

/// [matchTimeControlSegments] over a match-play match, game 1 first. Pure.
List<MatchTimeControlSegment> matchPlayTimeControlSegments({
  required List<GamesTourModel> chronology,
  required Map<String, bool> anchorIsWhiteById,
  required String? Function(String gameId) timeControlOf,
}) {
  return matchTimeControlSegments([
    for (final game in chronology)
      () {
        final anchorIsWhite = anchorIsWhiteById[game.gameId] ?? true;
        final points = KnockoutMatchDetector.gameResultPoints(game);
        return MatchSegmentGame(
          id: game.gameId,
          timeControl: timeControlOf(game.gameId),
          played: _isPlayed(game),
          aPoints: points == null
              ? null
              : (anchorIsWhite ? points.white : points.black),
          bPoints: points == null
              ? null
              : (anchorIsWhite ? points.black : points.white),
        );
      }(),
  ]);
}

/// Splits a match's rows (in render order) into runs that each start at a
/// time-control divider. Rows outside every segment (unplayed shells) stay in
/// the run before them. Without segments, one run without a divider: the
/// list renders exactly as before. Desktop's twin is
/// `eventRailTimeControlRuns`.
List<({int start, int end, MatchTimeControlSegment? segment})>
matchTimeControlRuns(
  List<String> gameIds,
  List<MatchTimeControlSegment> segments,
) {
  if (segments.isEmpty || gameIds.isEmpty) {
    return [(start: 0, end: gameIds.length, segment: null)];
  }
  final segmentById = <String, MatchTimeControlSegment>{
    for (final segment in segments)
      for (final id in segment.gameIds) id: segment,
  };
  final runs = <({int start, int end, MatchTimeControlSegment? segment})>[];
  var start = 0;
  MatchTimeControlSegment? current;
  for (var index = 0; index < gameIds.length; index++) {
    final segment = segmentById[gameIds[index]];
    if (segment == null || identical(segment, current)) continue;
    if (index > start) {
      runs.add((start: start, end: index, segment: current));
    }
    start = index;
    current = segment;
  }
  runs.add((start: start, end: gameIds.length, segment: current));
  return runs;
}

/// The segment whose divider goes right above [gameId] in a match listed as
/// [gameIds] (render order), or null when no divider starts there.
MatchTimeControlSegment? matchTimeControlDividerBefore(
  String gameId,
  List<String> gameIds,
  List<MatchTimeControlSegment> segments,
) {
  if (segments.isEmpty) return null;
  final index = gameIds.indexOf(gameId);
  if (index < 0) return null;
  for (final run in matchTimeControlRuns(gameIds, segments)) {
    if (run.start == index) return run.segment;
    if (run.start > index) break;
  }
  return null;
}
