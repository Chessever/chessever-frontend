import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';

/// One native UCI `info` line, shared by the board and the report.
///
/// Stockfish prints its lines in bursts: rank 1 to N of MultiPV, in order,
/// after every finished iteration (past 10M nodes also after every finished
/// rank, and once more when the search ends). A rank Stockfish has not
/// searched again yet is printed with its previous line under depth - 1.
///
/// [hasMoves] is false for every line that carries no result: `currmove`
/// lines, the `info depth 0` reply for a position without legal moves, and
/// Stockfish 19's lines for a search that ended before its first iteration
/// (`seldepth 0`, `score cp 0`, an empty PV or a made-up first legal move).
class StockfishSearchInfo {
  StockfishSearchInfo(String line)
    : depth = _integerField(line, ' depth '),
      seldepth = _integerField(line, ' seldepth '),
      rank = _integerField(line, ' multipv ') ?? 1,
      nodes = _integerField(line, ' nodes '),
      timeMs = _integerField(line, ' time '),
      isBound = line.contains(' lowerbound ') || line.contains(' upperbound ') {
    final n = nodes;
    knodes = n == null ? null : (n + 500) ~/ 1000;
    final start = line.indexOf(' pv ');
    final moves = start < 0 ? '' : line.substring(start + 4).trim();
    hasMoves = moves.isNotEmpty && seldepth != 0;
    final cp = hasMoves ? _integerField(line, ' score cp ') : null;
    final mate = hasMoves && cp == null
        ? _integerField(line, ' score mate ')
        : null;
    if (cp == null && mate == null) {
      scoredLine = null;
      rootMove = null;
      return;
    }
    scoredLine = Pv(
      moves: moves,
      cp: cp ?? mate!.sign * 100000,
      isMate: mate != null,
      mate: mate,
      whitePerspective: false,
    );
    final space = moves.indexOf(' ');
    rootMove = space < 0 ? moves : moves.substring(0, space);
  }

  final int? depth;
  final int? seldepth;
  final int rank;
  final int? nodes;
  final int? timeMs;

  /// The score is only a `lowerbound` or `upperbound`, not the line's value.
  final bool isBound;
  late final int? knodes;
  late final bool hasMoves;

  /// The line with its printed score, exact or bound. Null when the line
  /// carries no move or no score.
  late final Pv? scoredLine;

  /// First move of [scoredLine].
  late final String? rootMove;

  /// [scoredLine] when its score is exact.
  Pv? get variation => isBound ? null : scoredLine;

  /// Printed at or after the search's own clock or node limit.
  bool endedOnLimit({int? movetimeMs, int? maxNodes}) {
    final t = timeMs;
    final n = nodes;
    return (movetimeMs != null && t != null && t >= movetimeMs) ||
        (maxNodes != null && n != null && n >= maxNodes);
  }

  static int? _integerField(String line, String field) {
    final offset = line.indexOf(field);
    if (offset < 0) return null;
    final start = offset + field.length;
    final end = line.indexOf(' ', start);
    return int.tryParse(line.substring(start, end < 0 ? line.length : end));
  }
}

/// The lines every board consumer shows (eval bar, engine lines, arrows,
/// Explorer, Feed, cached results): always the ranks of ONE burst.
///
/// A slot per rank that keeps its old line when a new line is skipped shows a
/// move twice, because the engine re-sorts its ranks between bursts. That was
/// the duplicate row of 39.17.4: Stockfish 19 flags a bound on any rank, and a
/// skipped bound line left the rank's previous line, now another rank's move,
/// in its slot. So a burst replaces the lines as a whole:
///
/// - Only lines with a move and a score take part ([StockfishSearchInfo.hasMoves]).
/// - A burst runs from a `multipv 1` line to the next one or to `bestmove`. It
///   is applied as soon as its last rank ([width]) arrives, so the board is
///   updated once per burst and never shows a half-replaced list.
/// - A burst whose rank 1 is only a bound is dropped: the eval bar must not
///   jump to a fail-high or fail-low value. The previous burst stays.
/// - A bound line on a lower rank is shown as printed. Stockfish 18 printed
///   the same move with the same score there without the flag, so this is
///   what the app showed before the switch.
/// - The trailing burst of a search that ended on its clock or node limit
///   often repeats the last iteration under depth + 1. When its lines are the
///   same, the depth stays where the iteration finished.
class StockfishLineAssembler {
  StockfishLineAssembler({
    required this.width,
    int? maxRank,
    this.movetimeMs,
    this.maxNodes,
  }) : maxRank = maxRank == null || maxRank < width ? width : maxRank;

