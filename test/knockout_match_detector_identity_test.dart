import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('KnockoutMatchDetector participant identity', () {
    test('groups legs by FIDE ids despite title and case changes', () {
      final matches = KnockoutMatchDetector.groupByMatches([
        _game(
          id: 'g1',
          white: _player('GM Alpha Player', fideId: 11),
          black: _player('Beta Player', fideId: 22),
          slug: 'game-1',
        ),
        _game(
          id: 'g2',
          white: _player('beta player', fideId: 22),
          black: _player('ALPHA PLAYER', fideId: 11),
          slug: 'game-2',
        ),
      ]);

      expect(matches, hasLength(1));
      expect(matches.values.single.map((game) => game.gameId), ['g1', 'g2']);
      expect(matches.keys.single, 'fide:11|fide:22');
    });

    test('does not create repeatable matchups from placeholder players', () {
      final games = [
        _game(
          id: 'g1',
          white: _player('?'),
          black: _player('TBD'),
          slug: 'game-1',
        ),
        _game(
          id: 'g2',
          white: _player('Unknown Player'),
          black: _player('TBA'),
          slug: 'game-2',
        ),
        _game(
          id: 'g3',
          white: _player('?'),
          black: _player('TBD'),
          slug: 'game-1',
        ),
        _game(
          id: 'g4',
          white: _player('Unknown Player'),
          black: _player('TBA'),
          slug: 'game-2',
        ),
      ];

      expect(KnockoutMatchDetector.groupByMatches(games), isEmpty);
      expect(KnockoutMatchDetector.isKnockoutMatchFormat(games), isFalse);
    });

    test('detects replay games appended to one source round', () {
      final alpha = _player('Alpha', fideId: 11);
      final beta = _player('Beta', fideId: 22);
      final gamma = _player('Gamma', fideId: 33);
      final delta = _player('Delta', fideId: 44);
      final games = [
        _game(
          id: 'board-1',
          white: alpha,
          black: beta,
          slug: 'lower-round-1',
          roundId: 'source-round',
          boardNr: 1,
        ),
        _game(
          id: 'board-2',
          white: gamma,
          black: delta,
          slug: 'lower-round-1',
          roundId: 'source-round',
          boardNr: 2,
        ),
        _game(
          id: 'board-3',
          white: beta,
          black: alpha,
          slug: 'lower-round-1',
          roundId: 'source-round',
          boardNr: 3,
        ),
      ];

      expect(
        KnockoutMatchDetector.hasRepeatedMatchupInSingleSourceRound(
          isKnockoutTournament: true,
          games: games,
        ),
        isTrue,
      );
      expect(
        KnockoutMatchDetector.hasRepeatedMatchupInSingleSourceRound(
          isKnockoutTournament: false,
          games: games,
        ),
        isFalse,
        reason: 'ordinary tournament formats must retain board order',
      );
    });
  });

  // Speed Chess Championship XI, Round of 16 (round 60IswAYI): all eight
  // matches in one round file, game 1 of each created up front as a 0-move
  // shell, then game 2, ... `board_nr` follows the file and is renumbered.
  group('match-play rounds', () {
    final nakamura = _player('Nakamura, Hikaru', fideId: 2016192);
    final erdogmus = _player('Erdogmus, Yagiz Kaan', fideId: 44599790);
    final carlsen = _player('Carlsen, Magnus', fideId: 1503014);
    final movahed = _player('Movahed, Sina', fideId: 42520835);

    test('a repeated pairing inside one knockout source round is match '
        'play', () {
      final games = [
        _game(
          id: 'g1',
          white: nakamura,
          black: erdogmus,
          slug: 'round-of-16',
          roundId: '60IswAYI',
          boardNr: 1,
        ),
        _game(
          id: 'c1',
          white: carlsen,
          black: movahed,
          slug: 'round-of-16',
          roundId: '60IswAYI',
          boardNr: 2,
        ),
        _game(
          id: 'g2',
          white: erdogmus,
          black: nakamura,
          slug: 'round-of-16',
          roundId: '60IswAYI',
          boardNr: 3,
        ),
      ];

      expect(
        KnockoutMatchDetector.isMatchPlayRound(
          isKnockoutTournament: true,
          games: games,
        ),
        isTrue,
      );
      expect(
        KnockoutMatchDetector.isMatchPlayRound(
          isKnockoutTournament: false,
          games: games,
        ),
        isFalse,
        reason: 'only knockout events are match play',
      );
    });

    test('legs in separate source rounds are not match play', () {
      // World Cup shape: game 1 and game 2 are rounds of their own.
      final games = [
        _game(
          id: 'leg-1',
          white: nakamura,
          black: erdogmus,
          slug: 'game-1',
          roundId: 'round-game-1',
        ),
        _game(
          id: 'leg-2',
          white: erdogmus,
          black: nakamura,
          slug: 'game-2',
          roundId: 'round-game-2',
        ),
        _game(
          id: 'other',
          white: carlsen,
          black: movahed,
          slug: 'game-1',
          roundId: 'round-game-1',
        ),
      ];

      expect(
        KnockoutMatchDetector.isMatchPlayRound(
          isKnockoutTournament: true,
          games: games,
        ),
        isFalse,
      );
    });

    test('game index decides chronology over renumbered boards', () {
      final ordered = KnockoutMatchDetector.orderMatchPlayGamesChronologically([
        _game(
          id: 'game-2',
          white: erdogmus,
          black: nakamura,
          slug: 'r16',
          boardNr: 13,
          pgn: _pgn(round: '01.02'),
        ),
        // Inserted mid-file: the newest game holds the lowest board number.
        _game(
          id: 'game-3',
          white: nakamura,
          black: erdogmus,
          slug: 'r16',
          boardNr: 2,
          status: GameStatus.ongoing,
          pgn: _pgn(round: '01.03'),
        ),
        _game(
          id: 'game-1',
          white: nakamura,
          black: erdogmus,
          slug: 'r16',
          boardNr: 1,
          pgn: _pgn(round: '01.01'),
        ),
      ]);

      expect(ordered.map((game) => game.gameId), [
        'game-1',
        'game-2',
        'game-3',
      ]);
    });

    group('which matches are match play', () {
      GamesTourModel leg(
        String id,
        PlayerCard white,
        PlayerCard black,
        String roundId,
      ) => _game(
        id: id,
        white: white,
        black: black,
        slug: roundId,
        roundId: roundId,
      );
      final so = _player('So, Wesley', fideId: 5202213);
      final pragg = _player('Praggnanandhaa R', fideId: 25059530);

      test('every match of a shared round file, shells included', () {
        // Only Nakamura-Erdogmus has a second game so far.
        final keys = KnockoutMatchDetector.matchPlayMatchKeys(
          isKnockoutTournament: true,
          games: [
            leg('g1', nakamura, erdogmus, '60IswAYI'),
            leg('c1', carlsen, movahed, '60IswAYI'),
            leg('s1', so, pragg, '60IswAYI'),
            leg('g2', erdogmus, nakamura, '60IswAYI'),
          ],
        );
        expect(keys, hasLength(3));
      });
    });

    test('a 0-move shell is neither live nor a played time', () {
      final shell = _game(
        id: 'shell',
        white: carlsen,
        black: movahed,
        slug: 'r16',
        status: GameStatus.ongoing,
        lastMoveTime: DateTime.utc(2026, 11, 16),
      );
      final live = _game(
        id: 'live',
        white: erdogmus,
        black: nakamura,
        slug: 'r16',
        status: GameStatus.ongoing,
        lastMove: 'e2e4',
        lastMoveTime: DateTime.utc(2026, 11, 16, 17, 20),
      );

      expect(KnockoutMatchDetector.isMatchPlayGameLive(shell), isFalse);
      expect(KnockoutMatchDetector.isMatchPlayGameLive(live), isTrue);
      MatchHeaderModel match(GamesTourModel game) => MatchHeaderModel(
        matchKey: 'm',
        player1: 'A',
        player2: 'B',
        player1Score: 0,
        player2Score: 0,
        games: [game],
        roundName: 'r16',
        isComplete: false,
        isMatchPlay: true,
      );
      final now = _game(
        id: 'now',
        white: erdogmus,
        black: nakamura,
        slug: 'r16',
        status: GameStatus.ongoing,
        lastMove: 'e2e4',
        lastMoveTime: DateTime.now(),
      );
      expect(match(now).hasLiveGame, isTrue);
      expect(match(live).hasLiveGame, isFalse, reason: 'left open for weeks');
      expect(KnockoutMatchDetector.matchPlayRecency([shell]), isNull);
      expect(
        KnockoutMatchDetector.matchPlayRecency([shell, live]),
        DateTime.utc(2026, 11, 16, 17, 20),
      );
    });
  });
}

