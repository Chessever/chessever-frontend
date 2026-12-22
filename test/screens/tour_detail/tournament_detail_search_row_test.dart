import 'package:chessever2/chat/botvinnik_provider.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/live_game_ids_provider.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_flattened_layout.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_list_presentation_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/tournament_detail_screen.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';


/// The event screen's search (Trello #1420, 2026-11-18 navigation overhaul):
/// no search row on top any more. Games and Standings float a search button
/// in the thumb's reach; it opens the tab under a full-page search, the field
/// in the header's place, on the shared search mode (`SearchModeHost`): the
/// tab under it is the tab itself, kept on screen through the search.

const _about = AboutTourModel(
  id: 'tour-1',
  slug: 'test-open',
  name: 'Test Open',
  description: '',
  imageUrl: '',
  players: [],
  timeControl: '90+30',
  date: '1 Jan 2026',
  location: '',
  websiteUrl: '',
  standingsUrl: '',
  tourUrl: '',
  groupBroadcastId: 'gb-1',
);

TourDetailViewModel _viewModel() => TourDetailViewModel(
  aboutTourModel: _about,
  liveTourIds: const [],
  tours: [
    TourModel(
      tour: Tour.virtual(
        id: 'tour-1',
        name: 'Test Open',
        slug: 'test-open',
        dates: [DateTime.utc(2026, 1, 1), DateTime.utc(2026, 1, 9)],
        players: const [],
      ),
      roundStatus: RoundStatus.ongoing,
    ),
  ],
);

List<Override> _overrides(
  TournamentDetailScreenMode mode, {
  Override? gamesScreen,
  Override? anyLive,
}) => [
  selectedBroadcastModelProvider.overrideWith(
    (ref) => GroupBroadcast(
      id: 'gb-1',
      createdAt: DateTime(2026),
      name: 'Test Open',
      search: const [],
    ),
  ),
  tourDetailScreenProviderOverride(_viewModel()),
  selectedTourModeProvider.overrideWith((ref) => mode),
  liveTourIdProvider.overrideWith(
    (ref) => Stream<List<String>>.value(const <String>[]),
  ),
  shouldStreamProvider.overrideWith((ref) => false),
  gamesAppBarTourIdProvider.overrideWith((ref) => null),
  botvinnikEnabledProvider.overrideWith(_DisabledChat.new),
  gamesListViewModeProvider.overrideWithValue(GamesListViewMode.gamesCard),
  engineSettingsProviderNew.overrideWith(_TestEngineSettings.new),
  eventNoSpoilersProvider.overrideWith(
    (ref, tourId) => _TestSpoilers(ref: ref, tourId: tourId),
  ),
  knockoutTournamentStateProvider.overrideWith(
    (ref, tourId) => const KnockoutTournamentState.empty(),
  ),
  gamesScreen ??
      gamesTourScreenProvider.overrideWith(
        (ref) => GamesTourScreenProvider.loading(ref: ref),
      ),
  ?anyLive,
];

Future<void> _pumpScreen(
  WidgetTester tester, {
  required TournamentDetailScreenMode mode,
  Size size = const Size(393, 852),
  double textScale = 1,
  List<Override>? overrides,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides ?? _overrides(mode),
      child: MaterialApp(
        theme: AppTheme.darkTheme,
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
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// Runs the search's morph (one spring, about a third of a second) to rest,
/// a frame at a time.
Future<void> _frames(WidgetTester tester, [int count = 40]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // A long category name scrolls as a marquee whose pause timer outlives the
  // tree; let it run out.
  await tester.pump(const Duration(seconds: 3));
}

const _storageChannels = [
  MethodChannel('com.tekartik.sqflite'),
  MethodChannel('plugins.flutter.io/path_provider'),
];

/// The event page as named routes over a root page, for tests of what happens
/// to it when the app navigates.
Widget eventPageHost({
  required GlobalKey<NavigatorState> navigatorKey,
  required void Function(WidgetRef ref) onRef,
}) => ProviderScope(
  overrides: [
    for (final (index, o) in _overrides(TournamentDetailScreenMode.games).indexed)
      // The tab stays the real provider.
      if (index != 2) o,
  ],
  child: Consumer(
    builder: (context, ref, _) {
      onRef(ref);
      return MaterialApp(
        navigatorKey: navigatorKey,
        theme: AppTheme.darkTheme,
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (context) {
            ResponsiveHelper.init(context);
            return settings.name == '/tournament_detail_screen'
                ? const TournamentDetailScreen()
                : Scaffold(body: Text('${settings.name}'));
          },
        ),
      );
    },
  ),
);

/// Answers the local database's platform calls with a failure at once.
void mockStorage() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final channel in _storageChannels) {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'unavailable'),
    );
  }
}

