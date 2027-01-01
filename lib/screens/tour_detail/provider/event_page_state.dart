import 'package:chessever2/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/game_display_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Clears what an event page leaves in the app-wide event providers: its
/// tab, its round, its category, its search. [invalidate] is a widget's or
/// the container's.
void resetEventPageState(void Function(ProviderOrFamily provider) invalidate) {
  try {
    invalidate(selectedTourModeProvider);
    invalidate(gamesTourProvider);
    invalidate(userSelectedRoundProvider);
    invalidate(pendingRoundNavigationProvider);
    invalidate(tourDetailScreenProvider);
    invalidate(gamesAppBarProvider);
    invalidate(gamesTourScreenProvider);
    invalidate(gameDisplayModeProvider);
    invalidate(playerTourScreenProvider);
    invalidate(searchQueryProvider);
    invalidate(eventResultsShownProvider);
    // Scroll provider is scoped per screen; it disposes with its ProviderScope.
  } catch (e) {
    // Ignore errors during cleanup
    debugPrint('Error during provider cleanup: $e');
  }
}

/// Which event page may clear that state as it goes.
///
/// A link replaces the pages over Home, but the navigator keeps the replaced
/// page mounted until the new one has finished sliding in. Its cleanup then
/// ran after the link had chosen its round and tab, and threw both away. So
/// the link clears the old state itself, before it chooses, and the page it
/// replaces leaves the state alone.
abstract final class EventPageState {
  /// The mounted pages, oldest first, with the link selections each has seen.
  static final _pages = <Object, int>{};
  static int _linkSelections = 0;

  static void opened(Object page) => _pages[page] = _linkSelections;

  /// [page] is on top again, or was closed by the reader: the state is its own
  /// whatever a link chose before.
  static void reclaimed(Object page) {
    if (_pages.containsKey(page)) _pages[page] = _linkSelections;
  }

  static void closed(Object page) => _pages.remove(page);

  static bool ownedBy(Object page) =>
      _pages.isNotEmpty &&
      identical(_pages.keys.last, page) &&
      _pages[page] == _linkSelections;

  /// A link that replaces the open pages is about to choose an event. False
  /// when there was no page to take over from.
  static bool handOverToLink(WidgetRef ref) {
    if (_pages.isEmpty) return false;
    resetEventPageState(ref.invalidate);
    _linkSelections++;
    return true;
  }
}
