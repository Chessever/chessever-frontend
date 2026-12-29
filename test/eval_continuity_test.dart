import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/chessboard/provider/eval_continuity.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/chess_progress_bar.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Game 13 incident, recorded: after 42.Qe2 the board showed 0.0 at
/// depth 37-43 with best line 42...Qc3; after Black played that very move,
/// a fresh search showed -1.1 at depth 24 for the same continuation.
const _beforeFen = '6k1/2q2pb1/3Np2p/p2pP1p1/P5P1/1P5P/4QPK1/8 b - - 8 42';
const _afterFen = '6k1/5pb1/3Np2p/p2pP1p1/P5P1/1Pq4P/4QPK1/8 w - - 9 43';

/// The shown parent eval after 42.Qe2 (White perspective, depth 43), as the
/// board displayed it: best line 42...Qc3 scoring 0.00.
CloudEval _parentEval() => CloudEval(
  fen: _beforeFen,
  knodes: 6912,
  depth: 43,
  pvs: [
    Pv(moves: 'c7c3 e2b5 c3e5 b5e8 g8h7 e8d7', cp: 0),
    Pv(moves: 'g7h8 e2e3', cp: 4),
    Pv(moves: 'd5d4 e2e3', cp: 12),
  ],
  requestedMultiPv: 3,
);