void main() {
  // The tabs open the local database on their way in. Answer its platform
  // calls with a failure at once, so stores fall back to empty inside the
  // test clock instead of waiting on a plugin that is not there.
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

  final searchFab = find.byKey(const ValueKey('event_search_fab'));

  final searchHeader = find.byType(SearchModeHeader);
  

  

  

  

  

  

  group('closing the Games search', () {
    final anyLive = StateProvider<bool>((ref) => true);
    
    
    

    

    

    

    

    
  });

  group('a search with no hits', () {
    

    
  });

  group('the Games list through a search', () {
    // The list itself: every game is the board list the Games tab paints,
    // forty round sections (folded, so no card needs a live feed), and the
    // event's own grouped games say which boards are in play.
    final grouped = StateProvider<GroupedGamesData>(
      (ref) => _grouped(live: const ['live-1', 'live-2']),
    );
    
    

    const everyGameKey = ValueKey('games_list_gamesCard_search_false');
    
    
    

    ScrollablePositionedList listIn(WidgetTester tester, Key key) =>
        tester.widget<ScrollablePositionedList>(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(ScrollablePositionedList),
          ),
        );
    

    /// Scrolls the list well down, then back up a little so the header and
    /// the floating buttons (which scroll away with it) are in reach.
    

    /// Scrolls the list to its very end.
    

    

    

    

    

    

    

    

    
  });

  

  

  

  

  

  for (final size in const [Size(393, 852), Size(820, 1180)]) {
    testWidgets('the event page and its search open at ${size.width} wide', (
      tester,
    ) async {
      await _pumpScreen(
        tester,
        mode: TournamentDetailScreenMode.games,
        size: size,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(searchFab);
      await tester.pump();
      await _frames(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(searchHeader).right, lessThanOrEqualTo(size.width));
      await _unmount(tester);
    });
  }
}

/// The Games screen model with Live first on, recording what the screen asks
/// of it. [clearSearch] only records: the list of every game it rebuilds
/// arrives later, through [land].
class _SearchedGames extends GamesTourScreenProvider {
  _SearchedGames({required super.ref}) : super.loading() {
    land(search: false);
  }

  final calls = <String>[];

  void land({
    required bool search,
    GameDisplayMode mode = GameDisplayMode.hideFinishedGames,
  }) => state = AsyncValue.data(
    GamesScreenModel(
      gamesTourModels: const [],
      pinnedGamedIs: const [],
      isSearchMode: search,
      searchQuery: search ? 'carl' : null,
      gameDisplayMode: mode,
    ),
  );

  @override
  void clearSearch() => calls.add('clearSearch');

  @override
  Future<void> showAllGames() async {
    calls.add('showAllGames');
    land(search: false, mode: GameDisplayMode.all);
  }

  @override
  Future<void> hideFinishedGames() async => calls.add('hideFinishedGames');

  @override
  Future<void> searchGamesEnhanced(String query) async =>
      calls.add('search:$query');
}

/// Every game, as the Games tab lists them, recording what the screen asks
/// of it. A search only starts (the hits land through [land]), as a slow
/// query does; closing puts every game back at once, as the real list does.
class _ListedGames extends GamesTourScreenProvider {
  _ListedGames({required super.ref, required GameDisplayMode mode})
    : super.loading() {
    state = AsyncValue.data(_everyGame(mode));
  }

  static GamesScreenModel _everyGame(GameDisplayMode mode) => GamesScreenModel(
    gamesTourModels: [
      _listedGame('live-1', live: true),
      _listedGame('live-2', live: true),
      _listedGame('done-1', live: false),
    ],
    pinnedGamedIs: const [],
    gameDisplayMode: mode,
  );

