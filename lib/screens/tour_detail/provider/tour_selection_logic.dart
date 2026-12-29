import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/provider/event_sections.dart';

RoundStatus calculateTourRoundStatus({
  required String tourId,
  required DateTime now,
  required DateTime startDate,
  required DateTime endDate,
  required List<String> liveTourIds,
}) {
  if (now.isBefore(startDate)) {
    return RoundStatus.upcoming;
  } else if (now.isAfter(endDate)) {
    return RoundStatus.completed;
  } else if (liveTourIds.contains(tourId)) {
    return RoundStatus.live;
  } else {
    return RoundStatus.ongoing;
  }
}

Tour? findTourById(List<TourModel> tourModels, String? tourId) {
  if (tourId == null || tourId.isEmpty) {
    return null;
  }

  for (final tourModel in tourModels) {
    if (tourModel.tour.id == tourId) {
      return tourModel.tour;
    }
  }

  return null;
}

/// A section the reader chose from an event's category menu, and when.
typedef SectionPick = ({String id, DateTime at});

/// The section an event page shows ([leftAt] null), or showed when it was left.
typedef SectionVisit = ({String id, DateTime? leftAt});

/// How long a pick counts although another section is on: long enough to go
/// back to where one was, not to miss the Blitz after a day of Rapid.
const pickBesidePlay = Duration(minutes: 30);

/// How long a pick counts while nothing is on.
const pickWithoutPlay = Duration(hours: 12);

/// How long after leaving an event it still opens on the section it showed.
const visitKept = Duration(minutes: 30);

bool isVisitFresh(SectionVisit visit, DateTime now) {
  final leftAt = visit.leftAt;
  return leftAt == null || now.difference(leftAt) <= visitKept;
}

/// Whether a section is being played: live, or between its first and last
/// round with an hour on both sides. Its last date is the start of its last
/// round.
bool _isOn(Tour tour, DateTime now, List<String> liveTourIds) =>
    liveTourIds.contains(tour.id) ||
    tour.dates.isNotEmpty &&
        !now.isBefore(tour.dates.first.subtract(const Duration(hours: 1))) &&
        !now.isAfter(tour.dates.last.add(const Duration(hours: 1)));

/// The section an event opens on. The only place that decides it.
///
/// The one a link names ([linkTourId]) opens. Then the one on screen, or left
/// within [visitKept] ([lastVisit]). Then the reader's [pick]: it counts as
/// long as its section is on, however old it is. Beside other play it counts
/// for [pickBesidePlay]; then the section of the same kind that is on opens
/// (Women's Rapid, Women's Blitz). While nothing is on it counts for
/// [pickWithoutPlay]. Without a pick that counts: the strongest live section,
/// then [defaultSection]. Without any dates (computer chess, some imports) the
/// most recently played one ([activityTourId]), else the first.
///
/// The website has the same rule (`sectionToOpen` in
/// chessever_frontend_desktop) and the same table of cases; change both
/// together.
Tour selectDefaultTour({
  required List<TourModel> tourModels,
  required List<String> liveTourIds,
  String? linkTourId,
  SectionVisit? lastVisit,
  SectionPick? pick,
  String? activityTourId,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final linked = findTourById(tourModels, linkTourId);
  if (linked != null) return linked;
  if (lastVisit != null && isVisitFresh(lastVisit, at)) {
    final visited = findTourById(tourModels, lastVisit.id);
    if (visited != null) return visited;
  }

  final tours = [for (final model in tourModels) model.tour];
  final own = tours.where((tour) => !tour.isMirror).toList();
  final choice = own.isEmpty ? tours : own;
  // By the live list first: while a last round is played, its section already
  // reads as over by its dates.
  Tour unpicked(List<Tour> from) {
    final live = from.where((tour) => liveTourIds.contains(tour.id)).toList()
      ..sort(compareSectionStrength);
    return live.firstOrNull ??
        defaultSection(from, at) ??
        findTourById(tourModels, activityTourId) ??
        from.first;
  }

  final picked = findTourById(tourModels, pick?.id);
  if (pick == null || picked == null) return unpicked(choice);
  if (_isOn(picked, at, liveTourIds)) return picked;

  final on = choice.where((tour) => _isOn(tour, at, liveTourIds)).toList();
  if (at.difference(pick.at) <=
      (on.isEmpty ? pickWithoutPlay : pickBesidePlay)) {
    return picked;
  }
  final sameKind = on
      .where((tour) => isWomenSection(tour) == isWomenSection(picked))
      .toList();
  return unpicked(sameKind.isEmpty ? choice : sameKind);
}
