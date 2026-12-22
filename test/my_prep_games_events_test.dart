import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/services/game_tree/game_tree_builder.dart';
import 'package:chessever2/services/game_tree/game_tree_codec.dart';
import 'package:chessever2/services/game_tree/game_tree_db.dart';
import 'package:chessever2/services/game_tree/game_tree_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Replace only share_plus's native boundary in widget tests.
// ignore: depend_on_referenced_packages

/// A game as ChessEver exports a broadcast: the `Event` tag is the round's,
/// and its own tags name the event it belongs to.
String _broadcast(String black, String result, {String date = '2026.10.08'}) =>
    '''
[Event "1st Azeri Chess Academy Open (Oct 5th - Oct 10th 2026)"]
[Site "250 Patton St Suite H, Houston, TX 77009"]
[Date "$date"]
[Round "6.1"]
[White "Durarbayli, Vasif"]
[Black "$black"]
[Result "$result"]
[WhiteElo "2611"]
[BlackElo "2545"]
[EventDate "2026.10.05"]
[TimeControl "5400+30"]
[BroadcastName "1st Azeri Chess Academy Open"]
[ChessEverTourId "Hw9G5BMW"]
[ChessEverTourSlug "1st-azeri-chess-academy-open"]
[ChessEverGroupBroadcastId "gb_Hw9G5BMW"]
[ChessEverGroupBroadcastName "1st Azeri Chess Academy Open"]
[ChessEverBroadcastSlug "1st-azeri-chess-academy-open"]

1. c4 c5 2. Nf3 Nf6 $result
''';

/// A game as the database holds it from The Week in Chess.
const _archive = '''
[Event "Sharjah Masters 2026"]
[Site "Sharjah UAE"]
[Date "2026.05.20"]
[Round "3"]
[White "Durarbayli,V"]
[Black "Aravindh,Chithambaram VR."]
[Result "1/2-1/2"]
[WhiteElo "2611"]
[BlackElo "2724"]
[EventDate "2026.05.17"]

1. e4 e5 2. Nf3 Nc6 1/2-1/2
''';

