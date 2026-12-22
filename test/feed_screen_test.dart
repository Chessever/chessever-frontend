import 'package:chessever2/screens/chessboard/classification_fx/move_class.dart';
import 'package:chessever2/screens/feed/models/feed_entry.dart';
import 'package:chessever2/screens/feed/models/feed_models.dart';
import 'package:chessever2/screens/feed/news/news_models.dart';
import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/feed/puzzles/feed_puzzle.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

const _pgn = '1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0';

void main() {
  group('composeFeedEntries', () {
    final games = [for (var i = 1; i <= 12; i++) _scholarsMate(id: 'g$i')];
    final puzzles = [for (var i = 1; i <= 3; i++) _puzzle('p$i')];
    final news = [for (var i = 1; i <= 2; i++) _news(i)];

    List<String> keys(List<FeedEntry> entries) => [
      for (final entry in entries) entry.key,
    ];

    test('games alone stay games', () {
      final entries = composeFeedEntries(games: games.take(3).toList());
      expect(keys(entries), ['game:g1', 'game:g2', 'game:g3']);
    });

    test('a puzzle after every 4th game, news after every 6th', () {
      final entries = composeFeedEntries(
        games: games,
        puzzles: puzzles,
        news: news,
      );
      expect(keys(entries), [
        'game:g1',
        'game:g2',
        'game:g3',
        'game:g4',
        'puzzle:p1',
        'game:g5',
        'game:g6',
        'news:1',
        'game:g7',
        'game:g8',
        'puzzle:p2',
        'game:g9',
        'game:g10',
        'game:g11',
        'game:g12',
        'puzzle:p3',
        'news:2',
      ]);
    });

    test('a partner article sharing a ChessEver id gets its own slot', () {
      final partner = FeedNews(
        id: 1,
        title: 'RookReview story',
        summary: '',
        content: 'Body.',
        publishedAt: DateTime.utc(2026, 10, 26),
        publisher: NewsPublisher.rookReview,
      );
      final entries = composeFeedEntries(
        games: games,
        news: [news.first, partner],
      );
      expect(keys(entries).where((key) => key.startsWith('news:')), [
        'news:1',
        'news:rookreview:1',
      ]);
    });

    test('late puzzles never move pages the viewer has reached', () {
      final first = composeFeedEntries(games: games.take(8).toList());
      // The viewer is on g5 (index 4): pages 0..5 are frozen.
      final later = composeFeedEntries(
        games: games.take(8).toList(),
        puzzles: puzzles,
        previous: first,
        frozenThrough: 5,
      );
      expect(keys(later).take(6), keys(first).take(6));
      expect(keys(later), [
        'game:g1',
        'game:g2',
        'game:g3',
        'game:g4',
        'game:g5',
        'game:g6',
        'game:g7',
        'game:g8',
        'puzzle:p1',
      ]);
    });

    test('an open slot right after the frozen prefix still fills', () {
      final first = composeFeedEntries(games: games.take(6).toList());
      final later = composeFeedEntries(
        games: games.take(6).toList(),
        puzzles: puzzles,
        previous: first,
        // Frozen through g4: its puzzle slot was empty then, and is open now.
        frozenThrough: 3,
      );
      expect(keys(later).sublist(0, 5), [
        'game:g1',
        'game:g2',
        'game:g3',
        'game:g4',
        'puzzle:p1',
      ]);
    });

    test('a refreshed feed drops the stale prefix', () {
      final first = composeFeedEntries(games: games.take(4).toList());
      final refreshed = composeFeedEntries(
        games: games.skip(4).take(2).toList(),
        previous: first,
        frozenThrough: 3,
      );
      expect(keys(refreshed), ['game:g5', 'game:g6']);
    });

    test('maps a page back to the games it follows', () {
      final entries = composeFeedEntries(
        games: games.take(5).toList(),
        puzzles: puzzles,
      );
      expect(feedGameIndexAt(entries, 3), 3);
      expect(feedGameIndexAt(entries, 4), 3); // the puzzle after g4
      expect(feedGameIndexAt(entries, 5), 4);
    });
  });
}

/// Scholar's mate, parsed move by move so every ply carries a real FEN/UCI.
/// The mate carries a brilliant verdict, as a report would give it.
FeedItem _scholarsMate({
  String id = 'feed-test-game',
  String pgn = _pgn,
  String result = '1-0',
  GameStatus status = GameStatus.whiteWins,
  FeedSignal? signal,
  ReportGameType? reportType,
}) {
  final parsed = PgnGame.parsePgn(pgn);
  Position position = PgnGame.startingPosition(parsed.headers);
  final plies = <FeedPly>[FeedPly(fen: position.fen)];
  for (final node in parsed.moves.mainline()) {
    final move = position.parseSan(node.san)!;
    position = position.play(move);
    final mate = node.san.endsWith('#');
    plies.add(
      FeedPly(
        fen: position.fen,
        san: node.san,
        uci: move.uci,
        moveClass: mate ? MoveClass.brilliant : null,
        moment: mate
            ? const FeedMoment(
                type: FeedMomentType.checkmate,
                label: 'Checkmate',
                severity: 3,
              )
            : null,
      ),
    );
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
    pgn: pgn,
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
    signal: signal,
    reportType: reportType,
  );
}

FeedPuzzle _puzzle(String id) =>
    FeedPuzzle(id: id, fen: kInitialFEN, solution: const ['e2e4']);

FeedNews _news(int id) => FeedNews(
  id: id,
  title: 'News $id',
  summary: 'Summary',
  content: 'Body',
  publishedAt: DateTime(2026, 9, 20),
);
