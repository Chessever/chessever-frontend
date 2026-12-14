import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/screens/library/widgets/library_game_card.dart';
import 'package:chessever2/screens/library/widgets/swipe_action_card.dart';
import 'package:chessever2/screens/player_profile/widgets/player_games_event_section.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/revenue_cat_service/offline_premium_cache.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever2/screens/favorites/rankings/ranking_filters.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/my_prep_home_screen.dart';
import 'package:chessever2/screens/my_prep/library/prep_library.dart';
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/screens/my_prep/prep_actions.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart';
import 'package:chessever2/screens/my_prep/prep_sources_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_known_accounts_provider.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/services/prep_index.dart';
import 'package:chessever2/services/game_tree/game_tree_builder.dart';
import 'package:chessever2/services/game_tree/game_tree_codec.dart';
import 'package:chessever2/screens/my_prep/services/prep_pgn_player.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/services/prep_watch.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_overview_tab.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_trees_tab.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_account_switch.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_accounts_menu.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart'
    show PrepSourceTabs, managePlayerProfileSources;
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_dialogs.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_profile_card.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_import_dialog.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/game_filter/game_filter_dialog.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/widgets/game_tree/build_tree_button.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filter_dialog.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filter_popup.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_identity.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_source_picker.dart';
import 'package:chessever2/screens/player_profile/widgets/player_games_toolbar.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/player_profile/player_online_profile_stats.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_watch_star.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:chessever2/widgets/card_context_menu.dart'
    show CardActionButton, CardMoreButton;
import 'package:chessever2/widgets/figma_player_card.dart';
import 'package:chessever2/widgets/ink_fab.dart' show InkFabStack;
import 'package:chessever2/widgets/popover_add_fab.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:chessever2/widgets/scroll_chrome.dart' show SlidingFabs;
import 'package:chessever2/widgets/scroll_to_top_button.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show
        SearchCountBadge,
        SearchFieldFill,
        SearchHeaderMetrics,
        SearchModeHeader;
import 'package:chessever2/widgets/quick_list_toggles.dart'
    show BoardViewToggleButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:smooth_sheets/smooth_sheets.dart';
import 'package:dio/dio.dart';

import 'my_prep_sources_test.dart' show databasePlayer, sourceGame;
import 'support/offline_premium_fakes.dart';
import 'fixtures/duo_window_matrix.dart';
import 'support/signed_in_auth.dart';

class _PickerRepository extends PrepRepository {
  _PickerRepository()
    : super(
        GamebaseRepository(
          Dio(),
          baseUrl: 'https://example.test',
          apiKey: 'fixture',
        ),
      );
  @override
  Future<List<GamebasePlayer>> searchPlayers(String query) async =>
      query == 'unlisted'
      ? []
      : [databasePlayer.copyWith(fideId: query == '1503014' ? query : '0')];
  @override
  Future<PrepAccount> lookup(PrepSource source, String username) async =>
      PrepAccount(
        source: source,
        username: username,
        displayName: 'Club Player',
        ratings: const {'bullet': 1800, 'rapid': 2000, 'blitz': 1900},
      );

  bool deferSync = false;
  int syncCalls = 0;

  /// What every download throws while set, as a dropped connection would.
  PrepException? syncFailure;

  /// Holds every download until completed, so overlap can be seen.
  Completer<void>? syncGate;

  /// Usernames in the order their downloads started.
  final synced = <String>[];
  final syncStarted = Completer<void>();
  @override
  Future<PrepAccount> sync(
    PrepAccount account, {
    bool forceRefresh = false,
    bool frequent = false,
    PrepProgress? onProgress,
    CancelToken? cancelToken,
    bool reinstall = false,
  PrepStreamResume? resume,
  void Function(PrepStreamCommit commit)? onBatch,
  }) async {
    syncCalls++;
    synced.add(account.username);
    if (syncGate case final gate?) await gate.future;
    if (syncFailure case final failure?) throw failure;
    if (deferSync) {
      syncStarted.complete();
      throw await cancelToken!.whenCancel;
    }
    return account;
  }
}

