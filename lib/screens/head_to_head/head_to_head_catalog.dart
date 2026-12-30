import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/standings/standings_builder.dart'
    show standingsGamesSignature;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/tour_round_start_times_provider.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The key of the providers below: the sections a head to head reads, in one
/// order whatever order they were named in.
String headToHeadCatalogKey(Iterable<String> tourIds) =>
    (tourIds.toSet().toList()..sort()).join(',');

/// Every game of an event as head to head reads them.
class HeadToHeadCatalog {
  HeadToHeadCatalog({
    required this.rows,
    required this.models,
    required this.starts,
    required this.hides,
  });

  /// The event's rows by game, for the names of a match's games.
  final Map<String, Games> rows;
  final List<GamesTourModel> models;
  final Map<String, DateTime?> starts;
  final bool Function(GamesTourModel game) hides;

  late final HeadToHeadEvent event = _eventOf(models);

  /// The event with [game] in it, which the rows may not have yet.
  HeadToHeadEvent eventWith(GamesTourModel game) =>
      rows.containsKey(game.gameId) ? event : _eventOf([...models, game]);

  HeadToHeadEvent _eventOf(List<GamesTourModel> games) =>
      HeadToHeadEvent(games, roundStarts: starts, hides: hides);
}

/// What of an event's games the page is made of. The standings' signature
/// leaves out moves, so a game that begins and a position that arrives are
/// counted beside it: a page that is swiped to opens on its live game. Clocks
/// and moves alone change nothing here.
(String, int, int) _signature(AsyncValue<List<Games>> games) {
  var begun = 0;
  var placed = 0;
  for (final game in games.valueOrNull ?? const <Games>[]) {
    if (game.lastMove?.isNotEmpty ?? false) begun++;
    if (game.fen?.isNotEmpty ?? false) placed++;
  }
  return (standingsGamesSignature(games), begun, placed);
}

/// The rows and models of the sections in a key, read again only when a
/// result, a pairing or a player changes; null while a section is loading.
final _rowsProvider = Provider.autoDispose
    .family<({Map<String, Games> rows, List<GamesTourModel> models})?, String>((
      ref,
      key,
    ) {
      final ids = key.split(',');
      for (final id in ids) {
        ref.watch(completeGamesTourProvider(id).select(_signature));
      }
      final catalogs = [
        for (final id in ids) ref.read(completeGamesTourProvider(id)),
      ];
      if (catalogs.any((rows) => !rows.hasValue && !rows.hasError)) return null;
      final rows = {
        for (final catalog in catalogs)
          for (final row in catalog.valueOrNull ?? const <Games>[]) row.id: row,
      };
      final models = <GamesTourModel>[];
      for (final row in rows.values) {
        try {
          models.add(GamesTourModel.fromGameIndex(row));
        } catch (_) {
          // A pairing without two players yet is no head to head.
        }
      }
      return (rows: rows, models: models);
    });

/// Round starts that are equal while they say the same, however often they
/// are read again.
class _Starts {
  const _Starts(this.byRound);

  final Map<String, DateTime?> byRound;

  @override
  bool operator ==(Object other) =>
      other is _Starts && mapEquals(other.byRound, byRound);

  @override
  int get hashCode => byRound.length;
}

final _startsProvider = Provider.autoDispose.family<_Starts, String>((
  ref,
  key,
) {
  final starts = <String, DateTime?>{};
  for (final id in key.split(',')) {
    final saved = ref.watch(eventRoundStartsProvider(id));
    starts.addAll(
      saved.isNotEmpty
          ? saved
          : ref.watch(tourRoundStartTimesProvider(id)).valueOrNull ?? const {},
    );
  }
  return _Starts(starts);
});

/// The event behind a head to head page, by [headToHeadCatalogKey]. Null
/// until its games and the reader's No Spoilers choice are known. It is
/// worked out once for all that builds from it: a drag over the rounds, a
/// swipe and a poll that found nothing new get the same one.
final headToHeadCatalogProvider = Provider.autoDispose
    .family<HeadToHeadCatalog?, String>((ref, key) {
      final read = ref.watch(_rowsProvider(key));
      final starts = ref.watch(_startsProvider(key));
      final shown = ref.watch(eventNoSpoilersRevealedGamesProvider);
      final spoilers = {
        for (final id in key.split(','))
          id: ref.watch(
            eventNoSpoilersProvider(
              id,
            ).select((state) => state.isLoading ? null : state.enabled),
          ),
      };
      if (read == null || spoilers.containsValue(null)) return null;
      return HeadToHeadCatalog(
        rows: read.rows,
        models: read.models,
        starts: starts.byRound,
        hides: (game) =>
            (spoilers[game.tourId] ?? false) && !shown.contains(game.gameId),
      );
    });
