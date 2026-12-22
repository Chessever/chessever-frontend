import 'dart:convert';

import 'package:chessever2/providers/for_you_games_provider.dart'
    show forYouSurfaceVisibleProvider;
import 'package:chessever2/screens/chessboard/classification_fx/move_class.dart';
import 'package:chessever2/screens/chessboard/utils/pgn_comment_annotations.dart'
    show pgnCommentProse;
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/feed/providers/feed_eval_provider.dart'
    show FeedEval;
import 'package:chessever2/screens/for_you/discovery/data/discovery_repository.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';
import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/stories/story_models.dart';
import 'package:chessever2/screens/stories/story_pages.dart';
import 'package:chessever2/screens/stories/story_row_prefs.dart';
import 'package:chessever2/screens/stories/story_seen_store.dart';
import 'package:chessever2/screens/stories/story_visit.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessground/chessground.dart' show Arrow;
import 'package:dartchess/dartchess.dart'
    show NormalMove, Position, Rule, Setup, Side, Square;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// ------------------------------------------------------------- the games

/// The Scholar's mate: one position worth a stop, the mate.
const _pgn = '''[Event "Test"]
[White "Alpha"]
[Black "Beta"]
[Result "1-0"]

1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0''';

/// The same mate marked brilliant: a strong move that asks to be found.
const _puzzlePgn = '''[Event "Test"]
[White "Alpha"]
[Black "Beta"]
[Result "1-0"]

1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7#!! 1-0''';

// Ordinary punctuation and a Brilliant sideline must be ignored.
const _brilliantPgn = r'''[Event "Report"]
[Result "1-0"]

1. e4!! (1. d4 $240) e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# $240 1-0''';

/// The Opera game as a book annotates it: words, arrows, glyphs, and the
/// mate at the end.
const _operaPgn = '''[Event "Paris Opera 1858"]
[White "Morphy, Paul"]
[Black "Duke Karl"]
[Result "1-0"]

1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6 7. Qb3 { [%clk 0:58:10] [%cal Gb3f7,Gb3b7] The queen eyes f7 and b7 at once. } 7... Qe7 8. Nc3 c6 9. Bg5 b5?! 10. Nxb5! { White gives the knight to open lines toward the king. } 10... cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8 13. Rxd7! { The exchange goes back: every white piece joins the attack. } 13... Rxd7 14. Rd1 Qe6 15. Bxd7+ Nxd7 16. Qb8+!! { The queen is given so the rook can mate on d8. } 16... Nxb8 17. Rd8# 1-0''';

/// A report's PGN: evaluations on every move, its verdict codes, and the
/// engine's line beside the missed win (mate on f7, missed).
const _missedPgn = '''[Event "Round 2: A - B"]
[BroadcastName "Club Championship"]
[White "Alpha"]
[Black "Beta"]
[Result "1/2-1/2"]

1. e4 \$247 { [%eval 0.2] } 1... e5 \$247 { [%eval 0.2] } 2. Bc4 { [%eval 0.1] } 2... Nc6 { [%eval 0.1] } 3. Qh5 { [%eval 0.0] } 3... Nf6 \$4 \$246 { [%eval #1] } ( 3... g6 4. Qf3 Nf6 ) 4. Qf3 \$4 \$243 { [%eval 0.1] } ( 4. Qxf7# ) 4... Be7 { [%eval 0.1] } 1/2-1/2''';

/// Black misses a win at move 5 (the screenshot's case: Black stood at
/// −3.3), with the engine's line beside the miss and an evaluation on every
/// move.
const _blackMissPgn = '''[Event "Myvatn OI Open 2026"]
[Site "Sel Hotel Myvatn"]
[White "Alpha"]
[Black "Beta"]
[Result "1-0"]

1. e4 { [%eval 0.3] } 1... e5 { [%eval 0.3] } 2. Nf3 { [%eval 0.3] } 2... Nc6 { [%eval 0.3] } 3. Bc4 { [%eval 0.3] } 3... Nd4 { [%eval 0.9] } 4. Nxe5 { [%eval -1.0] } 4... Qg5 { [%eval -1.0] } 5. Nxf7 { [%eval -3.3] } 5... d6 { [%eval 6.0] } ( 5... Qxg2 6. Rf1 Qxe4+ 7. Be2 Nf3# ) 6. Nxg5 { [%eval 6.2] } 1-0''';

/// A book's commented move with the engine's numbers beside the words.
const _commentedEvalPgn = '''[Event "Test"]
[White "Alpha"]
[Black "Beta"]
[Result "*"]

1. e4 { [%eval 0.3] } 1... e5 { [%eval 0.3] } 2. Nf3 { [%eval 0.2] The knight hits e5 at once. } 2... Nc6 { [%eval 0.3] } *''';

/// A quiet game: no words, no glyphs, no evaluation, nothing won.
const _quietPgn = '''[Result "1/2-1/2"]

1. Nf3 Nf6 2. g3 g6 3. Bg2 Bg7 4. O-O O-O 1/2-1/2''';

StorySegment _only(String pgn) {
  final segments = pickStorySegments(parseStoryPgn(pgn)!);
  expect(segments, hasLength(1));
  return segments.single;
}

// ---------------------------------------------------------------- harness

class _MemoryStorage implements StorySeenStorage {
  _MemoryStorage([this.value]);

  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;
}

final _now = DateTime(2026, 11, 21, 10);

