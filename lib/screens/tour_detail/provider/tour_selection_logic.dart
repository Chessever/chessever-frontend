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

/// The section an event opens on.
///
/// One the reader already has open, picked, or followed a link to always
/// wins. Then the strongest live section, then [defaultSection]. Without any
/// dates (computer chess, some imports) the most recently played one opens
/// ([activityTourId]), else the first.
Tour selectDefaultTour({
  required List<TourModel> tourModels,
  required List<String> liveTourIds,
  String? currentSelectedId,
  String? savedTourId,
  String? activityTourId,
  DateTime? now,
}) {
  final chosen =
      findTourById(tourModels, currentSelectedId) ??
      findTourById(tourModels, savedTourId);
  if (chosen != null) return chosen;

  final tours = [for (final model in tourModels) model.tour];
  // By the live list alone: a section's last date is the start of its last
  // round, so while that round is played it already reads as over.
  final live = tours.where((tour) => liveTourIds.contains(tour.id)).toList()
    ..sort((a, b) {
      final byMirror = (a.isMirror ? 1 : 0).compareTo(b.isMirror ? 1 : 0);
      return byMirror != 0 ? byMirror : compareSectionStrength(a, b);
    });
  if (live.isNotEmpty) return live.first;

  return defaultSection(tours, now ?? DateTime.now()) ??
      findTourById(tourModels, activityTourId) ??
      tours.first;
}
