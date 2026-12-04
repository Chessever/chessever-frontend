import 'dart:io';

import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_search_info.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart';

/// One `go` of an engine session recorded from the real Stockfish 18 and 19
/// builds (`test/fixtures/stockfish_transcripts`, from the 2026-12-04 audit
/// sweep: the app's options, one thread, 32 MB hash, no `ucinewgame`).
///
/// Line format: `<dir> <ms since process start> <text>`, `>` sent to the
/// engine, `<` received, `#` a harness note.
class RecordedSearch {
  RecordedSearch({
    required this.fen,
    required this.multiPv,
    required this.go,
    required this.lines,
    required this.bestmove,
  });

  final String fen;
  final int multiPv;
  final String go;

  /// Everything the engine printed between `go` and `bestmove`, trimmed as
  /// the app's listener trims it.
  final List<String> lines;
  final String bestmove;

  String get bestmoveUci => bestmove.split(' ')[1];
  int? get movetimeMs => _argument('movetime');
  int? get maxNodes => _argument('nodes');

  /// Ranks per burst, as the app computes it for the job.
  int get width => multiPv == 1 ? 1 : stockfishReportMultiPvWidth(fen, multiPv);

  /// The `info` lines with a move of the engine's last burst.
  List<StockfishSearchInfo> get lastBurst {
    final infos = [
      for (final line in lines)
        if (line.startsWith('info depth')) StockfishSearchInfo(line),
    ].where((info) => info.hasMoves).toList();
    final start = infos.lastIndexWhere((info) => info.rank == 1);
    return start < 0 ? const [] : infos.sublist(start);
  }

  int? _argument(String name) {
    final match = RegExp('\\b$name (\\d+)').firstMatch(go);
    return match == null ? null : int.parse(match.group(1)!);
  }
}

List<RecordedSearch> readRecordedSearches(String name) {
  final file = File('test/fixtures/stockfish_transcripts/$name.txt');
  final searches = <RecordedSearch>[];
  var fen = '';
  var multiPv = 1;
  String? go;
  List<String>? received;
  for (final raw in file.readAsLinesSync()) {
    if (raw.length < 2) continue;
    final direction = raw[0];
    final rest = raw.substring(1).trimLeft();
    final space = rest.indexOf(' ');
    if (space < 0) continue;
    final text = rest.substring(space + 1).trim();
    if (direction == '>') {
      const multiPvOption = 'setoption name MultiPV value ';
      if (text.startsWith(multiPvOption)) {
        multiPv = int.parse(text.substring(multiPvOption.length));
      } else if (text.startsWith('position fen ')) {
        fen = text.substring('position fen '.length);
      } else if (text.startsWith('go')) {
        go = text;
        received = [];
      }
    } else if (direction == '<' && received != null) {
      if (text.startsWith('bestmove')) {
        searches.add(
          RecordedSearch(
            fen: fen,
            multiPv: multiPv,
            go: go!,
            lines: received,
            bestmove: text,
          ),
        );
        received = null;
        go = null;
      } else {
        received.add(text);
      }
    }
  }
  return searches;
}

/// What the board, Explorer and Feed get from one search: every list
/// [StockfishLineAssembler] published, and the final one at `bestmove`.
class ReplayedLines {
  ReplayedLines(this.published, this.finalLines, this.finalDepth);
  final List<List<Pv>> published;
  final List<Pv> finalLines;
  final int finalDepth;

  List<String> get finalRoots => roots(finalLines);
}

List<String> roots(List<Pv> pvs) => [for (final pv in pvs) pv.rootMove!];

ReplayedLines replayBoardLines(RecordedSearch search) {
  final assembler = StockfishLineAssembler(
    width: search.width,
    maxRank: search.multiPv,
    movetimeMs: search.movetimeMs,
    maxNodes: search.maxNodes,
  );
  final published = <List<Pv>>[];
  for (final line in search.lines) {
    if (!line.startsWith('info depth')) continue;
    final changed = assembler.add(StockfishSearchInfo(line));
    if (changed != null) published.add(changed);
  }
  assembler.finish();
  return ReplayedLines(published, assembler.lines, assembler.depth);
}

StockfishReportIteration replayReportIteration(RecordedSearch search) {
  final iteration = StockfishReportIteration(
    search.width,
    movetimeMs: search.movetimeMs,
    maxNodes: search.maxNodes,
  );
  for (final line in search.lines) {
    if (line.startsWith('info depth')) iteration.add(line);
  }
  return iteration;
}

const recordedTranscripts = [
  '01_sf19_final_duplicate_rank2_bound',
  '02_sf18_final_duplicate_rank2_bound',
  '03_sf19_rank1_ends_on_bound_bestmove_hidden',
  '04_sf19_worst_multipv5',
  '05_sf19_report_iteration_duplicate_carried_lines',
  '06_sf18_report_iteration_duplicate_carried_lines',
  '07_sf19_stop_before_first_iteration_empty_pv',
  '09_sf19_reprint_after_search_pv_extended',
  '10_sf19_reprint_after_search_mate_reordered',
  '12_sf19_checkmate_root',
  '15_sf19_fixA_must_show_bound_row',
  '16_sf19_fixA_kept_score_breaks_order',
  '17_sf19_past_10M_nodes_duplicate_for_seconds_TAIL',
  '19_sf19_burst_split_in_time_transient_duplicate',
];
