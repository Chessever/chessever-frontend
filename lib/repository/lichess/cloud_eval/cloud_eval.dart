class CloudEval {
  final String fen;
  final int knodes;
  final int depth;
  final List<Pv> pvs;
  final int? requestedMultiPv;

  CloudEval({
    required this.fen,
    required this.knodes,
    required this.depth,
    required this.pvs,
    this.requestedMultiPv,
  });

  factory CloudEval.fromJson(Map<String, dynamic> json) {
    return CloudEval(
      fen: json['fen'] as String,
      knodes: json['knodes'] as int,
      depth: json['depth'] as int,
      pvs: (json['pvs'] as List)
          .map((e) => Pv.fromJson(e as Map<String, dynamic>))
          .toList(),
      requestedMultiPv: json['requestedMultiPv'] as int?,
    );
  }

  Map<String, dynamic> toJson() => {
    'fen': fen,
    'knodes': knodes,
    'depth': depth,
    'pvs': pvs.map((e) => e.toJson()).toList(),
    if (requestedMultiPv != null) 'requestedMultiPv': requestedMultiPv,
  };
}

class Pv {
  final String moves;
  final int cp; // centipawns (positive = white advantage)
  final bool isMate;
  final int? mate;
  final bool whitePerspective;

  Pv({
    required this.moves,
    required this.cp,
    this.isMate = false,
    this.mate,
    bool? whitePerspective,
  }) : whitePerspective = whitePerspective ?? true;

  factory Pv.fromJson(Map<String, dynamic> json) {
    // Lichess may return moves as an array (preferred) or as a space-separated string.
    final dynamic movesField = json['moves'];
    String moves;
    if (movesField is List) {
      // Convert array of UCI moves to a single space-separated string
      moves = movesField
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .join(' ');
    } else if (movesField is String) {
      moves = movesField;
    } else {
      moves = '';
    }

    int cp = 0;
    bool isMate = false;
    int? mate;

    final dynamic mateValue = json['mate'];
    if (mateValue != null) {
      final parsedMate = int.tryParse(mateValue.toString());
      if (parsedMate != null) {
        cp = parsedMate.sign * 100_000;
        isMate = true;
        mate = parsedMate;
      }
    }

    if (!isMate) {
      final dynamic cpValue = json['cp'];
      if (cpValue is int) {
        cp = cpValue;
      } else if (cpValue != null) {
        cp = int.tryParse(cpValue.toString()) ?? 0;
      }
    }

    final bool perspective = (json['whitePerspective'] as bool?) ?? true;

    return Pv(
      moves: moves,
      cp: cp,
      isMate: isMate,
      mate: mate,
      whitePerspective: perspective,
    );
  }

  Map<String, dynamic> toJson() => {
    'moves': moves,
    if (cp.abs() != 100_000) 'cp': cp,
    'isMate': isMate,
    'mate': mate,
    'whitePerspective': whitePerspective,
  };
}

int _countHalfMoves(String moves) {
  if (moves.isEmpty) return 0;
  final tokens = moves.trim().isEmpty
      ? const <String>[]
      : moves.trim().split(RegExp(r'\s+'));
  return tokens.length;
}

extension PvQuality on Pv {
  int get halfMoveCount => _countHalfMoves(moves);

  int get fullMoveCount => (halfMoveCount / 2).floor();

  bool hasMinFullMoves(int minFullMoves) => fullMoveCount >= minFullMoves;

  /// First move of the line, or null when it carries none.
  String? get rootMove {
    final trimmed = moves.trim();
    if (trimmed.isEmpty) return null;
    final end = trimmed.indexOf(RegExp(r'\s'));
    return end < 0 ? trimmed : trimmed.substring(0, end);
  }
}

