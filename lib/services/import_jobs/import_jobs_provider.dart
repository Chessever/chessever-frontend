import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_index.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/services/prep_watch.dart';
import 'package:chessever2/services/direct_push_service.dart';
import 'package:chessever2/services/game_tree/game_tree_service.dart';
import 'package:chessever2/services/import_jobs/import_job_model.dart';
import 'package:chessever2/services/import_jobs/import_progress_copy.dart';
import 'package:chessever2/services/push_notifications_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Where the job file is kept between launches.
abstract interface class ImportJobStore {
  Future<Object?> read();
  Future<void> write(Map<String, Object?> json);
}

/// `<ApplicationSupport>/prep/jobs.json`, written serially with tmp+rename
/// like `profiles.json`.
class ImportJobFileStore implements ImportJobStore {
  const ImportJobFileStore();

  Future<File> _file() async =>
      File('${(await PrepRepository.prepDirectory()).path}/jobs.json');

  @override
  Future<Object?> read() async {
    final file = await _file();
    if (!await file.exists()) return null;
    return jsonDecode(await file.readAsString());
  }

  @override
  Future<void> write(Map<String, Object?> json) async {
    final file = await _file();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(json), flush: true);
    await temp.rename(file.path);
  }
}

final importJobStoreProvider = Provider<ImportJobStore>(
  (ref) => const ImportJobFileStore(),
);

/// Builds a profile's opening index, reporting its own fraction.
typedef ImportProfileIndexer =
    Future<void> Function(
      PrepProfile profile,
      void Function(double fraction) onProgress,
    );

final importProfileIndexerProvider = Provider<ImportProfileIndexer>((ref) {
  return (profile, onProgress) async {
    try {
      await PrepIndex.ensureProfile(
        ref.read(prepRepositoryProvider),
        profile,
        onProgress: onProgress,
      );
    } on GameTreeCanceled {
      // Stopped from the tree button: what is indexed stays, and opening
      // the profile picks up where it stopped.
    }
  };
});

/// Whether the app is on screen. Tests answer for themselves.
final importForegroundProvider = Provider<bool Function()>(
  (ref) => () {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  },
);

/// Shows the OS notification for a job that ended while the app was away
/// (contract 6.1). Tests replace it.
typedef ImportNotifier =
    Future<void> Function(
      ImportJob job, {
      required String title,
      required String body,
    });

final importNotifierProvider = Provider<ImportNotifier>(
  (ref) =>
      (job, {required title, required body}) =>
          DirectPushService.instance.showDownloadNotice(
            id: job.id,
            title: title,
            body: body,
            payload: {
              'type': job.state == ImportJobState.done
                  ? 'prep_download_finished'
                  : 'prep_download_failed',
              'prep_profile_id': job.profileId,
              'profile_name': job.profileName,
              'games': importJobCommitted(job),
              'origin': 'device',
              'job_id': job.id,
            },
          ),
);

/// The server's download rows for some profiles (after a kill). Tests
/// replace it.
typedef ImportServerRows =
    Future<List<Map<String, dynamic>>?> Function(Set<String> profileIds);

final importServerRowsProvider = Provider<ImportServerRows>(
  (ref) =>
      (ids) => ref.read(prepDownloadRemoteProvider).rows(ids),
);

/// Whether ChessEver may show notifications, and asking for it. Tests
/// replace it.
abstract interface class ImportNotificationPermission {
  Future<bool> granted();

  /// Asks the system when it still can. False when it will not ask.
  Future<bool> request();
}

class _PushPermission implements ImportNotificationPermission {
  const _PushPermission();

  @override
  Future<bool> granted() async {
    try {
      return await PushNotificationsService.instance.isPermissionGranted();
    } catch (_) {
      // Not readable: say nothing rather than offer a prompt that fails.
      return true;
    }
  }

  @override
  Future<bool> request() async {
    final service = PushNotificationsService.instance;
    try {
      if (!await service.canRequestPermission()) return false;
      await service.requestPermissionWithDialog();
      return await service.isPermissionGranted();
    } catch (_) {
      return false;
    }
  }
}

final importNotificationPermissionProvider =
    Provider<ImportNotificationPermission>((ref) => const _PushPermission());

/// How a job ended, for the screen that should say so (contract 5.4): the
/// job's own panel when the reader is looking at it, a toast elsewhere in
/// the app. A notification in the background is shown by the owner itself.
class ImportJobEnding {
  const ImportJobEnding(this.job, {required this.onPanel});
  final ImportJob job;

