import 'package:chessever2/chat/botvinnik_provider.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/event_mute_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/live_game_ids_provider.dart';
import 'package:chessever2/providers/notification_permission_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_before_start_view.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_star_reminder.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_before_start_provider.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_flattened_layout.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/category_dropdown.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_app_bar_widget.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/tournament_detail_screen.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/event_time_control.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/quick_list_toggles.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/fake_live_game_ids.dart';
import '../../support/world_rapid_blitz_2026.dart';

const _eventId = 'fide_world_rapid_blitz_championships_2026';

/// The event's first round, this long from now.
Duration _startsIn(Duration left) => DateTime.now()
    .toUtc()
    .add(left)
    .difference(DateTime.utc(2026, 12, 26, 11, 5));

/// Until 10:00 local time five days from now: whatever the hour the tests run
/// at, a day's rounds stay on their day.
Duration _untilMorning() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + 5, 10).difference(now);
}

class _Stars extends FavoriteEventsNotifier {
  _Stars(this.seed);

  final List<FavoriteEvent> seed;

  @override
  Future<List<FavoriteEvent>> build() async => seed;

  @override
  Future<void> addFavorite({
    required String eventId,
    required String eventName,
    String? timeControl,
    int? maxAvgElo,
    String? dates,
    Map<String, dynamic>? extraMetadata,
  }) async => state = AsyncData([_star(extraMetadata ?? const {})]);

  @override
  Future<void> removeFavorite(String eventId, {String? eventName}) async =>
      state = const AsyncData([]);

  @override
  Future<void> updateMetadata(
    String eventId,
    Map<String, dynamic> patch,
  ) async => state = AsyncData([
    for (final star in state.requireValue) _star({...star.metadata, ...patch}),
  ]);
}

