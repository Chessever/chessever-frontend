import 'package:chessever2/widgets/hub_context_art.dart';
import 'package:chessever2/widgets/hub_tile.dart';
import 'package:chessever2/widgets/app_button.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'dart:async';

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/liked_games/liked_games_provider.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever2/screens/library/providers/library_auth_provider.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/my_space_view.dart';
import 'package:chessever2/screens/my_space/my_repertoire_screen.dart';
import 'package:chessever2/screens/my_profile/my_profile_screen.dart'
    show MyProfileScreen, myProfileIdentityProvider;
import 'package:chessever2/screens/my_space/providers/space_auto_provider.dart';
import 'package:chessever2/screens/my_space/my_prep_screen.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart'
    show PrepSourceMark;
import 'package:chessever2/screens/my_prep/prep_space_shortcut.dart';
import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart'
    show PrepAnalysis;
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_space/actions/space_player_actions.dart'
    show spaceForgetUnfollowedPlayer;
import 'package:chessever2/screens/my_space/providers/space_home_layout_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_home_card_size_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_edit_mode_provider.dart';
import 'package:chessever2/screens/collections/collections_data.dart'
    show collectionsProvider;
import 'package:chessever2/screens/collections/collections_screen.dart'
    show CollectionCard;
import 'package:chessever2/screens/my_space/providers/space_hub_providers.dart';
import 'package:chessever2/screens/my_space/providers/space_game_card_provider.dart'
    show spaceGameCardProvider;
import 'package:chessever2/screens/my_space/providers/space_players_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/my_space/widgets/space_database.dart';
import 'package:chessever2/screens/my_space/widgets/space_avatar.dart';
import 'package:chessever2/screens/my_space/widgets/space_add_fab.dart';
import 'package:chessever2/screens/my_space/widgets/space_player_strip.dart'
    show SpacePlayerFace;
import 'package:chessever2/screens/my_space/widgets/space_section_header.dart';
import 'package:chessever2/screens/my_space/widgets/space_rail.dart';
import 'package:chessever2/screens/my_space/widgets/space_section_screen.dart';
import 'package:chessever2/screens/my_space/widgets/space_opening_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart'
    show PlayerProfileScreen;
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/providers/for_you_games_logic.dart'
    show ForYouEventGamesSnapshot;
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_game_cards.dart'
    show DiscoveryCardMeta;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/grid_game_card_wrapper_widget.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/event_card/event_card.dart';
import 'package:chessever2/widgets/event_card/event_context_menu.dart'
    show eventSpaceDraft;
import 'package:chessever2/widgets/event_card/event_image_provider.dart';
import 'package:chessever2/widgets/event_card/event_next_round_provider.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart'
    show discoverySmartEventMembersProvider;
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart'
    show smartEventSpaceDraft;
import 'package:chessever2/screens/my_space/widgets/space_edit_grid.dart';
import 'package:chessever2/screens/my_space/widgets/space_edit_tutorial.dart';
import 'package:chessever2/screens/chessboard/widgets/switch_views_tutorial_overlay.dart'
    show TutorialStepIndicator;
import 'package:chessever2/widgets/event_card/smart_event_card.dart';
import 'package:chessever2/widgets/event_card/smart_event_star.dart'
    show SmartEventStar;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/contrast_audit.dart';

/// Store double: seeded in memory, never touches SQLite or Supabase (the real
/// notifier reads its cache in build(), which leaves timers pending in tests).
class _FakeSpaceShortcuts extends SpaceShortcutsNotifier {
  _FakeSpaceShortcuts(this._seed);

  final List<SpaceShortcut> _seed;

  List<SpaceShortcut> get _list => state.valueOrNull ?? const [];

  @override
  Future<List<SpaceShortcut>> build() async => _seed;

  @override
  Future<bool> add(SpaceShortcut draft) async {
    if (_list.any((s) => s.key == draft.key)) return false;
    state = AsyncData([draft.copyWith(sortIndex: 99), ..._list]);
    return true;
  }

  @override
  Future<SpaceShortcut?> removeTarget(
    SpaceShortcutKind kind,
    String targetId,
  ) async {
    final key = SpaceShortcut.keyFor(kind, targetId);
    SpaceShortcut? hit;
    for (final s in _list) {
      if (s.key == key) hit = s;
    }
    state = AsyncData([
      for (final s in _list)
        if (s.key != key) s,
    ]);
    return hit;
  }

  /// Back where it stood: the real store's order, by sort index.
  @override
  Future<void> restore(SpaceShortcut item) async {
    if (_list.any((s) => s.key == item.key)) return;
    state = AsyncData(SpaceShortcutsNotifier.inDisplayOrder([item, ..._list]));
  }

  @override
  Future<void> moveToFront(String id) async {}

  @override
  Future<void> moveWithinSection(String key, int toIndex) async {
    final plan = SpaceShortcutsNotifier.planSectionMove(_list, key, toIndex);
    if (plan != null) state = AsyncData(plan.list);
  }

  @override
  Future<void> moveWithinVisible(String key, List<String> visibleOrder) async {
    final plan = SpaceShortcutsNotifier.planVisibleMove(
      _list,
      key,
      visibleOrder,
    );
    if (plan != null) state = AsyncData(plan.list);
  }

  @override
  Future<void> markOpened(String id) async {}

  /// The keys of [section] in the order the store keeps them.
  List<String> keysOf(SpaceSection section) => [
    for (final s in _list)
      if (s.section == section) s.key,
  ];
}

class _LegacyHomeLayout extends SpaceHomeLayout {
  @override
  List<SpaceHomePlace> build() => const [
    (key: kSpaceHomeMyPrep, pinsBefore: 0),
    (key: kSpaceHomeLibrary, pinsBefore: 0),
    (key: kSpaceHomeLikes, pinsBefore: 0),
    (key: kSpaceHomeMyGames, pinsBefore: 0),
    (key: kSpaceHomeRepertoire, pinsBefore: 0),
  ];
}

final _legacyHome = spaceHomeLayoutProvider.overrideWith(_LegacyHomeLayout.new);

class _HomeSizes extends SpaceHomeCardSizes {
  _HomeSizes(this.seed);
  final Map<String, SpaceHomeCardSize> seed;
  @override
  Map<String, SpaceHomeCardSize> build() => seed;
}

/// A store whose server answers a removal only once [answer] is called:
/// the list drops the thing at once, the delete stays on the wire. A
/// put-back is in the list at once, and its row is written (into
/// [serverWrites]) once the delete has answered, as the real store does
/// through [SpacePendingDeletes].
class _SlowRemoveStore extends _FakeSpaceShortcuts {
  _SlowRemoveStore(super.seed);

  final _gate = Completer<void>();
  final _deletes = SpacePendingDeletes();

  /// The keys whose put-back row reached the server, in order.
  final List<String> serverWrites = [];

  bool get answered => _gate.isCompleted;

  void answer() => _gate.complete();

  @override
  Future<SpaceShortcut?> removeTarget(
    SpaceShortcutKind kind,
    String targetId,
  ) async {
    // The list changes before the first await, as the real store's does.
    final removed = super.removeTarget(kind, targetId);
    await _deletes.run(
      SpaceShortcut.keyFor(kind, targetId),
      () => _gate.future,
    );
    return removed;
  }

  @override
  Future<void> restore(SpaceShortcut item) async {
    await super.restore(item);
    await _deletes.settled(item.key);
    serverWrites.add(item.key);
  }
}

/// Edit's tips' memory in memory: due until shown or skipped; the Players'
/// tips kept apart, as they leave holding to reorder untaught.
class _Tips extends SpaceEditTutorialStore {
  bool _due = true;
  bool _players = false;
  int shown = 0;
  int playersShownCount = 0;

  @override
  bool due() => _due;

  @override
  bool playersShown() => _players;

  @override
  void markShown() {
    shown++;
    _due = false;
  }

  @override
  void markPlayersShown() {
    playersShownCount++;
    _players = true;
  }

  @override
  void markSkipped() => _due = false;
}

class _NoLikes extends LikedGamesNotifier {
  @override
  Future<List<SavedAnalysis>> build() async => const [];
}

class _NoFavoriteEvents extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _EngineSettings extends AsyncNotifier<EngineSettings>
    implements EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Hidden keys in memory (the real one writes device storage).
/// Prep profiles in memory.
class _PrepProfiles extends StateNotifier<AsyncValue<List<PrepProfile>>>
    implements PrepProfilesNotifier {
  _PrepProfiles(List<PrepProfile> profiles) : super(AsyncData(profiles));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Hidden extends SpaceHiddenAutoKeys {
  @override
  Set<String> build() => const <String>{};

  @override
  void hide(String key) => state = {...state, key};

  @override
  void unhide(String key) => state = {...state}..remove(key);
}

/// The followed players, and a tally of every write that would unfollow
/// one (My Space must never make one).
class _Favorites extends FavoritePlayersNotifierNew {
  _Favorites([this.seed = const []]);

  final List<FavoritePlayer> seed;
  int unfollows = 0;

  @override
  Future<List<FavoritePlayer>> build() async => seed;

  @override
  Future<void> removeFavorite(
    String playerName, {
    String? fideId,
    String? memorialSourceIdentity,
  }) async => unfollows++;

  @override
  Future<bool> toggleFavorite({
    String? fideId,
    required String playerName,
    String? countryCode,
    int? rating,
    String? title,
    String? gamebasePlayerId,
    String? memorialSourceIdentity,
    String? memorialRouteId,
    PlayerStarFlow? starFlow,
    String analyticsSource = 'player_favorites',
  }) async {
    unfollows++;
    return false;
  }
}

/// Visits in memory, seeded.
class _Visits extends SpacePlayerVisits {
  _Visits(this.seed);

  final Map<String, int> seed;

  @override
  Map<String, int> build() => seed;

  @override
  void visit(String identity, {DateTime? at}) => state = {
    ...state,
    identity: (at ?? DateTime.now()).millisecondsSinceEpoch,
  };
}

FavoritePlayer _follow(String name, int fide, int rating, {int day = 1}) =>
    FavoritePlayer(
      id: 'fav-$fide',
      userId: 'u1',
      fideId: '$fide',
      playerName: name,
      metadata: {'title': 'GM', 'rating': rating},
      createdAt: DateTime(2026, 7, day),
      updatedAt: DateTime(2026, 7, day),
    );

class _Feed extends StateNotifier<ForYouState> implements ForYouNotifier {
  _Feed(List<GroupEventCardModel> events)
    : super(ForYouState(events: events, hasMore: false));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

GroupEventCardModel _event(
  String id,
  String title,
  TourEventCategory category,
) => GroupEventCardModel(
  id: id,
  title: title,
  dates: 'Sep 18 - 29, 2026',
  maxAvgElo: 2750,
  timeUntilStart: '',
  tourEventCategory: category,
  timeControl: 'Standard',
  endDate: DateTime(2026, 9, 29),
  startDate: DateTime(2026, 9, 18),
);

final _feed = [
  _event('ev-a', 'Sinquefield Cup 2026', TourEventCategory.live),
  _event('ev-b', 'FIDE Grand Swiss 2026', TourEventCategory.live),
  _event('ev-done', 'Norway Chess 2026', TourEventCategory.completed),
  _event('ev-c', 'Chennai Grand Masters 2026', TourEventCategory.live),
  _event('ev-d', 'European Club Cup 2026', TourEventCategory.live),
];

SpaceShortcut _pin(SpaceShortcut draft, String id, double sort) =>
    SpaceShortcut(
      id: id,
      kind: draft.kind,
      targetId: draft.targetId,
      title: draft.title,
      subtitle: draft.subtitle,
      params: draft.params,
      sortIndex: sort,
      createdAt: DateTime(2026, 9, 20),
    );

final _folder = SpaceShortcut(
  id: 'f',
  kind: SpaceShortcutKind.folder,
  targetId: 'folder-1',
  title: 'Najdorf prep',
  subtitle: '212 games',
  sortIndex: 5,
  createdAt: DateTime(2026, 9, 20),
);

final _player = SpaceShortcut(
  id: 'p',
  kind: SpaceShortcutKind.player,
  targetId: '1503014',
  title: 'Carlsen, Magnus',
  params: const {
    'fideId': 1503014,
    'playerName': 'Carlsen, Magnus',
    'rating': 2837,
    'title': 'GM',
  },
  sortIndex: 4,
  createdAt: DateTime(2026, 9, 24),
);

const _likes = SpaceShortcut(
  id: 'l',
  kind: SpaceShortcutKind.likes,
  targetId: 'me',
  title: 'Liked games',
  sortIndex: 3,
);

const _streak = SpaceShortcut(
  id: 's',
  kind: SpaceShortcutKind.streak,
  targetId: '1503014',
  title: 'Magnus Carlsen',
  sortIndex: 2,
);

const _link = SpaceShortcut(
  id: 'k',
  kind: SpaceShortcutKind.link,
  targetId: 'https://chessever.com/players/1503014',
  title: 'Carlsen scorecard',
  sortIndex: 1,
);

Future<_FakeSpaceShortcuts> _pumpSpace(
  WidgetTester tester,
  List<SpaceShortcut> seed, {
  ThemeData? theme,
  List<String> liveEvents = const [],
  Map<String, List<GamesTourModel>> eventGames = const {},
  List<GamesTourModel> playerGames = const [],
  _Favorites? favorites,
  Map<String, int> visits = const {},
  GamesListViewMode mode = GamesListViewMode.chessBoardGrid,
  double height = 2400,
  List<Override> extra = const [],
  Widget body = const MySpaceView(),
  _FakeSpaceShortcuts? store,
  Size screen = const Size(390, 844),
  double textScale = 1,
  bool withAddFab = false,
  String? repertoireOwner,
  List<PrepProfile> ownProfiles = const [],
}) async {
  tester.view.physicalSize = Size(screen.width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  store ??= _FakeSpaceShortcuts(seed);
  final shortcuts = store;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        spaceShortcutsProvider.overrideWith(() => shortcuts),
        playerPhotoProvider.overrideWith((ref, fideId) async => null),
        currentUserProvider.overrideWithValue(null),
        myProfileIdentityProvider.overrideWithValue((
          displayName: repertoireOwner,
          email: null,
          isGuest: repertoireOwner == null,
        )),
        profileAvatarUrlProvider.overrideWithValue(null),
        prepProfilesOfKindProvider(
          PrepKind.mine,
        ).overrideWith((ref) => ownProfiles),
        likedGamesProvider.overrideWith(_NoLikes.new),
        favoriteEventsProvider.overrideWith(_NoFavoriteEvents.new),
        spaceHiddenAutoKeysProvider.overrideWith(_Hidden.new),
        favoritePlayersProviderNew.overrideWith(
          () => favorites ?? _Favorites(),
        ),
        spacePlayerVisitsProvider.overrideWith(() => _Visits(visits)),
        forYouEventsProvider.overrideWith((ref) => _Feed(_feed)),
        libraryFolderAuthenticatedUserIdProvider.overrideWith((ref) => null),
        twicDatabaseTotalGamesProvider.overrideWith((ref) async => 9812345),
        liveGroupBroadcastIdsProvider.overrideWith(
          (ref) => Stream.value(liveEvents),
        ),
        liveRoundsIdProvider.overrideWith(
          (ref) => Stream.value(const <String>[]),
        ),
        spaceEventBroadcastsProvider.overrideWith(
          (ref, ids) async => const <GroupBroadcast>[],
        ),
        spacePlayersLiveGamesProvider.overrideWith(
          (ref, ids) async => playerGames,
        ),
        spaceLiveEventGamesProvider.overrideWith(
          (ref, ids) async => SpaceLiveEventGames(
            byEvent: {
              for (final id in ids.ids)
                if (eventGames[id] case final games?)
                  id: ForYouEventGamesSnapshot(
                    eventId: id,
                    tourId: 'tour-$id',
                    visibleGames: games,
                    pinnedIds: const [],
                  ),
            },
          ),
        ),
        eventNoSpoilersProvider.overrideWith(
          (ref, tourId) => _NoSpoilers(ref: ref, tourId: tourId),
        ),
        gameCardEvalWithStockfishFallbackProvider.overrideWith(
          (ref, fen) async => _eval(fen),
        ),
        gameCardEvalCacheOnlyProvider.overrideWith(
          (ref, fen) async => _eval(fen),
        ),
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        gamesListViewModeProvider.overrideWithValue(mode),
        eventImageProvider.overrideWith(
          (ref, id) async => const EventImageData(),
        ),
        eventNextRoundProvider.overrideWith((ref, id) async => null),
        ...extra,
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        // A phone, however tall the test view is (a tall view would read as
        // a tablet).
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(size: screen, textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              backgroundColor: context.colors.background,
              body: body,
              floatingActionButton: withAddFab ? const SpaceAddFab() : null,
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 16));
  return store;
}

/// Legacy groups remain available to saved-data routes. Exercise their
/// rails directly so their regression coverage does not require the compact
/// home screen to expose players, positions or live game previews again.
class _LegacySpaceGroups extends ConsumerWidget {
  const _LegacySpaceGroups();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    spaceTakeLiveFirstLatch(ref);
    final groups = ref.watch(spaceDatabaseGroupsProvider) ?? const [];
    return ListView(
      children: [
        for (final group in groups)
          SpaceDatabaseGroupView(group: group, gutter: 16.sp),
      ],
    );
  }
}

Future<_FakeSpaceShortcuts> _pumpLegacyGroups(
  WidgetTester tester,
  List<SpaceShortcut> seed, {
  List<String> liveEvents = const [],
  Map<String, List<GamesTourModel>> eventGames = const {},
  List<GamesTourModel> playerGames = const [],
  _Favorites? favorites,
  Map<String, int> visits = const {},
  GamesListViewMode mode = GamesListViewMode.chessBoardGrid,
  double height = 2400,
  List<Override> extra = const [],
}) => _pumpSpace(
  tester,
  seed,
  liveEvents: liveEvents,
  eventGames: eventGames,
  playerGames: playerGames,
  favorites: favorites,
  visits: visits,
  mode: mode,
  height: height,
  extra: extra,
  body: const _LegacySpaceGroups(),
);

/// No Spoilers off, without a Supabase read.
class _NoSpoilers extends EventNoSpoilersController {
  _NoSpoilers({required super.ref, required super.tourId});

  @override
  Future<void> load() async {
    state = const EventNoSpoilersState(enabled: false, isLoading: false);
  }
}

CloudEval _eval(String fen) => CloudEval(
  fen: fen,
  knodes: 0,
  depth: 20,
  pvs: [Pv(moves: 'e2e4', cp: 40)],
  requestedMultiPv: 1,
);

/// A finished archive game between two players, with a position to draw.
GamesTourModel _game(String id, {required int whiteFide, int blackFide = 7}) {
  PlayerCard player(String name, int fide) => PlayerCard(
    name: name,
    federation: 'NOR',
    title: 'GM',
    rating: 2800,
    countryCode: 'NO',
    team: null,
    fideId: fide,
  );
  return GamesTourModel(
    gameId: id,
    source: GameSource.gamebase,
    whitePlayer: player('Carlsen, Magnus', whiteFide),
    blackPlayer: player('Other, Player', blackFide),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: 'round-1',
    tourId: 'tour-1',
    fen: '6k1/5pp1/7p/3P4/1r6/6P1/5PKP/3R4 w - - 0 38',
    lastMove: 'e2e4',
  );
}

/// Lets the art's ticker, springs and any snack run out before teardown.
Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(minutes: 6));
}

