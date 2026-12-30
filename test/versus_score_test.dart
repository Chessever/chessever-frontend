import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_provider.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerCard _player(int fideId, String fed) => PlayerCard(
  name: 'P$fideId',
  federation: fed,
  title: 'GM',
  rating: 2700,
  countryCode: fed,
  team: null,
  fideId: fideId,
);

const _played =
    'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';

GamesTourModel _game(
  String id, {
  required PlayerCard white,
  required PlayerCard black,
  required GameStatus status,
  String? fen = _played,
  String? lastMove = 'b8c6',
  String? timeControl = 'standard',
  DateTime? day,
  DateTime? dateStart,
  GameSource source = GameSource.supabase,
}) => GamesTourModel(
  gameId: id,
  gameDay: day,
  dateStart: dateStart,
  source: source,
  whitePlayer: white,
  blackPlayer: black,
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: status,
  roundId: 'r',
  tourId: 't',
  fen: fen,
  lastMove: lastMove,
  timeControl: timeControl,
);

void main() {
  archiveFixture();
  formatRules();
  final carlsen = _player(1503014, 'NOR');
  final caruana = _player(2020009, 'USA');
  final pair = VersusPair(
    const VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
    const VersusSide.player(fideId: 2020009, name: 'Caruana, Fabiano'),
  );

  test('scores from side A, by colour and by FIDE list', () {
    final score = VersusScore.of(pair, [
      _game('1', white: carlsen, black: caruana, status: GameStatus.whiteWins),
      _game('2', white: caruana, black: carlsen, status: GameStatus.whiteWins),
      _game('3', white: caruana, black: carlsen, status: GameStatus.draw),
      _game(
        '4',
        white: carlsen,
        black: caruana,
        status: GameStatus.blackWins,
        timeControl: 'blitz',
      ),
      _game('5', white: caruana, black: carlsen, status: GameStatus.blackWins),
    ]);
    expect(score.total.aWins, 2);
    expect(score.total.draws, 1);
    expect(score.total.bWins, 2);
    expect(score.total.aPoints, 2.5);
    expect(versusPoints(score.total.aPoints), '2.5');
    expect(score.aAsWhite.aWins, 1);
    expect(score.aAsWhite.bWins, 1);
    expect(score.aAsBlack.aWins, 1);
    expect(score.aAsBlack.draws, 1);
    expect(score.aAsBlack.bWins, 1);
    expect(score.byPool['blitz']?.games, 1);
    expect(score.byPool['standard']?.games, 4);
  });

  test('a late archive gets the newer games on top, each once', () {
    VersusArchiveGame archived(String id, String date, String outcome) =>
        VersusArchiveGame.fromRow({
          'id': id,
          'date': date,
          'event': 'Norway Chess',
          'white': 'Carlsen, Magnus',
          'black': 'Caruana, Fabiano',
          'whiteFideId': '1503014',
          'blackFideId': '2020009',
          'result': outcome == 'win' ? 'W' : 'D',
          'outcome': outcome,
          'color': 'white',
        })!;
    GamesTourModel live(String id, GameStatus status, DateTime day) =>
        _game(id, white: carlsen, black: caruana, status: status, day: day);
    // The second one carries its event's first day.
    final archive = [
      archived('a1', '2026-05-01', 'draw'),
      archived('a2', '2026-06-01', 'win'),
    ];
    final loaded = VersusResult.archiveWith(pair, archive, [
      live('same', GameStatus.draw, DateTime(2026, 5, 2)),
      live('same-event', GameStatus.whiteWins, DateTime(2026, 6, 9)),
      live('new', GameStatus.whiteWins, DateTime(2026, 7, 20)),
    ]);
    expect(loaded.score.total.aWins, 2);
    expect(loaded.score.total.draws, 1);
    expect(loaded.games.first.gameId, 'new');

    // A match on screen: its games count as they finish, and only once.
    final event = [
      live('new', GameStatus.whiteWins, DateTime(2026, 7, 20)),
      live('g2', GameStatus.draw, DateTime(2026, 7, 20)),
      live('g3', GameStatus.draw, DateTime(2026, 7, 20)),
    ];
    final shown = loaded.withEventGames(pair, event);
    expect(shown.score.total.games, 5);
    expect(shown.score.total.draws, 3);
    final again = shown.withEventGames(pair, event);
    expect(again.score.total.games, 5);
    expect(again.games, hasLength(5));
  });

  test('games in play, forfeits and no-move results are not scored', () {
    final score = VersusScore.of(pair, [
      _game('live', white: carlsen, black: caruana, status: GameStatus.ongoing),
      _game(
        'forfeit',
        white: carlsen,
        black: caruana,
        status: GameStatus.whiteWins,
        fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        lastMove: null,
      ),
      _game('ok', white: carlsen, black: caruana, status: GameStatus.draw),
      // The same row twice counts once.
      _game('ok', white: carlsen, black: caruana, status: GameStatus.draw),
    ]);
    expect(score.total.games, 1);
    expect(score.counted, {'ok'});
  });

  test('half points are written as chess writes them', () {
    expect(versusPoints(0), '0');
    expect(versusPoints(0.5), '0.5');
    expect(versusPoints(3), '3');
    expect(versusPoints(5.5), '5.5');
  });

  test('same-day blitz games and recent out-of-order events are kept', () {
    VersusArchiveGame archived(
      String id,
      String date,
      String outcome, {
      String tc = 'BLITZ',
    }) => VersusArchiveGame.fromRow({
      'id': id,
      'date': date,
      'event': tc == 'BLITZ' ? 'World Blitz' : 'Open',
      'timeControl': tc,
      'white': 'Carlsen, Magnus',
      'black': 'Caruana, Fabiano',
      'whiteFideId': '1503014',
      'blackFideId': '2020009',
      'result': outcome == 'win' ? 'W' : outcome == 'draw' ? 'D' : 'L',
      'outcome': outcome,
      'color': 'white',
    })!;

    final archive = [
      archived('a1', '2026-12-30', 'win'),
      archived('a-other-event', '2026-12-28', 'loss', tc: 'STANDARD'),
    ];
    final broadcasts = [
      // Same game as a1 (consumed by pass 1).
      _game(
        'b1',
        white: carlsen,
        black: caruana,
        status: GameStatus.whiteWins,
        timeControl: 'blitz',
        day: DateTime.utc(2026, 12, 30),
      ),
      // Later same-day blitz games must NOT be dropped by day.isAfter(newest).
      _game(
        'b2',
        white: carlsen,
        black: caruana,
        status: GameStatus.draw,
        timeControl: 'blitz',
        day: DateTime.utc(2026, 12, 30),
      ),
      _game(
        'b3',
        white: carlsen,
        black: caruana,
        status: GameStatus.blackWins,
        timeControl: 'blitz',
        day: DateTime.utc(2026, 12, 30),
      ),
      // Out-of-order recent event within 14 days must be preserved.
      _game(
        'b-prev',
        white: carlsen,
        black: caruana,
        status: GameStatus.whiteWins,
        timeControl: 'rapid',
        day: DateTime.utc(2026, 12, 26),
      ),
    ];
    final fresh = versusGamesNotInArchive(pair, archive, broadcasts);
    expect(fresh.map((g) => g.gameId), ['b2', 'b3', 'b-prev']);
  });

  test('versusPlayedOn keeps multi-month league dates and drops replays', () {
    final league = _game(
      'league',
      white: carlsen,
      black: caruana,
      status: GameStatus.draw,
      dateStart: DateTime.utc(2026, 1, 1),
      day: DateTime.utc(2026, 5, 1),
    );
    expect(versusPlayedOn(league), DateTime.utc(2026, 5, 1));

    final replayedOld = _game(
      'old-replay',
      white: carlsen,
      black: caruana,
      status: GameStatus.draw,
      dateStart: DateTime.utc(2026, 5, 1),
      day: DateTime.utc(2026, 2, 1),
    );
    expect(versusPlayedOn(replayedOld), isNull);

    final farAfter = _game(
      'far-after',
      white: carlsen,
      black: caruana,
      status: GameStatus.draw,
      dateStart: DateTime.utc(2025, 1, 1),
      day: DateTime.utc(2026, 5, 1),
    );
    expect(versusPlayedOn(farAfter), isNull);
  });

  test('HeadToHeadHistory never cites the on-screen archived game as last', () {
    final onScreen = _game(
      'sup-1',
      white: carlsen,
      black: caruana,
      status: GameStatus.whiteWins,
      day: DateTime.utc(2025, 5, 30, 17),
    );
    final archivedSame = _game(
      'gb-1',
      white: carlsen,
      black: caruana,
      status: GameStatus.whiteWins,
      day: DateTime.utc(2025, 5, 30),
      source: GameSource.gamebase,
    );
    final archivedPrior = _game(
      'gb-0',
      white: caruana,
      black: carlsen,
      status: GameStatus.whiteWins,
      day: DateTime.utc(2024, 11, 10),
      source: GameSource.gamebase,
    );
    final history = HeadToHeadHistory.of(
      pair,
      score: VersusScore.of(pair, [archivedSame, archivedPrior]),
      games: [archivedSame, archivedPrior],
      event: [EventRound(game: onScreen, meWhite: true)],
      shown: const [],
    );
    expect(history.last?.day, DateTime.utc(2024, 11, 10));
    expect(history.last?.points, 0);
  });
}

