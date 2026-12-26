import 'package:chessever2/screens/chessboard/analysis/chess_game_navigator.dart'
    show NotationDeleteScope;
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:dartchess/dartchess.dart';

/// The openings the catalog names at a position, and the one picked there.
typedef RepertoireMatches = ({
  OpeningLineMatches lines,
  OpeningSearchSelection? selected,
  bool retained,
});

/// One move of a [RepertoireNotation]. Its first child carries its line on;
/// the others start sublines.
class RepertoirePly {
  RepertoirePly({
    required this.position,
    required this.matches,
    this.parent,
    this.move,
    this.san = '',
  });

  final Position position;
  final RepertoirePly? parent;
  final Move? move;
  final String san;
  RepertoireMatches matches;
  final children = <RepertoirePly>[];
  late final int ply = (parent?.ply ?? -1) + 1;
  late final String path = parent == null
      ? ''
      : parent!.path.isEmpty
      ? move!.uci
      : '${parent!.path}/${move!.uci}';

  /// The position's identity in the Repertoire, whatever the move order.
  late final String positionKey = RepertoirePosition.keyOf(position.fen);

  /// "5." for White's fifth move, "5..." for Black's.
  String get number => '${(ply + 1) ~/ 2}${ply.isOdd ? '.' : '...'}';
}

/// The moves played on the Repertoire's board, sublines included, and the
/// one the board shows. Promote and the deletes follow the regular board's
/// ([NotationDeleteScope]); none of them touches a saved position.
class RepertoireNotation {
  RepertoireNotation() {
    reset();
  }

  late RepertoirePly root;
  late RepertoirePly current;

  /// Raised by every change of the moves, so an Undo knows it is still the
  /// last one.
  int _revision = 0;

  void reset() {
    root = RepertoirePly(
      position: Chess.initial,
      matches: (
        lines: OpeningLineMatches.empty(),
        selected: null,
        retained: false,
      ),
    );
    current = root;
    _revision++;
  }

  /// Empties the board. The returned undo brings back every move and the one
  /// the board showed, also after new moves were played.
  void Function() clear() {
    final oldRoot = root;
    final oldCurrent = current;
    reset();
    return () {
      root = oldRoot;
      current = oldCurrent;
      _revision++;
    };
  }

  /// Plays [move] from [current]: along a move already there, or as a new
  /// one, which starts a subline where the line already goes on. Without
  /// [sublines] it replaces what followed.
  void play(Move move, {required bool sublines}) {
    final previous = current;
    for (final child in previous.children) {
      if (child.move?.uci == move.uci) {
        current = child;
        return;
      }
    }
    final (position, san) = previous.position.makeSan(move);
    final lines = OpeningLineMatches.atPosition(position);
    final last = previous.matches;
    final next = RepertoirePly(
      parent: previous,
      position: position,
      move: move,
      san: san,
      matches: lines.length > 0
          ? (lines: lines, selected: null, retained: false)
          : (lines: last.lines, selected: last.selected, retained: true),
    );
    if (!sublines) previous.children.clear();
    previous.children.add(next);
    current = next;
    _revision++;
  }

  /// The moves from the start position to [ply], in order. They stay whole
  /// when "Delete Previous Moves" starts the notation later.
  static List<RepertoirePly> lineTo(RepertoirePly ply) {
    final line = <RepertoirePly>[];
    for (
      RepertoirePly? move = ply;
      move != null && move.parent != null;
      move = move.parent
    ) {
      line.add(move);
    }
    return line.reversed.toList();
  }

  /// The first move of the subline [ply] is in, or null on the main line.
  RepertoirePly? sublineHead(RepertoirePly ply) {
    for (var move = ply; !identical(move, root); move = move.parent!) {
      if (!identical(move.parent!.children.first, move)) return move;
    }
    return null;
  }

  /// Moves [ply]'s subline up one level: it becomes the line, and the line
  /// it left becomes the subline.
  void promote(RepertoirePly ply) {
    final head = sublineHead(ply);
    if (head == null) return;
    head.parent!.children
      ..remove(head)
      ..insert(0, head);
    current = head;
    _revision++;
  }

  bool canDelete(NotationDeleteScope scope, RepertoirePly ply) =>
      switch (scope) {
        NotationDeleteScope.variation => sublineHead(ply) != null,
        NotationDeleteScope.remaining => ply.children.isNotEmpty,
        NotationDeleteScope.previous => !identical(ply.parent, root),
      };

  /// Deletes [scope] at [ply]. The returned undo puts the moves back, and
  /// does nothing once the notation has changed again.
  bool Function()? delete(NotationDeleteScope scope, RepertoirePly ply) {
    if (!canDelete(scope, ply)) return null;
    final oldRoot = root;
    final oldCurrent = current;
    final changed = switch (scope) {
      NotationDeleteScope.variation => sublineHead(ply)!.parent!,
      NotationDeleteScope.remaining => ply,
      NotationDeleteScope.previous => ply.parent!,
    };
    final oldChildren = List.of(changed.children);
    switch (scope) {
      case NotationDeleteScope.variation:
        changed.children.remove(sublineHead(ply));
        current = changed;
      case NotationDeleteScope.remaining:
        // The line's own next moves; sublines from here stay, as on the
        // regular board.
        changed.children.removeAt(0);
        current = ply;
      case NotationDeleteScope.previous:
        changed.children
          ..clear()
          ..add(ply);
        root = changed;
        current = ply;
    }
    final revision = ++_revision;
    return () {
      if (_revision != revision) return false;
      changed.children
        ..clear()
        ..addAll(oldChildren);
      root = oldRoot;
      current = oldCurrent;
      _revision++;
      return true;
    };
  }
}
