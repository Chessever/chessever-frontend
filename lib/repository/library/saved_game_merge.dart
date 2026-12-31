import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/notation/notation_pointer.dart';
import 'package:collection/collection.dart';

/// The columns that hold what a reader made of a saved game. Comments and
/// marks are kept by a move's address in the tree, so the three only make
/// sense together.
const savedGameContentColumns = ['chess_game', 'variation_comments', 'move_nags'];

typedef _Json = Map<String, dynamic>;

bool _same(Object? a, Object? b) => const DeepCollectionEquality().equals(a, b);

/// What a value becomes when this phone has [mine] and the account [theirs],
/// both made from [base]: the side that changed it, and mine when both did.
T _choose<T>(T base, T mine, T theirs) => _same(mine, base) ? theirs : mine;

/// Joins this phone's columns of a saved game with those of the account when
/// another device changed them meanwhile.
///
/// [base] is what this phone last showed or sent, [mine] the columns it is
/// about to write, [theirs] the account's row. A line, comment or mark either
/// side added stays; one that a side removed goes, unless the other has added
/// to it. Without [base] (nothing known of what this phone started from)
/// nothing at all is removed.
///
/// Returns the columns to write: those of [mine] and any of
/// [savedGameContentColumns] that end up different from the account's.
/// [foreign] says that they hold something this phone does not show.
({Map<String, Object?> columns, bool foreign}) mergeSavedGame({
  required Map<String, Object?> base,
  required Map<String, Object?> mine,
  required Map<String, Object?> theirs,
}) {
  final known = savedGameContentColumns.every(base.containsKey);
  bool changed(Map<String, Object?> side) => savedGameContentColumns.any(
    (column) => side.containsKey(column) && !_same(side[column], base[column]),
  );
  if (known && !changed(theirs)) return (columns: mine, foreign: false);

  Object? own(String column) =>
      mine[column] ?? base[column] ?? theirs[column];
  final myGame = own('chess_game');
  final theirGame = theirs['chess_game'];
  final baseGame = base['chess_game'];
  if (myGame is! _Json || theirGame is! _Json) {
    return (columns: mine, foreign: false);
  }
  // One side cut the moves before a position off: the two trees no longer
  // start at the same place, and this phone's stands.
  if (myGame['sf'] != theirGame['sf']) return (columns: mine, foreign: false);

  final merge = _Merge(
    base: baseGame is _Json && baseGame['sf'] == myGame['sf']
        ? _Side(baseGame, base['variation_comments'], base['move_nags'])
        : null,
    mine: _Side(myGame, own('variation_comments'), own('move_nags')),
    theirs: _Side(theirGame, theirs['variation_comments'], theirs['move_nags']),
  )..run();

  final game = <String, dynamic>{
    for (final key in {...theirGame.keys, ...myGame.keys})
      if (key != 'm')
        if (_choose(
              baseGame is _Json ? baseGame[key] : null,
              myGame[key],
              theirGame[key],
            )
            case final value?)
          key: value,
    'm': merge.line,
  };
  final merged = <String, Object?>{
    'chess_game': game,
    'variation_comments': merge.comments,
    'move_nags': merge.nags,
  };
  final columns = <String, Object?>{
    for (final MapEntry(:key, :value) in mine.entries)
      if (!savedGameContentColumns.contains(key)) key: value,
    for (final MapEntry(:key, :value) in merged.entries)
      if (!_same(value, theirs[key])) key: value,
  };
  if (columns['analysis_state'] case final Map<dynamic, dynamic> state) {
    if (state['move_pointer'] case final List<dynamic> pointer) {
      columns['analysis_state'] = {
        ...state,
        'move_pointer': merge.whereMineWent(pointer.cast<int>()),
      };
    }
  }
  return (
    columns: columns,
    foreign: savedGameContentColumns.any(
      (column) => !_same(merged[column], own(column)),
    ),
  );
}

/// One version of the game, as a tree: a line's next move is the first child
/// of the move before it, and its alternatives are the others.
class _Side {
  _Side(_Json game, Object? comments, Object? nags)
    : comments = comments is Map ? comments.cast<String, dynamic>() : const {},
      nags = nags is Map ? nags.cast<String, dynamic>() : const {} {
    _read(root, game['m'] as List? ?? const [], const []);
  }

  final Map<String, dynamic> comments;
  final Map<String, dynamic> nags;
  final root = _Node(const {}, '');

  void _read(_Node parent, List<dynamic> line, List<int> path) {
    var before = parent;
    for (final (i, raw) in line.indexed) {
      final move = (raw as Map).cast<String, dynamic>();
      final node = _Node(
        {...move}..remove('v'),
        NotationPointer.encode([...path, i]),
      );
      // A line's own next move leads; what was read of the alternatives to it
      // hung on the move before.
      before.children.insert(i == 0 ? before.children.length : 0, node);
      for (final (v, variation) in (move['v'] as List? ?? const []).indexed) {
        final first = (variation as List).firstOrNull;
        if (first is! Map) continue;
        final insteadOfThis = isAlternativeToMove(
          ChessMove.fromJson(move),
          [ChessMove.fromJson(first.cast<String, dynamic>())],
        );
        _read(insteadOfThis ? before : node, variation, [...path, i, v]);
      }
      before = node;
    }
  }
}

class _Node {
  _Node(this.move, this.address);

  /// The move as stored, without its variations.
  final _Json move;

  /// Where it stands in its own version of the game.
  final String address;
  final children = <_Node>[];

  /// Two moves from one position never leave the pieces the same, however a
  /// client writes castling or the rest of the FEN.
  late final String _key = '${move['f']}'.split(' ').first;
}

