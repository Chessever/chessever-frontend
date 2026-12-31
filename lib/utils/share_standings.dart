import 'package:chessever2/screens/standings/player_standing_sections_provider.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'dart:math' as math;

import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/standings/performance/performance_event_provider.dart';
import 'package:chessever2/screens/standings/steps/standings_share_picture.dart';
import 'package:chessever2/screens/standings/steps/standings_share_sheet.dart';
import 'package:chessever2/screens/standings/steps/standings_share_story.dart';
import 'package:chessever2/screens/standings/steps/standings_steps_provider.dart';
import 'package:chessever2/screens/standings/steps/standings_steps_view.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart'
    show isTeamEventProvider;
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_quick_actions.dart'
    show eventResultsAreCovered;
import 'package:chessever2/screens/tour_detail/widgets/standings_share_image_card.dart';
import 'package:chessever2/screens/standings/team_standing_model.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_standings.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/widgets/team_standings_share_image_card.dart';
import 'package:chessever2/screens/tour_detail/widgets/tournament_menu_button.dart'
    show shareEventPage;
import 'package:chessever2/utils/share_card.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/event_card/event_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The `?tab=` of the link an individual-standings share carries: the tab
/// whose table the image shows. A team event's individual table is its
/// Players tab; its Standings tab is the team table.
String standingsShareTab({
  required TournamentDetailScreenMode mode,
  required bool isTeamEvent,
}) => isTeamEvent && mode == TournamentDetailScreenMode.players
    ? kEventPlayersTab
    : kEventStandingsTab;