Collection _collection(
  String slug, {
  int games = 3,
  String? version,
  DateTime? updated,
  CollectionKind kind = CollectionKind.event,
}) => Collection(
  id: slug,
  slug: slug,
  kind: kind,
  title: 'Collection $slug',
  author: 'Author $slug',
  gameCount: games,
  contentVersion: version ?? 'v-$slug',
  updatedAt: updated,
  access: CollectionAccess.free,
);

CollectionGame _game(
  String id, {
  DateTime? updated,
  bool annotated = false,
  String result = '1-0',
}) => CollectionGame.fromPreviewCard(
  CollectionGameCard(
    id: id,
    white: const CollectionPlayerSide(
      name: 'Alpha, Ann',
      key: 'name:alpha',
      elo: 2700,
      title: 'GM',
      fed: 'NOR',
    ),
    black: const CollectionPlayerSide(
      name: 'Beta, Bo',
      key: 'name:beta',
      elo: 2650,
      title: 'IM',
      fed: 'USA',
    ),
    result: result,
    event: 'Test Open',
    eco: 'C20',
    opening: "King's Pawn",
    finalFen:
        'r1bqkb1r/pppp1Qpp/2n2n2/4p3/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 0 4',
    lastMove: 'h5f7',
    updatedAt: updated,
    hasAnnotations: annotated,
  ),
)!;

/// [count] stories of [slug], each one game of [pgn].
StoryBatch _batch(String slug, int count, {String pgn = _pgn}) {
  final games = [for (var i = 0; i < count; i++) _game('$slug$i')];
  final collection = _collection(slug, games: count);
  return StoryBatch(
    games: [for (final g in games) buildStoryGame(g, pgn: pgn)],
    ordered: [for (final g in games) g.game],
    total: count,
    gameCount: count,
    signature: storySignature(collection),
  );
}

class _DailyReports implements DiscoveryRepository {
  _DailyReports([this.pages]);
  final List<AnalyzedGamesPage>? pages;
  final requests = <(ReportGameType?, DateTime?)>[];
  final cursors = <AnalyzedGamesCursor?>[];