class _RankingRepository implements ChessPlayerRepository {
  @override
  Future<List<ChessPlayer>> getRankedPlayers({
    required RankingFilters filters,
    String? countryCode,
    String searchQuery = '',
    int limit = 30,
    int offset = 0,
    DateTime? now,
  }) async => offset > 0
      ? []
      : const [
          ChessPlayer(
            fideid: 1503014,
            name: 'Carlsen, Magnus',
            title: 'GM',
            rating: 2823,
            country: 'NOR',
          ),
          ChessPlayer(fideid: 99, name: 'Unknown, Handle', rating: 2600),
        ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The players the reader follows in Favorites, newest first.
class _Follows extends FavoritePlayersNotifierNew {
  _Follows(this.seed);
  final List<FavoritePlayer> seed;

  @override
  Future<List<FavoritePlayer>> build() async => seed;
}

class _SpaceShortcuts extends SpaceShortcutsNotifier {
  final added = <SpaceShortcut>[];

  @override
  Future<List<SpaceShortcut>> build() async => const [];

  @override
  Future<bool> add(SpaceShortcut draft) async {
    added.add(draft);
    return true;
  }
}

/// The server's copy of starred profiles, as calls.
class _WatchRemote extends PrepWatchRemote {
  final calls = <String>[];

  @override
  Future<bool> watch(PrepProfile profile) async {
    calls.add('watch ${profile.id}');
    return true;
  }

  @override
  Future<bool> unwatch(String profileId) async {
    calls.add('unwatch $profileId');
    return true;
  }
}

FavoritePlayer _follow(String name, int fide, int rating) => FavoritePlayer(
  id: 'fav-$fide',
  userId: 'u1',
  fideId: '$fide',
  playerName: name,
  metadata: {'title': 'GM', 'rating': rating},
  createdAt: DateTime(2026, 7),
  updatedAt: DateTime(2026, 7),
);

Future<void> _loaded(ProviderContainer container) async {
  final ready = Completer<void>();
  final sub = container.listen(prepProfilesProvider, (_, state) {
    if (!state.isLoading && !ready.isCompleted) ready.complete();
  }, fireImmediately: true);
  await ready.future;
  sub.close();
}

/// The open search header as X sets its row: the field from the gutter, no
/// chevron of its own (the page's went with its header and takes no taps),
/// the list's [filters] the last control before Cancel ([closeKey]), and
/// Cancel's word ending on the gutter.
void _expectSearchRow(
  WidgetTester tester, {
  required Key closeKey,
  required Finder filters,
}) {
  final header = find.byType(SearchModeHeader);
  expect(header, findsOneWidget);
  expect(
    find.descendant(
      of: header,
      matching: find.byIcon(Icons.arrow_back_ios_new_outlined),
    ),
    findsNothing,
  );
  expect(find.byTooltip('Back').hitTestable(), findsNothing);
  final close = find.byKey(closeKey);
  expect(close.hitTestable(), findsOneWidget);
  // The page's own edge (the test's surface, not the view's).
  final edge = tester
      .getRect(find.ancestor(of: header, matching: find.byType(Scaffold)).first)
      .right;
  final gutter = SearchHeaderMetrics.gutter;
  final field = tester.getRect(
    find.descendant(of: header, matching: find.byType(SearchFieldFill)),
  );
  final cancel = tester.getRect(close);
  final word = tester.getRect(
    find.descendant(of: close, matching: find.text('Cancel')),
  );
  expect(field.left, closeTo(gutter, 0.01));
  expect(field.right, lessThanOrEqualTo(tester.getRect(filters).left + 0.01));
  expect(tester.getRect(filters).right, closeTo(cancel.left, 0.01));
  expect(word.right, closeTo(edge - gutter, 0.01));
  expect(word.center.dy, closeTo(field.center.dy, 0.01));
}

class _LocalGameActionFixture extends PrepAnalysis {
  const _LocalGameActionFixture({
    required super.profileId,
    required super.games,
  });

  @override
  String pgnOf(PrepGame game) =>
      '[Event "Fixture"]\n[White "Club"]\n[Black "${game.black}"]\n[Result "1-0"]\n\n1. e4 e5 1-0';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _PickerRepository repo;

  /// What Prep asked Premium for, with whether the ad unlock was offered,
  /// and what the stand-in sheet answers.
  late List<(String, bool)> asked;
  late bool grant;
  setUp(() {
    directory = Directory.systemTemp.createTempSync('prep_flow_');
    repo = _PickerRepository();
    asked = [];
    grant = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => directory.path,
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    repo.dispose();
    directory.deleteSync(recursive: true);
  });

  test(
    'attachments persist, cannot be shared, and retain a detached FIDE lock',
    () async {
      final container = ProviderContainer(
        overrides: [prepRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      await _loaded(container);
      final profiles = container.read(prepProfilesProvider.notifier);
      final profile = profiles.create(
        kind: PrepKind.opponent,
        name: 'Club Player',
        accounts: [],
      );
      final database = PrepAccount.fromPlayer(databasePlayer);
      const online = PrepAccount(
        source: PrepSource.lichess,
        username: 'ClubPlayer',
      );
      profiles.attach(profile.id, [database, online]);
      final other = profiles.create(
        kind: PrepKind.opponent,
        name: 'Other',
        accounts: [],
      );
      expect(
        () => profiles.attach(other.id, [online]),
        throwsA(isA<PrepException>()),
      );
      expect(
        () => profiles.attach(profile.id, [online]),
        throwsA(isA<PrepException>()),
      );
      await profiles.removeAccount(profile.id, database);
      expect(profiles.byId(profile.id)!.accounts.single.key, online.key);
      expect(profiles.byId(profile.id)!.fideId, databasePlayer.fideId);
      final different = PrepAccount.fromPlayer(
        databasePlayer.copyWith(id: 'different', fideId: '999'),
      );
      expect(
        () => profiles.attach(profile.id, [different]),
        throwsA(isA<PrepException>()),
      );
      profiles.attach(profile.id, [database]);
      profiles.attach(profile.id, [
        const PrepAccount(
          source: PrepSource.lichess,
          username: 'SecondAccount',
        ),
      ]);
      await profiles.debugDrainWrites();
      final json = jsonDecode(
        await File('${directory.path}/prep/profiles.json').readAsString(),
      );
      final restored = (json['profiles'] as List)
          .map(PrepProfile.fromJson)
          .whereType<PrepProfile>();
      expect(
        restored.firstWhere((p) => p.id == profile.id).accounts,
        hasLength(3),
      );
    },
  );

  test(
    'detaching waits for downloads to stop and cannot resurrect the source',
    () async {
      final container = ProviderContainer(
        overrides: [prepRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      await _loaded(container);
      final profiles = container.read(prepProfilesProvider.notifier);
      const account = PrepAccount(
        source: PrepSource.lichess,
        username: 'ClubPlayer',
      );
      final profile = profiles.create(
        kind: PrepKind.opponent,
        name: 'ClubPlayer',
        accounts: [account],
      );
      final file = await repo.gamesFile(account);
      await file.writeAsString(sourceGame('ClubPlayer', 'Opponent'));
      repo.deferSync = true;
      final pending = container
          .read(prepSyncProvider.notifier)
          .syncAccount(profile.id, account);
      await repo.syncStarted.future;
      await profiles.removeAccount(profile.id, account);
      expect(await pending, isNull);
      expect(profiles.byId(profile.id)!.accounts, isEmpty);
      expect(await file.exists(), isFalse);
      expect(container.read(prepSyncProvider), isEmpty);
      await profiles.debugDrainWrites();
    },
  );

  test(
    'leaving the app mid-download pauses it and continues on return',
    () async {
      final binding = TestWidgetsFlutterBinding.instance;
      void move(List<AppLifecycleState> states) {
        for (final state in states) {
          binding.handleAppLifecycleStateChanged(state);
        }
      }

      move([AppLifecycleState.resumed]);
      final container = ProviderContainer(
        overrides: [prepRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      await _loaded(container);
      final profiles = container.read(prepProfilesProvider.notifier);
      const account = PrepAccount(
        source: PrepSource.lichess,
        username: 'ClubPlayer',
      );
      final profile = profiles.create(
        kind: PrepKind.opponent,
        name: 'ClubPlayer',
        accounts: [account],
      );
      final gate = repo.syncGate = Completer<void>();
      repo.syncFailure = const PrepException('Could not download games.');
      final pending = container
          .read(prepSyncProvider.notifier)
          .syncAccount(profile.id, account, force: true);
      // The system cuts the connection off once the app is in the background.
      move([AppLifecycleState.inactive, AppLifecycleState.hidden]);
      gate.complete();
      await pumpEventQueue();
      expect(
        container.read(prepSyncProvider)[account.key]?.message,
        startsWith('Paused'),
      );
      expect(profiles.byId(profile.id)!.accounts.single.error, isNull);
      expect(repo.syncCalls, 1);

      repo
        ..syncGate = null
        ..syncFailure = null;
      move([AppLifecycleState.inactive, AppLifecycleState.resumed]);
      expect(await pending, isNull);
      expect(repo.syncCalls, 2);
      expect(profiles.byId(profile.id)!.accounts.single.error, isNull);
      expect(container.read(prepSyncProvider), isEmpty);
      await profiles.debugDrainWrites();
    },
  );

  test(
    'source analysis retains a duplicate game removed from Combined',
    () async {
      final container = ProviderContainer(
        overrides: [prepRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      await _loaded(container);
      final profiles = container.read(prepProfilesProvider.notifier);
      const online = PrepAccount(
        source: PrepSource.lichess,
        username: 'ClubPlayer',
      );
      const imported = PrepAccount(
        source: PrepSource.manual,
        username: 'archive.pgn',
        externalId: 'import-1',
        playerAliases: ['ClubPlayer'],
      );
      final profile = profiles.create(
        kind: PrepKind.opponent,
        name: 'ClubPlayer',
        accounts: [online, imported],
      );
      final pgn = sourceGame(
        'ClubPlayer',
        'Opponent',
        site: 'https://lichess.org/duplicateFixture',
      );
      for (final account in [online, imported]) {
        await (await repo.gamesFile(account)).writeAsString(pgn);
      }
      final combined = await container.read(
        prepAnalysisProvider(profile.id).future,
      );
      final source = await container.read(
        prepSourceAnalysisProvider((
          profileId: profile.id,
          accountKey: imported.key,
        )).future,
      );
      expect(combined.games, hasLength(1));
      expect(source.games.single.source, PrepSource.manual);
      expect(source.pgnOf(source.games.single), contains('duplicateFixture'));
      expect(source.profileId, isNot(profile.id));
      // A source's cloud database uploads from the same independent index.
      final file = await repo.gamesFile(imported);
      expect(source.store!.rowsAfter(file.path, -1), hasLength(1));
      final changed = await PrepIndex.changeExclusions(profile.id, {
        gameTreeExclusionKey(scanPgnGame(pgn)),
      });
      container.read(prepDeletionRevisionProvider(profile.id).notifier).state++;
      expect(
        (await container.read(prepAnalysisProvider(profile.id).future)).games,
        isEmpty,
      );
      final afterDelete = await container.read(
        prepSourceAnalysisProvider((
          profileId: profile.id,
          accountKey: imported.key,
        )).future,
      );
      expect(afterDelete.games, isEmpty);
      expect(await file.readAsString(), pgn);
      await PrepIndex.changeExclusions(profile.id, changed, undo: true);
      container.read(prepDeletionRevisionProvider(profile.id).notifier).state++;
      expect(
        (await container.read(prepAnalysisProvider(profile.id).future)).games,
        hasLength(1),
      );
      await profiles.delete(profile.id);
      await profiles.debugDrainWrites();
    },
  );

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child, {
    bool light = false,
    bool premium = false,
    double scale = 1,
    List<FavoritePlayer> follows = const [],
    List<Override> overrides = const [],
    GlobalKey<NavigatorState>? navigatorKey,
    RouteFactory? onGenerateRoute,
    SubscriptionNotifier Function()? subscription,
    Size size = const Size(320, 640),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final rewardedAccess = StateProvider<bool>((ref) => false);
    final container = ProviderContainer(
      overrides: [
        prepRepositoryProvider.overrideWithValue(repo),
        // A real subscription state decides Premium and the limits itself.
        if (subscription != null)
          subscriptionProvider.overrideWith((ref) => subscription())
        else ...[
          premiumAccessProvider.overrideWith(
            (ref) => premium || ref.watch(rewardedAccess),
          ),
          // A Premium fixture is a subscriber: no limit applies either.
          prepUnlimitedProvider.overrideWithValue(premium),
        ],
        prepPremiumPromptProvider.overrideWithValue((
          context,
          feature, {
          required rewarded,
        }) async {
          asked.add((feature, rewarded));
          if (grant && rewarded) {
            ProviderScope.containerOf(
              context,
              listen: false,
            ).read(rewardedAccess.notifier).state = true;
          }
          return grant;
        }),
        favoritePlayersProviderNew.overrideWith(() => _Follows(follows)),
        spaceShortcutsProvider.overrideWith(_SpaceShortcuts.new),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() => _loaded(container));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: AdaptiveWindowScope(child: child!),
          ),
          navigatorKey: navigatorKey,
          onGenerateRoute: onGenerateRoute,
          home: child,
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  testWidgets('Chess.com-only Prep opens the shared account profile', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const profile = PrepProfile(
      id: 'chesscom-only',
      kind: PrepKind.opponent,
      name: 'Online Player',
      createdAtMs: 1,
      accounts: [
        PrepAccount(source: PrepSource.chesscom, username: 'OnlinePlayer'),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prepProfileProvider.overrideWith((ref, id) => profile),
          premiumAccessProvider.overrideWithValue(true),
          playerChessComStatsProvider.overrideWith(
            (ref, username) async => {
              'rapid': (
                rating: 1832,
                peak: null,
                record: (wins: 16, draws: 3, losses: 8),
              ),
            },
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          builder: (context, child) => AdaptiveWindowScope(child: child!),
          home: const PrepProfileScreen(
            profileId: 'chesscom-only',
            refreshOnOpen: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(PlayerProfileScreen), findsOneWidget);
    expect(find.text('Events'), findsNothing);
    expect(find.text('FIDE ID'), findsNothing);
    expect(find.text('@OnlinePlayer'), findsOneWidget);
    expect(find.text('1832'), findsOneWidget);
    expect(find.text('Account games'), findsOneWidget);
    expect(find.text('Build Tree'), findsOneWidget);
    expect(find.byTooltip('ChessEver database'), findsNothing);
    await tester.tap(find.text('Build Tree'));
    await tester.pumpAndSettle();
    expect(find.byType(PrepTreesTab), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Games'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download games').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('OnlinePlayer on Chess.com'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lichess-only Prep opens the shared account profile', (
    tester,
  ) async {
    const profile = PrepProfile(
      id: 'lichess-only',
      kind: PrepKind.opponent,
      name: 'Lichess Player',
      createdAtMs: 1,
      accounts: [
        PrepAccount(source: PrepSource.lichess, username: 'LichessPlayer'),
      ],
    );
    await pump(
      tester,
      const PrepProfileScreen(profileId: 'lichess-only', refreshOnOpen: false),
      premium: true,
      overrides: [prepProfileProvider.overrideWith((ref, id) => profile)],
    );
    expect(find.byType(PlayerProfileScreen), findsOneWidget);
    expect(find.text('@LichessPlayer'), findsOneWidget);
    expect(find.text('Events'), findsNothing);
    await tester.tap(find.byTooltip('Manage sources'));
    await tester.pumpAndSettle();
    expect(find.byType(PrepSourcesScreen), findsOneWidget);
    expect(find.text('LichessPlayer'), findsOneWidget);
    expect(find.byKey(const ValueKey('prep_add_source')), findsOneWidget);
  });

  for (final withOnline in [false, true]) {
    testWidgets('PGN Prep uses shared profile (online: $withOnline)', (
      tester,
    ) async {
      const pgn = PrepAccount(
        source: PrepSource.manual,
        username: 'New Database.pgn',
        gameCount: 1,
      );
      final profile = PrepProfile(
        id: 'pgn-profile',
        kind: PrepKind.opponent,
        name: 'PGN Player',
        createdAtMs: 1,
        accounts: [
          if (withOnline)
            const PrepAccount(source: PrepSource.lichess, username: 'Other'),
          pgn,
        ],
      );
      final fixture = _LocalGameActionFixture(
        profileId: profile.id,
        games: const [
          PrepGame(
            index: 0,
            rowId: 1,
            source: PrepSource.manual,
            white: 'PGN Player',
            black: 'Opponent',
            result: '1-0',
            plies: 2,
            playerIsWhite: true,
          ),
        ],
      );
      await pump(
        tester,
        PrepProfileScreen(
          profileId: profile.id,
          accountKey: pgn.key,
          initialTab: prepProfileGamesTab,
          refreshOnOpen: false,
        ),
        premium: true,
        overrides: [
          prepProfileProvider.overrideWith((ref, id) => profile),
          prepAnalysisProvider.overrideWith((ref, id) async => fixture),
          prepSourceAnalysisProvider.overrideWith(
            (ref, scope) async => fixture,
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byType(PlayerProfileScreen), findsOneWidget);
      expect(
        tester
            .widget<PrepGamesTab>(find.byType(PrepGamesTab))
            .games
            .single
            .source,
        PrepSource.manual,
      );
      expect(find.text('Build Tree'), findsOneWidget);
    });
  }

  for (final kind in [PrepKind.mine, PrepKind.opponent]) {
    testWidgets(
      '${kind.name} game menu selects and offers delete plus PGN share',
      (tester) async {
        final profile = PrepProfile(
          id: 'actions-${kind.name}',
          kind: kind,
          name: 'Club',
          createdAtMs: 1,
          accounts: const [],
        );
        final games = [
          for (var i = 1; i <= 2; i++)
            PrepGame(
              index: i - 1,
              rowId: i,
              source: PrepSource.manual,
              white: 'Club',
              black: 'Opponent $i',
              result: '1-0',
              plies: 2,
              playerIsWhite: true,
            ),
        ];
        await pump(
          tester,
          Scaffold(
            body: PrepGamesTab(
              profile: profile,
              analysis: _LocalGameActionFixture(
                profileId: profile.id,
                games: games,
              ),
              games: games,
              filter: const PrepFilter(),
              onFilterChanged: (_) {},
            ),
          ),
          premium: true,
          overrides: [
            gamesListViewModeProvider.overrideWithValue(
              GamesListViewMode.gamesCard,
            ),
          ],
        );
        await tester.pumpAndSettle();
        final cards = find.byType(LibraryGameCard);
        expect(cards, findsNWidgets(2));
        await tester.longPress(cards.first);
        await tester.pumpAndSettle();
        expect(find.text('Open game'), findsNothing);
        expect(find.text('Copy FEN'), findsNothing);
        expect(find.text('Delete'), findsOneWidget);
        expect(find.text('Save to Library'), findsOneWidget);
        await tester.tap(find.text('Select'));
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);
        expect(find.byTooltip('Share PGN'), findsOneWidget);
        expect(find.byTooltip('Delete'), findsOneWidget);
        await tester.tap(cards.last);
        await tester.pumpAndSettle();
        expect(find.text('2 selected'), findsOneWidget);
      },
    );
  }

  for (final kind in [PrepKind.mine, PrepKind.opponent]) {
    testWidgets(
      '${kind.name} selection replaces the profile header and keeps the tabs',
      (tester) async {
        final profile = PrepProfile(
          id: 'top-selection-${kind.name}',
          kind: kind,
          name: 'Top selection profile',
          createdAtMs: 1,
          accounts: [
            const PrepAccount(
              source: PrepSource.lichess,
              username: 'Club',
              gameCount: 1,
              lastSyncAtMs: 1,
            ),
          ],
        );
        const games = [
          PrepGame(
            index: 0,
            rowId: 1,
            source: PrepSource.lichess,
            white: 'Club',
            black: 'Opponent',
            result: '1-0',
            plies: 2,
            playerIsWhite: true,
          ),
        ];
        await pump(
          tester,
          PrepProfileScreen(
            profileId: profile.id,
            initialTab: prepProfileGamesTab,
            refreshOnOpen: false,
          ),
          premium: true,
          overrides: [
            prepProfileProvider.overrideWith((ref, id) => profile),
            prepAnalysisProvider.overrideWith(
              (ref, id) async =>
                  _LocalGameActionFixture(profileId: id, games: games),
            ),
            gamesListViewModeProvider.overrideWithValue(
              GamesListViewMode.gamesCard,
            ),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('More actions'), findsOneWidget);
        await tester.longPress(find.byType(LibraryGameCard).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Select'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('More actions'), findsNothing);
        expect(find.text('1 selected'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('1 selected')).dy,
          lessThan(tester.getTopLeft(find.text('Build Tree').first).dy),
        );
        await tester.tap(find.byTooltip('Selection options'));
        await tester.pumpAndSettle();
        expect(find.text('Select all'), findsOneWidget);
        expect(find.text('Collapse all'), findsNothing);
        await tester.tap(find.text('Deselect all'));
        await tester.pumpAndSettle();
        expect(find.text('0 selected'), findsOneWidget);
        await tester.tap(find.byTooltip('Exit selection'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('More actions'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'collapsed event selects only its games and bulk delete confirms',
    (tester) async {
      const profile = PrepProfile(
        id: 'event-actions',
        kind: PrepKind.opponent,
        name: 'Club',
        createdAtMs: 1,
        accounts: [],
      );
      final games = [
        for (var i = 1; i <= 3; i++)
          PrepGame(
            index: i - 1,
            rowId: i,
            source: PrepSource.manual,
            white: 'Club',
            black: 'Opponent $i',
            result: '1-0',
            plies: 2,
            event: i <= 2 ? 'Event Alpha' : 'Event Beta',
            playerIsWhite: true,
          ),
      ];
      await pump(
        tester,
        Scaffold(
          body: PrepGamesTab(
            profile: profile,
            analysis: _LocalGameActionFixture(
              profileId: profile.id,
              games: games,
            ),
            games: games,
            filter: const PrepFilter(),
            onFilterChanged: (_) {},
          ),
        ),
        premium: true,
        size: const Size(390, 780),
        overrides: [
          gamesListViewModeProvider.overrideWithValue(
            GamesListViewMode.gamesCard,
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Select event games'), findsNothing);
      await tester.longPress(find.byType(LibraryGameCard).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      final firstEventToggle = find.byType(PlayerGamesCollapseToggle).first;
      await tester.tap(firstEventToggle);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PlayerGamesCollapseToggle>(firstEventToggle).isCollapsed,
        isTrue,
      );
      await tester.tap(find.byTooltip('Select event games').first);
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      expect(find.byTooltip('Share PGN'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete 2 games from this profile?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        // Wait for the real local write, not a simulated delete callback.
        for (var tries = 0; tries < 50; tries++) {
          if ((await PrepIndex.exclusions(profile.id)).isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        final fixture = _LocalGameActionFixture(
          profileId: profile.id,
          games: games,
        );
        expect(await PrepIndex.exclusions(profile.id), {
          for (final game in games.take(2))
            gameTreeExclusionKey(scanPgnGame(fixture.pgnOf(game))),
        });
      });
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget);
    },
  );

  testWidgets('dual swipe dispatches left to Delete and right to Add', (
    tester,
  ) async {
    final actions = <String>[];
    await pump(
      tester,
      Scaffold(
        body: Center(
          child: SwipeActionCard(
            dismissKey: const ValueKey('swipe-test'),
            dismissDirection: DismissDirection.startToEnd,
            onAction: () async {
              actions.add('Add');
            },
            onSwipeLeft: () async {
              actions.add('Delete');
            },
            icon: Icons.add,
            label: 'Add',
            backgroundColor: Colors.green,
            child: const SizedBox(
              width: 300,
              height: 80,
              child: ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );
    final card = find.byType(SwipeActionCard);
    Future<void> swipe(double direction) async {
      final gesture = await tester.startGesture(tester.getCenter(card));
      await gesture.moveBy(Offset(direction * 30, 0));
      await tester.pump();
      final width = MediaQuery.sizeOf(tester.element(card)).width;
      await gesture.moveBy(Offset(direction * width * 0.55, 0));
      await tester.pump();
      await gesture.up();
    }

    await swipe(-1);
    await tester.pumpAndSettle();
    expect(actions, ['Delete']);
    await swipe(1);
    await tester.pumpAndSettle();
    expect(actions, ['Delete', 'Add']);
  });

  /// Lets a running attach reach its download prompt, then confirms it.
  Future<void> confirmDownload(
    WidgetTester tester, {
    required String subtitle,
  }) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Download games'), findsOneWidget);
    expect(find.text(subtitle), findsOneWidget);
    await tester.ensureVisible(find.text('Download'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
  }

  /// Taps a control of the add dialog, scrolling its card when a short
  /// screen leaves the control below the fold.
  Future<void> tapOnPage(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// Walks the add dialog's download pages, one per chosen account.
  Future<void> confirmScopes(WidgetTester tester, int pages) async {
    for (var page = 1; page <= pages; page++) {
      expect(find.text('Download games'), findsOneWidget);
      expect(
        find.text('$page/$pages'),
        pages > 1 ? findsOneWidget : findsNothing,
      );
      await tapOnPage(tester, find.text(page < pages ? 'Next' : 'Download'));
    }
  }

  for (final light in [false, true]) {
    testWidgets(
      'source picker creates an online-only profile in ${light ? 'light' : 'dark'} theme',
      (tester) async {
        PrepAddResult? result;
        await pump(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showPrepSourcePicker(
                    context,
                    kind: PrepKind.opponent,
                  );
                },
                child: const Text('Start'),
              ),
            ),
          ),
          light: light,
        );
        await tester.tap(find.text('Start'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lichess'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('prep_source_query')),
          'ClubPlayer',
        );
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
        await tester.tap(find.text('Club Player'));
        await tester.pump();
        expect(find.text('Add player'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Add player'));
        await tester.pumpAndSettle();
        expect(find.text('ClubPlayer on Lichess'), findsOneWidget);
        await confirmScopes(tester, 1);
        expect(result?.accounts.single.source, PrepSource.lichess);
        // An online account starts on blitz and rapid, a year back.
        expect(
          result?.accounts.single.preferences,
          const PrepDownloadPreferences(
            timeControls: {PrepTimeControl.blitz, PrepTimeControl.rapid},
          ),
        );
        expect(result?.accounts.single.fideId, isNull);
        expect(result?.name, 'Club Player');
      },
    );
  }

  testWidgets(
    'My Games opens About once, then Games, then setup after deletion',
    (tester) async {
      final nav = GlobalKey<NavigatorState>();
      final container = await pump(
        tester,
        const SizedBox.shrink(),
        premium: true,
        navigatorKey: nav,
        overrides: [
          prepAnalysisProvider.overrideWith(
            (ref, id) async => PrepAnalysis.empty(id),
          ),
        ],
      );
      final profiles = container.read(prepProfilesProvider.notifier);
      Future<void> open() async {
        unawaited(
          nav.currentState!.push<void>(
            MaterialPageRoute(builder: (_) => const MyPrepHomeScreen.myGames()),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open();
      await tester.tap(find.text('Add account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lichess').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('prep_source_query')),
        'ClubPlayer',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      await tester.tap(find.text('Club Player'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add account').last);
      await tester.pumpAndSettle();
      await confirmScopes(tester, 1);
      final id = container.read(prepProfilesProvider).requireValue.single.id;
      expect(
        (container.read(spaceShortcutsProvider.notifier) as _SpaceShortcuts)
            .added,
        isEmpty,
      );
      expect(find.byType(PlayerProfileScreen), findsOneWidget);
      expect(find.text('My Games'), findsOneWidget);
      expect(find.byType(PrepProfileScreen), findsOneWidget);
      expect(find.text('About'), findsOneWidget);
      expect(find.text('Games'), findsOneWidget);
      expect(find.text('Build Tree'), findsOneWidget);
      expect(
        tester
            .widget<PrepProfileScreen>(find.byType(PrepProfileScreen))
            .initialTab,
        0,
      );
      int? selectedTab() => tester
          .widget<SegmentedSwitcher>(find.byType(SegmentedSwitcher).first)
          .currentSelection;
      expect(selectedTab(), 0);
      expect(find.byTooltip('Manage sources'), findsOneWidget);
      expect(find.byType(PrepWatchStar), findsNothing);
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      await open();
      expect(
        tester
            .widget<PrepProfileScreen>(find.byType(PrepProfileScreen))
            .initialTab,
        prepProfileGamesTab,
      );
      expect(selectedTab(), prepProfileGamesTab);
      await tester.runAsync(() => profiles.delete(id));
      await tester.pumpAndSettle();
      expect(find.text('Bring your games together'), findsOneWidget);
      expect(find.byType(PrepProfileScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('My Games and Prep keep their own add actions', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    final container = await pump(
      tester,
      const MyPrepHomeScreen(),
      premium: true,
      navigatorKey: nav,
    );
    await tester.pumpAndSettle();
    expect(find.text('Games'), findsNothing);
    expect(find.text('Profiles'), findsOneWidget);
    expect(find.text('Players'), findsOneWidget);
    for (final (mine, label, title) in [
      (true, 'Add account', 'Add your accounts'),
      (false, 'Add player', 'Add a player'),
    ]) {
      if (mine) {
        unawaited(
          nav.currentState!.push<void>(
            MaterialPageRoute(builder: (_) => const MyPrepHomeScreen.myGames()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('My Games'), findsOneWidget);
        expect(find.text('Profiles'), findsNothing);
        expect(find.text('Players'), findsNothing);
      }
      expect(find.text('Attach username'), findsNothing);
      expect(find.byKey(const ValueKey('prep_add_top')), findsNothing);
      // With nothing added, a tab offers its add in the page; the floating
      // button waits for the first one.
      expect(find.byKey(const ValueKey('prep_add_floating')), findsNothing);
      expect(find.text(label), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('prep_add_empty')));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('prep_source_cancel')));
      await tester.pumpAndSettle();
      // Or the tab starts from a PGN, read on this device.
      await tester.tap(find.byKey(const ValueKey('prep_import_empty')));
      await tester.pumpAndSettle();
      expect(find.byType(PrepImportDialog), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PrepImportDialog), findsNothing);
      if (mine) {
        nav.currentState!.pop();
        await tester.pumpAndSettle();
      }
    }
    await tester.runAsync(() async {
      final profiles = container.read(prepProfilesProvider.notifier);
      profiles.create(
        kind: PrepKind.opponent,
        name: 'My study player',
        accounts: [],
      );
      await profiles.debugDrainWrites();
    });
    await tester.pumpAndSettle();
    expect(find.text('My study player'), findsOneWidget);
    expect(find.byKey(const ValueKey('prep_add_empty')), findsNothing);
    // The floating button offers the three sources and Import PGN, then
    // asks in a dialog.
    final fab = find.byKey(const ValueKey('prep_add_floating'));
    expect(tester.widget<PopoverAddFab<PrepSource>>(fab).label, 'Add player');
    await tester.tap(fab);
    await tester.pumpAndSettle();
    for (final source in PrepSource.playerSources) {
      expect(find.text(source.label), findsOneWidget);
    }
    expect(find.text('Import PGN'), findsOneWidget);
    await tester.tap(find.text('Chess.com'));
    await tester.pumpAndSettle();
    expect(find.text('Add a player'), findsOneWidget);
    expect(find.byKey(const ValueKey('prep_source_query')), findsOneWidget);
    expect(find.text('Lichess'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('prep_source_cancel')));
    await tester.pumpAndSettle();
    await tester.tap(fab);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import PGN'));
    await tester.pumpAndSettle();
    expect(find.byType(PrepImportDialog), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Players is a fixed ranking: no floating button and no in-page add.
    await tester.tap(find.text('Players'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('prep_add_floating')), findsNothing);
    expect(find.byKey(const ValueKey('prep_add_empty')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the floating add comes and goes in place: its slot always '
      'holds the sliding stack, so the Scaffold never plays its scale-and-'
      'turn entrance', (tester) async {
    final container = await pump(
      tester,
      const MyPrepHomeScreen(),
      premium: true,
    );
    await tester.pumpAndSettle();
    final fab = find.byKey(const ValueKey('prep_add_floating'));
    Widget? slot() => tester
        .widget<Scaffold>(
          find
              .descendant(
                of: find.byType(MyPrepHomeScreen),
                matching: find.byType(Scaffold),
              )
              .first,
        )
        .floatingActionButton;

    /// The first frame the button is on screen it is already whole and
    /// upright: nothing above it scales or turns it in.
    Future<void> arrivesInPlace() async {
      for (var i = 0; i < 30 && fab.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(fab, findsOneWidget);
      expect(
        find.ancestor(of: fab, matching: find.byType(InkFabStack)),
        findsOneWidget,
      );
      for (final scale in tester.widgetList<ScaleTransition>(
        find.ancestor(of: fab, matching: find.byType(ScaleTransition)),
      )) {
        expect(scale.scale.value, 1);
      }
      for (final turn in tester.widgetList<RotationTransition>(
        find.ancestor(of: fab, matching: find.byType(RotationTransition)),
      )) {
        expect(turn.turns.value, 1);
      }
      await tester.pumpAndSettle();
    }

    // Nothing added yet: no button, and the slot still holds the stack.
    expect(fab, findsNothing);
    expect(slot(), isA<SlidingFabs>());
    await tester.tap(find.text('Profiles'));
    await tester.pumpAndSettle();
    expect(fab, findsNothing);
    expect(slot(), isA<SlidingFabs>());

    // The first profile brings the button, in place.
    await tester.runAsync(() async {
      final profiles = container.read(prepProfilesProvider.notifier);
      profiles.create(
        kind: PrepKind.opponent,
        name: 'My study player',
        accounts: [],
      );
      await profiles.debugDrainWrites();
    });
    await arrivesInPlace();
    expect(slot(), isA<SlidingFabs>());

    // Players has nothing to add; coming back brings the button in place.
    await tester.tap(find.text('Players'));
    await tester.pumpAndSettle();
    expect(fab, findsNothing);
    expect(slot(), isA<SlidingFabs>());
    await tester.tap(find.text('Profiles'));
    await arrivesInPlace();
    expect(slot(), isA<SlidingFabs>());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a ranked favorite joins Profiles through the add sheet with '
      'its known accounts chosen, and keeps its ranking slot', (tester) async {
    final container = await pump(
      tester,
      const MyPrepHomeScreen(),
      premium: true,
      overrides: [
        chessPlayerRepositoryProvider.overrideWithValue(_RankingRepository()),
      ],
    );
    await tester.tap(find.text('Players'));
    await tester.pumpAndSettle();
    PrepSourceMarks marks(String name) => tester.widget(
      find.descendant(
        of: find.ancestor(
          of: find.text(name),
          matching: find.byType(PrepProfileCard),
        ),
        matching: find.byType(PrepSourceMarks),
      ),
    );
    expect(marks('Unknown, Handle').sources, [PrepSource.chessever]);
    expect(marks('Carlsen, Magnus').sources, [
      PrepSource.chessever,
      PrepSource.chesscom,
      PrepSource.lichess,
    ]);
    // No row carries a menu button, added or not.
    expect(find.byType(CardMoreButton), findsNothing);
    await tester.tap(find.text('Carlsen, Magnus'));
    await tester.pumpAndSettle();
    // Nothing is created until the reader confirms what to download.
    expect(container.read(prepProfilesProvider).requireValue, isEmpty);
    expect(find.text('Add a player'), findsOneWidget);
    for (final key in [
      'chessever:player-uuid',
      'chesscom:magnuscarlsen',
      'lichess:drnykterstein',
    ]) {
      expect(find.byKey(ValueKey('prep_pending_$key')), findsOneWidget);
    }
    // One of the known accounts is dropped before anything downloads.
    await tester.tap(find.byTooltip('Remove DrNykterstein'));
    await tester.pump();
    await tapOnPage(tester, find.text('Add player'));
    expect(find.text('1/2'), findsOneWidget);
    await tapOnPage(tester, find.text('Next'));
    expect(find.text('2/2'), findsOneWidget);
    // The added row keeps its download indicator turning.
    await tester.tap(find.text('Download'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final profile = container.read(prepProfilesProvider).requireValue.single;
    expect(profile.kind, PrepKind.opponent);
    expect(profile.favoriteId, 'carlsen');
    expect(profile.fideId, '1503014');
    expect(profile.accounts.map((a) => a.source), [
      PrepSource.chessever,
      PrepSource.chesscom,
    ]);
    // The added player stays where the ranking put them, named as before.
    final rows = tester
        .widgetList<PrepProfileCard>(find.byType(PrepProfileCard))
        .toList();
    expect(rows.map((card) => card.name), [
      'Carlsen, Magnus',
      'Unknown, Handle',
    ]);
    expect(rows.first.preview, isFalse);
    expect(find.byType(CardMoreButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the + on a Players row asks before anything is added or '
      'downloaded, with the known usernames already chosen', (tester) async {
    final container = await pump(
      tester,
      const MyPrepHomeScreen(),
      premium: true,
      overrides: [
        chessPlayerRepositoryProvider.overrideWithValue(_RankingRepository()),
        prepAnalysisProvider.overrideWith(
          (ref, id) async => PrepAnalysis.empty(id),
        ),
      ],
    );
    await tester.tap(find.text('Players'));
    await tester.pumpAndSettle();
    Finder row(String name) => find.ancestor(
      of: find.text(name),
      matching: find.byType(PrepProfileCard),
    );
    Finder add(String name) =>
        find.descendant(of: row(name), matching: find.byType(CardActionButton));
    // Every row ends in the same button, on a full-size target.
    expect(find.byType(CardActionButton), findsNWidgets(2));
    expect(tester.getSize(add('Carlsen, Magnus')), const Size(44, 44));
    final before = tester.getRect(row('Carlsen, Magnus'));
    final nameBefore = tester.getRect(find.text('Carlsen, Magnus'));

    await tester.tap(add('Carlsen, Magnus'));
    await tester.pumpAndSettle();
    // The same sheet Profiles adds with: nothing exists yet, nothing runs.
    expect(find.text('Add a player'), findsOneWidget);
    expect(container.read(prepProfilesProvider).requireValue, isEmpty);
    expect(repo.syncCalls, 0);
    for (final key in [
      'chessever:player-uuid',
      'chesscom:magnuscarlsen',
      'lichess:drnykterstein',
    ]) {
      expect(find.byKey(ValueKey('prep_pending_$key')), findsOneWidget);
    }
    // Backing out leaves the list exactly as it was.
    await tester.tap(find.byKey(const ValueKey('prep_source_cancel')));
    await tester.pumpAndSettle();
    expect(container.read(prepProfilesProvider).requireValue, isEmpty);
    expect(repo.syncCalls, 0);
    expect(tester.getRect(row('Carlsen, Magnus')), before);
    expect(add('Carlsen, Magnus'), findsOneWidget);

    // Confirmed, the reader is asked what to download for each source.
    await tester.tap(add('Carlsen, Magnus'));
    await tester.pumpAndSettle();
    await tapOnPage(tester, find.text('Add player'));
    expect(repo.syncCalls, 0);
    // One page per source, ChessEver included.
    await confirmScopes(tester, 3);
    await tester.pump(const Duration(milliseconds: 500));
    final profile = container.read(prepProfilesProvider).requireValue.single;
    expect(profile.kind, PrepKind.opponent);
    expect(profile.favoriteId, 'carlsen');
    expect(profile.fideId, '1503014');
    expect(profile.accounts.map((a) => a.source), [
      PrepSource.chessever,
      PrepSource.chesscom,
      PrepSource.lichess,
    ]);
    expect(repo.syncCalls, 3);
    expect(
      tester
          .widget<PrepProfileScreen>(find.byType(PrepProfileScreen))
          .profileId,
      profile.id,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SegmentedSwitcher>(find.byType(SegmentedSwitcher).first)
          .currentSelection,
      MyPrepHomeScreen.profilesTab,
    );
    expect(
      find
          .byWidgetPredicate(
            (w) => w is PrepProfileCard && w.profile.id == profile.id,
          )
          .hitTestable(),
      findsOneWidget,
    );
    await tester.tap(find.text('Players'));
    await tester.pumpAndSettle();
    // The row holds its place and size; only its end mark changes.
    expect(tester.getRect(row('Carlsen, Magnus')), before);
    expect(tester.getRect(find.text('Carlsen, Magnus')), nameBefore);
    expect(add('Carlsen, Magnus'), findsNothing);
    expect(
      find.descendant(
        of: row('Carlsen, Magnus'),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    // The row reads its state out with the rest of its text.
    expect(find.bySemanticsLabel(RegExp('In Profiles')), findsOneWidget);

    // A player ChessEver cannot resolve, with no known handle, adds nothing.
    await tester.tap(add('Unknown, Handle'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(container.read(prepProfilesProvider).requireValue, hasLength(1));
    expect(add('Unknown, Handle'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed player lookup can be retried from Sources without '
      'saving or downloading', (tester) async {
    const fideId = 2001993;
    var calls = 0;
    final retry = Completer<List<(PrepSource, String)>>();
    final container = await pump(
      tester,
      Consumer(
        builder: (context, ref, _) => Scaffold(
          body: TextButton(
            onPressed: () => managePlayerProfileSources(
              context,
              ref,
              fideId: fideId,
              playerName: 'Doug Eckert',
            ),
            child: const Text('Open source list'),
          ),
        ),
      ),
      overrides: [
        prepPlayerAccountsProvider(fideId).overrideWith((ref) async {
          if (++calls == 1) throw StateError('offline');
          return retry.future;
        }),
      ],
    );
    await tester.tap(find.text('Open source list'));
    await tester.pumpAndSettle();
    final button = find.text('Could not load online accounts · Retry');
    await tester.tap(button);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    retry.complete([
      (PrepSource.chesscom, 'dougeckert'),
      (PrepSource.chesscom, 'dougie47'),
      (PrepSource.lichess, 'dougie47'),
    ]);
    await tester.pumpAndSettle();
    expect(button, findsNothing);
    expect(find.text('dougeckert'), findsOneWidget);
    expect(find.text('dougie47'), findsNWidgets(2));
    expect(container.read(prepProfilesProvider).requireValue, isEmpty);
    expect(repo.syncCalls, 0);
    expect(calls, 2);
  });

  testWidgets('unsaved player opens source options on first tap', (
    tester,
  ) async {
    final container = await pump(
      tester,
      Consumer(
        builder: (context, ref, _) => Scaffold(
          body: TextButton(
            onPressed: () => managePlayerProfileSources(
              context,
              ref,
              fideId: 1503014,
              playerName: 'Magnus Carlsen',
            ),
            child: const Text('Open source list'),
          ),
        ),
      ),
      premium: true,
    );
    await tester.tap(find.text('Open source list'));
    await tester.pumpAndSettle();
    expect(container.read(prepProfilesProvider).requireValue, isEmpty);
    await tester.ensureVisible(find.text('Add source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add source'));
    await tester.pumpAndSettle();
    expect(find.text('Set up sources'), findsNothing);
    for (final source in [...PrepSource.playerSources, PrepSource.manual]) {
      expect(
        find.byKey(ValueKey('prep_attach_${source.name}')),
        findsOneWidget,
      );
    }
    expect(container.read(prepProfilesProvider).requireValue, isEmpty);
    await tester.tap(find.byKey(const ValueKey('prep_attach_manual')));
    await tester.pumpAndSettle();
    expect(find.byType(PrepImportDialog), findsOneWidget);
    final profile = container.read(prepProfilesProvider).requireValue.single;
    expect(profile.fideId, '1503014');
    expect(profile.accounts, isEmpty);
    expect(repo.syncCalls, 0);

    // Cancelled, the profile made to hold the file goes again: nothing is
    // left to sync or to take an opponent's place.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(PrepImportDialog), findsNothing);
    expect(container.read(prepProfilesProvider).requireValue, isEmpty);

    // So does one made for an online account the reader never picks.
    await tester.ensureVisible(find.text('Add source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add source'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('prep_attach_lichess')));
    await tester.pumpAndSettle();
    expect(
      container.read(prepProfilesProvider).requireValue.single.accounts,
      isEmpty,
    );
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(container.read(prepProfilesProvider).requireValue, isEmpty);
    expect(repo.syncCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('followed players lead the Players list under a heart, and the '
      'server decides whose usernames are known', (tester) async {
    await pump(
      tester,
      const MyPrepHomeScreen(initialTab: MyPrepHomeScreen.playersTab),
      premium: true,
      // Lower rated than the ranking's first, and still ahead of it.
      follows: [
        _follow('Followed, Second', 4242, 2500),
        _follow('Unknown, Handle', 99, 2600),
      ],
      overrides: [
        chessPlayerRepositoryProvider.overrideWithValue(_RankingRepository()),
        // The server withdrew Carlsen's Chess.com handle, renamed his
        // Lichess one and published one for a player the app never shipped.
        prepKnownAccountsProvider.overrideWith(
          (ref) async => {
            '1503014': [(PrepSource.lichess, 'ServerHandle')],
            '4242': [(PrepSource.chesscom, 'second_one')],
          },
        ),
      ],
    );
    await tester.pumpAndSettle();
    final cards = tester
        .widgetList<PrepProfileCard>(find.byType(PrepProfileCard))
        .toList();
    // Followed players first, in the order Favorites lists them, and once:
    // the one the ranking also holds does not appear again below.
    expect(cards.map((card) => card.name), [
      'Followed, Second',
      'Unknown, Handle',
      'Carlsen, Magnus',
    ]);
    Finder row(String name) => find.ancestor(
      of: find.text(name),
      matching: find.byType(PrepProfileCard),
    );
    Finder heart(String name) =>
        find.descendant(of: row(name), matching: find.byIcon(Icons.favorite));
    Finder add(String name) =>
        find.descendant(of: row(name), matching: find.byType(CardActionButton));
    for (final name in ['Followed, Second', 'Unknown, Handle']) {
      expect(heart(name), findsOneWidget);
      // The heart says where the player already is; the + is still there.
      expect(add(name), findsOneWidget);
      expect(tester.getSize(add(name)), const Size(44, 44));
    }
    expect(heart('Carlsen, Magnus'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('In your favorites')),
      findsNWidgets(2),
    );
    // Every row's + stands in one column, heart or not.
    expect(
      tester.getRect(add('Followed, Second')).left,
      tester.getRect(add('Carlsen, Magnus')).left,
    );
    PrepSourceMarks marks(String name) => tester.widget(
      find.descendant(of: row(name), matching: find.byType(PrepSourceMarks)),
    );
    expect(marks('Carlsen, Magnus').sources, [
      PrepSource.chessever,
      PrepSource.lichess,
    ]);
    expect(marks('Followed, Second').sources, [
      PrepSource.chessever,
      PrepSource.chesscom,
    ]);

    // The sheet is prefilled from the server's list, not the shipped one.
    await tester.tap(add('Carlsen, Magnus'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('prep_pending_lichess:serverhandle')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('prep_pending_chesscom:magnuscarlsen')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('prep_source_cancel')));
    await tester.pumpAndSettle();

    // A handle finds its player, and the followed ones answer a search too.
    await tester.enterText(find.byType(TextField), 'second');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(row('Followed, Second'), findsOneWidget);
    expect(row('Unknown, Handle'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a chosen ChessEver player offers their known usernames, one '
      'tap each, and none is added unless tapped', (tester) async {
    PrepAddResult? result;
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showPrepSourcePicker(
                context,
                kind: PrepKind.opponent,
                multiple: true,
              );
            },
            child: const Text('Start'),
          ),
        ),
      ),
      overrides: [
        prepKnownAccountsProvider.overrideWith(
          (ref) async => {
            '1503014': [
              (PrepSource.chesscom, 'MagnusCarlsen'),
              (PrepSource.lichess, 'DrNykterstein'),
              (PrepSource.lichess, 'SecondHandle'),
            ],
          },
        ),
      ],
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    const chesscom = ValueKey('prep_suggested_chesscom:magnuscarlsen');
    const lichess = ValueKey('prep_suggested_lichess:drnykterstein');
    const second = ValueKey('prep_suggested_lichess:secondhandle');
    // Nothing is offered before a player is chosen.
    expect(find.text('Known accounts'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('prep_source_query')),
      '1503014',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    await tester.tap(find.text('Local Player'));
    await tester.pumpAndSettle();
    final player = find.byKey(
      const ValueKey('prep_pending_chessever:player-uuid'),
    );
    expect(player, findsOneWidget);
    // The offers sit right under the player they belong to, several of one
    // site included.
    expect(find.text('Known accounts'), findsOneWidget);
    for (final key in [chesscom, lichess, second]) {
      expect(find.byKey(key), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(key)).dy,
        greaterThan(tester.getBottomLeft(player).dy - 1),
      );
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(44));
    }

    await tester.tap(find.byKey(lichess));
    await tester.pumpAndSettle();
    expect(find.byKey(lichess), findsNothing);
    expect(
      find.byKey(const ValueKey('prep_pending_lichess:drnykterstein')),
      findsOneWidget,
    );
    // Taken back out, it is on offer again.
    await tester.tap(find.byTooltip('Remove DrNykterstein'));
    await tester.pumpAndSettle();
    expect(find.byKey(lichess), findsOneWidget);
    await tester.tap(find.byKey(lichess));
    await tester.pumpAndSettle();

    // Typing a username by hand still works beside the offers.
    await tester.tap(find.text('Chess.com'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('prep_source_query')),
      'TypedByHand',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    await tester.tap(find.text('Club Player'));
    await tester.pumpAndSettle();

    await tapOnPage(tester, find.text('Add player'));
    await confirmScopes(tester, 3);
    // Only what was tapped or typed: the two offers left alone are not.
    expect(result?.accounts.map((a) => a.key), [
      'chessever:player-uuid',
      'lichess:drnykterstein',
      'chesscom:typedbyhand',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My Games attaches own usernames from both online sites', (
    tester,
  ) async {
    PrepAddResult? result;
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showPrepSourcePicker(
                context,
                kind: PrepKind.mine,
                multiple: true,
              );
            },
            child: const Text('Start'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.text('Add your accounts'), findsOneWidget);
    expect(find.byKey(const ValueKey('prep_source_query')), findsOneWidget);
    for (final source in [PrepSource.lichess, PrepSource.chesscom]) {
      await tester.tap(find.text(source.label));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('prep_source_query')),
        'ClubPlayer',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      await tester.tap(find.text('Club Player'));
      await tester.pump();
    }
    expect(find.text('Add player'), findsNothing);
    expect(find.text('Add 2 accounts'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('prep_attach_accounts')));
    await tester.pumpAndSettle();
    // The first page's arrow returns to the picker with both still queued.
    expect(find.text('1/2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('prep_scope_back')));
    await tester.pumpAndSettle();
    expect(find.text('Add 2 accounts'), findsOneWidget);
    expect(result, isNull);
    await tester.tap(find.byKey(const ValueKey('prep_attach_accounts')));
    await tester.pumpAndSettle();
    // A choice made on one page survives a visit to the next and back.
    await tester.tap(find.text('Bullet'));
    await tester.pumpAndSettle();
    await tapOnPage(tester, find.text('Next'));
    expect(find.text('2/2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('prep_scope_back')));
    await tester.pumpAndSettle();
    await confirmScopes(tester, 2);
    expect(result?.accounts.first.preferences.timeControls, {
      PrepTimeControl.bullet,
      PrepTimeControl.blitz,
      PrepTimeControl.rapid,
    });
    expect(result?.accounts.last.preferences.timeControls, {
      PrepTimeControl.blitz,
      PrepTimeControl.rapid,
    });
    expect(result?.accounts.map((a) => a.source), [
      PrepSource.lichess,
      PrepSource.chesscom,
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the add sheet asks before an account past a limit joins', (
    tester,
  ) async {
    final asks = <int>[];
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPrepSourcePicker(
              context,
              kind: PrepKind.mine,
              multiple: true,
              // Room for one more account only.
              mayAdd: (chosen) async {
                asks.add(chosen);
                return chosen < 1;
              },
            ),
            child: const Text('Start'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    for (final source in [PrepSource.lichess, PrepSource.chesscom]) {
      await tester.tap(find.text(source.label));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('prep_source_query')),
        'ClubPlayer',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      await tester.tap(find.text('Club Player'));
      await tester.pumpAndSettle();
    }
    expect(asks, [0, 1]);
    expect(find.text('Add account'), findsOneWidget);
    expect(find.text('Add 2 accounts'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the add sheet rests on the bottom edge and back steps a page', (
    tester,
  ) async {
    PrepAddResult? result;
    var closed = false;
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showPrepSourcePicker(
                context,
                kind: PrepKind.opponent,
                only: PrepSource.lichess,
                multiple: true,
              );
              closed = true;
            },
            child: const Text('Start'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    final sheet = find.byType(PagedSheet);
    expect(tester.getRect(sheet).bottom, 640);
    expect(tester.getRect(sheet).top, greaterThan(200));
    await tester.enterText(
      find.byKey(const ValueKey('prep_source_query')),
      'ClubPlayer',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    await tester.tap(find.text('Club Player'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('prep_attach_accounts')));
    await tester.pumpAndSettle();
    expect(find.text('Download games'), findsOneWidget);
    expect(tester.getRect(sheet).bottom, 640);
    // The system back gesture returns to the picker before it closes.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Download games'), findsNothing);
    expect(find.byKey(const ValueKey('prep_attach_accounts')), findsOneWidget);
    expect(closed, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('database no-match still allows a named profile', (tester) async {
    PrepAddResult? result;
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showPrepSourcePicker(
                context,
                kind: PrepKind.opponent,
              );
            },
            child: const Text('Start'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('prep_source_query')),
      'unlisted',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(
      find.text('No database match. Try their Lichess or Chess.com username.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Add player by name'));
    await tester.pumpAndSettle();
    expect(result?.name, 'unlisted');
    expect(result?.accounts, isEmpty);
  });

  testWidgets(
    'Duo selected Prep profile stays scrollable across all windows above the keyboard',
    (tester) async {
      PrepAddResult? result;
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showPrepSourcePicker(
                  context,
                  kind: PrepKind.opponent,
                );
              },
              child: const Text('Start'),
            ),
          ),
        ),
        scale: 1.8,
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chess.com'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('prep_source_query')),
        'ClubPlayer',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      await tester.tap(find.text('Club Player'));
      await tester.pump();
      addTearDown(tester.view.reset);
      for (final transition in duoWindowTransitions) {
        for (final window in [transition.from, transition.to]) {
          await tester.binding.setSurfaceSize(window.size);
          tester.view.viewInsets = FakeViewPadding(
            bottom: 300 * tester.view.devicePixelRatio,
          );
          applyDuoWindow(tester, window, mirrorInsets: window == transition.to);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: window.name);
          await tester.scrollUntilVisible(
            find.text('Add player'),
            100,
            scrollable: find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          expect(find.text('Add player').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull, reason: window.name);
        }
      }
      await tester.tap(find.text('Add player'));
      await tester.pumpAndSettle();
      await confirmScopes(tester, 1);
      expect(result?.accounts.single.source, PrepSource.chesscom);
    },
  );

  testWidgets(
    'Import PGN is visible on each provider tab for an existing profile',
    (tester) async {
      late PrepProfile profile;
      final container = await pump(
        tester,
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => prepAddAccountTo(context, ref, profile),
              child: const Text('Start'),
            ),
          ),
        ),
        premium: true,
      );
      final profiles = container.read(prepProfilesProvider.notifier);
      profile = (await tester.runAsync(() async {
        final created = profiles.create(
          kind: PrepKind.opponent,
          name: 'Club Player',
          accounts: [PrepAccount.fromPlayer(databasePlayer)],
        );
        await profiles.debugDrainWrites();
        return created;
      }))!;
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      final import = find.byKey(const ValueKey('prep_source_import_pgn'));
      for (final source in PrepSource.playerSources) {
        await tester.tap(find.text(source.label));
        await tester.pumpAndSettle();
        await tester.ensureVisible(import);
        expect(import.hitTestable(), findsOneWidget);
      }
      expect(find.text('Known accounts'), findsNothing);
      await tester.tap(import);
      await tester.pumpAndSettle();
      expect(find.byType(PrepImportDialog), findsOneWidget);
      expect(find.text('Add a source'), findsNothing);
      expect(
        container.read(prepProfilesProvider).requireValue.single.id,
        profile.id,
      );
      expect(profiles.byId(profile.id)!.accounts, hasLength(1));
      final dialog = tester.widget<PrepImportDialog>(
        find.byType(PrepImportDialog),
      );
      final reading = await tester.runAsync(() async {
        final result = await dialog.onImport([
          (
            label: 'shortcut.pgn',
            pgn:
                '[Event "Fixture"]\n[White "Club Player"]\n[Black "Other Player"]\n[Result "1-0"]\n\n1. e4 e5 1-0\n',
          ),
        ], player: 'Club Player');
        await profiles.debugDrainWrites();
        return result;
      });
      expect(reading?.resolved, isTrue);
      final saved = container.read(prepProfilesProvider).requireValue.single;
      expect(saved.id, profile.id);
      expect(saved.accounts.map((a) => a.source), [
        PrepSource.chessever,
        PrepSource.manual,
      ]);
      expect(saved.accounts.last.gameCount, 1);
    },
  );

  testWidgets(
    'several usernames from both platforms attach together and persist',
    (tester) async {
      late PrepProfile profile;
      Future<void>? action;
      final container = await pump(
        tester,
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => action = prepAddAccountTo(context, ref, profile),
              child: const Text('Start'),
            ),
          ),
        ),
        premium: true,
      );
      final profiles = container.read(prepProfilesProvider.notifier);
      profile = (await tester.runAsync(() async {
        final created = profiles.create(
          kind: PrepKind.opponent,
          name: 'Club Player',
          accounts: [PrepAccount.fromPlayer(databasePlayer)],
        );
        await profiles.debugDrainWrites();
        return created;
      }))!;
      await tester.runAsync(() => tester.tap(find.text('Start')));
      await tester.pumpAndSettle();
      for (final source in [PrepSource.lichess, PrepSource.chesscom]) {
        await tester.tap(find.text(source.label));
        await tester.pumpAndSettle();
        for (final name in ['FirstHandle', 'SecondHandle']) {
          await tester.enterText(
            find.byKey(const ValueKey('prep_source_query')),
            name,
          );
          await tester.pump(const Duration(milliseconds: 450));
          await tester.pump();
          await tester.tap(
            find.byKey(ValueKey('${source.name}:${name.toLowerCase()}')),
          );
          await tester.pumpAndSettle();
        }
      }
      // Staging never mutates the existing profile before confirmation.
      expect(profiles.byId(profile.id)!.accounts, hasLength(1));
      expect(find.text('Add 4 sources'), findsOneWidget);
      // Case-insensitive duplicates cannot be queued twice.
      await tester.enterText(
        find.byKey(const ValueKey('prep_source_query')),
        'FIRSTHANDLE',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(find.text('Already added'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chesscom:firsthandle')));
      await tester.pumpAndSettle();
      expect(find.text('Add 4 sources'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('prep_attach_accounts')));
      await tester.pumpAndSettle();
      // Each of the four accounts gets its own download page.
      await confirmScopes(tester, 4);
      await tester.runAsync(() => action!);
      final attached = profiles.byId(profile.id)!;
      expect(
        attached.accounts.where((a) => a.source == PrepSource.lichess),
        hasLength(2),
      );
      expect(
        attached.accounts.where((a) => a.source == PrepSource.chesscom),
        hasLength(2),
      );
      expect(attached.databaseAccount, isNotNull);
      // The download starts by itself; the database was already attached.
      expect(repo.syncCalls, 4);
      await tester.runAsync(() => profiles.debugDrainWrites());
      final persisted = jsonDecode(
        File('${directory.path}/prep/profiles.json').readAsStringSync(),
      );
      final restored = (persisted['profiles'] as List)
          .map(PrepProfile.fromJson)
          .whereType<PrepProfile>()
          .single;
      expect(
        restored.accounts.map((a) => a.key),
        attached.accounts.map((a) => a.key),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'staged accounts can be removed and cancelled without changing the profile',
    (tester) async {
      late PrepProfile profile;
      Future<void>? action;
      final container = await pump(
        tester,
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => action = prepAddAccountTo(
                context,
                ref,
                profile,
                source: PrepSource.lichess,
              ),
              child: const Text('Start'),
            ),
          ),
        ),
        premium: true,
        scale: 2,
      );
      final profiles = container.read(prepProfilesProvider.notifier);
      profile = (await tester.runAsync(() async {
        final created = profiles.create(
          kind: PrepKind.opponent,
          name: 'Club Player',
          accounts: [
            const PrepAccount(
              source: PrepSource.lichess,
              username: 'ExistingHandle',
            ),
          ],
        );
        await profiles.debugDrainWrites();
        return created;
      }))!;
      await tester.runAsync(() => tester.tap(find.text('Start')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('prep_source_query')),
        'ExistingHandle',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(find.text('Already added'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lichess:existinghandle')));
      await tester.pump();
      expect(find.byKey(const ValueKey('prep_attach_accounts')), findsNothing);
      for (final name in ['RemoveMe', 'KeepStaged']) {
        await tester.enterText(
          find.byKey(const ValueKey('prep_source_query')),
          name,
        );
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
        await tester.tap(find.byKey(ValueKey('lichess:${name.toLowerCase()}')));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.byTooltip('Remove RemoveMe'));
      await tester.tap(find.byTooltip('Remove RemoveMe'));
      await tester.pumpAndSettle();
      expect(find.text('Add source'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('prep_source_cancel')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => action!);
      expect(
        profiles.byId(profile.id)!.accounts.single.username,
        'ExistingHandle',
      );
      expect(tester.takeException(), isNull);
      await tester.runAsync(() => profiles.debugDrainWrites());
    },
  );

  testWidgets('changing one username still replaces only that account', (
    tester,
  ) async {
    const account = PrepAccount(
      source: PrepSource.chesscom,
      username: 'OldHandle',
    );
    late PrepProfile profile;
    Future<void>? action;
    final container = await pump(
      tester,
      Scaffold(
        body: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () =>
                action = prepChangeAccount(context, ref, profile, account),
            child: const Text('Start'),
          ),
        ),
      ),
      premium: true,
    );
    final profiles = container.read(prepProfilesProvider.notifier);
    profile = (await tester.runAsync(() async {
      final created = profiles.create(
        kind: PrepKind.opponent,
        name: 'Club Player',
        accounts: [
          account,
          const PrepAccount(
            source: PrepSource.chesscom,
            username: 'OtherHandle',
          ),
        ],
      );
      await profiles.debugDrainWrites();
      return created;
    }))!;
    await tester.runAsync(() => tester.tap(find.text('Start')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('prep_source_query')),
      'NewHandle',
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chesscom:newhandle')));
    await tester.pumpAndSettle();
    expect(find.text('Add source'), findsOneWidget);
    await tester.tap(find.text('Add source'));
    await tester.pumpAndSettle();
    // The account it replaces was never downloaded, so this one asks.
    await confirmDownload(tester, subtitle: 'NewHandle on Chess.com');
    await tester.runAsync(() => action!);
    await tester.runAsync(() => profiles.debugDrainWrites());
    await tester.pumpAndSettle();
    expect(profiles.byId(profile.id)!.accounts.map((a) => a.username), [
      'OtherHandle',
      'NewHandle',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'source actions and profile rating columns fit narrow phones with large text',
    (tester) async {
      const profile = PrepProfile(
        id: 'p',
        kind: PrepKind.opponent,
        name: 'Club Player',
        createdAtMs: 1,
        accounts: [
          PrepAccount(
            source: PrepSource.lichess,
            username: 'ClubPlayer',
            gameCount: 12,
            ratings: {'bullet': 1800, 'rapid': 2000, 'blitz': 1900},
          ),
        ],
      );
      await pump(
        tester,
        const PrepSourcesScreen(profileId: 'p'),
        scale: 2,
        overrides: [prepProfileProvider.overrideWith((ref, id) => profile)],
      );
      expect(find.text('ClubPlayer'), findsOneWidget);
      expect(find.byKey(const ValueKey('prep_download_scope')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('prep_add_source')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('prep_attach_chessever')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('prep_attach_lichess')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tapAt(const Offset(10, 600));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('prep_account_lichess:clubplayer')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Account settings'), findsOneWidget);
      expect(find.text('Edit download scope'), findsOneWidget);
      expect(find.text('Change username'), findsOneWidget);
      final close = find.text('Close');
      await tester.ensureVisible(close);
      expect(tester.takeException(), isNull);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.text('Account settings'), findsNothing);
      await pump(
        tester,
        Scaffold(
          body: PrepIdentity(profile: profile, onRating: (_) {}),
        ),
        scale: 2,
      );
      expect(find.text('1900'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'source settings open download and edit options without starting a sync',
    (tester) async {
      const account = PrepAccount(
        source: PrepSource.chesscom,
        username: 'SecondAccount',
      );
      const profile = PrepProfile(
        id: 'p',
        kind: PrepKind.opponent,
        name: 'Club Player',
        createdAtMs: 1,
        accounts: [account],
      );
      await pump(
        tester,
        const PrepSourcesScreen(profileId: 'p'),
        premium: true,
        overrides: [prepProfileProvider.overrideWith((ref, id) => profile)],
      );
      await tester.tap(
        find.byKey(const ValueKey('prep_account_chesscom:secondaccount')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Account settings'), findsOneWidget);
      await tester.tap(find.text('Download games'));
      await tester.pumpAndSettle();
      expect(find.text('SecondAccount on Chess.com'), findsOneWidget);
      expect(find.text('Time controls'), findsOneWidget);
      expect(find.text('Download'), findsOneWidget);
      expect(repo.syncCalls, 0);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Account settings'), findsOneWidget);
      final edit = find.text('Edit download scope');
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(find.text('Download options'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(repo.syncCalls, 0);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(edit, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(edit, findsNothing);
      expect(find.text('Sources'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'refreshing a source reports inside its popup, which then opens the profile',
    (tester) async {
      late PrepProfile profile;
      late PrepProfilesNotifier profiles;
      var profileOpened = 0;
      final container = await pump(
        tester,
        Consumer(
          builder: (context, ref, _) {
            final live = ref.watch(prepProfilesProvider).valueOrNull ?? [];
            return Scaffold(
              body: live.isEmpty
                  ? const SizedBox.shrink()
                  : PrepAccountRow(
                      profile: live.single,
                      account: live.single.accounts.single,
                      onOpenProfile: () => profileOpened++,
                    ),
            );
          },
        ),
        premium: true,
      );
      profiles = container.read(prepProfilesProvider.notifier);
      profile = (await tester.runAsync(() async {
        // A refresh starts with a completed download for this exact scope.
        final source = PrepAccount.fromPlayer(databasePlayer);
        final created = profiles.create(
          kind: PrepKind.opponent,
          name: 'Club Player',
          accounts: [
            source.copyWith(
              gameCount: 12,
              lastSyncAtMs: 1,
              syncedScope: source.downloadScope(DateTime.now()),
            ),
          ],
        );
        await profiles.debugDrainWrites();
        return created;
      }))!;
      await tester.pump();
      final account = profile.accounts.single;
      repo.deferSync = true;
      await tester.tap(find.byKey(ValueKey('prep_account_${account.key}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh games'));
      // The spinner never settles: pump by hand while the download runs.
      await tester.pump();
      await tester.pump();
      // The popup stays open and carries the progress itself.
      expect(repo.syncCalls, 1);
      expect(find.text('Stop download'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('prep_source_progress')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('prep_source_primary')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Stop download'));
      await tester.pump();
      await tester.pump();
      expect(container.read(prepSyncProvider), isEmpty);
      expect(find.text('Refresh games'), findsOneWidget);
      await tester.tap(find.text('Go to profile'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Refresh games'), findsNothing);
      expect(profileOpened, 1);
      await tester.runAsync(() => profiles.debugDrainWrites());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('without a subscription My Games links three sources and Prep '
      'holds three opponents', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    final container = await pump(
      tester,
      const MyPrepHomeScreen(),
      navigatorKey: nav,
      overrides: [
        prepAnalysisProvider.overrideWith(
          (ref, id) async => PrepAnalysis.empty(id),
        ),
      ],
    );
    unawaited(
      nav.currentState!.push<void>(
        MaterialPageRoute(builder: (_) => const MyPrepHomeScreen.myGames()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final profiles = container.read(prepProfilesProvider.notifier);
      for (final name in ['Rival', 'Second', 'Third']) {
        profiles.create(kind: PrepKind.opponent, name: name, accounts: []);
      }
      profiles.create(
        kind: PrepKind.mine,
        name: 'Me',
        accounts: const [
          PrepAccount(source: PrepSource.lichess, username: 'mine-one'),
          PrepAccount(source: PrepSource.lichess, username: 'mine-two'),
          PrepAccount(source: PrepSource.chesscom, username: 'mine-three'),
        ],
      );
      await profiles.debugDrainWrites();
    });
    await tester.pumpAndSettle();
    final fab = find.byKey(const ValueKey('prep_add_floating'));

    final sources = find.byType(PrepSourceTabs);
    PrepSourceTabs sourceTabs() => tester.widget<PrepSourceTabs>(sources);
    expect(find.byType(PlayerProfileScreen), findsOneWidget);
    expect(sourceTabs().tabs[sourceTabs().current].source, isNull);
    for (final label in [
      '@mine-three on Chess.com',
      '@mine-two on Lichess',
      'All sources',
    ]) {
      // The strip scrolls sideways when its segments outgrow the line.
      final segment = find.descendant(
        of: sources,
        matching: find.byTooltip(label),
      );
      await tester.ensureVisible(segment);
      await tester.pumpAndSettle();
      await tester.tap(segment);
      await tester.pumpAndSettle();
      expect(sourceTabs().tabs[sourceTabs().current].label, label);
    }
    expect(find.text('Stats · Premium'), findsOneWidget);

    // The profile plus opens the existing list even at the source limit.
    final manage = find.descendant(
      of: sources,
      matching: find.byTooltip('Manage sources'),
    );
    await tester.ensureVisible(manage);
    await tester.pumpAndSettle();
    await tester.tap(manage);
    await tester.pumpAndSettle();
    expect(find.byType(PrepSourcesScreen), findsOneWidget);
    expect(find.text('mine-one'), findsOneWidget);
    expect(find.text('mine-two'), findsOneWidget);
    expect(find.text('mine-three'), findsOneWidget);
    expect(find.text('Add a source'), findsNothing);
    expect(asked, isEmpty);

    // Only trying to add a fourth source asks for the subscription, not an ad.
    await tester.tap(find.byKey(const ValueKey('prep_add_source')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('prep_attach_lichess')));
    await tester.pumpAndSettle();
    expect(asked, [('prep_own_sources', false)]);
    expect(find.text('Add your accounts'), findsNothing);

    // So does a fourth opponent.
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Rival'), findsOneWidget);
    await tester.tap(fab);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chess.com').last);
    await tester.pumpAndSettle();
    expect(asked.last, ('prep_opponents', false));
    expect(find.text('Add a player'), findsNothing);

    // Subscribed, the sheet opens.
    grant = true;
    await tester.tap(fab);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chess.com').last);
    await tester.pumpAndSettle();
    expect(find.text('Add a player'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('prep_source_cancel')));
    await tester.pumpAndSettle();
    // Nothing kept past a limit is ever removed.
    final kept = container.read(prepProfilesProvider).valueOrNull ?? const [];
    expect(kept.where((p) => p.kind == PrepKind.opponent), hasLength(3));
    expect(
      kept.singleWhere((p) => p.kind == PrepKind.mine).accounts,
      hasLength(3),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('My Games is not one of the three opponents, and an opponent '
      'takes any number of sources', (tester) async {
    final container = await pump(tester, const MyPrepHomeScreen.myGames());
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final profiles = container.read(prepProfilesProvider.notifier);
      profiles.create(
        kind: PrepKind.opponent,
        name: 'Rival',
        accounts: const [
          PrepAccount(source: PrepSource.lichess, username: 'rival-one'),
          PrepAccount(source: PrepSource.lichess, username: 'rival-two'),
          PrepAccount(source: PrepSource.chesscom, username: 'rival-three'),
        ],
      );
      for (final name in ['Second', 'Third']) {
        profiles.create(kind: PrepKind.opponent, name: name, accounts: []);
      }
      // Every source detached: My Games asks again, like a new one.
      profiles.create(kind: PrepKind.mine, name: 'Me', accounts: []);
      await profiles.debugDrainWrites();
    });
    await tester.pumpAndSettle();

    // Three opponents kept: your own accounts still join without asking.
    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    expect(asked, isEmpty);
    expect(find.text('Add your accounts'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('prep_source_cancel')));
    await tester.pumpAndSettle();

    // A kept opponent takes a fourth source without asking.
    final element = tester.element(find.byType(MyPrepHomeScreen));
    final rival = (container.read(prepProfilesProvider).valueOrNull ?? const [])
        .firstWhere((p) => p.name == 'Rival');
    expect(await prepMayAttach(element, rival), isTrue);
    expect(asked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a free reader watches an ad or subscribes before statistics, '
      'Games and Build Tree open', (tester) async {
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
      gameCount: 3,
    );
    const profile = PrepProfile(
      id: 'p',
      kind: PrepKind.opponent,
      name: 'Club Player',
      createdAtMs: 1,
      accounts: [account],
    );
    final games = [
      for (var i = 0; i < 3; i++)
        PrepGame(
          index: i,
          source: account.source,
          sourcePath: PrepRepository.gamesFileName(account),
          white: 'ClubPlayer',
          black: 'Opponent $i',
          result: i == 0 ? '0-1' : '1-0',
          plies: 4,
          speed: PrepTimeControl.rapid,
          playerIsWhite: true,
        ),
    ];
    await pump(
      tester,
      const PrepProfileScreen(profileId: 'p'),
      size: const Size(390, 980),
      overrides: [
        prepProfileProvider.overrideWith((ref, id) => profile),
        prepAnalysisProvider.overrideWith(
          (ref, id) async => PrepAnalysis(profileId: id, games: games),
        ),
      ],
    );
    await tester.pumpAndSettle();
    // The bar opens Sources; the opponent's star is in its menu.
    expect(find.byTooltip('Manage sources'), findsOneWidget);
    await tester.tap(find.byType(CardMoreButton).first);
    await tester.pumpAndSettle();
    expect(find.text('Star'), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    // The summary is free to read.
    expect(find.text('Games analyzed'), findsOneWidget);

    // Declined, each stays as it was.
    await tester.tap(find.text('Wins'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('prep_filter_banner')), findsNothing);
    await tester.tap(find.text('Performance by colour'));
    await tester.pumpAndSettle();
    expect(find.text('As White'), findsNothing);
    await tester.tap(find.text('Games'));
    await tester.pumpAndSettle();
    expect(find.byType(PrepGamesTab), findsNothing);
    await tester.tap(find.text('Build Tree'));
    await tester.pumpAndSettle();
    expect(find.text('Opening trees'), findsNothing);
    expect(asked, [
      ('prep_statistics', true),
      ('prep_statistics', true),
      ('prep_games', true),
      ('build_tree', true),
    ]);
    // Nor can a swipe slide Games in.
    await tester.drag(find.text('Games analyzed'), const Offset(-280, 0));
    await tester.pumpAndSettle();
    expect(find.text('Games analyzed'), findsOneWidget);
    expect(find.byType(PrepGamesTab), findsNothing);

    // An ad watched, each opens.
    grant = true;
    await tester.tap(find.text('Performance by colour'));
    await tester.pumpAndSettle();
    expect(find.text('As White'), findsOneWidget);
    await tester.tap(find.text('Wins'));
    await tester.pumpAndSettle();
    // The tab names the two wins the choice leaves.
    await tester.tap(find.text('Games'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PrepGamesTab>(find.byType(PrepGamesTab)).games,
      hasLength(2),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a subscriber without a connection opens statistics, Games and '
      'Build Tree with no ad prompt', (tester) async {
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
      gameCount: 3,
    );
    const profile = PrepProfile(
      id: 'p',
      kind: PrepKind.opponent,
      name: 'Club Player',
      createdAtMs: 1,
      accounts: [account],
    );
    final games = [
      for (var i = 0; i < 3; i++)
        PrepGame(
          index: i,
          source: account.source,
          sourcePath: PrepRepository.gamesFileName(account),
          white: 'ClubPlayer',
          black: 'Opponent $i',
          result: i == 0 ? '0-1' : '1-0',
          plies: 4,
          speed: PrepTimeControl.rapid,
          playerIsWhite: true,
        ),
    ];
    final now = DateTime.now();
    // Neither RevenueCat nor the entitlement function answers; only the
    // Premium this device confirmed while it was last online remains.
    final container = await pump(
      tester,
      const PrepProfileScreen(profileId: 'p'),
      size: const Size(390, 980),
      subscription: () => SubscriptionNotifier(
        revenueCat: OfflineRevenueCat(() async => null),
        offlineCache: MemoryPremiumCache({
          'reader': OfflinePremiumSnapshot(
            verifiedAt: now.subtract(const Duration(days: 1)),
            expiresAt: now.add(const Duration(days: 20)),
          ),
        }),
        currentUserId: () => 'reader',
      ),
      overrides: [
        prepProfileProvider.overrideWith((ref, id) => profile),
        prepAnalysisProvider.overrideWith(
          (ref, id) async => PrepAnalysis(profileId: id, games: games),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(container.read(subscriptionProvider).isSubscribed, isTrue);

    await tester.tap(find.text('Performance by colour'));
    await tester.pumpAndSettle();
    expect(find.text('As White'), findsOneWidget);
    await tester.tap(find.text('Wins'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Games'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PrepGamesTab>(find.byType(PrepGamesTab)).games,
      hasLength(2),
    );
    await tester.tap(find.text('Build Tree'));
    await tester.pumpAndSettle();
    expect(find.byType(PrepTreesTab), findsOneWidget);
    expect(asked, isEmpty);
    expect(tester.takeException(), isNull);
    // The notifier's hourly sync timer goes with the container.
    container.dispose();
  });

  group('a "new games" push opens the profile on Games', () {
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'durarbayli',
      gameCount: 2,
    );
    const profile = PrepProfile(
      id: 'p',
      kind: PrepKind.opponent,
      name: 'Vasif Durarbayli',
      createdAtMs: 1,
      accounts: [account],
    );
    final games = [
      for (var i = 0; i < 2; i++)
        PrepGame(
          index: i,
          source: account.source,
          sourcePath: PrepRepository.gamesFileName(account),
          white: 'durarbayli',
          black: 'Opponent $i',
          result: '1-0',
          plies: 4,
          speed: PrepTimeControl.blitz,
          playerIsWhite: true,
        ),
    ];
    final overrides = [
      prepProfileProvider.overrideWith((ref, id) => profile),
      prepAnalysisProvider.overrideWith(
        (ref, id) async => PrepAnalysis(profileId: id, games: games),
      ),
    ];

    testWidgets('a Premium reader lands on Games at once', (tester) async {
      await pump(
        tester,
        const PrepProfileScreen(
          profileId: 'p',
          initialTab: prepProfileGamesTab,
        ),
        premium: true,
        overrides: overrides,
      );
      await tester.pumpAndSettle();
      expect(find.byType(PrepGamesTab), findsOneWidget);
      expect(asked, isEmpty);
      expect(tester.takeException(), isNull);
    });

    for (final granted in [false, true]) {
      testWidgets('a free reader is asked first, as the tab asks '
          '(${granted ? 'granted' : 'declined'})', (tester) async {
        grant = granted;
        await pump(
          tester,
          const PrepProfileScreen(
            profileId: 'p',
            initialTab: prepProfileGamesTab,
          ),
          overrides: overrides,
        );
        await tester.pumpAndSettle();
        expect(asked, [('prep_games', true)]);
        expect(
          find.byType(PrepGamesTab),
          granted ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Games analyzed'),
          granted ? findsNothing : findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('opened any other way it starts on About', (tester) async {
      await pump(
        tester,
        const PrepProfileScreen(profileId: 'p'),
        premium: true,
        overrides: overrides,
      );
      await tester.pumpAndSettle();
      expect(find.text('Games analyzed'), findsOneWidget);
      expect(find.byType(PrepGamesTab), findsNothing);
    });
  });

  group('tapping a Prep "new games" push, through the notification router', () {
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'durarbayli',
      gameCount: 2,
    );
    const player = PrepProfile(
      id: 'vasif',
      kind: PrepKind.opponent,
      name: 'Vasif Durarbayli',
      createdAtMs: 1,
      accounts: [account],
    );
    final games = [
      for (var i = 0; i < 2; i++)
        PrepGame(
          index: i,
          source: account.source,
          sourcePath: PrepRepository.gamesFileName(account),
          white: 'durarbayli',
          black: 'Opponent $i',
          result: '1-0',
          plies: 4,
          speed: PrepTimeControl.blitz,
          playerIsWhite: true,
        ),
    ];

    /// The app with [profiles] on the device, and the tap of the push
    /// onesignal-dispatch sends (FCM: every value a string).
    Future<_WatchRemote> tapPush(
      WidgetTester tester,
      List<PrepProfile> profiles, {
      List<String> unstarsNotSent = const [],
    }) async {
      File('${directory.path}/prep/profiles.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'profiles': [for (final p in profiles) p.toJson()],
            'unwatch': unstarsNotSent,
          }),
        );
      final remote = _WatchRemote();
      final navigatorKey = GlobalKey<NavigatorState>();
      late WidgetRef captured;
      DeepLinkService.instance.dispose();
      addTearDown(DeepLinkService.instance.detachNotificationRouter);
      addTearDown(DeepLinkService.instance.dispose);
      final host = Consumer(
        builder: (_, ref, _) {
          captured = ref;
          return const SizedBox.shrink();
        },
      );
      await pump(
        tester,
        host,
        premium: true,
        navigatorKey: navigatorKey,
        onGenerateRoute: (settings) =>
            MaterialPageRoute<void>(settings: settings, builder: (_) => host),
        overrides: [
          // A push opens for a reader with a session (a guest's too).
          signedInAuthOverride(),
          prepWatchRemoteProvider.overrideWithValue(remote),
          prepAnalysisProvider.overrideWith(
            (ref, id) async => PrepAnalysis(profileId: id, games: games),
          ),
        ],
      );
      DeepLinkService.instance.attachNotificationRouter(navigatorKey, captured);
      DeepLinkService.notifyAppReady();
      DeepLinkService.instance.ingestNotificationData(const {
        'type': 'prep_games_added',
        'prep_profile_id': 'vasif',
        'added': '7',
        // Added by the notification service on the way to the phone.
        'url': '',
        'delivery_id': '5b1c9f0e-0d1a-4c7e-9a52-0f3c6d2e8a11',
        'campaign_id': '856a94b6-a8e3-4529-9abb-b344b431c8bd',
      });
      await tester.pumpAndSettle();
      return remote;
    }

    testWidgets('a starred player opens on their Games tab', (tester) async {
      final remote = await tapPush(tester, [player.copyWith(watching: true)]);
      final screen = tester.widget<PrepProfileScreen>(
        find.byType(PrepProfileScreen),
      );
      expect(screen.profileId, 'vasif');
      expect(screen.initialTab, prepProfileGamesTab);
      expect(screen.newGames, 7);
      expect(find.byType(PrepGamesTab), findsOneWidget);
      expect(find.text('Vasif Durarbayli played 7 new games.'), findsOneWidget);
      expect(remote.calls.where((c) => c.startsWith('unwatch')), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a player held here whose unstar never reached the server '
        'still opens on their Games tab, and the pushes stop', (tester) async {
      final remote = await tapPush(tester, [player], unstarsNotSent: ['vasif']);
      final screen = tester.widget<PrepProfileScreen>(
        find.byType(PrepProfileScreen),
      );
      expect(screen.profileId, 'vasif');
      expect(screen.initialTab, prepProfileGamesTab);
      expect(screen.newGames, 7);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(remote.calls, contains('unwatch vasif'));
    });

    testWidgets('a player starred on another device opens My Prep, says so, '
        'and keeps the star until the reader stops it', (tester) async {
      final remote = await tapPush(tester, const []);
      expect(find.byType(PrepProfileScreen), findsNothing);
      expect(find.byType(MyPrepHomeScreen), findsOneWidget);
      expect(
        find.text('This player is starred on another of your devices.'),
        findsOneWidget,
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(remote.calls.where((c) => c.startsWith('unwatch')), isEmpty);

      await tester.tap(find.text('Stop alerts'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(remote.calls, contains('unwatch vasif'));
    });
  });

  testWidgets('a free reader is asked before a Prep database in the Library '
      'lists its games', (tester) async {
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
    );
    const profile = PrepProfile(
      id: 'p',
      kind: PrepKind.opponent,
      name: 'Club Player',
      createdAtMs: 1,
      accounts: [account],
    );
    await pump(
      tester,
      const PrepLibraryFolderScreen(profileId: 'p'),
      overrides: [
        prepProfileProvider.overrideWith((ref, id) => profile),
        prepAnalysisProvider.overrideWith(
          (ref, id) async => PrepAnalysis(profileId: id, games: const []),
        ),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combined'));
    await tester.pumpAndSettle();
    expect(asked, [('prep_games', true)]);
    expect(find.byType(PrepLibraryDatabaseScreen), findsNothing);

    grant = true;
    await tester.tap(find.text('Combined'));
    await tester.pumpAndSettle();
    expect(find.byType(PrepLibraryDatabaseScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Prep database in the Library searches from its floating '
      'button, over the whole page', (tester) async {
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
      lastSyncAtMs: 1,
      gameCount: 3,
    );
    const profile = PrepProfile(
      id: 'p',
      kind: PrepKind.opponent,
      name: 'Club Player',
      createdAtMs: 1,
      accounts: [account],
    );
    final games = [
      for (final (i, black) in const [
        'Najdorf Fan',
        'Opponent A',
        'Opponent B',
      ].indexed)
        PrepGame(
          index: i,
          source: account.source,
          sourcePath: PrepRepository.gamesFileName(account),
          white: 'ClubPlayer',
          black: black,
          result: '1-0',
          plies: 4,
          speed: PrepTimeControl.blitz,
          playerIsWhite: true,
        ),
    ];
    await pump(
      tester,
      const PrepLibraryFolderScreen(profileId: 'p'),
      premium: true,
      overrides: [
        prepProfileProvider.overrideWith((ref, id) => profile),
        prepAnalysisProvider.overrideWith(
          (ref, id) async => PrepAnalysis(profileId: id, games: games),
        ),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combined'));
    await tester.pumpAndSettle();
    expect(find.byType(PrepLibraryDatabaseScreen), findsOneWidget);

    // The list's top is the list's own: no search row and no up arrow; the
    // search floats in the thumb's reach.
    expect(find.byType(PlayerGamesSearchBar), findsNothing);
    expect(find.byTooltip('Filter and sort games'), findsNothing);
    expect(find.byType(ScrollToTopButton), findsNothing);
    expect(
      find.text('Loaded all 3 games', skipOffstage: false),
      findsOneWidget,
    );
    final fab = find.byKey(const ValueKey('prep_library_search_fab'));
    expect(fab.hitTestable(), findsOneWidget);

    // No line of its own over the list: the count, layout and Filters are
    // the search header's.
    expect(find.byType(PlayerGamesListToolbar), findsNothing);
    expect(find.text('3 games'), findsNothing);
    expect(find.byTooltip(BoardViewToggleButton.label), findsNothing);
    // The header's menu keeps what acts on the games listed.
    await tester.tap(find.byType(CardMoreButton));
    await tester.pumpAndSettle();
    expect(find.text('Save these 3 games to Library'), findsOneWidget);
    expect(find.text('Filter games'), findsNothing);
    expect(find.text('Show as grid'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Save these 3 games to Library'), findsNothing);

    // Filters that leave nothing to save take the menu away but keep its
    // place, so the title holds still.
    final title = tester.getCenter(find.text('Combined'));
    tester
        .widget<PrepGamesTab>(find.byType(PrepGamesTab))
        .onFilterChanged(const PrepFilter(speed: PrepTimeControl.rapid));
    await tester.pumpAndSettle();
    expect(find.text('No matching games'), findsOneWidget);
    expect(find.byType(CardMoreButton), findsNothing);
    expect(tester.getCenter(find.text('Combined')), title);
    tester
        .widget<PrepGamesTab>(find.byType(PrepGamesTab))
        .onFilterChanged(const PrepFilter());
    await tester.pumpAndSettle();
    expect(find.byType(CardMoreButton), findsOneWidget);
    expect(tester.getCenter(find.text('Combined')), title);

    // The page's own way back, where it comes back to once the search
    // closes.
    final back = tester.getCenter(find.byTooltip('Back'));
    final list = tester.state(find.byType(PrepGamesTab));
    final searchFilters = find.byKey(const ValueKey('prep_search_filters'));

    // The search opens in the header's place, the cursor in its field, and
    // the same list narrows under it as the reader types.
    await tester.tap(fab);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('prep_library_games_search'));
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(find.text('Combined').hitTestable(), findsNothing);
    // The button stays for the glass to fly back into, out of reach.
    expect(fab.hitTestable(), findsNothing);
    // X's row: the field from the gutter, the list's Filters outside it,
    // then Cancel, its word on the gutter. The chevron went with the
    // page's header.
    _expectSearchRow(
      tester,
      closeKey: const ValueKey('prep_library_search_close'),
      filters: searchFilters,
    );
    expect(find.byTooltip(BoardViewToggleButton.label), findsOneWidget);
    await tester.enterText(field, 'najdorf');
    await tester.pump();
    // The field says what is searched: no summary row pushes in over the
    // list, which is the same list, narrowed.
    expect(find.textContaining('filter active'), findsNothing);
    expect(
      find.text('Loaded all 1 games', skipOffstage: false),
      findsOneWidget,
    );
    expect(find.byType(PlayerGamesListToolbar), findsNothing);
    expect(tester.state(find.byType(PrepGamesTab)), same(list));

    // While searching the Filters stand at the search header's end, before
    // Cancel, as on every searched list.
    expect(searchFilters.hitTestable(), findsOneWidget);
    await tester.tap(searchFilters);
    await tester.pumpAndSettle();
    expect(find.byType(GameFilterDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(GameFilterDialog), findsNothing);
    expect(field, findsOneWidget);

    // A search that finds nothing leaves the menu nothing to act on: it
    // goes (never an empty menu) and comes back with the games.
    await tester.enterText(field, 'nobody plays this');
    await tester.pump();
    expect(find.text('No matches for "nobody plays this"'), findsOneWidget);
    // The list tells its count after the frame that built it.
    await tester.pump();
    expect(find.byType(CardMoreButton), findsNothing);
    await tester.tap(find.byKey(const ValueKey('search_no_matches_clear')));
    await tester.pumpAndSettle();
    expect(field, findsOneWidget);
    expect(find.byType(CardMoreButton), findsOneWidget);
    expect(
      find.text('Loaded all 3 games', skipOffstage: false),
      findsOneWidget,
    );
    await tester.enterText(field, 'najdorf');
    await tester.pump();

    // System back leaves the search, not the database, and clears it.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PrepLibraryDatabaseScreen), findsOneWidget);
    expect(field, findsNothing);
    expect(find.text('Combined'), findsOneWidget);
    expect(
      find.text('Loaded all 3 games', skipOffstage: false),
      findsOneWidget,
    );

    // So does Cancel.
    await tester.tap(fab);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'fan');
    await tester.pump();
    expect(
      find.text('Loaded all 1 games', skipOffstage: false),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('prep_library_search_close')));
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(fab.hitTestable(), findsOneWidget);
    expect(
      find.text('Loaded all 3 games', skipOffstage: false),
      findsOneWidget,
    );
    // Opened and closed twice, the list is the one it always was.
    expect(tester.state(find.byType(PrepGamesTab)), same(list));
    expect(tester.getCenter(find.byTooltip('Back')), back);

    // With the search closed, back leaves the database.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PrepLibraryDatabaseScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Build Tree remains usable when games analysis fails', (
    tester,
  ) async {
    const profile = PrepProfile(
      id: 'p',
      kind: PrepKind.opponent,
      name: 'Unlisted Player',
      createdAtMs: 1,
    );
    await pump(
      tester,
      const PrepProfileScreen(profileId: 'p'),
      premium: true,
      overrides: [
        prepProfileProvider.overrideWith((ref, id) => profile),
        prepAnalysisProvider.overrideWith(
          (ref, id) async => throw StateError('fixture failure'),
        ),
      ],
    );
    await tester.pump();
    await tester.tap(find.text('Build Tree'));
    await tester.pumpAndSettle();
    expect(find.text('Opening trees'), findsOneWidget);
    expect(find.text('Combined'), findsOneWidget);
    expect(find.text('Add source'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final light in [false, true]) {
    testWidgets(
      'tree filters apply to every tree and cancel or reset in ${light ? 'light' : 'dark'} theme',
      (tester) async {
        const profile = PrepProfile(
          id: 'p',
          kind: PrepKind.opponent,
          name: 'ClubPlayer',
          createdAtMs: 1,
          accounts: [
            PrepAccount(
              source: PrepSource.lichess,
              username: 'ClubPlayer',
              gameCount: 12,
            ),
          ],
        );
        await pump(
          tester,
          Scaffold(
            body: PrepTreesTab(profile: profile, onSources: () {}),
          ),
          light: light,
          scale: 2,
          overrides: [
            gameTreeBuiltProvider.overrideWith((ref, scope) async => false),
          ],
        );
        await tester.pumpAndSettle();
        Iterable<BuildTreeButton> buttons() =>
            tester.widgetList<BuildTreeButton>(find.byType(BuildTreeButton));
        expect(buttons(), hasLength(2));
        expect(find.text('Both colours'), findsNothing);
        expect(find.text('All clocks'), findsNothing);
        expect(find.text('Sources'), findsNothing);

        await tester.tap(find.byTooltip('Filter opening trees'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Both colours'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('As Black').last);
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(
          tester.element(find.text('All clocks')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('All clocks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Blitz').last);
        await tester.pumpAndSettle();
        expect(buttons().every((b) => b.color == null), isTrue);
        expect(buttons().every((b) => b.timeControl == null), isTrue);
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(
          buttons().every((b) => b.color == GamebasePlayerColor.black),
          isTrue,
        );
        expect(
          buttons().every((b) => b.timeControl == TimeControl.blitz),
          isTrue,
        );
        expect(find.text('As Black · Blitz'), findsOneWidget);

        await tester.tap(find.byTooltip('Filter opening trees'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('As Black'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('As White').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close filters'));
        await tester.pumpAndSettle();
        expect(
          buttons().every((b) => b.color == GamebasePlayerColor.black),
          isTrue,
        );

        await tester.tap(find.byTooltip('Filter opening trees'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        expect(buttons().every((b) => b.color == null), isTrue);
        expect(buttons().every((b) => b.timeControl == null), isTrue);
        expect(find.text('As Black · Blitz'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'About keeps combined results after a source filter in ${light ? 'light' : 'dark'} theme',
      (tester) async {
        const online = PrepAccount(
          source: PrepSource.lichess,
          username: 'ClubPlayer',
          ratings: {'rapid': 1900},
        );
        const other = PrepAccount(
          source: PrepSource.chesscom,
          username: 'ClubPlayer',
        );
        const empty = PrepAccount(
          source: PrepSource.chesscom,
          username: 'NoGames',
        );
        const profile = PrepProfile(
          id: 'p',
          kind: PrepKind.opponent,
          name: 'Club Player',
          createdAtMs: 1,
          accounts: [online, other, empty],
        );
        final games = [
          PrepGame(
            index: 0,
            source: online.source,
            sourcePath: PrepRepository.gamesFileName(online),
            white: 'ClubPlayer',
            black: 'Opponent',
            result: '1-0',
            plies: 4,
            speed: PrepTimeControl.rapid,
            playerIsWhite: true,
          ),
          for (final i in [1, 2])
            PrepGame(
              index: i,
              source: other.source,
              sourcePath: PrepRepository.gamesFileName(other),
              white: 'ClubPlayer',
              black: 'Opponent $i',
              result: '0-1',
              plies: 4,
              speed: PrepTimeControl.blitz,
              playerIsWhite: true,
            ),
        ];
        // The empty source's games are read until the test lets them land.
        final emptyRead = Completer<void>();
        await pump(
          tester,
          const PrepProfileScreen(profileId: 'p'),
          light: light,
          scale: 2,
          premium: true,
          overrides: [
            prepProfileProvider.overrideWith((ref, id) => profile),
            prepAnalysisProvider.overrideWith(
              (ref, id) async => PrepAnalysis(profileId: id, games: games),
            ),
            prepSourceAnalysisProvider.overrideWith((ref, scope) async {
              if (scope.accountKey == empty.key) await emptyRead.future;
              return PrepAnalysis(
                profileId: scope.profileId,
                games: scope.accountKey == empty.key ? [] : [games.first],
              );
            }),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.text('Overall Performance'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
        expect(find.textContaining('Ratings from'), findsNothing);
        expect(find.text('Sources'), findsNothing);
        expect(
          find.byTooltip('Filter and sort games').hitTestable(),
          findsNothing,
        );

        // A rating narrows About to its clock where it stands, and the
        // Games tab says how many games that leaves.
        await tester.tap(find.text('1900'));
        await tester.pumpAndSettle();
        expect(find.byType(PrepGamesTab), findsNothing);
        expect(find.text('Overall Performance'), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('prep_filter_count')))
              .data,
          '1 of 3',
        );
        expect(find.text('Games 1'), findsOneWidget);

        await tester.tap(find.text('Games 1'));
        await tester.pumpAndSettle();
        final tab = tester.widget<PrepGamesTab>(find.byType(PrepGamesTab));
        expect(tab.games, hasLength(1));
        expect(tab.filter.accountKey, isNull);
        expect(tab.filter.speed, PrepTimeControl.rapid);
        // Once Games is open its tab has nothing left to announce.
        expect(find.text('Games 1'), findsNothing);
        // Games searches from its floating button, which counts the filter
        // About chose (the list has no line of its own); while the search is
        // open the search header's Filters count it, at the header's end.
        expect(find.byTooltip('Filter and sort games'), findsNothing);
        final searchFilters = find.byKey(const ValueKey('prep_search_filters'));
        expect(find.byType(PlayerGamesListToolbar), findsNothing);
        expect(find.text('1 filter · 1 game'), findsNothing);
        final fab = find.byKey(const ValueKey('prep_search_fab'));
        expect(fab.hitTestable(), findsOneWidget);
        expect(
          find.descendant(of: fab, matching: find.byType(SearchCountBadge)),
          findsOneWidget,
        );
        final list = tester.state(find.byType(PrepGamesTab));
        final back = tester.getCenter(find.byTooltip('Back'));
        await tester.tap(fab);
        await tester.pumpAndSettle();
        expect(searchFilters.hitTestable(), findsOneWidget);
        expect(
          find.descendant(
            of: searchFilters,
            matching: find.byType(SearchCountBadge),
          ),
          findsOneWidget,
        );
        // X's row over the Games tab's own list, narrowed as the reader
        // types and given back whole: the field from the gutter, Filters
        // outside it, then Cancel on the gutter. The page's chevron went
        // with its header and comes back where it was.
        _expectSearchRow(
          tester,
          closeKey: const ValueKey('prep_search_close'),
          filters: searchFilters,
        );
        final field = find.byKey(const ValueKey('prep_games_search'));
        await tester.enterText(field, 'nobody plays this');
        await tester.pump();
        // The words echoed; the filter narrows too, so its action clears
        // the filters.
        expect(find.text('No matches for "nobody plays this"'), findsOneWidget);
        expect(find.text('Clear filters'), findsOneWidget);
        expect(searchFilters.hitTestable(), findsOneWidget);
        await tester.enterText(field, '');
        await tester.pump();
        expect(tester.state(find.byType(PrepGamesTab)), same(list));

        await tester.tap(searchFilters);
        await tester.pumpAndSettle();
        await tester.tap(find.text('All attached sources').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chess.com · NoGames').last);
        await tester.pumpAndSettle();
        // Choosing a source while searching keeps the list on screen while
        // that source's games are read: the same list, under the Games
        // lists' quiet line, never the page's "Reading games…" message.
        final quietLine = find.byKey(const ValueKey('games_list_refetch_line'));
        await tester.tap(find.text('Apply'));
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(find.text('Reading games…'), findsNothing);
          expect(tester.state(find.byType(PrepGamesTab)), same(list));
        }
        expect(field, findsOneWidget);
        expect(quietLine, findsOneWidget);
        expect(
          find.text('Loaded all 1 games', skipOffstage: false),
          findsOneWidget,
        );
        emptyRead.complete();
        await tester.pumpAndSettle();
        expect(quietLine, findsNothing);
        expect(tester.state(find.byType(PrepGamesTab)), same(list));
        expect(find.text('No matching games'), findsOneWidget);
        expect(searchFilters.hitTestable(), findsOneWidget);
        await tester.tap(searchFilters);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<PrepGamesTab>(find.byType(PrepGamesTab)).games,
          hasLength(3),
        );
        // Cancel closes the search, back on Games with its tabs; the
        // filters, reset, leave the button's count with them.
        await tester.tap(find.byKey(const ValueKey('prep_search_close')));
        await tester.pumpAndSettle();
        expect(field, findsNothing);
        expect(find.text('Games').hitTestable(), findsOneWidget);
        expect(
          find.descendant(of: fab, matching: find.byType(SearchCountBadge)),
          findsNothing,
        );
        expect(tester.getCenter(find.byTooltip('Back')), back);

        await tester.tap(find.text('About'));
        await tester.pumpAndSettle();
        expect(find.text('3'), findsOneWidget);
        expect(
          find.byTooltip('Filter and sort games').hitTestable(),
          findsNothing,
        );
        // Sources are picked in the tabs under the page tabs, as on a
        // player's profile: About holds no switch of its own.
        expect(find.byType(PrepAccountSwitch), findsNothing);
        expect(find.byType(PrepSourceTabs), findsOneWidget);
        expect(find.byType(PrepAccountsTitle), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'About and Games read one source alone or all together in ${light ? 'light' : 'dark'} theme',
      (tester) async {
        const online = PrepAccount(
          source: PrepSource.lichess,
          username: 'ClubPlayer',
          ratings: {'rapid': 1900},
          gameCount: 1,
        );
        // Two sources of one kind: their marks alone would be alike.
        const other = PrepAccount(
          source: PrepSource.chesscom,
          username: 'ClubPlayer',
          ratings: {'rapid': 2100},
          gameCount: 2,
        );
        const empty = PrepAccount(
          source: PrepSource.chesscom,
          username: 'NoGames',
        );
        const slow = PrepAccount(
          source: PrepSource.manual,
          username: 'Slow',
          gameCount: 4,
        );
        const profile = PrepProfile(
          id: 'p',
          kind: PrepKind.opponent,
          name: 'Club Player',
          createdAtMs: 1,
          accounts: [online, other, empty, slow],
        );
        PrepGame game(int i, PrepAccount account, String result) => PrepGame(
          index: i,
          source: account.source,
          sourcePath: PrepRepository.gamesFileName(account),
          white: 'ClubPlayer',
          black: 'Opponent $i',
          result: result,
          plies: 4,
          speed: PrepTimeControl.rapid,
          playerIsWhite: true,
        );
        final mine = {
          online.key: [game(0, online, '1-0')],
          other.key: [game(1, other, '0-1'), game(2, other, '0-1')],
          empty.key: <PrepGame>[],
          slow.key: [for (var i = 3; i < 7; i++) game(i, slow, '1-0')],
        };
        // One source's games take their time to be read.
        final read = Completer<void>();
        // A phone's status bar and home indicator: a list left to pad
        // itself would sit lower than one that is told how.
        tester.view.padding = const FakeViewPadding(top: 177, bottom: 102);
        tester.view.viewPadding = const FakeViewPadding(top: 177, bottom: 102);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewPadding);
        await pump(
          tester,
          // Opened from a source's popup, a profile starts on that source.
          PrepProfileScreen(profileId: 'p', accountKey: other.key),
          light: light,
          premium: true,
          overrides: [
            prepProfileProvider.overrideWith((ref, id) => profile),
            prepAnalysisProvider.overrideWith(
              (ref, id) async => PrepAnalysis(
                profileId: id,
                games: [for (final games in mine.values) ...games],
              ),
            ),
            prepSourceAnalysisProvider.overrideWith((ref, scope) async {
              if (scope.accountKey == slow.key) await read.future;
              return PrepAnalysis(
                profileId: scope.profileId,
                games: mine[scope.accountKey]!,
              );
            }),
          ],
        );
        await tester.binding.setSurfaceSize(const Size(500, 900));
        await tester.pumpAndSettle();
        expect(find.byType(PlayerProfileScreen), findsOneWidget);
        final sources = find.byType(PrepSourceTabs);
        PrepSourceTabs tabs() => tester.widget<PrepSourceTabs>(sources);
        expect(tabs().tabs[tabs().current].label, '@ClubPlayer on Chess.com');
        Future<void> pick(String label, {bool settle = true}) async {
          // The strip scrolls sideways when its segments outgrow the line.
          final segment = find.descendant(
            of: sources,
            matching: find.byTooltip(label),
          );
          await tester.ensureVisible(segment);
          await tester.pumpAndSettle();
          await tester.tap(segment);
          if (settle) {
            await tester.pumpAndSettle();
          } else {
            await tester.pump();
          }
          expect(tabs().tabs[tabs().current].label, label);
        }

        await pick('@NoGames on Chess.com');
        expect(find.text('Download'), findsOneWidget);
        await pick('Slow, PGN file', settle: false);
        expect(find.text('Reading downloaded games…'), findsOneWidget);
        read.complete();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Games'));
        await tester.pumpAndSettle();
        List<PrepGame> games() =>
            tester.widget<PrepGamesTab>(find.byType(PrepGamesTab)).games;
        expect(games().map((g) => g.source), everyElement(PrepSource.manual));
        expect(games(), hasLength(4));
        await pick('All sources');
        expect(games(), hasLength(7));
        await pick('@ClubPlayer on Lichess');
        expect(games().single.source, PrepSource.lichess);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a switch too wide for its line brings the chosen source into '
      'view', (tester) async {
    final accounts = [
      for (final name in ['First', 'Second', 'Third', 'Fourth'])
        PrepAccount(source: PrepSource.lichess, username: name),
    ];
    String? chosen = accounts.last.key;
    await pump(
      tester,
      Scaffold(
        body: Center(
          child: SizedBox(
            width: 200,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: StatefulBuilder(
                builder: (context, setState) => PrepAccountSwitch(
                  accounts: accounts,
                  selectedKey: chosen,
                  onSelected: (key) => setState(() => chosen = key),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final line = tester.getRect(find.byType(SingleChildScrollView));
    Rect at(PrepAccount account) =>
        tester.getRect(find.byKey(ValueKey('prep_switch_${account.key}')));
    // Opened on its last source, the line starts where that source shows.
    expect(
      tester.getSize(find.byType(PrepAccountSwitch)).width,
      greaterThan(200),
    );
    expect(at(accounts.last).right, lessThanOrEqualTo(line.right + 0.5));
    expect(at(accounts.first).left, lessThan(line.left));
    // Every source is named: four of one kind would be four alike marks.
    for (final account in accounts) {
      expect(find.text(account.username), findsOneWidget);
    }
    await tester.tap(find.text('Third'));
    await tester.pumpAndSettle();
    expect(chosen, accounts[2].key);
    // Already in view, so the line holds still.
    expect(at(accounts.last).right, lessThanOrEqualTo(line.right + 0.5));
    await tester.dragFrom(line.center, const Offset(400, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('prep_switch_all')));
    await tester.pumpAndSettle();
    expect(chosen, isNull);
    expect(
      tester.getRect(find.byKey(const ValueKey('prep_switch_all'))).left,
      greaterThanOrEqualTo(line.left - 0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a profile unfolds its sources under the combined card and folds them away',
    (tester) async {
      final container = await pump(
        tester,
        const MyPrepHomeScreen(),
        premium: true,
        // The profile a source's popup opens has nothing to index here.
        overrides: [
          prepAnalysisProvider.overrideWith(
            (ref, id) async => PrepAnalysis.empty(id),
          ),
          prepSourceAnalysisProvider.overrideWith(
            (ref, scope) async => PrepAnalysis.empty(scope.profileId),
          ),
        ],
      );
      await tester.runAsync(() async {
        final profiles = container.read(prepProfilesProvider.notifier);
        profiles.create(
          kind: PrepKind.opponent,
          name: 'Unsourced',
          accounts: [],
        );
        profiles.create(
          kind: PrepKind.opponent,
          name: 'Club Player',
          accounts: const [
            PrepAccount(
              source: PrepSource.chesscom,
              username: 'SecondAccount',
              gameCount: 8,
              lastSyncAtMs: 1,
            ),
            PrepAccount(
              source: PrepSource.lichess,
              username: 'ClubPlayer',
              gameCount: 4,
              lastSyncAtMs: 1,
            ),
          ],
        );
        await profiles.debugDrainWrites();
      });
      await tester.pumpAndSettle();
      Finder card(String name) => find.ancestor(
        of: find.text(name),
        matching: find.byType(PrepProfileCard),
      );
      Finder more(Finder within) =>
          find.descendant(of: within, matching: find.byType(CardMoreButton));
      await tester.tap(more(card('Club Player')));
      await tester.pumpAndSettle();
      expect(find.text('Show in Library'), findsOneWidget);
      expect(find.text('Export combined PGN'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Club Player'));
      await tester.pumpAndSettle();
      expect(find.text('Show in Library'), findsOneWidget);
      expect(find.text('Export combined PGN'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      const lichess = ValueKey('prep_account_lichess:clubplayer');
      const chesscom = ValueKey('prep_account_chesscom:secondaccount');
      final attach = find.text('Add source');
      final openProfile = find.text('Open profile');

      // Folded, the list is the combined cards alone.
      expect(find.text('12 games'), findsOneWidget);
      expect(find.byKey(lichess), findsNothing);
      expect(find.byType(PrepAccountRow), findsNothing);
      expect(attach, findsNothing);
      // A profile with no sources has nothing to unfold, but its text ends
      // where every other row's does.
      expect(find.byTooltip('Show sources'), findsOneWidget);
      expect(
        tester.getRect(more(card('Unsourced'))).left,
        tester.getRect(more(card('Club Player'))).left,
      );
      expect(
        tester.getSize(find.byTooltip('Show sources')),
        const Size(44, 44),
      );
      final cardAt = tester.getRect(card('Club Player'));
      final moreAt = tester.getRect(more(card('Club Player')));
      // One rule per profile, drawn by the list: folded, it lies along the
      // card's own bottom edge, where the card would have ruled itself.
      Finder rule(String name) => find.ancestor(
        of: card(name),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.position == DecorationPosition.foreground,
        ),
      );
      bool selfRuled(String name) => tester
          .widget<FigmaPlayerCard>(
            find.descendant(
              of: card(name),
              matching: find.byType(FigmaPlayerCard),
            ),
          )
          .showDivider;
      for (final name in ['Unsourced', 'Club Player']) {
        expect(rule(name), findsOneWidget);
        expect(selfRuled(name), isFalse);
        expect(
          tester.getRect(rule(name)).bottom,
          tester.getRect(card(name)).bottom,
        );
      }

      await tester.tap(find.byTooltip('Show sources'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hide sources'), findsOneWidget);
      // The combined card holds still; its sources follow in list order.
      expect(tester.getRect(card('Club Player')), cardAt);
      expect(find.text('12 games'), findsOneWidget);
      expect(find.text('4 games'), findsOneWidget);
      expect(find.text('8 games'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(lichess)).dy,
        lessThan(tester.getTopLeft(find.byKey(chesscom)).dy),
      );
      // Both more buttons stand in one column.
      expect(
        tester.getCenter(more(find.byKey(lichess))).dx,
        moreOrLessEquals(moreAt.center.dx, epsilon: 0.5),
      );
      // Still one rule, now under the sources: nothing is ruled between the
      // card and what belongs to it.
      expect(rule('Club Player'), findsOneWidget);
      expect(selfRuled('Club Player'), isFalse);
      expect(
        tester.getRect(rule('Club Player')).bottom,
        greaterThan(tester.getRect(find.byKey(chesscom)).bottom),
      );

      // The list stays as it was left after visiting Players.
      await tester.tap(find.text('Players'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profiles'));
      await tester.pumpAndSettle();
      expect(find.byType(PrepAccountRow), findsNWidgets(2));

      // Add source ends the list of sources, as one more row of it; Open
      // profile follows the list.
      expect(attach, findsOneWidget);
      expect(
        tester.getTopLeft(attach).dy,
        greaterThan(tester.getBottomLeft(find.byKey(chesscom)).dy),
      );
      expect(
        tester.getTopLeft(openProfile).dy,
        greaterThan(tester.getBottomLeft(attach).dy),
      );
      await tester.ensureVisible(attach);
      await tester.tap(attach);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lichess'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('prep_source_query')),
        'ClubPlayer',
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(find.text('Already added'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('prep_source_cancel')));
      await tester.pumpAndSettle();
      expect(attach, findsOneWidget);

      // A source's popup leads to that source's own profile.
      await tester.tap(find.byKey(lichess));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Go to profile'));
      await tester.tap(find.text('Go to profile'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PrepProfileScreen>(find.byType(PrepProfileScreen))
            .accountKey,
        'lichess:clubplayer',
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Hide sources'));
      await tester.pumpAndSettle();
      expect(find.byType(PrepAccountRow), findsNothing);
      expect(attach, findsNothing);
      expect(tester.getRect(card('Club Player')), cardAt);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a FIDE-linked opponent stars and unstars from its Prep row '
      'menu, which asks before it notifies', (tester) async {
    final container = await pump(tester, const MyPrepHomeScreen());
    final profiles = container.read(prepProfilesProvider.notifier);
    late String id;
    await tester.runAsync(() async {
      id = profiles
          .create(
            kind: PrepKind.opponent,
            name: 'Fide Player',
            fideIdentity: '1503014',
            accounts: const [
              PrepAccount(
                source: PrepSource.lichess,
                username: 'FidePlayer',
                gameCount: 4,
                lastSyncAtMs: 1,
              ),
            ],
          )
          .id;
      await profiles.debugDrainWrites();
    });
    await tester.pumpAndSettle();
    expect(profiles.byId(id)!.fideId, '1503014');
    final row = find.ancestor(
      of: find.text('Fide Player'),
      matching: find.byType(PrepProfileCard),
    );
    // The row holds no star of its own: its menu carries the Prep star.
    expect(find.byType(PrepWatchStar), findsNothing);
    Future<void> openMenu() async {
      await tester.tap(
        find.descendant(of: row, matching: find.byType(CardMoreButton)),
      );
      await tester.pumpAndSettle();
    }

    await openMenu();
    expect(find.text('Unstar'), findsNothing);
    await tester.tap(find.text('Star'));
    await tester.pumpAndSettle();
    expect(find.text('Get notifications for this player?'), findsOneWidget);
    await tester.tap(find.text('Just star'));
    await tester.pumpAndSettle();
    var saved = profiles.byId(id)!;
    expect(saved.isStarred, isTrue);
    expect(saved.watching, isFalse);

    // A long press opens the same menu, now offering the unstar.
    await tester.longPress(find.text('Fide Player'));
    await tester.pumpAndSettle();
    expect(find.text('Star'), findsNothing);
    await tester.tap(find.text('Unstar'));
    await tester.pumpAndSettle();
    expect(find.text('Get notifications for this player?'), findsNothing);
    saved = profiles.byId(id)!;
    expect(saved.isStarred, isFalse);
    expect(saved.fideId, '1503014');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'profile filters stay in a popup and apply only on confirmation',
    (tester) async {
      const account = PrepAccount(
        source: PrepSource.lichess,
        username: 'ClubPlayer',
      );
      const profile = PrepProfile(
        id: 'p',
        kind: PrepKind.opponent,
        name: 'ClubPlayer',
        createdAtMs: 1,
        accounts: [account],
      );
      var filter = const PrepFilter();
      await pump(
        tester,
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => PrepFilterButton(
              active: filter.isActive,
              onPressed: () async {
                final next = await showPrepFilterDialog(
                  context: context,
                  profile: profile,
                  currentFilter: filter,
                );
                if (next != null) setState(() => filter = next);
              },
            ),
          ),
        ),
      );
      expect(find.text('All dates'), findsNothing);
      expect(find.text('Both'), findsNothing);
      await tester.tap(find.byTooltip('Filter and sort games'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All dates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 days').last);
      await tester.pumpAndSettle();
      expect(filter.window, PrepStatsWindow.all);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(filter.window, PrepStatsWindow.thirtyDays);
      await tester.tap(find.byTooltip('Filter and sort games'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 days'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 year').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close filters'));
      await tester.pumpAndSettle();
      expect(filter.window, PrepStatsWindow.thirtyDays);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'advanced filters preserve the source, exact clock, colour and player result',
    (tester) async {
      const account = PrepAccount(
        source: PrepSource.lichess,
        username: 'ClubPlayer',
      );
      const profile = PrepProfile(
        id: 'p',
        kind: PrepKind.opponent,
        name: 'ClubPlayer',
        createdAtMs: 1,
        accounts: [account],
      );
      final initial = PrepFilter(
        source: account.source,
        accountKey: account.key,
        speed: PrepTimeControl.bullet,
        side: PrepSide.black,
        outcome: PrepOutcome.win,
      );
      PrepFilter? selected;
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => selected = await showPrepFilterDialog(
                context: context,
                profile: profile,
                currentFilter: initial,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
        scale: 2,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.text('More game filters')),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('More game filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Filters').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(selected?.accountKey, account.key);
      expect(selected?.speed, PrepTimeControl.bullet);
      expect(selected?.side, PrepSide.black);
      expect(selected?.outcome, PrepOutcome.win);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a choice on About narrows it where it stands, and a second '
      'tap gives it up', (tester) async {
    PrepGame game(
      int i,
      String result, {
      required String eco,
      required String opponent,
      PrepTimeControl speed = PrepTimeControl.blitz,
    }) => PrepGame(
      index: i,
      source: PrepSource.lichess,
      white: 'ClubPlayer',
      black: opponent,
      result: result,
      plies: 60,
      playerIsWhite: true,
      whiteElo: 1900,
      blackElo: 1800,
      eco: eco,
      speed: speed,
      date: DateTime.utc(2025 - i ~/ 12, 3),
    );
    final games = [
      // A dozen openings met in blitz, each less often than the last.
      for (var line = 0; line < 12; line++)
        for (var n = 0; n < 12 - line; n++)
          game(
            line * 12 + n,
            n.isEven ? '1-0' : '0-1',
            eco: 'B${10 + line}',
            opponent: 'Rival ${line % 3}',
          ),
      // One opening alone was played at the slow clock.
      for (var n = 0; n < 2; n++)
        game(
          200 + n,
          '1/2-1/2',
          eco: 'C65',
          opponent: 'Slow Rival',
          speed: PrepTimeControl.classical,
        ),
    ];
    final facets = PrepFacets(games);
    var filter = const PrepFilter(source: PrepSource.lichess);
    await pump(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => PrepOverviewTab(
            profile: const PrepProfile(
              id: 'p',
              kind: PrepKind.opponent,
              name: 'ClubPlayer',
              createdAtMs: 1,
            ),
            stats: filter.stats(facets),
            total: games.length,
            filter: filter,
            onFilterChanged: (next) => setState(() => filter = next),
          ),
        ),
      ),
    );
    // Short enough that the lists opened below reach well past the fold.
    await tester.binding.setSurfaceSize(const Size(430, 500));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('As White'), findsNothing);
    const banner = ValueKey('prep_filter_banner');
    String count() => tester
        .widget<Text>(find.byKey(const ValueKey('prep_filter_count')))
        .data!;
    expect(find.byKey(banner), findsNothing);

    // A result is taken in place; the counts beside it stay to choose from.
    final winsAt = tester.getRect(find.text('Wins'));
    await tester.tap(find.text('Wins'));
    await tester.pumpAndSettle();
    expect(filter.outcome, PrepOutcome.win);
    expect(filter.source, PrepSource.lichess);
    expect(count(), '42 of 80');
    expect(find.text('36'), findsOneWidget);
    // The banner names the result too, above the count that was tapped.
    await tester.tap(find.text('Wins').last);
    await tester.pumpAndSettle();
    expect(filter.outcome, isNull);
    expect(find.byKey(banner), findsNothing);
    expect(tester.getRect(find.text('Wins')), winsAt);

    // With the lists open, a clock chosen below them leaves the openings
    // above it two rows instead of ten. The row tapped stays under the
    // finger all the same.
    for (final panel in ['Opening repertoire', 'Time controls']) {
      await tester.ensureVisible(find.text(panel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(panel));
      await tester.pumpAndSettle();
    }
    expect(find.text('As White'), findsOneWidget);
    expect(find.textContaining('B10'), findsOneWidget);
    await tester.ensureVisible(find.text('Classical'));
    await tester.pumpAndSettle();
    final clockAt = tester.getRect(find.text('Classical'));
    await tester.tap(find.text('Classical'));
    await tester.pump();
    expect(filter.speed, PrepTimeControl.classical);
    // The banner over the statistics names the clock as well. A chosen row
    // is a hundredth larger, which is all that its text has moved.
    expect(
      tester.getRect(find.text('Classical').last).top,
      closeTo(clockAt.top, 0.5),
    );
    await tester.pumpAndSettle();
    expect(count(), '2 of 80');
    // The openings are now the slow clock's own, the other clock still
    // listed beside the chosen one.
    expect(find.textContaining('B10'), findsNothing);
    expect(find.textContaining('C65'), findsOneWidget);
    expect(find.text('Blitz'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // An opening is taken with its colour, and given up alone.
    await tester.ensureVisible(find.textContaining('C65'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('C65'));
    await tester.pumpAndSettle();
    expect(filter.eco, 'C65');
    expect(filter.side, PrepSide.white);
    await tester.tap(find.textContaining('C65').last);
    await tester.pumpAndSettle();
    expect(filter.eco, isNull);
    expect(filter.side, PrepSide.white);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rating figures of several sources name the one source whose '
      'scale they are on', (tester) async {
    const database = PrepAccount(
      source: PrepSource.chessever,
      username: 'Player, Local',
      externalId: 'player-uuid',
    );
    const first = PrepAccount(source: PrepSource.lichess, username: 'One');
    const second = PrepAccount(source: PrepSource.lichess, username: 'Two');
    const profile = PrepProfile(
      id: 'p',
      kind: PrepKind.opponent,
      name: 'Local Player',
      createdAtMs: 1,
      accounts: [database, first, second],
    );
    var index = 0;
    PrepGame game(PrepAccount account, int elo, int day) => PrepGame(
      index: index++,
      source: account.source,
      sourcePath: '/prep/${PrepRepository.gamesFileName(account)}',
      white: 'Player',
      black: 'Opponent',
      result: '1-0',
      plies: 60,
      whiteElo: elo,
      blackElo: elo - 100,
      date: DateTime.utc(2026, 3, day),
      speed: PrepTimeControl.blitz,
      playerIsWhite: true,
    );
    final games = [
      for (var day = 1; day <= 3; day++) game(database, 2600, day),
      // More games than the database, on a site's higher scale.
      for (var day = 1; day <= 5; day++) game(second, 3000, day),
      game(first, 2900, 1),
    ];
    Future<void> show(PrepStats stats) async {
      await pump(
        tester,
        Scaffold(
          body: PrepOverviewTab(
            profile: profile,
            stats: stats,
            filter: const PrepFilter(),
          ),
        ),
      );
      await tester.binding.setSurfaceSize(const Size(430, 1600));
      await tester.pumpAndSettle();
      // The panel remembers being open from one showing to the next.
      if (find.text('Game length').evaluate().isEmpty) {
        await tester.tap(find.text('More statistics'));
        await tester.pumpAndSettle();
      }
    }

    // Together they follow the profile's main source, whatever its share.
    final together = PrepStats.of(
      games,
      ratingAccount: PrepRepository.gamesFileName(database),
    );
    await show(together);
    expect(together.averageOpponent, 2500);
    expect(find.text('2600'), findsNWidgets(2));
    expect(find.textContaining('Rating history · ChessEver'), findsOneWidget);
    const scaleNote = ValueKey('prep_rating_scale');
    expect(
      tester.widget<Text>(find.byKey(scaleNote)).data,
      startsWith('Rating figures are from ChessEver games only'),
    );

    // Two usernames on one site are told apart by name.
    final site = PrepStats.of([
      for (final g in games)
        if (g.source == PrepSource.lichess) g,
    ]);
    await show(site);
    expect(site.averageOpponent, 2900);
    expect(
      find.textContaining('Rating history · Lichess · Two'),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.byKey(scaleNote)).data,
      startsWith('Rating figures are from Lichess · Two games only'),
    );

    // One source is one scale: nothing to explain.
    await show(
      PrepStats.of([
        for (final g in games)
          if (g.sourcePath.endsWith(PrepRepository.gamesFileName(first))) g,
      ]),
    );
    expect(find.byKey(scaleNote), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('freshness never starts the first game download', () async {
    final container = ProviderContainer(
      overrides: [prepRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    await _loaded(container);
    final profiles = container.read(prepProfilesProvider.notifier);
    final profile = profiles.create(
      kind: PrepKind.opponent,
      name: 'Club',
      accounts: [
        const PrepAccount(source: PrepSource.lichess, username: 'club'),
      ],
    );
    final sync = container.read(prepSyncProvider.notifier);
    sync.refreshStale([profile]);
    await Future<void>.delayed(Duration.zero);
    expect(repo.syncCalls, 0);
    profiles.edit(
      profile.id,
      (p) => p.replaceAccount(
        p.accounts.single.copyWith(lastSyncAtMs: 1, gameCount: 1),
      ),
    );
    sync.refreshStale([profiles.byId(profile.id)!]);
    await Future<void>.delayed(Duration.zero);
    expect(repo.syncCalls, 1);
    await profiles.debugDrainWrites();
  });

  test('the retry schedule grows fourfold to a day, spread by a fifth', () {
    Duration at(int failures, {double roll = 0.5}) =>
        prepRetryDelay(failures, roll: roll);
    expect(at(1), const Duration(minutes: 2));
    expect(at(2), const Duration(minutes: 8));
    expect(at(3), const Duration(minutes: 32));
    expect(at(4), const Duration(minutes: 128));
    expect(at(5), const Duration(minutes: 512));
    expect(at(6), kPrepRetryMax);
    expect(at(60), kPrepRetryMax);
    expect(at(1, roll: 0), const Duration(seconds: 96));
    expect(at(1, roll: 0.999), lessThan(const Duration(seconds: 144)));
    expect(at(6, roll: 0.999), kPrepRetryMax);
    expect(prepRetryDelay(1, permanent: true, roll: 0.5), kPrepRetryMax);
    expect(
      prepRetryDelay(1, retryAfter: const Duration(minutes: 10), roll: 0.5),
      const Duration(minutes: 10),
    );
    expect(
      prepRetryDelay(3, retryAfter: const Duration(seconds: 30), roll: 0.5),
      const Duration(minutes: 32),
    );
  });

  test('a failed background refresh never marks downloaded games as failed, '
      'waits across a restart, and recovers by itself', () async {
    var container = ProviderContainer(
      overrides: [prepRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(() => container.dispose());
    await _loaded(container);
    var profiles = container.read(prepProfilesProvider.notifier);
    var sync = container.read(prepSyncProvider.notifier);
    const offline = 'Could not reach ChessEver (offline). Try again shortly.';
    PrepAccount live(String id) => profiles.byId(id)!.accounts.single;

    // Downloaded long ago, so launch finds it stale; the connection drops.
    final mine = profiles.create(
      kind: PrepKind.mine,
      name: 'Me',
      accounts: [
        const PrepAccount(
          source: PrepSource.lichess,
          username: 'me',
          lastSyncAtMs: 1,
          gameCount: 120,
        ),
      ],
    );
    repo.syncFailure = const PrepException(offline);
    final before = DateTime.now().millisecondsSinceEpoch;
    sync.refreshStale([profiles.byId(mine.id)!]);
    await Future<void>.delayed(Duration.zero);
    expect(repo.syncCalls, 1);
    expect(live(mine.id).error, isNull);
    expect(live(mine.id).gameCount, 120);
    expect(live(mine.id).lastSyncAtMs, 1);
    expect(live(mine.id).failedAttempts, 1);
    final wait = live(mine.id).retryAtMs! - before;
    expect(
      wait,
      greaterThanOrEqualTo(const Duration(seconds: 95).inMilliseconds),
    );
    expect(
      wait,
      lessThanOrEqualTo(const Duration(seconds: 145).inMilliseconds),
    );

    // Coming back straight away, or reopening the app, waits it out.
    sync.refreshStale([profiles.byId(mine.id)!]);
    await Future<void>.delayed(Duration.zero);
    expect(repo.syncCalls, 1);
    await profiles.debugDrainWrites();
    container.dispose();
    container = ProviderContainer(
      overrides: [prepRepositoryProvider.overrideWithValue(repo)],
    );
    await _loaded(container);
    profiles = container.read(prepProfilesProvider.notifier);
    sync = container.read(prepSyncProvider.notifier);
    expect(live(mine.id).failedAttempts, 1);
    sync.refreshStale([profiles.byId(mine.id)!]);
    await Future<void>.delayed(Duration.zero);
    expect(repo.syncCalls, 1);

    // A second failure waits four times longer.
    profiles.edit(
      mine.id,
      (p) => p.replaceAccount(p.accounts.single.copyWith(retryAtMs: 1)),
    );
    sync.refreshStale([profiles.byId(mine.id)!]);
    await Future<void>.delayed(Duration.zero);
    expect(repo.syncCalls, 2);
    expect(live(mine.id).failedAttempts, 2);
    expect(
      live(mine.id).retryAtMs! - DateTime.now().millisecondsSinceEpoch,
      greaterThan(const Duration(minutes: 6).inMilliseconds),
    );

    // Once its wait is over and the server answers, it recovers by itself.
    repo.syncFailure = null;
    profiles.edit(
      mine.id,
      (p) => p.replaceAccount(p.accounts.single.copyWith(retryAtMs: 1)),
    );
    sync.refreshStale([profiles.byId(mine.id)!]);
    await Future<void>.delayed(Duration.zero);
    expect(repo.syncCalls, 3);
    expect(live(mine.id).failedAttempts, 0);
    expect(live(mine.id).retryAtMs, isNull);
    expect(live(mine.id).error, isNull);

    // An account that kept an earlier failure is retried, and a success
    // clears it.
    final earlier = profiles.create(
      kind: PrepKind.opponent,
      name: 'Rival',
      accounts: [
        const PrepAccount(
          source: PrepSource.chesscom,
          username: 'rival',
          lastSyncAtMs: 1,
          gameCount: 40,
          error: offline,
        ),
      ],
    );
    expect(live(earlier.id).downloadError, isNull);
    sync.refreshStale([profiles.byId(earlier.id)!]);
    await Future<void>.delayed(Duration.zero);
    expect(repo.syncCalls, 4);
    expect(live(earlier.id).error, isNull);
    await profiles.debugDrainWrites();
  });

  test('a download the reader starts never waits, and says why it failed; '
      'what asking again cannot fix waits a day', () async {
    final container = ProviderContainer(
      overrides: [prepRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    await _loaded(container);
    final profiles = container.read(prepProfilesProvider.notifier);
    final sync = container.read(prepSyncProvider.notifier);
    PrepAccount live(String id) => profiles.byId(id)!.accounts.single;
    final day = kPrepRetryMax.inMilliseconds;

    final rival = profiles.create(
      kind: PrepKind.opponent,
      name: 'Rival',
      accounts: [
        PrepAccount(
          source: PrepSource.lichess,
          username: 'rival',
          lastSyncAtMs: 1,
          gameCount: 40,
          failedAttempts: 3,
          retryAtMs: DateTime.now().millisecondsSinceEpoch + day,
        ),
      ],
    );
    const missing = PrepException(
      'Lichess has no account "rival".',
      permanent: true,
    );
    repo.syncFailure = missing;
    expect(
      await sync.syncAccount(rival.id, live(rival.id), force: true),
      missing.message,
    );
    expect(repo.syncCalls, 1);
    expect(live(rival.id).error, missing.message);
    expect(live(rival.id).downloadError, isNull);
    expect(live(rival.id).failedAttempts, 4);
    expect(
      live(rival.id).retryAtMs! - DateTime.now().millisecondsSinceEpoch,
      greaterThan((day * 0.75).round()),
    );

    // A busy server's own wait is honoured.
    repo.syncFailure = const PrepException(
      'Lichess is limiting downloads. Try again in a minute.',
      retryAfter: Duration(hours: 3),
    );
    final busy = profiles.create(
      kind: PrepKind.opponent,
      name: 'Busy',
      accounts: [
        const PrepAccount(
          source: PrepSource.lichess,
          username: 'busy',
          lastSyncAtMs: 1,
          gameCount: 9,
        ),
      ],
    );
    sync.refreshStale([profiles.byId(busy.id)!]);
    await Future<void>.delayed(Duration.zero);
    expect(
      live(busy.id).retryAtMs! - DateTime.now().millisecondsSinceEpoch,
      greaterThan(const Duration(minutes: 170).inMilliseconds),
    );

    // A first download with nothing to show reads as failed.
    final first = profiles.create(
      kind: PrepKind.opponent,
      name: 'New',
      accounts: [const PrepAccount(source: PrepSource.lichess, username: 'n')],
    );
    await sync.syncAccount(first.id, live(first.id));
    expect(live(first.id).downloadError, isNotNull);
    await profiles.debugDrainWrites();
  });

  test('background refreshes download three accounts at a time', () async {
    final container = ProviderContainer(
      overrides: [prepRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    await _loaded(container);
    final profiles = container.read(prepProfilesProvider.notifier);
    final mine = profiles.create(
      kind: PrepKind.mine,
      name: 'Me',
      accounts: [
        for (final name in ['one', 'two', 'three', 'four'])
          PrepAccount(
            source: PrepSource.lichess,
            username: name,
            lastSyncAtMs: 1,
            gameCount: 5,
          ),
      ],
    );
    final sync = container.read(prepSyncProvider.notifier);
    final gate = repo.syncGate = Completer<void>();
    sync.refreshStale([profiles.byId(mine.id)!]);
    await Future<void>.delayed(Duration.zero);
    // Three workers take the first three at once, in queue order; the
    // fourth waits for a worker to finish.
    expect(repo.synced, ['one', 'two', 'three']);
    expect(container.read(prepSyncProvider), hasLength(3));

    repo.syncGate = null;
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(repo.synced, ['one', 'two', 'three', 'four']);
    expect(container.read(prepSyncProvider), isEmpty);
    await profiles.debugDrainWrites();
  });

  testWidgets('pulling the Games list down refreshes the profile', (
    tester,
  ) async {
    const game = PrepGame(
      index: 0,
      source: PrepSource.lichess,
      white: 'club',
      black: 'Opponent',
      result: '1-0',
      plies: 4,
      playerIsWhite: true,
    );
    final container = await pump(
      tester,
      Consumer(
        builder: (context, ref, _) {
          final profile = ref
              .watch(prepProfilesProvider)
              .valueOrNull
              ?.firstOrNull;
          if (profile == null) return const SizedBox.shrink();
          return Scaffold(
            body: PrepGamesTab(
              profile: profile,
              analysis: PrepAnalysis(
                profileId: profile.id,
                games: const [game],
              ),
              games: const [game],
              filter: const PrepFilter(),
              onFilterChanged: (_) {},
            ),
          );
        },
      ),
      premium: true,
    );
    final profiles = container.read(prepProfilesProvider.notifier);
    profiles.create(
      kind: PrepKind.opponent,
      name: 'Club',
      accounts: [
        const PrepAccount(
          source: PrepSource.lichess,
          username: 'club',
          lastSyncAtMs: 1,
          gameCount: 1,
        ),
      ],
    );
    await tester.pump();
    expect(find.byType(PrepGamesTab), findsOneWidget);
    expect(repo.syncCalls, 0);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 420));
    // The indicator settles into place, then asks for the refresh. No
    // pumpAndSettle here: its spinner turns for as long as the refresh runs.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(repo.syncCalls, 1, reason: 'the pull asks the source for new games');
    // The refresh then saves the profile: file calls that finish in real
    // time, each resuming on the next frame. Step both until it is done and
    // the indicator has left.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(profiles.byId(profiles.state.requireValue.single.id), isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('game search and shared filters work with large text', (
    tester,
  ) async {
    PrepFilter? selected;
    await pump(
      tester,
      Scaffold(
        body: PrepGamesTab(
          analysis: PrepAnalysis.empty('p'),
          games: const [],
          filter: const PrepFilter(),
          onFilterChanged: (filter) => selected = filter,
        ),
      ),
      scale: 2,
    );
    final field = find.byType(TextField);
    // The row grows with the text, so the search line is never cut.
    expect(
      tester.getSize(find.byType(PlayerGamesSearchBar)).height,
      greaterThanOrEqualTo(48),
    );
    await tester.enterText(field, 'Sicilian');
    await tester.pump();
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await tester.tap(find.byTooltip('Filter and sort games'));
    await tester.pumpAndSettle();
    final dialog = tester.widget<GameFilterDialog>(
      find.byType(GameFilterDialog),
    );
    expect(dialog.showOpeningFilter, isTrue);
    expect(dialog.showFinishFilter, isTrue);
    expect(dialog.showRatingRange, isTrue);
    expect(dialog.showSortSection, isTrue);
    expect(dialog.showLiveFilter, isFalse);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Apply Filters'));
    await tester.pumpAndSettle();
    expect(selected?.base, GameFilter.defaultFilter());
    expect(tester.takeException(), isNull);
  });

  testWidgets('pasted PGN imports without a name and asks only on a tie', (
    tester,
  ) async {
    var calls = 0;
    final received = <(String, String?)>[];
    await pump(
      tester,
      PrepImportDialog(
        pickFiles: () async => null,
        onImport: (inputs, {player}) async {
          calls++;
          received.add((inputs.single.pgn, player));
          if (calls == 1) throw const PrepException('No playable games');
          if (player == null) {
            return const PrepPgnReading(
              candidates: [
                PrepPgnCandidate('Carlsen, Magnus', 14),
                PrepPgnCandidate('Nepomniachtchi, Ian', 14),
              ],
            );
          }
          return PrepPgnReading(names: [player], games: 14);
        },
      ),
      scale: 1.8,
    );
    final pgnField = find.byKey(const ValueKey('prep_import_pgn'));
    expect(find.text('Choose files'), findsOneWidget);
    await tester.enterText(pgnField, '[White "A"]');
    await tester.pump();
    await tester.tap(find.text('Import'));
    await tester.pump();
    expect(find.text('No playable games'), findsOneWidget);
    expect(tester.widget<TextField>(pgnField).controller!.text, '[White "A"]');

    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.text('Whose games are these?'), findsOneWidget);
    await tester.tap(find.text('Nepomniachtchi, Ian'));
    await tester.pumpAndSettle();
    expect(received.last, ('[White "A"]', 'Nepomniachtchi, Ian'));
    expect(tester.takeException(), isNull);
  });
}