/// Carlsen vs Caruana as the archive held it on 2 Dec 2026: 245 games. The
/// archive's own buckets said 114 classical, Chess960 and rapid events
/// included; over the board, standard chess only, they have 61.
void archiveFixture() {
  group('Carlsen vs Caruana in the archive', () {
    final rows =
        (jsonDecode(
                  File(
                    'test/fixtures/versus_carlsen_caruana_archive.json',
                  ).readAsStringSync(),
                )
                as List)
            .cast<Map<String, dynamic>>();
    final games = versusArchiveGames(rows);
    final score = versusScoreOfArchive(games);

    String record(VersusTally? t) => '+${t?.aWins} =${t?.draws} -${t?.bWins}';

    test('every game, and the split by format', () {
      expect(score.total.games, 245);
      expect(record(score.total), '+112 =93 -40');
      expect(score.byPool['standard']?.games, 61);
      expect(record(score.byPool['standard']), '+15 =40 -6');
      expect(score.byPool.values.fold<int>(0, (n, t) => n + t.games), 245);
      expect(score.aAsWhite.games + score.aAsBlack.games, 245);
    });

    test('a Classical filter scores the 61 over the board', () {
      final classical = VersusNarrowing(
        filter: GameFilter(timeControl: GameTimeControlFilter.classical),
      );
      final narrowed = versusScoreOfArchive(games.where(classical.archive));
      expect(narrowed.total.games, 61);
    });

    test('Chess960 is left out until it is added', () {
      VersusScore of(GameFilter filter) => versusScoreOfArchive(
        games.where(VersusNarrowing(filter: filter).archive),
      );
      final regular = of(GameFilter());
      expect(regular.total.games, 220);
      expect(regular.byPool.containsKey('freestyle'), isFalse);
      expect(of(GameFilter(addChess960: true)).total.games, 245);
      expect(score.chess960.games, 25);
    });

    test('Online and Over the board share the games between them', () {
      int count(GameFilter filter) =>
          games.where(VersusNarrowing(filter: filter).archive).length;
      final online = GameFilter(online: GameOnlineFilter.online);
      final board = GameFilter(online: GameOnlineFilter.otb);
      // 26 of them came through a broadcast, which the archive took for
      // games over the board.
      expect(count(online.copyWith(addChess960: true)), 91);
      expect(count(board.copyWith(addChess960: true)), 154);
      expect(
        count(online.copyWith(timeControl: GameTimeControlFilter.classical)),
        0,
      );
    });

    test('a search narrows to the events it names', () {
      final wch = versusScoreOfArchive(
        games.where(
          VersusNarrowing(filter: GameFilter(), query: 'WCh 2018').archive,
        ),
      );
      expect(record(wch.total), '+3 =12 -0'); // with the rapid tiebreak
    });
  });
}