List<String> _groupTitles(WidgetTester tester) => [
  for (final e in find.byType(SpaceSectionHeader).evaluate())
    (e.widget as SpaceSectionHeader).title,
];

/// Lets Edit's springs (the lane, a check, a lifted card landing) run out.
/// Flips a home card's size as its item offers it.
void _resizeHomeCard(WidgetTester tester, String key) => tester
    .widget<SpaceEditGrid>(find.byType(SpaceEditGrid))
    .items
    .singleWhere((item) => item.key == key)
    .onResize!();

Future<void> _settleEdit(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// The add button's check, shown in its place while the home is in Edit.
final Finder _fabSave = find.byKey(const ValueKey<String>('popover_fab_save'));

/// Saves the home's Edit with the add button's check.
Future<void> _saveHomeEdit(WidgetTester tester) async {
  await tester.tap(find.byType(SpaceAddFab));
  await _settleEdit(tester);
}

Future<void> _openHomeEdit(WidgetTester tester) async {
  await tester.tap(find.byType(SpaceAddFab));
  await _settleEdit(tester);
  await tester.tap(find.bySemanticsLabel('Edit'));
  await _settleEdit(tester);
}

/// My Space over [seed], then [section]'s See all pushed over it.
Future<_FakeSpaceShortcuts> _openSeeAll(
  WidgetTester tester,
  List<SpaceShortcut> seed,
  SpaceSection section, {
  _Favorites? favorites,
  GamesListViewMode mode = GamesListViewMode.chessBoardGrid,
  List<Override> extra = const [],
  List<String> liveEvents = const [],
  Map<String, List<GamesTourModel>> eventGames = const {},
  _FakeSpaceShortcuts? store,
  double height = 2400,
}) async {
  final opened = await _pumpSpace(
    tester,
    seed,
    favorites: favorites,
    mode: mode,
    extra: extra,
    liveEvents: liveEvents,
    eventGames: eventGames,
    store: store,
    height: height,
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  SpaceSectionScreen(section: section, pinsOnly: true),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tap(find.text('open'));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return opened;
}

/// The keys of the cards Edit has selected, as their circles show them.
Set<String> _selectedKeys(WidgetTester tester) => {
  for (final e in find.byType(SpaceEditCheck).evaluate())
    if ((e.widget as SpaceEditCheck).selected)
      ((e.widget as SpaceEditCheck).key! as ValueKey<String>).value.substring(
        'space_edit_check_'.length,
      ),
};

/// The page's (or Edit's) own list: the outermost scrollable under [of].
ScrollPosition _listOf(WidgetTester tester, Finder of) => tester
    .state<ScrollableState>(
      find.descendant(of: of, matching: find.byType(Scrollable)).first,
    )
    .position;

/// Where [check] should stand on [card]: over the top-left square of the
/// card's board, as wide as it.
Rect _expectedCheck(WidgetTester tester, Finder card) {
  final box = tester.renderObject<RenderBox>(card);
  final board = spaceEditBoardIn(box)!;
  final at = spaceEditBoardCheckRect(
    board,
    kSpaceEditCheck,
    kSpaceEditBoardInset,
  );
  return at.shift(box.localToGlobal(Offset.zero));
}

/// A saved Smart Event of every game averaging [minElo]+.
SpaceShortcut _smartDraft(int minElo) => smartEventSpaceDraft(
  SmartEventRequest(
    source: SmartEventSource.forYou,
    tierLabel: '$minElo+',
    titleSuffix: 'Games',
    minElo: minElo,
    maxElo: 3200,
    caption: 'From your $minElo+ filter',
    countSingular: 'event',
    countPlural: 'events',
    events: const [],
    savedAt: DateTime(2026, 9, 24, 10),
  ),
);

/// Smart Events gather nothing today (no broadcast read).
final Override _noSmartMembers = discoverySmartEventMembersProvider
    .overrideWith((ref, criteria) async => const <GroupEventCardModel>[]);

/// Building a Smart Event is subscriber-only.
final Override _subscribed = subscriptionProvider.overrideWith(
  (ref) => _Subscribed(),
);

class _Subscribed extends SubscriptionNotifier {
  _Subscribed() : super() {
    state = SubscriptionState(isSubscribed: true, isLoading: false);
  }

  @override
  set state(SubscriptionState value) =>
      super.state = value.copyWith(isSubscribed: true, isLoading: false);
}

/// My Space under a section's scroll chrome, as the home shell holds it.
class _ChromeHost extends StatefulWidget {
  const _ChromeHost({required this.onChrome});

  final ValueChanged<ScrollChromeController> onChrome;

  @override
  State<_ChromeHost> createState() => _ChromeHostState();
}

class _ChromeHostState extends State<_ChromeHost>
    with SingleTickerProviderStateMixin {
  late final ScrollChromeController chrome = ScrollChromeController(
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    widget.onChrome(chrome);
  }

  @override
  void dispose() {
    chrome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScrollChromeRegion(controller: chrome, child: const MySpaceView());
}

void main() {
  testWidgets(
    'My Games and Repertoire wear drawn scenes, never the reader\'s photo',
    (tester) async {
      const mine = PrepProfile(
        id: 'own',
        kind: PrepKind.mine,
        name: 'Me',
        createdAtMs: 0,
        accounts: [PrepAccount(source: PrepSource.chesscom, username: 'me')],
      );
      await _pumpSpace(
        tester,
        const [],
        ownProfiles: const [mine],
        favorites: _Favorites([_follow('Carlsen, Magnus', 1503014, 2837)]),
      );
      final gameTile = find.byKey(const ValueKey('my_space_my_games_card'));
      final repertoireTile = find.byKey(
        const ValueKey('my_space_repertoire_card'),
      );
      for (final (tile, scene) in [
        (gameTile, HubScene.myGames),
        (repertoireTile, HubScene.repertoire),
      ]) {
        // One caption, no row of source marks and no face: the card reads
        // like the Prep and Library tiles beside it.
        expect(
          find.descendant(of: tile, matching: find.byType(PrepSourceMark)),
          findsNothing,
        );
        expect(
          find.descendant(of: tile, matching: find.byType(SpacePlayerAvatar)),
          findsNothing,
        );
        final art = tester.widget<HubSeatedSceneBackdrop>(
          find.descendant(
            of: tile,
            matching: find.byType(HubSeatedSceneBackdrop),
          ),
        );
        expect(art.scene, scene);
      }
      final title = tester.getRect(find.text('My Games'));
      final caption = tester.getRect(find.text('Games you played'));
      expect(caption.top, greaterThanOrEqualTo(title.bottom));
      expect(caption.left, title.left);
      final rail = find.byKey(const ValueKey('my_space_portraits'));
      final face = find.descendant(
        of: rail,
        matching: find.byType(SpacePlayerAvatar),
      );
      expect(face, findsOneWidget);
      expect(
        tester.getTopLeft(face).dy,
        greaterThan(tester.getBottomLeft(find.text('Library')).dy),
      );
      expect(find.text('Players'), findsNothing);
      expect(find.text('See all'), findsNothing);
      await _drain(tester);
    },
  );

  testWidgets(
    'My Space portraits dedupe Prep and Favorites by FIDE id and rank by recency',
    (tester) async {
      const carlsen = PrepProfile(
        id: 'magnus',
        kind: PrepKind.opponent,
        name: 'Carlsen, Magnus',
        fideIdentity: '1503014',
        createdAtMs: 42,
      );
      await _pumpSpace(
        tester,
        const [],
        favorites: _Favorites([
          _follow('Carlsen, Magnus', 1503014, 2837),
          _follow('Mamedyarov, Shakhriyar', 13401319, 2700),
        ]),
        extra: [
          prepProfilesOfKindProvider(
            PrepKind.opponent,
          ).overrideWith((ref) => const [carlsen]),
          prepProfileProvider(carlsen.id).overrideWith((ref) => carlsen),
          prepAnalysisProvider.overrideWith(
            (ref, id) async => PrepAnalysis.empty(id),
          ),
        ],
      );
      List<String> shown() => tester
          .widgetList<SpacePlayerAvatar>(
            find.descendant(
              of: find.byKey(const ValueKey('my_space_portraits')),
              matching: find.byType(SpacePlayerAvatar),
            ),
          )
          .map((x) => x.name)
          .toList();
      expect(shown(), ['Carlsen, Magnus', 'Mamedyarov, Shakhriyar']);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(MySpaceView)),
      );
      scope
          .read(spacePlayerVisitsProvider.notifier)
          .visit('fide:13401319', at: DateTime.fromMillisecondsSinceEpoch(50));
      await tester.pump();
      expect(shown(), ['Mamedyarov, Shakhriyar', 'Carlsen, Magnus']);
      await tester.tap(find.byKey(const ValueKey('fide:1503014')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 480));
      final opened = tester.widget<PrepProfileScreen>(
        find.byType(PrepProfileScreen),
      );
      expect(opened.profileId, carlsen.id);
      expect(opened.refreshOnOpen, isFalse);
      await _drain(tester);
    },
  );

  testWidgets('a portrait holds into the menu its card had: a Prep profile '
      'keeps its star, a followed player leaves My Space and stays followed', (
    tester,
  ) async {
    const carlsen = PrepProfile(
      id: 'magnus',
      kind: PrepKind.opponent,
      name: 'Carlsen, Magnus',
      fideIdentity: '1503014',
      createdAtMs: 42,
    );
    final favorites = _Favorites([
      _follow('Carlsen, Magnus', 1503014, 2837),
      _follow('Mamedyarov, Shakhriyar', 13401319, 2700),
    ]);
    await _pumpSpace(
      tester,
      const [],
      favorites: favorites,
      extra: [
        prepProfilesOfKindProvider(
          PrepKind.opponent,
        ).overrideWith((ref) => const [carlsen]),
        prepProfileProvider(carlsen.id).overrideWith((ref) => carlsen),
        prepAnalysisProvider.overrideWith(
          (ref, id) async => PrepAnalysis.empty(id),
        ),
      ],
    );
    await tester.longPress(find.byKey(const ValueKey('fide:1503014')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Star'), findsOneWidget);
    expect(
      find.textContaining(RegExp('(Add to|Remove from) My Space')),
      findsOneWidget,
    );
    expect(find.text('Delete profile'), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.longPress(find.byKey(const ValueKey('fide:13401319')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Star'), findsNothing);
    await tester.tap(find.text('Remove from My Space'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(const ValueKey('fide:13401319')), findsNothing);
    expect(favorites.unfollows, 0);
    await _drain(tester);
  });

  testWidgets('a Prep portrait with no pin still holds into Remove from My '
      'Space, which takes the face out and keeps the profile', (tester) async {
    // Added with no source yet: never pinned, but in the row all the same.
    const esipenko = PrepProfile(
      id: 'opponent-1-0',
      kind: PrepKind.opponent,
      name: 'Esipenko, Andrey',
      fideIdentity: '24175439',
      createdAtMs: 42,
    );
    final favorites = _Favorites();
    await _pumpSpace(
      tester,
      const [],
      favorites: favorites,
      extra: [
        prepProfilesOfKindProvider(
          PrepKind.opponent,
        ).overrideWith((ref) => const [esipenko]),
        prepProfileProvider(esipenko.id).overrideWith((ref) => esipenko),
        prepAnalysisProvider.overrideWith(
          (ref, id) async => PrepAnalysis.empty(id),
        ),
      ],
    );
    final face = find.byKey(const ValueKey('fide:24175439'));
    await tester.longPress(face);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Add to My Space'), findsNothing);
    await tester.tap(find.text('Remove from My Space'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(face, findsNothing);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(MySpaceView)),
    );
    expect(
      scope.read(spaceHiddenAutoKeysProvider),
      contains(prepProfileSpaceDraft(esipenko).key),
    );
    expect(favorites.unfollows, 0);
    await _drain(tester);
  });

  testWidgets('unfollowing a player takes the face their Prep profile drew '
      'out of My Space, and only that face', (tester) async {
    const esipenko = PrepProfile(
      id: 'opponent-1-0',
      kind: PrepKind.opponent,
      name: 'Esipenko, Andrey',
      fideIdentity: '24175439',
      createdAtMs: 42,
      accounts: [
        PrepAccount(
          source: PrepSource.lichess,
          username: 'esipenko',
          fideId: '24175439',
        ),
      ],
    );
    const candelario = PrepProfile(
      id: 'opponent-2-0',
      kind: PrepKind.opponent,
      name: 'Candelario, Gerardo',
      fideIdentity: '3509605',
      createdAtMs: 41,
    );
    final store = await _pumpSpace(
      tester,
      [prepProfileSpaceDraft(esipenko)],
      extra: [
        prepProfilesProvider.overrideWith(
          (ref) => _PrepProfiles(const [esipenko, candelario]),
        ),
        prepProfilesOfKindProvider(
          PrepKind.opponent,
        ).overrideWith((ref) => const [esipenko, candelario]),
        prepAnalysisProvider.overrideWith(
          (ref, id) async => PrepAnalysis.empty(id),
        ),
      ],
    );
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(MySpaceView)),
    );
    final probe = Provider<Ref>((ref) => ref);
    await spaceForgetUnfollowedPlayer(scope.read(probe), '24175439');
    await tester.pump();
    expect(find.byKey(const ValueKey('fide:24175439')), findsNothing);
    expect(find.byKey(const ValueKey('fide:3509605')), findsOneWidget);
    expect(
      store.state.valueOrNull?.any(
        (s) => s.key == prepProfileSpaceDraft(esipenko).key,
      ),
      isFalse,
    );
    await _drain(tester);
  });

  // The row is Today's story row, so its circles scale with the phone's
  // width. Tests hold one scale for every window, so a wider window here
  // only moves the edge; 430 would land it in the gap after a whole circle.
  for (final width in [320.0, 390.0]) {
    testWidgets('the last My Space portrait in view peeks at $width px', (
      tester,
    ) async {
      await _pumpSpace(
        tester,
        const [],
        screen: Size(width, 844),
        favorites: _Favorites([
          for (var i = 1; i <= 8; i++) _follow('Player $i', 100 + i, 2700),
        ]),
      );
      final rail = find.byKey(const ValueKey('my_space_portraits'));
      final viewport = tester.getRect(rail);
      final add = tester.getRect(
        find.byKey(const ValueKey('my_space_add_player')),
      );
      final faces = find.descendant(
        of: rail,
        matching: find.byType(SpacePlayerAvatar),
      );
      final rects = [
        for (var i = 0; i < faces.evaluate().length; i++)
          tester.getRect(faces.at(i)),
      ];
      // The add circle leads; the faces follow it, evenly spaced.
      expect(add.left, lessThan(rects.first.left));
      expect(add.right, lessThan(rects.first.left));
      for (var i = 1; i < rects.length; i++) {
        expect(rects[i - 1].right, lessThan(rects[i].left));
      }
      // The last circle in view is cut by the edge and shows enough to read
      // as more to scroll.
      final peek = rects.firstWhere((r) => r.right > viewport.right);
      expect(peek.left, lessThan(viewport.right));
      expect(viewport.right - peek.left, greaterThan(peek.width * .25));

      await tester.drag(rail, const Offset(-1000, 0));
      await tester.pumpAndSettle();
      final last = find.descendant(
        of: rail,
        matching: find.byWidgetPredicate(
          (w) => w is SpacePlayerAvatar && w.name == 'Player 8',
        ),
      );
      expect(tester.getRect(last).right, lessThan(viewport.right));
      await _drain(tester);
    });
  }

  testWidgets(
    'My Space pairs personal cards above Prep and puts Likes below portraits',
    (tester) async {
      await _pumpSpace(
        tester,
        const [],
        screen: const Size(320, 640),
        favorites: _Favorites([_follow('Carlsen, Magnus', 1503014, 2837)]),
      );
      final games = find.byKey(const ValueKey('my_space_my_games_card'));
      final repertoire = find.byKey(const ValueKey('my_space_repertoire_card'));
      final likes = find.byKey(const ValueKey('my_space_likes_card'));
      final prep = find.byKey(const ValueKey('my_space_my_prep_tile'));
      final library = find.ancestor(
        of: find.text('Library'),
        matching: find.byType(HubTile),
      );
      final cards = [games, repertoire, prep, library, likes];
      final layout = cards.map(tester.getRect).toList();
      final [g, r, p, l, saved] = layout;
      expect(g.top, r.top);
      expect(g.right, lessThan(r.left));
      expect(g.width, closeTo(p.width, .01));
      expect(g.height, closeTo(p.height, .01));
      expect(r.width, closeTo(l.width, .01));
      expect(r.height, closeTo(l.height, .01));
      expect(g.left, p.left);
      expect(r.left, l.left);
      expect(g.bottom, lessThan(p.top));
      expect(p.top, l.top);
      expect(
        tester.getRect(find.byKey(const ValueKey('my_space_portraits'))).bottom,
        lessThan(saved.top),
      );
      expect(saved.left, g.left);
      expect(saved.right, closeTo(r.right, .01));
      expect(saved.height, lessThan(g.height));
      expect(find.text('Your saved games'), findsNothing);
      expect(find.text('Follow your openings'), findsNothing);
      expect(find.text('No likes yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(MySpaceView)),
      );
      scope.read(spaceEditModeProvider.notifier).state = true;
      await _settleEdit(tester);
      expect(cards.map(tester.getRect).toList(), layout);
      scope.read(spaceEditModeProvider.notifier).state = false;
      await _settleEdit(tester);
      await tester.tap(repertoire);
      await tester.pumpAndSettle();
      expect(find.byType(MyRepertoireScreen), findsOneWidget);
      await _drain(tester);
    },
  );

  testWidgets('My Games can expand out of the default two-card row', (
    tester,
  ) async {
    await _pumpSpace(tester, const []);
    final card = find.byKey(const ValueKey('my_space_my_games_card'));
    final initialWidth = tester.getSize(card).width;
    final view = ProviderScope.containerOf(
      tester.element(find.byType(MySpaceView)),
    );
    view.read(spaceEditModeProvider.notifier).state = true;
    await _settleEdit(tester);
    _resizeHomeCard(tester, kSpaceHomeMyGames);
    await _settleEdit(tester);
    expect(
      view.read(spaceHomeCardSizesProvider)[kSpaceHomeMyGames],
      SpaceHomeCardSize.fullRow,
    );
    expect(tester.getSize(card).width, greaterThan(initialWidth * 1.9));
    await _drain(tester);
  });

  testWidgets(
    'My Games uses the source photo and star without a legacy duplicate',
    (tester) async {
      const picture = 'https://example.com/source-photo.png';
      const mine = PrepProfile(
        id: 'mine-a',
        kind: PrepKind.mine,
        createdAtMs: 0,
        name: 'Own profile',
        accounts: [
          PrepAccount(
            source: PrepSource.lichess,
            username: 'reader',
            avatarUrl: picture,
          ),
        ],
      );
      await _pumpSpace(
        tester,
        [_pin(prepProfileSpaceDraft(mine), 'legacy', 1)],
        ownProfiles: [mine],
        extra: [
          _legacyHome,
          prepProfileProvider(mine.id).overrideWith((ref) => mine),
        ],
      );
      final card = find.byKey(const ValueKey('my_space_my_games_card'));
      final image = find.descendant(
        of: card,
        matching: find.byType(CachedNetworkImage),
      );
      expect(tester.widget<CachedNetworkImage>(image).imageUrl, picture);
      expect(
        find.descendant(
          of: card,
          matching: find.bySemanticsLabel('Star Own profile'),
        ),
        findsOneWidget,
      );
      expect(find.text('Own profile'), findsNothing);
      await _drain(tester);
    },
  );

  testWidgets('a saved layout keeps My Games placement and photo action', (
    tester,
  ) async {
    await _pumpSpace(
      tester,
      const [],
      repertoireOwner: 'Vasif Example',
      extra: [_legacyHome],
    );
    final games = find.byKey(const ValueKey('my_space_my_games_card'));
    final repertoire = find.byKey(const ValueKey('my_space_repertoire_card'));
    expect(games, findsOneWidget);
    expect(tester.widget(games), isA<SmartEventCard>());
    expect(
      tester.getRect(games).bottom,
      lessThan(tester.getRect(repertoire).top),
    );
    expect(
      find.descendant(of: games, matching: find.text('My Games')),
      findsOneWidget,
    );
    final photo = find.descendant(of: games, matching: find.text('Add photo'));
    await tester.tap(photo);
    await tester.pumpAndSettle();
    expect(find.byType(MyProfileScreen), findsOneWidget);
    expect(find.text('Add photo'), findsOneWidget);
    Navigator.of(tester.element(find.byType(MyProfileScreen))).pop();
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: games, matching: find.text('My Games')),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('My Games'), findsOneWidget);
    expect(find.text('Profiles'), findsNothing);
    expect(find.text('Players'), findsNothing);
    await _drain(tester);
  });

  testWidgets(
    'repertoire uses the saved Smart Event card with a separate photo action',
    (tester) async {
      await _pumpSpace(
        tester,
        const [],
        repertoireOwner: 'Vasif Example',
        extra: [_subscribed, _legacyHome],
      );
      final card = find.byKey(const ValueKey('my_space_repertoire_card'));
      expect(tester.widget(card), isA<SmartEventCard>());
      expect(
        find.descendant(of: card, matching: find.text("Vasif's Repertoire")),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Private')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.bySemanticsLabel("Star Vasif's Repertoire"),
        ),
        findsOneWidget,
      );
      final photo = find.descendant(of: card, matching: find.text('Add photo'));
      expect(photo, findsOneWidget);
      await tester.tap(photo);
      await tester.pumpAndSettle();
      expect(find.byType(MyProfileScreen), findsOneWidget);
      expect(find.text('Add photo'), findsOneWidget);
    },
  );

  testWidgets('Edit holds the bars in view: a lifted card\'s autoscroll '
      'never sends them away or brings them back under it', (tester) async {
    late ScrollChromeController chrome;
    await _pumpSpace(
      tester,
      const [],
      body: _ChromeHost(onChrome: (c) => chrome = c),
    );
    expect(chrome.held, isFalse);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MySpaceView)),
    );
    container.read(spaceEditModeProvider.notifier).state = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(chrome.held, isTrue);
    container.read(spaceEditModeProvider.notifier).state = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(chrome.held, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('empty My Space can enter Edit and Done returns to its home', (
    tester,
  ) async {
    final tips = _Tips()..markSkipped();
    await _pumpSpace(
      tester,
      const [],
      height: 844,
      withAddFab: true,
      extra: [spaceEditTutorialStoreProvider.overrideWithValue(tips)],
    );

    await _openHomeEdit(tester);
    // The page's own cards stay, movable but never selectable.
    expect(find.text('Prep'), findsOneWidget);
    expect(find.byType(SpaceEditCheck), findsNothing);
    // Edit adds no controls of its own: the add button turns into its save.
    expect(find.byKey(const ValueKey<String>('space_edit_done')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('space_edit_remove')),
      findsNothing,
    );
    expect(_fabSave.hitTestable(), findsOneWidget);
    expect(find.bySemanticsLabel(SpaceAddFab.saveLabel), findsOneWidget);
    await _saveHomeEdit(tester);
    expect(_fabSave, findsNothing);
    expect(find.bySemanticsLabel(SpaceAddFab.label), findsOneWidget);
    expect(find.text('Likes'), findsOneWidget);
    expect(find.text('Prep'), findsOneWidget);
    expect(
      find.text('Add a database or build a smart event using +.'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('My Space back clears selection; Edit actions stay reachable '
      'while a short phone with large text scrolls', (tester) async {
    final hostScroll = ScrollController();
    addTearDown(hostScroll.dispose);
    final game = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.folder,
        targetId: 'first-db',
        title: 'First database',
      ),
      'saved-grid-game',
      30,
    );
    final lines = [
      for (var i = 0; i < 10; i++)
        _pin(
          SpaceShortcut.draft(
            kind: SpaceShortcutKind.folder,
            targetId: 'db-$i',
            title: 'Saved database $i',
          ),
          'opening-$i',
          20.0 - i,
        ),
    ];
    final tips = _Tips()..markSkipped();
    await _pumpSpace(
      tester,
      [game, ...lines],
      height: 568,
      screen: const Size(320, 568),
      textScale: 1.8,
      withAddFab: true,
      body: MySpaceView(scrollController: hostScroll),
      extra: [spaceEditTutorialStoreProvider.overrideWithValue(tips)],
    );

    await _openHomeEdit(tester);
    expect(hostScroll.hasClients, isTrue);
    expect(hostScroll.positions, hasLength(1));
    final gameCard = tester.getRect(find.text(game.title));
    final gameCheck = tester.getRect(
      find.byKey(ValueKey<String>('space_edit_check_${game.key}')),
    );
    expect(gameCard.left, greaterThan(0));
    expect(gameCard.right, lessThanOrEqualTo(320));
    expect(gameCheck.left, greaterThanOrEqualTo(0));
    expect(gameCheck.right, lessThan(gameCard.left));
    await tester.tap(
      find.byKey(ValueKey<String>('space_edit_check_${game.key}')),
    );
    await _settleEdit(tester);
    expect(_selectedKeys(tester), {game.key});
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await _settleEdit(tester);
    expect(find.byType(MySpaceView), findsOneWidget);
    expect(find.byType(SpaceEditCheck), findsNothing);

    await _openHomeEdit(tester);
    expect(_selectedKeys(tester), isEmpty);
    final save = find.byType(SpaceAddFab);
    final saveRect = tester.getRect(save);
    final edit = find.descendant(
      of: find.byType(SpaceEditGrid),
      matching: find.byType(CustomScrollView),
    );
    await tester.drag(edit, const Offset(0, -30000));
    await _settleEdit(tester);
    await tester.tap(
      find.byKey(ValueKey<String>('space_edit_check_${lines.last.key}')),
    );
    await _settleEdit(tester);
    expect(_selectedKeys(tester), {lines.last.key});
    expect(tester.getRect(save), saveRect);
    expect(_fabSave.hitTestable(), findsOneWidget);
    expect(saveRect.left, greaterThanOrEqualTo(0));
    expect(saveRect.right, lessThanOrEqualTo(320));
    expect(saveRect.top, greaterThanOrEqualTo(0));
    expect(saveRect.bottom, lessThanOrEqualTo(568));
    expect(saveRect.height, greaterThanOrEqualTo(44));
    expect(hostScroll.offset, greaterThan(0));
    hostScroll.jumpTo(0);
    await _settleEdit(tester);
    expect(hostScroll.offset, 0);
    expect(
      find
          .byKey(ValueKey<String>('space_edit_check_${game.key}'))
          .hitTestable(),
      findsOneWidget,
    );
    await _saveHomeEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(find.text(lines.last.title), findsNothing);
    expect(hostScroll.hasClients, isTrue);
    expect(hostScroll.positions, hasLength(1));
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('compact My Space hides saved players despite '
      'follow order or a newer visit, without adding unpinned follows', (
    tester,
  ) async {
    final gukesh = _pin(
      spacePlayerDraft(playerName: 'Gukesh D', fideId: 46616543, title: 'GM'),
      'gukesh',
      10,
    );
    final favorites = _Favorites([
      _follow('Praggnanandhaa R', 25059530, 2765),
      _follow('Carlsen, Magnus', 1503014, 2837),
      _follow('Gukesh D', 46616543, 2787),
    ]);
    await _pumpSpace(
      tester,
      [gukesh, _player],
      favorites: favorites,
      visits: {'fide:1503014': DateTime(2026, 9, 28).millisecondsSinceEpoch},
      extra: [spacePlayerPhotosProvider.overrideWith((ref, ids) {})],
    );
    List<String> shown() => [
      for (final face in tester.widgetList<SpacePlayerFace>(
        find.byType(SpacePlayerFace),
      ))
        face.shortcut.key,
    ];
    expect(shown(), isEmpty);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MySpaceView)),
    );
    container
        .read(spacePlayerVisitsProvider.notifier)
        .visit('fide:1503014', at: DateTime(2026, 9, 29));
    await _settleEdit(tester);
    expect(shown(), isEmpty);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('saved events show their card without boards; '
      'legacy player games stay hidden', (tester) async {
    final liveGame = _game('saved-event-live-game', whiteFide: 1503014);
    await _pumpSpace(
      tester,
      [_pin(eventSpaceDraft(_feed.first), 'event', 20), _player],
      liveEvents: [_feed.first.id],
      eventGames: {
        _feed.first.id: [liveGame],
      },
      playerGames: [liveGame],
      extra: [spacePlayerPhotosProvider.overrideWith((ref, ids) {})],
    );
    await _settleEdit(tester);
    expect(find.byType(EventCard), findsOneWidget);
    expect(find.byType(SpacePlayerFace), findsNothing);
    expect(
      find.byKey(ValueKey<String>('space_player_board_${liveGame.gameId}')),
      findsNothing,
    );
    expect(find.byType(GridGameCardWrapperWidget), findsNothing);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('My Space plus Edit selects databases and smart events and bulk '
      'removes their pins with one Undo, without unfollowing a player', (
    tester,
  ) async {
    final opening = _pin(
      spaceOpeningDraft(targetId: 'C67', name: 'Berlin Defence'),
      'opening',
      3,
    );
    final smart = _pin(_smartDraft(2600), 'smart', 2);
    final seed = [_folder, _player, opening, smart];
    final favorites = _Favorites([_follow('Carlsen, Magnus', 1503014, 2837)]);
    final tips = _Tips()..markSkipped();
    final store = await _pumpSpace(
      tester,
      seed,
      favorites: favorites,
      height: 844,
      withAddFab: true,
      extra: [
        spaceEditTutorialStoreProvider.overrideWithValue(tips),
        _noSmartMembers,
      ],
    );

    Future<void> select() async {
      for (final pin in [_folder, smart]) {
        await tester.tap(
          find.byKey(ValueKey<String>('space_edit_check_${pin.key}')),
        );
        await _settleEdit(tester);
      }
    }

    await _openHomeEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNWidgets(2));
    await select();
    expect(_selectedKeys(tester), {_folder.key, smart.key});
    expect(find.byType(PlayerProfileScreen), findsNothing);

    // Saving asks first for a smart event; Cancel returns to Edit as it was.
    await _saveHomeEdit(tester);
    expect(find.text('Remove Smart Event?'), findsOneWidget);
    expect(store.state.requireValue, seed);
    await tester.tap(find.text('Cancel'));
    await _settleEdit(tester);
    expect(store.state.requireValue, seed);
    expect(_fabSave, findsOneWidget);
    expect(_selectedKeys(tester), {_folder.key, smart.key});

    await _saveHomeEdit(tester);
    await tester.tap(find.text('Remove'));
    await _settleEdit(tester);
    expect(store.state.requireValue.map((pin) => pin.key), [
      _player.key,
      opening.key,
    ]);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(_fabSave, findsNothing);
    expect(find.text('Removed 2 from My Space'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(favorites.unfollows, 0);

    await tester.tap(find.text('Undo'));
    await _settleEdit(tester);
    expect(store.state.requireValue, seed);
    expect(favorites.unfollows, 0);

    // Back leaves Edit without removing what was selected.
    await _openHomeEdit(tester);
    await select();
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(store.state.requireValue, seed);
    expect(find.text('Najdorf prep'), findsOneWidget);
    expect(find.text('Carlsen'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('My Space drag places a smart event between databases and keeps '
      'that mixed order after Done and a rebuild', (tester) async {
    final first = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.folder,
        targetId: 'a',
        title: 'Database A',
      ),
      'a',
      30,
    );
    final second = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.folder,
        targetId: 'b',
        title: 'Database B',
      ),
      'b',
      20,
    );
    final opening = _pin(_smartDraft(2600), 'opening', 10);
    final seed = [first, second, opening, _folder];
    final tips = _Tips()..markSkipped();
    final store = await _pumpSpace(
      tester,
      seed,
      liveEvents: [_feed[1].id],
      height: 844,
      withAddFab: true,
      extra: [
        spaceEditTutorialStoreProvider.overrideWithValue(tips),
        _noSmartMembers,
      ],
    );
    List<String> shown() {
      final titles = [first.title, second.title, opening.title, _folder.title];
      final y = {
        for (final title in titles)
          title: tester.getCenter(find.text(title)).dy,
      };
      return titles..sort((a, b) => y[a]!.compareTo(y[b]!));
    }

    expect(shown(), [first.title, second.title, opening.title, _folder.title]);
    await _openHomeEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNWidgets(4));
    final from = tester.getCenter(
      find.byKey(ValueKey<String>('space_smart_${opening.key}')),
    );
    final to = tester.getCenter(
      find.ancestor(
        of: find.text(second.title),
        matching: find.byType(SpaceSavedRow),
      ),
    );
    final gesture = await tester.startGesture(from);
    await tester.pump(kSpaceEditLiftDelay + const Duration(milliseconds: 60));
    expect(
      find.byKey(ValueKey<String>('space_edit_socket_${opening.key}')),
      findsOneWidget,
    );
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(Offset(0, (to.dy - from.dy) / 8));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _settleEdit(tester);
    expect(store.state.requireValue.map((pin) => pin.key), [
      first.key,
      opening.key,
      second.key,
      _folder.key,
    ]);
    expect(_selectedKeys(tester), isEmpty);
    final expected = [first.title, opening.title, second.title, _folder.title];
    expect(shown(), expected);

    await _saveHomeEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(shown(), expected);
    // Entering and leaving again rebuilds both representations from storage.
    await _openHomeEdit(tester);
    expect(shown(), expected);
    await _saveHomeEdit(tester);
    expect(shown(), expected);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  group('home arrangement', () {
    test('fixed cards slot in after their count of pins', () {
      expect(spaceHomeOrder(['a', 'b'], kSpaceHomeDefaultPlaces), [
        kSpaceHomeMyGames,
        kSpaceHomeRepertoire,
        kSpaceHomeMyPrep,
        kSpaceHomeLibrary,
        kSpaceHomeLikes,
        'a',
        'b',
      ]);
      final order = [
        kSpaceHomeMyPrep,
        'a',
        kSpaceHomeLikes,
        kSpaceHomeMyGames,
        kSpaceHomeRepertoire,
        'b',
        kSpaceHomeLibrary,
      ];
      final places = spaceHomePlaces(order);
      expect(places, [
        (key: kSpaceHomeMyPrep, pinsBefore: 0),
        (key: kSpaceHomeLikes, pinsBefore: 1),
        (key: kSpaceHomeMyGames, pinsBefore: 1),
        (key: kSpaceHomeRepertoire, pinsBefore: 1),
        (key: kSpaceHomeLibrary, pinsBefore: 2),
      ]);
      expect(spaceHomeOrder(['a', 'b'], places), order);
      // A removed pin never loses a fixed card: it falls to the end.
      expect(spaceHomeOrder(['a'], places), [
        kSpaceHomeMyPrep,
        'a',
        kSpaceHomeLikes,
        kSpaceHomeMyGames,
        kSpaceHomeRepertoire,
        kSpaceHomeLibrary,
      ]);
    });

    test('a drop on a free half lands right after the card beside it', () {
      final order = ['prep', 'likes', 'library', 'a'];
      expect(spaceEditSlotTarget(order, 'library', 'prep'), 1);
      expect(spaceEditSlotTarget(order, 'prep', 'library'), 2);
    });

    test('a stored arrangement missing or repeating a card is repaired', () {
      expect(
        normalizeSpaceHomePlaces([
          (key: kSpaceHomeLikes, pinsBefore: 3),
          (key: kSpaceHomeLikes, pinsBefore: 0),
          (key: 'home:unknown', pinsBefore: 1),
        ]),
        [
          (key: kSpaceHomeMyPrep, pinsBefore: 0),
          (key: kSpaceHomeLibrary, pinsBefore: 0),
          (key: kSpaceHomeLikes, pinsBefore: 3),
          (key: kSpaceHomeMyGames, pinsBefore: 3),
          (key: kSpaceHomeRepertoire, pinsBefore: 3),
        ],
      );
    });
  });

  testWidgets('Edit starts in place: no card moves or resizes, and only saved '
      'cards wear a circle', (tester) async {
    final a = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.folder,
        targetId: 'a',
        title: 'Database A',
      ),
      'a',
      30,
    );
    final smart = _pin(_smartDraft(2600), 'smart', 20);
    final tips = _Tips()..markSkipped();
    await _pumpSpace(
      tester,
      [a, smart],
      height: 844,
      withAddFab: true,
      extra: [
        spaceEditTutorialStoreProvider.overrideWithValue(tips),
        _noSmartMembers,
      ],
    );
    await _settleEdit(tester);
    final cards = <Finder>[
      find.byKey(const ValueKey('my_space_my_prep_tile')),
      find.byKey(const ValueKey('my_space_library_tile')),
      find.byKey(const ValueKey<String>('my_space_likes_card')),
      find.ancestor(
        of: find.text(a.title),
        matching: find.byType(SpaceSavedRow),
      ),
      find.byKey(ValueKey<String>('space_smart_${smart.key}')),
    ];
    final before = [for (final c in cards) tester.getRect(c)];
    // My Prep and Library share the first row, half each.
    expect(before[0].top, before[1].top);
    expect(before[0].width, closeTo(before[1].width, 0.01));

    await _openHomeEdit(tester);
    expect([for (final c in cards) tester.getRect(c)], before);
    expect(_selectedKeys(tester), isEmpty);
    expect(find.byType(SpaceEditCheck), findsNWidgets(2));
    for (final key in [kSpaceHomeMyPrep, kSpaceHomeLibrary, kSpaceHomeLikes]) {
      expect(
        find.byKey(ValueKey<String>('space_edit_check_$key')),
        findsNothing,
      );
    }
    // The drag handle always occupies the top-left corner. A selection
    // circle, when the card has one, sits in the slot to its right.
    for (final (key, card) in <(String, Finder)>[
      (kSpaceHomeMyPrep, cards[0]),
      (kSpaceHomeLibrary, cards[1]),
      (kSpaceHomeLikes, cards[2]),
      (a.key, cards[3]),
      (smart.key, cards[4]),
    ]) {
      final grip = tester.getRect(
        find.byKey(ValueKey<String>('space_edit_grip_$key')),
      );
      final host = tester.getRect(card);
      expect(grip.left - host.left, lessThan(host.width / 4), reason: key);
      expect(grip.top - host.top, lessThan(host.height / 4), reason: key);
    }
    final savedGrip = tester.getRect(
      find.byKey(ValueKey<String>('space_edit_grip_${a.key}')),
    );
    final savedCheck = tester.getRect(
      find.byKey(ValueKey<String>('space_edit_check_${a.key}')),
    );
    final savedHost = tester.getRect(cards[3]);
    expect(savedGrip.left - savedHost.left, lessThan(savedHost.width / 4));
    expect(savedGrip.right, lessThanOrEqualTo(savedCheck.left));
    expect(savedGrip.top, closeTo(savedCheck.top, 0.5));
    // A tap on one of the page's own cards neither selects nor opens it.
    await tester.tap(cards[0]);
    await _settleEdit(tester);
    expect(_selectedKeys(tester), isEmpty);
    expect(find.byType(MySpaceView), findsOneWidget);

    await _saveHomeEdit(tester);
    expect([for (final c in cards) tester.getRect(c)], before);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Edit moves the page\'s own cards too: Library leaves My Prep\'s '
      'row, rows keep at most two, and the arrangement holds after Done', (
    tester,
  ) async {
    final a = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.folder,
        targetId: 'a',
        title: 'Database A',
      ),
      'a',
      30,
    );
    final b = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.folder,
        targetId: 'b',
        title: 'Database B',
      ),
      'b',
      20,
    );
    final tips = _Tips()..markSkipped();
    final store = await _pumpSpace(
      tester,
      [a, b],
      height: 844,
      withAddFab: true,
      extra: [
        _legacyHome,
        spaceEditTutorialStoreProvider.overrideWithValue(tips),
      ],
    );
    final prep = find.byKey(const ValueKey('my_space_my_prep_tile'));
    final library = find.byKey(const ValueKey('my_space_library_tile'));
    final likes = find.byKey(const ValueKey<String>('my_space_likes_card'));
    final rowA = find.ancestor(
      of: find.text(a.title),
      matching: find.byType(SpaceSavedRow),
    );
    final librarySize = tester.getSize(library);
    final half = librarySize.width;
    final homeGrid = tester.widget<SpaceEditGrid>(find.byType(SpaceEditGrid));
    final halfSlot =
        (tester.getSize(find.byType(SpaceEditGrid)).width -
            2 * homeGrid.gutter -
            homeGrid.gap!) /
        2;
    expect(half, closeTo(halfSlot, 0.01));

    Future<void> drag(Finder what, Offset to) async {
      final from = tester.getCenter(what);
      final gesture = await tester.startGesture(from);
      await tester.pump(kSpaceEditLiftDelay + const Duration(milliseconds: 60));
      if (what == library) expect(tester.getSize(library), librarySize);
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy((to - from) / 10);
        await tester.pump(const Duration(milliseconds: 16));
        if (what == library) expect(tester.getSize(library), librarySize);
      }
      await gesture.up();
      await _settleEdit(tester);
    }

    await _openHomeEdit(tester);
    expect(find.byKey(const ValueKey('space_edit_empty_slot')), findsNothing);
    // Library down onto My Likes: it takes My Likes' place, below it.
    await drag(library, tester.getCenter(likes));
    expect(
      tester.getRect(library).top,
      greaterThan(tester.getRect(likes).bottom),
    );
    expect(tester.getRect(likes).top, greaterThan(tester.getRect(prep).bottom));
    // Half cards keep their half alone; the free halves show as slots.
    expect(tester.getSize(prep).width, closeTo(half, 0.01));
    expect(tester.getSize(library).width, closeTo(half, 0.01));
    expect(
      find.byKey(const ValueKey('space_edit_empty_slot')),
      findsNWidgets(2),
    );

    // Library back up beside My Prep: the pair shares a row again.
    // Onto the free half beside My Prep: it lands in that slot.
    await drag(library, tester.getCenter(prep) + Offset(half + 12, 0));
    expect(tester.getRect(library).top, closeTo(tester.getRect(prep).top, 0.5));
    expect(tester.getSize(library), librarySize);
    expect(tester.getSize(prep), librarySize);

    // My Likes down past the first database: a fixed card among the pins.
    await drag(likes, tester.getCenter(rowA));
    expect(tester.getRect(likes).top, greaterThan(tester.getRect(rowA).bottom));
    final container = ProviderScope.containerOf(tester.element(prep));
    expect(container.read(spaceHomeLayoutProvider), [
      (key: kSpaceHomeMyPrep, pinsBefore: 0),
      (key: kSpaceHomeLibrary, pinsBefore: 0),
      (key: kSpaceHomeMyGames, pinsBefore: 0),
      (key: kSpaceHomeRepertoire, pinsBefore: 0),
      (key: kSpaceHomeLikes, pinsBefore: 1),
    ]);
    // The pins kept their own order; nothing was removed.
    expect(store.state.requireValue.map((pin) => pin.key), [a.key, b.key]);

    await _saveHomeEdit(tester);
    expect(find.byKey(const ValueKey('space_edit_empty_slot')), findsNothing);
    expect(tester.getRect(library).top, closeTo(tester.getRect(prep).top, 0.5));
    expect(tester.getSize(library), librarySize);
    expect(tester.getRect(likes).top, greaterThan(tester.getRect(rowA).bottom));
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('every home card switches between small and full row without '
      'selecting or removing it', (tester) async {
    final a = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.folder,
        targetId: 'a',
        title: 'Database A',
      ),
      'a',
      30,
    );
    final b = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.folder,
        targetId: 'b',
        title: 'Database B\nGames',
      ),
      'b',
      20,
    );
    final smart = _pin(_smartDraft(2600), 'smart', 10);
    final tips = _Tips()..markSkipped();
    final store = await _pumpSpace(
      tester,
      [a, b, smart],
      height: 844,
      withAddFab: true,
      extra: [
        spaceEditTutorialStoreProvider.overrideWithValue(tips),
        _noSmartMembers,
      ],
    );
    await _openHomeEdit(tester);
    for (final key in [
      kSpaceHomeMyPrep,
      kSpaceHomeLibrary,
      kSpaceHomeLikes,
      a.key,
      b.key,
      smart.key,
    ]) {
      expect(
        find.byKey(ValueKey('space_edit_grip_$key')),
        findsOneWidget,
        reason: key,
      );
      final initial = tester
          .widget<SpaceEditGrid>(find.byType(SpaceEditGrid))
          .items
          .singleWhere((item) => item.key == key)
          .wide;
      _resizeHomeCard(tester, key);
      await _settleEdit(tester);
      expect(
        tester
            .widget<SpaceEditGrid>(find.byType(SpaceEditGrid))
            .items
            .singleWhere((item) => item.key == key)
            .wide,
        !initial,
      );
      expect(_selectedKeys(tester), isEmpty);
      _resizeHomeCard(tester, key);
      await _settleEdit(tester);
    }
    // Two saved cards can occupy one row with readable, reflowed content.
    for (final key in [a.key, b.key]) {
      _resizeHomeCard(tester, key);
      await _settleEdit(tester);
    }
    final rowA = find.ancestor(
      of: find.text(a.title),
      matching: find.byType(SpaceSavedRow),
    );
    final rowB = find.ancestor(
      of: find.text(b.title),
      matching: find.byType(SpaceSavedRow),
    );
    final smallA = tester.getRect(rowA);
    final smallB = tester.getRect(rowB);
    expect(smallA.top, smallB.top);
    expect(smallA.width, closeTo(smallB.width, 0.01));
    expect(smallA.right, lessThan(smallB.left));
    expect(smallA.height, smallB.height);
    final metaA = tester.getRect(
      find.descendant(of: rowA, matching: find.text('Database')),
    );
    final metaB = tester.getRect(
      find.descendant(of: rowB, matching: find.text('Database')),
    );
    expect(metaA.top, metaB.top);
    await _saveHomeEdit(tester);
    expect(tester.getRect(rowA), smallA);
    expect(tester.getRect(rowB), smallB);
    expect(store.state.requireValue.map((pin) => pin.key), [
      a.key,
      b.key,
      smart.key,
    ]);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  for (final scenario in [
    (screen: const Size(320, 844), scale: 1.3, light: true),
    (screen: const Size(390, 844), scale: 1.0, light: false),
    (screen: const Size(390, 844), scale: 2.0, light: true),
    (screen: const Size(768, 1024), scale: 1.3, light: false),
  ]) {
    testWidgets(
      'events, collections and smart events reflow into small cards '
      'at ${scenario.screen.width}, ${scenario.scale}x, light=${scenario.light}',
      (tester) async {
        final event = _pin(eventSpaceDraft(_feed[2]), 'e', 30);
        final collection = _pin(
          SpaceShortcut.draft(
            kind: SpaceShortcutKind.collection,
            targetId: 'c',
            title: 'Annotated games',
            params: {
              'slug': 'annotated-games',
              'collectionKind': 'book',
              'gameCount': 12,
            },
          ),
          'c',
          20,
        );
        final smart = _pin(_smartDraft(2600), 'smart', 10);
        final pins = [event, collection, smart];
        await _pumpSpace(
          tester,
          pins,
          screen: scenario.screen,
          textScale: scenario.scale,
          theme: scenario.light ? AppTheme.lightTheme : AppTheme.darkTheme,
          extra: [
            spaceEditModeProvider.overrideWith((ref) => true),
            collectionsProvider.overrideWith((ref) async => []),
            spaceHomeCardSizesProvider.overrideWith(
              () => _HomeSizes({
                for (final key in [
                  ...kSpaceHomeFixed,
                  ...pins.map((pin) => pin.key),
                ])
                  key: SpaceHomeCardSize.small,
              }),
            ),
            _noSmartMembers,
          ],
        );
        await _settleEdit(tester);
        final grid = tester.widget<SpaceEditGrid>(find.byType(SpaceEditGrid));
        expect(grid.items.every((item) => !item.wide), isTrue);
        final half =
            (tester.getSize(find.byType(SpaceEditGrid)).width -
                2 * grid.gutter -
                grid.gap!) /
            2;
        final savedEvent = find.byKey(
          ValueKey<String>('space_event_${event.key}'),
        );
        final smartCard = find.byKey(
          ValueKey<String>('space_smart_${smart.key}'),
        );
        expect(tester.getSize(savedEvent).width, closeTo(half, 0.01));
        expect(tester.getSize(smartCard).width, closeTo(half, 0.01));
        expect(find.text(event.title), findsOneWidget);
        expect(find.text(collection.title), findsOneWidget);
        for (final pin in pins) {
          _resizeHomeCard(tester, pin.key);
          await _settleEdit(tester);
          final changed = tester.widget<SpaceEditGrid>(
            find.byType(SpaceEditGrid),
          );
          expect(
            changed.items.singleWhere((item) => item.key == pin.key).wide,
            isTrue,
          );
          expect(_selectedKeys(tester), isEmpty);
        }
        expect(tester.takeException(), isNull);
        await _drain(tester);
      },
    );
  }

  testWidgets('empty My Space shows only the supported products', (
    tester,
  ) async {
    await _pumpSpace(
      tester,
      const [],
      extra: [
        forYouEventsProvider.overrideWith(
          (ref) => throw StateError('Hidden suggestions must not load'),
        ),
      ],
    );
    expect(find.text('Prep'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Likes'), findsOneWidget);
    expect(find.text('No likes yet'), findsOneWidget);
    expect(find.text('Repertoire'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('my_space_likes_card')),
      findsOneWidget,
    );
    expect(
      find.text('Add a database or build a smart event using +.'),
      findsNothing,
    );
    expect(find.byType(EventCard), findsNothing);
    expect(find.byType(SpaceSaveToggle), findsNothing);
    expect(find.text('Build smart event'), findsNothing);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('events and databases use cards without headings; '
      'legacy players and openings remain stored but hidden', (tester) async {
    final events = [
      for (final (i, e) in _feed.take(4).indexed)
        _pin(eventSpaceDraft(e), 'e$i', 20.0 - i),
    ];
    final opening = _pin(
      spaceOpeningDraft(targetId: 'C67', name: 'Berlin Defence'),
      'o',
      6,
    );
    final seed = [_link, _folder, _likes, _player, _streak, opening, ...events];
    final store = await _pumpSpace(tester, seed);
    expect(_groupTitles(tester), isEmpty);
    expect(find.textContaining('See all', findRichText: true), findsNothing);
    expect(find.byType(SpaceRail), findsNothing);
    expect(find.byType(EventCard), findsNWidgets(events.length));
    expect(find.byType(SpaceSavedRow), findsOneWidget);
    expect(find.text('Najdorf prep'), findsOneWidget);
    expect(find.text('Carlsen'), findsNothing);
    expect(find.text('Berlin Defence'), findsNothing);
    expect(store.state.requireValue, seed);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('a saved player\'s game already drawn under a saved live '
      'event is drawn once, under its event\'s card in the Events rail; the '
      'rest stand in the Players group\'s own live rail and read who is at '
      'the board', (tester) async {
    final underEvent = _game('g-event', whiteFide: 1503014);
    final elsewhere = _game('g-other', whiteFide: 1503014, blackFide: 9);
    await _pumpLegacyGroups(
      tester,
      [_pin(eventSpaceDraft(_feed.first), 'e0', 20), _player],
      liveEvents: ['ev-a'],
      eventGames: {
        'ev-a': [underEvent],
      },
      playerGames: [underEvent, elsewhere],
    );
    await tester.pump(const Duration(milliseconds: 100));

    // The event's board stands in the Events rail itself, under its own
    // event's card: the two scroll as one.
    final eventsRail = find.byKey(
      const PageStorageKey<String>('space_rail_events'),
    );
    final eventBoard = find.descendant(
      of: eventsRail,
      matching: find.byKey(const ValueKey('space_event_board_ev-a_g-event')),
    );
    expect(eventBoard, findsOneWidget);
    expect(find.byKey(const ValueKey('space_events_live_rail')), findsNothing);
    final card = find.descendant(
      of: eventsRail,
      matching: find.byType(EventCard),
    );
    expect(
      tester.getTopLeft(eventBoard).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(card).dy),
    );
    expect(
      tester.getTopLeft(eventBoard).dx,
      closeTo(tester.getTopLeft(card).dx, 1),
    );
    // The Players group's live rail draws only the other game, under the
    // faces.
    expect(
      find.byKey(const ValueKey('space_player_board_g-event')),
      findsNothing,
    );
    final board = find.descendant(
      of: find.byKey(const ValueKey('space_players_live_rail')),
      matching: find.byKey(const ValueKey('space_player_board_g-other')),
    );
    expect(board, findsOneWidget);
    expect(
      tester.getTopLeft(board).dy,
      greaterThan(tester.getBottomLeft(find.byType(SpacePlayerFace)).dy),
    );
    // The face reads LIVE while its player is at the board.
    expect(
      find.descendant(
        of: find.byType(SpacePlayerFace),
        matching: find.text('LIVE'),
      ),
      findsOneWidget,
    );
    // The line says who is at the board (its words may give way on a
    // narrow card; the whole sentence is always its label).
    final lines = tester.widgetList<DiscoveryCardMeta>(
      find.descendant(of: board, matching: find.byType(DiscoveryCardMeta)),
    );
    expect(lines.map((l) => l.semanticsLabel), ['Carlsen playing now']);
    // At a grid card's width the words that say why stay on the line (the
    // names give way first: "Carlsen · playing now", else "Playing now").
    expect(
      find.descendant(
        of: board,
        matching: find.textContaining(
          RegExp('playing now', caseSensitive: false),
          findRichText: true,
        ),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('each live event\'s card stands over its own boards in the '
      'Events rail and holds at the gutter while they scroll; the events that '
      'are not live stand stacked beside them', (tester) async {
    await _pumpLegacyGroups(
      tester,
      [
        _pin(eventSpaceDraft(_feed[0]), 'e0', 20),
        _pin(eventSpaceDraft(_feed[1]), 'e1', 19),
        _pin(eventSpaceDraft(_feed[2]), 'e2', 18),
        _pin(eventSpaceDraft(_feed[3]), 'e3', 17),
      ],
      liveEvents: ['ev-a', 'ev-b'],
      eventGames: {
        'ev-a': [for (var i = 0; i < 4; i++) _game('a$i', whiteFide: 40 + i)],
        'ev-b': [for (var i = 0; i < 3; i++) _game('b$i', whiteFide: 50 + i)],
      },
    );
    await tester.pump(const Duration(milliseconds: 100));
    final rail = find.byKey(const PageStorageKey<String>('space_rail_events'));
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: rail, matching: find.byType(Scrollable)),
        )
        .position;
    Rect card(String title) => tester.getRect(
      find.ancestor(of: find.text(title), matching: find.byType(EventCard)),
    );
    Rect board(String id) =>
        tester.getRect(find.byKey(ValueKey<String>('space_event_board_$id')));
    final gutter = card('Sinquefield Cup 2026').left;

    // The first live event's boards start under its card.
    expect(board('ev-a_a0').left, closeTo(gutter, 1));
    expect(
      board('ev-a_a0').top,
      greaterThan(card('Sinquefield Cup 2026').bottom),
    );

    // Scrolled into its boards, the card holds at the gutter over them...
    position.jumpTo(board('ev-a_a1').left - gutter + position.pixels);
    await tester.pump();
    expect(card('Sinquefield Cup 2026').left, closeTo(gutter, 0.5));
    expect(board('ev-a_a1').left, closeTo(gutter, 1));
    // ...until the end of its boards carries it off, flush with the last.
    position.jumpTo(board('ev-a_a3').left - gutter + position.pixels);
    await tester.pump();
    expect(
      card('Sinquefield Cup 2026').right,
      closeTo(board('ev-a_a3').right, 1),
    );

    // On to the next live event: its card stands over its own boards.
    position.jumpTo(board('ev-b_b0').left - gutter + position.pixels);
    await tester.pump();
    expect(card('FIDE Grand Swiss 2026').left, closeTo(gutter, 0.5));
    expect(card('Sinquefield Cup 2026').right, lessThan(gutter));

    // The events that are not live close the rail, one over the other.
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final norway = card('Norway Chess 2026');
    final chennai = card('Chennai Grand Masters 2026');
    expect(norway.left, closeTo(chennai.left, 0.5));
    expect(chennai.top, greaterThan(norway.bottom));
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets(
    'followed players sit in the portrait rail without adding cards',
    (tester) async {
      final store = await _pumpSpace(
        tester,
        const [],
        favorites: _Favorites([_follow('Carlsen, Magnus', 1503014, 2837)]),
      );
      expect(_groupTitles(tester), isEmpty);
      expect(find.text('Carlsen'), findsOneWidget);
      expect(store.state.requireValue, isEmpty);
      expect(
        find.text('Add a database or build a smart event using +.'),
        findsNothing,
      );
      expect(find.byType(SpaceSaveToggle), findsNothing);
      await store.add(_folder);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(_groupTitles(tester), isEmpty);
      expect(find.text('Najdorf prep'), findsOneWidget);
      expect(
        find.text('Add a database or build a smart event using +.'),
        findsNothing,
      );
      expect(find.byType(SpaceSaveToggle), findsNothing);
      expect(tester.takeException(), isNull);
      await _drain(tester);
    },
  );

  testWidgets('a saved event is LIVE by the live feed only, never by the '
      'category it was saved with', (tester) async {
    await _pumpSpace(tester, [_pin(eventSpaceDraft(_feed.first), 'e0', 20)]);
    expect(find.text('LIVE'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('space_event_board_'),
      ),
      findsNothing,
    );
    expect(
      spaceEventCardModelFromShortcut(
        eventSpaceDraft(_feed.first),
      ).tourEventCategory,
      TourEventCategory.ongoing,
    );
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('See all is the group at full length, in its own cards; Edit '
      'keeps those cards and circles each one, and Done ends it', (
    tester,
  ) async {
    final events = [
      for (final (i, e) in _feed.take(4).indexed)
        _pin(eventSpaceDraft(e), 'e$i', 20.0 - i),
    ];
    await _openSeeAll(tester, events, SpaceSection.events);
    expect(find.byType(SpaceSectionScreen), findsOneWidget);
    Finder cards() => find.descendant(
      of: find.byType(SpaceSectionScreen),
      matching: find.byType(EventCard),
    );
    expect(cards(), findsNWidgets(4));
    // Reorder is gone: the page offers Edit (and Add).
    expect(find.text('Reorder', findRichText: true), findsNothing);
    expect(find.byType(SpaceEditCheck), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    // The same cards, each behind its circle; nothing selected yet, so
    // Remove waits and Add steps aside for Done.
    expect(cards(), findsNWidgets(4));
    expect(find.byType(SpaceEditCheck), findsNWidgets(4));
    expect(find.text('Remove', findRichText: true), findsOneWidget);
    expect(find.text('Done', findRichText: true), findsOneWidget);
    expect(find.text('Add', findRichText: true), findsNothing);
    // The circles stand in a lane before the cards, whole and on screen.
    for (final e in find.byType(SpaceEditCheck).evaluate()) {
      final check = tester.getRect(find.byWidget(e.widget));
      expect(check.left, greaterThanOrEqualTo(15.5));
      expect(check.width, closeTo(check.height, 0.01));
    }
    final card = tester.getRect(cards().first);
    final check = tester.getRect(find.byType(SpaceEditCheck).first);
    expect(check.right, lessThan(card.left));
    expect(check.center.dy, closeTo(card.center.dy, 1));

    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(find.text('Edit', findRichText: true), findsOneWidget);
    expect(cards(), findsNWidgets(4));
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Edit selects a card with a tap (never opens it); Remove takes '
      'the selected out with one Undo for all of them', (tester) async {
    final events = [
      for (final (i, e) in _feed.take(4).indexed)
        _pin(eventSpaceDraft(e), 'e$i', 20.0 - i),
    ];
    final store = await _openSeeAll(tester, events, SpaceSection.events);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);

    final a = events[1].key;
    final b = events[3].key;
    await tester.tap(find.text(_feed[1].title));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text(_feed[3].title));
    await _settleEdit(tester);
    // Still on See all: a tap in Edit selects, it does not open the event.
    expect(find.byType(SpaceSectionScreen), findsOneWidget);
    expect(_selectedKeys(tester), {a, b});
    expect(find.text('Remove 2', findRichText: true), findsOneWidget);
    // A screen reader hears the card and that it is selected.
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byKey(ValueKey<String>('space_edit_check_$a'))),
      isSemantics(label: _feed[1].title, isSelected: true, isButton: true),
    );
    semantics.dispose();

    // A second tap clears one again.
    await tester.tap(find.text(_feed[3].title));
    await _settleEdit(tester);
    expect(_selectedKeys(tester), {a});
    await tester.tap(find.text(_feed[3].title));
    await _settleEdit(tester);

    await tester.tap(find.byKey(const ValueKey<String>('space_edit_remove')));
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.events), isNot(contains(a)));
    expect(store.keysOf(SpaceSection.events), isNot(contains(b)));
    expect(find.text(_feed[1].title), findsNothing);
    expect(find.text('Removed 2 from My Space'), findsOneWidget);
    // Still in Edit, nothing selected.
    expect(find.byType(SpaceEditCheck), findsNWidgets(2));
    expect(find.text('Remove', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.events).toSet(), {
      for (final e in events) e.key,
    });
    expect(find.byType(SpaceEditCheck), findsNWidgets(4));
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('removing every card ends Edit on the empty group', (
    tester,
  ) async {
    final events = [
      for (final (i, e) in _feed.take(2).indexed)
        _pin(eventSpaceDraft(e), 'e$i', 20.0 - i),
    ];
    final store = await _openSeeAll(tester, events, SpaceSection.events);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    for (final e in _feed.take(2)) {
      await tester.tap(find.text(e.title));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_remove')));
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.events), isEmpty);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(find.text('Done', findRichText: true), findsNothing);
    expect(find.text('Nothing in Events yet'), findsOneWidget);
    await _drain(tester);
  });

  testWidgets('in Edit a hold lifts a card and a drag puts it in a new '
      'place: the others glide aside and the store keeps the order', (
    tester,
  ) async {
    final events = [
      for (final (i, e) in _feed.take(3).indexed)
        _pin(eventSpaceDraft(e), 'e$i', 20.0 - i),
    ];
    final store = await _openSeeAll(tester, events, SpaceSection.events);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);

    final first = find.text(_feed[0].title);
    final second = tester.getRect(
      find.ancestor(
        of: find.text(_feed[1].title),
        matching: find.byType(EventCard),
      ),
    );
    final gesture = await tester.startGesture(tester.getCenter(first));
    // A hold lifts it: its place turns into a socket.
    await tester.pump(kSpaceEditLiftDelay + const Duration(milliseconds: 60));
    expect(
      find.byKey(ValueKey<String>('space_edit_socket_${events[0].key}')),
      findsOneWidget,
    );
    // Carried past the second card's middle.
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(Offset(0, (second.height + 12) / 5));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.events), [
      events[1].key,
      events[0].key,
      events[2].key,
    ]);
    // Landed: no socket left, and the page shows the stored order.
    expect(
      find.byKey(ValueKey<String>('space_edit_socket_${events[0].key}')),
      findsNothing,
    );
    expect(
      tester.getCenter(find.text(_feed[1].title)).dy,
      lessThan(tester.getCenter(find.text(_feed[0].title)).dy),
    );
    // A drag never selects.
    expect(_selectedKeys(tester), isEmpty);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('in grid view Edit keeps two games to a row, and a game '
      'dragged across the row lands in the other column', (tester) async {
    final games = [
      _pin(gameSpaceShortcutDraft(_game('g-1', whiteFide: 21))!, 'g1', 9),
      _pin(gameSpaceShortcutDraft(_game('g-2', whiteFide: 22))!, 'g2', 8),
      _pin(gameSpaceShortcutDraft(_game('g-3', whiteFide: 23))!, 'g3', 7),
    ];
    final store = await _openSeeAll(tester, games, SpaceSection.games);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);

    final cards = find.byType(GridGameCardWrapperWidget);
    expect(cards, findsNWidgets(3));
    expect(find.byType(SpaceEditCheck), findsNWidgets(3));
    final one = tester.getRect(cards.at(0));
    final two = tester.getRect(cards.at(1));
    final three = tester.getRect(cards.at(2));
    expect(two.left, greaterThan(one.right));
    expect(two.top, closeTo(one.top, 0.5));
    expect(three.top, greaterThan(one.bottom));
    // Each card whole inside the screen.
    for (final r in [one, two, three]) {
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(390));
    }

    final gesture = await tester.startGesture(one.center);
    await tester.pump(kSpaceEditLiftDelay + const Duration(milliseconds: 60));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(Offset((two.center.dx - one.center.dx) / 5, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.games), [
      games[1].key,
      games[0].key,
      games[2].key,
    ]);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Players Edit takes a followed player out of My Space only: '
      'never unfollowed, Undo brings the face back, and faces keep their '
      'own order (nothing lifts)', (tester) async {
    final favorites = _Favorites([
      _follow('Carlsen, Magnus', 1503014, 2837),
      _follow('Gukesh D', 46616543, 2787, day: 2),
    ]);
    await _openSeeAll(
      tester,
      const [],
      SpaceSection.players,
      favorites: favorites,
    );
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNWidgets(2));
    // The circle sits on the face's rim, top left, clear of the screen edge.
    final face = tester.getRect(find.byType(SpacePlayerFace).first);
    final check = tester.getRect(find.byType(SpaceEditCheck).first);
    expect(check.left, greaterThan(0));
    expect(check.center.dx, lessThan(face.center.dx));
    expect(check.top, lessThan(face.top + 20));

    // A hold does not lift a face.
    final hold = await tester.startGesture(
      tester.getCenter(find.text('Gukesh')),
    );
    await tester.pump(kSpaceEditLiftDelay + const Duration(milliseconds: 100));
    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('space_edit_socket_'),
      ),
      findsNothing,
    );
    await hold.up();
    await _settleEdit(tester);
    // Held and let go in place, a face is only tapped: selected, and a tap
    // clears it again.
    expect(find.text('Remove 1', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Gukesh'));
    await _settleEdit(tester);
    expect(find.text('Remove', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Carlsen'));
    await _settleEdit(tester);
    expect(find.text('Remove 1', findRichText: true), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_remove')));
    await _settleEdit(tester);
    expect(find.text('Carlsen'), findsNothing);
    expect(find.text('Gukesh'), findsOneWidget);
    expect(favorites.unfollows, 0);
    expect(find.text('Removed from My Space'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await _settleEdit(tester);
    expect(find.text('Carlsen'), findsOneWidget);
    expect(favorites.unfollows, 0);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('a See all page\'s first Edit teaches itself once: Players '
      'start at selecting (they order themselves), Edit works after, and '
      'the next page that reorders still teaches holding', (tester) async {
    final tips = _Tips();
    final favorites = _Favorites([
      _follow('Carlsen, Magnus', 1503014, 2837),
      _follow('Gukesh D', 46616543, 2787, day: 2),
    ]);
    await _openSeeAll(
      tester,
      const [],
      SpaceSection.players,
      favorites: favorites,
      extra: [spaceEditTutorialStoreProvider.overrideWithValue(tips)],
    );
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditTutorial), findsOneWidget);
    expect(tips.playersShownCount, 1);
    // The Players' tips do not retire the whole tips.
    expect(tips.shown, 0);
    final dots = tester.widget<TutorialStepIndicator>(
      find.byType(TutorialStepIndicator),
    );
    expect(dots.totalSteps, 3);
    expect(find.text('Hold to Reorder'), findsNothing);

    final next = find.byKey(const ValueKey<String>('space_edit_tips_next'));
    for (var i = 0; i < 3; i++) {
      await tester.tap(next);
      await _settleEdit(tester);
    }
    await tester.pump(SpaceEditTutorial.fadeOut);
    await _settleEdit(tester);
    expect(find.byType(SpaceEditTutorial), findsNothing);

    // The face takes the tap over its name.
    await tester.tap(find.text('Carlsen'), warnIfMissed: false);
    await _settleEdit(tester);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_remove')));
    await _settleEdit(tester);
    expect(find.text('Carlsen'), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditTutorial), findsNothing);
    expect(tips.playersShownCount, 1);
    expect(tester.takeException(), isNull);
    await _drain(tester);

    // Events reorder: their first Edit teaches the one step the Players'
    // tips left out, alone, and then no more.
    await _openSeeAll(
      tester,
      [_pin(eventSpaceDraft(_feed.first), 'e0', 20)],
      SpaceSection.events,
      extra: [spaceEditTutorialStoreProvider.overrideWithValue(tips)],
    );
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditTutorial), findsOneWidget);
    expect(find.text('Hold to Reorder'), findsOneWidget);
    expect(find.text('Tap to Select'), findsNothing);
    expect(find.byType(TutorialStepIndicator), findsNothing);
    expect(
      find.descendant(of: next, matching: find.text('Got it')),
      findsOneWidget,
    );
    expect(tips.shown, 1);
    await tester.tap(next);
    await tester.pump(SpaceEditTutorial.fadeOut);
    await _settleEdit(tester);
    expect(find.byType(SpaceEditTutorial), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditTutorial), findsNothing);
    expect(tips.shown, 1);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('every See all page offers Edit, and each one circles its own '
      'cards', (tester) async {
    final seed = [
      _pin(eventSpaceDraft(_feed.first), 'e0', 20),
      _pin(gameSpaceShortcutDraft(_game('g-3', whiteFide: 21))!, 'g3', 9),
      _pin(spaceOpeningDraft(targetId: 'C67', name: 'Berlin Defence'), 'o1', 7),
      _folder,
      _link,
      _pin(_smartDraft(2700), 'se1', 1),
    ];
    for (final section in [
      SpaceSection.events,
      SpaceSection.games,
      SpaceSection.openings,
      SpaceSection.library,
      SpaceSection.links,
      SpaceSection.smartEvents,
    ]) {
      await _openSeeAll(tester, seed, section, extra: [_noSmartMembers]);
      await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
      await _settleEdit(tester);
      expect(find.byType(SpaceEditCheck), findsOneWidget, reason: '$section');
      await tester.tap(find.byType(SpaceEditCheck));
      await _settleEdit(tester);
      expect(
        find.text('Remove 1', findRichText: true),
        findsOneWidget,
        reason: '$section',
      );
      expect(tester.takeException(), isNull, reason: '$section');
      await _drain(tester);
    }
  });

  testWidgets('My Prep\'s Openings (the Openings group\'s See all) edits the '
      'same way: select, Remove with Undo, and a hold moves a line', (
    tester,
  ) async {
    final lines = [
      _pin(spaceOpeningDraft(targetId: 'C67', name: 'Berlin Defence'), 'o1', 7),
      _pin(
        spaceOpeningDraft(targetId: 'B90', name: 'Sicilian Najdorf'),
        'o2',
        6,
      ),
      _pin(
        spaceOpeningDraft(
          targetId: 'E97',
          name: "King's Indian, Mar del Plata",
        ),
        'o3',
        5,
      ),
    ];
    final store = await _pumpSpace(
      tester,
      lines,
      mode: GamesListViewMode.gamesCard,
      body: const MyPrepOpeningsPage(),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(SpaceOpeningCard), findsNWidgets(3));
    expect(find.text('Edit', findRichText: true), findsOneWidget);
    expect(find.text('Add', findRichText: true), findsNothing);
    expect(find.bySemanticsLabel('Add an opening'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNWidgets(3));
    expect(find.byType(SpaceOpeningCard), findsNWidgets(3));

    // A hold carries the first line under the second.
    final one = tester.getRect(find.byType(SpaceOpeningCard).at(0));
    final two = tester.getRect(find.byType(SpaceOpeningCard).at(1));
    final gesture = await tester.startGesture(one.center);
    await tester.pump(kSpaceEditLiftDelay + const Duration(milliseconds: 60));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(Offset(0, (two.center.dy - one.center.dy) / 5));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.openings), [
      lines[1].key,
      lines[0].key,
      lines[2].key,
    ]);

    await tester.tap(find.byType(SpaceEditCheck).last);
    await _settleEdit(tester);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_remove')));
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.openings), hasLength(2));
    expect(find.text('Removed from My Space'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.openings), hasLength(3));

    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Edit shows the order See all shows (live events first), a '
      'drag stays in its run, and the page keeps the drop after Done', (
    tester,
  ) async {
    final events = [
      for (final (i, e) in _feed.take(4).indexed)
        _pin(eventSpaceDraft(e), 'e$i', 20.0 - i),
    ];
    // Norway, third in store order, is the one live now.
    final store = await _openSeeAll(
      tester,
      events,
      SpaceSection.events,
      liveEvents: [_feed[2].id],
    );
    final titles = [for (final e in _feed.take(4)) e.title];
    List<String> shown() {
      final ys = {for (final t in titles) t: tester.getCenter(find.text(t)).dy};
      return [...titles]..sort((a, b) => ys[a]!.compareTo(ys[b]!));
    }

    final page = shown();
    expect(page, [titles[2], titles[0], titles[1], titles[3]]);

    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNWidgets(4));
    // Nothing reshuffles as Edit starts.
    expect(shown(), page);

    // The last card, carried all the way up, stops at the top of its run:
    // under the live event, never above it.
    final from = tester.getCenter(find.text(titles[3]));
    final to = tester.getTopLeft(find.text(titles[2])).dy - 60;
    final gesture = await tester.startGesture(from);
    await tester.pump(kSpaceEditLiftDelay + const Duration(milliseconds: 60));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(Offset(0, (to - from.dy) / 12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _settleEdit(tester);
    final dropped = [titles[2], titles[3], titles[0], titles[1]];
    expect(shown(), dropped);
    expect(store.keysOf(SpaceSection.events), [
      events[3].key,
      events[0].key,
      events[1].key,
      events[2].key,
    ]);

    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNothing);
    // The page stands in the order the drop left.
    expect(shown(), dropped);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('a saved game the page can only draw as its row stands last in '
      'Edit too, and moves only among its own kind', (tester) async {
    final lost = SpaceShortcut(
      id: 'lost',
      kind: SpaceShortcutKind.game,
      targetId: 'lost-1',
      title: 'Lost game',
      sortIndex: 30,
      createdAt: DateTime(2026, 9, 20),
    );
    final games = [
      lost,
      _pin(gameSpaceShortcutDraft(_game('g-1', whiteFide: 21))!, 'g1', 9),
      _pin(gameSpaceShortcutDraft(_game('g-2', whiteFide: 22))!, 'g2', 8),
    ];
    final store = await _openSeeAll(
      tester,
      games,
      SpaceSection.games,
      extra: [spaceGameCardProvider.overrideWith((ref, key) async => null)],
    );
    final cards = find.byType(GridGameCardWrapperWidget);
    expect(cards, findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Lost game')).dy,
      greaterThan(tester.getRect(cards.first).bottom),
    );

    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNWidgets(3));
    // Where the page has it: under the cards, as its row.
    final row = tester.getRect(find.text('Lost game'));
    expect(row.top, greaterThan(tester.getRect(cards.first).bottom));

    // Carried above the cards, it comes back to its own run.
    final gesture = await tester.startGesture(row.center);
    await tester.pump(kSpaceEditLiftDelay + const Duration(milliseconds: 60));
    final up = tester.getRect(cards.first).top - row.center.dy;
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, up / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.games), [
      lost.key,
      games[1].key,
      games[2].key,
    ]);
    expect(
      tester.getTopLeft(find.text('Lost game')).dy,
      greaterThan(tester.getRect(cards.first).bottom),
    );
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('grid Edit keeps every card where the page has it, at its '
      'width, its circle on its board; Done sees the circles off in place', (
    tester,
  ) async {
    final games = [
      _pin(gameSpaceShortcutDraft(_game('g-1', whiteFide: 21))!, 'g1', 9),
      _pin(gameSpaceShortcutDraft(_game('g-2', whiteFide: 22))!, 'g2', 8),
      _pin(gameSpaceShortcutDraft(_game('g-3', whiteFide: 23))!, 'g3', 7),
    ];
    await _openSeeAll(tester, games, SpaceSection.games);
    final cards = find.byType(GridGameCardWrapperWidget);
    final page = [for (var i = 0; i < 3; i++) tester.getRect(cards.at(i))];

    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    for (var i = 0; i < 3; i++) {
      expect(tester.getRect(cards.at(i)), rectMoreOrLessEquals(page[i]));
      final check = tester.getRect(
        find.byKey(ValueKey<String>('space_edit_check_${games[i].key}')),
      );
      // On the card's board: inside the card, under its name line, at the
      // board's left, over its top-left square.
      expect(check.left, greaterThan(page[i].left));
      expect(check.top, greaterThan(page[i].top + 16));
      expect(check.right, lessThan(page[i].center.dx));
      expect(check.bottom, lessThan(page[i].center.dy));
      expect(
        check,
        rectMoreOrLessEquals(
          _expectedCheck(
            tester,
            find.byKey(ValueKey<String>('space_edit_game_${games[i].key}')),
          ),
          epsilon: 0.5,
        ),
      );
    }

    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // The header is back at once; the circles go the way they came.
    expect(find.text('Edit', findRichText: true), findsOneWidget);
    expect(find.byType(SpaceEditCheck), findsNWidgets(3));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNothing);
    for (var i = 0; i < 3; i++) {
      expect(tester.getRect(cards.at(i)), rectMoreOrLessEquals(page[i]));
    }
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Edit builds the cards a row at a time as they scroll in, as '
      'See all does', (tester) async {
    final games = [
      for (var i = 0; i < 30; i++)
        _pin(
          gameSpaceShortcutDraft(_game('g-$i', whiteFide: 100 + i))!,
          'g$i',
          60.0 - i,
        ),
    ];
    await _openSeeAll(
      tester,
      games,
      SpaceSection.games,
      mode: GamesListViewMode.chessBoard,
      height: 844,
    );
    Finder built(String key) => find.byKey(
      ValueKey<String>('space_edit_game_$key'),
      skipOffstage: false,
    );
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    final count = [
      for (final g in games)
        if (built(g.key).evaluate().isNotEmpty) g,
    ].length;
    expect(count, greaterThan(0));
    expect(count, lessThan(10));
    expect(built(games.last.key), findsNothing);

    // Scrolled to the end, the last game is built and the first is not.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -30000));
    await _settleEdit(tester);
    expect(built(games.last.key), findsOneWidget);
    expect(built(games.first.key), findsNothing);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Remove shows its Undo at once, before the server has '
      'answered; Undo puts the card back at once, in its place, and its row '
      'is written only once the delete has answered', (tester) async {
    final events = [
      for (final (i, e) in _feed.take(3).indexed)
        _pin(eventSpaceDraft(e), 'e$i', 20.0 - i),
    ];
    final store = _SlowRemoveStore(events);
    await _openSeeAll(tester, events, SpaceSection.events, store: store);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    await tester.tap(find.text(_feed[1].title), warnIfMissed: false);
    await _settleEdit(tester);

    await tester.tap(find.byKey(const ValueKey<String>('space_edit_remove')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.answered, isFalse);
    expect(store.keysOf(SpaceSection.events), isNot(contains(events[1].key)));
    expect(find.text('Removed from My Space'), findsOneWidget);

    // Undo before the server has answered: the card is back at once, in
    // its place, and nothing is written over the delete still on the wire.
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(store.keysOf(SpaceSection.events), [for (final e in events) e.key]);
    expect(find.text(_feed[1].title), findsOneWidget);
    expect(store.serverWrites, isEmpty);
    store.answer();
    await _settleEdit(tester);
    expect(store.serverWrites, [events[1].key]);
    expect(store.keysOf(SpaceSection.events), [for (final e in events) e.key]);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Undo after removing several cards puts every one back in '
      'its own place, in the list and on the page', (tester) async {
    final events = [
      for (final (i, e) in _feed.indexed)
        _pin(eventSpaceDraft(e), 'e$i', 20.0 - i),
    ];
    final store = await _openSeeAll(tester, events, SpaceSection.events);
    final before = store.keysOf(SpaceSection.events);
    List<String> shown() {
      final ys = {
        for (final e in _feed) e.title: tester.getCenter(find.text(e.title)).dy,
      };
      return [for (final e in _feed) e.title]
        ..sort((a, b) => ys[a]!.compareTo(ys[b]!));
    }

    final page = shown();
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    // The first, the middle and the last.
    for (final i in [0, 2, 4]) {
      await tester.tap(find.text(_feed[i].title), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await _settleEdit(tester);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_remove')));
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.events), [before[1], before[3]]);

    await tester.tap(find.text('Undo'));
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.events), before);
    expect(shown(), page);

    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    expect(shown(), page);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('board view Edit keeps every game and line at its width and '
      'in its place, each circle covering its board\'s top-left square', (
    tester,
  ) async {
    final games = [
      _pin(gameSpaceShortcutDraft(_game('g-1', whiteFide: 21))!, 'g1', 9),
      _pin(gameSpaceShortcutDraft(_game('g-2', whiteFide: 22))!, 'g2', 8),
      _pin(gameSpaceShortcutDraft(_game('g-3', whiteFide: 23))!, 'g3', 7),
    ];
    await _openSeeAll(
      tester,
      games,
      SpaceSection.games,
      mode: GamesListViewMode.chessBoard,
    );
    final cards = find.byType(GameCardWrapperWidget);
    expect(cards, findsNWidgets(3));
    final page = [for (var i = 0; i < 3; i++) tester.getRect(cards.at(i))];

    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNWidgets(3));
    for (var i = 0; i < 3; i++) {
      // Nothing shrinks and nothing moves.
      expect(tester.getRect(cards.at(i)), rectMoreOrLessEquals(page[i]));
      final card = find.byKey(
        ValueKey<String>('space_edit_game_${games[i].key}'),
      );
      final check = tester.getRect(
        find.byKey(ValueKey<String>('space_edit_check_${games[i].key}')),
      );
      final expected = _expectedCheck(tester, card);
      expect(check, rectMoreOrLessEquals(expected, epsilon: 0.5));
      // One square, whole: the board's own eighth, inside the card.
      final board = spaceEditBoardIn(tester.renderObject<RenderBox>(card))!;
      expect(check.width, closeTo(board.width / 8, 0.5));
      expect(check.left, greaterThan(page[i].left));
    }
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    for (var i = 0; i < 3; i++) {
      expect(tester.getRect(cards.at(i)), rectMoreOrLessEquals(page[i]));
    }
    expect(tester.takeException(), isNull);
    await _drain(tester);

    // Opening event rows use the same selection lane as other event rows.
    final lines = [
      _pin(spaceOpeningDraft(targetId: 'C67', name: 'Berlin Defence'), 'o1', 7),
      _pin(
        spaceOpeningDraft(targetId: 'B90', name: 'Sicilian Najdorf'),
        'o2',
        6,
      ),
    ];
    await _pumpSpace(
      tester,
      lines,
      mode: GamesListViewMode.chessBoard,
      body: const MyPrepOpeningsPage(),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final openings = find.byType(SpaceOpeningCard);
    final list = [for (var i = 0; i < 2; i++) tester.getRect(openings.at(i))];
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    for (var i = 0; i < 2; i++) {
      final card = tester.getRect(openings.at(i));
      expect(card.top, closeTo(list[i].top, 0.5));
      expect(card.left, closeTo(list[i].left + kSpaceEditLane, 0.5));
      expect(card.right, closeTo(list[i].right, 0.5));
      final check = tester.getRect(
        find.byKey(ValueKey<String>('space_edit_check_${lines[i].key}')),
      );
      expect(check.right, lessThanOrEqualTo(card.left));
      expect(check.center.dy, inInclusiveRange(card.top, card.bottom));
    }
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Done brings Events See all back where the reader was, though '
      'Edit (without the live boards) is far shorter', (tester) async {
    final events = [
      for (var i = 0; i < 8; i++)
        _event('ev-n$i', 'Event number $i', TourEventCategory.live),
    ];
    final pins = [
      for (final (i, e) in events.indexed)
        _pin(eventSpaceDraft(e), 'n$i', 40.0 - i),
    ];
    await _openSeeAll(
      tester,
      pins,
      SpaceSection.events,
      height: 844,
      liveEvents: [for (final e in events) e.id],
      eventGames: {
        for (final (i, e) in events.indexed)
          e.id: [
            for (var j = 0; j < 4; j++)
              _game('g-$i-$j', whiteFide: 1000 + 10 * i + j),
          ],
      },
    );
    final page = find.byType(SpaceGroupPage);
    await tester.drag(page, const Offset(0, -1500));
    await _settleEdit(tester);
    final before = _listOf(tester, page).pixels;
    expect(before, greaterThan(1000));

    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    final edit = _listOf(tester, find.byType(SpaceGroupEdit));
    // Edit opens as near the reader's place as it reaches, at rest.
    expect(edit.pixels, lessThanOrEqualTo(edit.maxScrollExtent));

    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(
      _listOf(tester, find.byType(SpaceGroupPage)).pixels,
      closeTo(before, 1),
    );
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('a group Edit lays out as its page opens where the reader is, '
      'and Done leaves the page where the reader left Edit', (tester) async {
    final games = [
      for (var i = 0; i < 30; i++)
        _pin(
          gameSpaceShortcutDraft(_game('g-$i', whiteFide: 100 + i))!,
          'g$i',
          60.0 - i,
        ),
    ];
    await _openSeeAll(
      tester,
      games,
      SpaceSection.games,
      mode: GamesListViewMode.chessBoard,
      height: 844,
    );
    final page = find.byType(SpaceGroupPage);
    await tester.drag(page, const Offset(0, -2400));
    await _settleEdit(tester);
    final before = _listOf(tester, page).pixels;
    expect(before, greaterThan(1500));

    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    final edit = find.byType(SpaceGroupEdit);
    expect(_listOf(tester, edit).pixels, closeTo(before, 1));

    await tester.drag(edit, const Offset(0, 900));
    await _settleEdit(tester);
    final left = _listOf(tester, edit).pixels;
    expect(left, lessThan(before - 500));

    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    expect(
      _listOf(tester, find.byType(SpaceGroupPage)).pixels,
      closeTo(left, 1),
    );
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('My Prep\'s count, Remove and Done stay put while Edit '
      'scrolls, so a line far down is selected and removed from there', (
    tester,
  ) async {
    const codes = ['C67', 'B90', 'E97', 'C42', 'D37', 'B12', 'C65', 'B33'];
    final lines = [
      for (final (i, c) in codes.indexed)
        _pin(spaceOpeningDraft(targetId: c, name: 'Line $c'), 'o$i', 20.0 - i),
    ];
    final store = await _pumpSpace(
      tester,
      lines,
      mode: GamesListViewMode.chessBoard,
      height: 844,
      body: const MyPrepOpeningsPage(),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    final done = tester.getRect(
      find.byKey(const ValueKey<String>('space_edit_done')),
    );
    final edit = find.byType(SpaceGroupEdit);
    await tester.drag(edit, const Offset(0, -2000));
    await _settleEdit(tester);
    final position = _listOf(tester, edit);
    for (var i = 0; i < 30 && position.isScrollingNotifier.value; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    // Event-style opening rows are compact even when games use board view.
    // Prove the list reaches its end without assuming full-board row heights.
    expect(position.maxScrollExtent, greaterThan(0));
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
    expect(
      tester.getRect(find.byKey(const ValueKey<String>('space_edit_done'))),
      done,
    );

    // A line down there, selected and removed without scrolling back.
    final far = lines[6].key;
    await tester.tap(find.byKey(ValueKey<String>('space_edit_check_$far')));
    await _settleEdit(tester);
    expect(find.text('Remove 1', findRichText: true), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_remove')));
    await _settleEdit(tester);
    expect(store.keysOf(SpaceSection.openings), isNot(contains(far)));
    final left = _listOf(tester, edit).pixels;

    // Done leaves the lines where the reader left Edit.
    await tester.tap(find.byKey(const ValueKey<String>('space_edit_done')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(
      _listOf(tester, find.byType(MyPrepOpeningsPage)).pixels,
      closeTo(left, 1),
    );
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('a line\'s name keeps its descenders at 1.3x text on a small '
      'phone, in its grid card and in Edit', (tester) async {
    final lines = [
      _pin(
        spaceOpeningDraft(
          targetId: 'E97',
          name: "King's Indian, Mar del Plata",
        ),
        'o1',
        7,
      ),
      _pin(
        spaceOpeningDraft(targetId: 'B90', name: 'Sicilian Najdorf'),
        'o2',
        6,
      ),
    ];
    await _pumpSpace(
      tester,
      lines,
      screen: const Size(320, 568),
      textScale: 1.3,
      body: const MyPrepOpeningsPage(),
    );
    await tester.pump(const Duration(milliseconds: 100));
    void whole() {
      for (final name in ["King's Indian, Mar del Plata", 'Sicilian Najdorf']) {
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byType(SpaceOpeningCard),
            matching: find.text(name),
          ),
        );
        expect(
          text.size.height,
          greaterThanOrEqualTo(
            text.getMaxIntrinsicHeight(text.size.width) - 0.01,
          ),
          reason: '$name is cut',
        );
      }
    }

    whole();
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    whole();
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('back in Edit ends Edit first; back again leaves the page', (
    tester,
  ) async {
    final events = [
      for (final (i, e) in _feed.take(2).indexed)
        _pin(eventSpaceDraft(e), 'e$i', 20.0 - i),
    ];
    await _openSeeAll(tester, events, SpaceSection.events);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    await tester.tap(find.text(_feed[0].title), warnIfMissed: false);
    await _settleEdit(tester);

    // The system back (the route's maybePop, as Android's back runs it).
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await _settleEdit(tester);
    expect(find.byType(SpaceSectionScreen), findsOneWidget);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(find.text('Edit', findRichText: true), findsOneWidget);

    await navigator.maybePop();
    await _settleEdit(tester);
    expect(find.byType(SpaceSectionScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('back in My Prep\'s Openings Edit ends Edit, the page stays', (
    tester,
  ) async {
    final lines = [
      _pin(spaceOpeningDraft(targetId: 'C67', name: 'Berlin Defence'), 'o1', 7),
      _pin(
        spaceOpeningDraft(targetId: 'B90', name: 'Sicilian Najdorf'),
        'o2',
        6,
      ),
    ];
    await _pumpSpace(tester, lines, body: const MyPrepOpeningsPage());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SpaceEditCheck), findsNWidgets(2));

    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await _settleEdit(tester);
    expect(find.byType(MyPrepOpeningsPage), findsOneWidget);
    expect(find.byType(SpaceEditCheck), findsNothing);
    expect(find.text('Edit', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('My Space events never show favorite stars, and Edit hides '
      'the open chevrons on events and saved rows', (tester) async {
    final seed = [
      _pin(eventSpaceDraft(_feed[0]), 'e0', 20),
      _pin(eventSpaceDraft(_feed[1]), 'e1', 19),
      _folder,
    ];
    Finder stars() => find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_StarWidget',
    );
    Finder chevrons() => find.descendant(
      of: find.byType(SpaceSectionScreen),
      matching: find.byIcon(Icons.chevron_right_rounded),
    );

    await _openSeeAll(tester, seed, SpaceSection.events);
    expect(stars(), findsNothing);
    expect(chevrons(), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(stars(), findsNothing);
    expect(chevrons(), findsNothing);
    await _drain(tester);

    await _openSeeAll(tester, seed, SpaceSection.library);
    expect(chevrons(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(chevrons(), findsNothing);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('a My Space smart event ends in its push star, not the chevron, '
      'on the home and its See all; Edit hides it (Trello #1411)', (
    tester,
  ) async {
    final smart = _pin(_smartDraft(2700), 'se1', 1);
    final collection = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.collection,
        targetId: 'c',
        title: 'Annotated games',
        params: {
          'slug': 'annotated-games',
          'collectionKind': 'event',
          'gameCount': 12,
        },
      ),
      'c',
      2,
    );
    final seed = [smart];
    Finder chevrons(Finder of) => find.descendant(
      of: of,
      matching: find.byIcon(Icons.chevron_right_rounded),
    );
    final card = find.byKey(ValueKey<String>('space_smart_${smart.key}'));

    await _pumpSpace(
      tester,
      [smart, collection],
      withAddFab: true,
      extra: [
        _noSmartMembers,
        collectionsProvider.overrideWith((ref) async => []),
      ],
    );
    await tester.pump(const Duration(milliseconds: 100));
    final homeStar = find.descendant(
      of: card,
      matching: find.byType(SmartEventStar),
    );
    expect(homeStar, findsOneWidget);
    expect(chevrons(card), findsNothing);
    double starOpacity() => tester
        .widget<Opacity>(
          find.ancestor(of: homeStar, matching: find.byType(Opacity)).first,
        )
        .opacity;
    expect(starOpacity(), 1);
    // A collection's star is its favorite, which My Space never changes: its
    // card ends in a chevron (38.4.0).
    expect(
      find.descendant(
        of: find.byType(CollectionCard),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_CollectionStar',
        ),
      ),
      findsNothing,
    );
    expect(chevrons(find.byType(CollectionCard)), findsOneWidget);

    // The home's Edit hides the star where it stands: it fades out and
    // takes no taps, and the card keeps its size, so nothing on it moves.
    final rest = tester.getRect(card);
    await _openHomeEdit(tester);
    expect(homeStar, findsOneWidget);
    expect(starOpacity(), 0);
    expect(tester.getRect(card), rest);
    await _saveHomeEdit(tester);
    expect(starOpacity(), 1);
    await _drain(tester);

    await _openSeeAll(
      tester,
      seed,
      SpaceSection.smartEvents,
      extra: [_noSmartMembers],
    );
    final page = find.byType(SpaceSectionScreen);
    expect(
      find.descendant(of: page, matching: find.byType(SmartEventStar)),
      findsOneWidget,
    );
    expect(chevrons(page), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('space_edit')));
    await _settleEdit(tester);
    expect(find.byType(SmartEventStar), findsNothing);
    expect(chevrons(page), findsNothing);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Smart events are one sideways rail like every other group: '
      'the next card peeks, and the rail loads ten at a time', (tester) async {
    final smart = [
      for (var i = 0; i < 12; i++)
        _pin(_smartDraft(2000 + 100 * i), 'se$i', 30.0 - i),
    ];
    await _pumpLegacyGroups(
      tester,
      smart,
      extra: [_noSmartMembers],
      height: 1600,
    );
    await tester.pump(const Duration(milliseconds: 100));
    final rail = find.byKey(
      const PageStorageKey<String>('space_rail_smart_events'),
    );
    expect(rail, findsOneWidget);
    final scrollable = tester.widget<ListView>(rail);
    expect(scrollable.scrollDirection, Axis.horizontal);
    final cards = find.descendant(
      of: rail,
      matching: find.byType(SmartEventCard),
    );
    expect(cards, findsWidgets);
    // Every card the same size, and the second peeking at the edge.
    final first = tester.getRect(cards.at(0));
    final second = tester.getRect(cards.at(1));
    expect(second.size.height, closeTo(first.size.height, 0.5));
    expect(second.width, closeTo(first.width, 0.5));
    expect(first.left, closeTo(16, 1));
    expect(second.left, lessThan(390));
    expect(second.right, greaterThan(390));

    // Ten a page, then the next as the rail nears its end.
    final state = tester.state<ScrollableState>(
      find.descendant(of: rail, matching: find.byType(Scrollable)),
    );
    for (var i = 0; i < 20; i++) {
      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      find.byKey(ValueKey<String>('space_smart_${smart.last.key}')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets(
    'empty Smart Event removal confirms, cancel keeps it and Undo restores it',
    (tester) async {
      final smart = _pin(_smartDraft(2700), 'se-empty', 1);
      final store = await _pumpSpace(tester, [smart], extra: [_noSmartMembers]);
      final card = find.byKey(ValueKey<String>('space_smart_${smart.key}'));
      await tester.longPress(card);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Remove from My Space'));
      await _settleEdit(tester);
      expect(find.text('Remove Smart Event?'), findsOneWidget);
      expect(store.state.requireValue, [smart]);
      await tester.tap(find.text('Cancel'));
      await _settleEdit(tester);
      expect(store.state.requireValue, [smart]);
      await tester.longPress(card);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Remove from My Space'));
      await _settleEdit(tester);
      await tester.tap(find.text('Remove'));
      await _settleEdit(tester);
      expect(store.state.requireValue, isEmpty);
      await tester.tap(find.text('Undo'));
      await _settleEdit(tester);
      expect(store.state.requireValue, [smart]);
      expect(tester.takeException(), isNull);
      await _drain(tester);
    },
  );

  testWidgets(
    'empty Smart Events page has a centered standard action button that opens the builder',
    (tester) async {
      await _openSeeAll(
        tester,
        [],
        SpaceSection.smartEvents,
        height: 844,
        extra: [_noSmartMembers, _subscribed],
      );
      final add = find.byKey(const ValueKey('smart_events_empty_add'));
      expect(add, findsOneWidget);
      expect(find.text('Nothing in Smart Events yet'), findsNothing);
      final rect = tester.getRect(add);
      expect(tester.widget(add), isA<AppButton>());
      expect(rect.height, closeTo(52.h, 0.5));
      expect(find.text('Create Smart Event'), findsOneWidget);
      expect(rect.width, lessThanOrEqualTo(360.w));
      expect(rect.center.dx, closeTo(195, 0.5));
      expect(
        tester.takeException(),
        isNull,
        reason: 'button layout before opening builder',
      );
      await tester.tap(add);
      await _settleEdit(tester);
      expect(find.text('Build a Smart Event'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _drain(tester);
    },
  );

  testWidgets('every saved card on the home presses as an event card does '
      '(0.96), and holds into the shared focus menu', (tester) async {
    final smart = _pin(_smartDraft(2700), 'se1', 3);
    final collection = _pin(
      SpaceShortcut.draft(
        kind: SpaceShortcutKind.collection,
        targetId: 'c',
        title: 'Annotated games',
        params: {
          'slug': 'annotated-games',
          'collectionKind': 'event',
          'gameCount': 12,
        },
      ),
      'c',
      2,
    );
    await _pumpSpace(
      tester,
      [_pin(eventSpaceDraft(_feed[0]), 'e0', 20), smart, collection, _folder],
      extra: [
        _noSmartMembers,
        collectionsProvider.overrideWith((ref) async => []),
      ],
    );
    await tester.pump(const Duration(milliseconds: 100));
    for (final card in [
      find.byType(EventCard),
      find.byType(SmartEventCard),
      find.byType(CollectionCard),
      find.byType(SpaceSavedRow).last,
      find.byKey(const ValueKey<String>('my_space_likes_card')),
    ]) {
      expect(card, findsWidgets, reason: '$card');
      final press = tester.widget<TappableScale>(
        find.descendant(of: card, matching: find.byType(TappableScale)).first,
      );
      expect(press.scaleDown, 0.96, reason: '$card');
    }
    // The page's own cards hold into the same menu as the saved ones.
    for (final key in ['my_space_my_prep_tile', 'my_space_library_tile']) {
      expect(
        find.ancestor(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(CardContextMenu),
        ),
        findsOneWidget,
        reason: key,
      );
    }
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('holding a saved row offers Remove from My Space, and takes '
      'it out', (tester) async {
    await _pumpSpace(tester, [_folder]);

    await tester.longPress(find.text('Najdorf prep'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Remove from My Space'), findsOneWidget);
    // A Library database opens with a tap alone: its menu has no Open row
    // there, so none here either.
    expect(find.text('Open'), findsNothing);
    expect(find.text('Open database'), findsNothing);
    await tester.tap(find.text('Remove from My Space'));
    // The menu lets go of its lifted copy, then the row leaves.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Najdorf prep'), findsNothing);
    expect(
      find.text('Add a database or build a smart event using +.'),
      findsNothing,
    );
    await _drain(tester);
  });

  testWidgets('Players are the followed players by default, the most '
      'recently visited first, the rest in Favorites\' order', (tester) async {
    await _pumpLegacyGroups(
      tester,
      const [],
      favorites: _Favorites([
        _follow('Carlsen, Magnus', 1503014, 2837),
        _follow('Gukesh D', 46616543, 2787, day: 2),
        _follow('Praggnanandhaa R', 25059530, 2767, day: 3),
      ]),
      visits: {
        spacePlayerIdentity(fideId: 46616543, name: 'Gukesh D'): DateTime(
          2026,
          9,
          25,
          10,
        ).millisecondsSinceEpoch,
      },
    );

    // Nothing pinned, yet the group stands, counting the faces it shows.
    expect(_groupTitles(tester), ['Players']);
    expect(find.bySemanticsLabel('Players, 3'), findsOneWidget);
    double x(String name) => tester.getTopLeft(find.text(name)).dx;
    expect(x('Gukesh'), lessThan(x('Carlsen')));
    expect(x('Carlsen'), lessThan(x('Praggnanandhaa')));
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('Remove from My Space hides a followed player here and never '
      'unfollows; Undo brings the face back', (tester) async {
    final favorites = _Favorites([
      _follow('Carlsen, Magnus', 1503014, 2837),
      _follow('Gukesh D', 46616543, 2787, day: 2),
    ]);
    await _pumpLegacyGroups(tester, const [], favorites: favorites);
    expect(find.text('Carlsen'), findsOneWidget);

    await tester.longPress(find.text('Carlsen'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Remove from My Space'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Carlsen'), findsNothing);
    expect(find.bySemanticsLabel('Players, 1'), findsOneWidget);
    // The follow stands untouched.
    expect(favorites.unfollows, 0);
    expect(favorites.state.valueOrNull, hasLength(2));

    expect(find.text('Removed from My Space'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Carlsen'), findsOneWidget);
    expect(favorites.unfollows, 0);
    await _drain(tester);
  });

  testWidgets('opening a face records the visit, and the player leads the '
      'row when the user comes back', (tester) async {
    await _pumpLegacyGroups(
      tester,
      const [],
      favorites: _Favorites([
        _follow('Carlsen, Magnus', 1503014, 2837),
        _follow('Gukesh D', 46616543, 2787, day: 2),
        _follow('Praggnanandhaa R', 25059530, 2767, day: 3),
      ]),
    );
    double x(String name) => tester.getTopLeft(find.text(name)).dx;
    expect(x('Carlsen'), lessThan(x('Praggnanandhaa')));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(_LegacySpaceGroups)),
    );
    final pragg = spacePlayerIdentity(
      fideId: 25059530,
      name: 'Praggnanandhaa R',
    );
    expect(container.read(spacePlayerVisitsProvider), isEmpty);

    await tester.tap(find.text('Praggnanandhaa'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PlayerProfileScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(container.read(spacePlayerVisitsProvider).keys, [pragg]);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(x('Praggnanandhaa'), lessThan(x('Carlsen')));
    await _drain(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every group heads the same way, and its name opens what its '
      'See all opens: the See all page, or My Prep on its Openings tab for '
      'Openings', (tester) async {
    await _pumpLegacyGroups(tester, [
      _pin(eventSpaceDraft(_feed.first), 'e0', 20),
      _pin(spaceOpeningDraft(targetId: 'C67', name: 'Berlin Defence'), 'o', 6),
      _folder,
    ]);
    expect(_groupTitles(tester), ['Events', 'Openings', 'Library']);
    // See all on every group, even one that shows everything it holds.
    final seeAll = find.textContaining('See all', findRichText: true);
    expect(seeAll, findsNWidgets(3));
    final styles = {
      for (final e in seeAll.evaluate()) (e.widget as RichText).text.style,
    };
    expect(styles, hasLength(1), reason: 'one See all, identical everywhere');

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    Future<void> settleRoute() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // The name is a node of its own, just the name's line (never the whole
    // group as one button).
    final eventsTitle = find.bySemanticsLabel('Events, 1');
    expect(
      tester.getRect(eventsTitle).height,
      lessThan(
        tester.getSize(find.byType(SpaceDatabaseGroupView).first).height,
      ),
    );
    expect(
      tester
          .getRect(eventsTitle)
          .contains(tester.getCenter(find.text('Events'))),
      isTrue,
    );
    await tester.tap(eventsTitle);
    await settleRoute();
    expect(
      tester
          .widget<SpaceSectionScreen>(find.byType(SpaceSectionScreen))
          .section,
      SpaceSection.events,
    );
    navigator.pop();
    await settleRoute();

    for (final target in [
      find.bySemanticsLabel('Openings, 1'),
      find.bySemanticsLabel('See all 1 Openings'),
    ]) {
      await tester.tap(target);
      await settleRoute();
      expect(find.byType(MyPrepOpeningsScreen), findsOneWidget);
      expect(find.byType(SpaceSectionScreen), findsNothing);
      navigator.pop();
      await settleRoute();
    }
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  for (final mode in GamesListViewMode.values) {
    testWidgets('inside every rail every game is the viewer\'s ${mode.name} '
        'card: live event boards, saved games, saved lines and the games '
        'followed players are playing', (tester) async {
      await _pumpLegacyGroups(
        tester,
        [
          _pin(eventSpaceDraft(_feed.first), 'e0', 20),
          _pin(gameSpaceShortcutDraft(_game('g-3', whiteFide: 21))!, 'g3', 9),
          _pin(gameSpaceShortcutDraft(_game('g-4', whiteFide: 22))!, 'g4', 8),
          _pin(
            spaceOpeningDraft(targetId: 'C67', name: 'Berlin Defence'),
            'o1',
            7,
          ),
          _pin(
            spaceOpeningDraft(targetId: 'B90', name: 'Sicilian Najdorf'),
            'o2',
            6,
          ),
        ],
        liveEvents: ['ev-a'],
        eventGames: {
          'ev-a': [
            _game('g-1', whiteFide: 11),
            _game('g-2', whiteFide: 12, blackFide: 13),
          ],
        },
        favorites: _Favorites([_follow('Carlsen, Magnus', 1503014, 2837)]),
        playerGames: [_game('p-1', whiteFide: 1503014, blackFide: 31)],
        mode: mode,
        height: 6000,
      );
      await tester.pump(const Duration(milliseconds: 100));
      final phoneGrid = 390 / 2 - 24;
      Finder rail(String storageId) =>
          find.byKey(PageStorageKey<String>('space_rail_$storageId'));

      for (final (id, count) in [
        ('events', 2),
        ('games', 2),
        ('players_live', 1),
      ]) {
        final grid = find.descendant(
          of: rail(id),
          matching: find.byType(GridGameCardWrapperWidget),
        );
        final cards = tester.widgetList<GameCardWrapperWidget>(
          find.descendant(
            of: rail(id),
            matching: find.byType(GameCardWrapperWidget),
          ),
        );
        switch (mode) {
          case GamesListViewMode.chessBoardGrid:
            expect(grid, findsNWidgets(count), reason: id);
            expect(cards, isEmpty, reason: id);
            // Games that all fit whole stand at the width the grid card
            // has in Discovery.
            for (final e in grid.evaluate()) {
              expect(
                tester.getSize(find.byWidget(e.widget)).width,
                closeTo(phoneGrid, 0.5),
                reason: id,
              );
            }
          case GamesListViewMode.gamesCard:
            expect(grid, findsNothing, reason: id);
            expect(cards, hasLength(count), reason: id);
            expect(cards.every((c) => !c.isChessBoardVisible), isTrue);
          case GamesListViewMode.chessBoard:
            expect(grid, findsNothing, reason: id);
            expect(cards, hasLength(count), reason: id);
            expect(cards.every((c) => c.isChessBoardVisible), isTrue);
        }
      }

      // A saved line lays its position out the same way.
      final lines = find.descendant(
        of: rail('openings'),
        matching: find.byType(SpaceOpeningCard),
      );
      expect(lines, findsNWidgets(2));
      final line = tester.getSize(lines.first);
      // Openings keep their core board in a wide event row in every view.
      expect(line.width, greaterThan(phoneGrid + 60));
      expect(line.height, lessThan(line.width / 2));
      expect(tester.takeException(), isNull);
      await _drain(tester);
    });
  }

  testWidgets('a group loads its next page as its rail nears the end: '
      'followed players sixteen at a time, saved lines ten', (tester) async {
    final favorites = [
      for (var i = 0; i < 25; i++)
        _follow('Player $i, Test', 900000 + i, 2600 + i, day: 1 + i % 27),
    ];
    await _pumpLegacyGroups(
      tester,
      [
        for (var i = 0; i < 23; i++)
          _pin(
            spaceOpeningDraft(targetId: 'A${10 + i}', name: 'Line $i'),
            'o$i',
            100.0 - i,
          ),
      ],
      favorites: _Favorites(favorites),
      height: 3000,
    );
    SpaceRail railOf(String id) => tester.widget<SpaceRail>(
      find.byWidgetPredicate((w) => w is SpaceRail && w.storageId == id),
    );
    ScrollPosition positionOf(String id) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(PageStorageKey<String>('space_rail_$id')),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    Future<void> toEnd(String id) async {
      final position = positionOf(id);
      position.jumpTo(position.maxScrollExtent);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    // The first page only, and the count still names them all.
    expect(railOf('players').items, hasLength(kSpacePlayersRailPage));
    expect(railOf('players').hasMore, isTrue);
    expect(find.bySemanticsLabel('Players, 25'), findsOneWidget);
    expect(railOf('openings').items, hasLength(kSpaceRailPage));

    // A third of the way along: nothing more yet.
    final start = positionOf('players');
    start.jumpTo(start.maxScrollExtent / 3);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(railOf('players').items, hasLength(kSpacePlayersRailPage));

    // Near the end: the next page, and the last.
    await toEnd('players');
    expect(railOf('players').items, hasLength(25));
    expect(railOf('players').hasMore, isFalse);

    await toEnd('openings');
    expect(railOf('openings').items, hasLength(2 * kSpaceRailPage));
    await toEnd('openings');
    expect(railOf('openings').items, hasLength(23));
    expect(railOf('openings').hasMore, isFalse);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  for (final light in [false, true]) {
    testWidgets('the page reads in ${light ? 'light' : 'dark'} mode', (
      tester,
    ) async {
      await _pumpSpace(tester, [
        _folder,
        _player,
      ], theme: light ? AppTheme.lightTheme : AppTheme.darkTheme);
      final colors = light ? AppColors.light : AppColors.dark;
      final title = tester.widget<Text>(find.text('Najdorf prep').first);
      expect(title.style!.color, colors.textPrimary);
      expectNoContrastMisses(
        auditTextContrast(tester, fallbackGround: colors.background),
        where: 'MySpaceView',
      );
      expect(tester.takeException(), isNull);
      await _drain(tester);
    });
  }
}
