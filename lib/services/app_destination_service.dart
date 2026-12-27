import 'dart:async';

import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';

import 'package:chessever2/chat/botvinnik_provider.dart';
import 'package:chessever2/screens/collections/collection_author_screen.dart';
import 'package:chessever2/screens/collections/collection_share.dart' show collectionInitialTab;
import 'package:chessever2/screens/collections/collections_tab_provider.dart';
import 'package:chessever2/screens/countrymen/countrymen_tab_screen.dart';
import 'package:chessever2/screens/countrymen/provider/countrymen_mode_provider.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_screen.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_reader.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart';
import 'package:chessever2/screens/learn/learn_screen.dart';
import 'package:chessever2/screens/my_profile/my_profile_screen.dart';
import 'package:chessever2/screens/search/search_feeds.dart';
import 'package:chessever2/screens/search/search_tab_screen.dart';
import 'package:chessever2/screens/search/sections/search_openings_page.dart';
import 'package:chessever2/screens/search/sections/search_smart_events_page.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/config/feature_flags.dart';
import 'package:chessever2/screens/calendar/calendar_screen.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/collections/collections_screen.dart';
import 'package:chessever2/screens/favorites/favorites_tab_screen.dart';
import 'package:chessever2/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever2/screens/feed/news/news_link_screen.dart';
import 'package:chessever2/screens/feed/news/news_links.dart';
import 'package:chessever2/screens/feed/news/news_models.dart';
import 'package:chessever2/screens/for_you/discovery/news_screen.dart';
import 'package:chessever2/screens/for_you/discovery/likes_screen.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_link.dart';
import 'package:chessever2/screens/for_you/discovery/providers/reports_provider.dart';
import 'package:chessever2/screens/for_you/discovery/reports_screen.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/gamebase/gamebase_explorer_screen.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/inbox/inbox_screen.dart';
import 'package:chessever2/screens/library/library_screen.dart';
import 'package:chessever2/repository/gamebase/miniatures/miniatures_models.dart';
import 'package:chessever2/screens/library/miniatures/miniatures_mode_provider.dart';
import 'package:chessever2/screens/library/providers/miniatures_provider.dart';
import 'package:chessever2/screens/library/miniatures_screen.dart';
import 'package:chessever2/screens/library/twic_contents_screen.dart';
import 'package:chessever2/screens/my_likes/my_likes_screen.dart';
import 'package:chessever2/screens/my_prep/my_prep_home_screen.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/screens/settings/settings_page.dart';
import 'package:chessever2/screens/streaks/models/streak_models.dart';
import 'package:chessever2/screens/streaks/streak_player_screen.dart';
import 'package:chessever2/screens/streaks/streaks_screen.dart';
import 'package:chessever2/services/app_destination.dart';
import 'package:chessever2/widgets/paywall/premium_game_access.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

export 'app_destination.dart';

typedef AppDestinationAccessRequest =
    Future<bool> Function(BuildContext context, String featureId);
typedef AppDestinationPageNavigation =
    void Function(BuildContext context, Widget page, String routeName);

final appDestinationAccessRequestProvider =
    Provider<AppDestinationAccessRequest>(
      (ref) =>
          (context, featureId) => ensurePremiumGameAccess(
            context,
            featureId: featureId,
            returnTo: 'notification_route',
          ),
    );

final appDestinationPageNavigationProvider =
    Provider<AppDestinationPageNavigation>(
      (ref) => (context, page, routeName) {
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              settings: RouteSettings(name: routeName),
              builder: (_) => page,
            ),
          ),
        );
      },
    );

