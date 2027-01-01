import 'dart:async';
import 'package:chessever2/chat/botvinnik_provider.dart';
import 'package:chessever2/screens/collections/collection_author_screen.dart';
import 'package:chessever2/screens/collections/collections_tab_provider.dart';
import 'package:chessever2/screens/countrymen/countrymen_tab_screen.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_screen.dart';
import 'package:chessever2/screens/learn/learn_screen.dart';
import 'package:chessever2/screens/my_profile/my_profile_screen.dart';
import 'package:chessever2/screens/search/sections/search_openings_page.dart';
import 'package:chessever2/screens/search/sections/search_smart_events_page.dart';
import 'package:chessever2/screens/search/search_tab_screen.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/collections/collections_screen.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dio/dio.dart';
import 'package:chessever2/screens/library/library_screen.dart';
import 'package:chessever2/screens/my_prep/my_prep_home_screen.dart';
import 'package:chessever2/screens/my_likes/my_likes_screen.dart';

import 'package:chessever2/screens/for_you/discovery/data/discovery_repository.dart';
import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/screens/for_you/discovery/providers/reports_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/gamebase/miniatures/miniatures_models.dart';
import 'package:chessever2/screens/library/miniatures/miniatures_mode_provider.dart';
import 'package:chessever2/screens/library/providers/miniatures_provider.dart';
import 'package:chessever2/screens/for_you/discovery/likes_screen.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart';

import 'package:chessever2/screens/favorites/favorites_tab_screen.dart';
import 'package:chessever2/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever2/screens/gamebase/gamebase_explorer_screen.dart';
import 'package:chessever2/screens/group_event/directory/events_directory_screen.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/library/twic_contents_screen.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/settings/settings_page.dart';
import 'package:chessever2/services/app_destination_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _ChatPreference extends BotvinnikEnabledNotifier {
  _ChatPreference(this.enabled);
  final bool enabled;
  @override
  Future<bool> build() async => enabled;
}

class _MiniaturesRepo extends Fake implements GamebaseRepository {
  final filters = <MiniatureGamesFilter>[];
  @override
  Future<GamebaseMiniaturesPage> getMiniatures({
    MiniatureGamesFilter filter = MiniatureGamesFilter.defaultFilter,
    int limit = 50,
    int offset = 0,
  }) async {
    filters.add(filter);
    return const GamebaseMiniaturesPage(
      items: [],
      total: 0,
      limit: 50,
      offset: 0,
    );
  }
}

class _ReportsRepo extends Fake implements DiscoveryRepository {
  final requests = <ReportsQuery>[];
  @override
  Future<AnalyzedGamesPage> fetchReportGamesPage({
    int pageSize = 30,
    ReportsQuery query = const ReportsQuery(),
    AnalyzedGamesCursor? after,
  }) async {
    requests.add(query);
    return const AnalyzedGamesPage(items: []);
  }
}

