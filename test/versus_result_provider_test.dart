import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _pair = VersusPair(
  VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
  VersusSide.player(fideId: 4100018, name: 'Kasparov, Garry'),
);
const _a = '55555555-5555-4555-8555-555555555555';
const _b = '66666666-6666-4666-8666-666666666666';

Map<String, dynamic> _row(String id, int year, {bool draw = false}) => {
  'id': id,
  'date': '$year-01-01',
  'event': 'Rapid',
  'white': 'Kasparov, Garry',
  'black': 'Carlsen, Magnus',
  'whiteFideId': '4100018',
  'blackFideId': '1503014',
  'result': draw ? 'D' : 'W',
  'outcome': draw ? 'draw' : 'loss',
  'color': 'black',
};

class _Broadcasts extends Fake implements GameRepository {
  _Broadcasts(this.count, {this.rounds});
  final int? count;

  /// The hour each game's round started on one day, when it matters.
  final List<int>? rounds;

  @override
  Future<({List<Games> games, int rawFetched})> getHeadToHeadGamesPage({
    required List<int> fideIds,
    required int limit,
    required int offset,
  }) async {
    expect(fideIds, [1503014, 4100018]);
    if (count == null) throw StateError('broadcast unavailable');
    final games = [
      for (var i = 0; i < count!; i++)
        Games(
          id: 'broadcast-$i',
          roundId: 'r',
          roundSlug: 'round',
          tourId: 't',
          tourSlug: 'event',
          status: '1-0',
          lastMove: 'e2e4',
          gameDay: rounds == null ? null : DateTime(2026, 12, 30),
          dayPlace: rounds == null
              ? null
              : DayPlace(roundStart: DateTime.utc(2026, 12, 30, rounds![i])),
          players: [
            for (final side in [_pair.a, _pair.b])
              Player(
                name: side.name,
                fideId: side.fideId!,
                title: 'GM',
                fed: '',
                rating: 0,
                clock: 0,
                team: '',
              ),
          ],
        ),
    ];
    return (games: games, rawFetched: games.length);
  }
}

