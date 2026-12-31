import 'dart:async';

import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/my_space/widgets/space_player_strip.dart'
    show spaceSurname;
import 'package:chessever2/screens/tour_detail/about/event_page_provider.dart';
import 'package:chessever2/screens/tour_detail/about/event_pieces.dart';
import 'package:chessever2/screens/tour_detail/about/event_sheets.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/screens/tour_detail/about/event_wall.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_player_nav.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_list_end.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_quick_actions.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// No Spoilers: who plays, and not how it went.
class ResultsCover extends StatelessWidget {
  const ResultsCover({
    super.key,
    required this.title,
    required this.players,
    required this.onPlayer,
    required this.onEveryone,
    required this.onShow,
    this.onDetails,
    this.plan,
    this.clearCorner = false,
    this.alone = false,
  });

  final String title;
  final List<WallPlayer> players;

  /// [players] are not all who play in the event.
  final bool alone;
  final ValueChanged<WallPlayer> onPlayer;
  final VoidCallback onEveryone;
  final VoidCallback onShow;
  final VoidCallback? onDetails;
  final Widget? plan;
  final bool clearCorner;

  @override
  Widget build(BuildContext context) => EventPageFrame(
    title: title,
    words: (
      'Results are hidden',
      !alone && players.isNotEmpty
          ? 'No Spoilers is on for this event. Everyone who plays is here.'
          : 'No Spoilers is on for this event.',
    ),
    onDetails: onDetails,
    ground: players.isEmpty
        ? const SizedBox.expand()
        : EventWall(
            players: players,
            onPlayer: onPlayer,
            onEveryone: onEveryone,
          ),
    caption: !alone && players.isNotEmpty ? ('${players.length} ', 'players') : null,
    action: ('Show results', onShow),
    clearCorner: clearCorner,
    plan: plan,
  );
}

/// Shows the results of [tourIds] on every page of the event, until No
/// Spoilers is turned on again or the event is left.
void showEventResults(WidgetRef ref, Iterable<String> tourIds) {
  final shown = ref.read(eventResultsShownProvider.notifier);
  shown.state = {...shown.state, ...tourIds};
}

/// The player's own card in the event.
void openEventPlayerCard(
  BuildContext context,
  WidgetRef ref,
  PlayerCard card, [
  PlayerStandingModel? standing,
]) {
  HapticFeedbackService.navigation();
  openPlayerScoreCard(
    context,
    ref,
    standing ??
        PlayerStandingModel(
          countryCode: card.countryCode,
          title: card.title.isEmpty ? null : card.title,
          name: card.name,
          score: card.rating,
          scoreChange: 0,
          hasRatingDiff: false,
          hasRating: card.rating > 0,
          matchScore: null,
          fideId: card.fideId,
        ),
  );
}

/// The same over what one player or team did in the event.
class PlayerResultsCover extends ConsumerWidget {
  const PlayerResultsCover({
    super.key,
    required this.tourIds,
    required this.title,
    required this.players,
    this.onPlayer,
  });

  final Iterable<String> tourIds;
  final String title;
  final List<PlayerCard> players;
  final ValueChanged<PlayerCard>? onPlayer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loved = watchFavorites(ref);
    return ResultsCover(
      title: title,
      alone: true,
      players: [
        for (final card in players)
          WallPlayer(
            key: eventPlayerKey(card),
            card: card,
            name: spaceSurname(card.name),
            loved: loved(card),
          ),
      ],
      onPlayer: (player) => onPlayer?.call(player.card),
      onEveryone: () {},
      onShow: () => showEventResults(ref, tourIds),
    );
  }
}

/// A tab of the event made of its results ([child]: a table, the bracket),
/// under the About page's cover while the event hides them.
class CoveredResults extends ConsumerWidget {
  const CoveredResults({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(eventSpoilerTourIdsProvider);
    final covered = ref.watch(eventResultsCoveredProvider(ids.join(',')));
    if (covered == null) return const SizedBox.expand();
    if (!covered) return child;

    final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
    final tours = [
      for (final model in detail?.tours ?? const [])
        if (ids.contains(model.tour.id)) model.tour as Tour,
    ];
    final selected = tours
        .where((tour) => tour.id == detail?.aboutTourModel.id)
        .firstOrNull;
    final page = ref.watch(eventPageProvider);
    // Not known yet whether there is a result to hide.
    if (page == null) return const SizedBox.expand();
    if (page.moment == EventMoment.soon ||
        page.moment == EventMoment.before ||
        _allAhead(tours)) {
      return child;
    }

    final cards = <String, PlayerCard>{
      for (final tour in tours)
        for (final player in tour.players)
          if (player.name.trim().isNotEmpty)
            if (eventCardOf(player) case final card) eventPlayerKey(card): card,
      for (final card in page.players) eventPlayerKey(card): card,
    };
    final byRating = cards.entries.toList()
      ..sort((a, b) {
        final rating = b.value.rating.compareTo(a.value.rating);
        return rating != 0 ? rating : a.value.name.compareTo(b.value.name);
      });
    final loved = watchFavorites(ref);
    void details() {
      if (selected == null) return;
      HapticFeedbackService.cardTap();
      unawaited(
        showEventDetails(
          context,
          tour: selected,
          players: cards.length,
          plan: page.plan,
        ),
      );
    }

    return Padding(
      // The bar floats over the tab.
      padding: EdgeInsets.only(
        bottom:
            EventGamesListEnd.tableEnd(context) -
            MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: ResultsCover(
        title: selected?.name ?? '',
        players: [
          for (final MapEntry(:key, value: card) in byRating)
            WallPlayer(
              key: key,
              card: card,
              name: page.event?.shortName(card) ?? spaceSurname(card.name),
              loved: loved(card),
            ),
        ],
        onPlayer: (player) => openEventPlayerCard(context, ref, player.card),
        onEveryone: details,
        onDetails: details,
        onShow: () => showEventResults(ref, ids),
      ),
    );
  }

  static bool _allAhead(List<Tour> tours) {
    final now = DateTime.now();
    return tours.isNotEmpty &&
        tours.every((tour) => tour.dates.firstOrNull?.isAfter(now) ?? false);
  }
}