  /// The reader is on the job's profile: its panel shows the moment.
  final bool onPanel;
}

/// The app's one owner of import jobs (contract 2.1): downloads the reader
/// asked for, pending downloads resumed after a restart, PGN imports, and
/// the profile's opening tree built once their games are in. Never
/// autoDispose: leaving the screen that started a job leaves it running.
/// Watched from the home shell.
final importJobsProvider =
    StateNotifierProvider<ImportJobsNotifier, List<ImportJob>>(
      (ref) => ImportJobsNotifier(ref),
    );

/// The job a profile shows: its newest active job, else its newest one.
final importJobForProfileProvider = Provider.autoDispose
    .family<ImportJob?, String>((ref, profileId) {
      return importCurrentJob(ref.watch(importJobsProvider), profileId);
    });

/// The newest visible active job of [jobs] for [profileId], else its newest.
ImportJob? importCurrentJob(List<ImportJob> jobs, String profileId) {
  ImportJob? newest;
  for (final job in jobs) {
    if (job.profileId != profileId || !job.userVisible) continue;
    if (job.isOpen) return job;
    newest ??= job;
  }
  return newest;
}

/// The visible jobs running now (or held), newest first.
final importActiveJobsProvider = Provider.autoDispose<List<ImportJob>>(
  (ref) => [
    for (final job in ref.watch(importJobsProvider))
      if (job.userVisible && job.isOpen) job,
  ],
);

/// The latest ending worth a toast or a panel moment.
final importJobEndingProvider = StateProvider<ImportJobEnding?>((ref) => null);

class ImportJobsNotifier extends StateNotifier<List<ImportJob>> {
  ImportJobsNotifier(this._ref) : super(const []) {
    _loaded = _load();
  }

  final Ref _ref;
  late final Future<void> _loaded;
  Future<void> _writing = Future.value();
  Timer? _counterTimer;
  Map<String, Object?> _cursors = const {};
  final Map<String, Timer> _timers = {};
  final Map<String, Object> _builds = {};
  final Map<String, int> _viewing = {};
  final math.Random _random = math.Random();
  int _sequence = 0;

  @visibleForTesting
  Future<void> get loaded => _loaded;

