// The filters over a big round and what they mean. chessever.com has the same
// file (`lib/desktop/events/what_to_watch.dart` in chessever_frontend_desktop):
// a limit changed in one changes in both.

/// The ways to narrow an event to the boards worth opening, in the order their
/// chips stand.
enum WatchFilter {
  favorites,
  countrymen,
  onFire,
  unbeaten,
  upsets;

  /// Made of the event's results: No Spoilers takes it away, and the flame and
  /// the shield with it. A shield gone after a loss tells the loss.
  bool get tellsResults => switch (this) {
    favorites || countrymen => false,
    onFire || unbeaten || upsets => true,
  };
}

/// A round with fewer boards than this is read at a glance. An event of such
/// rounds alone has no filters.
const whatToWatchMinimumBoards = 12;

/// Rating points a performance is above the player's rating to be on fire.
const onFireMargin = 200;

/// Rating points between two players for a win to be an upset.
const upsetRatingGap = 150;

/// Games in a row without a loss that make a player unbeaten.
const unbeatenRun = 10;

/// What [filter] is called.
String watchFilterName(WatchFilter filter) => switch (filter) {
  WatchFilter.favorites => 'Favorites',
  WatchFilter.countrymen => 'Countrymen',
  WatchFilter.onFire => 'On fire',
  WatchFilter.unbeaten => 'Unbeaten',
  WatchFilter.upsets => 'Upsets',
};

/// What [filter] means, in the words shown to the reader. [pool] is
/// `standard`, `rapid` or `blitz`.
String watchFilterMeaning(WatchFilter filter, {required String pool}) =>
    switch (filter) {
      WatchFilter.favorites => 'Players you follow',
      WatchFilter.countrymen => 'Players from your country',
      WatchFilter.onFire => '$onFireMargin+ above their rating in this event',
      WatchFilter.unbeaten =>
        'Unbeaten in $unbeatenRun+ '
            '${pool == 'standard' ? 'classical' : pool} games',
      WatchFilter.upsets => 'A player rated $upsetRatingGap+ lower won',
    };

/// What the list says when [filter] leaves nothing of the event.
String watchFilterEmpty(WatchFilter filter) => switch (filter) {
  WatchFilter.upsets => 'No upset in this event yet',
  _ => 'No such game in this event',
};
