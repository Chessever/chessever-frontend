import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('side line scopes leave the recorded mainline and siblings alone', () {
    final game = ChessGame.fromPgn(
      'scope',
      '1. e4 e5 (1... c5 2. Nc3) (1... e6 2. d4) 2. Nf3 *',
    );
    final parent = game.mainline.indexWhere(
      (move) => move.variations?.length == 2,
    );
    expect(parent, greaterThanOrEqualTo(0));
    final target = ChessGameNavigatorState(
      game: game,
      movePointer: [parent, 0, 0],
    );
    expect(NotationDeleteScope.variation.isAvailable(target), isTrue);
    expect(NotationDeleteScope.remaining.isAvailable(target), isTrue);
    expect(NotationDeleteScope.previous.isAvailable(target), isTrue);
    final nav = ChessGameNavigator(game);
    nav.deleteContinuationAfterPointer(target.movePointer);
    expect(nav.state.game.mainline.map((m) => m.san), ['e4', 'e5', 'Nf3']);
    final branches = nav.state.game.mainline[parent].variations!;
    expect(branches.first.map((m) => m.san), ['c5']);
    expect(branches.last, same(game.mainline[parent].variations!.last));
    expect(NotationDeleteScope.remaining.isAvailable(nav.state), isFalse);
    nav.deleteVariationAtPointer(target.movePointer);
    expect(
      nav.state.game.mainline[parent].variations!.single,
      same(branches.last),
    );
    expect(nav.state.movePointer, [parent]);
  });

  test('first and last mainline moves offer only applicable scopes', () {
    final game = ChessGame.fromPgn('scope', '1. e4 e5 *');
    List<NotationDeleteScope> scopes(List<int> pointer) => NotationDeleteScope
        .values
        .where(
          (scope) => scope.isAvailable(
            ChessGameNavigatorState(game: game, movePointer: pointer),
          ),
        )
        .toList();
    expect(scopes([0]), [NotationDeleteScope.remaining]);
    expect(scopes([1]), [NotationDeleteScope.previous]);
    for (final pointer in <List<int>>[
      [],
      [-1],
      [9],
      [0, 0],
    ]) {
      expect(scopes(pointer), isEmpty);
    }
  });

  test('previous moves re-root a nested line before the chosen move', () {
    final original = ChessGame.fromPgn(
      'g',
      '1. e4 e5 (1... c5 2. Nc3 (2. Nf3 d6) Nc6) 2. Nf3 Nc6 *',
    );
    final nav = ChessGameNavigator(original);
    List<int>? findBranch(List<ChessMove> line, List<int> prefix) {
      for (var i = 0; i < line.length; i++) {
        if (prefix.length >= 4 && line[i].san == 'Nf3') return [...prefix, i];
        final branches = line[i].variations ?? const <ChessLine>[];
        for (var j = 0; j < branches.length; j++) {
          final found = findBranch(branches[j], [...prefix, i, j]);
          if (found != null) return found;
        }
      }
      return null;
    }

    final pointer = findBranch(original.mainline, [])!;
    final selected = ChessGameNavigatorState(
      game: original,
      movePointer: pointer,
    );
    expect(selected.currentMove?.san, 'Nf3');
    final path = selected.fullMovePath;
    nav.deletePreviousMovesAtPointer(pointer);
    expect(nav.state.game.startingFen, path[path.length - 2].fen);
    expect(nav.state.game.mainline.map((m) => m.san), ['Nf3', 'd6']);
    expect(nav.state.game.metadata['SetUp'], '1');
    expect(nav.state.game.metadata['FEN'], nav.state.game.startingFen);
    expect(nav.state.movePointer, [0]);
    final pgn = exportGameToPgn(nav.state.game);
    expect(pgn, isNot(contains('localNotationCut')));
    final roundTrip = ChessGame.fromPgn('g2', pgn);
    expect(roundTrip.startingFen, nav.state.game.startingFen);
    expect(roundTrip.mainline.map((m) => m.san), ['Nf3', 'd6']);
    final saved = ChessGame.fromJson(nav.state.game.toJson());
    final restored = ChessGameNavigator(saved);
    restored.updateWithLatestGame(original, goToTail: true);
    expect(restored.state.game, same(saved));
    expect(original.mainline.map((m) => m.san), ['e4', 'e5', 'Nf3', 'Nc6']);
  });
}