/// Whether two of [pvs] start with the same move.
///
/// The lines of one engine search never do: each line is a different first
/// move. A set that does was stitched together from different searches or
/// depths, so it shows one candidate twice and loses another. Such a set is
/// neither shown from a cache nor stored.
bool pvsRepeatARootMove(Iterable<Pv> pvs) {
  final roots = <String>{};
  for (final pv in pvs) {
    final root = pv.rootMove;
    if (root != null && !roots.add(root)) return true;
  }
  return false;
}

extension CloudEvalQuality on CloudEval {
  bool meetsPersistenceThreshold({int minDepth = 20, int minFullMoves = 8}) {
    if (depth < minDepth) return false;
    if (pvs.isEmpty) return false;
    if (pvsRepeatARootMove(pvs)) return false;
    return pvs.first.hasMinFullMoves(minFullMoves);
  }
}

/// Lines that carry a move the board can show. A mate recorded with no moves
/// (the PGN `[%eval]` shape) still counts as the one line it is.
int cloudEvalUsableLineCount(CloudEval eval) =>
    eval.pvs.where((pv) => pv.moves.trim().isNotEmpty || pv.isMate).length;

/// The live-eval contract's deepest-wins rule (section 4.1): [candidate]
/// replaces [incumbent] only when it is strictly deeper, or equally deep with
/// more usable lines. A shallower result never replaces a deeper one for the
/// same position, whatever source produced it.
bool cloudEvalReplaces(CloudEval candidate, CloudEval incumbent) {
  if (candidate.pvs.isEmpty) return false;
  if (incumbent.pvs.isEmpty) return true;
  if (candidate.depth != incumbent.depth) {
    return candidate.depth > incumbent.depth;
  }
  return cloudEvalUsableLineCount(candidate) >
      cloudEvalUsableLineCount(incumbent);
}

/// The deeper of two evaluations for one position (see [cloudEvalReplaces]).
/// Either may be null; on a tie the first argument stands.
CloudEval? deepestCloudEval(CloudEval? a, CloudEval? b) {
  if (a == null) return b;
  if (b == null) return a;
  return cloudEvalReplaces(b, a) ? b : a;
}

/// [incumbent]'s lines at [incumbent]'s depth, plus any filler lines whose
/// first move the incumbent does not already show. Contract rule 3: a result
/// with fewer lines than wanted is shown, and another source fills in extra
/// lines only — it never replaces line 1 at a lower depth.
CloudEval mergeCloudEvalExtraLines({
  required CloudEval incumbent,
  required CloudEval filler,
}) {
  if (filler.pvs.isEmpty || incumbent.pvs.isEmpty) return incumbent;
  final roots = <String>{
    for (final pv in incumbent.pvs)
      if (pv.rootMove != null) pv.rootMove!,
  };
  final extras = <Pv>[
    for (final pv in filler.pvs)
      if (pv.rootMove == null || roots.add(pv.rootMove!)) pv,
  ];
  if (extras.isEmpty) return incumbent;
  return CloudEval(
    fen: incumbent.fen,
    knodes: incumbent.knodes,
    depth: incumbent.depth,
    pvs: [...incumbent.pvs, ...extras],
    requestedMultiPv: incumbent.pvs.length + extras.length,
  );
}

/// [pv] rewritten in White's perspective. A `whitePerspective: false` line is
/// a raw engine line speaking for the side to move in [fen] (the shape
/// `StockfishSearchInfo` produces), so its score flips when Black is to move.
/// Every settled, cached and server line already carries `true` and passes
/// through unchanged.
Pv pvInWhitePerspective(Pv pv, String fen) {
  if (pv.whitePerspective) return pv;
  final parts = fen.trim().split(RegExp(r'\s+'));
  final whiteToMove = parts.length < 2 || parts[1] != 'b';
  if (whiteToMove) {
    return Pv(moves: pv.moves, cp: pv.cp, isMate: pv.isMate, mate: pv.mate);
  }
  return Pv(
    moves: pv.moves,
    cp: -pv.cp,
    isMate: pv.isMate,
    mate: pv.mate == null ? null : -pv.mate!,
  );
}
