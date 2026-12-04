import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';

/// One native UCI packet, shared by the board and the completed report iteration.
class StockfishSearchInfo {
  StockfishSearchInfo(String line)
    : depth = _integerField(line, ' depth '),
      rank = _integerField(line, ' multipv ') ?? 1 {
    final nodes = _integerField(line, ' nodes ');
    knodes = nodes == null ? null : (nodes + 500) ~/ 1000;
    final start = line.indexOf(' pv ');
    hasMoves = start >= 0 && start + 4 < line.length;
    if (!hasMoves ||
        line.contains(' lowerbound ') ||
        line.contains(' upperbound ')) {
      variation = null;
      return;
    }
    final cp = _integerField(line, ' score cp ');
    final mate = cp == null ? _integerField(line, ' score mate ') : null;
    if (cp == null && mate == null) {
      variation = null;
      return;
    }
    variation = Pv(
      moves: line.substring(start + 4).trim(),
      cp: cp ?? mate!.sign * 100000,
      isMate: mate != null,
      mate: mate,
      whitePerspective: false,
    );
  }

  final int? depth;
  final int rank;
  late final int? knodes;
  late final bool hasMoves;
  late final Pv? variation;

  static int? _integerField(String line, String field) {
    final offset = line.indexOf(field);
    if (offset < 0) return null;
    final start = offset + field.length;
    final end = line.indexOf(' ', start);
    return int.tryParse(line.substring(start, end < 0 ? line.length : end));
  }
}

/// A report can only adopt exact scores for every rank at the same depth.
class StockfishReportIteration {
  StockfishReportIteration(this.width);
  final int width;
  final Map<int, Map<int, Pv>> _iterations = {};
  int depth = 0;
  List<Pv> pvs = const [];

  void add(String line) => addInfo(StockfishSearchInfo(line));

  void addInfo(StockfishSearchInfo info) {
    final d = info.depth;
    final rank = info.rank;
    if (d == null ||
        d <= 0 ||
        d < depth ||
        !info.hasMoves ||
        rank < 1 ||
        rank > width) {
      return;
    }
    final batch = _iterations.putIfAbsent(d, () => {});
    if (rank == 1) batch.clear();
    final pv = info.variation;
    if (pv == null) return;
    batch[rank] = pv;
    // All keys are distinct and have already passed the rank bounds above.
    if (batch.length != width) return;
    pvs = List.unmodifiable(List.generate(width, (i) => batch[i + 1]!));
    depth = d;
    _iterations.removeWhere((key, _) => key < depth);
  }
}

/// Keep the published lines stable while Stockfish replaces individual ranks.
/// An unchanged packet needn't copy or concatenate all the moves on the board.
class StockfishPvUpdates {
  int _depth = 0;
  List<Pv> _published = const [];

  List<Pv>? next(List<Pv> ranks, int depth) {
    if (depth < _depth || (depth == _depth && _sameLines(ranks))) return null;
    final snapshot = List<Pv>.unmodifiable(
      ranks.where((pv) => pv.moves.isNotEmpty),
    );
    if (snapshot.isEmpty) return null;
    _depth = depth;
    _published = snapshot;
    return snapshot;
  }

  bool _sameLines(List<Pv> ranks) {
    var index = 0;
    for (final line in ranks) {
      if (line.moves.isEmpty) continue;
      if (index == _published.length) return false;
      final prior = _published[index++];
      if (!identical(line, prior) &&
          (line.cp != prior.cp ||
              line.mate != prior.mate ||
              line.moves != prior.moves)) {
        return false;
      }
    }
    return index == _published.length;
  }
}
