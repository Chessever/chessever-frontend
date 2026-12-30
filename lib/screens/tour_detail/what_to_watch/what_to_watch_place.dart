import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_flattened_layout.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/search_list_resume.dart';

/// Where the reader stood in the Games list before a filter, by what was at
/// its top. An index would not do: opening and folding rounds moves them all.
typedef GamesListPlace = ({String? gameId, String? roundId, double alignment});

/// What stood at [point] of [layout]; null at the top of the list.
GamesListPlace? gamesListPlaceAt(
  GamesTourFlattenedLayout layout,
  ListResumePoint? point,
) => point == null
    ? null
    : (
        gameId: layout.firstGameIdAt(point.index),
        roundId: layout.roundIdAt(point.index),
        alignment: point.alignment,
      );

/// Where the list goes once the filter is off: to [pickedRound], the round
/// picked by hand meanwhile, or else back to [before]. Null is its top.
ListResumePoint? gamesListPointAfterWatch(
  GamesTourFlattenedLayout layout, {
  required GamesListPlace? before,
  String? pickedRound,
}) {
  if (pickedRound != null) {
    if (layout.roundHeaderIndex(pickedRound) case final header?) {
      return ListResumePoint(index: header, alignment: 0);
    }
  }
  if (before == null) return null;
  final (:gameId, :roundId, :alignment) = before;
  final index =
      (gameId == null ? null : layout.itemIndexForGameId(gameId)) ??
      (roundId == null ? null : layout.roundHeaderIndex(roundId));
  return index == null
      ? null
      : ListResumePoint(index: index, alignment: alignment);
}
