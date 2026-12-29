import 'dart:async';

import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/card_eval_queue.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';

  tearDown(() {
    StockfishSingleton().dispose();
  });

  test(
    'disposeAsync completes queued evaluation futures as cancelled',
    () async {
      final stockfish = StockfishSingleton();
      final queued = stockfish.debugEnqueueQueuedEvaluationForTest(
        fen: fen,
        multiPV: 2,
      );

      await stockfish.disposeAsync();

      final result = await queued.timeout(const Duration(milliseconds: 100));
      expect(result.fen, fen);
      expect(result.isCancelled, isTrue);
      expect(result.requestedMultiPv, 2);
    },
  );

  group('board handoff gate', () {
    test('a running board search below the handoff depth blocks the report', () {
      final stockfish = StockfishSingleton();
      stockfish.debugSetRunningBoardSearchForTest(
        fen: fen,
        reachedDepth: StockfishSingleton.boardHandoffDepth - 1,
      );

      expect(stockfish.hasActiveBoardWork, isTrue);
      expect(stockfish.hasBlockingBoardWork, isTrue);
    });

    test('reaching the handoff depth lets the report interleave', () {
      final stockfish = StockfishSingleton();
      stockfish.debugSetRunningBoardSearchForTest(
        fen: fen,
        reachedDepth: StockfishSingleton.boardHandoffDepth,
      );

      // The board still owns the engine — it just no longer blocks.
      expect(stockfish.hasActiveBoardWork, isTrue);
      expect(stockfish.hasBlockingBoardWork, isFalse);
    });

    test('a queued board search blocks whatever depth the running one reached', () {
      final stockfish = StockfishSingleton();
      stockfish.debugSetRunningBoardSearchForTest(
        fen: fen,
        reachedDepth: StockfishSingleton.boardHandoffDepth + 12,
      );
      stockfish.debugEnqueueQueuedEvaluationForTest(
        fen: fen,
        isCurrentPosition: true,
      );

      expect(stockfish.hasBlockingBoardWork, isTrue);
    });

    test('queued background work never blocks the board', () {
      final stockfish = StockfishSingleton();
      stockfish.debugEnqueueQueuedEvaluationForTest(fen: fen);

      expect(stockfish.hasActiveBoardWork, isFalse);
      expect(stockfish.hasBlockingBoardWork, isFalse);
    });

    test('waitForBoardIdle returns once the board crosses the handoff depth', () async {
      final stockfish = StockfishSingleton();
      stockfish.debugSetRunningBoardSearchForTest(fen: fen, reachedDepth: 6);

      var released = false;
      final wait = stockfish.waitForBoardIdle().then((_) => released = true);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(
        released,
        isFalse,
        reason: 'report must wait while the board is still shallow',
      );

      stockfish.debugAdvanceBoardDepthForTest(
        StockfishSingleton.boardHandoffDepth,
      );
      await wait.timeout(const Duration(seconds: 2));
      expect(released, isTrue);
    });
  });

  group('game card searches', () {
    const cardFen = '8/8/5p2/k5b1/3K4/8/2r5/1R6 b - - 3 86';
    EnhancedCloudEval rated(String fen) => EnhancedCloudEval(
      fen: fen,
      knodes: 1,
      depth: cardEvalDepth,
      pvs: [Pv(moves: 'c2c8', cp: -480)],
    );
    CardEvalQueue queueOver(
      Future<EnhancedCloudEval> Function(String fen) search, {
      bool Function()? mustWait,
    }) {
      final queue = CardEvalQueue(
        search: search,
        mustWait: mustWait ?? () => StockfishSingleton().boardHoldsCardsBack,
        isForeground: () => true,
        retryDelay: const Duration(milliseconds: 5),
      );
      addTearDown(queue.dispose);
      return queue;
    }

    Future<void> retries() =>
        Future<void>.delayed(const Duration(milliseconds: 60));

    test('an opened board stops the card searches at once, and the card is '
        'rated once the board is done', () async {
      final stockfish = StockfishSingleton();
      final running = Completer<EnhancedCloudEval>();
      stockfish.debugSetRunningBoardSearchForTest(
        fen: fen,
        reachedDepth: 0,
        isCurrentPosition: false,
        completer: running,
      );
      var searches = 0;
      final queue = queueOver(
        (fen) => ++searches == 1
            ? stockfish.debugEnqueueQueuedEvaluationForTest(fen: fen)
            : Future.value(rated(fen)),
      );
      EnhancedCloudEval? card;
      final answer = queue.ticket().search(cardFen).then((r) => card = r);

      final board = stockfish.evaluatePosition(
        'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq - 0 1',
        isCurrentPosition: true,
        allowInDebug: true,
        ownerId: 'board',
      );
      expect((await running.future).isCancelled, isTrue);
      await retries();
      expect(stockfish.hasActiveBoardWork, isTrue);
      expect(searches, 1, reason: 'no card search while the board needs it');
      expect(card, isNull, reason: 'a dropped search is not an answer');

      await stockfish.cancelEvaluationsForOwner('board');
      expect((await board).isCancelled, isTrue);
      await answer.timeout(const Duration(seconds: 2));
      expect(card!.pvs.single.cp, -480);
    });

    test('a search refused by a full backlog is asked again', () async {
      final stockfish = StockfishSingleton();
      stockfish.debugSetRunningBoardSearchForTest(
        fen: fen,
        reachedDepth: 0,
        isCurrentPosition: false,
      );
      for (var i = 0; i < 24; i++) {
        unawaited(stockfish.debugEnqueueQueuedEvaluationForTest(fen: fen));
      }
      var full = true;
      var refused = 0;
      final queue = queueOver((fen) async {
        if (!full) return rated(fen);
        final result = await stockfish.evaluatePosition(
          fen,
          allowInDebug: true,
        );
        if (result.isCancelled) refused++;
        return result;
      });
      final answer = queue.ticket().search(cardFen);
      await retries();
      expect(refused, greaterThan(1));

      full = false;
      final card = await answer.timeout(const Duration(seconds: 2));
      expect(card.pvs.single.cp, -480);
    });

    test('far down a long round only the cards on screen are searched, '
        'newest first', () async {
      var busy = true;
      final searched = <String>[];
      final queue = queueOver((fen) async {
        searched.add(fen);
        return rated(fen);
      }, mustWait: () => busy);
      final tickets = [for (var i = 0; i < 116; i++) queue.ticket()];
      final answers = [
        for (var i = 0; i < 116; i++) tickets[i].search('board $i'),
      ];
      for (final ticket in tickets.take(112)) {
        ticket.cancel();
      }
      tickets[115].pause();
      busy = false;
      await Future.wait(answers.take(115)).timeout(const Duration(seconds: 2));
      expect(searched, ['board 114', 'board 113', 'board 112']);

      tickets[115].resume();
      await answers[115].timeout(const Duration(seconds: 2));
      expect(searched.last, 'board 115');
    });

    test('a board search with a time limit runs to its end before the cards, '
        'one without lets them in at the handoff depth', () {
      final stockfish = StockfishSingleton();
      stockfish.debugSetRunningBoardSearchForTest(
        fen: fen,
        reachedDepth: StockfishSingleton.boardHandoffDepth,
        searchDuration: const Duration(seconds: 5),
      );
      expect(stockfish.boardHoldsCardsBack, isTrue);

      stockfish.debugSetRunningBoardSearchForTest(
        fen: fen,
        reachedDepth: StockfishSingleton.boardHandoffDepth,
      );
      expect(stockfish.boardHoldsCardsBack, isFalse);
    });
  });

  group('bestmove detection', () {
    test('matches with and without leading whitespace', () {
      expect(
        StockfishSingleton.debugIsBestmoveLineForTest('bestmove e2e4 ponder e7e5'),
        isTrue,
      );
      expect(
        StockfishSingleton.debugIsBestmoveLineForTest('  \tbestmove (none)'),
        isTrue,
      );
      expect(
        StockfishSingleton.debugIsBestmoveLineForTest('bestmove a2a3\r'),
        isTrue,
      );
    });

    test('does not match info or readyok traffic', () {
      expect(
        StockfishSingleton.debugIsBestmoveLineForTest(
          'info depth 22 multipv 1 score cp 31 pv e2e4 e7e5',
        ),
        isFalse,
      );
      expect(StockfishSingleton.debugIsBestmoveLineForTest('readyok'), isFalse);
      expect(StockfishSingleton.debugIsBestmoveLineForTest(''), isFalse);
    });
  });
}
