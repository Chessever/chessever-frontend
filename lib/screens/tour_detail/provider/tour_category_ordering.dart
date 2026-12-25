import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/provider/event_sections.dart';

/// Display order for the category half of the tournament-detail dropdown
/// ([compareSections], the website's rule): what is live or still to come
/// first, by start day, then the finished sections, the one played last
/// first. A running playoff stands above the group stage it grew out of.
///
/// Sections of one day fall back to the stronger one first, which is the
/// order players expect, and a lettered or numbered series among them reads
/// in its own order, so `Group A` precedes `Group B`.
List<TourModel> sortTourCategoriesForDisplay(
  List<TourModel> models, {
  Iterable<String> liveTourIds = const [],
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final ordered = List<TourModel>.from(models)
    ..sort(
      (a, b) => compareSections(
        a.tour,
        b.tour,
        now: at,
        liveTourIds: liveTourIds,
        byLabel: (a, b) => compareLabelsNaturally(
          tourCategoryLabel(a.name),
          tourCategoryLabel(b.name),
        ),
      ),
    );
  _readSeriesInOrder(
    ordered,
    (model) => sectionSlot(model.tour, now: at, liveTourIds: liveTourIds),
  );
  return ordered;
}

/// Re-reads a lettered or numbered series that shares one slot in the schedule.
///
/// Rating order is right for named sections — Open above Major above Minor — but
/// wrong for a plain series: `Group A` … `Group D` are peers, so the letter is
/// the order, not whichever group happened to draw the stronger field. Only
/// categories scheduled identically are eligible, so this never overrides the
/// chronology above it.
///
/// This runs as a pass over the sorted list rather than as a branch inside the
/// comparator, because a comparator that swapped rules per pair would not be
/// transitive — `Group A` < `Group B` by letter, `Group B` < `Masters` by
/// rating, `Masters` < `Group A` by rating is a cycle, and `sort` is free to
/// emit anything at all when fed one.
void _readSeriesInOrder(
  List<TourModel> ordered,
  SectionSlot Function(TourModel) slotOf,
) {
  var start = 0;
  while (start < ordered.length) {
    var end = start + 1;
    while (end < ordered.length &&
        slotOf(ordered[start]) == slotOf(ordered[end])) {
      end++;
    }
    _readSeriesInSegment(ordered, start, end);
    start = end;
  }
}

void _readSeriesInSegment(List<TourModel> ordered, int start, int end) {
  final slotsByStem = <String, List<int>>{};
  for (var i = start; i < end; i++) {
    final stem = _seriesStem(tourCategoryLabel(ordered[i].tour.name));
    if (stem == null) continue;
    slotsByStem.putIfAbsent(stem, () => <int>[]).add(i);
  }

  for (final slots in slotsByStem.values) {
    if (slots.length < 2) continue;
    final members = [for (final slot in slots) ordered[slot]]
      ..sort(
        (a, b) => compareLabelsNaturally(
          tourCategoryLabel(a.tour.name),
          tourCategoryLabel(b.tour.name),
        ),
      );
    // The series keeps the slots it already holds, so it is re-read in order
    // without displacing anything ranked around it.
    for (var i = 0; i < slots.length; i++) {
      ordered[slots[i]] = members[i];
    }
  }
}

/// A series label is a stem plus a trailing enumerator — `Group A`, `GM-A`,
/// `Round 2`. Deliberately narrow: anything longer than a letter or a short
/// number is a name, not an index, and names stay on rating order.
final RegExp _seriesLabel = RegExp(
  r'^(.{2,}?)[ \-_]([a-z]|\d{1,4})$',
  caseSensitive: false,
);

String? _seriesStem(String label) =>
    _seriesLabel.firstMatch(label.trim())?.group(1)!.trim().toLowerCase();

/// Separators a broadcast actually uses between a parent event and its child
/// section. Hoisted because [tourCategoryLabel] runs inside the sort
/// comparator and on every dropdown row build.
final RegExp _groupSeparator = RegExp(r'^\s*[|:\-–—―−/•]\s*(.+)$');

/// Trailing separators on the parent name itself ("Rubinstein 2026 -"), which
/// would otherwise leave the child with no separator left to match.
final RegExp _trailingSeparator = RegExp(r'[\s|:\-–—―−/•]+$');

/// The text the dropdown shows for a category, trimmed off the full tour name.
///
/// Two rules, applied in that order.
///
/// First, when the selected grouped broadcast supplies its parent name, that
/// exact prefix plus a real separator is removed. This keeps names such as
/// "Rubinstein Chess Festival 2026 - Open B" compact without guessing from an
/// arbitrary dash inside an unrelated event name.
///
/// Then the legacy rule runs on whatever is left: broadcast names repeat the
/// event before the part that actually distinguishes one category from another
/// ("Esports World Cup 2026 | Playoffs"), so the trailing segment is both what
/// the row renders and what the ordering compares. The two rules compose
/// rather than compete — stripping a "Esports World Cup 2026" prefix off
/// "Esports World Cup 2026 | Group Stage | A" leaves "Group Stage | A", and
/// the legacy rule still reduces that to "A". Returning the first segment
/// instead would make the label *longer* than it was before.
String tourCategoryLabel(String fullName, {String? groupName}) {
  final trimmedName = fullName.trim();
  return _distinguishingSegment(_stripGroupPrefix(trimmedName, groupName));
}

/// Removes a leading parent-event name, or returns [name] untouched.
String _stripGroupPrefix(String name, String? groupName) {
  final parent = groupName?.trim().replaceFirst(_trailingSeparator, '');
  if (parent == null || parent.isEmpty) return name;
  if (name.length <= parent.length) return name;
  if (!name.toLowerCase().startsWith(parent.toLowerCase())) return name;

  final child = _groupSeparator.firstMatch(name.substring(parent.length));
  final trimmedChild = child?.group(1)?.trim();
  if (trimmedChild == null || trimmedChild.isEmpty) return name;
  return trimmedChild;
}

String _distinguishingSegment(String name) {
  if (name.contains('|')) {
    return name.split('|').last.trim();
  }
  if (name.contains(':')) {
    return name.split(':').last.trim();
  }

  // Common category patterns like "Boards 1-10" or "Boards 21+".
  final boardsMatch = _boardsLabel.firstMatch(name);
  if (boardsMatch != null) {
    return boardsMatch.group(0)!.trim();
  }

  // Patterns like "Group A", "Section B", "Division 1".
  final groupMatch = _namedGroupLabel.firstMatch(name);
  if (groupMatch != null) {
    return groupMatch.group(0)!.trim();
  }

  // No recognisable suffix — the marquee handles the length.
  return name;
}

final RegExp _boardsLabel = RegExp(
  r'(Boards?\s+\d+[\-\+]?\d*\+?)$',
  caseSensitive: false,
);

final RegExp _namedGroupLabel = RegExp(
  r'((?:Group|Section|Division|Category)\s+\w+)$',
  caseSensitive: false,
);

/// Case-insensitive comparison that reads digit runs as numbers, so `Boards 2`
/// sorts before `Boards 11` rather than after it.
int compareLabelsNaturally(String a, String b) {
  final left = a.toLowerCase();
  final right = b.toLowerCase();

  var i = 0;
  var j = 0;
  while (i < left.length && j < right.length) {
    final leftIsDigit = _isDigit(left.codeUnitAt(i));
    final rightIsDigit = _isDigit(right.codeUnitAt(j));

    if (leftIsDigit && rightIsDigit) {
      final leftEnd = _digitRunEnd(left, i);
      final rightEnd = _digitRunEnd(right, j);
      // Compared as text rather than parsed, so an absurdly long digit run in
      // a broadcast name cannot overflow an int and throw mid-sort.
      final leftRun = _stripLeadingZeros(left.substring(i, leftEnd));
      final rightRun = _stripLeadingZeros(right.substring(j, rightEnd));
      if (leftRun.length != rightRun.length) {
        return leftRun.length.compareTo(rightRun.length);
      }
      final runCompare = leftRun.compareTo(rightRun);
      if (runCompare != 0) {
        return runCompare;
      }
      i = leftEnd;
      j = rightEnd;
      continue;
    }

    final charCompare = left[i].compareTo(right[j]);
    if (charCompare != 0) {
      return charCompare;
    }
    i++;
    j++;
  }

  final remainderCompare = (left.length - i).compareTo(right.length - j);
  if (remainderCompare != 0) {
    return remainderCompare;
  }
  // Identical apart from case — fall back so the sort stays deterministic.
  return a.compareTo(b);
}

bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;

int _digitRunEnd(String value, int start) {
  var end = start;
  while (end < value.length && _isDigit(value.codeUnitAt(end))) {
    end++;
  }
  return end;
}

String _stripLeadingZeros(String digits) {
  var start = 0;
  while (start < digits.length - 1 && digits.codeUnitAt(start) == 0x30) {
    start++;
  }
  return digits.substring(start);
}