  final calls = <String>[];

  GameDisplayMode get _mode =>
      state.valueOrNull?.gameDisplayMode ?? GameDisplayMode.all;

  void _pending(bool value) =>
      ref.read(gamesTourSearchPendingProvider.notifier).state = value;

  /// The hits for [query] land.
  void land(String query) {
    _pending(false);
    state = AsyncValue.data(
      GamesScreenModel(
        gamesTourModels: [_listedGame('live-1', live: true)],
        pinnedGamedIs: const [],
        isSearchMode: true,
        searchQuery: query,
        gameDisplayMode: _mode,
      ),
    );
  }

  @override
  void clearSearch() {
    calls.add('clearSearch');
    _pending(false);
    if (state.valueOrNull?.isSearchMode ?? false) {
      state = AsyncValue.data(_everyGame(_mode));
    }
  }

  @override
  Future<void> searchGamesEnhanced(String query) async {
    calls.add('search:$query');
    _pending(true);
  }

  @override
  Future<void> showAllGames() async {
    calls.add('showAllGames');
    state = AsyncValue.data(_everyGame(GameDisplayMode.all));
  }

  @override
  Future<void> hideFinishedGames() async {
    calls.add('hideFinishedGames');
    state = AsyncValue.data(_everyGame(GameDisplayMode.hideFinishedGames));
  }
}

GamesTourModel _listedGame(String id, {required bool live}) {
  PlayerCard player(String name) => PlayerCard(
    name: name,
    federation: 'NOR',
    title: 'GM',
    rating: 2750,
    countryCode: 'NOR',
    team: null,
  );
  return GamesTourModel(
    gameId: id,
    whitePlayer: player('$id white'),
    blackPlayer: player('$id black'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: live ? GameStatus.ongoing : GameStatus.whiteWins,
    roundId: 'round-1',
    tourId: 'tour-1',
    lastMoveTime: DateTime.now().toUtc(),
  );
}

/// The event's games by round, [live] in play. The first live board is
/// listed in two sections, as a board can be, and counts once.
GroupedGamesData _grouped({required List<String> live}) {
  final games = [
    for (final id in live) _listedGame(id, live: true),
    _listedGame('done-1', live: false),
  ];
  return GroupedGamesData(
    filteredRounds: const [],
    gamesByRound: {
      'round-1': games,
      if (live.isNotEmpty) 'round-2': [games.first],
    },
    isKnockoutTournament: false,
    isMultiStageKnockout: false,
    isLoading: false,
    rounds: const [],
    allGames: games,
    providerGameCount: games.length,
    liveScopes: [
      EventLiveGamesScope(const ['tour-1']),
    ],
  );
}

/// An event with no games at all: what a search with no hits is shown over.
GroupedGamesData _noGames() => GroupedGamesData(
  filteredRounds: const [],
  gamesByRound: const {},
  isKnockoutTournament: false,
  isMultiStageKnockout: false,
  isLoading: false,
  rounds: const [],
  allGames: const [],
  providerGameCount: 0,
);

/// The board list as painted: [count] round sections, folded.
GamesTourListPresentation _roundSections(int count) {
  final rounds = [
    for (var i = 1; i <= count; i++)
      GamesAppBarModel(
        id: 'round-$i',
        name: 'Round $i',
        startsAt: null,
        roundStatus: RoundStatus.completed,
      ),
  ];
  return GamesTourListPresentation(
    displayRounds: rounds,
    gamesByRound: const {},
    layout: GamesTourFlattenedLayout(
      entries: [
        for (final round in rounds)
          GamesTourRoundHeaderEntry(round: round, roundGames: const []),
      ],
      orderedGames: const [],
      matchGroupsByRound: const {},
      roundHeaderIndices: {
        for (var i = 0; i < rounds.length; i++) rounds[i].id: i,
      },
      gameItemIndices: const {},
    ),
  );
}

class _DisabledChat extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => false;
}

class _TestEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineAnalysis: false, showEngineGauge: false);
}

class _TestSpoilers extends EventNoSpoilersController {
  _TestSpoilers({required super.ref, required super.tourId});

  @override
  Future<void> load() async {
    state = const EventNoSpoilersState(isLoading: false);
  }
}
