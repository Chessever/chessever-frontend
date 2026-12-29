import 'package:chessever2/repository/supabase/tour/tour.dart';

/// How an event with several sections orders them and which one it opens on.
/// The website keeps the same rule in `src/lib/event-sections.ts`
/// (chessever-web-frontend); change both together.

final RegExp _women = RegExp(
  r'\b(?:women|womens|woman|girls|ladies|female)\b',
  caseSensitive: false,
);

bool isWomenSection(Tour tour) => _women.hasMatch(tour.name);

/// The stronger section first, Open before Women.
int _byStrength(Tour a, Tour b) {
  final byElo = (b.avgElo ?? 0).compareTo(a.avgElo ?? 0);
  if (byElo != 0) return byElo;
  int women(Tour tour) => isWomenSection(tour) ? 1 : 0;
  return women(a).compareTo(women(b));
}

/// The stronger section first, Open before Women, then a stable order.
int compareSectionStrength(Tour a, Tour b) {
  final byStrength = _byStrength(a, b);
  return byStrength != 0 ? byStrength : a.id.compareTo(b.id);
}

/// A section's place in the menu, before strength: `mirror`, then `group`
/// (0 live or still to come, 1 finished, 2 undated), then `time`.
typedef SectionSlot = ({int mirror, int group, int time});

/// Sections that are live or still to come go first, by the UTC day they
/// start; finished ones below them, the one whose last round started latest
/// first, so a finished event's menu begins with the section it opens on;
/// those that only mirror other sections last.
SectionSlot sectionSlot(
  Tour tour, {
  required DateTime now,
  required Iterable<String> liveTourIds,
}) {
  int day(DateTime at) =>
      (at.millisecondsSinceEpoch / Duration.millisecondsPerDay).floor();
  final mirror = tour.isMirror ? 1 : 0;
  final live = liveTourIds.contains(tour.id);
  if (tour.dates.isEmpty) {
    return (mirror: mirror, group: live ? 0 : 2, time: 1 << 40);
  }
  // The last date is the start of the last round, which can still be live.
  final open = live || !tour.dates.last.isBefore(now);
  return (
    mirror: mirror,
    group: open ? 0 : 1,
    time: open
        ? day(tour.dates.first)
        : -tour.dates.last.millisecondsSinceEpoch,
  );
}

/// Menu order: by [sectionSlot], then the stronger section, Open before
/// Women. Between equals [byLabel] decides, before the id.
int compareSections(
  Tour a,
  Tour b, {
  required DateTime now,
  required Iterable<String> liveTourIds,
  Comparator<Tour>? byLabel,
}) {
  final (slotA, slotB) = (
    sectionSlot(a, now: now, liveTourIds: liveTourIds),
    sectionSlot(b, now: now, liveTourIds: liveTourIds),
  );
  for (final order in [
    slotA.mirror.compareTo(slotB.mirror),
    slotA.group.compareTo(slotB.group),
    slotA.time.compareTo(slotB.time),
    _byStrength(a, b),
    byLabel?.call(a, b) ?? 0,
  ]) {
    if (order != 0) return order;
  }
  return a.id.compareTo(b.id);
}

/// The section an event opens on while none is live: the one played next, or,
/// when all are over, the one played last. A section between its first and
/// last round counts as next. Null when none has dates.
Tour? defaultSection(Iterable<Tour> sections, DateTime now) {
  final own = sections.where((tour) => !tour.isMirror);
  final dated = (own.isEmpty ? sections : own)
      .where((tour) => tour.dates.isNotEmpty)
      .toList();
  if (dated.isEmpty) return null;
  final ahead = dated.where((tour) => !tour.dates.last.isBefore(now)).toList();
  if (ahead.isEmpty) {
    dated.sort((a, b) {
      final byEnd = b.dates.last.compareTo(a.dates.last);
      return byEnd != 0 ? byEnd : compareSectionStrength(a, b);
    });
    return dated.first;
  }
  DateTime next(Tour tour) =>
      tour.dates.first.isBefore(now) ? now : tour.dates.first;
  ahead.sort((a, b) {
    final byNext = next(a).compareTo(next(b));
    return byNext != 0 ? byNext : compareSectionStrength(a, b);
  });
  return ahead.first;
}
