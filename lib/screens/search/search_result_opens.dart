import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/for_you/open_for_you_event.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Where each kind of search result leads, the same from Search and from the
// Library's field.

void openSearchedEvent(
  BuildContext context,
  WidgetRef ref,
  GroupEventCardModel tournament,
) {
  openForYouEvent(
    context,
    ref,
    eventId: tournament.id,
    category: GroupEventCategory.search,
  );
}

void openSearchedPlayer(BuildContext context, SearchPlayer player) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => PlayerProfileScreen(
        fideId: player.fideId,
        playerName: player.name,
        title: player.title,
        federation: player.fed,
        rating: player.rating,
        gamebasePlayerId: player.gamebasePlayerId,
        memorialSourceIdentity: player.memorialSourceIdentity,
        memorialRouteId: player.memorialRouteId,
      ),
    ),
  );
}

void openSearchedOpening(BuildContext context, OpeningSearchSelection opening) {
  openSearchedSmartEvent(
    context,
    SmartEventRequest.forOpeningSelection(opening),
  );
}

/// Opened from a search it is exactly what was searched for: no Filters on
/// it (the title's tier dropdown still moves it).
void openSearchedSmartEvent(BuildContext context, SmartEventRequest request) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => SmartEventScreen(request: request, showFilters: false),
    ),
  );
}
