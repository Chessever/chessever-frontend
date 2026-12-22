import 'package:chessever2/screens/chessboard/classification_fx/classification_fx.dart';
import 'package:chessever2/screens/feed/audio/feed_sfx.dart';
import 'package:chessever2/screens/feed/models/feed_models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/audio_player_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

/// Leaving Feed silences it at once: nothing Feed started may sound once the
/// viewer is on their way out (back button, back swipe, the app going away),
/// and a Feed that was only covered plays on from where it was.
void main() {
  test('hush cuts only what Feed may still have ringing', () {
    final output = _RecordingOutput();
    ClassificationSfx.output = output;
    addTearDown(() => ClassificationSfx.output = null);
    final stops = <Duration>[];
    final sfx = FeedSfx.forTesting(stopVoices: stops.add);

    // Feed has asked for nothing: nothing of its own can be ringing.
    sfx.hush();
    expect(stops, isEmpty);

    // A stinger, then the viewer leaves: cut once.
    final game = _scholarsMate();
    sfx.playForPly(game.plies[1]);
    sfx.hush();
    expect(stops, hasLength(1));
    sfx.hush();
    expect(stops, hasLength(1), reason: 'a second hush cut again');

    // A page's own move sound counts the same.
    sfx.noteSounded();
    sfx.hush();
    expect(stops, hasLength(2));

    // Muted, Feed asks for nothing, so there is nothing to cut.
    sfx.muted = true;
    sfx.playForPly(game.plies[1]);
    sfx.hush();
    expect(stops, hasLength(2));
  });

  test('a draw chime still waiting is dropped when Feed is hushed', () {
    final output = _RecordingOutput();
    ClassificationSfx.output = output;
    addTearDown(() => ClassificationSfx.output = null);
    final sfx = FeedSfx.forTesting();
    final drawn = _scholarsMate(result: '½-½', status: GameStatus.draw);

    // A move just sounded: the chime waits for its tail.
    sfx.playForPly(drawn.plies[1]);
    sfx.playGameEnd(drawn);
    expect(output.sounds, [SfxType.move]);

    sfx.hush();
    return Future<void>.delayed(const Duration(milliseconds: 600), () {
      expect(output.sounds, [SfxType.move], reason: 'the chime sounded');
    });
  });
}

// --------------------------------------------------------------- harness

const _pgn = '1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0';

FeedItem _scholarsMate({
  String id = 'feed-test-game',
  String result = '1-0',
  GameStatus status = GameStatus.whiteWins,
}) {
  final parsed = PgnGame.parsePgn(_pgn);
  Position position = PgnGame.startingPosition(parsed.headers);
  final plies = <FeedPly>[FeedPly(fen: position.fen)];
  for (final node in parsed.moves.mainline()) {
    final move = position.parseSan(node.san)!;
    position = position.play(move);
    plies.add(FeedPly(fen: position.fen, san: node.san, uci: move.uci));
  }
  final game = GamesTourModel(
    gameId: id,
    whitePlayer: PlayerCard(
      name: 'Carlsen, Magnus',
      federation: '',
      title: 'GM',
      rating: 2830,
      countryCode: '',
      team: null,
    ),
    blackPlayer: PlayerCard(
      name: 'Nakamura, Hikaru',
      federation: '',
      title: 'GM',
      rating: 2802,
      countryCode: '',
      team: null,
    ),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-1',
    tourId: 'tour-1',
    pgn: _pgn,
    fen: plies.last.fen,
    eco: 'C20',
    openingName: "King's Pawn Game",
  );
  return FeedItem(
    game: game,
    plies: plies,
    reason: 'Brilliant finish',
    eventLabel: 'Test Open 2026',
    result: result,
  );
}

class _RecordingOutput implements ClassificationSfxOutput {
  final List<SfxType> sounds = [];

  @override
  void playOrdinary(SfxType type) => sounds.add(type);

  @override
  void playClassification(SfxType type, {SfxType? fallback}) =>
      sounds.add(type);

  @override
  Future<void> warmUp() async {}
}