FavoriteEvent _star([Map<String, dynamic> metadata = const {}]) =>
    FavoriteEvent(
      id: 'star',
      userId: 'user',
      eventId: _eventId,
      eventName: kWorldRapidBlitzName,
      metadata: metadata,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

class _Prefs extends NotificationPreferencesNotifier {
  _Prefs(this.seed);

  final NotificationPreferences seed;

  @override
  Future<NotificationPreferences> build() async => seed;

  @override
  Future<void> setSeBlitz(bool value) async =>
      state = AsyncData(state.requireValue.copyWith(seBlitz: value));

  @override
  Future<void> setFavoriteEventAlerts(bool value) async => state = AsyncData(
    state.requireValue.copyWith(favoriteEventAlerts: value),
  );
}

class _Permission extends StateNotifier<AsyncValue<bool>>
    implements NotificationPermissionNotifier {
  _Permission(bool granted) : super(AsyncData(granted));

  int asked = 0;

  @override
  Future<void> handleMasterToggle() async {
    asked++;
    state = const AsyncData(true);
  }

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Mute extends EventMuteNotifier {
  _Mute(this.muted);

  final bool muted;

  @override
  Future<bool> build(String arg) async => muted;

  @override
  Future<void> toggleMute() async => state = AsyncData(!state.requireValue);
}

class _Games extends GamesTourScreenProvider {
  _Games({required super.ref, required List<GamesTourModel> games})
    : super.loading() {
    state = AsyncData(
      GamesScreenModel(gamesTourModels: games, pinnedGamedIs: const []),
    );
  }

  _Games.pending({required super.ref}) : super.loading();

  void settle(List<GamesTourModel> games) => state = AsyncData(
    GamesScreenModel(gamesTourModels: games, pinnedGamedIs: const []),
  );
}

class _NoChat extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => false;
}

class _Engine extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

class _Spoilers extends EventNoSpoilersController {
  _Spoilers({required super.ref, required super.tourId});

  @override
  Future<void> load() async =>
      state = const EventNoSpoilersState(isLoading: false);
}

GamesTourModel _game() {
  PlayerCard player(String name) => PlayerCard(
    name: name,
    federation: 'NOR',
    title: 'GM',
    rating: 2750,
    countryCode: 'NOR',
    team: null,
  );
  return GamesTourModel(
    gameId: 'game',
    whitePlayer: player('White'),
    blackPlayer: player('Black'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.ongoing,
    roundId: 'rapid-open-1-30 Round 1',
    tourId: 'rapid-open-1-30',
    lastMoveTime: DateTime.now().toUtc(),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  Duration? left,
  String selected = 'rapid-open-1-30',
  List<FavoriteEvent> stars = const [],
  bool permission = true,
  bool muted = false,
  NotificationPreferences preferences = NotificationPreferences.defaults,
  List<GamesTourModel> games = const [],
  Size size = const Size(393, 852),
  double textScale = 1,
  bool light = false,
  _Permission? permissionNotifier,
  bool gamesLoading = false,
  bool pairingsLoading = false,
  Duration roundsShift = Duration.zero,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
  tester.view.viewPadding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
  addTearDown(tester.view.reset);
  final shift = _startsIn(left ?? _untilMorning());
  final categories = worldRapidBlitzCategories(shift: shift);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        selectedBroadcastModelProvider.overrideWith(
          (ref) => GroupBroadcast(
            id: _eventId,
            createdAt: DateTime(2026),
            name: kWorldRapidBlitzName,
            search: const [],
          ),
        ),
        tourDetailScreenProviderOverride(
          TourDetailViewModel(
            aboutTourModel: AboutTourModel.fromTour(
              categories.firstWhere((model) => model.tour.id == selected).tour,
            ),
            liveTourIds: const [],
            tours: categories,
          ),
        ),
        combinedRoundsProvider.overrideWith(
          (ref, ids) async => worldRapidBlitzRounds(shift: shift + roundsShift),
        ),
        selectedTourModeProvider.overrideWith(
          (ref) => TournamentDetailScreenMode.games,
        ),
        liveTourIdProvider.overrideWith((ref) => Stream.value(const [])),
        shouldStreamProvider.overrideWith((ref) => false),
        gamesAppBarTourIdProvider.overrideWith((ref) => null),
        botvinnikEnabledProvider.overrideWith(_NoChat.new),
        gamesListViewModeProvider.overrideWithValue(
          GamesListViewMode.gamesCard,
        ),
        engineSettingsProviderNew.overrideWith(_Engine.new),
        eventNoSpoilersProvider.overrideWith(
          (ref, tourId) => _Spoilers(ref: ref, tourId: tourId),
        ),
        knockoutTournamentStateProvider.overrideWith(
          (ref, tourId) => const KnockoutTournamentState.empty(),
        ),
        gamesTourScreenProvider.overrideWith(
          (ref) => gamesLoading
              ? _Games.pending(ref: ref)
              : _Games(ref: ref, games: games),
        ),
        gamesTourGroupedProvider.overrideWithValue(
          GroupedGamesData(
            filteredRounds: const [],
            gamesByRound: {if (games.isNotEmpty) games.first.roundId: games},
            isKnockoutTournament: false,
            isMultiStageKnockout: false,
            isLoading: false,
            isFetchingPairings: pairingsLoading,
            rounds: const [],
            allGames: games,
            providerGameCount: games.length,
            liveScopes: const [],
          ),
        ),
        eventLiveGameIdsProvider.overrideWith(
          (ref, scope) => FakeLiveGameIds(const <String>{}),
        ),
        favoriteEventsProvider.overrideWith(() => _Stars(stars)),
        notificationPreferencesProvider.overrideWith(() => _Prefs(preferences)),
        notificationPermissionProvider.overrideWith(
          (ref) => permissionNotifier ?? _Permission(permission),
        ),
        eventMuteProvider.overrideWith(() => _Mute(muted)),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return const TournamentDetailScreen();
          },
        ),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _unmount(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  // A long category name scrolls as a marquee whose pause timer outlives the
  // tree; let it run out.
  await tester.pump(const Duration(seconds: 3));
}

const _storageChannels = [
  MethodChannel('com.tekartik.sqflite'),
  MethodChannel('plugins.flutter.io/path_provider'),
];

void main() {
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in _storageChannels) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'unavailable'),
      );
    }
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in _storageChannels) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  final view = find.byType(EventBeforeStartView);
  final header = find.byType(GamesAppBarWidget);
  final eventName = find.descendant(
    of: header,
    matching: find.text(kWorldRapidBlitzName),
  );

  testWidgets('names the event once, counts down and lists the days', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('No games going on'), findsNothing);
    expect(eventName, findsOneWidget);
    expect(
      find.descendant(of: view, matching: find.text(kWorldRapidBlitzName)),
      findsNothing,
    );
    // Nothing to search and no boards to switch the view of.
    expect(find.byKey(const ValueKey('event_search_fab')), findsNothing);
    expect(find.byType(BoardViewToggleButton), findsNothing);

    expect(find.text('Round 1 starts'), findsOneWidget);
    expect(find.textContaining('Istanbul, Türkiye'), findsOneWidget);
    expect(find.text('Rapid'), findsNWidgets(3));
    expect(find.text('Blitz'), findsNWidgets(2));
    expect(find.text('Rounds 1–5'), findsOneWidget);
    expect(find.text('Rounds 14–19, finals'), findsOneWidget);
    // Pairings are days away.
    expect(find.text('Round 1 pairings'), findsNothing);
    await _unmount(tester);
  });

  testWidgets('reads the time left aloud without its seconds', (tester) async {
    await _pump(
      tester,
      left: const Duration(days: 4, hours: 7, minutes: 30, seconds: 30),
    );
    expect(
      find.bySemanticsLabel('Starts in 4 days 7 hours 30 minutes'),
      findsOneWidget,
    );
    await _unmount(tester);
  });

  testWidgets('switches to the other group and opens a day', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Women'));
    await _settle(tester);
    expect(find.text('Rounds 1–4'), findsOneWidget);
    expect(find.text('Rounds 1–5'), findsNothing);

    expect(find.text('Round 4'), findsNothing);
    await tester.tap(find.text('Rounds 1–4'));
    await _settle(tester);
    expect(find.text('Round 4'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('starts on the group of the selected category', (tester) async {
    await _pump(tester, selected: 'rapid-women');
    expect(find.text('Rounds 1–4'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('the header still opens the groups, each with its own name', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.byType(CategoryDropdown));
    await _settle(tester);
    expect(find.text('Rapid | Women'), findsOneWidget);
    expect(find.text('Blitz | Stage 1 | Women'), findsOneWidget);
    expect(find.text('Women'), findsOneWidget); // The schedule's switch.
    await _unmount(tester);
  });

  testWidgets('says where the pairings will be on the last day', (
    tester,
  ) async {
    await _pump(
      tester,
      left: const Duration(hours: 1, minutes: 55, seconds: 12),
      stars: [_star()],
    );
    expect(find.text('Round 1 pairings'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('waits for the first pairings once play was due', (tester) async {
    await _pump(tester, left: const Duration(minutes: -5));
    expect(find.text('Starting now'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('gives way to the games, and the header to the group', (
    tester,
  ) async {
    await _pump(tester, games: [_game()]);
    expect(view, findsNothing);
    expect(eventName, findsNothing);
    expect(
      find.descendant(
        of: header,
        matching: find.text('Rapid | Open | Boards 1-30'),
      ),
      findsWidgets,
    );
    expect(find.byKey(const ValueKey('event_search_fab')), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('keeps the usual header until the games are known', (
    tester,
  ) async {
    await _pump(tester, gamesLoading: true);
    expect(eventName, findsNothing);
    expect(find.byType(BoardViewToggleButton), findsOneWidget);
    expect(find.byKey(const ValueKey('event_search_fab')), findsOneWidget);

    final container = ProviderScope.containerOf(tester.element(header));
    (container.read(gamesTourScreenProvider.notifier) as _Games).settle([]);
    await _settle(tester);
    expect(view, findsOneWidget);
    expect(eventName, findsOneWidget);
    expect(find.byType(BoardViewToggleButton), findsNothing);
    await _unmount(tester);
  });

  testWidgets('keeps the usual header while Lichess is asked for pairings', (
    tester,
  ) async {
    await _pump(tester, pairingsLoading: true);
    expect(eventName, findsNothing);
    expect(find.byType(BoardViewToggleButton), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('counts to the event when its rounds were left in the past', (
    tester,
  ) async {
    await _pump(tester, roundsShift: const Duration(days: -20));
    expect(find.text('Play starts'), findsOneWidget);
    expect(find.text('Schedule'), findsNothing);
    expect(find.text('Starting now'), findsNothing);
    await _unmount(tester);
  });

  testWidgets('gives up an hour after the start, without a refresh', (
    tester,
  ) async {
    await _pump(tester, left: const Duration(seconds: 2) - kEventStartGrace);
    expect(find.text('Starting now'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2200)),
    );
    await tester.pump(const Duration(minutes: 1));
    await _settle(tester);
    expect(view, findsNothing);
    expect(find.text('No games going on'), findsOneWidget);
    expect(find.byKey(const ValueKey('event_search_fab')), findsOneWidget);
    await _unmount(tester);
  });

  group('in Combined', () {
    ProviderContainer container({
      required bool wholeEvent,
      CombinedRoundSections source = CombinedRoundSections.empty,
      GamesTourFlattenedLayout? layout,
    }) {
      final categories = worldRapidBlitzCategories();
      final result = ProviderContainer(
        overrides: [
          eventBeforeStartProvider.overrideWithValue(
            EventBeforeStart(
              categories: categories,
              selectedTourId: categories.first.tour.id,
              startsAt: DateTime(2026, 12, 26),
              wholeEvent: wholeEvent,
            ),
          ),
          combinedCategorySelectedProvider.overrideWithValue(true),
          combinedGamesPresentationProvider.overrideWithValue(
            CombinedGamesPresentation(
              source: source,
              gamesByRound: const {},
              layout: layout ?? GamesTourFlattenedLayout.empty,
            ),
          ),
        ],
      );
      addTearDown(result.dispose);
      result.listen(eventAwaitsGamesProvider, (_, _) {});
      return result;
    }

    test('the wait ends with the first game of any group', () {
      expect(
        container(wholeEvent: true).read(eventAwaitsGamesProvider),
        isTrue,
      );
      final round = GamesAppBarModel(
        id: 'round',
        name: 'Round 1',
        startsAt: DateTime(2026, 12, 26),
        roundStatus: RoundStatus.upcoming,
      );
      final layout = buildGamesTourFlattenedLayout(
        rounds: [round],
        gamesByRound: {
          'round': [_game()],
        },
        mode: GamesListViewMode.gamesCard,
        matchExpansionState: const {},
        roundExpansionState: const {},
        isKnockoutTournament: false,
        displayMode: GameDisplayMode.all,
      );
      expect(layout.itemCount, greaterThan(0));
      expect(
        container(
          wholeEvent: true,
          layout: layout,
        ).read(eventAwaitsGamesProvider),
        isFalse,
      );
    });

    test('a stage still to come does not hide the running ones', () {
      expect(
        container(wholeEvent: false).read(eventAwaitsGamesProvider),
        isFalse,
      );
    });

    test('nothing is said while the groups load', () {
      expect(
        container(
          wholeEvent: true,
          source: CombinedRoundSections.loading,
        ).read(eventAwaitsGamesProvider),
        isFalse,
      );
    });
  });

  testWidgets('one tap stars the event with its alerts, no dialog', (
    tester,
  ) async {
    await _pump(
      tester,
      preferences: NotificationPreferences.defaults.copyWith(seBlitz: true),
    );
    await tester.tap(find.text('Star and remind me'));
    await _settle(tester);
    expect(find.text('Get notifications for this event?'), findsNothing);
    expect(find.text('Starred. Alerts on'), findsOneWidget);
    expect(find.text('When each round starts'), findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(view));
    expect(
      container
          .read(favoriteEventsProvider)
          .requireValue
          .single
          .metadata[kFavoriteAlertChoiceKey],
      isTrue,
    );

    await tester.tap(find.text('Unstar'));
    await _settle(tester);
    expect(find.text('Star and remind me'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('says so when the phone blocks notifications', (tester) async {
    final permission = _Permission(false);
    await _pump(
      tester,
      stars: [_star()],
      permissionNotifier: permission,
      preferences: NotificationPreferences.defaults.copyWith(seBlitz: true),
    );
    expect(find.text('Notifications are off on this phone'), findsOneWidget);
    await tester.tap(find.text('Turn on'));
    await _settle(tester);
    expect(permission.asked, 1);
    expect(find.text('Starred. Alerts on'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('says that Blitz is off, and turns it on when asked', (
    tester,
  ) async {
    await _pump(tester, stars: [_star()]);
    expect(find.text('Starred. Alerts on'), findsOneWidget);
    expect(find.text('Blitz alerts are off'), findsOneWidget);
    await tester.tap(find.text('Turn on'));
    await _settle(tester);
    expect(find.text('When each round starts'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('brings back the alerts of a quiet, muted star', (tester) async {
    await _pump(
      tester,
      stars: [
        _star({kFavoriteAlertChoiceKey: false}),
      ],
      muted: true,
      preferences: NotificationPreferences.defaults.copyWith(
        seBlitz: true,
        favoriteEventAlerts: false,
      ),
    );
    expect(find.text('Alerts are off for this event'), findsOneWidget);
    await tester.tap(find.text('Turn on'));
    await _settle(tester);
    expect(find.text('When each round starts'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('reads on paper', (tester) async {
    await _pump(tester, light: true);
    expect(view, findsOneWidget);
    await _unmount(tester);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(320, 700), 2.0),
    (Size(393, 852), 1.4),
  ]) {
    testWidgets('fits ${size.width.toInt()} wide at text size $scale', (
      tester,
    ) async {
      await _pump(tester, size: size, textScale: scale, stars: [_star()]);
      expect(tester.takeException(), isNull);
      // The name is not cut by its chip.
      expect(
        tester.getSize(eventName).height,
        lessThan(tester.getSize(find.byType(CategoryDropdown)).height),
      );
      await tester.scrollUntilVisible(
        find.text('Times are shown in your time zone.'),
        200,
        scrollable: find
            .descendant(of: view, matching: find.byType(Scrollable))
            .first,
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  }

  test('unknown phone permission is not a refusal', () {
    final (:hold, :silent) = resolveStarAlerts(
      star: _star(),
      muted: false,
      permission: null,
      preferences: null,
      kinds: const {TimeControlBucket.blitz},
    );
    expect(hold, StarAlertsHold.none);
    expect(silent, isEmpty);
  });
}
