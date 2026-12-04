import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/stockfish_transcripts.dart';

void main() {
  test('report width counts promotion choices and actual forced roots', () {
    const promotion = '8/P7/8/8/8/2n5/2k5/K7 w - - 0 31';
    expect(stockfishReportMultiPvWidth(promotion, 3), 3);
    expect(stockfishReportMultiPvWidth(promotion, 5), 4);
    expect(stockfishReportMultiPvWidth('8/P7/8/8/8/8/2k5/K7 w - - 0 31', 5), 5);
    expect(
      stockfishReportMultiPvWidth(
        '1r4k1/p5pp/4p3/8/2p5/2q2B2/Q6P/K2R1R2 w - - 2 34',
        3,
      ),
      1,
    );
    final batch = StockfishReportIteration(
      stockfishReportMultiPvWidth(promotion, 3),
    );
    batch.add('info depth 18 multipv 1 score cp 500 pv a7a8q');
    expect(batch.depth, 0);
    batch.add('info depth 18 multipv 2 score cp 20 pv a7a8r');
    expect(batch.depth, 0);
    batch.add('info depth 18 multipv 3 score cp 0 pv a7a8b');
    expect(batch.depth, 18);
    expect(batch.pvs, hasLength(3));
  });
  test('report width accepts an impossible check Stockfish would search', () {
    // Three checkers: dartchess rejects this setup without the flag.
    const tripleCheck = '4r2k/8/8/8/r3K3/8/8/1b6 w - - 0 1';
    final width = stockfishReportMultiPvWidth(tripleCheck, 3);
    expect(width, inInclusiveRange(1, 3));
  });
  test(
    'completed iteration does not mix depth18 PV1 with depth17 alternatives',
    () {
      final batch = StockfishReportIteration(3);
      for (var rank = 1; rank <= 3; rank++) {
        batch.add(
          'info depth 17 multipv $rank score cp ${40 - rank} pv ${['e2e4', 'd2d4', 'c2c4'][rank - 1]}',
        );
      }
      expect(batch.depth, 17);
      batch.add('info depth 18 multipv 1 score cp 90 pv e2e4');
      expect(batch.depth, 17);
      expect(batch.pvs.first.cp, 39);
      batch.add('info depth 18 multipv 2 score cp 30 pv d2d4');
      batch.add('info depth 18 multipv 3 score cp 20 pv c2c4');
      expect(batch.depth, 18);
      expect(batch.pvs.map((p) => p.cp), [90, 30, 20]);
    },
  );
  test(
    'bound-only, unscored, partial and depthless traffic cannot claim completion',
    () {
      final batch = StockfishReportIteration(2);
      batch.add('info depth 18 multipv 1 score cp 10 lowerbound pv e2e4');
      batch.add('info depth 18 multipv 2 score cp 5 pv d2d4');
      batch.add('info multipv 1 score cp 20 pv e2e4');
      expect(batch.depth, 0);
      expect(batch.pvs, isEmpty);
    },
  );
  test(
    'mate sign and actual completed depth are preserved without fallback',
    () {
      final batch = StockfishReportIteration(1);
      batch.add('info depth 4 score mate -3 pv e2e4');
      expect(batch.depth, 4);
      expect(batch.pvs.single.mate, -3);
      expect(batch.pvs.single.isMate, true);
    },
  );
  test(
    'a carried-over rank of a later burst cannot rewrite a completed iteration',
    () {
      // tx/br3s_sf19 cf971ac5, 3 legal moves, `go movetime 150 depth 16`.
      // The old per-depth batches filed the trailing burst's depth-11 rank 3
      // into the finished depth-11 set: g1e2, f1e2, f1e2, best move gone.
      final batch = StockfishReportIteration(3, movetimeMs: 150);
      batch
        ..add('info depth 11 multipv 1 score cp -1535 time 120 pv g1e2 a1a2')
        ..add('info depth 11 multipv 2 score cp -1610 time 120 pv f1e2 a1a2')
        ..add('info depth 11 multipv 3 score cp -1622 time 120 pv a2e2 a1e1')
        ..add('info depth 12 multipv 1 score cp -1562 time 150 pv a2e2 a1e1')
        ..add('info depth 12 multipv 2 score cp -1829 time 150 pv g1e2 a1a2')
        ..add('info depth 11 multipv 3 score cp -1610 time 150 pv f1e2 a1a2');
      expect(batch.depth, 11);
      expect(batch.pvs.map((p) => p.moves.split(' ').first), [
        'g1e2',
        'f1e2',
        'a2e2',
      ]);
    },
  );
  test('the trailing burst of a clock- or node-bound search is not a '
      'completed iteration', () {
    // Iteration 19 had not searched a root move when time ran out: the same
    // lines under depth + 1. Adopting them claimed a depth never searched.
    for (final (limit, batch) in [
      ('time 500', StockfishReportIteration(1, movetimeMs: 500)),
      ('nodes 6000000', StockfishReportIteration(1, maxNodes: 6000000)),
    ]) {
      batch
        ..add(
          'info depth 18 multipv 1 score cp 42 time 441 nodes 5000000 '
          'pv e2e4 e7e5',
        )
        ..add('info depth 19 multipv 1 score cp 42 $limit pv e2e4 e7e5');
      expect(batch.depth, 18, reason: limit);
    }
  });
  test('recorded Stockfish 18 and 19 searches: every adopted iteration is one '
      'exact burst with distinct first moves', () {
    for (final name in recordedTranscripts) {
      for (final search in readRecordedSearches(name)) {
        final batch = replayReportIteration(search);
        if (batch.depth == 0) {
          expect(batch.pvs, isEmpty, reason: name);
          continue;
        }
        final first = batch.pvs.map((p) => p.rootMove!).toList();
        expect(first.toSet().length, first.length, reason: '$name: $first');
        expect(batch.pvs, hasLength(search.width), reason: name);
      }
    }
    List<String> adopted(String name, {int job = 0}) {
      final batch = replayReportIteration(readRecordedSearches(name)[job]);
      return ['${batch.depth}', for (final pv in batch.pvs) pv.rootMove!];
    }

    // 39.17.4 adopted d1f1, d1b1, d1b1 at depth 11 from a mixed last burst.
    expect(adopted('05_sf19_report_iteration_duplicate_carried_lines'), [
      '11',
      'd1f1',
      'd1b1',
      'a4a5',
    ]);
    // The same defect on Stockfish 18: e1h1, d4d5, d4d5.
    expect(adopted('06_sf18_report_iteration_duplicate_carried_lines'), [
      '9',
      'e1h1',
      'd4d5',
      'd4e5',
    ]);
    // Past 10M nodes: 39.17.4 adopted f6d7 twice at depth 21.
    expect(adopted('17_sf19_past_10M_nodes_duplicate_for_seconds_TAIL'), [
      '21',
      'f6d7',
      'd6d5',
      'a6b6',
      'a6a5',
      'g6g5',
    ]);
    expect(adopted('01_sf19_final_duplicate_rank2_bound'), [
      '10',
      'e2a6',
      'd5e6',
      'd2g5',
    ]);
    // Stockfish 19's reprint after the search: the same depth, rank 1's PV
    // extended by the ponder move.
    expect(adopted('09_sf19_reprint_after_search_pv_extended'), [
      '10',
      'e3c5',
      'f2g3',
      'e3d4',
      'e2d3',
      'f2h4',
    ]);
    // Stopped before its first iteration: Stockfish 19's empty lines adopt
    // nothing.
    expect(adopted('07_sf19_stop_before_first_iteration_empty_pv'), ['0']);
  });
  test('confirmation go enforces time depth and node bounds together', () {
    expect(
      stockfishGoCommand(
        depth: 18,
        searchDuration: const Duration(seconds: 12),
        maxDepth: 18,
        maxNodes: 6000000,
      ),
      'go movetime 12000 depth 18 nodes 6000000',
    );
    expect(
      stockfishGoCommand(
        depth: 12,
        searchDuration: const Duration(milliseconds: 500),
        maxDepth: 12,
      ),
      'go movetime 500 depth 12',
    );
    expect(stockfishGoCommand(depth: 15), 'go depth 15');
  });
  test(
    'go writes only numbers Stockfish 19 reads without ending the process',
    () {
      // A spent report budget, a zero or negative node cap and an out-of-range
      // depth: 19 exits on a `go` it cannot read, and movetime 0 is no limit.
      expect(
        stockfishGoCommand(
          depth: 18,
          searchDuration: const Duration(milliseconds: -40),
          maxDepth: 400,
          maxNodes: 0,
        ),
        'go movetime 1 depth 245 nodes 1',
      );
      expect(
        stockfishGoCommand(depth: 0, searchDuration: Duration.zero),
        'go movetime 1',
      );
      expect(stockfishGoCommand(depth: 0), 'go depth 1');
    },
  );
}
