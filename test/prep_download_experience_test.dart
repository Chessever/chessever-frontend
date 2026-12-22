import 'dart:async';
import 'dart:io';

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A repository whose downloads behave as the test directs: succeed, fail,
/// report the server still preparing, or wait at a gate the test opens.
class _FakeRepository extends PrepRepository {
  _FakeRepository()
    : super(
        GamebaseRepository(
          Dio(),
          baseUrl: 'https://example.test',
          apiKey: 'fixture',
        ),
      );

  int syncCalls = 0;
  Completer<void>? gate;
  Object? failure;
  bool preparing = false;
  bool hangUntilCanceled = false;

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
    if (gate case final gate?) await gate.future;
    if (hangUntilCanceled) throw await cancelToken!.whenCancel;
    if (preparing) {
      throw const PrepPreparingTimeoutException(
        preparedGames: 40,
        expectedGames: 100,
      );
    }
    if (failure case final error?) throw error;
    onProgress?.call(
      const PrepSyncProgress(
        PrepSyncStage.preparing,
        preparedGames: 10,
        expectedGames: 100,
      ),
    );
    return account.copyWith(
      lastSyncAtMs: 123,
      syncedScope: account.downloadScope(DateTime.now()),
      gameCount: 42,
    );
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

  group('progress words and estimates', () {
    test('counts carry separators', () {
      expect(prepProgressCount(0), '0');
      expect(prepProgressCount(999), '999');
      expect(prepProgressCount(1234567), '1,234,567');
    });

    test('an estimate needs a total ahead and a measured rate', () {
      expect(
        prepEtaEstimate(
          preparedGames: 50,
          expectedGames: 100,
          gamesPerSecond: null,
        ),
        isNull,
      );
      expect(
        prepEtaEstimate(
          preparedGames: 50,
          expectedGames: null,
          gamesPerSecond: 10,
        ),
        isNull,
      );
      expect(
        prepEtaEstimate(
          preparedGames: 100,
          expectedGames: 100,
          gamesPerSecond: 10,
        ),
        isNull,
      );
      expect(
        prepEtaEstimate(
          preparedGames: 50,
          expectedGames: 100,
          gamesPerSecond: 10,
        ),
        const Duration(seconds: 5),
      );
    });

    test('estimates read in seconds, minutes, then hours', () {
      expect(prepEtaText(const Duration(seconds: 40)), 'about 40 sec left');
      expect(prepEtaText(const Duration(seconds: 100)), 'about 2 min left');
      expect(prepEtaText(const Duration(minutes: 45)), 'about 45 min left');
      expect(prepEtaText(const Duration(hours: 1)), 'about 1 hour left');
      expect(prepEtaText(const Duration(hours: 3)), 'about 3 hours left');
    });

    test('preparing lines tell counts, an estimate, or neither honestly', () {
      String message(PrepSyncProgress progress, {double? rate}) =>
          prepSyncProgressMessage(
            source: PrepSource.lichess,
            progress: progress,
            gamesPerSecond: rate,
          );

      expect(
        message(const PrepSyncProgress(PrepSyncStage.preparing)),
        'Collecting games from Lichess',
      );
      expect(
        message(
          const PrepSyncProgress(PrepSyncStage.preparing, preparedGames: 1240),
        ),
        'Collecting games from Lichess · 1,240 so far',
      );
      expect(
        message(
          const PrepSyncProgress(
            PrepSyncStage.preparing,
            preparedGames: 120,
            expectedGames: 100,
          ),
          rate: 10,
        ),
        'Collecting games from Lichess · 120 so far',
      );
      expect(
        message(
          const PrepSyncProgress(
            PrepSyncStage.preparing,
            preparedGames: 50,
            expectedGames: 110,
          ),
          rate: 12,
        ),
        'Collecting games from Lichess · 50 of 110 · about 10 sec left',
      );
      // No measured rate yet: counts without an invented finish time.
      expect(
        message(
          const PrepSyncProgress(
            PrepSyncStage.preparing,
            preparedGames: 50,
            expectedGames: 110,
          ),
        ),
        'Collecting games from Lichess · 50 of 110',
      );
    });

    test('the waiting line carries the last counts', () {
      expect(
        prepSyncWaitingMessage(preparedGames: null, expectedGames: null),
        startsWith('Still preparing on our server'),
      );
      expect(
        prepSyncWaitingMessage(preparedGames: 40, expectedGames: 100),
        'Still preparing on our server · 40 of about 100',
      );
    });
  });

