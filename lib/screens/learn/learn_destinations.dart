import 'dart:async';

import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart'
    show Collection;
import 'package:chessever2/screens/chessboard/utils/board_learn_demo.dart';
import 'package:chessever2/screens/feed/news/feed_news.dart';
import 'package:chessever2/screens/feed/news/news_reader_screen.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/learn/learn_classic_games.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_edit_mode_provider.dart';
import 'package:chessever2/screens/my_space/widgets/space_database.dart';
import 'package:chessever2/screens/my_space/widgets/space_edit_tutorial.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/stories/story_models.dart';
import 'package:chessever2/screens/stories/story_row_prefs.dart';
import 'package:chessever2/screens/stories/story_viewer.dart';
import 'package:chessever2/screens/stories/story_visit.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The ways "Show me" gets the reader there. Each takes what outlives the
/// Learn page first (the container, the root navigator, the messenger):
/// going to a Home tab closes Learn, and its context and ref with it.
///
/// A place that needs data (a game, an event, a story) is read from what
/// the app already loads; when there is nothing to show, Show me goes to
/// the closest place that always has something, never to an empty page.

class _Kept {
  _Kept(BuildContext context)
    : container = ProviderScope.containerOf(context, listen: false),
      navigator = Navigator.of(context, rootNavigator: true),
      messenger = ScaffoldMessenger.maybeOf(context);

  final ProviderContainer container;
  final NavigatorState navigator;
  final ScaffoldMessengerState? messenger;

  /// The hint, once the place has drawn: a snack raised in the same frame
  /// as a route change is taken down with the page that raised it.
  void hint(
    String? text, {
    Duration after = const Duration(milliseconds: 450),
  }) {
    final messenger = this.messenger;
    if (text == null || messenger == null) return;
    unawaited(
      Future<void>.delayed(after, () {
        if (messenger.mounted) showAppSnackOn(messenger, text);
      }),
    );
  }

  /// Reads an auto-disposing provider's value, holding it alive until the
  /// value is in. Gives up after [timeout] with null.
  Future<T?> held<T>(
    ProviderListenable<Future<T>> provider, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final sub = container.listen<Future<T>>(provider, (_, _) {});
    try {
      return await sub.read().timeout(timeout);
    } catch (_) {
      return null;
    } finally {
      sub.close();
    }
  }
}

/// A Home tab, and a hint naming what to do there.
Future<void> learnOpenHome(
  BuildContext context,
  BottomNavBarItem item, {
  ForYouTab? homeTab,
  String? hint,
}) async {
  final kept = _Kept(context);
  if (homeTab != null) {
    kept.container.read(selectedForYouTabProvider.notifier).select(homeTab);
  }
  if (!openHomeSection(context, item, navigationType: 'learn')) {
    throw StateError('Home is not under Learn');
  }
  kept.hint(hint, after: const Duration(milliseconds: 650));
}

/// An app page by its `/app/...` path, over Learn: Back returns here.
Future<void> learnOpenLink(
  BuildContext context,
  String path, {
  String? hint,
}) async {
  final kept = _Kept(context);
  final opened = DeepLinkService.instance.openLinkInPlace(
    Uri.parse('https://chessever.com$path'),
  );
  if (!opened) throw StateError('Links are not ready');
  kept.hint(hint);
}

/// Live games to open a board on: the round with the most boards in play,
/// so there is a next game to swipe to. Empty when nothing is live or the
/// read fails.
Future<List<GamesTourModel>> _liveRound(_Kept kept) async {
  try {
    final rows = await kept.container
        .read(gameRepositoryProvider)
        .getTopLiveGames(limit: 80)
        .timeout(const Duration(seconds: 5));
    final byRound = <String, List<GamesTourModel>>{};
    for (final row in rows) {
      final game = GamesTourModel.fromGame(row);
      // A board with no move yet teaches nothing.
      if (game.lastMove == null) continue;
      byRound.putIfAbsent(game.roundId, () => []).add(game);
    }
    if (byRound.isEmpty) return const [];
    final round = byRound.values.reduce((a, b) => b.length > a.length ? b : a)
      ..sort((a, b) => (a.boardNr ?? 1 << 20).compareTo(b.boardNr ?? 1 << 20));
    return round;
  } catch (error) {
    debugPrint('[Learn] live round unavailable: $error');
    return const [];
  }
}

/// Opens a board and runs [request] on it.
///
/// A live round when one is on ([preferLive]), else the classics, which
/// need no network. [classicMoveIndex] opens the classic a few moves in
/// (a 0-based ply index; -1 is the start), where the explorer has a
/// well-trodden position to show.
Future<void> learnOpenBoard(
  BuildContext context,
  BoardLearnRequest request, {
  bool preferLive = true,
  int? classicMoveIndex,
}) async {
  final kept = _Kept(context);
  // Swiping needs a next game: a one-board round is no round to teach on.
  final minGames = request.demo == BoardLearnDemo.swipeGames ? 2 : 1;
  final fetched = preferLive
      ? await _liveRound(kept)
      : const <GamesTourModel>[];
  final live = fetched.length >= minGames ? fetched : const <GamesTourModel>[];
  // The reader left Learn while the round loaded: open nothing.
  if (!context.mounted) return;
  if (live.isEmpty && request.demo == BoardLearnDemo.like) {
    // The classics open as imported games, which cannot be liked, and a
    // finished game must pass its own access check first: Today opens any
    // game the reader may like, the way they always open it.
    return learnOpenHome(
      context,
      BottomNavBarItem.forYou,
      homeTab: ForYouTab.today,
      hint: 'Open any game, then double-tap one square to like it.',
    );
  }
  final games = live.isNotEmpty ? live : learnClassicGames();
  final view = live.isNotEmpty ? ChessboardView.forYou : ChessboardView.tour;
  kept.container.read(chessboardViewFromProviderNew.notifier).state = view;
  await kept.navigator.push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/learn/board'),
      builder: (_) => ChessBoardScreenNew(
        games: games,
        currentIndex: 0,
        viewSource: view,
        learnDemo: request,
        showClock: live.isNotEmpty,
        playerProfileDataSource: live.isNotEmpty
            ? PlayerProfileDataSource.supabase
            : PlayerProfileDataSource.twic,
        initialMoveIndexByGameId: live.isEmpty && classicMoveIndex != null
            ? {games.first.gameId: classicMoveIndex}
            : null,
      ),
    ),
  );
}

