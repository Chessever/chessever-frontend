import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_search_info.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads the search depth, rank, rounded nodes and signed raw score', () {
    final info = StockfishSearchInfo(
      'info depth 16 seldepth 24 multipv 2 score cp -41 nodes 123500 '
      'nps 5123 hashfull 11 tbhits 0 time 112 pv e2e4 e7e5',
    );
    expect((info.depth, info.rank, info.knodes), (16, 2, 124));
    final pv = info.variation!;
    expect((pv.cp, pv.moves, pv.whitePerspective), (-41, 'e2e4 e7e5', false));
    expect(StockfishSearchInfo('info seldepth 9 pv e2e4').depth, isNull);
    expect(StockfishSearchInfo('info depth 9 currmove e2e4').hasMoves, false);
  });

  test('report and board share the exact same parsed variation', () {
    final info = StockfishSearchInfo('info depth 9 score mate -2 pv e1f1');
    final iteration = StockfishReportIteration(1)..addInfo(info);
    expect(identical(iteration.pvs.single, info.variation), true);
    final pv = info.variation!;
    expect((pv.cp, pv.mate, pv.isMate), (-100000, -2, true));
    expect(
      StockfishSearchInfo(
        'info depth 10 score cp 10 upperbound pv e2e4',
      ).variation,
      isNull,
    );
  });

  test(
    'live PVs publish rank changes once and keep earlier snapshots stable',
    () {
      final updates = StockfishPvUpdates();
      final a = Pv(moves: 'd2d4 d7d5', cp: 22);
      final b = Pv(moves: 'c2c4 e7e5', cp: 18);
      final ranks = [a, Pv(moves: '', cp: 0)];
      final first = updates.next(ranks, 15)!;
      expect(first, [a]);
      ranks[1] = b;
      expect(updates.next(ranks, 15), [a, b]);
      expect(first, [a]);
      ranks[0] = Pv(moves: a.moves, cp: a.cp);
      expect(updates.next(ranks, 15), isNull);
      expect(updates.next(ranks, 14), isNull);
      expect(updates.next(ranks, 16), [ranks[0], b]);
      ranks[1] = Pv(moves: b.moves, cp: b.cp + 1);
      expect(updates.next(ranks, 16), [ranks[0], ranks[1]]);
    },
  );
}