/// Shares the table on screen: the bar's share button and the screenshot
/// nudge of the Standings and Players tabs. An individual event offers its
/// pictures to choose from ([showStandingsShareSheet]); a team table, a
/// knockout and an event before its first result have the one picture. The
/// link is the event page with the tab's marker (`?tab=standings`), which
/// opens the same table on the web.
///
/// While No Spoilers covers the table there is no picture of it: the button
/// sends the event's link (from [button], on an iPad), and a [screenshot]
/// nothing.
Future<void> shareTournamentStandings(
  BuildContext context,
  WidgetRef ref, {
  bool screenshot = false,
  BuildContext? button,
}) async {
  if (eventResultsAreCovered(ref.read)) {
    final about = ref
        .read(tourDetailScreenProvider)
        .valueOrNull
        ?.aboutTourModel;
    if (about != null && !screenshot) {
      shareEventPage(button ?? context, about);
    }
    return;
  }

  // Combined lists every category's table, so "the standings" is the table
  // the reader has in front of them, not the category selected underneath.
  final combined = combinedStandingsShareTarget(ref);
  if (combined != null) {
    return shareCombinedStandingsSection(
      context,
      ref,
      tourId: combined.tourId,
      teams: combined.teams,
    );
  }

  final messenger = ScaffoldMessenger.of(context);
  try {
    final about = ref
        .read(tourDetailScreenProvider)
        .valueOrNull
        ?.aboutTourModel;
    if (about == null || about.name.isEmpty) {
      showAppSnackOn(messenger, 'Open an event to share its standings.');
      return;
    }

    final detail = ref.read(tourDetailScreenProvider).valueOrNull;
    final tour = detail?.tours
        .where((item) => item.tour.id == about.id)
        .firstOrNull
        ?.tour;
    final section = selectedOfficialPlayerSection(
      tour?.info.playerStandingSections ?? const [],
      ref.read(selectedPlayerStandingSectionProvider(about.id)),
    );
    final standingsTitle = section == null
        ? about.name
        : '${about.name} | ${section.name}';

    final mode = ref.read(selectedTourModeProvider);
    final isTeamEvent = ref.read(isTeamEventProvider(about.id));
    final teams =
        isTeamEvent && mode == TournamentDetailScreenMode.standings;
    final fallbackId = about.groupBroadcastId?.isNotEmpty == true
        ? about.groupBroadcastId!
        : about.id;
    // Gamebase-only virtual events have no page on chessever.com, so their
    // standings image goes out without a (dead) event link.
    final shareUrl = isVirtualGamebaseId(about.id)
        ? null
        : buildEventShareUrl(
            id: fallbackId,
            title: about.name,
            tourId: about.id,
            tourSlug: about.slug,
            tab: standingsShareTab(mode: mode, isTeamEvent: isTeamEvent),
          );

    final steps = teams ? null : ref.read(standingsStepsProvider);
    if (steps != null) {
      final favorites =
          ref.read(favoritePlayersProviderNew).valueOrNull ??
          const <FavoritePlayer>[];
      await showStandingsShareSheet(
        context,
        story: StandingsShareStory(
          table: steps.table,
          eventName: standingsTitle,
          event: steps.section != null
              ? null
              : ref.read(performanceEventProvider(about.id)).valueOrNull,
          over: steps.over,
          mine: favoriteStandingsRows(steps.table, favorites),
          games:
              ref.read(gamesTourProvider(about.id)).valueOrNull ?? const [],
        ),
        shareUrl: shareUrl,
        subject: '$standingsTitle standings',
        fileStem: _fileStem(about.name),
        country:
            ref
                .read(countryDropdownProvider)
                .valueOrNull
                ?.countryCode
                .toUpperCase() ??
            '',
        // The reader is looking at these players already.
        start: switch (ref.read(standingsFilterProvider(about.id))) {
          WatchFilter.favorites => StandingsPictureKind.favorites,
          WatchFilter.countrymen => StandingsPictureKind.country,
          _ => StandingsPictureKind.podium,
        },
      );
      return;
    }

    // The team table is built from the players', so awaiting these settles
    // both.
    final standings = await ref.read(playerTourScreenProvider.future);
    if (!context.mounted) return;
    final teamTable = teams
        ? ref.read(teamStandingsProvider).valueOrNull ??
              const <TeamStandingModel>[]
        : const <TeamStandingModel>[];
    if (teams ? teamTable.isEmpty : standings.isEmpty) {
      showAppSnackOn(
        messenger,
        'Standings are still loading. Try again in a moment.',
      );
      return;
    }

    await _presentStandingsShare(
      context,
      title: standingsTitle,
      fileStem: about.name,
      fileSuffix: teams ? 'team-standings' : 'standings',
      telemetryObject: teams ? 'team_standings' : 'standings',
      shareUrl: shareUrl,
      card: (context, width) async => teams
          ? TeamStandingsShareImageCard(
              width: width,
              eventName: about.name,
              standings: teamTable,
            )
          : StandingsShareImageCard(
              width: width,
              eventName: standingsTitle,
              standings: standings,
              photos: await loadStandingsPhotos(context, standings),
            ),
    );
  } catch (e) {
    debugPrint('Failed to share standings: $e');
    if (!context.mounted) return;
    showAppSnackOn(
      messenger,
      'Could not share standings. Please try again.',
      tone: AppSnackTone.danger,
    );
  }
}

String _fileStem(String name) {
  final safe = name
      .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '')
      .toLowerCase();
  return safe.isEmpty ? 'chessever-event' : safe;
}

/// Renders [card] to an image and opens the Share Image / Share Link preview.
Future<void> _presentStandingsShare(
  BuildContext context, {
  required String title,
  required String fileStem,
  required String fileSuffix,
  required String? shareUrl,
  required Future<Widget?> Function(BuildContext context, double width) card,
  String telemetryObject = 'standings',
}) {
  final width = math.min(MediaQuery.sizeOf(context).width, 430.0);
  return sharePicture(
    context,
    width: width,
    card: (context) => card(context, width),
    fileName: '${_fileStem(fileStem)}-$fileSuffix.png',
    subject: title.trim().isNotEmpty
        ? '$title standings'
        : 'ChessEver standings',
    url: shareUrl,
    telemetryObject: telemetryObject,
    failure: 'Could not share standings. Please try again.',
  );
}

