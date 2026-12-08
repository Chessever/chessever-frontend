import 'package:dartchess/dartchess.dart';

/// The identity of a chess position: placement, side to move, castling and
/// the en-passant square, which dartchess writes only when a capture is
/// legal. The clock counters are not part of it. The server keys its
/// position index on the same four fields.
String repertoirePositionKey(String fen) => fen.split(' ').take(4).join(' ');

/// What a Repertoire feed matches a game by: its mainline passes through one
/// of [positionKeys], or its ECO code is one of [ecoCodes].
///
/// Lists are sorted and hold no duplicate, so two matches built from the same
/// entries in any order are equal. It is the key of the feed's provider.
class RepertoireMatch {
  RepertoireMatch({
    Iterable<String> positionKeys = const [],
    Iterable<String> ecoCodes = const [],
    Iterable<String> fallbackEcoCodes = const [],
  }) : positionKeys = _sortedUnique(positionKeys.map((key) => key.trim())),
       ecoCodes = _sortedUnique(ecoCodes.map(_code)),
       fallbackEcoCodes = _sortedUnique(
         ecoCodes.followedBy(fallbackEcoCodes).map(_code),
       );

  const RepertoireMatch._empty()
    : positionKeys = const [],
      ecoCodes = const [],
      fallbackEcoCodes = const [];

  /// Matches no game.
  static const RepertoireMatch empty = RepertoireMatch._empty();

  /// Every entry of [matches] together.
  factory RepertoireMatch.union(Iterable<RepertoireMatch> matches) {
    final all = matches.toList(growable: false);
    return RepertoireMatch(
      positionKeys: all.expand((match) => match.positionKeys),
      ecoCodes: all.expand((match) => match.ecoCodes),
      fallbackEcoCodes: all.expand((match) => match.fallbackEcoCodes),
    );
  }

  /// Four-field FEN keys ([repertoirePositionKey]): saved positions, and
  /// the end position of each named line that replays.
  final List<String> positionKeys;

  /// Exact three-character ECO codes: whole codes and families, and a named
  /// line whose moves do not replay.
  final List<String> ecoCodes;

  /// The ECO codes of every opening, named lines included: the query for a
  /// server without the position RPCs, which is what builds up to 39.34.1
  /// ask. Always holds [ecoCodes].
  final List<String> fallbackEcoCodes;

  /// The ECO codes of the named lines that are matched by their end
  /// position ([fallbackEcoCodes] less [ecoCodes]). The server lists a game
  /// it has not indexed yet by these codes, as builds up to 39.34.1 did.
  List<String> get unindexedEcoCodes {
    if (fallbackEcoCodes.length == ecoCodes.length) return const [];
    final matched = ecoCodes.toSet();
    return List.unmodifiable([
      for (final code in fallbackEcoCodes)
        if (!matched.contains(code)) code,
    ]);
  }

  /// Nothing to match by. A feed for it holds no game and asks for none.
  bool get isEmpty => positionKeys.isEmpty && ecoCodes.isEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RepertoireMatch &&
          _same(other.positionKeys, positionKeys) &&
          _same(other.ecoCodes, ecoCodes) &&
          _same(other.fallbackEcoCodes, fallbackEcoCodes);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(positionKeys),
    Object.hashAll(ecoCodes),
    Object.hashAll(fallbackEcoCodes),
  );

  @override
  String toString() =>
      'RepertoireMatch(${positionKeys.length} positions, eco: $ecoCodes, '
      'fallback: $fallbackEcoCodes)';

  static String _code(String code) => code.trim().toUpperCase();

  static List<String> _sortedUnique(Iterable<String> values) =>
      List.unmodifiable(
        {
          for (final value in values)
            if (value.isNotEmpty) value,
        }.toList()..sort(),
      );

  static bool _same(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

final _sanDecoration = RegExp(r'[+#!?]');

/// The position the SAN [moves] reach from the standard start, or null when
/// there is no move or any token fails to replay legally. A line that stops
/// short is never a shallower position: the catalogue holds a row that does
/// not replay (C15 "French, Winawer, Alekhine gambit, Alatortsev variation",
/// token `Ne2-g3`).
Position? repertoireLineEnd(List<String> moves) {
  if (moves.isEmpty) return null;
  Position position = Chess.initial;
  for (final token in moves) {
    final Move? move;
    try {
      move = position.parseSan(token.trim().replaceAll(_sanDecoration, ''));
    } catch (_) {
      return null;
    }
    if (move == null || !position.isLegal(move)) return null;
    position = position.play(move);
  }
  return position;
}

/// What one saved opening matches by.
///
/// A named line ([aggregate] false) whose [moves] all replay is its end
/// position, however a game reached it. A whole code or family, and a line
/// that does not replay, are their exact [ecoCodes].
RepertoireMatch repertoireOpeningMatch({
  required Iterable<String> ecoCodes,
  required List<String> moves,
  required bool aggregate,
}) {
  final end = aggregate ? null : repertoireLineEnd(moves);
  return end == null
      ? RepertoireMatch(ecoCodes: ecoCodes)
      : RepertoireMatch(
          positionKeys: [repertoirePositionKey(end.fen)],
          fallbackEcoCodes: ecoCodes,
        );
}

/// What one saved position matches by: the key of its dartchess FEN. A FEN
/// dartchess cannot read keeps its own first four fields.
RepertoireMatch repertoirePositionMatch(String fen) {
  var normal = fen.trim();
  try {
    normal = Chess.fromSetup(Setup.parseFen(normal)).fen;
  } on FormatException {
    // Kept as written.
  } on PositionSetupException {
    // Kept as written.
  }
  return RepertoireMatch(positionKeys: [repertoirePositionKey(normal)]);
}
