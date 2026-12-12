import 'dart:async';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/event_video_provider.dart';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_flattened_layout.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_list_view.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'opening.dart';

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _EngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

class _Spoilers extends EventNoSpoilersController {
  _Spoilers({required super.ref, required super.tourId});
  @override
  Future<void> load() async =>
      state = const EventNoSpoilersState(isLoading: false);
}

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: '',
  title: 'GM',
  rating: 2600,
  countryCode: '',
  team: null,
);

// Different placements matter: a single FEN repeated 200 times would turn
// every decode, evaluation and future picture lookup into a cache hit.
Iterable<GamesTourModel> _positions() sync* {
  const first = 'e2e4 d2d4 c2c4 g1f3 b1c3 f2f4 g2g3 b2b3 e2e3 d2d3';
  const reply =
      'e7e5 a7a6 a7a5 b7b6 b7b5 c7c6 c7c5 d7d6 d7d5 e7e6 '
      'f7f6 f7f5 g7g6 g7g5 h7h6 h7h5 b8a6 b8c6 g8f6 g8h6';
  var n = 0;
  for (final white in first.split(' ')) {
    final pos = Chess.initial.play(Move.parse(white)!);
    for (final black in reply.split(' ')) {
      yield GamesTourModel(
        gameId: 'grid-$n',
        tourId: 'fixture',
        roundId: 'round',
        boardNr: n + 1,
        whitePlayer: _player('White $n'),
        blackPlayer: _player('Black $n'),
        gameStatus: GameStatus.ongoing,
        fen: pos.play(Move.parse(black)!).fen,
        lastMove: black,
        whiteTimeDisplay: '10:00',
        blackTimeDisplay: '10:00',
        whiteClockSeconds: 600,
        blackClockSeconds: 600,
        whiteClockCentiseconds: 60000,
        blackClockCentiseconds: 60000,
      );
      n++;
    }
  }
}

Iterable<LiveGameUpdate> _script() sync* {
  var pos = Chess.initial.play(opening.first).play(opening[1]);
  var tick = 0;
  for (final move in opening.skip(2)) {
    pos = pos.play(move);
    for (var i = 0; i < 6; i++) {
      tick++;
      yield LiveGameUpdate(
        gameId: 'grid-0',
        fen: pos.fen,
        lastMove: move.uci,
        status: '*',
        lastClockWhite: 600 - tick ~/ 2,
        lastClockBlack: 600 - (tick + 1) ~/ 2,
      );
    }
  }
}

Future<CloudEval> _eval(Ref ref, String fen) async => CloudEval(
  fen: fen,
  depth: 12,
  knodes: 0,
  requestedMultiPv: 1,
  pvs: [
    Pv(moves: '', cp: fen.codeUnits.fold<int>(0, (a, b) => a + b) % 201 - 100),
  ],
);

/// Only the data sources are fixtures. The lazy list, batch subscriptions,
/// selectors, card layout, clocks, evaluation lanes and painters are the app's.
class EventReplay extends GameStreamRepository {
  final games = _positions().toList(growable: false);
  final updates = _script().toList(growable: false);
  final positions = ItemPositionsListener.create();
  final _events = StreamController<LiveGameUpdate>.broadcast();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) async* {
    // Supabase emits a complete initial batch and then complete snapshots,
    // not just a delta map. Preserve unaffected rows on every tick.
    final ids = gameIds.toSet();
    final batch = {
      for (final g in games.where((g) => ids.contains(g.gameId)))
        g.gameId: LiveGameUpdate(
          gameId: g.gameId,
          fen: g.fen,
          lastMove: g.lastMove,
          status: '*',
          lastClockWhite: g.whiteClockSeconds,
          lastClockBlack: g.blackClockSeconds,
        ),
    };
    yield Map.unmodifiable(batch);
    await for (final update in _events.stream) {
      if (!ids.contains(update.gameId)) continue;
      batch[update.gameId] = update;
      yield Map.unmodifiable(batch);
    }
  }

  void send(int index) => _events.add(updates[index]);
  Future<void> close() => _events.close();

  Widget grid() {
    final list = GamesListView(
      gamesByRound: {'round': games},
      gamesData: GamesScreenModel(
        gamesTourModels: games,
        pinnedGamedIs: const [],
      ),
      gamesListViewMode: GamesListViewMode.chessBoardGrid,
      itemScrollController: ItemScrollController(),
      itemPositionsListener: positions,
      layout: GamesTourFlattenedLayout(
        orderedGames: games,
        roundHeaderIndices: const {},
        matchGroupsByRound: const {},
        gameItemIndices: {
          for (var i = 0; i < games.length; i++) games[i].gameId: i ~/ 2,
        },
        entries: [
          for (var i = 0; i < games.length; i += 2)
            GamesTourGameRowEntry(
              roundId: 'round',
              game1: games[i],
              globalIndex1: i,
              game2: games[i + 1],
              globalIndex2: i + 1,
              isLastInSection: i + 2 == games.length,
            ),
        ],
      ),
    );
    return ProviderScope(
      overrides: [
        gameStreamRepositoryProvider.overrideWithValue(this),
        tournamentDetailVisibleProvider.overrideWith((ref) => true),
        eventVideoConfigurationProvider.overrideWithValue(null),
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        eventNoSpoilersProvider.overrideWith(
          (ref, id) => _Spoilers(ref: ref, tourId: id),
        ),
        gameCardEvalCacheOnlyProvider.overrideWith(_eval),
        gameCardEvalWithStockfishFallbackProvider.overrideWith(_eval),
      ],
      child: MaterialApp(
        theme: ThemeData.dark().copyWith(extensions: const [AppColors.dark]),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(body: SafeArea(child: list));
          },
        ),
      ),
    );
  }
}
