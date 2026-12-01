import 'dart:convert';
import 'dart:io';

import 'package:chessever2/providers/player_backfill_provider.dart';
import 'package:chessever2/screens/chessboard/widgets/board_game_title_chip.dart';
import 'package:chessever2/screens/feed/models/feed_models.dart';
import 'package:chessever2/screens/feed/widgets/feed_format.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/player_profile/utils/player_menu_actions.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/providers/player_ratings_provider.dart';
import 'package:chessever2/screens/streaks/models/streak_models.dart';
import 'package:chessever2/screens/streaks/streak_player_screen.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/widgets/hub_tile_captions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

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

const _standing = PlayerStandingModel(
  countryCode: '',
  name: _side,
  score: 0,
  scoreChange: 0,
  hasRating: false,
  matchScore: '2.5/3',
);

void main() {
  tearDown(ConsultationPairRegistry.instance.clear);

  group('surname slots', () {
    test('board game title uses only pairs from the game\'s tour', () {
      expect(boardGameTitleLabel(_game()), 'IIfeld vs Bedny');
      _register();
      expect(
        boardGameTitleLabel(_game()),
        'Sarin & Ilfeld vs McShane & Bedny',
      );
      expect(
        boardGameTitleLabel(_game(tourId: _otherTour)),
        'IIfeld vs Bedny',
      );
    });

    test('Feed hub caption reads the pair short labels', () {
      expect(hubFeedCaption(_item(_game())), 'IIfeld vs Bedny');
      _register();
      expect(
        hubFeedCaption(_item(_game())),
        'Sarin & Ilfeld vs McShane & Bedny',
      );
      // The same strings in a tour without pairs stay as they were.
      expect(
        hubFeedCaption(_item(_game(tourId: _otherTour))),
        'IIfeld vs Bedny',
      );
      expect(
        hubFeedCaption(
          _item(_game(white: 'Carlsen, Magnus', black: 'Gukesh D')),
        ),
        'Carlsen vs Gukesh',
      );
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

  group('per-member profile actions', () {
    testWidgets('one row per member with a FIDE id, none without', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final pair = _fixture().lookup(_side)!;
      expect(
        consultationMemberProfileActions(
          context,
          pair,
        ).map((LibraryMenuAction a) => a.label),
        ["Open Nihal Sarin's profile", "Open Etan Ilfeld's profile"],
      );

      final partial = ConsultationPair.tryParse({
        'side': _side,
        'members': [
          {'name': 'Nihal Sarin', 'title': 'GM', 'fideId': 25092340},
          {'name': 'Etan Ilfeld'},
        ],
      })!;
      expect(
        consultationMemberProfileActions(context, partial).map((a) => a.label),
        ["Open Nihal Sarin's profile"],
      );

      final none = ConsultationPair.tryParse({
        'side': _side,
        'members': [
          {'name': 'Nihal Sarin', 'fideId': '4e5'},
          {'name': 'Etan Ilfeld'},
        ],
      })!;
      expect(consultationMemberProfileActions(context, none), isEmpty);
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

    Future<List<String>> backfillCalls(
      WidgetTester tester,
      ConsultationPair? pair,
    ) async {
      final calls = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backfilledStandingPlayerProvider.overrideWith((ref, player) async {
              calls.add(player.name);
              return player.copyWith(title: 'BACKFILLED');
            }),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                final player = watchBackfilledStandingPlayer(
                  ref,
                  _standing,
                  pair: pair,
                );
                return Text(player.title ?? 'none');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return calls;
    }

    testWidgets('a scorecard pair side is never backfilled', (tester) async {
      expect(await backfillCalls(tester, _fixture().lookup(_side)), isEmpty);
      expect(find.text('none'), findsOneWidget);
    });

    testWidgets('any other side is backfilled exactly as before', (
      tester,
    ) async {
      expect(await backfillCalls(tester, null), [_side]);
      expect(find.text('BACKFILLED'), findsOneWidget);
    });
  });
}