/// The table a standings share captures while the Standings or Players tab is
/// shown in Combined: the first one the reader has left open, which is the
/// one at the top of their list. Null when the tab shows a single category.
({String tourId, String label, bool teams})? combinedStandingsShareTarget(
  WidgetRef ref,
) {
  if (!ref.read(combinedCategorySelectedProvider)) return null;
  final mode = ref.read(selectedTourModeProvider);
  final CombinedStandingsView view;
  switch (mode) {
    case TournamentDetailScreenMode.standings:
      view = CombinedStandingsView.standings;
    case TournamentDetailScreenMode.players:
      view = CombinedStandingsView.players;
    case TournamentDetailScreenMode.about:
    case TournamentDetailScreenMode.games:
    case TournamentDetailScreenMode.bracket:
      return null;
  }
  final sections = [
    for (final section in ref.read(combinedStandingsProvider(view)).sections)
      if (!section.hasError) section,
  ];
  if (sections.isEmpty) return null;
  final collapsed = ref.read(combinedStandingsCollapsedProvider);
  final target = sections.firstWhere(
    (section) => !collapsed.contains(section.group.id),
    orElse: () => sections.first,
  );
  return (
    tourId: target.tourId,
    label: target.group.label,
    teams: target.showsTeams,
  );
}

/// Shares one category's table from the Combined Standings tab: its players,
/// or its teams when [teams] is set. The image and the link name that
/// category, whichever one is selected underneath.
Future<void> shareCombinedStandingsSection(
  BuildContext context,
  WidgetRef ref, {
  required String tourId,
  required bool teams,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final tour = ref
        .read(tourDetailScreenProvider)
        .valueOrNull
        ?.tours
        .where((item) => item.tour.id == tourId)
        .firstOrNull
        ?.tour;
    if (tour == null) {
      showAppSnackOn(messenger, 'Open an event to share its standings.');
      return;
    }

    final section = selectedOfficialPlayerSection(
      tour.info.playerStandingSections,
      ref.read(selectedPlayerStandingSectionProvider(tourId)),
    );
    // A table that spans the pages of a board-paginated tournament is that
    // tournament's, not "Boards 1-100"'s.
    final tours =
        ref.read(tourDetailScreenProvider).valueOrNull?.tours ?? const [];
    final spansPages =
        standingsToursFor(tours, tourId: tourId, tourName: tour.name).length >
        1;
    final pagedName = boardPaginationBaseName(
      tour.name,
    ).replaceFirst(RegExp(r'[\s|:\-–—]+$'), '');
    final tableName =
        spansPages && pagedName.isNotEmpty ? pagedName : tour.name;
    final title =
        section == null ? tableName : '$tableName | ${section.name}';
    final groupId = tour.groupBroadcastId;
    final shareUrl =
        section?.sourceUrl ??
        (isVirtualGamebaseId(tour.id)
            ? null
            : buildEventShareUrl(
              id: groupId != null && groupId.isNotEmpty ? groupId : tour.id,
              title: tour.name,
              tourId: tour.id,
              tourSlug: tour.slug,
              tab: kEventStandingsTab,
            ));

    // The team table is built from the players', so awaiting these settles
    // both.
    final players = await ref.read(categoryStandingsProvider(tourId).future);
    if (!context.mounted) return;
    final teamTable =
        teams
            ? ref.read(categoryTeamStandingsProvider(tourId)).valueOrNull ??
                const <TeamStandingModel>[]
            : const <TeamStandingModel>[];
    if (teams ? teamTable.isEmpty : players.isEmpty) {
      showAppSnackOn(
        messenger,
        'Standings are still loading. Try again in a moment.',
      );
      return;
    }

    await _presentStandingsShare(
      context,
      title: title,
      fileStem: tableName,
      fileSuffix: teams ? 'team-standings' : 'standings',
      shareUrl: shareUrl,
      card: (context, width) async => teams
          ? TeamStandingsShareImageCard(
              width: width,
              eventName: title,
              standings: teamTable,
            )
          : StandingsShareImageCard(
              width: width,
              eventName: title,
              standings: players,
              photos: await loadStandingsPhotos(context, players),
            ),
    );
  } catch (e) {
    debugPrint('Failed to share standings: $e');
    if (!context.mounted) return;
    showAppSnackOn(
      messenger,
      'Could not share standings. Please try again.',
      tone: AppSnackTone.danger,
    );
  }
}
