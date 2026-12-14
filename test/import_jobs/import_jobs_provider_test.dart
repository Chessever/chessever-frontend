import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/services/import_jobs/import_job_model.dart';
import 'package:chessever2/services/import_jobs/import_jobs_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _MemoryStore implements ImportJobStore {
  Object? saved;
  int writes = 0;

  @override
  Future<Object?> read() async =>
      saved == null ? null : jsonDecode(jsonEncode(saved));

  @override
  Future<void> write(Map<String, Object?> json) async {
    writes++;
    saved = jsonDecode(jsonEncode(json));
  }
}

class _Harness {
  _Harness(this.container, this.store, this.notices, this.indexed);
  final ProviderContainer container;
  final _MemoryStore store;
  final List<String> notices;
  final List<String> indexed;
  bool foreground = true;

  ImportJobsNotifier get jobs => container.read(importJobsProvider.notifier);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('import_jobs_');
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
    directory.deleteSync(recursive: true);
  });

  Future<_Harness> harness({
    _MemoryStore? store,
    List<Map<String, dynamic>>? serverRows,
  }) async {
    final memory = store ?? _MemoryStore();
    final notices = <String>[];
    final indexed = <String>[];
    late _Harness h;
    final container = ProviderContainer(
      overrides: [
        importJobStoreProvider.overrideWithValue(memory),
        importServerRowsProvider.overrideWithValue((_) async => serverRows),
        importForegroundProvider.overrideWithValue(() => h.foreground),
        importNotifierProvider.overrideWithValue((
          job, {
          required title,
          required body,
        }) async {
          notices.add(title);
        }),
        importProfileIndexerProvider.overrideWithValue((
          profile,
          onProgress,
        ) async {
          indexed.add(profile.id);
          onProgress(0.5);
          onProgress(1);
        }),
      ],
    );
    addTearDown(container.dispose);
    h = _Harness(container, memory, notices, indexed);
    await h.jobs.loaded;
    // The profile store, read from the (empty) temp directory.
    container.read(prepProfilesProvider);
    for (var i = 0; i < 50; i++) {
      if (container.read(prepProfilesProvider).hasValue) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return h;
  }

  const lichess = PrepAccount(source: PrepSource.lichess, username: 'Hikaru');
  const chesscom = PrepAccount(source: PrepSource.chesscom, username: 'hikaru');

  PrepProfile addProfile(_Harness h) => h.container
      .read(prepProfilesProvider.notifier)
      .create(
        kind: PrepKind.opponent,
        name: 'Hikaru Nakamura',
        accounts: const [lichess, chesscom],
      );

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('a download runs Collect, Download, Build and ends ready', () async {
    final h = await harness();
    final profile = addProfile(h);
    h.jobs.taskStarted(profile, lichess, kind: ImportJobKind.download);
    var job = h.jobs.current(profile.id)!;
    expect(job.state, ImportJobState.running);
    expect(job.task(lichess.key)!.fetchStep, ImportFetchStep.serverPreparing);

    h.jobs.taskProgress(
      profile.id,
      lichess.key,
      fetchStep: ImportFetchStep.serverPreparing,
      prepared: 120,
      monthsDone: 3,
      monthsTotal: 12,
      queueAhead: 0,
    );
    job = h.jobs.current(profile.id)!;
    expect(job.task(lichess.key)!.counts.prepared, 120);
    expect(job.task(lichess.key)!.counts.monthsTotal, 12);

    h.jobs.taskCommitted(profile.id, lichess.key, committed: 42, newGames: 42);
    await settle();
    await settle();
    job = h.jobs.current(profile.id)!;
    expect(h.indexed, [profile.id]);
    expect(job.state, ImportJobState.done);
    expect(importJobCommitted(job), 42);
    expect(job.task(lichess.key)!.phase, ImportPhase.done);
    expect(job.building, isFalse);
    // The cursor outlives the job, written after the commit.
    await h.jobs.debugDrain();
    final file = ImportJobsFile.fromJson(h.store.saved);
    expect(file.jobs.single.id, job.id);
    expect((file.cursors.values.single as Map)['committed'], 42);
  });

  test('a job killed mid-download comes back held, never as running, and '
      'its next start continues the same job', () async {
    final first = await harness();
    final profile = addProfile(first);
    first.jobs.taskStarted(profile, lichess, kind: ImportJobKind.download);
    first.jobs.taskProgress(
      profile.id,
      lichess.key,
      fetchStep: ImportFetchStep.serverPreparing,
      prepared: 900,
    );
    await first.jobs.debugDrain();
    await first.container
        .read(prepProfilesProvider.notifier)
        .debugDrainWrites();
    final id = first.jobs.current(profile.id)!.id;

    final second = await harness(store: first.store);
    final restored = second.jobs.current(profile.id)!;
    expect(restored.id, id);
    final task = restored.task(lichess.key)!;
    expect(task.phase, ImportPhase.paused);
    expect(task.pauseReason, ImportPauseReason.appHidden);
    expect(task.counts.prepared, 900, reason: 'the count never falls back');

    second.jobs.taskStarted(profile, lichess, kind: ImportJobKind.download);
    final resumed = second.jobs.current(profile.id)!;
    expect(resumed.id, id);
    expect(resumed.task(lichess.key)!.phase, ImportPhase.fetching);
    expect(resumed.task(lichess.key)!.counts.prepared, 900);
  });

  group('one notice (contract 6.1, 6.4)', () {
    Future<_Harness> finished({
      required bool foreground,
      bool serverPush = false,
    }) async {
      final h = await harness();
      final profile = addProfile(h);
      h.foreground = foreground;
      h.jobs.taskStarted(profile, lichess, kind: ImportJobKind.download);
      if (serverPush) h.jobs.serverWillPush(profile.id);
      h.jobs.taskCommitted(profile.id, lichess.key, committed: 7, newGames: 7);
      await settle();
      await settle();
      return h;
    }

    test('in the app: the ending goes to a toast or the panel, no OS '
        'notification', () async {
      final h = await finished(foreground: true);
      expect(h.notices, isEmpty);
      final ending = h.container.read(importJobEndingProvider)!;
      expect(ending.onPanel, isFalse);
      expect(ending.job.state, ImportJobState.done);
    });

    test('away: exactly one notification', () async {
      final h = await finished(foreground: false);
      expect(h.notices, ["Hikaru Nakamura's games are ready"]);
      expect(h.jobs.state.single.noticeSentAtMs, isNotNull);
    });

    test(
      'away, with the server push already queued: none of our own',
      () async {
        final h = await finished(foreground: false, serverPush: true);
        expect(h.notices, isEmpty);
      },
    );

    test('a stopped job never notifies', () async {
      final h = await harness();
      final profile = addProfile(h);
      h.foreground = false;
      h.jobs.taskStarted(profile, lichess, kind: ImportJobKind.download);
      h.jobs.taskCancelled(profile.id, lichess.key);
      await settle();
      expect(h.notices, isEmpty);
      expect(h.jobs.current(profile.id)!.state, ImportJobState.cancelled);
    });
  });

  test(
    'a visible task fails for good after 6 transient failures in a row',
    () async {
      final h = await harness();
      final profile = addProfile(h);
      for (var i = 0; i < kImportMaxAttempts; i++) {
        h.jobs.taskStarted(profile, lichess, kind: ImportJobKind.download);
        h.jobs.taskPaused(
          profile.id,
          lichess.key,
          ImportPauseReason.serverBusy,
          failedAttempt: true,
        );
        final task = h.jobs.current(profile.id)!.task(lichess.key)!;
        if (i < kImportMaxAttempts - 1) {
          expect(task.phase, ImportPhase.paused);
          expect(task.attempts, i + 1);
          expect(task.nextTryAtMs, isNotNull);
        } else {
          expect(task.phase, ImportPhase.failed);
          expect(task.error!.code, ImportErrorCode.retriesExhausted);
        }
      }
    },
  );

  test('two sources: the tree is built once both have committed', () async {
    final h = await harness();
    final profile = addProfile(h);
    h.jobs.taskStarted(profile, lichess, kind: ImportJobKind.download);
    h.jobs.taskStarted(profile, chesscom, kind: ImportJobKind.download);
    h.jobs.taskCommitted(profile.id, lichess.key, committed: 5, newGames: 5);
    await settle();
    expect(h.indexed, isEmpty, reason: 'the other source is still open');
    expect(h.jobs.current(profile.id)!.state, ImportJobState.running);
    // Usable early: the first source is done while the second runs.
    expect(
      h.jobs.current(profile.id)!.task(lichess.key)!.phase,
      ImportPhase.done,
    );
    h.jobs.taskCommitted(profile.id, chesscom.key, committed: 3, newGames: 3);
    await settle();
    await settle();
    expect(h.indexed, [profile.id]);
    expect(importJobCommitted(h.jobs.current(profile.id)!), 8);
  });

  group('after a kill, the server row says where a download ended', () {
    Future<(_MemoryStore, String)> killedMidCollect() async {
      final first = await harness();
      final profile = addProfile(first);
      first.jobs.taskStarted(profile, lichess, kind: ImportJobKind.download);
      first.jobs.taskProgress(
        profile.id,
        lichess.key,
        fetchStep: ImportFetchStep.serverPreparing,
        prepared: 10,
      );
      await first.jobs.debugDrain();
      await first.container
          .read(prepProfilesProvider.notifier)
          .debugDrainWrites();
      return (first.store, profile.id);
    }

    test('failed there: failed here, with its reason', () async {
      final (store, id) = await killedMidCollect();
      final h = await harness(
        store: store,
        serverRows: [
          {
            'profile_id': id,
            'source': 'lichess',
            'username': 'hikaru',
            'status': 'failed',
            'error_code': 'not_found',
          },
        ],
      );
      await h.jobs.reconcileAfterRestart();
      final task = h.jobs.current(id)!.task(lichess.key)!;
      expect(task.phase, ImportPhase.failed);
      expect(task.error!.code, ImportErrorCode.notFound);
    });

    test('still collecting there: the counts it reached come back', () async {
      final (store, id) = await killedMidCollect();
      final h = await harness(
        store: store,
        serverRows: [
          {
            'profile_id': id,
            'source': 'lichess',
            'username': 'Hikaru',
            'status': 'pending',
            'prepared_games': 4200,
            'months_done': 9,
            'months_total': 12,
          },
        ],
      );
      await h.jobs.reconcileAfterRestart();
      final task = h.jobs.current(id)!.task(lichess.key)!;
      expect(task.phase, ImportPhase.paused, reason: 'it resumes by itself');
      expect(task.counts.prepared, 4200);
      expect(task.counts.monthsDone, 9);
    });
  });
}