/// Opens a previously validated destination above the app's Home route.
///
/// The caller owns startup/auth readiness and establishes Home on a cold start.
/// Content resolution and exact inbox-message loading stay in the existing
/// deep-link router, injected here so the catalog has no router dependency.
/// A dismissed Premium sheet consumes the route; it never falls through to a
/// different destination or a browser. False means unavailable, not dismissed.
Future<bool> openAppDestination(
  BuildContext context,
  WidgetRef ref,
  AppDestination destination, {
  required Future<bool> Function(String link) openLegacyLink,
  Future<bool> Function(String messageId)? openInboxMessage,
  bool Function()? isCurrent,
}) async {
  if (!context.mounted) return false;
  bool canOpen() => context.mounted && (isCurrent?.call() ?? true);
  // A newer notification owns navigation. Consuming this older request avoids
  // its caller opening a fallback above the newer destination.
  if (!canOpen()) return true;
  try {
    void push(Widget page, {String? routeName}) {
      if (!canOpen()) return;
      ref.read(appDestinationPageNavigationProvider)(
        context,
        page,
        routeName ?? destination.uri.path,
      );
    }

    Future<bool> access(String feature) => canOpen()
        ? ref.read(appDestinationAccessRequestProvider)(context, feature)
        : Future.value(false);

    switch (destination.kind) {
      case AppDestinationKind.botvinnik:
        if (!ref.read(botvinnikTabAvailableProvider) ||
            !await ref.read(botvinnikEnabledProvider.future)) {
          return false;
        }
        if (context.mounted && canOpen()) _openHome(context, ref, destination);
      case AppDestinationKind.profile:
      case AppDestinationKind.home:
      // Events and Feed have the dock's slots: they open there, as Home
      // does, never as a second copy pushed over the shell.
      case AppDestinationKind.events:
      case AppDestinationKind.feed:
        if (!canOpen()) return true;
        _openHome(context, ref, destination);
      case AppDestinationKind.collections:
        // No dock slot: the Collections page, with its back, over the page
        // the link lands on (Home, from outside the app).
        push(
          CollectionsScreen(
            initialTab: CollectionsTab.values.byName(
              destination.section ?? 'collections',
            ),
          ),
        );
      case AppDestinationKind.collection:
        // Opens for every reader, as a shared collection link, a collection
        // push and the catalog do: a Premium collection gates when a game in
        // it opens (open_collection_game.dart), never at the page.
        final repo = ref.read(collectionsRepositoryProvider);
        final release = repo.holdFreshAccess(destination.id!);
        try {
          final collection = await repo.fetchCollection(destination.id!);
          if (!canOpen()) return true;
          push(
            CollectionScreen(
              collection: collection,
              initialTab: collectionInitialTab(destination.section),
            ),
          );
        } finally {
          release();
        }
      case AppDestinationKind.account:
        push(const MyProfileScreen());
      case AppDestinationKind.board:
        if (await requireFullAuthGuard(context)) {
          push(GamebaseExplorerScreen.scoped());
        }
      case AppDestinationKind.learn:
        push(const LearnScreen());
      case AppDestinationKind.search:
        switch (destination.section) {
          case 'openings':
            push(const SearchOpeningsPage());
          case 'smart-events':
            push(const SearchSmartEventsPage());
          default:
            ref.read(searchOpenedProvider.notifier).state = true;
            push(const SearchTabScreen(), routeName: searchRouteName);
        }
      case AppDestinationKind.versus:
        push(
          VersusScreen(
            initialKind: destination.section == 'countries'
                ? VersusKind.countries
                : VersusKind.players,
          ),
        );
      case AppDestinationKind.countrymen:
        final country = destination.query['country'];
        if (country != null && !CountrymenTabScreen.preselect(ref, country)) {
          return false;
        }
        final hold = ProviderScope.containerOf(
          context,
          listen: false,
        ).listen(selectedCountrymenModeProvider, (_, _) {});
        ref
            .read(selectedCountrymenModeProvider.notifier)
            .state = switch (destination.section) {
          'rankings' => CountrymenScreenMode.players,
          'events' => CountrymenScreenMode.events,
          _ => CountrymenScreenMode.games,
        };
        push(CountrymenTabScreen(initialCountryCode: country));
        unawaited(WidgetsBinding.instance.endOfFrame.then((_) => hold.close()));
      case AppDestinationKind.smartEvent:
        final request = searchSmartEventRequests.firstWhere(
          (request) =>
              request.tierLabel.toLowerCase().replaceAll(' ', '-') ==
              destination.id,
        );
        push(
          SmartEventScreen(
            request: request,
            initialTab: switch (destination.section) {
              'about' => 0,
              'events' => 2,
              _ => smartEventGamesTab,
            },
            showFilters: false,
          ),
        );
      case AppDestinationKind.collectionAuthor:
        final profile = collectionAuthorProfileProvider((
          id: destination.id!,
          name: '',
          collectionSlug: null,
        ));
        // The catalog lookup auto-disposes without a reader. Keep it alive
        // while navigating even when the network takes more than a frame.
        final hold = ref.listenManual(profile.future, (_, _) {});
        try {
          final author = await hold.read().timeout(const Duration(seconds: 10));
          if (!canOpen()) return true;
          if (author == null) return false;
          push(
            CollectionAuthorScreen(
              author: author,
              initialTab: destination.section == 'about' ? 0 : 1,
            ),
          );
        } finally {
          hold.close();
        }
      case AppDestinationKind.inbox:
        if (destination.id != null) {
          if (openInboxMessage == null) return false;
          final opened = await openInboxMessage(destination.id!);
          return !canOpen() || opened;
        }
        push(const InboxScreen());
      case AppDestinationKind.news:
        _openHome(context, ref, parseAppDestination('/app/home/discovery')!);
        // Give externally opened articles the same Back destination as a
        // reader opened from the news catalog.
        if (destination.id != null) {
          push(const NewsScreen(), routeName: '/app/news');
        }
        push(
          destination.id == null
              ? const NewsScreen()
              : NewsLinkScreen(
                  link: NewsLink(
                    id: int.parse(destination.id!),
                    publisher:
                        NewsPublisher.ofSource(destination.section) ??
                        NewsPublisher.chessever,
                  ),
                ),
        );
      case AppDestinationKind.likes:
        push(
          ProviderScope(
            overrides: [
              if (MostLikedPeriod.values.any(
                (period) => period.name == destination.section,
              )) ...[
                mostLikedPeriodProvider.overrideWith(
                  (ref) => MostLikedPeriod.values.byName(destination.section!),
                ),
                mostLikedDayProvider.overrideWith((ref) {
                  final date = destination.query['date'];
                  return date == null
                      ? null
                      : DateTime.tryParse('${date}T00:00:00Z');
                }),
              ],
            ],
            child: LikesScreen(
              showAbout: destination.section == 'about',
              initialView:
                  (destination.section == 'players' ||
                      destination.query['view'] == 'players')
                  ? MostLikedView.players
                  : MostLikedView.games,
            ),
          ),
        );
      case AppDestinationKind.miniatures:
        push(
          ProviderScope(
            overrides: [
              if (destination.section != null) ...[
                selectedMiniaturesModeProvider.overrideWith(
                  (ref) =>
                      MiniaturesScreenMode.values.byName(destination.section!),
                ),
                miniaturePlayersQueryProvider.overrideWith(
                  (ref) => const MiniaturePlayersQuery(),
                ),
                miniaturesFilterProvider.overrideWith(
                  (ref) => MiniatureGamesFilter(
                    dateFrom: destination.query['date'],
                    dateTo: destination.query['date'],
                  ),
                ),
              ],
            ],
            child: const MiniaturesScreen(),
          ),
        );
      case AppDestinationKind.reports:
        if (!await access('game_reports')) return true;
        // The whole link becomes the screen's query (shared codec): the
        // type chips, the search text and every filter. A single day stays
        // the shared-day link it always was; a range is a dialog filter.
        final link = reportsQueryFromLink(destination.uri);
        final day = link.dateFrom != null && link.dateFrom == link.dateTo
            ? link.dateFrom
            : null;
        push(
          ProviderScope(
            overrides: [
              if (destination.section != null) ...[
                reportsGameTypeProvider.overrideWith((ref) => link.types),
                reportsSearchQueryProvider.overrideWith(
                  (ref) => link.searchText,
                ),
                reportsFiltersProvider.overrideWith(
                  (ref) => day == null
                      ? link.filtersOnly
                      : link.filtersOnly.copyWith(dateFrom: null, dateTo: null),
                ),
                reportsDateProvider.overrideWith((ref) => day),
              ],
            ],
            child: const ReportsScreen(),
          ),
        );
      case AppDestinationKind.myPrep:
        push(switch (destination.section) {
          'games' => const MyPrepHomeScreen.myGames(),
          'players' => const MyPrepHomeScreen(
            initialTab: MyPrepHomeScreen.playersTab,
          ),
          _ => const MyPrepHomeScreen(),
        });
      case AppDestinationKind.prepProfile:
        final profile = await _prepProfile(context, destination.id!);
        if (!canOpen()) return true;
        if (profile == null) return false;
        final account = destination.query['account'];
        if (account != null && !profile.accounts.any((a) => a.key == account)) {
          return false;
        }
        push(
          PrepProfileScreen(
            profileId: profile.id,
            accountKey: account,
            initialTab: switch (destination.section) {
              'games' => prepProfileGamesTab,
              'build-tree' => 2,
              _ => 0,
            },
          ),
        );
      case AppDestinationKind.library:
        push(
          destination.section == 'databases'
              ? const Scaffold(body: LibraryScreen(databasesOnly: true))
              : const LibraryScreen(),
        );
      case AppDestinationKind.database:
        push(TwicContentsScreen(initialEvent: destination.query['event']));
      case AppDestinationKind.myLikes:
        push(const MyLikesScreen());
      case AppDestinationKind.calendar:
        final date = destination.query['date'];
        push(
          CalendarScreen(
            initialDate: date == null ? null : DateTime.parse(date),
          ),
        );
      case AppDestinationKind.favorites:
        push(
          FavoritesTabScreen(
            initialMode: switch (destination.section) {
              'events' || 'list' => FavoritesScreenMode.favorites,
              'players' => FavoritesScreenMode.players,
              _ => FavoritesScreenMode.games,
            },
          ),
        );
      case AppDestinationKind.settings:
        push(
          SettingsPage(
            initiallyExpanded: switch (destination.section) {
              'board' => SettingsSection.board,
              'engine' => SettingsSection.engine,
              'botvinnik' => SettingsSection.botvinnik,
              'notifications' => SettingsSection.notification,
              'customization' => SettingsSection.customization,
              _ => null,
            },
          ),
        );
      case AppDestinationKind.player:
        push(
          PlayerProfileScreen(
            fideId: int.parse(destination.id!),
            playerName: destination.query['name'] ?? '',
            initialTab: switch (destination.section) {
              'games' => PlayerProfileTab.games,
              'events' => PlayerProfileTab.events,
              _ => PlayerProfileTab.about,
            },
          ),
        );
      case AppDestinationKind.playerOpenings:
        if (!await access('opening_tree')) return true;
        if (!canOpen()) return true;
        final fideId = int.parse(destination.id!);
        final name = destination.query['name'] ?? '';
        final playerId = await ref
            .read(
              twicPlayerIdProvider(
                PlayerProfileKey(
                  fideId: fideId,
                  playerName: name,
                  source: PlayerProfileDataSource.twic,
                ),
              ).future,
            )
            .timeout(const Duration(seconds: 10));
        if (!canOpen()) return true;
        if (playerId == null || playerId.isEmpty) {
          return false;
        }
        final color = switch (destination.query['color']) {
          'white' => GamebasePlayerColor.white,
          'black' => GamebasePlayerColor.black,
          _ => null,
        };
        push(
          GamebaseExplorerScreen.scoped(
            initialPlayer: GamebasePlayer(
              id: playerId,
              fideId: destination.id!,
              name: name,
              gender: PlayerGender.male,
              fed: '',
            ),
            initialFilters: color == null
                ? null
                : GamebaseFilters(playerColor: color),
            initialFen: destination.line?.fen,
            initialMoves: destination.line?.moves,
          ),
        );
      case AppDestinationKind.streaks:
        if (!FeatureFlags.streaks) return false;
        final timeClass = StreakTimeClassX.tryParse(destination.query['tc']);
        push(
          destination.id == null
              ? StreaksScreen(initialClass: timeClass)
              : StreakPlayerScreen(
                  fideId: int.parse(destination.id!),
                  initialClass: timeClass,
                ),
        );
      case AppDestinationKind.explorer:
        push(
          GamebaseExplorerScreen.scoped(
            initialFen: destination.line?.fen,
            initialMoves: destination.line?.moves,
          ),
        );
      case AppDestinationKind.legacy:
        if (!canOpen()) return true;
        final opened = await openLegacyLink(destination.legacyLink!);
        return !canOpen() || opened;
    }
    return true;
  } catch (error) {
    if (!canOpen()) return true;
    debugPrint(
      '[AppDestination] Could not open ${destination.kind.name}: '
      '${error.runtimeType}',
    );
    return false;
  }
}

