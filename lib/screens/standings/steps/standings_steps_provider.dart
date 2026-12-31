import 'package:chessever2/screens/standings/player_standing_sections_provider.dart';
import 'package:chessever2/screens/standings/steps/standings_steps.dart';
import 'package:chessever2/screens/tour_detail/about/event_page_provider.dart'
    show standingsAreOnlyPlayersProvider;
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart'
    show combinedCategorySelectedProvider;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart'
    show RoundStatus;
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The open event's table as steps, and what is known of it.
typedef StandingsStepsState = ({
  String tourId,
  StandingsSteps table,

  /// The table is one of several the organizer publishes for this event
  /// (juniors, seniors): the event's own places are not its places.
  String? section,
  bool over,
});

/// Null for a table that keeps its plain rows: a team event's players, a
/// knockout, consultation pairs, an event nobody has a point in yet, and
/// every table whose places do not follow from its points.
final standingsStepsProvider = Provider.autoDispose<StandingsStepsState?>((
  ref,
) {
  if (ref.watch(combinedCategorySelectedProvider)) return null;
  final open = ref.watch(
    tourDetailScreenProvider.select((state) {
      final detail = state.valueOrNull;
      final id = detail?.aboutTourModel.id ?? '';
      final model = detail?.tours.where((t) => t.tour.id == id).firstOrNull;
      return (
        id: id,
        over: model?.roundStatus == RoundStatus.completed,
        tour: model?.tour,
      );
    }),
  );
  if (open.id.isEmpty) return null;
  final (:knockout, :team) = ref.watch(
    knockoutTournamentStateProvider(
      open.id,
    ).select((state) => (knockout: state.isKnockout, team: state.isTeamEvent)),
  );
  if (knockout || team || ref.watch(standingsAreOnlyPlayersProvider)) {
    return null;
  }
  final players = ref.watch(playerTourScreenProvider).valueOrNull;
  if (players == null) return null;
  ref.watch(consultationPairsRevisionProvider);
  final pairs = ConsultationPairRegistry.instance;
  if (players.any((player) => pairs.isPairSide(player.name))) return null;
  final table = StandingsSteps.of(players, over: open.over);
  if (table == null) return null;
  final section = selectedOfficialPlayerSection(
    open.tour?.info.playerStandingSections ?? const [],
    ref.watch(selectedPlayerStandingSectionProvider(open.id)),
  );
  return (
    tourId: open.id,
    table: table,
    section: section?.name,
    over: open.over,
  );
});
