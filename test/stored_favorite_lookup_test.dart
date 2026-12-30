import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/local_storage/favorite/favourate_standings_player_services.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/favorites_migration.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FavoritePlayer favorite({
    String? fideId,
    required String playerName,
    String? countryCode,
  }) {
    final now = DateTime.utc(2026, 1, 1);
    return FavoritePlayer(
      id: 'row-$playerName',
      userId: 'user',
      fideId: fideId,
      playerName: playerName,
      metadata: <String, dynamic>{
        if (countryCode != null) 'countryCode': countryCode,
      },
      createdAt: now,
      updatedAt: now,
    );
  }

  test('a player with and without the title in the name is one favourite', () {
    PlayerStandingModel player(String name, int? fideId) => PlayerStandingModel(
      name: name,
      countryCode: 'NOR',
      score: 2839,
      scoreChange: 0,
      matchScore: null,
      fideId: fideId,
    );
    final plain = player('Carlsen, Magnus', 1503014);
    expect(sameFavoritePlayer(plain, player('GM Carlsen, Magnus', 1503014)), isTrue);
    expect(sameFavoritePlayer(plain, player('Carlsen, Magnus', 42)), isFalse);
    expect(sameFavoritePlayer(plain, player('Carlsen, Magnus', null)), isTrue);

    final rows = <Map<String, dynamic>>[
      {'fide_id': '1503014', 'player_name': 'GM Carlsen, Magnus'},
      {'fide_id': '4100018', 'player_name': 'GM Kasparov, Garry'},
      {'fide_id': '4100018', 'player_name': 'Kasparov, Garry'},
      {'fide_id': null, 'player_name': 'Club Player'},
    ];
    expect(
      favoritesNotYetStored(rows, ['1503014']).map((row) => row['player_name']),
      ['GM Kasparov, Garry', 'Club Player'],
    );
  });

  test('a favorite’s story tells their own result, and only played games', () {
    final now = DateTime(2026, 12, 29, 21);
    PlayerCard card(String name, int id) => PlayerCard(
      name: name,
      federation: '',
      title: 'GM',
      rating: 2700,
      countryCode: '',
      team: null,
      fideId: id,
    );
    GamesTourModel game(
      String id,
      PlayerCard white,
      PlayerCard black,
      GameStatus status, {
      required int hour,
      bool moves = true,
    }) => GamesTourModel(
      gameId: id,
      whitePlayer: white,
      blackPlayer: black,
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: status,
      roundId: 'round-1',
      tourId: 'open',
      lastMove: moves ? 'e2e4' : null,
      lastMoveTime: DateTime(2026, 12, 29, hour),
    );
    final carlsen = card('Carlsen, Magnus', 1);
    final caruana = card('Caruana, Fabiano', 2);
    final games = [
      // Black won; then a no-show that must not become the news.
      game('a', caruana, carlsen, GameStatus.blackWins, hour: 18),
      game(
        'b',
        carlsen,
        card('Away, Player', 3),
        GameStatus.whiteWins,
        hour: 20,
        moves: false,
      ),
    ];
    final stories = buildFavoriteStories(
      players: [
        for (final p in [caruana, carlsen])
          StoryPlayer(name: p.name, fideId: p.fideId, rating: p.rating),
      ],
      gamesByPlayer: {
        for (final p in [caruana, carlsen])
          p.fideId!: [for (final g in games) ?StoryGame.of(g, p.fideId!)],
      },
      events: const {},
      isLive: (_) => false,
      now: now,
    );
    expect(
      [for (final s in stories) '${s.player.fullName}: ${s.line.text}'],
      [
        'Magnus Carlsen: Beat Caruana today',
        'Fabiano Caruana: Lost to Carlsen today',
      ],
    );
    expect(stories.first.games.single.game.gameId, 'a');
  });

  group('stored favourite lookup', () {
    test('matches on FIDE id when both sides have one', () {
      final favorites = [
        favorite(fideId: '1503014', playerName: 'Carlsen, Magnus'),
        favorite(fideId: '2020009', playerName: 'Firouzja, Alireza'),
      ];

      expect(
        storedFavoriteFor(
          favorites,
          fideId: '2020009',
          name: 'Alireza Firouzja',
        )?.playerName,
        'Firouzja, Alireza',
      );
    });

    test('a favourite with no FIDE id does not match every unrated player', () {
      // The regression this guards: comparing raw ids makes `null == null` a
      // hit, so one favourite stored without a FIDE id marked every
      // unidentified player in the standings as already followed.
      final favorites = [favorite(playerName: 'Some Local Player')];

      expect(
        storedFavoriteFor(favorites, fideId: null, name: 'Unrated Newcomer'),
        isNull,
      );
      expect(
        storedFavoriteFor(favorites, fideId: '', name: 'Unrated Newcomer'),
        isNull,
      );
    });

    test('falls back to the name when no FIDE id is available', () {
      final favorites = [favorite(playerName: 'Unrated Newcomer')];

      expect(
        storedFavoriteFor(
          favorites,
          fideId: null,
          name: '  unrated newcomer ',
        )?.playerName,
        'Unrated Newcomer',
      );
    });

    test('returns the stored row so removal can name it exactly', () {
      // The profile screen writes the raw profile name, the scorecard writes
      // the backfilled standings name. Removal matches on the stored
      // `player_name`, so the caller has to unfollow the row that exists.
      final favorites = [
        favorite(fideId: '1503014', playerName: 'Magnus Carlsen'),
      ];

      final stored = storedFavoriteFor(
        favorites,
        fideId: '1503014',
        name: 'Carlsen, Magnus',
      );

      expect(stored, isNotNull);
      expect(stored!.playerName, 'Magnus Carlsen');
    });

    test('an empty name with no FIDE id matches nothing', () {
      final favorites = [favorite(playerName: 'Magnus Carlsen')];

      expect(storedFavoriteFor(favorites, fideId: null, name: '  '), isNull);
    });

    test(
      'matches Last, First against First Last when FIDE ids are missing',
      () {
        final favorites = [
          favorite(fideId: '4168119', playerName: 'Nepomniachtchi, Ian'),
        ];

        expect(
          storedFavoriteFor(
            favorites,
            fideId: null,
            name: 'Ian Nepomniachtchi',
          )?.playerName,
          'Nepomniachtchi, Ian',
        );
      },
    );
  });

  group('event favourite roster matching', () {
    test(
      'counts a FID board player against a RUS favourite without a FIDE id on the board',
      () {
        final result = matchingEventFavoritePlayers(
          eventPlayers: [
            (name: 'Andreikin, Dmitry', fideId: null, federation: 'FID'),
            (name: 'Nakamura, Hikaru', fideId: 2016192, federation: 'USA'),
          ],
          favorites: [
            favorite(
              fideId: '4158814',
              playerName: 'Andreikin, Dmitry',
              countryCode: 'RUS',
            ),
          ],
        );

        expect(result.hasFavorites, isTrue);
        expect(result.count, 1);
      },
    );
  });
}