  @override
  Future<AnalyzedGamesPage> fetchAnalyzedGamesPage({
    int pageSize = 30,
    AnalyzedGamesCursor? after,
    DateTime? since,
    DateTime? until,
    ReportGameType? gameType,
  }) async {
    requests.add((gameType, until));
    cursors.add(after);
    if (pages case final pages?) return pages[requests.length - 1];
    return AnalyzedGamesPage(
      items: [
        _game('unmarked').game.copyWith(pgn: _puzzlePgn),
        _game('marked').game.copyWith(pgn: _brilliantPgn),
      ],
      storyPlies: const {'marked': 7, 'unmarked': 7},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Position _fen(String fen) =>
    Position.setupPosition(Rule.chess, Setup.parseFen(fen));

/// The Scholar's mate, White to find Qxf7#.
const _mateFen =
    'r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4';

void main() {
  // ---------------------------------------------------------------- moments
  group('key positions', () {
    test('the annotator\'s words come first, then verdicts, spread over the '
        'game, never more than three', () {
      final story = parseStoryPgn(_operaPgn)!;
      final segments = pickStorySegments(story);
      // The annotated moves outrank the mate at the end.
      expect(segments, hasLength(kStoryMaxSegments));
      expect([for (final s in segments) s.san], ['Qb3', 'Rxd7', 'Qb8+']);
      expect(segments.every((s) => s.tier == 0), isTrue);
      // In game order, each a readable moment: the move, its number, its
      // glyphs, the book's words with every command gone, the arrows.
      final qb3 = segments.first;
      expect(qb3.number, '7.');
      expect(qb3.comment, 'The queen eyes f7 and b7 at once.');
      expect(qb3.shapes, hasLength(2));
      expect(qb3.shapes.first, isA<Arrow>());
      final queen = segments.last;
      expect(queen.nags, [3]);
      expect(queen.label, 'Brilliant');
      expect(queen.tone, StoryTone.strong);
      expect(queen.moveClass, MoveClass.brilliant);
      // The strong moves ask for the move, at most two: a brilliancy
      // before a good move, then the heavier position.
      expect([for (final s in segments) s.puzzle != null], [false, true, true]);
      expect(queen.puzzle!.kind, StoryPuzzleKind.findPlayed);
      expect(queen.puzzle!.answerSan, 'Qb8+');
      expect(queen.puzzle!.prompt, 'White to move');
      // What there is to find is named on the one action.
      expect(queen.puzzle!.reveal, 'Show the move');
    });

    test('a cluster of notes is spread: the far one is kept, neighbours '
        'only fill what is left', () {
      final moves = [
        '1. e4 { a } 1... e5 { b } 2. Nf3 { c } 2... Nc6 { d } 3. Bb5 { e }',
        '3... a6 4. Ba4 Nf6 5. O-O Be7 6. Re1 b5 7. Bb3 d6 8. c3 O-O 9. h3 Nb8',
        '10. d4 Nbd7 11. Nbd2 Bb7 12. Bc2 Re8 13. Nf1 Bf8 14. Ng3 g6',
        '15. a4 c5 16. d5 c4 17. Bg5 h6 { f }',
      ].join(' ');
      final segments = pickStorySegments(
        parseStoryPgn('[Result "*"]\n\n$moves *')!,
      );
      expect(segments, hasLength(kStoryMaxSegments));
      final plies = [for (final s in segments) s.ply];
      // The last note is far from the rest and always makes it.
      expect(plies.last, 34);
      // The first pass keeps notes apart; only then do neighbours fill.
      expect(plies.toSet(), hasLength(kStoryMaxSegments));
      expect(plies, orderedEquals([...plies]..sort()));
    });

    test('a verdict without words still picks a position: mate, a missed '
        'win; a quiet game picks nothing', () {
      final mate = _only(_pgn);
      expect(mate.label, 'Checkmate');
      expect(mate.tier, 1);
      expect(mate.finalPly, isTrue);
      expect(mate.puzzle, isNull);
      expect(pickStorySegments(parseStoryPgn(_quietPgn)!), isEmpty);
      // A game with no position worth a stop is its final position, with
      // no words: the player rows carry its result.
      final still = buildStoryGame(_game('q'), pgn: _quietPgn);
      expect(still.segments.single.isStill, isTrue);
      expect(still.segments.single.label, isNull);
      expect(still.segments.single.evalAfter, isNull);
    });

    test('a quiet winning answer is not a Missed Chances puzzle', () {
      final pgn = _blackMissPgn.replaceFirst(
        '( 5... Qxg2 6. Rf1 Qxe4+ 7. Be2 Nf3# )',
        '( 5... Qh4 { [%eval -4.0] } )',
      );
      final story = parseStoryPgn(pgn)!;
      expect(story.alternatives[9]!.san, 'Qh4');
      expect(pickMissedChanceSegments(story, hint: 10), isEmpty);
    });

    test('a non-capturing check can still be a Missed Chances puzzle', () {
      const pgn =
          '[Result "1/2-1/2"]\n\n'
          '1. f3 e5 2. g4 { [%eval #-1] } '
          '2... Nc6 \$243 { [%eval 0.1] } (2... Qh4#) 1/2-1/2';
      final segments = pickMissedChanceSegments(parseStoryPgn(pgn)!);
      expect(segments.single.puzzle!.answerSan, 'Qh4#');
    });

    test('a missed win needs a 300 cp gap even when Reports marked it', () {
      List<StorySegment> segments(String playedEval) {
        final pgn = _blackMissPgn.replaceFirst(
          'd6 { [%eval 6.0] }',
          'd6 \$243 { [%eval $playedEval] }',
        );
        return pickMissedChanceSegments(parseStoryPgn(pgn)!, hint: 10);
      }

      expect(segments('-0.31'), isEmpty);
      expect(segments('-0.30').single.puzzle!.answerSan, 'Qxg2');
    });

    test('uses the White solution score, not the position before the miss', () {
      List<StorySegment> segments(String answerEval) {
        final pgn = _blackMissPgn
            .replaceFirst('[Result "1-0"]', '[Result "1/2-1/2"]')
            .replaceFirst(
              '5. Nxf7 { [%eval -3.3] }',
              '5. Nxf7 \$243 { [%eval 0.1] } (5. Bxf7+ { [%eval $answerEval] })',
            )
            .replaceFirst(
              '4... Qg5 { [%eval -1.0] }',
              '4... Qg5 { [%eval 4.0] }',
            )
            .replaceFirst(
              '6. Nxg5 { [%eval 6.2] } 1-0',
              '6. Nxg5 { [%eval 6.2] } 1/2-1/2',
            );
        return pickMissedChanceSegments(parseStoryPgn(pgn)!, hint: 9);
      }

      expect(segments('3.09').map((s) => s.san), isNot(contains('Nxf7')));
      expect(segments('3.10').map((s) => s.san), contains('Nxf7'));
    });

    test('does not accept a hint with no current played-move eval', () {
      final pgn = _blackMissPgn.replaceFirst('d6 { [%eval 6.0] }', 'd6 \$243');
      expect(pickMissedChanceSegments(parseStoryPgn(pgn)!, hint: 10), isEmpty);
    });

    test('a missed win asks for the win the PGN gives beside it; the '
        'evaluation is left to the bar, never put in words', () {
      final story = parseStoryPgn(_missedPgn)!;
      expect(story.alternatives[6]!.san, 'Qxf7#');
      final segments = pickMissedChanceSegments(story);
      expect(segments, hasLength(1));
      final miss = segments.single;
      expect(miss.san, 'Qf3');
      expect(miss.label, 'Missed win');
      expect(miss.puzzle!.kind, StoryPuzzleKind.findMissed);
      expect(miss.puzzle!.answerSan, 'Qxf7#');
      expect(miss.puzzle!.solver, Side.white);
      // One line asks; "Find it." is the action's own words now.
      expect(miss.puzzle!.prompt, 'White missed a win here');
      expect(miss.puzzle!.reveal, 'Show the win');
      expect(miss.comment, isNull);
      expect(miss.puzzle!.line, '4. Qxf7#');
      // The bar's numbers: mate in one before the miss, level after it; the
      // answer mates, which the board scores itself.
      expect(miss.evalBefore, (cp: null, mate: 1));
      expect(miss.evalAfter, (cp: 10, mate: null));
      expect(miss.puzzle!.answerEval, isNull);
      // The board opens at the position before the miss while it asks.
      expect(miss.boardMoveIndex(before: true), 5);
      expect(miss.boardMoveIndex(before: false), 6);
    });

    test('a report\'s blunder reads its verdict; what the evaluation did is '
        'the bar\'s, never words', () {
      final segments = pickStorySegments(parseStoryPgn(_missedPgn)!);
      expect([for (final s in segments) s.san], ['Nf6', 'Qf3']);
      final blunder = segments.first;
      expect(blunder.label, 'Blunder');
      expect(blunder.tone, StoryTone.weak);
      expect(blunder.moveClass, MoveClass.blunder);
      expect(blunder.tier, 1);
      expect(blunder.comment, isNull);
      expect(blunder.evalBefore, (cp: 0, mate: null));
      expect(blunder.evalAfter, (cp: null, mate: 1));
      // A blunder is shown, never asked.
      expect(blunder.puzzle, isNull);
    });

    test('a position reads long enough for its words, capped', () {
      final short = storySegmentDuration(_only(_pgn));
      final opera = pickStorySegments(parseStoryPgn(_operaPgn)!);
      final long = storySegmentDuration(opera[2]);
      expect(short, greaterThan(const Duration(seconds: 3)));
      expect(long, greaterThan(short));
      final huge = StorySegment(
        ply: 1,
        fenBefore: '',
        fenAfter: '',
        move: null,
        san: 'e4',
        moveNumber: 1,
        white: true,
        comment: 'x' * 2000,
      );
      expect(storySegmentDuration(huge), const Duration(seconds: 12));
    });
  });

  // ------------------------------------------------------------ selection
  group('which games', () {
    test('the latest game leads; the day\'s picks are random but the same all '
        'day, games with notes first', () {
      final games = [
        for (var i = 0; i < 12; i++)
          _game('g$i', updated: DateTime(2026, 11, 1 + i), annotated: i.isEven),
      ];
      final latest = latestStoryGame(games)!;
      expect(latest.id, 'g11');
      final today = storyDailyCandidates(
        games,
        latest: latest,
        slug: 'a',
        day: '2026-11-21',
      );
      final again = storyDailyCandidates(
        games,
        latest: latest,
        slug: 'a',
        day: '2026-11-21',
      );
      expect([for (final g in today) g.id], [for (final g in again) g.id]);
      expect(today.any((g) => g.id == 'g11'), isFalse);
      expect(today, hasLength(kStoryCandidatePool));
      // Annotated games lead the pool.
      expect(today.take(5).every((g) => g.card.hasAnnotations), isTrue);
      final tomorrow = storyDailyCandidates(
        games,
        latest: latest,
        slug: 'a',
        day: '2026-11-22',
      );
      expect([
        for (final g in tomorrow) g.id,
      ], isNot([for (final g in today) g.id]));
    });

    test('features one playable game and prefers unwatched games', () {
      final latest = _game('latest');
      final candidates = [_game('c1'), _game('c2')];
      final analysis = analyzeStoryJobs([
        const StoryAnalysisJob(id: 'latest', pgn: _pgn),
        const StoryAnalysisJob(id: 'c1', pgn: _operaPgn),
        const StoryAnalysisJob(id: 'c2', pgn: _quietPgn),
      ]);
      StoryGame? pick({
        Set<String> watched = const {},
        String? preferred,
        Map<String, StoryAnalysis>? reads,
      }) => chooseCollectionStory(
        latest: latest,
        candidates: candidates,
        analysis: reads ?? analysis,
        watched: watched,
        preferredId: preferred,
      );

      final first = pick()!;
      expect(first.id, 'latest');
      expect(first.segments.map((s) => s.san), ['Qh5', 'Nf6', 'Qxf7#']);
      expect(pick(watched: {'latest'})?.id, 'c1');
      expect(pick(watched: {'latest'}, preferred: 'latest')?.id, 'latest');
      final quiet = pick(watched: {'latest', 'c1'})!;
      expect(quiet.id, 'c2');
      expect(quiet.segments, hasLength(kStoryMaxSegments));
      expect(pick(watched: {'latest', 'c1', 'c2'})?.id, 'latest');
      expect(pick(reads: {'c1': analysis['c1']!})?.id, 'c1');
      expect(pick(reads: {})?.segments.single.isStill, isTrue);
    });

    test('the fallback reads only the daily pool and changes played picks '
        'on return', () async {
      var now = _now;
      final games = [
        for (var i = 0; i < 10; i++)
          _game('g$i', updated: DateTime(2026, 11, 1 + i), annotated: true),
      ];
      final repository = _PgnRepository({
        for (final g in games) g.id: g.id == 'g9' ? _pgn : _operaPgn,
      });
      final container = ProviderContainer(
        overrides: [
          collectionContentsProvider.overrideWith(
            (ref, slug) async =>
                CollectionContents(sections: const [], games: games),
          ),
          collectionDetailProvider.overrideWith(
            (ref, slug) async => _collection(slug, games: 10),
          ),
          collectionsRepositoryProvider.overrideWithValue(repository),
          storyAnalyzerProvider.overrideWithValue(
            (jobs) async => analyzeStoryJobs(jobs),
          ),
          storyClockProvider.overrideWithValue(() => now),
          storySeenStorageProvider.overrideWithValue(_MemoryStorage()),
        ],
      );
      addTearDown(container.dispose);
      final surface = container.read(forYouSurfaceVisibleProvider.notifier);
      surface.state = true;
      final provider = storyBatchProvider('a');
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);
      final batch = await container.read(provider.future);
      expect(batch.games.single.id, 'g9');
      expect(batch.games.single.segments, hasLength(kStoryMaxSegments));
      expect(batch.storyCount, kStoryMaxSegments);
      // The latest and the pool, never the whole collection.
      expect(repository.asked.single, hasLength(1 + kStoryCandidatePool));
      expect(repository.asked.single, contains('g9'));
      expect(batch.signature, 'v:v-a');

      final seen = container.read(storySeenProvider.notifier);
      final collection = _collection('a', games: 10);
      seen.markSeen(collection, batch, 'g9');
      container.invalidate(provider);
      final reopened = await container.read(provider.future);
      expect(reopened.games.single.id, 'g9');
      surface.state = false;
      now = now.add(storyReturnPause);
      surface.state = true;
      final next = await container.read(provider.future);
      expect(next.games.single.id, isNot('g9'));
      expect(next.games.single.segments, hasLength(kStoryMaxSegments));
      seen.markSeen(collection, next, next.games.single.id);
      expect(seen.watchedGames('a'), {'g9', next.games.single.id});
    });

    test(
      'Brilliant reads its own Reports topic and asks for the played move',
      () async {
        final reports = _DailyReports();
        final container = ProviderContainer(
          overrides: [
            discoveryRepositoryProvider.overrideWithValue(reports),
            storyAnalyzerProvider.overrideWithValue(
              (jobs) async => analyzeStoryJobs(jobs),
            ),
            storyClockProvider.overrideWithValue(() => _now),
            storySeenStorageProvider.overrideWithValue(_MemoryStorage()),
          ],
        );
        addTearDown(container.dispose);
        final batch = await container.read(
          storyBatchProvider(kBrilliantSlug).future,
        );
        expect(reports.requests, [
          (ReportGameType.brilliant, DateTime(2026, 11, 21)),
        ]);
        expect(batch.ordered.single.gameId, 'marked');
        final move = batch.games.single.segments.single;
        expect(move.ply, 7);
        expect(move.moveClass, MoveClass.brilliant);
        expect(move.puzzle!.answerSan, 'Qxf7#');
        expect(move.puzzle!.answerFen, move.fenAfter);
        expect(move.puzzle!.solver, Side.white);
        expect(move.boardMoveIndex(before: false), 6);
        expect(
          batch.signature,
          storySignature(ReportStory.brilliant.collection(_now)),
        );

        final noMainlineMark = _brilliantPgn.replaceFirst(
          r'Qxf7# $240',
          'Qxf7#!!',
        );
        expect(
          pickBrilliantSegments(parseStoryPgn(noMainlineMark)!, hint: 1),
          isEmpty,
        );
        final legacy = _brilliantPgn.replaceFirst(
          r'Qxf7# $240',
          'Qxf7# {[%chessever_annotation brilliant]}',
        );
        expect(
          pickBrilliantSegments(parseStoryPgn(legacy)!, hint: 1).single.ply,
          7,
        );
      },
    );

    test(
      'Brilliant fills three slides with genuine moves across Reports pages',
      () async {
        const cursor = (lastMoveTime: '2026-11-20T12:00:00Z', gameId: 'g2');
        final marked = _game('g1').game.copyWith(pgn: _brilliantPgn);
        final reports = _DailyReports([
          AnalyzedGamesPage(
            items: [
              marked,
              _game('g2').game.copyWith(pgn: _puzzlePgn),
            ],
            nextCursor: cursor,
          ),
          AnalyzedGamesPage(
            items: [
              marked,
              _game('g3').game.copyWith(pgn: _brilliantPgn),
              _game('g4').game.copyWith(pgn: _brilliantPgn),
              _game('g5').game.copyWith(pgn: _brilliantPgn),
            ],
          ),
        ]);
        final container = ProviderContainer(
          overrides: [
            discoveryRepositoryProvider.overrideWithValue(reports),
            storyAnalyzerProvider.overrideWithValue(
              (jobs) async => analyzeStoryJobs(jobs),
            ),
            storyClockProvider.overrideWithValue(() => _now),
            storySeenStorageProvider.overrideWithValue(_MemoryStorage()),
          ],
        );
        addTearDown(container.dispose);
        final collection = ReportStory.brilliant.collection(_now);
        final batch = await container.read(
          storyBatchProvider(collection.slug).future,
        );
        expect(reports.cursors, [null, cursor]);
        expect(batch.storyCount, 3);
        expect(batch.storyIds.toSet(), hasLength(3));
        final seen = container.read(storySeenProvider.notifier);
        for (final (index, frame) in batch.frames.indexed) {
          expect(seen.resumeIndex(collection, batch), index);
          expect(frame.position.moveClass, MoveClass.brilliant);
          expect(frame.position.puzzle!.answerSan, 'Qxf7#');
          expect(
            batch.ordered[batch.orderedIndexOf(frame.storyId)].gameId,
            frame.game.id,
          );
          expect(frame.storyId, isNot('g2'));
          seen.markSeen(collection, batch, frame.storyId);
          expect(seen.isSeen(collection), index == 2);
        }
      },
    );

    test('Missed Chances backfills past a watched game, and rotates on close '
        'only once the featured game is finished', () async {
      const cursor = (lastMoveTime: '2026-11-20T12:00:00Z', gameId: 'old');
      final old = _game('old').game.copyWith(pgn: _missedPgn);
      final fresh = _game('fresh').game.copyWith(pgn: _missedPgn);
      final reports = _DailyReports([
        AnalyzedGamesPage(items: [old], nextCursor: cursor),
        AnalyzedGamesPage(items: [old, fresh]),
        AnalyzedGamesPage(items: [old, fresh]),
      ]);
      final collection = ReportStory.missedChances.collection(_now);
      final container = ProviderContainer(
        overrides: [
          discoveryRepositoryProvider.overrideWithValue(reports),
          storyAnalyzerProvider.overrideWithValue(
            (jobs) async => analyzeStoryJobs(jobs),
          ),
          storyClockProvider.overrideWithValue(() => _now),
          storySeenStorageProvider.overrideWithValue(
            _MemoryStorage(
              jsonEncode({
                'v': 3,
                'c': {
                  collection.slug: StorySeen(
                    ids: const ['old'],
                    signature: storySignature(collection),
                    caught: false,
                  ).toJson(),
                },
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final seen = container.read(storySeenProvider.notifier);
      final provider = storyBatchProvider(collection.slug);
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);
      final batch = await container.read(provider.future);
      expect(reports.cursors, [null, cursor]);
      expect(batch.storyIds, ['fresh']);

      // Left before its end: the close keeps the game, which reopens where
      // the reader left it.
      final viewer = container.read(storyViewerOpenProvider.notifier);
      viewer.state = true;
      seen.markAt(collection, batch.frames.first.id);
      expect(seen.openedMissedChanceGames(), {'old', 'fresh'});
      viewer.state = false;
      final kept = await container.read(provider.future);
      expect(kept.storyIds, ['fresh']);
      expect(reports.cursors, [null, cursor]);
      expect(seen.resumeIndex(collection, kept), 0);

      // Finished: the close rotates past it.
      viewer.state = true;
      seen.markSeen(collection, kept, 'fresh');
      expect((await container.read(provider.future)).storyIds, ['fresh']);
      viewer.state = false;
      expect((await container.read(provider.future)).storyIds, isEmpty);
      expect(reports.cursors, [null, cursor, null]);
      expect(
        chooseReportStories(
          [fresh],
          {'fresh': StoryAnalysis(segments: batch.games.single.segments)},
          day: '2026-11-21',
          watched: seen.watchedGames(collection.slug),
        ),
        isEmpty,
      );
    });

    test('Missed Chances features one game with a win to find', () {
      final analysis = <String, StoryAnalysis>{};
      final games = <GamesTourModel>[];
      for (var i = 0; i < 5; i++) {
        final game = _game(
          'm$i',
        ).game.copyWith(lastMoveTime: DateTime(2026, 11, 20, i));
        games.add(game);
        final segments = i == 0
            ? const <StorySegment>[]
            : pickMissedChanceSegments(parseStoryPgn(_missedPgn)!);
        analysis[game.gameId] = StoryAnalysis(segments: segments, event: 'E');
      }
      final stories = chooseReportStories(games, analysis, day: '2026-11-21');
      expect(stories.single.id, isNot('m0'));
      expect(stories.single.caption, 'E');
      final next = chooseReportStories(
        games,
        analysis,
        day: '2026-11-21',
        watched: {stories.single.id},
      );
      expect(next.single.id, isNot(stories.single.id));
    });
  });

  // ------------------------------------------------------------------ seen
  group('seen', () {
    Future<StorySeenNotifier> loaded(_MemoryStorage storage) async {
      final container = ProviderContainer(
        overrides: [
          storySeenProvider.overrideWith((ref) => StorySeenNotifier(storage)),
        ],
      );
      addTearDown(container.dispose);
      container.read(storySeenProvider);
      await Future<void>.delayed(Duration.zero);
      return container.read(storySeenProvider.notifier);
    }

    test('caught up once every story is watched; the next day\'s picks never '
        'light the ring again, a new game does', () async {
      final storage = _MemoryStorage();
      final seen = await loaded(storage);
      final a = _collection('a', games: 3);
      final batch = _batch('a', 3);
      expect(seen.isSeen(a), isFalse);
      seen.markSeen(a, batch, 'a0');
      expect(seen.resumeIndex(a, batch), 1);
      seen.markSeen(a, batch, 'a1');
      seen.markSeen(a, batch, 'a2');
      expect(seen.isSeen(a), isTrue);
      expect(seen.resumeIndex(a, batch), 0);
      // Tomorrow: the latest and two new picks, same collection.
      final tomorrow = StoryBatch(
        games: [
          batch.games[0],
          buildStoryGame(_game('a7'), pgn: _pgn),
          buildStoryGame(_game('a8'), pgn: _pgn),
        ],
        ordered: batch.ordered,
        signature: batch.signature,
      );
      seen.reconcile(a, tomorrow);
      expect(seen.isSeen(a), isTrue);
      // But it opens on what is new to the reader.
      expect(seen.resumeIndex(a, tomorrow), 1);
      // A new game: the signature changes and the ring lights.
      final updated = _collection('a', games: 4, version: 'v-a-2');
      expect(seen.isSeen(updated), isFalse);
      final saved = jsonDecode(storage.value!) as Map;
      expect(saved['v'], 3);
      expect((saved['c'] as Map)['a'], containsPair('k', true));
    });

    test('a circle left part way through a story reopens on that position, '
        'after a relaunch too; a finished story moves it on', () async {
      final storage = _MemoryStorage();
      final seen = await loaded(storage);
      final a = _collection('a');
      final games = [_game('a0'), _game('a1')];
      final batch = StoryBatch(
        games: [for (final g in games) buildStoryGame(g, pgn: _operaPgn)],
        ordered: [for (final g in games) g.game],
        signature: storySignature(a),
      );
      expect(seen.resumeIndex(a, batch), 0);
      seen.markAt(a, batch.frames[2].id);
      expect(seen.resumeIndex(a, batch), 2);
      final again = await loaded(storage);
      expect(again.resumeIndex(a, batch), 2);
      // The story is seen: the place is past, the next story's start.
      again.markSeen(a, batch, 'a0');
      expect(again.resumeIndex(a, batch), kStoryMaxSegments);
      // A place in a game no longer shown is no place.
      again.markAt(a, 'gone#1');
      expect(again.resumeIndex(a, batch), kStoryMaxSegments);
    });

    test('a record from 39.1.0 keeps a quiet ring quiet while the collection '
        'holds the same games', () async {
      final a = _collection('a', games: 3);
      final seen = await loaded(
        _MemoryStorage(
          jsonEncode({
            'v': 2,
            'c': {
              'a': {
                'i': ['a0', 'a1', 'a2'],
                'c': 3,
                'f': true,
              },
              'b': {
                'i': ['b0'],
                'c': 3,
                'f': false,
              },
            },
          }),
        ),
      );
      expect(seen.isSeen(a), isTrue);
      expect(seen.isSeen(_collection('a', games: 4)), isFalse);
      expect(seen.isSeen(_collection('b')), isFalse);
    });
  });

  // ------------------------------------------------------------------- row
  group('the row', () {
    test('recent and rotating archive picks fill the lineup', () {
      final now = DateTime(2026, 11, 21, 9);
      final fresh = [
        for (var i = 0; i < 4; i++)
          _collection('fresh$i', updated: now.subtract(Duration(hours: i))),
      ];
      final old = [
        for (var i = 0; i < 5; i++)
          _collection('old$i', updated: DateTime(2026, 10, 20 - i)),
      ];
      final catalog = [...old, ...fresh];
      final visit = StoryVisit(now);
      final first = selectStoryCollections(
        catalog,
        visit: visit,
        hasMissedChances: true,
      );
      expect(first.recent.map((c) => c.slug), ['fresh0', 'fresh1', 'fresh2']);
      expect(first.archive.toSet(), hasLength(2));
      final next = selectStoryCollections(
        catalog.reversed.toList(),
        visit: StoryVisit(now, rotation: visit.rotation + 1),
        hasMissedChances: true,
      );
      expect(next.recent, first.recent);
      expect(next.archive.toSet().intersection(first.archive.toSet()), isEmpty);
      final noMiss = selectStoryCollections(
        catalog,
        visit: visit,
        hasMissedChances: false,
      );
      expect(noMiss.archive, hasLength(3));
      final stale = selectStoryCollections(
        old,
        visit: visit,
        hasMissedChances: true,
      );
      expect(stale.recent, isEmpty);
      expect(stale.archive, hasLength(5));

      final updated = _collection(
        'old4',
        games: 2,
        updated: now.add(const Duration(minutes: 1)),
      );
      final withUpdate = selectStoryCollections(
        [...fresh, ...old.take(4), updated],
        visit: visit,
        hasMissedChances: true,
      );
      expect(withUpdate.recent.first, updated);
    });

    test('brief interruptions keep the visit and a return rotates it', () {
      var now = DateTime(2026, 11, 21, 9);
      final container = ProviderContainer(
        overrides: [storyClockProvider.overrideWithValue(() => now)],
      );
      addTearDown(container.dispose);
      final surface = container.read(forYouSurfaceVisibleProvider.notifier);
      surface.state = true;
      final first = container.read(storyVisitProvider);

      surface.state = false;
      now = now.add(const Duration(seconds: 20));
      surface.state = true;
      expect(container.read(storyVisitProvider), same(first));

      surface.state = false;
      now = now.add(storyReturnPause);
      surface.state = true;
      expect(container.read(storyVisitProvider).rotation, first.rotation + 1);

      surface.state = false;
      now = DateTime(2026, 11, 22, 9);
      surface.state = true;
      expect(container.read(storyVisitProvider).day, '2026-11-22');
      expect(container.read(storyVisitProvider).rotation, first.rotation + 2);
    });

    /// A second of frames: the row's spring in or out runs its course.

    test('the row is there whenever it is On, everything seen or not; a '
        '39.2 pull-away on the account reads as Off', () {
      expect(storyRowExpected(const StoryRowPrefs()), isTrue);
      expect(
        storyRowExpected(const StoryRowPrefs(mode: StoryRowMode.off)),
        isFalse,
      );
      // A 39.1.0 device copy with its old day fields reads as On.
      final old = StoryRowPrefs.decodeLocal(
        '{"m":"new","u":3,"a":"2026-11-19","r":{"s":"","n":3,"d":"x"}}',
      );
      expect(old.mode, StoryRowMode.on);
      expect(storyRowExpected(old), isTrue);
      // The account's copy of a 39.2 pull-away: Off; one 39.2 cleared
      // (something new came) is On.
      expect(
        StoryRowPrefs.fromAccountJson({
          'm': 'on',
          'd': {'t': 1763600000000, 'f': 'abc', 'g': 12},
          'u': 9,
        }).mode,
        StoryRowMode.off,
      );
      expect(
        StoryRowPrefs.fromAccountJson({'m': 'on', 'd': null, 'u': 10}).mode,
        StoryRowMode.on,
      );
      // What is written carries the choice alone.
      expect(
        const StoryRowPrefs(
          mode: StoryRowMode.off,
          updatedAt: 4,
        ).toAccountJson(),
        {'m': 'off', 'u': 4},
      );
    });
  });

  // ---------------------------------------------------------------- viewer

  // ------------------------------------------------------------- your move

  // ------------------------------------------------- eval bar, board taps
  group('the eval bar\'s numbers', () {
    test('every position carries what its PGN records, read as the Feed '
        'reads a ply; a missed win\'s answer keeps the engine\'s number', () {
      final miss = pickMissedChanceSegments(
        parseStoryPgn(_blackMissPgn)!,
      ).single;
      expect(miss.san, 'd6');
      expect(miss.puzzle!.prompt, 'Black missed a win here');
      expect(miss.puzzle!.reveal, 'Show the win');
      expect(miss.puzzle!.solver, Side.black);
      expect(miss.comment, isNull);
      expect(miss.evalBefore, (cp: -330, mate: null));
      expect(miss.evalAfter, (cp: 600, mate: null));
      // The line beside the miss carries no number: the best move keeps
      // the evaluation it was found with.
      expect(miss.puzzle!.answerEval, (cp: -330, mate: null));
      // What the words add under the revealed win: the line after the
      // move the headline shows, never the move again.
      expect(miss.puzzle!.continuation, '6. Rf1 Qxe4+ 7. Be2');

      // A variation with its own number gives that.
      final own = pickMissedChanceSegments(
        parseStoryPgn(
          _blackMissPgn.replaceFirst(
            '( 5... Qxg2',
            '( 5... Qxg2 { [%eval -4.1] }',
          ),
        )!,
      ).single;
      expect(own.puzzle!.answerEval, (cp: -410, mate: null));

      // A move with no number of its own reads the nearest earlier one.
      final commented = pickStorySegments(
        parseStoryPgn(_commentedEvalPgn)!,
      ).single;
      expect(commented.evalBefore, (cp: 30, mate: null));
      expect(commented.evalAfter, (cp: 20, mate: null));
    });

    test('a mate the solver delivers is one move nearer after the best '
        'move; one in one lands on the board\'s own mate', () {
      expect(storyBestLineEval(null, Side.white), isNull);
      expect(storyBestLineEval((cp: 250, mate: null), Side.white), (
        cp: 250,
        mate: null,
      ));
      expect(storyBestLineEval((cp: null, mate: 3), Side.white), (
        cp: null,
        mate: 2,
      ));
      expect(storyBestLineEval((cp: null, mate: -3), Side.black), (
        cp: null,
        mate: -2,
      ));
      expect(storyBestLineEval((cp: null, mate: 1), Side.white), isNull);
      // Being mated: the number stands.
      expect(storyBestLineEval((cp: null, mate: -2), Side.white), (
        cp: null,
        mate: -2,
      ));
    });

    test('a finished position speaks for itself, then the record; nothing '
        'recorded asks the cache', () {
      final mated = _fen(
        'r1bqkb1r/pppp1Qpp/2n2n2/4p3/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 0 4',
      );
      expect(storyRecordedEval(mated, null), const FeedEval(pawns: 100));
      expect(
        storyRecordedEval(mated, (cp: -50, mate: null)),
        const FeedEval(pawns: 100),
      );
      final open = _fen(_mateFen);
      expect(
        storyRecordedEval(open, (cp: null, mate: 1)),
        const FeedEval(mate: 1),
      );
      expect(
        storyRecordedEval(open, (cp: -330, mate: null)),
        const FeedEval(pawns: -3.3),
      );
      expect(storyRecordedEval(open, null), isNull);
      expect(storyRecordedEval(null, null), FeedEval.none);
      expect(storyBarEvaluation(const FeedEval(mate: -2)), -10);
      expect(storyBarEvaluation(const FeedEval(pawns: 0.4)), 0.4);
    });
  });

  // -------------------------------------------------------------- sanity
  group('robustness', () {
    test('a castling answer is found however it is entered', () {
      const pgn = '''[Result "*"]

1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. O-O!! *''';
      final segment = _only(pgn);
      final answer = segment.puzzle!.answer as NormalMove;
      expect(answer.from, Square.e1);
    });

    test('lichess\'s computer verdicts are never taken for a person\'s '
        'words; a person\'s own "Blunder." is', () {
      expect(pgnCommentProse(['(0.25 → 1.20) Mistake. Nf3 was best.']), isNull);
      expect(
        pgnCommentProse([
          '(Mate in 3 → 0.15) Lost forced checkmate sequence. Qxf7# was best. '
              '[%eval 0.15]',
        ]),
        isNull,
      );
      expect(
        pgnCommentProse(['Inaccuracy. d4 was best. A quiet move.']),
        'A quiet move.',
      );
      expect(
        pgnCommentProse(['Blunder. The king walks into it.']),
        'Blunder. The king walks into it.',
      );
      // An export with lichess's analysis: its glyphs pick, never as words.
      const pgn = '''[Result "1-0"]

1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6?? { (0.0 → Mate in 1) Checkmate is now unavoidable. g6 was best. } 4. Qxf7# 1-0''';
      final segments = pickStorySegments(parseStoryPgn(pgn)!);
      expect([for (final s in segments) s.san], ['Nf6', 'Qxf7#']);
      expect(segments.every((s) => s.tier == 1 && s.comment == null), isTrue);
    });

    test('a damaged PGN gives no story, never a throw', () {
      expect(parseStoryPgn('1. e4 e5 2. Qxx9'), isNotNull);
      expect(parseStoryPgn('not a game'), isNull);
      expect(
        analyzeStoryJobs([
          const StoryAnalysisJob(id: 'x', pgn: '{{{'),
        ])['x']!.segments,
        isEmpty,
      );
    });
  });
}

/// Hands back PGNs for the ids asked, recording each ask: a server from
/// before the stories' own read ([CollectionsRepository.fetchStoryGames]).
class _PgnRepository implements CollectionsRepository {
  _PgnRepository(this.pgns);

  final Map<String, String> pgns;
  final List<Set<String>> asked = [];

  @override
  Future<List<CollectionGameCard>?> fetchStoryGames(
    String slug, {
    required String day,
  }) async => null;

  @override
  Future<Map<String, String>> fetchPgnsOf(
    String slug,
    Set<String> ids, {
    List<String>? order,
  }) async {
    asked.add(ids);
    return {
      for (final id in ids)
        if (pgns[id] case final pgn?) id: pgn,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