void main() {
  late BuildContext context;
  late WidgetRef ref;
  late List<Widget> opened;
  late List<String> routeNames;
  late List<String> requestedFeatures;
  late List<String> legacyLinks;
  late List<String> inboxIds;
  var entitled = true;

  setUp(() {
    opened = [];
    routeNames = [];
    requestedFeatures = [];
    legacyLinks = [];
    inboxIds = [];
    entitled = true;
  });

  Future<void> host(WidgetTester tester, {List<Override> extra = const []}) =>
      tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...extra,
            appDestinationPageNavigationProvider.overrideWithValue((
              _,
              page,
              name,
            ) {
              opened.add(page);
              routeNames.add(name);
            }),
            appDestinationAccessRequestProvider.overrideWithValue((
              _,
              feature,
            ) async {
              requestedFeatures.add(feature);
              return entitled;
            }),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (ctx, widgetRef, _) {
                context = ctx;
                ref = widgetRef;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

  Future<bool> open(String raw) => openAppDestination(
    context,
    ref,
    parseAppDestination(raw)!,
    openLegacyLink: (link) async {
      legacyLinks.add(link);
      return true;
    },
    openInboxMessage: (id) async {
      inboxIds.add(id);
      return true;
    },
  );

  testWidgets('My Space components open the matching personal pages', (
    tester,
  ) async {
    await host(tester);
    expect(await open('/app/my-space/prep'), isTrue);
    expect(opened.last, isA<MyPrepHomeScreen>());
    expect(await open('/app/my-space/likes'), isTrue);
    expect(opened.last, isA<MyLikesScreen>());
    expect(await open('/app/my-space/library'), isTrue);
    expect(
      (opened.last as LibraryScreen).databasesOnly,
      isTrue,
    );
    expect(await open('/app/library'), isTrue);
    expect((opened.last as LibraryScreen).databasesOnly, isFalse);
  });

  testWidgets('Library stands as a page of its own behind any link', (
    tester,
  ) async {
    final errors = <String>[];
    final report = FlutterError.onError;
    FlutterError.onError = (details) =>
        errors.add(details.exceptionAsString());
    addTearDown(() => FlutterError.onError = report);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const LibraryScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
    FlutterError.onError = report;
    expect(
      errors.where((error) => error.contains('No Material widget found')),
      isEmpty,
    );
  });

  testWidgets(
    'Reports links retain the Premium gate and scope type/date into the query',
    (tester) async {
      final repo = _ReportsRepo();
      await host(
        tester,
        extra: [discoveryRepositoryProvider.overrideWithValue(repo)],
      );
      final parent = ProviderScope.containerOf(context, listen: false);
      ref.read(reportsGameTypeProvider.notifier).state = {
        ReportGameType.marathon,
      };
      ref.read(reportsDateProvider.notifier).state = DateTime.utc(2026, 9, 1);
      final rootSubscription = parent.listen(reportsGamesProvider, (_, __) {});
      await tester.pump();
      for (final type in <ReportGameType?>[null, ...ReportGameType.values]) {
        opened.clear();
        expect(
          await open('/app/reports/${type?.key ?? 'all'}?date=2026-10-28'),
          isTrue,
        );
        final scope = opened.single as ProviderScope;
        final child = ProviderContainer(
          parent: parent,
          overrides: scope.overrides,
        );
        final subscription = child.listen(reportsGamesProvider, (_, __) {});
        await tester.pump(const Duration(milliseconds: 1));
        expect(
          child.read(reportsGameTypeProvider),
          type == null ? isEmpty : {type},
        );
        expect(child.read(reportsDateProvider), DateTime.utc(2026, 10, 28));
        expect(repo.requests.last.types, type == null ? isEmpty : {type});
        expect(repo.requests.last.dateFrom, DateTime.utc(2026, 10, 28));
        expect(repo.requests.last.dateTo, DateTime.utc(2026, 10, 28));
        expect(parent.read(reportsGameTypeProvider), {ReportGameType.marathon});
        expect(parent.read(reportsDateProvider), DateTime.utc(2026, 9, 1));
        subscription.close();
        child.dispose();
        await tester.pump(const Duration(milliseconds: 1));
      }
      opened.clear();
      entitled = false;
      expect(await open('/app/reports/comeback?date=2026-10-28'), isTrue);
      expect(opened, isEmpty);
      expect(requestedFeatures, everyElement('game_reports'));
      rootSubscription.close();
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  testWidgets(
    'a filtered Reports link opens Reports with its search and every filter',
    (tester) async {
      final repo = _ReportsRepo();
      await host(
        tester,
        extra: [discoveryRepositoryProvider.overrideWithValue(repo)],
      );
      final parent = ProviderScope.containerOf(context, listen: false);
      ref.read(reportsSearchQueryProvider.notifier).state = 'kept';
      ref.read(reportsFiltersProvider.notifier).state = const ReportsQuery(
        feds: {'USA'},
      );
      final rootSubscription = parent.listen(reportsGamesProvider, (_, __) {});
      await tester.pump();
      expect(
        await open(
          'https://chessever.com/app/reports/all?q=carlsen'
          '&types=brilliant,comeback&player=1503014&presult=win&tc=blitz'
          '&elo=2600-&basis=max&from=2026-12-01&to=2026-12-20&event=t1,t2',
        ),
        isTrue,
      );
      final scope = opened.single as ProviderScope;
      final child = ProviderContainer(
        parent: parent,
        overrides: scope.overrides,
      );
      final subscription = child.listen(reportsGamesProvider, (_, __) {});
      await tester.pump(const Duration(milliseconds: 1));
      final sent = repo.requests.last;
      expect(sent.searchText, 'carlsen');
      expect(sent.types, {ReportGameType.brilliant, ReportGameType.comeback});
      expect(sent.fideId, 1503014);
      expect(sent.playerResults, {'win'});
      expect(sent.timeControls, {'blitz'});
      expect(sent.ratingMin, 2600);
      expect(sent.effectiveRatingBasis, 'max');
      expect(sent.tourIds, {'t1', 't2'});
      // Nothing from the screen behind it leaks in.
      expect(sent.feds, isEmpty);
      // A range is a dialog filter, not the shared-day link.
      expect(child.read(reportsDateProvider), isNull);
      expect(
        child.read(reportsFiltersProvider).dateFrom,
        DateTime.utc(2026, 12, 1),
      );
      expect(
        child.read(reportsFiltersProvider).dateTo,
        DateTime.utc(2026, 12, 20),
      );
      expect(child.read(reportsSearchQueryProvider), 'carlsen');
      expect(parent.read(reportsSearchQueryProvider), 'kept');
      subscription.close();
      child.dispose();
      rootSubscription.close();
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  testWidgets(
    'Miniatures links scope the tab and date and feed the paginated query',
    (tester) async {
      final repo = _MiniaturesRepo();
      await host(
        tester,
        extra: [gamebaseRepositoryProvider.overrideWithValue(repo)],
      );
      final parent = ProviderScope.containerOf(context, listen: false);
      final parentListener = parent.listen(miniatureGamesProvider, (_, __) {});
      ref.read(miniaturesFilterProvider.notifier).state =
          const MiniatureGamesFilter(search: 'old filter');
      final playerQueryListener = parent.listen(
        miniaturePlayersQueryProvider,
        (_, __) {},
      );
      ref.read(miniaturePlayersQueryProvider.notifier).state =
          const MiniaturePlayersQuery(search: 'old player');
      await tester.pump();
      for (final tab in MiniaturesScreenMode.values) {
        opened.clear();
        final date = tab == MiniaturesScreenMode.games ? '2026-10-28' : null;
        expect(
          await open(
            '/app/miniatures/${tab.name}${date == null ? '' : '?date=$date'}',
          ),
          isTrue,
        );
        final scope = opened.single as ProviderScope;
        final child = ProviderContainer(
          parent: parent,
          overrides: scope.overrides,
        );
        final gamesListener = child.listen(miniatureGamesProvider, (_, __) {});
        await tester.pump();
        expect(child.read(selectedMiniaturesModeProvider), tab);
        expect(child.read(miniaturesFilterProvider).dateFrom, date);
        expect(child.read(miniaturesFilterProvider).dateTo, date);
        expect(child.read(miniaturesFilterProvider).search, isNull);
        expect(child.read(miniaturePlayersQueryProvider).search, isNull);
        expect(parent.read(miniaturePlayersQueryProvider).search, 'old player');
        expect(repo.filters.last.dateFrom, date);
        expect(repo.filters.last.dateTo, date);
        expect(
          repo.filters.last.queryParameters(limit: 50, offset: 0)['dateFrom'],
          date,
        );
        expect(parent.read(miniaturesFilterProvider).search, 'old filter');
        gamesListener.close();
        child.dispose();
        await tester.pump(const Duration(milliseconds: 1));
      }
      parentListener.close();
      playerQueryListener.close();
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  testWidgets(
    'Likes destination restores period, range and Players in its own scope',
    (tester) async {
      await host(tester);
      ref.read(mostLikedDayProvider.notifier).state = DateTime(2026, 8, 1);
      expect(
        await open('/app/likes/month?date=2026-09-23&view=players'),
        isTrue,
      );
      final scope = opened.single as ProviderScope;
      final container = ProviderContainer(overrides: scope.overrides);
      addTearDown(container.dispose);
      expect(container.read(mostLikedPeriodProvider), MostLikedPeriod.month);
      // Most Liked periods are shared worldwide at 00:00 UTC (37.9.9,
      // 995ce38a): the link's date is restored as that UTC day, whatever the
      // reader's time zone, and its month starts on the 1st at 00:00 UTC.
      expect(container.read(mostLikedDayProvider), DateTime.utc(2026, 9, 23));
      expect(
        MostLikedQuery(
          container.read(mostLikedPeriodProvider),
          container.read(mostLikedDayProvider)!,
        ).start,
        DateTime.utc(2026, 9),
      );
      expect((scope.child as LikesScreen).initialView, MostLikedView.players);
      expect(ref.read(mostLikedDayProvider), DateTime(2026, 8, 1));
      opened.clear();
      expect(await open('/app/likes/week'), isTrue);
      final currentScope = opened.single as ProviderScope;
      final current = ProviderContainer(overrides: currentScope.overrides);
      addTearDown(current.dispose);
      expect(current.read(mostLikedDayProvider), isNull);
      expect(current.read(mostLikedPeriodProvider), MostLikedPeriod.week);
    },
  );

  testWidgets('search and profile destinations open their current pages', (
    tester,
  ) async {
    await host(tester);
    for (final entry in {
      '/app/search': SearchTabScreen,
      '/app/search/openings': SearchOpeningsPage,
      '/app/search/smart-events': SearchSmartEventsPage,
      '/app/learn': LearnScreen,
      '/app/profile/account': MyProfileScreen,
      '/app/board': ProviderScope,
    }.entries) {
      expect(await open(entry.key), isTrue);
      expect(opened.last.runtimeType, entry.value, reason: entry.key);
    }
    expect(ref.read(searchOpenedProvider), isTrue);
  });

  testWidgets('tab links select the section rather than the default', (
    tester,
  ) async {
    await host(tester);
    expect(await open('/app/collections?tab=authors'), isTrue);
    expect(
      (opened.last as CollectionsScreen).initialTab,
      CollectionsTab.authors,
    );
    expect(await open('/app/my-prep?tab=profiles'), isTrue);
    expect(
      (opened.last as MyPrepHomeScreen).initialTab,
      MyPrepHomeScreen.profilesTab,
    );
    expect((opened.last as MyPrepHomeScreen).isMyGames, isFalse);
    expect(await open('/app/my-prep?tab=players'), isTrue);
    expect(
      (opened.last as MyPrepHomeScreen).initialTab,
      MyPrepHomeScreen.playersTab,
    );
    expect(await open('/app/my-prep?tab=games'), isTrue);
    expect((opened.last as MyPrepHomeScreen).isMyGames, isTrue);
    expect(await open('/app/versus/countries'), isTrue);
    expect((opened.last as ProviderScope).child, isA<VersusScreen>());
    expect(await open('/app/likes/about'), isTrue);
    expect(
      ((opened.last as ProviderScope).child as LikesScreen).showAbout,
      isTrue,
    );
    expect(await open('/app/likes/players'), isTrue);
    expect(
      ((opened.last as ProviderScope).child as LikesScreen).initialView,
      MostLikedView.players,
    );
    expect(await open('/app/countrymen/rankings'), isTrue);
    expect(opened.last, isA<CountrymenTabScreen>());
    await tester.pump();
    expect(await open('/app/countrymen/rankings?country=ZZZ'), isFalse);
    for (final preset in [
      'super-gm',
      'gm',
      'im',
      'fm',
      'cm',
      'rapid',
      'blitz',
      'classical',
    ]) {
      expect(
        await open('/app/smart-events/$preset?tab=events'),
        isTrue,
        reason: preset,
      );
      final page = opened.last as SmartEventScreen;
      expect(page.initialTab, 2);
      expect(page.request.tierLabel.toLowerCase().replaceAll(' ', '-'), preset);
    }
  });

  testWidgets('an unavailable Botvinnik tab leaves the dock untouched', (
    tester,
  ) async {
    await host(
      tester,
      extra: [
        botvinnikEnabledProvider.overrideWith(() => _ChatPreference(false)),
      ],
    );
    expect(await open('/app/botvinnik'), isFalse);
    expect(ref.read(selectedBottomNavBarItemProvider), BottomNavBarItem.forYou);
    expect(opened, isEmpty);
  });

  testWidgets('opens the exact catalog author and requested tab', (
    tester,
  ) async {
    const id = 'credit:12345678901234567890123456789012';
    const key = (id: id, name: '', collectionSlug: null);
    final ready = Completer<CollectionAuthor?>();
    await host(
      tester,
      extra: [
        collectionAuthorProfileProvider(
          key,
        ).overrideWith((ref) => ready.future),
      ],
    );
    final opening = open('/app/collection-authors/$id?tab=about');
    await tester.pump();
    ready.complete(const CollectionAuthor(id: id, name: 'Test author'));
    expect(await opening, isTrue);
    final author = opened.single as CollectionAuthorScreen;
    expect(author.author.id, id);
    expect(author.initialTab, 0);
  });

  testWidgets('notification settings opens Settings at Notifications', (
    tester,
  ) async {
    await host(tester);
    expect(await open('/app/settings/notifications'), isTrue);
    expect(
      opened.single,
      isA<SettingsPage>().having(
        (page) => page.initiallyExpanded,
        'open section',
        SettingsSection.notifications,
      ),
    );
    expect(routeNames, ['/app/settings/notifications']);
  });

  testWidgets('player games opens the selected player on Games', (
    tester,
  ) async {
    await host(tester);
    expect(
      await open('/app/players/1503014/games?name=Magnus+Carlsen'),
      isTrue,
    );
    final profile = opened.single as PlayerProfileScreen;
    expect(profile.fideId, 1503014);
    expect(profile.playerName, 'Magnus Carlsen');
    expect(profile.initialTab, PlayerProfileTab.games);
  });

  testWidgets('favorites players lands in the rankings page', (tester) async {
    await host(tester);
    expect(await open('/app/favorites/players'), isTrue);
    expect(
      (opened.single as FavoritesTabScreen).initialMode,
      FavoritesScreenMode.players,
    );
  });

  testWidgets('database event remains an exact filter', (tester) async {
    await host(tester);
    expect(await open('/app/library/database?event=Tata+Steel+2026'), isTrue);
    expect(
      (opened.single as TwicContentsScreen).initialEvent,
      'Tata Steel 2026',
    );
  });

  testWidgets('opening line seeds an isolated explorer with its full moves', (
    tester,
  ) async {
    await host(tester);
    expect(await open('/app/explorer?moves=e4+c5+Nf3'), isTrue);
    final scope = opened.single as ProviderScope;
    final explorer = scope.child as GamebaseExplorerScreen;
    expect(explorer.initialMoves, ['e2e4', 'c7c5', 'g1f3']);
    expect(
      explorer.initialFen,
      parseAppDestination('/app/explorer?moves=e4+c5+Nf3')!.line!.fen,
    );
  });

  for (final entry in {
    '/app/reports': 'game_reports',
    '/app/players/1503014/openings': 'opening_tree',
  }.entries) {
    testWidgets('dismissed ${entry.value} paywall consumes its route', (
      tester,
    ) async {
      await host(tester);
      entitled = false;
      expect(await open(entry.key), isTrue);
      expect(requestedFeatures, [entry.value]);
      expect(opened, isEmpty);
      expect(legacyLinks, isEmpty);
      expect(inboxIds, isEmpty);
    });
  }

  testWidgets('exact inbox message delegates its immutable identity', (
    tester,
  ) async {
    await host(tester);
    expect(await open('/app/inbox/immutable-message-id'), isTrue);
    expect(inboxIds, ['immutable-message-id']);
    expect(opened, isEmpty);
    expect(legacyLinks, isEmpty);
  });

  testWidgets('exact inbox route fails when its opener is unavailable', (
    tester,
  ) async {
    await host(tester);
    final result = await openAppDestination(
      context,
      ref,
      parseAppDestination('/app/inbox/message')!,
      openLegacyLink: (_) async => true,
    );
    expect(result, isFalse);
    expect(opened, isEmpty);
  });

  testWidgets('event scorecard delegates the full nested content route', (
    tester,
  ) async {
    await host(tester);
    expect(
      await open('/app/broadcast/olympiad/event-id/team/United%20States'),
      isTrue,
    );
    expect(legacyLinks, [
      'https://chessever.com/broadcast/olympiad/event-id/team/United%20States',
    ]);
    expect(opened, isEmpty);
  });

  testWidgets('content resolution failure remains available to the caller', (
    tester,
  ) async {
    await host(tester);
    final result = await openAppDestination(
      context,
      ref,
      parseAppDestination('/app/books/token')!,
      openLegacyLink: (_) async => false,
    );
    expect(result, isFalse);
  });

  testWidgets('a newer destination supersedes a pending Premium response', (
    tester,
  ) async {
    await host(tester);
    final access = Completer<bool>();
    ProviderScope.containerOf(context).updateOverrides([
      appDestinationPageNavigationProvider.overrideWithValue((_, page, name) {
        opened.add(page);
        routeNames.add(name);
      }),
      appDestinationAccessRequestProvider.overrideWithValue(
        (_, _) => access.future,
      ),
    ]);
    var current = true;
    final pending = openAppDestination(
      context,
      ref,
      parseAppDestination('/app/reports')!,
      openLegacyLink: (_) async => true,
      isCurrent: () => current,
    );
    current = false;
    expect(await open('/app/settings/notifications'), isTrue);
    access.complete(true);
    expect(await pending, isTrue);
    expect(routeNames, ['/app/settings/notifications']);
    expect(
      opened.single,
      isA<SettingsPage>().having(
        (page) => page.initiallyExpanded,
        'open section',
        SettingsSection.notifications,
      ),
    );
  });

  testWidgets(
    'a superseded request does not start another paywall or resolver',
    (tester) async {
      await host(tester);
      expect(
        await openAppDestination(
          context,
          ref,
          parseAppDestination('/app/reports')!,
          openLegacyLink: (_) async => throw StateError('Must not resolve'),
          isCurrent: () => false,
        ),
        isTrue,
      );
      expect(requestedFeatures, isEmpty);
      expect(opened, isEmpty);
    },
  );

  for (final entry in {
    // Events is back on the dock (2026-11-23): /app/events used to push a
    // second, back-chevroned Events page over Home.
    '/app/events': BottomNavBarItem.tournaments,
    // Feed is always on the dock: /app/feed used to push a second FeedScreen
    // over the shell that already holds one.
    '/app/feed': BottomNavBarItem.feed,
    '/app/profile': BottomNavBarItem.profile,
    '/app/botvinnik': BottomNavBarItem.botvinnik,
    '/app/events/upcoming': BottomNavBarItem.tournaments,
  }.entries) {
    testWidgets(
      '${entry.key} opens on its dock section, over Home, pushing nothing',
      (tester) async {
        late BuildContext homeContext;
        late WidgetRef homeRef;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              botvinnikEnabledProvider.overrideWith(
                () => _ChatPreference(true),
              ),
              appDestinationPageNavigationProvider.overrideWithValue((
                _,
                page,
                name,
              ) {
                opened.add(page);
                routeNames.add(name);
              }),
            ],
            child: MaterialApp(
              onGenerateRoute: (settings) => MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const Text('another page'),
              ),
              // Home, as the app names its route.
              onGenerateInitialRoutes: (_) => [
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: '/home_screen'),
                  builder: (_) => Consumer(
                    builder: (ctx, widgetRef, _) {
                      homeContext = ctx;
                      homeRef = widgetRef;
                      return const Text('home');
                    },
                  ),
                ),
              ],
            ),
          ),
        );
        final container = ProviderScope.containerOf(homeContext);
        final section = container.listen(
          selectedBottomNavBarItemProvider,
          (_, _) {},
        );
        addTearDown(section.close);
        expect(section.read(), BottomNavBarItem.forYou);
        final reveal = container.read(homeChromeRevealRequestProvider);

        expect(
          await openAppDestination(
            homeContext,
            homeRef,
            parseAppDestination(entry.key)!,
            openLegacyLink: (_) async => throw StateError('Must not resolve'),
          ),
          isTrue,
        );
        await tester.pump();
        await tester.pump();
        expect(section.read(), entry.value);
        if (entry.key == '/app/events/upcoming') {
          expect(
            container.read(selectedGroupCategoryProvider),
            GroupEventCategory.upcoming,
          );
        }
        expect(opened, isEmpty);
        // Nothing pushed over Home by the navigator either: no second copy
        // of a section the dock holds.
        expect(find.byType(EventsDirectoryScreen), findsNothing);
        expect(find.text('home'), findsOneWidget);
        expect(
          container.read(homeChromeRevealRequestProvider),
          reveal + 1,
          reason: 'Home shows its dock even when the section was already open',
        );
      },
    );
  }

  testWidgets('/app/collections pushes the Collections page, the dock '
      'section unchanged', (tester) async {
    await host(tester);
    final container = ProviderScope.containerOf(context);
    final section = container.listen(
      selectedBottomNavBarItemProvider,
      (_, _) {},
    );
    addTearDown(section.close);
    expect(
      await openAppDestination(
        context,
        ref,
        parseAppDestination('/app/collections')!,
        openLegacyLink: (_) async => throw StateError('Must not resolve'),
      ),
      isTrue,
    );
    expect(opened, hasLength(1));
    expect(opened.single, isA<CollectionsScreen>());
    expect(routeNames, ['/app/collections']);
    expect(section.read(), BottomNavBarItem.forYou);
  });

  // Shared collection links, collection pushes and the catalog open a
  // Premium collection for every reader and gate when a game opens; the
  // configured route used to paywall the page itself.
  testWidgets('Premium locked collection opens its page with no paywall', (
    tester,
  ) async {
    final repo = _OneCollection(
      const Collection(
        id: 'book-1',
        slug: 'my-60-memorable-games',
        kind: CollectionKind.book,
        title: 'My 60 Memorable Games',
        access: CollectionAccess.premium,
        contentLocked: true,
      ),
    );
    await host(
      tester,
      extra: [collectionsRepositoryProvider.overrideWithValue(repo)],
    );
    entitled = false;
    expect(await open('/app/collections/my-60-memorable-games'), isTrue);
    expect(requestedFeatures, isEmpty);
    expect(
      (opened.single as CollectionScreen).collection.slug,
      'my-60-memorable-games',
    );
    expect(repo.fetches, ['my-60-memorable-games']);
    expect(
      await open('/app/collections/my-60-memorable-games?tab=players'),
      isTrue,
    );
    expect((opened.last as CollectionScreen).initialTab, 2);
  });
}

class _OneCollection extends CollectionsRepository {
  _OneCollection(this.collection)
    : super(GamebaseRepository(Dio(), apiKey: 'test'));

  final Collection collection;
  final fetches = <String>[];

  @override
  Future<Collection> fetchCollection(String slug) async {
    fetches.add(slug);
    return collection;
  }
}
