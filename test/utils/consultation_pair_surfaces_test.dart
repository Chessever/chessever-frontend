import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/chessboard/widgets/board_game_title_chip.dart';
import 'package:chessever2/screens/feed/models/feed_models.dart';
import 'package:chessever2/screens/feed/widgets/feed_format.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/standings/providers/player_ratings_provider.dart';
import 'package:chessever2/screens/streaks/models/streak_models.dart';
import 'package:chessever2/screens/streaks/streak_player_screen.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/watch/core/watch_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// London Chess Classic 2026: Pro Biz Cup (tour `y4zMp0Kj`). The surfaces
/// that name a side by surname, the per-member profile actions, and the
/// by-name lookups a pair side must never make. Every 1v1 side, and every
/// side of a tour without pairs, keeps exactly what it had.
const _tourId = 'y4zMp0Kj';
const _otherTour = 'no-pairs-tour';
const _side = 'GM Nihal Sarin & Etan IIfeld';
const _opponent = 'GM Luke McShane & Yuri Bedny';

ConsultationPairs _fixture() => ConsultationPairs.parse(
  jsonDecode(
    File('test/fixtures/consultation_pairs_y4zMp0Kj.json').readAsStringSync(),
  ),
);

void _register() =>
    ConsultationPairRegistry.instance.record(_tourId, _fixture());

PlayerCard _side0(String name) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: 0,
  countryCode: '',
  team: null,
);

GamesTourModel _game({
  String tourId = _tourId,
  String white = _side,
  String black = _opponent,
  GameStatus status = GameStatus.whiteWins,
}) => GamesTourModel(
  gameId: 'probiz-1',
  source: GameSource.supabase,
  whitePlayer: _side0(white),
  blackPlayer: _side0(black),
  whiteTimeDisplay: '--:--',
  blackTimeDisplay: '--:--',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: status,
  roundId: 'r1',
  tourId: tourId,
);

FeedItem _item(GamesTourModel game) =>
    FeedItem(game: game, plies: const [], reason: '');

void main() {
  // FIDE writes Gukesh and Praggnanandhaa like this. Chips and titles called
  // them "D" and "R".
  test('an initial at the end never stands for the name', () {
    for (final (name, short) in const [
      ('Gukesh D', 'Gukesh'),
      ('Praggnanandhaa R.', 'Praggnanandhaa'),
      ('Narayanan S L', 'Narayanan'),
      ('Magnus Carlsen', 'Carlsen'),
      ('So, Wesley', 'So'),
    ]) {
      expect(boardGameTitleLastName(name), short);
      expect(feedSurname(name), short);
    }
    expect(watchShortName('Gukesh D'), 'Gukesh D');
    expect(watchShortName('Magnus Carlsen'), 'M. Carlsen');
  });

  tearDown(ConsultationPairRegistry.instance.clear);

  group('surname slots', () {
    test('board game title uses only pairs from the game\'s tour', () {
      expect(boardGameTitleLabel(_game()), 'IIfeld vs Bedny');
      _register();
      expect(boardGameTitleLabel(_game()), 'Sarin & Ilfeld vs McShane & Bedny');
      expect(boardGameTitleLabel(_game(tourId: _otherTour)), 'IIfeld vs Bedny');
    });

    test('Feed result line names the winning pair', () {
      expect(feedResultDetail(_item(_game())), 'IIfeld wins');
      _register();
      expect(feedResultDetail(_item(_game())), 'Sarin & Ilfeld wins');
      expect(
        feedResultDetail(_item(_game(status: GameStatus.blackWins))),
        'McShane & Bedny wins',
      );
      expect(feedResultDetail(_item(_game(tourId: _otherTour))), 'IIfeld wins');
    });

    test('a game pin is titled by the pair short labels', () {
      expect(gameSpaceShortcutDraft(_game())!.title, 'IIfeld – Bedny');
      _register();
      expect(
        gameSpaceShortcutDraft(_game())!.title,
        'Sarin & Ilfeld – McShane & Bedny',
      );
      expect(
        gameSpaceShortcutDraft(_game(tourId: _otherTour))!.title,
        'IIfeld – Bedny',
      );
      // The pin's identity is the game, never the label.
      expect(gameSpaceShortcutDraft(_game())!.targetId, _game().likeId);
    });

    test('a streak game pin names a pair opponent by its short label', () {
      SpaceShortcut draft() => streakGameSpaceDraft(
        const StreakGame(
          gameId: 'g1',
          result: 'win',
          color: 'white',
          opponentName: _side,
          tourId: _tourId,
        ),
        player: const PlayerStreaks(fideId: 1503014, name: 'Magnus Carlsen'),
        timeClass: StreakTimeClass.standard,
      )!;
      expect(draft().title, 'Carlsen – IIfeld');
      _register();
      final pinned = draft();
      expect(pinned.title, 'Carlsen – Sarin & Ilfeld');
      // The stored side keeps the raw feed string.
      expect(pinned.params['black'], _side);
    });
  });

  group('no by-name lookup for a pair side', () {
    test('rating sources search by name unless told not to', () {
      _register();
      // The flag, not the registry, decides: a pair string in a tour
      // without pairs is still searched exactly as before.
      expect(ratingLookupName(_side), 'Nihal Sarin & Etan IIfeld');
      expect(ratingLookupName('GM Magnus Carlsen'), 'Magnus Carlsen');
      expect(ratingLookupName(_side, searchByName: false), isEmpty);
      expect(
        const AllRatingsRequest(playerName: _side),
        const AllRatingsRequest(playerName: _side, searchByName: true),
      );
      expect(
        const AllRatingsRequest(playerName: _side) ==
            const AllRatingsRequest(playerName: _side, searchByName: false),
        isFalse,
      );
      expect(
        const UnifiedRatingRequest(
              playerName: _side,
              timeControlType: 'rapid',
            ) ==
            const UnifiedRatingRequest(
              playerName: _side,
              timeControlType: 'rapid',
              searchByName: false,
            ),
        isFalse,
      );
    });
  });
}