class _Merge {
  _Merge({required this.base, required this.mine, required this.theirs});

  final _Side? base;
  final _Side mine;
  final _Side theirs;

  /// Where each move of a version ended up.
  final _myPlaces = <String, String>{};

  final comments = <String, dynamic>{};
  final nags = <String, dynamic>{};
  late final List<_Json> line;

  void run() {
    final root = _node(base?.root, mine.root, theirs.root);
    line = _write(root, const []);
    // What hangs on no move: the text over the game.
    for (final (from, to) in [
      ((_Side side) => side.comments, comments),
      ((_Side side) => side.nags, nags),
    ]) {
      final placed = {..._myPlaces.keys, ..._theirPlaces};
      for (final key in {...from(theirs).keys, ...from(mine).keys}) {
        if (placed.contains(key) || to.containsKey(key)) continue;
        final value = _choose(
          base == null ? null : from(base!)[key],
          from(mine)[key],
          from(theirs)[key],
        );
        if (value != null) to[key] = value;
      }
    }
  }

  final _theirPlaces = <String>{};

  List<int> whereMineWent(List<int> pointer) {
    // The nearest move before one that is gone.
    for (var length = pointer.length; length > 0; length -= 2) {
      final place = _myPlaces[NotationPointer.encode(pointer.sublist(0, length))];
      if (place != null) return NotationPointer.decode(place);
    }
    return const [];
  }

  _Merged _node(_Node? base, _Node? mine, _Node? theirs) {
    final merged = _Merged(base: base, mine: mine, theirs: theirs);
    final left = [...?theirs?.children];
    final old = [...?base?.children];
    _Node? take(List<_Node> from, _Node like) {
      final at = from.indexWhere((node) => node._key == like._key);
      return at < 0 ? null : from.removeAt(at);
    }

    for (final child in mine?.children ?? const <_Node>[]) {
      final before = take(old, child);
      final other = take(left, child);
      // Removed there, and nothing new here.
      if (other == null && before != null && _untouched(before, child, this.mine)) {
        continue;
      }
      merged.children.add(_node(before, child, other));
    }
    final added = <_Merged>[];
    for (final child in left) {
      final before = take(old, child);
      // Removed here, and nothing new there.
      if (before != null && _untouched(before, child, this.theirs)) continue;
      added.add(_node(before, null, child));
    }
    merged.children.addAll(added);
    // The line goes on as it does here, unless only the other side changed how.
    final leads = theirs?.children.firstOrNull;
    if (leads != null &&
        base != null &&
        mine?.children.firstOrNull?._key == base.children.firstOrNull?._key) {
      final at = merged.children.indexWhere((c) => identical(c.theirs, leads));
      if (at > 0) merged.children.insert(0, merged.children.removeAt(at));
    }
    return merged;
  }

  /// Whether [now], in [side], is [before] with nothing added or written on it.
  bool _untouched(_Node before, _Node now, _Side side) {
    final base = this.base!;
    if (!_same(before.move, now.move) ||
        !_same(base.comments[before.address], side.comments[now.address]) ||
        !_same(base.nags[before.address], side.nags[now.address])) {
      return false;
    }
    return now.children.every((child) {
      final was = before.children.firstWhereOrNull((b) => b._key == child._key);
      return was != null && _untouched(was, child, side);
    });
  }

  List<_Json> _write(_Merged parent, List<int> path) {
    final result = <_Json>[];
    var from = parent;
    var index = 0;
    // The first move of the game has no move before it: its alternatives hang
    // on the move itself.
    var pending = path.isEmpty ? parent.children.skip(1).toList() : <_Merged>[];
    while (from.children.isNotEmpty) {
      final next = from.children.first;
      final at = [...path, index];
      _place(next, at);
      final others = [...pending, ...next.children.skip(1)];
      pending = const [];
      result.add({
        ...next.move,
        if (others.isNotEmpty)
          'v': [
            for (final (v, branch) in others.indexed)
              _writeBranch(branch, [...at, v]),
          ],
      });
      from = next;
      index++;
    }
    return result;
  }

  List<_Json> _writeBranch(_Merged first, List<int> path) =>
      _write(_Merged(base: null, mine: null, theirs: null)..children.add(first), path);

  void _place(_Merged node, List<int> at) {
    final place = NotationPointer.encode(at);
    final (b, m, t) = (node.base, node.mine, node.theirs);
    if (m != null) _myPlaces[m.address] = place;
    if (t != null) _theirPlaces.add(t.address);
    for (final (from, to) in [
      ((_Side side) => side.comments, comments),
      ((_Side side) => side.nags, nags),
    ]) {
      final mine = m == null ? null : from(this.mine)[m.address];
      final theirs = t == null ? null : from(this.theirs)[t.address];
      final value = m == null
          ? theirs
          : t == null
          ? mine
          : _choose(b == null ? null : from(base!)[b.address], mine, theirs);
      if (value != null) to[place] = value;
    }
  }
}

class _Merged {
  _Merged({required this.base, required this.mine, required this.theirs});

  final _Node? base;
  final _Node? mine;
  final _Node? theirs;
  final children = <_Merged>[];

  _Json get move {
    final (b, m, t) = (base?.move, mine?.move, theirs?.move);
    if (m == null || t == null) return m ?? t ?? const {};
    final joined = {
      for (final key in {...t.keys, ...m.keys})
        key: _choose(b?[key], m[key], t[key]),
    };
    return joined..removeWhere((key, v) => v == null && !m.containsKey(key));
  }
}