String _server(String id, String white, String black, String date) =>
    '''
[Event "Rated blitz game"]
[Site "https://lichess.org/$id"]
[Date "$date"]
[Round "-"]
[White "$white"]
[Black "$black"]
[Result "0-1"]
[WhiteElo "2427"]
[BlackElo "2805"]
[TimeControl "180+0"]

1. d4 d5 2. c4 e6 0-1
''';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('prep_events'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// Indexes a database file and a Lichess file as one profile does.
  GameTreeStore index({
    String databaseName = 'chessever.pgn',
    String serverName = 'lichess.pgn',
  }) {
    final database = File('${dir.path}/$databaseName')
      ..writeAsStringSync(
        [
          _broadcast('Zhou, Jianchao', '1/2-1/2'),
          _broadcast('Putnam, Liam', '1-0', date: '2026.10.10'),
          _archive,
        ].join('\n'),
      );
    final server = File('${dir.path}/$serverName')
      ..writeAsStringSync(
        [
          _server('g1', 'savchess06', 'Durarbayli', '2026.10.09'),
          _server('g2', 'someone', 'Durarbayli', '2026.10.01'),
        ].join('\n'),
      );
    final db = '${dir.path}/profile.sqlite';
    runGameTreeBuild(
      GameTreeBuildRequest(
        dbPath: db,
        sources: [
          GameTreeSourceFile(path: database.path, kind: 'chessever'),
          GameTreeSourceFile(path: server.path, kind: 'lichess'),
        ],
        aliases: const ['durarbayli, vasif', 'durarbayli,v', 'durarbayli'],
      ),
    );
    final store = GameTreeStore.open('profile', db, playerScope: true)!;
    addTearDown(store.close);
    return store;
  }

  test('a pool game has no event; a tournament keeps its own name', () {
    for (final pool in const [
      'Rated Blitz game',
      'casual blitz game',
      'Rated Bullet tournament https://lichess.org/tournament/abc',
      'Live Chess',
      "Let's Play!",
      '?',
      '',
    ]) {
      expect(prepEventTitle(event: pool), isNull, reason: pool);
    }
    expect(prepEventTitle(event: 'Rated Rapid Open'), 'Rated Rapid Open');
    expect(
      prepEventTitle(event: 'Titled Tuesday Blitz October 07 2025'),
      'Titled Tuesday Blitz October 07 2025',
    );
    // A broadcast's own name wins over the round its Event tag describes.
    expect(
      prepEventTitle(
        broadcast: 'Norway Chess 2026',
        event: 'Round 7: Carlsen, Magnus - Caruana, Fabiano',
      ),
      'Norway Chess 2026',
    );
    // A pairing label alone still names its tournament by the broadcast link.
    expect(
      prepEventTitle(
        event: 'Round 7: Carlsen, Magnus - Caruana, Fabiano',
        site: 'https://lichess.org/broadcast/norway-chess-2026/round-7/x/y',
      ),
      'Norway Chess 2026',
    );
    expect(
      prepEventTitle(event: 'Round 7: Carlsen, Magnus - Caruana, Fabiano'),
      isNull,
    );
  });

  test('the index keeps what names a game\'s event', () async {
    final rows = await index().loadGames();
    final games = [
      for (final (i, row) in rows.indexed) PrepGame.fromIndex(row, i),
    ];
    expect(games, hasLength(5));

    final open = games.firstWhere((g) => g.black == 'Putnam, Liam');
    expect(open.eventName, '1st Azeri Chess Academy Open');
    expect(open.eventId, 'gb_Hw9G5BMW');
    expect(open.eventSlug, '1st-azeri-chess-academy-open');
    expect(open.eventDate, DateTime.utc(2026, 10, 5));
    expect(open.site, '250 Patton St Suite H, Houston, TX 77009');
    expect(open.round, '6.1');
    expect(open.eventLabel, '1st Azeri Chess Academy Open');
    expect(open.eventKey, '1st azeri chess academy open');

    final archive = games.firstWhere((g) => g.white == 'Durarbayli,V');
    expect(archive.eventName, isNull);
    expect(archive.eventId, isNull);
    expect(archive.eventLabel, 'Sharjah Masters 2026');
    expect(archive.eventKey, 'sharjah masters 2026');

    // A server game falls back to where and how fast it was played, and
    // heads no event card.
    final pool = games.firstWhere((g) => g.white == 'savchess06');
    expect(pool.round, isNull);
    expect(pool.eventTitle, isNull);
    expect(pool.eventLabel, 'Lichess · Blitz');
    expect(pool.eventKey, isNull);
  });

  test('a card prints its event, and only a server game falls back', () async {
    final store = index();
    final rows = await store.loadGames();
    final games = [
      for (final (i, row) in rows.indexed) PrepGame.fromIndex(row, i),
    ];
    final analysis = PrepAnalysis(
      profileId: 'profile',
      games: games,
      store: store,
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final cards = [
      for (final game in games)
        container.read(prepGameCardProvider((analysis: analysis, game: game)))!,
    ];
    // Newest first. `tourSlug` is the line a game card prints its event from.
    expect(cards.map((card) => card.tourSlug), [
      '1st Azeri Chess Academy Open',
      'Lichess · Blitz',
      '1st Azeri Chess Academy Open',
      'Lichess · Blitz',
      'Sharjah Masters 2026',
    ]);
    // The coin beside it follows the index's clock, not a guess from the name.
    expect(cards.map((card) => card.timeControl), [
      'standard',
      'blitz',
      'standard',
      'blitz',
      'standard',
    ]);
    expect(cards.first.pgn, contains('1. c4 c5'));
  });

  test('an index from before the event columns is rebuilt, not read', () async {
    final store = index();
    final path = store.dbPath;
    expect((await store.loadGames()).first.eventName, isNotNull);
    store.close();

    // Put the file back to the layout the last release wrote: no event
    // columns, and a signature that says version 3.
    final old = openGameTreeDatabase(path);
    for (final column in const [
      'site',
      'round',
      'ev',
      'evid',
      'evslug',
      'evdate',
    ]) {
      old.execute('ALTER TABLE games DROP COLUMN $column');
    }
    final signature =
        jsonDecode(readGameTreeMeta(old, 'signature')!) as Map<String, dynamic>;
    expect(signature['v'], kGameTreeSchemaVersion);
    writeGameTreeMeta(old, 'signature', jsonEncode({...signature, 'v': 3}));
    old.close();

    // It cannot be opened as it is, which is what sends the app to rebuild.
    expect(GameTreeStore.open('profile', path, playerScope: true), isNull);

    final rebuilt = runGameTreeBuild(
      GameTreeBuildRequest(
        dbPath: path,
        sources: [
          GameTreeSourceFile(
            path: '${dir.path}/chessever.pgn',
            kind: 'chessever',
          ),
          GameTreeSourceFile(path: '${dir.path}/lichess.pgn', kind: 'lichess'),
        ],
        aliases: const ['durarbayli, vasif', 'durarbayli,v', 'durarbayli'],
      ),
    );
    expect(rebuilt.rebuilt, isTrue);
    expect(rebuilt.games, 5);
    final again = GameTreeStore.open('profile', path, playerScope: true)!;
    try {
      expect(again.isCurrentVersion, isTrue);
      final games = await again.loadGames();
      expect(
        games.where((g) => g.eventId == 'gb_Hw9G5BMW'),
        hasLength(2),
        reason: 'the rebuild indexes what names each game\'s event',
      );
    } finally {
      again.close();
    }
  });
}
