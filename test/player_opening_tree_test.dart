import 'package:chessever2/screens/gamebase/services/player_opening_tree.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps backend tree snapshot moves by FEN key', () {
    final index = PlayerOpeningTreeIndex.fromSnapshot(
      PlayerOpeningTreeSnapshot.fromJson(_snapshotJson()),
    );

    final moves = index.movesForFen(Chess.initial.fen);

    expect(index.positionCount, 1);
    expect(moves, hasLength(2));
    expect(moves.first.uci, 'd2d4');
    expect(moves.first.white, 8);
    expect(moves.first.black, 3);
    expect(moves.first.draws, 4);
    expect(moves.first.total, 15);
    expect(moves.first.gameId, isNull);
    expect(moves.first.lastPlayed, DateTime.parse('2026-05-21'));
  });

  test('filters supported compact backend buckets locally', () {
    final index = PlayerOpeningTreeIndex.fromSnapshot(
      PlayerOpeningTreeSnapshot.fromJson(_snapshotJson()),
    );

    final moves = index.movesForFen(
      Chess.initial.fen,
      filters: const PlayerOpeningTreeFilterCriteria(
        playerId: 'player-uuid',
        color: 'white',
        timeControl: TimeControl.blitz,
        isOnline: true,
      ),
    );

    expect(moves, hasLength(1));
    expect(moves.single.uci, 'e2e4');
    expect(moves.single.white, 3);
    expect(moves.single.black, 0);
    expect(moves.single.draws, 0);
    expect(moves.single.total, 3);
  });

  group('last played under a filter', () {
    MoveAggregate aggregate(
      List<List<Object?>> buckets,
      PlayerOpeningTreeFilterCriteria filters,
    ) => PlayerOpeningTreeMove.fromJson({
      'u': 'e2e4',
      't': 9,
      'lp': '2026-12-20',
      'fb': buckets,
    }).toMoveAggregate(filters: filters);

    const dated = [
      ['w', 'c', 0, 2, 1, 1, 0, '2026-02-15'],
      ['w', 'b', 1, 3, 3, 0, 0, '2025-11-01'],
      ['b', 'r', 0, 4, 0, 4, 0, '2026-12-20'],
      ['b', 'b', 1, 0, 0, 0, 0, '2026-12-19'],
    ];
    const white = PlayerOpeningTreeFilterCriteria(color: 'white');

    test('is the latest date among the matching buckets', () {
      DateTime? played(PlayerOpeningTreeFilterCriteria f) =>
          aggregate(dated, f).lastPlayed;

      expect(played(white), DateTime(2026, 2, 15));
      expect(
        played(const PlayerOpeningTreeFilterCriteria(color: 'black')),
        DateTime(2026, 12, 20),
      );
      expect(
        played(
          const PlayerOpeningTreeFilterCriteria(timeControl: TimeControl.blitz),
        ),
        DateTime(2025, 11),
      );
      expect(
        played(const PlayerOpeningTreeFilterCriteria(isOnline: true)),
        DateTime(2025, 11),
      );
      expect(
        played(const PlayerOpeningTreeFilterCriteria()),
        DateTime(2026, 12, 20),
      );
    });

    test('is empty when no game matches', () {
      final none = aggregate(
        dated,
        const PlayerOpeningTreeFilterCriteria(
          color: 'black',
          timeControl: TimeControl.blitz,
        ),
      );
      expect(none.total, 0);
      expect(none.lastPlayed, isNull);
    });

    test('falls back to the move date for snapshots without bucket dates', () {
      final old = aggregate([
        for (final bucket in dated) bucket.sublist(0, 7),
      ], white);
      expect(old.total, 5);
      expect(old.lastPlayed, DateTime(2026, 12, 20));
    });

    test('reads dates from legacy bucket maps', () {
      final move = PlayerOpeningTreeMove.fromJson({
        'uci': 'e2e4',
        'lastPlayed': '2026-12-20',
        'filterBuckets': {
          'color=white|timeControl=classical|isOnline=false': {
            'total': 1,
            'white': 1,
            'lastPlayed': '2026-02-15',
          },
        },
      });
      expect(
        move.toMoveAggregate(filters: white).lastPlayed,
        DateTime(2026, 2, 15),
      );
    });
  });

  test('returns no moves for positions missing from backend snapshot', () {
    final index = PlayerOpeningTreeIndex.fromSnapshot(
      PlayerOpeningTreeSnapshot.fromJson(_snapshotJson()),
    );

    expect(index.movesForFen('8/8/8/8/8/8/8/8 w - - 0 1'), isEmpty);
  });
}

Map<String, dynamic> _snapshotJson() {
  return {
    'tid': 'v4:player-uuid:24',
    'pid': 'player-uuid',
    'mp': 24,
    'r': 0,
    'g': '2026-06-12T00:00:00.000Z',
    'fk': ['rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -'],
    'n': [
      {
        'id': 0,
        'f': 0,
        'p': 0,
        'm': [
          {
            'u': 'e2e4',
            'c': 1,
            'w': 6,
            'b': 2,
            'd': 2,
            't': 10,
            'lp': '2026-05-20',
            'fb': [
              ['w', 'b', 1, 3, 3, 0, 0],
              ['b', 'r', 0, 2, 0, 2, 0],
            ],
          },
          {
            'u': 'd2d4',
            'c': 2,
            'w': 8,
            'b': 3,
            'd': 4,
            't': 15,
            'lp': '2026-05-21',
            'fb': [
              ['w', 'c', 0, 4, 0, 0, 4],
            ],
          },
        ],
      },
    ],
  };
}