/// The story row's collections, lined up as the row on Today lines them up,
/// opened at the first. A reader who turned the row off is told where it is.
Future<void> learnOpenStories(BuildContext context, {String? hint}) async {
  final kept = _Kept(context);
  if (kept.container.read(storyRowPrefsProvider).mode == StoryRowMode.off) {
    return learnOpenHome(
      context,
      BottomNavBarItem.forYou,
      homeTab: ForYouTab.today,
      hint: 'Turn Collection stories on in Settings to see the story row.',
    );
  }
  final catalog = await kept.held(storyCollectionsProvider.future);
  final lineup = catalog == null || catalog.isEmpty
      ? null
      : selectStoryCollections(
          catalog,
          visit: kept.container.read(storyVisitProvider),
          hasMissedChances: false,
        );
  final collections = lineup == null
      ? const <Collection>[]
      : [...lineup.recent, ...lineup.archive];
  if (collections.isEmpty) {
    // No stories to open: Today, where the row lives when it has some.
    if (!context.mounted) return;
    return learnOpenHome(
      context,
      BottomNavBarItem.forYou,
      homeTab: ForYouTab.today,
      hint: 'Stories show in the row at the top of Today when there are some.',
    );
  }
  if (!context.mounted) return;
  kept.hint(hint, after: const Duration(milliseconds: 900));
  await openCollectionStories(
    context,
    collections: collections,
    initialIndex: 0,
  );
}

/// The newest story in the News reader.
Future<void> learnOpenNews(BuildContext context, {String? hint}) async {
  final kept = _Kept(context);
  final items = await kept.container
      .read(feedNewsProvider.future)
      .timeout(const Duration(seconds: 6));
  if (!context.mounted) return;
  if (items.isEmpty) throw StateError('No news');
  kept.hint(hint, after: const Duration(milliseconds: 900));
  await NewsReaderScreen.open(context, items.first);
}

/// An event's standings: one being played now, else one Today shows.
Future<void> learnOpenStandings(BuildContext context, {String? hint}) async {
  final kept = _Kept(context);
  final live = await kept.held(liveGroupBroadcastIdsProvider.future);
  String? eventId = live?.firstOrNull;
  eventId ??= kept.container.read(forYouEventsProvider).events.firstOrNull?.id;
  if (eventId == null) {
    if (!context.mounted) return;
    return learnOpenHome(
      context,
      BottomNavBarItem.tournaments,
      hint: 'Open any event, then Standings, and tap a row.',
    );
  }
  if (!context.mounted) return;
  final opened = await DeepLinkService.instance.openEventForShortcut(
    eventId: eventId,
    tab: 'standings',
  );
  if (!opened) throw StateError('Event $eventId did not open');
  kept.hint(hint, after: const Duration(milliseconds: 700));
}

/// My Space in Edit, with Edit's own tips over it. With nothing in My
/// Space there is nothing to edit; the hint says how to add.
Future<void> learnOpenSpaceEdit(BuildContext context) async {
  final kept = _Kept(context);
  await learnOpenHome(
    context,
    BottomNavBarItem.forYou,
    homeTab: ForYouTab.mySpace,
  );
  await Future<void>.delayed(const Duration(milliseconds: 600));
  // Read while My Space is on screen: both providers live with its view.
  // Null is still loading (the page draws its skeleton), not empty.
  var groups = kept.container.read(spaceCompactDatabaseGroupsProvider);
  for (var i = 0; groups == null && i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!kept.navigator.mounted) return;
    groups = kept.container.read(spaceCompactDatabaseGroupsProvider);
  }
  if (!kept.navigator.mounted) return;
  if (groups == null || groups.isEmpty) {
    // Nothing saved yet: Edit still moves Prep, Library and Likes.
    kept.container.read(spaceEditModeProvider.notifier).state = true;
    kept.hint(
      'Hold Prep, Library or Likes to move them. Tap + to add more.',
      after: Duration.zero,
    );
    return;
  }
  final store = kept.container.read(spaceEditTutorialStoreProvider);
  // Edit teaches itself the first time; later, Learn shows the tips again.
  final teachesItself = spaceEditTutorialStepsDue(
    store,
    SpaceSection.library,
  ).isNotEmpty;
  kept.container.read(spaceEditModeProvider.notifier).state = true;
  if (teachesItself || !kept.navigator.mounted) return;
  await Future<void>.delayed(const Duration(milliseconds: 350));
  if (!kept.navigator.mounted) return;
  unawaited(
    showSpaceEditTutorial(
      kept.navigator.context,
      section: SpaceSection.library,
      steps: spaceHomeEditTutorialSteps(
        spaceEditTutorialSteps(SpaceSection.library),
      ),
    ),
  );
}