  /// Ranks Stockfish prints per burst: MultiPV, or fewer legal moves.
  final int width;

  /// Highest rank accepted, the requested MultiPV.
  final int maxRank;
  final int? movetimeMs;
  final int? maxNodes;

  final List<StockfishSearchInfo> _open = [];
  bool _openApplied = false;

  /// The newest applied burst, in the engine's rank order.
  List<Pv> lines = const [];

  /// Depth of the rank-1 line of [lines]; 0 before the first burst.
  int depth = 0;

  /// Nodes of the newest line with a result.
  int knodes = 0;

  /// Feeds one line. Returns the new [lines] when they changed.
  List<Pv>? add(StockfishSearchInfo info) {
    if (!info.hasMoves || info.scoredLine == null) return null;
    final d = info.depth;
    if (d == null || d <= 0) return null;
    final rank = info.rank;
    if (rank < 1 || rank > maxRank) return null;
    final k = info.knodes;
    if (k != null && k > knodes) knodes = k;
    List<Pv>? changed;
    if (rank == 1) {
      if (_open.isNotEmpty && !_openApplied) changed = _close();
      _open
        ..clear()
        ..add(info);
      _openApplied = false;
    } else {
      // Ranks of one burst arrive in order; anything else belongs to none.
      if (_open.isEmpty || rank != _open.last.rank + 1) return null;
      _open.add(info);
    }
    if (_open.length >= width) {
      _openApplied = true;
      return _close() ?? changed;
    }
    return changed;
  }

  /// Closes the open burst when the search ends (`bestmove`, or the job gave
  /// up waiting). Returns the new [lines] when they changed.
  List<Pv>? finish() {
    if (_open.isEmpty || _openApplied) return null;
    _openApplied = true;
    return _close();
  }

  List<Pv>? _close() {
    final first = _open.first;
    if (first.isBound) return null;
    final next = <Pv>[];
    final roots = <String>{};
    for (final info in _open) {
      // One burst never repeats a root move; never show one twice regardless.
      if (!roots.add(info.rootMove!)) continue;
      next.add(info.scoredLine!);
    }
    if (_sameLines(next, lines) &&
        (first.depth == depth ||
            _open.any(
              (info) =>
                  info.endedOnLimit(movetimeMs: movetimeMs, maxNodes: maxNodes),
            ))) {
      return null;
    }
    lines = List.unmodifiable(next);
    depth = first.depth!;
    return lines;
  }

  static bool _sameLines(List<Pv> a, List<Pv> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].moves != b[i].moves ||
          a[i].cp != b[i].cp ||
          a[i].mate != b[i].mate) {
        return false;
      }
    }
    return true;
  }
}

/// The newest completed iteration for the whole-game report: one burst whose
/// [width] ranks are all exact and at one depth.
///
/// Ranks are never collected across bursts: a later burst prints the ranks it
/// has not searched again under depth - 1 and in its new order, so mixing them
/// into an earlier iteration shows one move twice and loses another. The
/// trailing burst of a search that ended on its clock or node limit
/// ([movetimeMs], [maxNodes]) is never adopted: it is the interrupted
/// iteration, often the previous one relabelled one depth deeper.
class StockfishReportIteration {
  StockfishReportIteration(this.width, {this.movetimeMs, this.maxNodes});
  final int width;
  final int? movetimeMs;
  final int? maxNodes;
  final List<StockfishSearchInfo> _pending = [];
  int depth = 0;
  List<Pv> pvs = const [];

  void add(String line) => addInfo(StockfishSearchInfo(line));

  void addInfo(StockfishSearchInfo info) {
    if (!info.hasMoves) return;
    final d = info.depth;
    final rank = info.rank;
    if (d == null || d <= 0 || rank < 1 || rank > width) return;
    if (rank == 1) {
      _pending
        ..clear()
        ..add(info);
    } else if (_pending.isNotEmpty &&
        rank == _pending.last.rank + 1 &&
        d == _pending.first.depth) {
      _pending.add(info);
    } else {
      _pending.clear();
      return;
    }
    if (_pending.length < width) return;
    final burst = List.of(_pending);
    _pending.clear();
    if (d < depth) return;
    final exact = <Pv>[];
    for (final line in burst) {
      final pv = line.variation;
      if (pv == null ||
          line.endedOnLimit(movetimeMs: movetimeMs, maxNodes: maxNodes)) {
        return;
      }
      exact.add(pv);
    }
    pvs = List.unmodifiable(exact);
    depth = d;
  }
}
