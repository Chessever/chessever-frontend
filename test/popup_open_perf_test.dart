// Times what opening Today's filter popup costs, on the UI thread and for
// the rasterizer, and pins the shape of the cure.
//
//   flutter test --no-pub test/popup_open_perf_test.dart
//
// Every number is a median of several runs and printed as a `PERF` line.
// These are host timings (debug JIT, software raster): a proxy for the
// device, good for before/after ratios, not for absolute milliseconds.

import 'package:chessever2/widgets/game_filter/eco_filter_dropdown.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:flutter_test/flutter_test.dart';

const _runs = 7;

double _median(List<double> values) {
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

String _ms(double value) => '${value.toStringAsFixed(2)} ms';

double _time(void Function() body) {
  final watch = Stopwatch()..start();
  body();
  return watch.elapsedMicroseconds / 1000;
}

void main() {
  test('ECO browse tree: what the Opening dropdown built on every open', () {
    // EcoOpenings' static tables and the browse list are built once per
    // process; take that cost apart from the tree's own.
    final firstMs = _time(browseOpeningSuggestions);
    final suggestionsMs = _median([
      for (var i = 0; i < _runs; i++) _time(browseOpeningSuggestions),
    ]);
    final suggestions = browseOpeningSuggestions();
    expect(identical(suggestions, browseOpeningSuggestions()), isTrue);
    late Map<String, List<EcoBrowseNode>> tree;
    final treeMs = _median([
      for (var i = 0; i < _runs; i++)
        _time(() => tree = buildEcoBrowseTree(suggestions)),
    ]);
    expect(tree.keys, containsAll(['A', 'B', 'C', 'D', 'E']));
    // The dropdown's session copy: built once, then handed out as is.
    final sessionFirstMs = _time(ecoFilterBrowseTree);
    final sessionMs = _median([
      for (var i = 0; i < _runs; i++) _time(ecoFilterBrowseTree),
    ]);
    expect(identical(ecoFilterBrowseTree(), ecoFilterBrowseTree()), isTrue);
    // ignore: avoid_print
    print(
      'PERF eco: browseOpeningSuggestions first call (with statics) '
      '${_ms(firstMs)}, then ${_ms(suggestionsMs)} | buildEcoBrowseTree '
      '${_ms(treeMs)} (${suggestions.length} suggestions) | '
      'ecoFilterBrowseTree first ${_ms(sessionFirstMs)}, then '
      '${_ms(sessionMs)}',
    );
  });

}
