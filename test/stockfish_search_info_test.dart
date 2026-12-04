import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_search_info.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/stockfish_transcripts.dart';

String _line(
  int depth,
  int rank,
  String score,
  String pv, {
  String bound = '',
  int nodes = 1000,
  int time = 10,
  int seldepth = 20,
}) =>
    'info depth $depth seldepth $seldepth multipv $rank score $score'
    '${bound.isEmpty ? '' : ' $bound'} nodes $nodes nps 1000 hashfull 0 '
    'tbhits 0 time $time pv $pv';

List<List<String>> _published(StockfishLineAssembler lines, List<String> raw) {
  final out = <List<String>>[];
  for (final line in raw) {
    final changed = lines.add(StockfishSearchInfo(line));
    if (changed != null) out.add(roots(changed));
  }
  return out;
}

void main() {
  group('StockfishSearchInfo', () {
    test(
      'reads the search depth, rank, rounded nodes and signed raw score',
      () {
        final info = StockfishSearchInfo(
          'info depth 16 seldepth 24 multipv 2 score cp -41 nodes 123500 '
          'nps 5123 hashfull 11 tbhits 0 time 112 pv e2e4 e7e5',
        );
        expect((info.depth, info.rank, info.knodes), (16, 2, 124));
        expect((info.seldepth, info.nodes, info.timeMs), (24, 123500, 112));
        final pv = info.variation!;
        expect(
          (pv.cp, pv.moves, pv.whitePerspective),
          (-41, 'e2e4 e7e5', false),
        );
        expect(info.rootMove, 'e2e4');
        expect(StockfishSearchInfo('info seldepth 9 pv e2e4').depth, isNull);
        expect(
          StockfishSearchInfo('info depth 9 currmove e2e4').hasMoves,
          false,
        );
      },
    );

    test('report and board share the exact same parsed variation', () {
      final info = StockfishSearchInfo('info depth 9 score mate -2 pv e1f1');
      final iteration = StockfishReportIteration(1)..addInfo(info);
      expect(identical(iteration.pvs.single, info.variation), true);
      final pv = info.variation!;
      expect((pv.cp, pv.mate, pv.isMate), (-100000, -2, true));
      final bound = StockfishSearchInfo(
        'info depth 10 score cp 10 upperbound pv e2e4',
      );
      expect(bound.variation, isNull);
      expect(bound.isBound, true);
      expect(bound.scoredLine!.cp, 10);
      expect(bound.rootMove, 'e2e4');
    });

    test('Stockfish 19 lines of a search stopped before depth 1 carry no '
        'result', () {
      // `stop` right after `go`: an empty PV (the app trims the line).
      for (final line in [
        'info depth 1 seldepth 0 multipv 1 score cp 0 nodes 0 nps 0 '
            'hashfull 0 tbhits 0 time 1 pv ',
        'info depth 1 seldepth 0 multipv 1 score cp 0 nodes 0 nps 0 '
            'hashfull 0 tbhits 0 time 1 pv',
        // A limit that had already expired: the first legal move, made up.
        'info depth 1 seldepth 0 multipv 1 score cp 0 nodes 1 nps 1000 '
            'hashfull 0 tbhits 0 time 1 pv a2a3',
      ]) {
        final info = StockfishSearchInfo(line);
        expect(info.hasMoves, false, reason: line);
        expect(info.scoredLine, isNull, reason: line);
      }
      expect(StockfishSearchInfo('info depth 0 score mate 0').hasMoves, false);
    });
  });

  group('StockfishLineAssembler', () {
    test('publishes each burst once, whole, when its last rank arrives', () {
      final lines = StockfishLineAssembler(width: 3);
      final published = _published(lines, [
        _line(10, 1, 'cp 30', 'e2e4 e7e5'),
        _line(10, 2, 'cp 20', 'd2d4 d7d5'),
        _line(10, 3, 'cp 10', 'c2c4 e7e5'),
        // Depth 11 re-sorts the ranks: d2d4 is best now.
        _line(11, 1, 'cp 35', 'd2d4 g8f6'),
        _line(11, 2, 'cp 28', 'e2e4 c7c5'),
      ]);
      expect(published, [
        ['e2e4', 'd2d4', 'c2c4'],
      ]);
      // Rank 1 and 2 of depth 11 are not shown over depth 10's rank 3 yet.
      expect(roots(lines.lines), ['e2e4', 'd2d4', 'c2c4']);
      expect(lines.depth, 10);
      expect(_published(lines, [_line(11, 3, 'cp 5', 'g1f3 d7d5')]), [
        ['d2d4', 'e2e4', 'g1f3'],
      ]);
      expect(lines.depth, 11);
    });

    test('a bound line keeps its own row: the line is shown as printed, '
        'never the old line of another move', () {
      // The 39.17.4 slot logic dropped the bound line and kept the rank's
      // previous line, here d2d4 — shown twice next to the new rank 1.
      final lines = StockfishLineAssembler(width: 3);
      _published(lines, [
        _line(10, 1, 'cp 30', 'e2e4 e7e5'),
        _line(10, 2, 'cp 20', 'd2d4 d7d5'),
        _line(10, 3, 'cp 10', 'c2c4 e7e5'),
      ]);
      final published = _published(lines, [
        _line(11, 1, 'cp 33', 'd2d4 g8f6'),
        _line(11, 2, 'cp 25', 'e2e4', bound: 'upperbound'),
        _line(10, 3, 'cp 10', 'c2c4 e7e5'),
      ]);
      expect(published, [
        ['d2d4', 'e2e4', 'c2c4'],
      ]);
      expect(lines.lines[1].cp, 25);
      expect(lines.lines[1].moves, 'e2e4');
    });

    test('a burst whose rank 1 is only a bound is dropped as a whole', () {
      final lines = StockfishLineAssembler(width: 2);
      _published(lines, [
        _line(12, 1, 'cp 40', 'e2e4 e7e5'),
        _line(12, 2, 'cp 20', 'd2d4 d7d5'),
      ]);
      final published = _published(lines, [
        _line(13, 1, 'cp 90', 'd2d4', bound: 'lowerbound'),
        _line(12, 2, 'cp 40', 'e2e4 e7e5'),
      ]);
      expect(published, isEmpty);
      lines.finish();
      expect(roots(lines.lines), ['e2e4', 'd2d4']);
      expect(lines.lines.first.cp, 40);
      expect(lines.depth, 12);
    });

    test('MultiPV 1 publishes every exact line and skips fail-high lines', () {
      final lines = StockfishLineAssembler(width: 1);
      final published = _published(lines, [
        _line(20, 1, 'cp 30', 'e2e4 e7e5'),
        _line(21, 1, 'cp 60', 'e2e4', bound: 'lowerbound'),
        _line(21, 1, 'cp 45', 'e2e4 c7c5'),
      ]);
      expect(published, [
        ['e2e4'],
        ['e2e4'],
      ]);
      expect((lines.depth, lines.lines.single.cp), (21, 45));
    });

    test('a burst narrower than the width is applied when the next burst or '
        'bestmove closes it', () {
      final lines = StockfishLineAssembler(width: 3);
      expect(_published(lines, [_line(1, 1, 'cp 10', 'e2e4')]), isEmpty);
      expect(roots(lines.finish()!), ['e2e4']);
      expect(lines.depth, 1);
    });

    test('the trailing burst of a search stopped by its clock keeps the depth '
        'its lines were searched at', () {
      final lines = StockfishLineAssembler(width: 2, movetimeMs: 500);
      _published(lines, [
        _line(18, 1, 'cp 42', 'e2e4 e7e5', time: 441),
        _line(18, 2, 'cp 26', 'd2d4 g8f6', time: 441),
      ]);
      // Iteration 19 had not searched a single root move: the same lines,
      // relabelled.
      final published = _published(lines, [
        _line(19, 1, 'cp 42', 'e2e4 e7e5', time: 500),
        _line(19, 2, 'cp 26', 'd2d4 g8f6', time: 500),
      ]);
      expect(published, isEmpty);
      expect(lines.depth, 18);
      // A search that ends on its depth keeps the last iteration's depth.
      final deep = StockfishLineAssembler(width: 1);
      _published(deep, [
        _line(13, 1, 'cp 42', 'e2e4 e7e5'),
        _line(14, 1, 'cp 42', 'e2e4 e7e5'),
      ]);
      expect(deep.depth, 14);
    });

    test(
      'lines without a move, out of order or beyond MultiPV are ignored',
      () {
        final lines = StockfishLineAssembler(width: 2, maxRank: 2);
        final published = _published(lines, [
          'info depth 9 currmove e2e4 currmovenumber 1',
          _line(9, 2, 'cp 10', 'd2d4'),
          _line(9, 1, 'cp 20', 'e2e4'),
          _line(9, 3, 'cp 0', 'c2c4'),
          _line(9, 2, 'cp 10', 'd2d4'),
        ]);
        expect(published, [
          ['e2e4', 'd2d4'],
        ]);
      },
    );
  });

  group('recorded Stockfish 18 and 19 searches', () {
    // Each fixture was replayed against the 39.17.4 slot logic in the audit;
    // the comment says what it showed there.
    test('no published or final list ever shows a move twice, and every list '
        'is one burst the engine printed', () {
      var searches = 0;
      var publishedLists = 0;
      for (final name in recordedTranscripts) {
        for (final search in readRecordedSearches(name)) {
          searches++;
          final bursts = _bursts(search);
          final replay = replayBoardLines(search);
          for (final list in [...replay.published, replay.finalLines]) {
            publishedLists++;
            final listRoots = roots(list);
            expect(
              listRoots.toSet().length,
              listRoots.length,
              reason: '$name: $listRoots',
            );
            expect(list.length, lessThanOrEqualTo(search.multiPv));
            if (list.isNotEmpty) {
              expect(
                bursts.any((burst) => _sameRoots(burst, listRoots)),
                true,
                reason: '$name: $listRoots is not a burst the engine printed',
              );
            }
          }
          // When the last burst is exact on rank 1, it is the final list as
          // the engine printed it, and row 1 is the engine's bestmove.
          final last = search.lastBurst;
          if (last.isNotEmpty && !last.first.isBound) {
            expect(replay.finalRoots, [
              for (final info in last) info.rootMove!,
            ], reason: name);
            expect(replay.finalRoots.first, search.bestmoveUci, reason: name);
          }
        }
      }
      expect(searches, 15);
      expect(publishedLists, greaterThan(150));
    });

    test('final lines of each recorded search', () {
      ReplayedLines only(String name) {
        final searches = readRecordedSearches(name);
        expect(searches, hasLength(1), reason: name);
        return replayBoardLines(searches.single);
      }

      void expectFinal(String name, List<String> rootMoves, int depth) {
        final replay = only(name);
        expect(replay.finalRoots, rootMoves, reason: name);
        expect(replay.finalDepth, depth, reason: name);
      }

      // 39.17.4: d5e6 twice, e2a6 (a lowerbound, one move) missing.
      expectFinal('01_sf19_final_duplicate_rank2_bound', [
        'd5e6',
        'e2a6',
        'd2g5',
      ], 11);
      // Stockfish 18 had the same defect: f5e4 twice.
      expectFinal('02_sf18_final_duplicate_rank2_bound', [
        'f5c2',
        'f5e4',
        'a4a3',
      ], 8);
      // The last burst's rank 1 is a lowerbound: the previous complete
      // iteration stays, bestmove b7d7 on its third row (39.17.4: b7h7 twice,
      // b7d7 gone).
      expectFinal('03_sf19_rank1_ends_on_bound_bestmove_hidden', [
        'b7h7',
        'c6b5',
        'b7d7',
      ], 11);
      // Two bound ranks in one burst (39.17.4: c3d5 twice, g1h1 gone).
      expectFinal('04_sf19_worst_multipv5', [
        'f2f3',
        'd1d2',
        'g1h1',
        'h5h4',
        'c3d5',
      ], 15);
      expectFinal('09_sf19_reprint_after_search_pv_extended', [
        'e3c5',
        'f2g3',
        'e3d4',
        'e2d3',
        'f2h4',
      ], 10);
      // Stockfish 19 prints the burst again after the search: rank 1's
      // one-move PV now carries the ponder move.
      expect(
        only(
          '09_sf19_reprint_after_search_pv_extended',
        ).finalLines.first.halfMoveCount,
        2,
      );
      // The forgotten-mate rollback reprint: bestmove follows it.
      expectFinal('10_sf19_reprint_after_search_mate_reordered', [
        'd5c5',
        'd5e6',
      ], 14);
      expectFinal('12_sf19_checkmate_root', const [], 0);
      expectFinal('15_sf19_fixA_must_show_bound_row', [
        'a6b6',
        'f6d7',
        'd6d5',
      ], 12);
      expectFinal('16_sf19_fixA_kept_score_breaks_order', [
        'f2f4',
        'a5a6',
        'g1f1',
      ], 13);
      // Past 10M nodes a burst follows every rank (39.17.4: f6d7 shown twice
      // for 6.4 s).
      expectFinal('17_sf19_past_10M_nodes_duplicate_for_seconds_TAIL', [
        'd6d5',
        'f6d7',
        'a6b6',
        'a6a5',
        'g6g5',
      ], 22);
      // The engine lost the CPU mid-burst for 143 ms: nothing half-replaced
      // is shown meanwhile.
      expectFinal('19_sf19_burst_split_in_time_transient_duplicate', [
        'b5a4',
        'b5c6',
        'b5c4',
        'b5e2',
        'b5f1',
      ], 14);

      final stopped = readRecordedSearches(
        '07_sf19_stop_before_first_iteration_empty_pv',
      );
      expect(stopped, hasLength(2));
      final first = replayBoardLines(stopped.first);
      expect(first.finalLines, isEmpty);
      expect(first.finalDepth, 0);
      expect(replayBoardLines(stopped.last).finalRoots, [
        'e4c3',
        'e4d2',
        'e4f6',
      ]);
    });
  });
}

List<List<String>> _bursts(RecordedSearch search) {
  final bursts = <List<String>>[];
  for (final line in search.lines) {
    if (!line.startsWith('info depth')) continue;
    final info = StockfishSearchInfo(line);
    if (!info.hasMoves) continue;
    if (info.rank == 1) {
      bursts.add([info.rootMove!]);
    } else if (bursts.isNotEmpty) {
      bursts.last.add(info.rootMove!);
    }
  }
  return bursts;
}

bool _sameRoots(List<String> burst, List<String> list) {
  if (burst.length != list.length) return false;
  for (var i = 0; i < burst.length; i++) {
    if (burst[i] != list[i]) return false;
  }
  return true;
}