Future<VersusResult> _match({
  required List<List<Map<String, dynamic>>>? archivePages,
  required int? broadcasts,
  List<int>? rounds,
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        final query = request.queryParameters;
        if (request.uri.path == '/api/player') {
          final left = query['fideId'] == _pair.a.id;
          handler.resolve(
            Response(
              requestOptions: request,
              data: {
                'data': [
                  {
                    'id': left ? _a : _b,
                    'fideId': query['fideId'],
                    'name': left ? _pair.a.name : _pair.b.name,
                    'gender': 'MALE',
                    'fed': left ? 'NOR' : 'RUS',
                  },
                ],
              },
            ),
          );
          return;
        }
        expect(request.uri.path, '/api/player/$_a/games');
        expect(query['opponentId'], _b);
        if (archivePages == null) {
          handler.reject(DioException(requestOptions: request));
          return;
        }
        final page = query['pageNumber'] as int;
        handler.resolve(
          Response(
            requestOptions: request,
            data: {
              'data': archivePages[page],
              'metadata': {'hasMore': page + 1 < archivePages.length},
            },
          ),
        );
      },
    ),
  );
  final container = ProviderContainer(
    overrides: [
      gamebaseRepositoryProvider.overrideWithValue(
        GamebaseRepository(
          dio,
          baseUrl: 'https://example.invalid',
          apiKey: 'fixture',
        ),
      ),
      gameRepositoryProvider.overrideWithValue(
        _Broadcasts(broadcasts, rounds: rounds),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container.read(versusResultProvider(_pair).future);
}

void main() {
  final archive = [
    [_row('9lx', 2020, draw: true), _row('rapid-1', 2004)],
    [
      _row('rapid-1', 2004),
      _row('rapid-2', 2004, draw: true),
      _row('blitz', 2004),
    ],
  ];
  test('archive-only meetings have a card for every scored game', () async {
    final match = await _match(archivePages: archive, broadcasts: 0);
    expect(match.games.map((g) => g.gameId), [
      '9lx',
      'rapid-1',
      'rapid-2',
      'blitz',
    ]);
    expect(match.score.total.aPoints, 1);
    expect(match.score.total.bPoints, 3);
    expect(match.games.every(shouldHydrateGamebaseCard), isTrue);
    final filtered = match.narrowed(
      _pair,
      VersusNarrowing(filter: GameFilter(), query: '2004'),
    );
    expect(filtered.games.map((g) => g.gameId).toSet(), filtered.score.counted);
    expect(filtered.games, hasLength(3));
  });

  test('the larger source supplies both score and cards', () async {
    final moreArchive = await _match(archivePages: archive, broadcasts: 1);
    expect(moreArchive.games, hasLength(4));
    expect(moreArchive.games.first.source, GameSource.gamebase);
    final moreBroadcast = await _match(archivePages: archive, broadcasts: 5);
    expect(moreBroadcast.games, hasLength(5));
    expect(moreBroadcast.score.total.aWins, 5);
    expect(moreBroadcast.games.first.source, GameSource.supabase);
  });

  test('the games of one day go from the newest round back', () async {
    final match = await _match(
      archivePages: [[]],
      broadcasts: 3,
      rounds: [16, 13, 17],
    );
    expect(match.games.map((g) => g.gameId), [
      'broadcast-2',
      'broadcast-0',
      'broadcast-1',
    ]);
  });

  test('either service can supply games if the other fails', () async {
    expect(
      (await _match(archivePages: archive, broadcasts: null)).games,
      hasLength(4),
    );
    expect(
      (await _match(archivePages: null, broadcasts: 2)).games,
      hasLength(2),
    );
  });

  test('an unavailable source does not establish an empty matchup', () async {
    await expectLater(
      _match(archivePages: null, broadcasts: 0),
      throwsA(isA<DioException>()),
    );
    await expectLater(
      _match(archivePages: [[]], broadcasts: null),
      throwsStateError,
    );
    expect((await _match(archivePages: [[]], broadcasts: 0)).games, isEmpty);
  });

  test('reversed pair reuses canonical cache and flips orientation', () async {
    var playerLookups = 0;
    var archiveFetches = 0;
    final dio = Dio();
    const cId = '77777777-7777-4777-8777-777777777777';
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          if (request.uri.path == '/api/player') {
            playerLookups++;
            final fideId = request.queryParameters['fideId'] as String;
            final id = switch (fideId) {
              '1503014' => _a,
              '4100018' => _b,
              _ => cId,
            };
            handler.resolve(
              Response(
                requestOptions: request,
                data: {
                  'data': [
                    {
                      'id': id,
                      'fideId': fideId,
                      'name': 'P$fideId',
                      'gender': 'MALE',
                      'fed': 'NOR',
                    },
                  ],
                },
              ),
            );
            return;
          }
          archiveFetches++;
          handler.resolve(
            Response(
              requestOptions: request,
              data: {
                'data': [_row('g1', 2024)],
                'metadata': {'hasMore': false},
              },
            ),
          );
        },
      ),
    );
    final container = ProviderContainer(
      overrides: [
        gamebaseRepositoryProvider.overrideWithValue(
          GamebaseRepository(
            dio,
            baseUrl: 'https://example.invalid',
            apiKey: 'fixture',
          ),
        ),
        gameRepositoryProvider.overrideWithValue(_Broadcasts(0)),
      ],
    );
    addTearDown(container.dispose);

    final forward = await container.read(versusResultProvider(_pair).future);
    expect(forward.score.total.bWins, 1);
    expect(forward.score.aAsBlack.bWins, 1);
    expect(playerLookups, 2);
    expect(archiveFetches, 1);

    final reversedPair = VersusPair(_pair.b, _pair.a);
    final reversed = await container.read(
      versusResultProvider(reversedPair).future,
    );
    expect(reversed.score.total.aWins, 1);
    expect(reversed.score.total.bWins, 0);
    expect(reversed.score.aAsWhite.aWins, 1);
    expect(reversed.score.byPool['rapid']?.aWins, 1);
    expect(playerLookups, 2);
    expect(archiveFetches, 1);

    // Narrowing on the flipped result keeps oriented archive rows.
    final narrowed = reversed.narrowed(
      reversedPair,
      VersusNarrowing(filter: GameFilter(color: GameColorFilter.white)),
    );
    expect(narrowed.score.total.aWins, 1);
    expect(narrowed.games, hasLength(1));

    // A second matchup sharing player A reuses player A's cached Gamebase id.
    const thirdPair = VersusPair(
      VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
      VersusSide.player(fideId: 5000017, name: 'Anand, Viswanathan'),
    );
    await container.read(versusResultProvider(thirdPair).future);
    expect(playerLookups, 3);
    expect(archiveFetches, 2);
  });
}
