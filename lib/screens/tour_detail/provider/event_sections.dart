import 'package:chessever2/repository/supabase/tour/tour.dart';

/// How an event with several sections orders them and which one it opens on.
/// The website keeps the same rule in `src/lib/event-sections.ts`
/// (chessever-web-frontend); change both together.

final RegExp _women = RegExp(
  r'\b(?:women|womens|woman|girls|ladies|female)\b',
  caseSensitive: false,
);

/// The stronger section first, Open before Women.
int _byStrength(Tour a, Tour b) {
  final byElo = (b.avgElo ?? 0).compareTo(a.avgElo ?? 0);
  if (byElo != 0) return byElo;
  int women(Tour tour) => _women.hasMatch(tour.name) ? 1 : 0;
  return women(a).compareTo(women(b));
}

/// The stronger section first, Open before Women, then a stable order.
int compareSectionStrength(Tour a, Tour b) {
  final byStrength = _byStrength(a, b);
  return byStrength != 0 ? byStrength : a.id.compareTo(b.id);
}

/// Menu order: by the day a section starts, those that only mirror other
/// sections last, undated ones after the dated. Between equals [byLabel]
/// decides, before the id.
int compareSections(Tour a, Tour b, {Comparator<Tour>? byLabel}) {
  final byMirror = (a.isMirror ? 1 : 0).compareTo(b.isMirror ? 1 : 0);
  if (byMirror != 0) return byMirror;
  final byDay = sectionStartDay(a).compareTo(sectionStartDay(b));
  if (byDay != 0) return byDay;
  final byStrength = _byStrength(a, b);
  if (byStrength != 0) return byStrength;
  final label = byLabel?.call(a, b) ?? 0;
  return label != 0 ? label : a.id.compareTo(b.id);
}

/// The UTC day [tour] starts on, counted from the epoch.
int sectionStartDay(Tour tour) => tour.dates.isEmpty
    ? 1 << 40
    : (tour.dates.first.millisecondsSinceEpoch / Duration.millisecondsPerDay)
          .floor();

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
