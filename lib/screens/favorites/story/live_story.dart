import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart'
    show liveGameCardsPausedProvider;
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/widgets/atomic_countdown_text.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Follows a followed player's game while it is played: the moves, and how
/// the position reads for them in words.
///
/// The words come from what is already known about the position (the game's
/// own record, the saved evaluations); no engine starts for them. A reader
/// who hides evaluations, on cards or for the event, reads who is playing.
class LiveStory extends ConsumerStatefulWidget {
  const LiveStory({
    super.key,
    required this.game,
    required this.batch,
    required this.builder,
    this.paused = false,
  });

  final StoryGame game;
  final LiveGamesBatchKey batch;

  /// Under another page: what is known stays, and nothing is followed.
  final bool paused;
  final Widget Function(BuildContext context, StoryGame game, String text)
  builder;

  @override
  ConsumerState<LiveStory> createState() => _LiveStoryState();
}

class _LiveStoryState extends ConsumerState<LiveStory> {
  /// Kept while the next position's is on its way, so the words do not blink.
  double? _pawns;
  StoryGame? _last;

  @override
  void didUpdateWidget(LiveStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.game.gameId != widget.game.game.gameId) {
      _pawns = null;
      _last = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = widget.paused || ref.watch(liveGameCardsPausedProvider);
    final game = still
        ? _last ?? widget.game
        : _last = StoryGame(
            game: watchLiveGamePosition(
              ref,
              widget.game.game,
              batchKey: widget.batch,
            ),
            isWhite: widget.game.isWhite,
          );
    final result = game.result;
    return widget.builder(
      context,
      game,
      result != null
          ? '${storyVerb(result)} ${storySurname(game.opponent.name)}'
          : liveStoryText(game, still ? _pawns : _evaluation(game)),
    );
  }

  double? _evaluation(StoryGame story) {
    final game = story.game;
    final shown =
        ref.watch(
          engineSettingsProviderNew.select(
            (s) => s.valueOrNull?.shouldShowEngineGaugeInGrid ?? true,
          ),
        ) &&
        !shouldHideEventEvaluation(
          isBroadcastGame: true,
          spoilerState: ref.watch(eventNoSpoilersProvider(game.tourId)),
        );
    final fen = game.fen ?? '';
    if (!shown || fen.isEmpty) return _pawns = null;
    final known =
        recordedEvalAt(pgn: game.pgn, fen: fen) ??
        (TickerMode.valuesOf(context).enabled
            ? ref.watch(gameCardEvalCacheOnlyProvider(fen)).valueOrNull
            : null);
    final line = known?.pvs.firstOrNull;
    return line == null ? _pawns : _pawns = line.cp / 100;
  }
}

/// One side's clock, running while it is that side's move.
class StoryClock extends StatelessWidget {
  const StoryClock({
    super.key,
    required this.game,
    required this.isWhite,
    required this.style,
  });

  final StoryGame game;
  final bool isWhite;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final g = game.game;
    return AtomicCountdownText(
      clockSeconds: isWhite ? g.whiteClockSeconds : g.blackClockSeconds,
      clockCentiseconds: isWhite
          ? g.whiteClockCentiseconds
          : g.blackClockCentiseconds,
      lastMoveTime: g.lastMoveTime,
      isActive:
          game.result == null &&
          g.activePlayer == (isWhite ? Side.white : Side.black),
      style: style,
    );
  }
}