void formatRules() {
  test('a game relayed by Lichess is online only when its event is', () {
    bool online(String event, {String? location}) =>
        GamesTourModel.fromGameIndex(
          Games.fromJson({
            'id': 'g',
            'round_id': 'r',
            'round_slug': 'round-1',
            'tour_id': 't',
            'tour_slug': 'event',
            'lichess_id': 'abcdefgh',
            'status': '1-0',
            'players': [
              {'name': 'Carlsen, Magnus', 'fideId': 1503014},
              {'name': 'Caruana, Fabiano', 'fideId': 2020009},
            ],
            'tours': {'section_name': event, 'location': location},
          }),
        ).isOnline;
    expect(online('FIDE World Championship 2026', location: 'Geneva'), isFalse);
    expect(online('Norway Chess 2023'), isFalse);
    expect(online('Titled Tuesday March 10 2026'), isTrue);
    expect(online('Chessable Masters | Division 1'), isTrue);
    expect(online('Champions Chess Tour Finals 2023'), isFalse);
    expect(online("Setmana Catalana de l'Esport"), isFalse);
  });

  test('archive formats from production event names', () {
    String f(String tc, String event, {bool online = false}) =>
        versusArchiveFormat(timeControl: tc, isOnline: online, event: event);
    // Chess960, whatever the bucket.
    expect(f('CLASSICAL', 'Freestyle Grand Slam KO'), 'freestyle');
    expect(f('CLASSICAL', 'World Fischer Random 2019'), 'freestyle');
    expect(
      f('CLASSICAL', 'Champ Showdown 9LX 2020', online: true),
      'freestyle',
    );
    expect(
      f('RAPID', 'FIDE Freestyle Chess World Championship KO'),
      'freestyle',
    );
    expect(f('RAPID', 'Clutch Chess The Legends'), 'freestyle');
    expect(f('RAPID', 'Portugal CN Xadrez960'), 'freestyle');
    expect(
      f('BLITZ', 'Offerspill FRC World Championship Qualifier'),
      'freestyle',
    );
    expect(f('RAPID', 'Champions Showdown Chess9LX'), 'freestyle');
    expect(f('CLASSICAL', 'Leipzig ol (Men) 1960'), 'standard');
    expect(f('RAPID', 'Bobby Fischer Memorial 2026'), 'rapid');
    // An opening code, or the archive's own answer, outranks the name.
    const mixed = 'European Rapid & Blitz Chess & Fischer Random Ch | Blitz';
    String g({String? eco, String? variant, String event = mixed}) =>
        versusArchiveFormat(
          timeControl: 'BLITZ',
          isOnline: false,
          event: event,
          eco: eco,
          variant: variant,
        );
    expect(g(), 'freestyle');
    expect(g(eco: 'B90'), 'blitz');
    expect(g(variant: 'standard'), 'blitz');
    expect(g(event: 'Match', variant: 'chess960'), 'freestyle');
    // Rapid events the archive called classical.
    expect(f('CLASSICAL', 'CCT Final KO 2023'), 'rapid');
    expect(f('CLASSICAL', 'Clutch Chess: Champions'), 'rapid');
    expect(f('CLASSICAL', 'Chessable Masters Final 8', online: true), 'rapid');
    expect(f('CLASSICAL', 'Carlsen Inv Prelim', online: true), 'rapid');
    // The archive's own faster buckets stand.
    expect(f('BLITZ', '12th Norway Armageddon'), 'blitz');
    expect(f('RAPID', 'WCh Rapid TB 2018'), 'rapid');
    // Classical stays classical.
    expect(f('CLASSICAL', 'WCh 2018'), 'standard');
    expect(f('CLASSICAL', 'Norway Chess 2025'), 'standard');
    expect(f('CLASSICAL', '82nd Tata Steel GpA'), 'standard');
  });
}
