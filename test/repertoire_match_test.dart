import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

String _fenAfter(List<String> sans) {
  Position position = Chess.initial;
  for (final san in sans) {
    position = position.play(position.parseSan(san)!);
  }
  return position.fen;
}

RepertoireOpening _line(String code, List<String> moves, {String? label}) =>
    RepertoireOpening(
      OpeningSearchSelection(
        filter: GameEcoFilter.forCode(code),
        hierarchyLabel: label ?? 'Line $code',
        movePath: moves,
        isAggregate: false,
      ),
    );

RepertoireOpening _whole(String code) => RepertoireOpening(
  OpeningSearchSelection.forFilter(GameEcoFilter.forCode(code)),
);

void main() {
  const najdorf = [
    'e4',
    'c5',
    'Nf3',
    'd6',
    'd4',
    'cxd4',
    'Nxd4',
    'Nf6',
    'Nc3',
    'a6',
  ];

  test('a saved position is the key of its FEN, without the clocks', () {
    final fen = _fenAfter(najdorf);
    final position = RepertoirePosition(
      fen: fen,
      title: 'Najdorf',
      moves: najdorf,
    );

    expect(position.match.positionKeys, [RepertoirePosition.keyOf(fen)]);
    expect(position.match.positionKeys.single.split(' '), hasLength(4));
    expect(position.match.ecoCodes, isEmpty);
    expect(position.match.fallbackEcoCodes, isEmpty);
    expect(position.match.isEmpty, isFalse);
    // Other clock counters are the same position.
    final parts = fen.split(' ');
    final later = [...parts.take(4), '7', '31'].join(' ');
    expect(repertoirePositionMatch(later), position.match);
  });

  test('an en-passant square nobody can capture on is not part of the key', () {
    // After 1.e4 no black pawn attacks e3: dartchess writes "-", and a FEN
    // from elsewhere that names e3 is the same position.
    const loose = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1';
    expect(
      repertoirePositionMatch(loose),
      repertoirePositionMatch(_fenAfter(['e4'])),
    );
    expect(
      repertoirePositionMatch(loose).positionKeys.single,
      'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -',
    );
  });

  test('a named line that replays is the position it ends on', () {
    final opening = _line('B90', najdorf);

    expect(opening.match.positionKeys, [
      RepertoirePosition.keyOf(_fenAfter(najdorf)),
    ]);
    expect(opening.match.ecoCodes, isEmpty, reason: 'never the whole code');
    expect(opening.match.fallbackEcoCodes, ['B90']);
    expect(opening.positionFen, _fenAfter(najdorf));
  });

  test('check and annotation marks do not stop a line from replaying', () {
    final marked = _line('C20', [
      'e4',
      'e5',
      'Qh5!?',
      'Nc6',
      'Bc4',
      'g6',
      'Qf3',
      'Nf6',
      'Qb3',
      'Nd4',
      'Bxf7+',
    ]);
    expect(marked.match.positionKeys, hasLength(1));
    expect(marked.match.ecoCodes, isEmpty);
  });

  test('transposed lines share one key', () {
    final a = _line('D06', ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6'], label: 'a');
    final b = _line('D35', ['c4', 'e6', 'Nc3', 'd5', 'd4', 'Nf6'], label: 'b');
    final c = _line('A13', ['d4', 'Nf6', 'c4', 'e6', 'Nc3', 'd5'], label: 'c');
    expect(a.id, isNot(b.id));

    final match = repertoireMatchOf(openings: [a, b, c]);
    expect(match.positionKeys, hasLength(1));
    expect(match.ecoCodes, isEmpty);
    expect(match.fallbackEcoCodes, ['A13', 'D06', 'D35']);
  });

  test(
    'the catalogue line that does not replay falls back to its ECO code',
    () {
      final row = searchOpeningSuggestions(
        'Alatortsev',
      ).firstWhere((hit) => hit.movePath.contains('Ne2-g3'));
      expect(row.filter.code, 'C15');
      expect(row.isAggregate, isFalse);
      expect(repertoireLineEnd(row.movePath), isNull);

      final opening = RepertoireOpening(row.selection);
      expect(
        opening.match.positionKeys,
        isEmpty,
        reason: 'no shallower position',
      );
      expect(opening.match.ecoCodes, ['C15']);
      expect(opening.match.fallbackEcoCodes, ['C15']);
      expect(opening.positionFen, isNull);
    },
  );

  test('a line stops being a position at its first bad token', () {
    for (final moves in [
      <String>[],
      ['e4', 'e5', 'Ke3'],
      ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Bxc7'],
      ['e4', 'e5', '??'],
      ['e4', 'e5', 'Nf3', ''],
    ]) {
      final match = repertoireOpeningMatch(
        ecoCodes: const ['c60'],
        moves: moves,
        aggregate: false,
      );
      expect(match.positionKeys, isEmpty, reason: '$moves');
      expect(match.ecoCodes, ['C60'], reason: '$moves');
    }
  });

  test('a whole code and a family are their ECO codes, never a position', () {
    final code = _whole('B90');
    expect(code.selection.isAggregate, isTrue);
    expect(code.match.positionKeys, isEmpty);
    expect(code.match.ecoCodes, ['B90']);
    expect(code.positionFen, isNull);

    final sicilian = RepertoireOpening(
      OpeningSearchSelection.forFilter(GameEcoFilter.forFamily('B20-B99')),
    );
    expect(sicilian.selection.filter.isFamily, isTrue);
    expect(sicilian.match.positionKeys, isEmpty);
    expect(sicilian.match.ecoCodes, hasLength(80));
    expect(sicilian.match.ecoCodes.first, 'B20');
    expect(sicilian.match.ecoCodes.last, 'B99');

    // A family row saved without the aggregate flag is still its codes.
    final flagless = RepertoireOpening(
      OpeningSearchSelection(
        filter: sicilian.selection.filter,
        hierarchyLabel: 'Sicilian',
        movePath: const ['e4', 'c5'],
        isAggregate: false,
      ),
    );
    expect(flagless.match, sicilian.match);
  });

  test('a repertoire is every entry together, sorted, each key once', () {
    final fen = _fenAfter(najdorf);
    final openings = [
      _whole('C42'),
      _line('B90', najdorf),
      _whole('B90'),
      _line('C15', [
        'e4',
        'e6',
        'd4',
        'd5',
        'Nc3',
        'Bb4',
        'Nge2',
        'dxe4',
        'a3',
        'Be7',
        'Nxe4',
        'Nf6',
        'Ne2-g3',
      ]),
    ];
    final positions = [
      // The same position the Najdorf line ends on, saved as a position too.
      RepertoirePosition(fen: fen, title: 'Najdorf', moves: najdorf),
      RepertoirePosition(
        fen: _fenAfter(['d4', 'Nf6', 'c4', 'g6']),
        title: 'KID',
        moves: const [],
      ),
    ];

    final match = repertoireMatchOf(openings: openings, positions: positions);
    expect(match.positionKeys, hasLength(2));
    expect(match.positionKeys, [...match.positionKeys]..sort());
    expect(match.ecoCodes, ['B90', 'C15', 'C42']);
    expect(match.fallbackEcoCodes, ['B90', 'C15', 'C42']);

    final reversed = repertoireMatchOf(
      openings: openings.reversed,
      positions: positions.reversed,
    );
    expect(reversed, match);
    expect(reversed.hashCode, match.hashCode);
    expect(
      RepertoireMatch.union([
        for (final opening in openings) opening.match,
        for (final position in positions) position.match,
      ]),
      match,
    );
  });

  test('positions alone make a match, nothing saved makes none', () {
    final only = repertoireMatchOf(
      positions: [
        RepertoirePosition(
          fen: _fenAfter(['e4', 'e5']),
          title: 'Open game',
          moves: const [],
        ),
      ],
    );
    expect(only.isEmpty, isFalse);
    expect(only.fallbackEcoCodes, isEmpty, reason: 'no ECO query can stand in');

    expect(repertoireMatchOf().isEmpty, isTrue);
    expect(repertoireMatchOf(), RepertoireMatch.empty);
    expect(RepertoireMatch(ecoCodes: const [' b90 ', 'B90', '']).ecoCodes, [
      'B90',
    ]);
  });

  test('a match differs when any side of it differs', () {
    final line = _line('B90', najdorf).match;
    expect(line, isNot(_whole('B90').match));
    expect(line, isNot(RepertoireMatch(positionKeys: line.positionKeys)));
    expect(
      line,
      RepertoireMatch(
        positionKeys: line.positionKeys,
        fallbackEcoCodes: const ['B90'],
      ),
    );
  });
}