void main() {
  group('continuitySeedEval (contract 4.2)', () {
    test('the played top line seeds the child at parent depth - 1', () {
      final seed = continuitySeedEval(
        parent: _parentEval(),
        parentFen: _beforeFen,
        childFen: _afterFen,
      );

      expect(seed, isNotNull);
      expect(seed!.fen, _afterFen);
      expect(seed.depth, 42);
      expect(seed.pvs, hasLength(1));
      expect(seed.pvs.single.cp, 0);
      expect(seed.pvs.single.moves, 'e2b5 c3e5 b5e8 g8h7 e8d7');
      expect(seed.pvs.single.whitePerspective, isTrue);
    });

    test('a played second line seeds from that line\'s score', () {
      // 42...Bh8 (g7h8) is line 2 of the parent eval above.
      final seed = continuitySeedEval(
        parent: _parentEval(),
        parentFen: _beforeFen,
        childFen: '6kb/2q2p2/3Np2p/p2pP1p1/P5P1/1P5P/4QPK1/8 w - - 9 43',
      );
      expect(seed, isNotNull);
      expect(seed!.pvs.single.cp, 4);
      expect(seed.pvs.single.moves, 'e2e3');
    });

    test('an unpredicted move seeds nothing', () {
      // 42...d4 was in none of the shown lines.
      final seed = continuitySeedEval(
        parent: _parentEval(),
        parentFen: _beforeFen,
        childFen: '6k1/2q2pb1/3Np2p/p5p1/P2p2P1/1P5P/4QPK1/8 w - - 9 43',
      );
      expect(seed, isNull);
    });

    test('same position and empty parents seed nothing', () {
      expect(
        continuitySeedEval(
          parent: _parentEval(),
          parentFen: _beforeFen,
          childFen: _beforeFen,
        ),
        isNull,
      );
      expect(
        continuitySeedEval(
          parent: CloudEval(fen: _beforeFen, knodes: 0, depth: 0, pvs: []),
          parentFen: _beforeFen,
          childFen: _afterFen,
        ),
        isNull,
      );
    });

    test('a side-to-move parent line is normalised to White first', () {
      // Raw engine line: Black to move scored -25 for the side to move,
      // i.e. White is +25. The seed must carry the White-perspective score.
      final parent = CloudEval(
        fen: _beforeFen,
        knodes: 10,
        depth: 30,
        pvs: [Pv(moves: 'c7c3 e2b5', cp: -25, whitePerspective: false)],
        requestedMultiPv: 1,
      );
      final seed = continuitySeedEval(
        parent: parent,
        parentFen: _beforeFen,
        childFen: _afterFen,
      );
      expect(seed!.pvs.single.cp, 25);
      expect(seed.depth, 29);
    });

    test('mate distances step down when the mating side just moved', () {
      Pv matePv(int mate) => Pv(
        moves: 'c7c3 e2b5',
        cp: mate.sign * 100000,
        isMate: true,
        mate: mate,
      );
      // Black mates in 2 from the parent; Black just moved: mate in 1.
      final blackMates = continuitySeedEval(
        parent: CloudEval(
          fen: _beforeFen,
          knodes: 1,
          depth: 25,
          pvs: [matePv(-2)],
          requestedMultiPv: 1,
        ),
        parentFen: _beforeFen,
        childFen: _afterFen,
      );
      expect(blackMates!.pvs.single.mate, -1);

      // White mates in 3 but Black just moved: unchanged.
      final whiteMates = continuitySeedEval(
        parent: CloudEval(
          fen: _beforeFen,
          knodes: 1,
          depth: 25,
          pvs: [matePv(3)],
          requestedMultiPv: 1,
        ),
        parentFen: _beforeFen,
        childFen: _afterFen,
      );
      expect(whiteMates!.pvs.single.mate, 3);
    });
  });

  group('deepest wins (contract 4.1)', () {
    final seed = CloudEval(
      fen: _afterFen,
      knodes: 6912,
      depth: 42,
      pvs: [Pv(moves: 'e2b5 c3e5 b5e8 g8h7 e8d7', cp: 0)],
      requestedMultiPv: 1,
    );

    // The recorded shallow search after 42...Qc3 (SF19, 1 thread, 32 MB,
    // 5 s): -1.09 at depth 24.
    final shallowLocal = CloudEval(
      fen: _afterFen,
      knodes: 2400,
      depth: 24,
      pvs: [
        Pv(moves: 'e2b5 c3e5 b5e8 g8h7 e8d7 d5d4', cp: -109),
        Pv(moves: 'e2d1 g7e5', cp: -320),
        Pv(moves: 'e2f3 c3f3', cp: -350),
      ],
      requestedMultiPv: 3,
    );

    test('the shallow incident search never replaces the seed', () {
      expect(cloudEvalReplaces(shallowLocal, seed), isFalse);
      expect(deepestCloudEval(seed, shallowLocal), same(seed));
    });

    test('a deeper search replaces the seed', () {
      final deeper = CloudEval(
        fen: _afterFen,
        knodes: 9000,
        depth: 43,
        pvs: shallowLocal.pvs,
        requestedMultiPv: 3,
      );
      expect(cloudEvalReplaces(deeper, seed), isTrue);
    });

    test('equal depth replaces only with more lines', () {
      final wider = CloudEval(
        fen: _afterFen,
        knodes: 6912,
        depth: 42,
        pvs: shallowLocal.pvs,
        requestedMultiPv: 3,
      );
      expect(cloudEvalReplaces(wider, seed), isTrue);

      final narrower = CloudEval(
        fen: _afterFen,
        knodes: 6912,
        depth: 42,
        pvs: [Pv(moves: 'e2b5 c3e5', cp: -5)],
        requestedMultiPv: 1,
      );
      expect(cloudEvalReplaces(narrower, seed), isFalse);
      expect(cloudEvalReplaces(seed, seed), isFalse);
    });

    test('extra lines fill behind line 1, never replacing it', () {
      final merged = mergeCloudEvalExtraLines(
        incumbent: seed,
        filler: shallowLocal,
      );
      expect(merged.depth, 42);
      expect(merged.pvs.first.cp, 0);
      expect(merged.pvs.first.moves, 'e2b5 c3e5 b5e8 g8h7 e8d7');
      // The filler's line 1 repeats the seed's root move and is dropped;
      // its other two lines are kept.
      expect(merged.pvs, hasLength(3));
      expect(pvsRepeatARootMove(merged.pvs), isFalse);
    });
  });

  group('card perspective (contract rule 6)', () {
    test('cards never flip on whitePerspective:false', () {
      // +1.10 from White must render as a White edge even when the flag
      // says false: card sources speak White's perspective already.
      final pv = Pv(moves: 'e2b5', cp: 110, whitePerspective: false);
      final value = normalizePvToProgressValue(pv);
      expect(value, closeTo((1.10 + 5.0) / 10.0, 1e-9));
      expect(value, greaterThan(0.5));
    });

    test('mate sentinels keep their White sign on cards', () {
      final whiteMates = Pv(
        moves: 'e2b5',
        cp: 100000,
        isMate: true,
        mate: 3,
        whitePerspective: false,
      );
      expect(normalizePvToProgressValue(whiteMates), 1.0);
    });
  });

  test('cards ask once for an unknown position, again after a lost connection',
      () async {
    final lookups = ServerEvalLookups();
    var asked = 0;
    Future<CloudEval?> unknown(String _) async {
      asked++;
      return null;
    }

    await Future.wait([
      lookups.ask(_beforeFen, unknown),
      lookups.ask(_beforeFen, unknown),
    ]);
    await lookups.ask(_beforeFen, unknown);
    expect(asked, 1);

    Future<CloudEval?> offline(String _) async => throw StateError('offline');
    await expectLater(lookups.ask(_afterFen, offline), throwsStateError);
    await lookups.ask(_afterFen, unknown);
    expect(asked, 2, reason: 'a failure is not remembered as an answer');
  });

  group('pvInWhitePerspective', () {
    test('raw Black-to-move lines flip; White lines pass through', () {
      final rawBlack = Pv(
        moves: 'c7c3',
        cp: -25,
        mate: -2,
        isMate: true,
        whitePerspective: false,
      );
      final flipped = pvInWhitePerspective(rawBlack, _beforeFen);
      expect(flipped.cp, 25);
      expect(flipped.mate, 2);
      expect(flipped.whitePerspective, isTrue);

      final rawWhite = Pv(moves: 'e2b5', cp: 30, whitePerspective: false);
      expect(pvInWhitePerspective(rawWhite, _afterFen).cp, 30);
    });
  });
}
