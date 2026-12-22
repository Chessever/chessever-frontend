import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_index.dart';
import 'package:chessever2/services/game_tree/game_tree_builder.dart';
import 'package:chessever2/services/game_tree/game_tree_codec.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:dio/dio.dart';

import 'my_prep_sources_test.dart' show databasePlayer, sourceGame;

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

  setUp(() {
    directory = Directory.systemTemp.createTempSync('prep_flow_');
    repo = _PickerRepository();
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

  /// Lets a running attach reach its download prompt, then confirms it.

  /// Taps a control of the add dialog, scrolling its card when a short
  /// screen leaves the control below the fold.

  /// Walks the add dialog's download pages, one per chosen account.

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