String _pgn({required String round, String? board}) => [
  '[Event "Speed Chess Championship 2026"]',
  '[Round "$round"]',
  if (board != null) '[Board "$board"]',
  '[White "A"]',
  '[Black "B"]',
  '',
  '*',
].join('\n');

GamesTourModel _game({
  required String id,
  required PlayerCard white,
  required PlayerCard black,
  required String slug,
  String? roundId,
  int? boardNr,
  DateTime? lastMoveTime,
  GameStatus status = GameStatus.draw,
  String? lastMove,
  String? pgn,
}) => GamesTourModel(
  gameId: id,
  whitePlayer: white,
  blackPlayer: black,
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  // Clocks stay positive so a live game is never read as lost on time.
  whiteClockSeconds: lastMove == null ? null : 300,
  blackClockSeconds: lastMove == null ? null : 300,
  gameStatus: status,
  roundId: roundId ?? slug,
  roundSlug: slug,
  tourId: 'tour',
  boardNr: boardNr,
  lastMoveTime: lastMoveTime,
  lastMove: lastMove,
  pgn: pgn,
);

PlayerCard _player(String name, {int? fideId}) => PlayerCard(
  name: name,
  federation: 'FIDE',
  title: '',
  rating: 2500,
  countryCode: 'FIDE',
  team: null,
  fideId: fideId,
);