  test('a pending download survives the account JSON round trip', () {
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
      pendingDownloadAtMs: 99,
      pendingForceRefresh: true,
    );
    final restored = PrepAccount.fromJson(account.toJson())!;
    expect(restored.hasPendingDownload, isTrue);
    expect(restored.pendingDownloadAtMs, 99);
    expect(restored.pendingForceRefresh, isTrue);
    expect(
      restored.copyWith(clearPendingDownload: true).hasPendingDownload,
      isFalse,
    );
  });

  late Directory directory;
  late _FakeRepository repo;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('prep_download_');
    repo = _FakeRepository();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => directory.path,
        );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    repo.dispose();
    // A download's last file write can land while the folder is being emptied,
    // which fails the delete ("Directory not empty").
    for (var attempt = 1; directory.existsSync(); attempt++) {
      try {
        directory.deleteSync(recursive: true);
      } on FileSystemException {
        if (attempt == 5) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  Future<ProviderContainer> loadedContainer() async {
    final container = ProviderContainer(
      overrides: [prepRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    await _loaded(container);
    return container;
  }

  PrepProfile opponentWith(
    PrepProfilesNotifier profiles,
    List<PrepAccount> accounts,
  ) => profiles.create(
    kind: PrepKind.opponent,
    name: 'ClubPlayer',
    accounts: accounts,
  );

  Future<void> untilIdle(ProviderContainer container) async {
    for (var i = 0; i < 200; i++) {
      if (container.read(prepSyncProvider).isEmpty) return;
      await pumpEventQueue();
    }
    fail('download never went idle');
  }

  test('a first download is pending while it runs and lands clear', () async {
    final container = await loadedContainer();
    final profiles = container.read(prepProfilesProvider.notifier);
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
    );
    final profile = opponentWith(profiles, [account]);
    final gate = repo.gate = Completer<void>();

    final pending = container
        .read(prepSyncProvider.notifier)
        .syncAccount(profile.id, account, force: true);
    await pumpEventQueue();
    final running = profiles.byId(profile.id)!.accounts.single;
    expect(running.hasPendingDownload, isTrue);
    expect(running.pendingForceRefresh, isTrue);
    expect(
      container.read(prepSyncProvider)[account.key]?.message,
      'Collecting games from Lichess',
    );

    gate.complete();
    expect(await pending, isNull);
    final landed = profiles.byId(profile.id)!.accounts.single;
    expect(landed.hasPendingDownload, isFalse);
    expect(landed.gameCount, 42);
    expect(container.read(prepSyncProvider), isEmpty);
    await profiles.debugDrainWrites();
  });

  test('preparing past the polling budget waits instead of failing', () async {
    final container = await loadedContainer();
    final profiles = container.read(prepProfilesProvider.notifier);
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
    );
    final profile = opponentWith(profiles, [account]);
    repo.preparing = true;

    final result = await container
        .read(prepSyncProvider.notifier)
        .syncAccount(profile.id, account, force: true);
    expect(result, startsWith('Still preparing on our server'));
    final waiting = profiles.byId(profile.id)!.accounts.single;
    expect(waiting.hasPendingDownload, isTrue);
    expect(waiting.error, isNull);
    expect(waiting.failedAttempts, 0);
    expect(waiting.retryAtMs, isNotNull);
    expect(waiting.retryAtMs! > DateTime.now().millisecondsSinceEpoch, isTrue);
    await profiles.debugDrainWrites();
  });

  test('a pending download resumes on its own after the app died', () async {
    final container = await loadedContainer();
    final profiles = container.read(prepProfilesProvider.notifier);
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
    );
    final profile = opponentWith(profiles, [account]);
    // As the killed first attempt left it: asked for, never landed.
    profiles.edit(
      profile.id,
      (p) =>
          p.replaceAccount(p.accounts.single.copyWith(pendingDownloadAtMs: 1)),
    );
    await profiles.debugDrainWrites();

    container.read(prepSyncProvider.notifier).resumePendingDownloads();
    await untilIdle(container);

    expect(repo.syncCalls, 1);
    final landed = profiles.byId(profile.id)!.accounts.single;
    expect(landed.hasPendingDownload, isFalse);
    expect(landed.gameCount, 42);
    await profiles.debugDrainWrites();
  });

  test(
    'a pending download inside its retry wait is not resumed early',
    () async {
      final container = await loadedContainer();
      final profiles = container.read(prepProfilesProvider.notifier);
      const account = PrepAccount(
        source: PrepSource.lichess,
        username: 'ClubPlayer',
      );
      final profile = opponentWith(profiles, [account]);
      final future = DateTime.now()
          .add(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      profiles.edit(
        profile.id,
        (p) => p.replaceAccount(
          p.accounts.single.copyWith(pendingDownloadAtMs: 1, retryAtMs: future),
        ),
      );

      container.read(prepSyncProvider.notifier).resumePendingDownloads();
      await pumpEventQueue();
      expect(repo.syncCalls, 0);
      await profiles.debugDrainWrites();
    },
  );

  test('stopping a download clears its pending mark for good', () async {
    final container = await loadedContainer();
    final profiles = container.read(prepProfilesProvider.notifier);
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
    );
    final profile = opponentWith(profiles, [account]);
    repo.hangUntilCanceled = true;
    final sync = container.read(prepSyncProvider.notifier);

    final pending = sync.syncAccount(profile.id, account, force: true);
    await pumpEventQueue();
    expect(
      profiles.byId(profile.id)!.accounts.single.hasPendingDownload,
      isTrue,
    );
    sync.cancel(account);
    expect(await pending, isNull);

    final stopped = profiles.byId(profile.id)!.accounts.single;
    expect(stopped.hasPendingDownload, isFalse);
    expect(stopped.error, isNull);
    container.read(prepSyncProvider.notifier).resumePendingDownloads();
    await pumpEventQueue();
    expect(repo.syncCalls, 1);
    await profiles.debugDrainWrites();
  });

  test(
    'a refusal that asking again cannot fix ends the pending download',
    () async {
      final container = await loadedContainer();
      final profiles = container.read(prepProfilesProvider.notifier);
      const account = PrepAccount(
        source: PrepSource.lichess,
        username: 'ClubPlayer',
      );
      final profile = opponentWith(profiles, [account]);
      repo.failure = const PrepException(
        'Lichess has no account "ClubPlayer".',
        permanent: true,
      );

      final result = await container
          .read(prepSyncProvider.notifier)
          .syncAccount(profile.id, account, force: true);
      expect(result, 'Lichess has no account "ClubPlayer".');
      final failed = profiles.byId(profile.id)!.accounts.single;
      expect(failed.hasPendingDownload, isFalse);
      expect(failed.error, 'Lichess has no account "ClubPlayer".');
      await profiles.debugDrainWrites();
    },
  );

  test('a profile downloads its accounts together', () async {
    final container = await loadedContainer();
    final profiles = container.read(prepProfilesProvider.notifier);
    const lichess = PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubPlayer',
    );
    const chesscom = PrepAccount(
      source: PrepSource.chesscom,
      username: 'clubplayer',
    );
    final profile = opponentWith(profiles, [lichess, chesscom]);
    final gate = repo.gate = Completer<void>();

    final pending = container
        .read(prepSyncProvider.notifier)
        .syncProfile(profile.id, force: true);
    await pumpEventQueue();
    // Both started before either finished: the server queues them itself.
    expect(repo.syncCalls, 2);
    expect(container.read(prepSyncProvider), hasLength(2));

    gate.complete();
    expect(await pending, isNull);
    for (final account in profiles.byId(profile.id)!.accounts) {
      expect(account.gameCount, 42);
      expect(account.hasPendingDownload, isFalse);
    }
    await profiles.debugDrainWrites();
  });
}
