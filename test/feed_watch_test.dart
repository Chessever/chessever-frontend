import 'package:chessever2/screens/feed/models/feed_models.dart';
import 'package:chessever2/screens/feed/providers/feed_provider.dart';
import 'package:chessever2/screens/feed/widgets/feed_format.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// Watch: the board's game opens Feed as its first post, and the feed
/// carries on after it as it is.
void main() {
  group('feedWatchItem', () {
    test('any game with moves plays, report or not', () {
      final item = feedWatchItem(_game('w1'), _pgn)!;
      expect(item.plyCount, 7);
      expect(item.plies.last.san, 'Qxf7#');
      expect(item.result, '1-0');
      expect(item.hasEvals, isFalse);
      expect(item.eventLabel, 'Test Open 2026');
      // Share and Save read the moves off the game; a Like saves the
      // board's own model, as a like on the board does.
      expect(item.game.pgn, _pgn);
      expect(item.game.isPgnDeferred, isFalse);
      expect(item.boardGame?.pgn, isNull);
      expect(item.boardGame?.gameId, 'w1');
    });

    test('a live game plays up to its last move, with no result', () {
      final item = feedWatchItem(
        _game('w1', status: GameStatus.ongoing),
        '[Event "Test Open 2026"]\n[Result "*"]\n\n1. e4 e5 2. Nf3 *',
      )!;
      expect(item.plyCount, 3);
      expect(item.result, isNull);
    });

    test('an archive game with no event in its PGN names the one the board '
        'shows', () {
      final item = feedWatchItem(
        _game(
          'a1',
          source: GameSource.gamebase,
          tourId: 'Tata Steel Masters 2026',
        ),
        '[Result "1-0"]\n\n1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0',
      )!;
      expect(item.eventLabel, 'Tata Steel Masters 2026');
    });

    test('a game with no move has nothing to watch', () {
      expect(
        feedWatchItem(
          _game('w1', status: GameStatus.ongoing),
          '[Event "Test Open 2026"]\n[Result "*"]\n\n*',
        ),
        isNull,
      );
      expect(feedWatchItem(_game('w1'), ''), isNull);
    });
  });

  group('No Spoilers on a Watch post', () {
    const pgn =
        '[Event "Test Open 2026"]\n[Result "1-0"]\n\n'
        '1. e4 {[%eval 0.3]} e5 {[%eval 0.3]} 2. Bc4 {[%eval 0.2]} '
        'Nc6 {[%eval 0.3]} 3. Qh5 {[%eval 0.1]} Nf6 {[%eval 9.0]} '
        '4. Qxf7# 1-0';

    test('hidden evaluation: no evals in the plies, no chart', () {
      final item = feedWatchItem(_game('s1'), pgn, hideEvaluation: true)!;
      expect(item.hideEvaluation, isTrue);
      expect(item.hasEvals, isFalse);
      expect(item.plies.any((p) => p.cp != null || p.mate != null), isFalse);
      // The result still shows: only the evaluation is held back.
      expect(item.result, '1-0');
      expect(feedResultStatus(item), GameStatus.whiteWins);
    });

    test('hidden result: no result, no "White wins", no fallen king', () {
      final item = feedWatchItem(_game('s2'), pgn, hideResult: true)!;
      expect(item.result, isNull);
      expect(feedResultStatus(item), GameStatus.unknown);
      expect(feedResultLabel(item), '');
      expect(
        item.plies.any((p) => p.moment?.type == FeedMomentType.gameEnd),
        isFalse,
      );
      // Share and Save still hand out the game as the board would.
      expect(item.game.pgn, pgn);
    });

    test('the PGN is cleaned only of what is hidden', () {
      expect(feedSpoilerFreePgn(pgn, evaluation: false, result: false), pgn);
      final clean = feedSpoilerFreePgn(pgn, evaluation: true, result: true);
      expect(clean.contains('%eval'), isFalse);
      expect(clean.contains('[Result "*"]'), isTrue);
      expect(clean.trim().endsWith('*'), isTrue);
      expect(clean.contains('Qxf7#'), isTrue);
    });
  });

  group('feedRecordedPgn', () {
    const recorded = '[Result "1-0"]\n\n1. e4 e5 2. Bc4 Nc6 1-0';
    test("moves the reader played past the game's end are not the game", () {
      expect(
        feedRecordedPgn(
          recorded,
          '[Result "1-0"]\n\n1. e4 e5 2. Bc4 Nc6 3. Qh5 *',
        ),
        recorded,
      );
    });
    test("a changed move, the same moves, or no recorded moves keep the "
        'board\'s', () {
      const changed = '[Result "*"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 *';
      expect(feedRecordedPgn(recorded, changed), changed);
      const same = '[Result "1-0"]\n\n1. e4 e5 2. Bc4 {!} Nc6 1-0';
      expect(feedRecordedPgn(recorded, same), same);
      const setUp = '[Result "*"]\n\n*';
      expect(feedRecordedPgn(setUp, changed), changed);
      expect(feedRecordedPgn(null, changed), changed);
    });
  });
}

// --------------------------------------------------------------- harness

const _pgn =
    '[Event "Test Open 2026"]\n[Result "1-0"]\n\n'
    '1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0';

GamesTourModel _game(
  String id, {
  GameStatus status = GameStatus.whiteWins,
  GameSource source = GameSource.supabase,
  String tourId = 'tour-1',
}) {
  PlayerCard player(String name, int rating) => PlayerCard(
    name: name,
    federation: '',
    title: 'GM',
    rating: rating,
    countryCode: '',
    team: null,
  );
  return GamesTourModel(
    gameId: id,
    source: source,
    whitePlayer: player('Carlsen, Magnus', 2830),
    blackPlayer: player('Nakamura, Hikaru', 2802),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-1',
    tourId: tourId,
    eco: 'C20',
    openingName: "King's Pawn Game",
  );
}
