import 'package:chessever2/utils/eco_openings.dart';
import 'package:chessever2/widgets/game_filter/eco_filter_dropdown.dart'
    show EcoBrowseNode;
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';

/// One visible row of the Repertoire opening tree.
sealed class OpeningTreeRow {
  const OpeningTreeRow();
}

/// An ECO volume (A–E): the top of the tree, as every opening list groups it.
class OpeningTreeVolume extends OpeningTreeRow {
  const OpeningTreeVolume({
    required this.letter,
    required this.name,
    required this.expanded,
    required this.collapsible,
  });

  final String letter;
  final String name;
  final bool expanded;

  /// A volume folds while browsing; under a search it shows what matched.
  final bool collapsible;
}

/// A family, an exact ECO code, or (under a search) a named line.
class OpeningTreeEntry extends OpeningTreeRow {
  const OpeningTreeEntry({
    required this.suggestion,
    required this.depth,
    required this.hasChildren,
    required this.expanded,
    required this.matched,
  });

  final OpeningSearchSuggestion suggestion;
  final int depth;
  final bool hasChildren;
  final bool expanded;

  /// The row itself answers the search, not only something under it.
  final bool matched;
}

/// How many of the search's ranked answers the tree places.
const openingTreeSearchLimit = 24;

/// [searchOpeningSuggestions] scores a name or code answer from here up;
/// below it the match is in the moves only.
const openingTreeNameScore = 10000;

/// ... and an answer by its ECO code from here up.
const openingTreeCodeScore = 17500;

/// The rows the tree shows, top to bottom.
///
/// With an empty [query] it is the whole catalog: every volume open
/// unless in [collapsedVolumes], every family closed unless in [expanded].
/// A query keeps only the rows that answer it and the branches that lead to
/// them, opened down to each answer. An answer's own children stay folded
/// unless it is in [searchExpanded] (which shows every child), and a branch
/// in [searchCollapsed] stays shut. Named lines the search finds hang under
/// their ECO code, so nothing today's search finds goes missing.
List<OpeningTreeRow> openingTreeRows({
  required Map<String, List<EcoBrowseNode>> tree,
  required String query,
  Set<String> expanded = const {},
  Set<String> collapsedVolumes = const {},
  Set<String> searchExpanded = const {},
  Set<String> searchCollapsed = const {},
}) {
  final rows = <OpeningTreeRow>[];
  final needle = query.trim().toLowerCase();
  final letters = [
    for (final letter in const ['A', 'B', 'C', 'D', 'E'])
      if (tree[letter]?.isNotEmpty ?? false) letter,
  ];

  if (needle.isEmpty) {
    for (final letter in letters) {
      final open = !collapsedVolumes.contains(letter);
      rows.add(
        OpeningTreeVolume(
          letter: letter,
          name: EcoOpenings.getCategory(letter)?.name ?? letter,
          expanded: open,
          collapsible: true,
        ),
      );
      if (!open) continue;
      void walk(List<EcoBrowseNode> nodes) {
        for (final node in nodes) {
          final id = node.suggestion.id;
          final isOpen = expanded.contains(id);
          rows.add(
            OpeningTreeEntry(
              suggestion: node.suggestion,
              depth: node.depth,
              hasChildren: node.children.isNotEmpty,
              expanded: isOpen,
              matched: false,
            ),
          );
          if (isOpen) walk(node.children);
        }
      }

      walk(tree[letter]!);
    }
    return rows;
  }

  // Today's search, ranked and capped as the picker always showed it: past
  // its best answers the ranking reaches for one-letter misses ("C42" finds
  // every 1.c4 line).
  final ranked = searchOpeningSuggestions(query, limit: openingTreeSearchLimit);
  final compactNeedle = needle.replaceAll(RegExp(r'[\s–-]'), '');
  // The tree lists by ECO order, not by rank, so a weak answer would stand
  // above a strong one. A code asks for that code; otherwise, once a name
  // answers, matches found only in the moves are left out.
  final floor = RegExp(r'^[a-e][0-9]{1,2}$').hasMatch(compactNeedle)
      ? openingTreeCodeScore
      : ranked.any((result) => result.score >= openingTreeNameScore)
      ? openingTreeNameScore
      : 0;
  final results = ranked.where((result) => result.score >= floor);
  final resultIds = {for (final result in results) result.id};
  // Named lines are not tree nodes: each joins its exact code.
  final linesByCode = <String, List<OpeningSearchSuggestion>>{};
  for (final result in results) {
    if (result.isAggregate || result.isFamily) continue;
    (linesByCode[result.filter.code!] ??= []).add(result);
  }
  for (final lines in linesByCode.values) {
    lines.sort(
      (left, right) =>
          EcoOpenings.compareMovePaths(left.movePath, right.movePath),
    );
  }

  bool answers(OpeningSearchSuggestion suggestion) {
    if (resultIds.contains(suggestion.id)) return true;
    final code = suggestion.codeLabel.toLowerCase().replaceAll(
      RegExp(r'[\s–-]'),
      '',
    );
    if (compactNeedle.isNotEmpty && code.startsWith(compactNeedle)) {
      return true;
    }
    return needle.length >= minimumOpeningSearchCharacters &&
        suggestion.fullTitle.toLowerCase().contains(openingLabel(needle));
  }

  // Which rows stay: an answer, or a branch with an answer under it.
  final keep = <String, bool>{};
  bool keeps(EcoBrowseNode node) {
    final id = node.suggestion.id;
    final known = keep[id];
    if (known != null) return known;
    var kept = answers(node.suggestion) || linesByCode.containsKey(id);
    for (final child in node.children) {
      if (keeps(child)) kept = true;
    }
    return keep[id] = kept;
  }

  for (final letter in letters) {
    final roots = tree[letter]!.where(keeps).toList();
    if (roots.isEmpty) continue;
    rows.add(
      OpeningTreeVolume(
        letter: letter,
        name: EcoOpenings.getCategory(letter)?.name ?? letter,
        expanded: true,
        collapsible: false,
      ),
    );
    void walk(List<EcoBrowseNode> nodes) {
      for (final node in nodes) {
        final id = node.suggestion.id;
        final matched = answers(node.suggestion);
        final lines = linesByCode[id] ?? const <OpeningSearchSuggestion>[];
        final keptChildren = node.children.where(keeps).toList();
        final leadsOn = lines.isNotEmpty || keptChildren.isNotEmpty;
        final hasChildren = node.children.isNotEmpty || lines.isNotEmpty;
        // A branch opens itself down to its answers; an answer's own
        // children stay folded until asked.
        final everything = searchExpanded.contains(id);
        final open = !searchCollapsed.contains(id) && (leadsOn || everything);
        rows.add(
          OpeningTreeEntry(
            suggestion: node.suggestion,
            depth: node.depth,
            hasChildren: hasChildren,
            expanded: open && hasChildren,
            matched: matched,
          ),
        );
        if (!open) continue;
        walk(everything ? node.children : keptChildren);
        for (final line in lines) {
          rows.add(
            OpeningTreeEntry(
              suggestion: line,
              depth: node.depth + 1,
              hasChildren: false,
              expanded: false,
              matched: true,
            ),
          );
        }
      }
    }

    walk(roots);
  }
  return rows;
}

/// Where [needle] sits in [text], ignoring case and "defence" or "defense",
/// or null.
(int, int)? openingTreeHighlight(String text, String needle) {
  final query = openingLabel(needle.trim().toLowerCase());
  if (query.isEmpty) return null;
  final start = openingLabel(text.toLowerCase()).indexOf(query);
  return start < 0 ? null : (start, start + query.length);
}