  @visibleForTesting
  Future<void> debugDrain() async {
    _counterTimer?.cancel();
    _counterTimer = null;
    _persist();
    await _writing;
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  /// Writes every job now, counters included (iOS is ending the grace).
  void flushNow() {
    _counterTimer?.cancel();
    _counterTimer = null;
    _persist();
  }

  // ------------------------------------------------------------ store

  Future<void> _load() async {
    try {
      final raw = await _ref.read(importJobStoreProvider).read();
      if (raw == null || !mounted) return;
      final file = ImportJobsFile.fromJson(raw);
      final now = _now;
      final jobs = [
        for (final job in _pruned(file.jobs, now))
          job.restoredAfterRestart(now, reason: ImportPauseReason.appHidden),
      ];
      _cursors = {...file.cursors, ..._cursors};
      // Anything that started while the file was read is newer.
      final started = {for (final job in state) job.id};
      state = List.unmodifiable([
        ...state,
        for (final job in jobs)
          if (!started.contains(job.id)) job,
      ]);
      for (final job in jobs) {
        for (final task in job.tasks) {
          if (task.phase == ImportPhase.paused) _schedule(job, task);
        }
      }
      _afterProfiles(() => unawaited(reconcileAfterRestart()));
    } catch (error) {
      // A broken file keeps nothing back: the pending downloads on the
      // accounts still resume.
      debugPrint('[Import] jobs failed to load: $error');
    }
  }

  /// Runs [then] once the profile store has loaded.
  void _afterProfiles(void Function() then) {
    if (_ref.read(prepProfilesProvider).hasValue) {
      then();
      return;
    }
    ProviderSubscription<AsyncValue<List<PrepProfile>>>? sub;
    sub = _ref.listen(prepProfilesProvider, (_, next) {
      if (!next.hasValue) return;
      sub?.close();
      then();
    });
  }

  /// After a kill (contract 2.5, 6.4): a restored job shows where its work
  /// really ended, not a stale pause. A source whose games this device
  /// already holds is done. For an online source the server's row says the
  /// rest: failed or stopped there ends the task the same way here; still
  /// collecting restores its counts; ready keeps it held, to fetch at once.
  @visibleForTesting
  Future<void> reconcileAfterRestart() async {
    final held = [
      for (final job in state)
        if (job.isOpen && job.userVisible)
          for (final task in job.tasks)
            if (task.phase == ImportPhase.paused) (job, task),
    ];
    if (held.isEmpty) return;
    final profiles = _ref.read(prepProfilesProvider.notifier);
    final online = <String>{};
    for (final (job, task) in held) {
      final account = profiles
          .byId(job.profileId)
          ?.accounts
          .where((a) => a.key == task.accountKey)
          .firstOrNull;
      if (account == null) {
        _task(
          job.profileId,
          task.accountKey,
          (t) => _move(t, ImportPhase.cancelled, _now),
        );
        continue;
      }
      // Finished before the app went away (the kill came during the tree).
      if (!account.hasPendingDownload &&
          account.lastSyncAtMs != null &&
          account.syncedScope == account.downloadScope(DateTime.now())) {
        final committed = account.gameCount;
        _task(job.profileId, task.accountKey, (t) {
          final now = _now;
          var next = _move(t, ImportPhase.parsing, now) ?? t;
          next = _move(next, ImportPhase.done, now) ?? next;
          return next.copyWith(
            clearPauseReason: true,
            clearNextTry: true,
            counts: next.counts.copyWith(
              committed: committed,
              received: committed,
              newGames: next.counts.newGames ?? committed,
            ),
          );
        });
        continue;
      }
      if (task.source == ImportSource.lichess ||
          task.source == ImportSource.chesscom) {
        online.add(job.profileId);
      }
    }
    if (online.isEmpty) return;
    final rows = await _ref.read(importServerRowsProvider)(online);
    if (rows == null || !mounted) return;
    for (final (job, task) in held) {
      if (!online.contains(job.profileId)) continue;
      final account = profiles
          .byId(job.profileId)
          ?.accounts
          .where((a) => a.key == task.accountKey)
          .firstOrNull;
      if (account == null) continue;
      final row = rows
          .where(
            (r) =>
                r['profile_id'] == job.profileId &&
                r['source'] == account.source.name &&
                '${r['username']}'.toLowerCase() ==
                    account.username.toLowerCase(),
          )
          .firstOrNull;
      if (row == null) continue;
      int? count(String key) =>
          row[key] is num ? (row[key] as num).toInt() : null;
      final current = this.task(job.profileId, task.accountKey);
      if (current == null || current.phase != ImportPhase.paused) continue;
      switch (row['status']) {
        case 'failed':
          final code = switch (row['error_code']) {
            'not_found' => ImportErrorCode.notFound,
            'too_large' => ImportErrorCode.tooLarge,
            'timeout' => ImportErrorCode.serverTimeout,
            _ => ImportErrorCode.unknown,
          };
          taskFailed(
            job.profileId,
            task.accountKey,
            ImportTaskError(
              code: code,
              message: "Our server couldn't collect these games",
            ),
          );
        case 'cancelled':
          taskCancelled(job.profileId, task.accountKey);
        case 'pending':
        case 'ready':
          _task(
            job.profileId,
            task.accountKey,
            (t) => t.copyWith(
              counts: t.counts.copyWith(
                prepared: row['status'] == 'ready'
                    ? count('game_count') ?? count('prepared_games')
                    : count('prepared_games'),
                monthsDone: count('months_done'),
                monthsTotal: count('months_total'),
              ),
            ),
            now: false,
          );
      }
    }
  }

  /// Ended jobs are kept 7 days, at most 50 in all (contract 2.5).
  static List<ImportJob> _pruned(List<ImportJob> jobs, int nowMs) {
    final kept = [
      for (final job in jobs)
        if (job.isOpen ||
            nowMs - (job.finishedAtMs ?? job.updatedAtMs) <=
                kImportJobRetention.inMilliseconds)
          job,
    ]..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return kept.take(kImportJobsMax).toList();
  }

  void _set(List<ImportJob> jobs, {bool now = true}) {
    if (!mounted) return;
    state = List.unmodifiable(jobs);
    if (now) {
      _counterTimer?.cancel();
      _counterTimer = null;
      _persist();
    } else {
      // Counters alone are written at most every 5 s (contract 2.5).
      _counterTimer ??= Timer(const Duration(seconds: 5), () {
        _counterTimer = null;
        _persist();
      });
    }
  }

  void _persist() {
    final file = ImportJobsFile(jobs: _pruned(state, _now), cursors: _cursors);
    final store = _ref.read(importJobStoreProvider);
    _writing = _writing.then((_) async {
      try {
        await store.write(file.toJson());
      } catch (error) {
        debugPrint('[Import] jobs failed to save: $error');
      }
    });
  }

  @override
  void dispose() {
    _counterTimer?.cancel();
    for (final timer in _timers.values) {
      timer.cancel();
    }
    super.dispose();
  }

  // ------------------------------------------------------------ reads

  ImportJob? current(String profileId) => importCurrentJob(state, profileId);

  ImportTask? task(String profileId, String accountKey) =>
      current(profileId)?.task(accountKey);

  /// Whether a quiet background attempt of [accountKey] reports to a job:
  /// it does while the source is an open task of an open job.
  bool tracks(String profileId, String accountKey) {
    final job = current(profileId);
    final task = job?.task(accountKey);
    return job != null && job.isOpen && task != null && task.phase.isOpen;
  }

  /// The reader is on [profileId]'s profile (its job panel shows), from a
  /// screen's mount to its unmount.
  void viewing(String profileId, bool on) {
    final count = (_viewing[profileId] ?? 0) + (on ? 1 : -1);
    if (count <= 0) {
      _viewing.remove(profileId);
    } else {
      _viewing[profileId] = count;
    }
  }

  bool isViewing(String profileId) => (_viewing[profileId] ?? 0) > 0;

  // ------------------------------------------------------------ writing

  void _putJob(ImportJob job, {bool now = true}) {
    final next = [
      for (final j in state)
        if (j.id != job.id) j,
    ];
    _set([job, ...next], now: now);
  }

  /// The furthest step reached is kept, so the track never moves back.
  static ImportTask _stepped(ImportTask task) {
    final step = importTaskStep(task).step;
    return step > task.step ? task.copyWith(step: step) : task;
  }

  /// [task] moved to [to], or null when the contract does not allow it.
  static ImportTask? _move(ImportTask task, ImportPhase to, int nowMs) {
    if (task.phase == to) return task;
    if (!canTransitionImportPhase(task.phase, to)) return null;
    return task.moved(to, nowMs);
  }

  /// Applies [change] to [accountKey]'s task in [profileId]'s current job.
  void _task(
    String profileId,
    String accountKey,
    ImportTask? Function(ImportTask task) change, {
    bool now = true,
  }) {
    final job = current(profileId);
    final task = job?.task(accountKey);
    if (job == null || task == null) return;
    final changed = change(task);
    if (changed == null) return;
    final next = _stepped(changed);
    final updated = job.withTask(next).copyWith(updatedAtMs: _now);
    _putJob(updated, now: now || next.phase != task.phase);
    if (next.phase != ImportPhase.paused) _timers.remove(accountKey)?.cancel();
    if (next.phase == ImportPhase.paused) _schedule(updated, next);
    _afterChange(job, updated);
  }

  // ------------------------------------------------------------ events

  /// A download of [profile]'s [account] starts, or starts again.
  ///
  /// It joins the profile's open job, reopens its stopped or failed task
  /// (the cursor kept), or starts a new job: [kind] says whether the reader
  /// asked for games this device does not hold ([ImportJobKind.download])
  /// or for new ones ([ImportJobKind.refresh]).
  void taskStarted(
    PrepProfile profile,
    PrepAccount account, {
    required ImportJobKind kind,
  }) {
    final now = _now;
    final source = importSourceOf(account.source);
    final fetchStep = source == ImportSource.chessever
        ? ImportFetchStep.gathering
        : ImportFetchStep.serverPreparing;
    final scope = account.preferences.scopeKey(DateTime.now());
    var job = current(profile.id);
    if (job == null || !job.isOpen) {
      final reopen = job?.task(account.key);
      final continues =
          job != null &&
          reopen != null &&
          reopen.phase != ImportPhase.done &&
          job.state != ImportJobState.done;
      job = continues
          ? job.copyWith(clearNoticeSent: true, clearFinishedAt: true)
          : ImportJob(
              id:
                  'j_${now.toRadixString(16)}_'
                  '${(_sequence++).toRadixString(16)}',
              kind: kind,
              profileId: profile.id,
              profileName: profile.name,
              profileKind: importProfileKindOf(profile.kind),
              // A refresh the reader started by hand does not notify (6.1).
              wantsNotice: kind != ImportJobKind.refresh,
              createdAtMs: now,
              updatedAtMs: now,
            );
    }
    final held = job.task(account.key);
    final cursorKey = '${account.key}|$scope';
    final saved = _cursors[cursorKey];
    // A source done before starts over as a new task, its cursor kept.
    var task = held == null || held.phase == ImportPhase.done
        ? ImportTask(
            id: 't_${account.key.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}',
            source: source,
            accountKey: account.key,
            label: importAccountLabel(account),
            scopeKey: scope,
            startedAtMs: now,
            phaseStartedAtMs: now,
            cursor: saved is Map
                ? ImportCursor(Map<String, Object?>.from(saved))
                : const ImportCursor(),
          )
        : held;
    if (task.phase == ImportPhase.failed ||
        task.phase == ImportPhase.cancelled) {
      task = task.moved(ImportPhase.queued, now).copyWith(clearError: true);
    }
    task = task
        .moved(ImportPhase.fetching, now)
        .copyWith(
          fetchStep: fetchStep,
          clearPauseReason: true,
          clearNextTry: true,
          clearError: true,
          cursor: task.cursor.merged({
            'sinceMs': account.lastSyncAtMs,
            'dateFromMs': account.preferences.fromMs(DateTime.now()),
            'untilMs': account.preferences.untilMs,
            if (kind != ImportJobKind.refresh) 'firstDownload': true,
          }),
        );
    _timers.remove(account.key)?.cancel();
    _putJob(
      job
          .copyWith(profileName: profile.name, updatedAtMs: now)
          .withTask(_stepped(task)),
    );
  }

  /// What the server or the transfer said: [fetchStep] while fetching,
  /// [parsing] once the games are being written.
  void taskProgress(
    String profileId,
    String accountKey, {
    ImportFetchStep? fetchStep,
    bool parsing = false,
    int? received,
    int? prepared,
    int? expected,
    bool expectedIsEstimate = false,
    int? monthsDone,
    int? monthsTotal,
    int? queueAhead,
  }) => _task(profileId, accountKey, (task) {
    final now = _now;
    final to = parsing ? ImportPhase.parsing : ImportPhase.fetching;
    final moved = _move(task, to, now);
    if (moved == null) return null;
    var next = moved;
    if (to == ImportPhase.fetching &&
        fetchStep != null &&
        fetchStep != next.fetchStep) {
      next = next.copyWith(fetchStep: fetchStep, phaseStartedAtMs: now);
    }
    return next.copyWith(
      clearPauseReason: true,
      clearNextTry: true,
      counts: next.counts.copyWith(
        received: received,
        prepared: prepared,
        expected: expected,
        expectedKind: expected == null
            ? null
            : expectedIsEstimate
            ? ImportExpectedKind.about
            : ImportExpectedKind.exact,
        monthsDone: monthsDone,
        monthsTotal: monthsTotal,
        queueAhead: queueAhead,
      ),
    );
  }, now: false);

  /// One batch of a streaming download is committed (contract 4.2): the
  /// games are flushed to the file, and only then is the cursor written,
  /// at once, so a kill loses at most the batch in flight.
  void taskBatch(
    String profileId,
    String accountKey, {
    required String mode,
    required int consumed,
    required int committed,
    String? etag,
    int? total,
  }) {
    final task = this.task(profileId, accountKey);
    if (task == null) return;
    final cursor = task.cursor.merged({
      'mode': mode,
      'etag': etag,
      'gamesConsumed': consumed,
      'committed': committed,
    });
    _cursors = {..._cursors, '$accountKey|${task.scopeKey}': cursor.toJson()};
    _task(profileId, accountKey, (t) {
      final now = _now;
      var next = _move(t, ImportPhase.fetching, now) ?? t;
      if (next.fetchStep != ImportFetchStep.receiving) {
        next = next.copyWith(
          fetchStep: ImportFetchStep.receiving,
          phaseStartedAtMs: now,
        );
      }
      return next.copyWith(
        attempts: 0,
        clearPauseReason: true,
        clearNextTry: true,
        cursor: cursor,
        counts: next.counts.copyWith(
          received: consumed,
          committed: committed,
          expected: total,
          expectedKind: total == null ? null : ImportExpectedKind.exact,
        ),
      );
    });
  }

  /// A source's games are on the device: the batch is committed, then the
  /// cursor written (contract 4.2). The job builds the profile's tree once
  /// every source has ended.
  void taskCommitted(
    String profileId,
    String accountKey, {
    required int committed,
    required int newGames,
    int? sinceMs,
  }) {
    final task = this.task(profileId, accountKey);
    if (task == null) return;
    final cursor = task.cursor.merged({
      'committed': committed,
      'sinceMs': sinceMs,
    });
    _cursors = {..._cursors, '$accountKey|${task.scopeKey}': cursor.toJson()};
    _task(profileId, accountKey, (t) {
      final now = _now;
      var next = t;
      if (next.phase == ImportPhase.paused) {
        next = _move(next, ImportPhase.parsing, now) ?? next;
      }
      if (next.phase == ImportPhase.fetching) {
        next = _move(next, ImportPhase.parsing, now) ?? next;
      }
      next = _move(next, ImportPhase.done, now) ?? next;
      return next.copyWith(
        attempts: 0,
        cursor: cursor,
        clearPauseReason: true,
        clearNextTry: true,
        counts: next.counts.copyWith(
          committed: committed,
          received: committed,
          newGames: newGames,
        ),
      );
    });
  }

  /// A source is held. [nextTryAtMs] for a wait with a timer (a server's
  /// Retry-After). [failedAttempt] counts a transient failure: a task that
  /// failed [kImportMaxAttempts] times in a row fails for good.
  void taskPaused(
    String profileId,
    String accountKey,
    ImportPauseReason reason, {
    int? nextTryAtMs,
    bool failedAttempt = false,
  }) => _task(profileId, accountKey, (task) {
    final now = _now;
    final attempts = failedAttempt ? task.attempts + 1 : task.attempts;
    if (failedAttempt && attempts >= kImportMaxAttempts) {
      return _move(task, ImportPhase.failed, now)?.copyWith(
        attempts: attempts,
        clearPauseReason: true,
        clearNextTry: true,
        error: const ImportTaskError(
          code: ImportErrorCode.retriesExhausted,
          message: "Couldn't finish after $kImportMaxAttempts tries",
        ),
      );
    }
    int? wait;
    if (!reason.continuesOnEvent) {
      final retryAfter = nextTryAtMs == null
          ? null
          : Duration(milliseconds: math.max(0, nextTryAtMs - now));
      wait =
          now +
          importRetryDelay(
            math.max(1, attempts),
            retryAfter: retryAfter,
            jitter: _random.nextDouble() * 2 - 1,
          ).inMilliseconds;
    }
    return _move(task, ImportPhase.paused, now)?.copyWith(
      attempts: attempts,
      pauseReason: reason,
      nextTryAtMs: wait,
      clearNextTry: wait == null,
    );
  });

  void taskFailed(String profileId, String accountKey, ImportTaskError error) =>
      _task(
        profileId,
        accountKey,
        (task) => _move(
          task,
          ImportPhase.failed,
          _now,
        )?.copyWith(error: error, clearPauseReason: true, clearNextTry: true),
      );

  /// The reader pressed Stop. Committed games stay.
  void taskCancelled(String profileId, String accountKey) => _task(
    profileId,
    accountKey,
    (task) => _move(
      task,
      ImportPhase.cancelled,
      _now,
    )?.copyWith(clearPauseReason: true, clearNextTry: true),
  );

  /// PGN files were written into [profile] as [accounts]: the import is a
  /// job of its own, already committed, and goes on to the opening tree.
  void pgnImported(PrepProfile profile, List<PrepAccount> accounts) {
    if (accounts.isEmpty) return;
    final now = _now;
    final job = ImportJob(
      id: 'j_${now.toRadixString(16)}_${(_sequence++).toRadixString(16)}',
      kind: ImportJobKind.import,
      profileId: profile.id,
      profileName: profile.name,
      profileKind: importProfileKindOf(profile.kind),
      createdAtMs: now,
      updatedAtMs: now,
      tasks: List.unmodifiable([
        for (final (i, account) in accounts.indexed)
          ImportTask(
            id: 't_pgn_${account.externalId ?? i}',
            source: ImportSource.pgnFile,
            accountKey: account.key,
            label: account.username,
            phase: ImportPhase.done,
            startedAtMs: now,
            phaseStartedAtMs: now,
            step: 1,
            counts: ImportCounts(
              committed: account.gameCount,
              received: account.gameCount,
              newGames: account.gameCount,
            ),
            cursor: ImportCursor({
              'committed': account.gameCount,
              'firstDownload': true,
              'fileIndex': i,
              'fileCount': accounts.length,
            }),
          ),
      ]),
    );
    _putJob(job);
    unawaited(_build(job.profileId));
  }

  /// The profile is gone, and its jobs with it.
  void forget(String profileId) {
    for (final job in state) {
      if (job.profileId != profileId) continue;
      for (final task in job.tasks) {
        _timers.remove(task.accountKey)?.cancel();
      }
    }
    _builds.remove(profileId);
    _set([
      for (final job in state)
        if (job.profileId != profileId) job,
    ]);
  }

  ImportJob _withExtra(ImportJob job, Map<String, Object?> extra) =>
      ImportJob.fromJson({
        ...job.toJson(),
        ...extra,
      })!.copyWith(building: job.building, buildFraction: job.buildFraction);

  /// The server claimed [profileId]'s download row before this device
  /// closed it: a push is on its way, so the device posts no notification
  /// of its own for the job (contract 6.4, one notice).
  void serverWillPush(String profileId) {
    final job = current(profileId);
    if (job == null || job.extra['serverPush'] == true) return;
    _putJob(_withExtra(job, {'serverPush': true}));
  }

  /// The reader asked to be told when [jobId] ends.
  void wantNotice(String jobId) {
    for (final job in state) {
      if (job.id == jobId) {
        _putJob(job.copyWith(wantsNotice: true));
        return;
      }
    }
  }

  /// The "Notify me" offer was shown for [jobId]; it is shown once.
  void noticeOffered(String jobId) {
    for (final job in state) {
      if (job.id == jobId && job.extra['noticeOffered'] != true) {
        _putJob(_withExtra(job, {'noticeOffered': true}));
        return;
      }
    }
  }

  // ------------------------------------------------------------ intents

  PrepSyncController get _sync => _ref.read(prepSyncProvider.notifier);

  PrepAccount? _account(String profileId, String accountKey) => _ref
      .read(prepProfilesProvider.notifier)
      .byId(profileId)
      ?.accounts
      .where((a) => a.key == accountKey)
      .firstOrNull;

  /// The one action of a task row (contract 5.2). Download options and See
  /// Premium open screens and are the caller's.
  void act(String profileId, String accountKey, ImportTaskAction action) {
    final account = _account(profileId, accountKey);
    if (account == null) return;
    switch (action) {
      case ImportTaskAction.stop:
        _sync.cancel(account);
        taskCancelled(profileId, accountKey);
      case ImportTaskAction.tryNow:
        _timers.remove(accountKey)?.cancel();
        unawaited(_sync.retry(profileId, accountKey, reader: true));
      case ImportTaskAction.tryAgain:
      case ImportTaskAction.downloadTheRest:
        unawaited(_sync.syncAccount(profileId, account));
      case ImportTaskAction.downloadOptions:
      case ImportTaskAction.seePremium:
      case ImportTaskAction.none:
        break;
    }
  }

  // ------------------------------------------------------------ timers

  void _schedule(ImportJob job, ImportTask task) {
    _timers.remove(task.accountKey)?.cancel();
    final at = task.nextTryAtMs;
    // Offline has no timer, but is probed every 20 s while the app is on
    // screen (contract 7.2): the next real request is the probe. A task cut
    // off with the app continues 10 s after launch (2.5).
    final Duration wait;
    if (at != null) {
      wait = Duration(milliseconds: (at - _now).clamp(0, 1 << 31));
    } else if (task.pauseReason == ImportPauseReason.offline) {
      wait = const Duration(seconds: 20);
    } else if (task.pauseReason == ImportPauseReason.appHidden) {
      wait = const Duration(seconds: 10);
    } else {
      return;
    }
    _timers[task.accountKey] = Timer(wait, () {
      _timers.remove(task.accountKey);
      if (!mounted) return;
      final now = this.task(job.profileId, task.accountKey);
      if (now == null || now.phase != ImportPhase.paused) return;
      // In the background the system would cut the download off; the
      // return to the app asks again (prepKeepFreshProvider).
      if (!_ref.read(importForegroundProvider)()) return;
      unawaited(_sync.retry(job.profileId, task.accountKey));
    });
  }

  // ------------------------------------------------------------ ending

  /// After every change: once every source has ended with games, the
  /// profile's tree is built (the job's own Build step, contract 4.7);
  /// once the job itself has ended, it is announced.
  void _afterChange(ImportJob before, ImportJob after) {
    if (before.isOpen && !after.isOpen) {
      final added = after.tasks.fold<int>(
        0,
        (n, t) =>
            n + (t.phase == ImportPhase.done ? t.counts.newGames ?? 0 : 0),
      );
      if (added > 0 && !_builds.containsKey(after.profileId)) {
        unawaited(_build(after.profileId));
        return;
      }
      _announce(after);
    }
  }

  Future<void> _build(String profileId) async {
    final run = Object();
    _builds[profileId] = run;
    final start = current(profileId);
    if (start == null) return;
    _putJob(start.copyWith(building: true, buildFraction: 0));
    final profile = _ref.read(prepProfilesProvider.notifier).byId(profileId);
    var shown = -1;
    if (profile != null) {
      try {
        await _ref.read(importProfileIndexerProvider)(profile, (fraction) {
          if (!mounted || _builds[profileId] != run) return;
          final step = (fraction.clamp(0.0, 1.0) * 100).floor();
          if (step == shown) return;
          shown = step;
          final job = current(profileId);
          if (job == null || !job.building) return;
          _putJob(job.copyWith(buildFraction: step / 100), now: false);
        });
      } catch (error) {
        // The games are on the device either way; opening the profile
        // builds the tree again.
        debugPrint('[Import] profile tree failed: $error');
      }
    }
    if (!mounted || _builds[profileId] != run) return;
    _builds.remove(profileId);
    final job = current(profileId);
    if (job == null) return;
    final now = _now;
    final built = job.copyWith(
      building: false,
      clearBuildFraction: true,
      updatedAtMs: now,
      finishedAtMs: job.tasks.any((t) => t.phase.isOpen) ? null : now,
    );
    _putJob(built);
    if (!built.isOpen) _announce(built);
    _ref.read(prepSyncProvider.notifier).releaseGraceIfIdle();
  }

  /// Whether an ended job is worth a word (contract 6.1): visible, and done,
  /// partial or failed; never stopped, never a refresh with nothing new.
  static bool _noticeWorthy(ImportJob job) {
    if (!job.userVisible) return false;
    switch (job.state) {
      case ImportJobState.done:
        if (job.kind != ImportJobKind.refresh) return true;
        return job.tasks.any((t) => (t.counts.newGames ?? 0) > 0);
      case ImportJobState.partial:
      case ImportJobState.failed:
        return true;
      default:
        return false;
    }
  }

  /// The completion moment (contract 5.4, 6.1): the panel when the reader
  /// looks at the job, a toast elsewhere in the app, one notification when
  /// the app is away and nothing else will say it.
  void _announce(ImportJob job) {
    if (!_noticeWorthy(job)) return;
    final away = !_ref.read(importForegroundProvider)();
    if (!away) {
      _ref.read(importJobEndingProvider.notifier).state = ImportJobEnding(
        job,
        onPanel: isViewing(job.profileId),
      );
      return;
    }
    if (!job.wantsNotice ||
        job.noticeSentAtMs != null ||
        job.extra['serverPush'] == true) {
      return;
    }
    _putJob(job.copyWith(noticeSentAtMs: _now));
    final notice = importNoticeText(
      job,
      nowMs: _now,
      device: kImportDevicePhone,
    );
    unawaited(
      _ref.read(importNotifierProvider)(
        job,
        title: notice.title,
        body: notice.body,
      ),
    );
  }

  /// Light haptic for the panel moment.
  static void panelHaptic() => unawaited(HapticFeedback.lightImpact());
}

/// Games committed across a job's sources.
int importJobCommitted(ImportJob job) =>
    job.tasks.fold<int>(0, (n, t) => n + t.counts.committed);

/// The shared profile kind of a Prep profile.
ImportProfileKind importProfileKindOf(PrepKind kind) => switch (kind) {
  PrepKind.mine => ImportProfileKind.mine,
  PrepKind.opponent => ImportProfileKind.opponent,
  PrepKind.favorite => ImportProfileKind.favorite,
};

/// The shared source of a Prep account.
ImportSource importSourceOf(PrepSource source) => switch (source) {
  PrepSource.lichess => ImportSource.lichess,
  PrepSource.chesscom => ImportSource.chesscom,
  PrepSource.chessever => ImportSource.chessever,
  PrepSource.manual => ImportSource.pgnFile,
};

/// The account as a task title names it.
String importAccountLabel(PrepAccount account) => switch (account.source) {
  PrepSource.lichess || PrepSource.chesscom => account.username,
  PrepSource.chessever => account.displayName ?? account.username,
  PrepSource.manual => account.username,
};