void _openHome(
  BuildContext context,
  WidgetRef ref,
  AppDestination destination,
) {
  // The main-tab provider auto-disposes. Hold it until Home has painted when
  // this notification creates Home for the first time.
  final container = ProviderScope.containerOf(context, listen: false);
  final hold = container.listen(selectedBottomNavBarItemProvider, (_, _) {});
  ref
      .read(selectedBottomNavBarItemProvider.notifier)
      .state = switch (destination.kind) {
    AppDestinationKind.events => BottomNavBarItem.tournaments,
    AppDestinationKind.feed => BottomNavBarItem.feed,
    AppDestinationKind.botvinnik => BottomNavBarItem.botvinnik,
    AppDestinationKind.profile => BottomNavBarItem.profile,
    _ => BottomNavBarItem.forYou,
  };
  // Landing on the section already open changes nothing the shell listens
  // to: ask for its bars, or the dock stays scrolled away.
  ref.read(homeChromeRevealRequestProvider.notifier).state++;
  if (destination.kind == AppDestinationKind.events) {
    ref.read(eventsListLinkRequestProvider.notifier).state++;
    ref.read(eventsDirectoryQueryProvider.notifier).state = '';
    ref.read(eventsDirectoryMonthsProvider.notifier).state = const {};
    final scope = destination.query['filter'];
    if (scope != null) {
      ref.read(eventsDirectoryFilterProvider.notifier).state = switch (scope) {
        'chesscom' => EventDirectoryFilter.chesscom,
        'fide' => EventDirectoryFilter.fide,
        _ => EventDirectoryFilter.all,
      };
    }
  }
  if (destination.kind == AppDestinationKind.events &&
      destination.section != null) {
    ref.read(selectedGroupCategoryProvider.notifier).state = GroupEventCategory
        .values
        .byName(destination.section!);
  }
  if (destination.kind == AppDestinationKind.home) {
    ref.read(selectedForYouTabProvider.notifier).select(
      switch (destination.section) {
        'my-space' => ForYouTab.mySpace,
        'discovery' => ForYouTab.discovery,
        _ => ForYouTab.today,
      },
    );
    ref.read(forYouSearchQueryProvider.notifier).state = '';
  }
  final navigator = Navigator.of(context);
  if (!popToHomeShell(navigator)) {
    var foundHome = false;
    navigator.popUntil((route) {
      foundHome = route.settings.name == '/home_screen';
      return foundHome || route.isFirst;
    });
    if (!foundHome) unawaited(navigator.pushNamed('/home_screen'));
  }
  unawaited(WidgetsBinding.instance.endOfFrame.then((_) => hold.close()));
}

Future<PrepProfile?> _prepProfile(BuildContext context, String id) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final ready = Completer<AsyncValue<List<PrepProfile>>>();
  final subscription = container.listen(prepProfilesProvider, (_, value) {
    if (!value.isLoading && !ready.isCompleted) ready.complete(value);
  }, fireImmediately: true);
  try {
    final profiles = await ready.future.timeout(const Duration(seconds: 10));
    return profiles.valueOrNull
        ?.where((profile) => profile.id == id)
        .firstOrNull;
  } finally {
    subscription.close();
  }
}
