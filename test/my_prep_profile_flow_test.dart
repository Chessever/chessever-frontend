import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/my_prep_home_screen.dart';
import 'package:chessever2/screens/my_prep/library/prep_library.dart';
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart';
import 'package:chessever2/screens/my_prep/prep_sources_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/services/prep_index.dart';
import 'package:chessever2/services/game_tree/game_tree_builder.dart';
import 'package:chessever2/services/game_tree/game_tree_codec.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/services/prep_watch.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart'
    show PrepSourceTabs;
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:chessever2/widgets/card_context_menu.dart' show CardMoreButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:dio/dio.dart';

import 'my_prep_sources_test.dart' show databasePlayer, sourceGame;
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

Future<void> _loaded(ProviderContainer container) async {
  final ready = Completer<void>();
  final sub = container.listen(prepProfilesProvider, (_, state) {
    if (!state.isLoading && !ready.isCompleted) ready.complete();
  }, fireImmediately: true);
  await ready.future;
  sub.close();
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

  /// Walks the add dialog's download pages, one per chosen account.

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
      'Chess.com · mine-three',
      'Lichess · mine-two',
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
}
