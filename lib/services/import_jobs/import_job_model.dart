// Import jobs: the shared model of the hub's import-progress contract
// (`contracts/import-progress-contract.md`, sections 2 and 7).
//
// SHARED CORE, byte for byte in both apps. Edit it in the hub folder
// `contracts/import-progress-core/` first, then copy it verbatim to:
//   chessever-frontend:          lib/services/import_jobs/import_job_model.dart
//   chessever_frontend_desktop:  lib/desktop/services/import_jobs/import_job_model.dart
// and update `SHA256SUMS`. Pure Dart: no Flutter, no app imports.

import 'dart:math' as math;

/// Where a task is (contract 2.2).
enum ImportPhase {
  queued,
  fetching,
  parsing,
  indexing,
  analysing,
  done,
  paused,
  failed,
  cancelled;

  /// Working, or waiting its turn.
  bool get isRunning => switch (this) {
    queued || fetching || parsing || indexing || analysing => true,
    _ => false,
  };

  bool get isTerminal => this == done || this == failed || this == cancelled;

  /// Holds work the job still owes.
  bool get isOpen => !isTerminal;
}

/// Sub-state of `fetching` (contract 2.2).
enum ImportFetchStep { serverQueue, serverPreparing, gathering, receiving }

/// Why a task is paused (contract 2.2).
enum ImportPauseReason {
  offline,
  appHidden,
  rateLimited,
  serverBusy,
  retryWait,
  quit,
  otherTab,
  background;

  /// Reasons that continue on an event rather than a timer (contract 2.2).
  bool get continuesOnEvent =>
      this == offline || this == appHidden || this == quit || this == otherTab;
}

/// Why a task failed (contract 2.2).
enum ImportErrorCode {
  notFound,
  tooLarge,
  noSpace,
  unreadable,
  noPlayerGames,
  needsPremium,
  retriesExhausted,
  serverTimeout,
  unknown,
}

/// The task's source (contract 2.4 `source`).
enum ImportSource {
  lichess('Lichess'),
  chesscom('Chess.com'),
  chessever('ChessEver database'),
  pgnFile('PGN');

  const ImportSource(this.label);

  final String label;
}

enum ImportExpectedKind { exact, about, unknown }

enum ImportJobKind { download, refresh, import }

enum ImportProfileKind { mine, opponent, favorite }

/// The job's own state, derived from its tasks (contract 2.3).
enum ImportJobState { running, paused, done, partial, failed, cancelled }

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return fallback;
}

int? _int(Object? value) => value is num ? value.toInt() : null;

double? _double(Object? value) => value is num ? value.toDouble() : null;

Map<String, Object?> _map(Object? raw) =>
    raw is Map ? raw.map((key, value) => MapEntry('$key', value)) : {};

/// Legal phase changes (contract 2.3). Anything else is ignored, so a late
/// callback from a stopped request never reopens a finished task.
bool canTransitionImportPhase(ImportPhase from, ImportPhase to) {
  // fetching -> fetching is a step change; other self-moves are not moves.
  if (from == to) return from == ImportPhase.fetching;
  if (to == ImportPhase.failed || to == ImportPhase.cancelled) {
    return from.isOpen;
  }
  switch (from) {
    case ImportPhase.queued:
      return to == ImportPhase.fetching ||
          to == ImportPhase.parsing ||
          to == ImportPhase.paused;
    case ImportPhase.fetching:
      // `done` straight from fetching: the source was already current.
      return to == ImportPhase.parsing ||
          to == ImportPhase.paused ||
          to == ImportPhase.done;
    case ImportPhase.parsing:
      // Desktop makes a source browsable when its parse ends (4.7); the
      // combined rebuild is the job's own indexing step.
      return to == ImportPhase.indexing ||
          to == ImportPhase.paused ||
          to == ImportPhase.done;
    case ImportPhase.indexing:
      return to == ImportPhase.analysing ||
          to == ImportPhase.done ||
          to == ImportPhase.paused;
    case ImportPhase.analysing:
      return to == ImportPhase.done;
    case ImportPhase.paused:
      return to == ImportPhase.fetching ||
          to == ImportPhase.parsing ||
          to == ImportPhase.indexing ||
          to == ImportPhase.queued;
    case ImportPhase.failed:
    case ImportPhase.cancelled:
      return to == ImportPhase.queued;
    case ImportPhase.done:
      return false;
  }
}

/// `error` on a task (contract 2.4).
class ImportTaskError {
  const ImportTaskError({
    required this.code,
    required this.message,
    this.permanent = true,
  });

  final ImportErrorCode code;
  final String message;
  final bool permanent;

  Map<String, Object?> toJson() => {
    'code': code.name,
    'message': message,
    'permanent': permanent,
  };

  static ImportTaskError? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return ImportTaskError(
      code: _enumByName(
        ImportErrorCode.values,
        raw['code'],
        ImportErrorCode.unknown,
      ),
      message: (raw['message'] as String?) ?? '',
      permanent: raw['permanent'] != false,
    );
  }
}

/// `counts` on a task (contract 2.4). Unknown keys are kept.
class ImportCounts {
  const ImportCounts({
    this.expected,
    this.expectedKind = ImportExpectedKind.unknown,
    this.prepared,
    this.monthsDone,
    this.monthsTotal,
    this.queueAhead,
    this.received = 0,
    this.committed = 0,
    this.bytesReceived = 0,
    this.bytesTotal,
    this.readFraction,
    this.indexFraction,
    this.newGames,
    this.extra = const {},
  });

  final int? expected;
  final ImportExpectedKind expectedKind;
  final int? prepared;
  final int? monthsDone;
  final int? monthsTotal;
  final int? queueAhead;
  final int received;
  final int committed;
  final int bytesReceived;
  final int? bytesTotal;

  /// Desktop: the PGN scan's real progress through the file (bytes read of
  /// its size, as the scanner reports it), for a PGN task's Read step.
  final double? readFraction;
  final double? indexFraction;
  final int? newGames;
  final Map<String, Object?> extra;

  ImportCounts copyWith({
    int? expected,
    bool clearExpected = false,
    ImportExpectedKind? expectedKind,
    int? prepared,
    int? monthsDone,
    int? monthsTotal,
    int? queueAhead,
    bool clearQueueAhead = false,
    int? received,
    int? committed,
    int? bytesReceived,
    int? bytesTotal,
    double? readFraction,
    bool clearReadFraction = false,
    double? indexFraction,
    int? newGames,
  }) {
    return ImportCounts(
      expected: clearExpected ? null : (expected ?? this.expected),
      expectedKind: clearExpected
          ? ImportExpectedKind.unknown
          : (expectedKind ?? this.expectedKind),
      prepared: prepared ?? this.prepared,
      monthsDone: monthsDone ?? this.monthsDone,
      monthsTotal: monthsTotal ?? this.monthsTotal,
      queueAhead: clearQueueAhead ? null : (queueAhead ?? this.queueAhead),
      received: received ?? this.received,
      committed: committed ?? this.committed,
      bytesReceived: bytesReceived ?? this.bytesReceived,
      bytesTotal: bytesTotal ?? this.bytesTotal,
      readFraction: clearReadFraction
          ? null
          : (readFraction ?? this.readFraction),
      indexFraction: indexFraction ?? this.indexFraction,
      newGames: newGames ?? this.newGames,
      extra: extra,
    );
  }

  static const _known = {
    'expected',
    'expectedKind',
    'prepared',
    'monthsDone',
    'monthsTotal',
    'queueAhead',
    'received',
    'committed',
    'bytesReceived',
    'bytesTotal',
    'readFraction',
    'indexFraction',
    'newGames',
  };

  Map<String, Object?> toJson() => {
    ...extra,
    'expected': expected,
    'expectedKind': expectedKind.name,
    'prepared': prepared,
    if (monthsDone != null) 'monthsDone': monthsDone,
    if (monthsTotal != null) 'monthsTotal': monthsTotal,
    if (queueAhead != null) 'queueAhead': queueAhead,
    'received': received,
    'committed': committed,
    'bytesReceived': bytesReceived,
    'bytesTotal': bytesTotal,
    if (readFraction != null) 'readFraction': readFraction,
    'indexFraction': indexFraction,
    'newGames': newGames,
  };

  factory ImportCounts.fromJson(Object? raw) {
    final map = _map(raw);
    return ImportCounts(
      expected: _int(map['expected']),
      expectedKind: _enumByName(
        ImportExpectedKind.values,
        map['expectedKind'],
        ImportExpectedKind.unknown,
      ),
      prepared: _int(map['prepared']),
      monthsDone: _int(map['monthsDone']),
      monthsTotal: _int(map['monthsTotal']),
      queueAhead: _int(map['queueAhead']),
      received: _int(map['received']) ?? 0,
      committed: _int(map['committed']) ?? 0,
      bytesReceived: _int(map['bytesReceived']) ?? 0,
      bytesTotal: _int(map['bytesTotal']),
      readFraction: _double(map['readFraction']),
      indexFraction: _double(map['indexFraction']),
      newGames: _int(map['newGames']),
      extra: {
        for (final entry in map.entries)
          if (!_known.contains(entry.key)) entry.key: entry.value,
      },
    );
  }
}

/// The per-source checkpoint (contract 4.1). Kept as the raw JSON map so
/// unknown fields survive; typed reads for what desktop uses.
///
/// Desktop v1 cursors: lichess, chesscom and chessever re-send the same
/// request (`sinceMs`, the newest game the library already holds) and the
/// server's checkpointed queue continues its own paging; `committed` is the
/// library's game count after the last commit. Dedupe by game fingerprint
/// makes a replayed batch a no-op.
class ImportCursor {
  const ImportCursor([this.fields = const {}]);

  final Map<String, Object?> fields;

  int? get sinceMs => _int(fields['sinceMs']);
  int get committed => _int(fields['committed']) ?? 0;

  /// Games read from the current body (before filtering), for skip-by-count
  /// on a resume against the same ETag (4.3).
  int get gamesConsumed => _int(fields['gamesConsumed']) ?? 0;
  String? get etag => fields['etag'] as String?;
  String? get snapshot => fields['snapshot'] as String?;
  String? get targetPath => fields['targetPath'] as String?;
  String? get stagingPath => fields['stagingPath'] as String?;

  /// PGN file: where the next unread game starts in the file (4.1).
  int get byteOffset => _int(fields['byteOffset']) ?? 0;
  int? get sizeBytes => _int(fields['sizeBytes']);

  /// Cursors only move forward: an older batch landing late never lowers a
  /// count.
  ImportCursor merged(Map<String, Object?> next) {
    final out = Map<String, Object?>.of(fields);
    for (final entry in next.entries) {
      final value = entry.value;
      if (value == null) continue;
      final current = out[entry.key];
      if ((entry.key == 'committed' || entry.key == 'gamesConsumed') &&
          current is num &&
          value is num) {
        out[entry.key] = math.max(current, value);
      } else {
        out[entry.key] = value;
      }
    }
    return ImportCursor(Map.unmodifiable(out));
  }

  Map<String, Object?> toJson() => Map.of(fields);
}

/// One source inside a job (contract 1, 2.4).
class ImportTask {
  const ImportTask({
    required this.id,
    required this.source,
    required this.accountKey,
    required this.label,
    this.scopeKey = '',
    this.phase = ImportPhase.queued,
    this.fetchStep,
    this.pauseReason,
    this.nextTryAtMs,
    this.attempts = 0,
    this.error,
    this.startedAtMs = 0,
    this.phaseStartedAtMs = 0,
    this.counts = const ImportCounts(),
    this.cursor = const ImportCursor(),
    this.reinstall = false,
    this.step = 0,
    this.extra = const {},
  });

  final String id;
  final ImportSource source;

  /// The workspace account operation key this task drives.
  final String accountKey;
  final String label;
  final String scopeKey;
  final ImportPhase phase;
  final ImportFetchStep? fetchStep;
  final ImportPauseReason? pauseReason;
  final int? nextTryAtMs;

  /// Transient failures in a row.
  final int attempts;
  final ImportTaskError? error;
  final int startedAtMs;
  final int phaseStartedAtMs;
  final ImportCounts counts;
  final ImportCursor cursor;

  /// Desktop: the run replaces the stored games (Reinstall).
  final bool reinstall;

  /// Desktop: the furthest step reached (contract 3.2: the track never moves
  /// backward between phases).
  final int step;
  final Map<String, Object?> extra;

  ImportTask copyWith({
    String? label,
    ImportPhase? phase,
    ImportFetchStep? fetchStep,
    bool clearFetchStep = false,
    ImportPauseReason? pauseReason,
    bool clearPauseReason = false,
    int? nextTryAtMs,
    bool clearNextTry = false,
    int? attempts,
    ImportTaskError? error,
    bool clearError = false,
    int? startedAtMs,
    int? phaseStartedAtMs,
    ImportCounts? counts,
    ImportCursor? cursor,
    bool? reinstall,
    int? step,
  }) {
    return ImportTask(
      id: id,
      source: source,
      accountKey: accountKey,
      label: label ?? this.label,
      scopeKey: scopeKey,
      phase: phase ?? this.phase,
      fetchStep: clearFetchStep ? null : (fetchStep ?? this.fetchStep),
      pauseReason: clearPauseReason ? null : (pauseReason ?? this.pauseReason),
      nextTryAtMs: clearNextTry ? null : (nextTryAtMs ?? this.nextTryAtMs),
      attempts: attempts ?? this.attempts,
      error: clearError ? null : (error ?? this.error),
      startedAtMs: startedAtMs ?? this.startedAtMs,
      phaseStartedAtMs: phaseStartedAtMs ?? this.phaseStartedAtMs,
      counts: counts ?? this.counts,
      cursor: cursor ?? this.cursor,
      reinstall: reinstall ?? this.reinstall,
      step: step ?? this.step,
      extra: extra,
    );
  }

  /// Moves to [next] when the transition is legal; stamps the phase start.
  ImportTask moved(ImportPhase next, int nowMs) {
    if (!canTransitionImportPhase(phase, next)) return this;
    if (next == phase) return this;
    return copyWith(phase: next, phaseStartedAtMs: nowMs);
  }

  static const _known = {
    'id',
    'source',
    'accountKey',
    'label',
    'scopeKey',
    'phase',
    'fetchStep',
    'pauseReason',
    'nextTryAtMs',
    'attempts',
    'error',
    'startedAtMs',
    'phaseStartedAtMs',
    'counts',
    'cursor',
    'reinstall',
    'step',
  };

  Map<String, Object?> toJson() => {
    ...extra,
    'id': id,
    'source': source.name,
    'accountKey': accountKey,
    'label': label,
    'scopeKey': scopeKey,
    'phase': phase.name,
    'fetchStep': fetchStep?.name,
    'pauseReason': pauseReason?.name,
    'nextTryAtMs': nextTryAtMs,
    'attempts': attempts,
    'error': error?.toJson(),
    'startedAtMs': startedAtMs,
    'phaseStartedAtMs': phaseStartedAtMs,
    'counts': counts.toJson(),
    'cursor': cursor.toJson(),
    if (reinstall) 'reinstall': true,
    'step': step,
  };

  static ImportTask? fromJson(Object? raw) {
    final map = _map(raw);
    final id = map['id'];
    final accountKey = map['accountKey'];
    if (id is! String || accountKey is! String) return null;
    final phaseName = map['phase'];
    final knownPhase = ImportPhase.values.any((p) => p.name == phaseName);
    return ImportTask(
      id: id,
      source: _enumByName(
        ImportSource.values,
        map['source'],
        ImportSource.pgnFile,
      ),
      accountKey: accountKey,
      label: (map['label'] as String?) ?? '',
      scopeKey: (map['scopeKey'] as String?) ?? '',
      // An unknown phase from a newer build reads as paused/retryWait.
      phase: knownPhase
          ? _enumByName(ImportPhase.values, phaseName, ImportPhase.paused)
          : ImportPhase.paused,
      fetchStep: map['fetchStep'] == null
          ? null
          : _enumByName(
              ImportFetchStep.values,
              map['fetchStep'],
              ImportFetchStep.serverPreparing,
            ),
      pauseReason: !knownPhase
          ? ImportPauseReason.retryWait
          : map['pauseReason'] == null
          ? null
          : _enumByName(
              ImportPauseReason.values,
              map['pauseReason'],
              ImportPauseReason.retryWait,
            ),
      nextTryAtMs: _int(map['nextTryAtMs']),
      attempts: _int(map['attempts']) ?? 0,
      error: ImportTaskError.fromJson(map['error']),
      startedAtMs: _int(map['startedAtMs']) ?? 0,
      phaseStartedAtMs: _int(map['phaseStartedAtMs']) ?? 0,
      counts: ImportCounts.fromJson(map['counts']),
      cursor: ImportCursor(Map.unmodifiable(_map(map['cursor']))),
      reinstall: map['reinstall'] == true,
      step: _int(map['step']) ?? 0,
      extra: {
        for (final entry in map.entries)
          if (!_known.contains(entry.key)) entry.key: entry.value,
      },
    );
  }
}

/// One thing the reader asked for, for one profile (contract 1, 2.4).
class ImportJob {
  const ImportJob({
    required this.id,
    this.kind = ImportJobKind.download,
    required this.profileId,
    required this.profileName,
    this.profileKind = ImportProfileKind.opponent,
    this.userVisible = true,
    this.wantsNotice = true,
    this.noticeSentAtMs,
    required this.createdAtMs,
    this.updatedAtMs = 0,
    this.finishedAtMs,
    this.tasks = const [],
    this.building = false,
    this.buildFraction,
    this.seen = false,
    this.extra = const {},
  });

  final String id;
  final ImportJobKind kind;

  /// Desktop: the player workspace id.
  final String profileId;
  final String profileName;
  final ImportProfileKind profileKind;
  final bool userVisible;
  final bool wantsNotice;
  final int? noticeSentAtMs;
  final int createdAtMs;
  final int updatedAtMs;
  final int? finishedAtMs;
  final List<ImportTask> tasks;

  /// The job's own Build step is running (desktop: the combined database;
  /// phone: the profile-scope tree). Not persisted: a build cut by a quit
  /// runs again.
  final bool building;
  final double? buildFraction;

  /// Desktop: the reader has opened the popover since the job finished.
  final bool seen;
  final Map<String, Object?> extra;

  ImportTask? task(String accountKey) {
    for (final task in tasks) {
      if (task.accountKey == accountKey) return task;
    }
    return null;
  }

  /// Derived, never stored (contract 2.3).
  ImportJobState get state {
    if (building) return ImportJobState.running;
    if (tasks.isEmpty) return ImportJobState.done;
    if (tasks.any((t) => t.phase.isRunning)) return ImportJobState.running;
    if (tasks.any((t) => t.phase == ImportPhase.paused)) {
      return ImportJobState.paused;
    }
    if (tasks.every((t) => t.phase == ImportPhase.done)) {
      return ImportJobState.done;
    }
    final anyDone = tasks.any((t) => t.phase == ImportPhase.done);
    final anyFailed = tasks.any((t) => t.phase == ImportPhase.failed);
    if (anyDone && anyFailed) return ImportJobState.partial;
    if (anyFailed) return ImportJobState.failed;
    if (anyDone) return ImportJobState.done;
    return ImportJobState.cancelled;
  }

  bool get isOpen =>
      state == ImportJobState.running || state == ImportJobState.paused;

  ImportJob copyWith({
    String? profileName,
    ImportProfileKind? profileKind,
    bool? wantsNotice,
    int? noticeSentAtMs,
    bool clearNoticeSent = false,
    int? updatedAtMs,
    int? finishedAtMs,
    bool clearFinishedAt = false,
    List<ImportTask>? tasks,
    bool? building,
    double? buildFraction,
    bool clearBuildFraction = false,
    bool? seen,
  }) {
    return ImportJob(
      id: id,
      kind: kind,
      profileId: profileId,
      profileName: profileName ?? this.profileName,
      profileKind: profileKind ?? this.profileKind,
      userVisible: userVisible,
      wantsNotice: wantsNotice ?? this.wantsNotice,
      noticeSentAtMs: clearNoticeSent
          ? null
          : (noticeSentAtMs ?? this.noticeSentAtMs),
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      finishedAtMs: clearFinishedAt
          ? null
          : (finishedAtMs ?? this.finishedAtMs),
      tasks: tasks ?? this.tasks,
      building: building ?? this.building,
      buildFraction: clearBuildFraction
          ? null
          : (buildFraction ?? this.buildFraction),
      seen: seen ?? this.seen,
      extra: extra,
    );
  }

  ImportJob withTask(ImportTask task) {
    var replaced = false;
    final next = <ImportTask>[
      for (final existing in tasks)
        if (existing.accountKey == task.accountKey)
          () {
            replaced = true;
            return task;
          }()
        else
          existing,
    ];
    if (!replaced) next.add(task);
    return copyWith(tasks: List.unmodifiable(next));
  }

  static const _known = {
    'id',
    'kind',
    'profileId',
    'profileName',
    'profileKind',
    'userVisible',
    'wantsNotice',
    'noticeSentAtMs',
    'createdAtMs',
    'updatedAtMs',
    'finishedAtMs',
    'tasks',
    'seen',
  };

  Map<String, Object?> toJson() => {
    ...extra,
    'id': id,
    'kind': kind.name,
    'profileId': profileId,
    'profileName': profileName,
    'profileKind': profileKind.name,
    'userVisible': userVisible,
    'wantsNotice': wantsNotice,
    'noticeSentAtMs': noticeSentAtMs,
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
    'finishedAtMs': finishedAtMs,
    'tasks': [for (final task in tasks) task.toJson()],
    if (seen) 'seen': true,
  };

  static ImportJob? fromJson(Object? raw) {
    final map = _map(raw);
    final id = map['id'];
    final profileId = map['profileId'];
    if (id is! String || profileId is! String) return null;
    final rawTasks = map['tasks'];
    return ImportJob(
      id: id,
      kind: _enumByName(
        ImportJobKind.values,
        map['kind'],
        ImportJobKind.download,
      ),
      profileId: profileId,
      profileName: (map['profileName'] as String?) ?? '',
      profileKind: _enumByName(
        ImportProfileKind.values,
        map['profileKind'],
        ImportProfileKind.opponent,
      ),
      userVisible: map['userVisible'] != false,
      wantsNotice: map['wantsNotice'] != false,
      noticeSentAtMs: _int(map['noticeSentAtMs']),
      createdAtMs: _int(map['createdAtMs']) ?? 0,
      updatedAtMs: _int(map['updatedAtMs']) ?? 0,
      finishedAtMs: _int(map['finishedAtMs']),
      tasks: List.unmodifiable([
        if (rawTasks is List)
          for (final entry in rawTasks)
            if (ImportTask.fromJson(entry) case final task?) task,
      ]),
      seen: map['seen'] == true,
      extra: {
        for (final entry in map.entries)
          if (!_known.contains(entry.key)) entry.key: entry.value,
      },
    );
  }

  /// Read back after the app stopped (contract 2.5): tasks that were working
  /// become paused with [reason] (`quit` on desktop, `appHidden` on the
  /// phone) and resume on their own; cursors are kept.
  ImportJob restoredAfterRestart(
    int nowMs, {
    ImportPauseReason reason = ImportPauseReason.quit,
  }) {
    return copyWith(
      building: false,
      clearBuildFraction: true,
      tasks: List.unmodifiable([
        for (final task in tasks)
          if (task.phase.isRunning)
            task.copyWith(
              phase: ImportPhase.paused,
              pauseReason: reason,
              clearNextTry: true,
              phaseStartedAtMs: nowMs,
            )
          else
            task,
      ]),
    );
  }
}

/// The persisted file (contract 2.4).
class ImportJobsFile {
  const ImportJobsFile({this.jobs = const [], this.cursors = const {}});

  static const int schema = 1;

  final List<ImportJob> jobs;
  final Map<String, Object?> cursors;

  Map<String, Object?> toJson() => {
    'schema': schema,
    'jobs': [for (final job in jobs) job.toJson()],
    'cursors': cursors,
  };

  /// A file from a newer schema is not read (it could mean anything); an
  /// unreadable file reads as empty.
  factory ImportJobsFile.fromJson(Object? raw) {
    final map = _map(raw);
    final schemaValue = _int(map['schema']);
    if (schemaValue != null && schemaValue > schema) {
      return const ImportJobsFile();
    }
    final rawJobs = map['jobs'];
    return ImportJobsFile(
      jobs: [
        if (rawJobs is List)
          for (final entry in rawJobs)
            if (ImportJob.fromJson(entry) case final job?) job,
      ],
      cursors: _map(map['cursors']),
    );
  }
}

/// Terminal jobs are kept this long, at most [kImportJobsMax] (contract 2.5).
const Duration kImportJobRetention = Duration(days: 7);
const int kImportJobsMax = 50;

/// After this many transient failures in a row a visible task fails with
/// `retriesExhausted` (contract 7.2).
const int kImportMaxAttempts = 6;

/// Backoff for a transient failure (contract 7.2). [attempts] counts the
/// failure just seen (1 = first). Visible tasks: 15 s, 1 min, then
/// 2 min × 4^(n-3), capped at 24 h, ±20% jitter, with [retryAfter] as a floor.
/// [jitter] is in [-1, 1]; null means none (tests).
Duration importRetryDelay(
  int attempts, {
  bool userVisible = true,
  Duration? retryAfter,
  double? jitter,
}) {
  const cap = Duration(hours: 24);
  final n = math.max(1, attempts);
  Duration base;
  if (userVisible && n == 1) {
    base = const Duration(seconds: 15);
  } else if (userVisible && n == 2) {
    base = const Duration(minutes: 1);
  } else {
    final exponent = userVisible ? n - 3 : n - 1;
    final minutes = 2 * math.pow(4, math.max(0, exponent));
    base = minutes >= cap.inMinutes ? cap : Duration(minutes: minutes.toInt());
  }
  var ms = base.inMilliseconds.toDouble();
  if (jitter != null) ms *= 1 + 0.2 * jitter.clamp(-1.0, 1.0);
  var delay = Duration(milliseconds: ms.round());
  if (delay > cap) delay = cap;
  if (retryAfter != null && retryAfter > delay) delay = retryAfter;
  return delay;
}

/// How a failure is handled (contract 7.1).
enum ImportFailureClass {
  offline,
  rateLimited,
  serverBusy,
  notFound,
  tooLarge,
  noSpace,
  unreadable,
  unknown;

  bool get transient =>
      this == offline || this == rateLimited || this == serverBusy;

  ImportErrorCode get errorCode => switch (this) {
    notFound => ImportErrorCode.notFound,
    tooLarge => ImportErrorCode.tooLarge,
    noSpace => ImportErrorCode.noSpace,
    unreadable => ImportErrorCode.unreadable,
    _ => ImportErrorCode.unknown,
  };
}

/// Sorts an error into the contract's classes from its text, so it works on
/// Dio errors, dart:io errors and the workspace's own friendly messages alike
/// (the browser build has no socket types).
ImportFailureClass classifyImportFailure(Object error) {
  final text = error.toString().toLowerCase();
  bool has(String needle) => text.contains(needle);
  if (has('larger than chessever currently supports') ||
      has('413') ||
      has('dataset_too_large')) {
    return ImportFailureClass.tooLarge;
  }
  if (has('no space left') ||
      has('enospc') ||
      has('disk full') ||
      has('not enough space') ||
      has('quotaexceeded')) {
    return ImportFailureClass.noSpace;
  }
  if (has('no playable entries') || has('no games we can read')) {
    return ImportFailureClass.unreadable;
  }
  if (has('429') ||
      has('too many requests') ||
      has('limiting downloads') ||
      has('rate limit')) {
    return ImportFailureClass.rateLimited;
  }
  if (has('socketexception') ||
      has('failed host lookup') ||
      has('network is unreachable') ||
      has('connection refused') ||
      has('connection reset') ||
      has('connection closed') ||
      has('connection error') ||
      has('connectionerror') ||
      has('xmlhttprequest error') ||
      has('internet connection')) {
    return ImportFailureClass.offline;
  }
  if (has('404') || has('not found') || has('does not exist')) {
    return ImportFailureClass.notFound;
  }
  if (has('try again shortly') ||
      has('took too long') ||
      has('timeout') ||
      has('timed out') ||
      has(' 502') ||
      has(' 503') ||
      has(' 504') ||
      has('status code of 5') ||
      has('could not load the shared')) {
    return ImportFailureClass.serverBusy;
  }
  return ImportFailureClass.unknown;
}

/// The steps a task is counted in (contract 3.2): online Collect,
/// Download, Build; PGN Read, Build; ChessEver Gather, Download, Build.
/// Saving is part of Download.
List<String> importStepNames(ImportSource source) => switch (source) {
  ImportSource.pgnFile => const ['Read', 'Build'],
  ImportSource.chessever => const ['Gather', 'Download', 'Build'],
  _ => const ['Collect', 'Download', 'Build'],
};

/// Zero-based current step, and whether it is complete. Collect and Gather
/// are `fetching` before headers; Download is `fetching/receiving` plus
/// `parsing`; Read is `parsing` of a file; Build is `indexing` and
/// `analysing` (on desktop, also the job's combined rebuild).
({int step, bool complete}) importTaskStep(
  ImportTask task, {
  bool building = false,
}) {
  final last = importStepNames(task.source).length - 1;
  final pgn = task.source == ImportSource.pgnFile;
  switch (task.phase) {
    case ImportPhase.done:
      return building
          ? (step: last, complete: false)
          : (step: last, complete: true);
    case ImportPhase.indexing:
    case ImportPhase.analysing:
      return (step: last, complete: false);
    case ImportPhase.parsing:
      return (step: pgn ? 0 : 1, complete: false);
    case ImportPhase.fetching:
      if (pgn) return (step: 0, complete: false);
      return task.fetchStep == ImportFetchStep.receiving
          ? (step: 1, complete: false)
          : (step: 0, complete: false);
    case ImportPhase.queued:
    case ImportPhase.paused:
    case ImportPhase.failed:
    case ImportPhase.cancelled:
      return (step: task.step.clamp(0, last), complete: false);
  }
}

/// The current step's real fraction, or null when the step has no known
/// total (contract 3.2). Body fractions are games read of `X-Game-Count`,
/// never games committed; web never fills by bytes.
double? importTaskStepFraction(
  ImportTask task, {
  bool building = false,
  double? buildFraction,
}) {
  final counts = task.counts;
  final exact = counts.expectedKind == ImportExpectedKind.exact;
  final expected = counts.expected ?? 0;
  double ratio(int done) => (done / expected).clamp(0.0, 1.0).toDouble();
  switch (task.phase) {
    case ImportPhase.fetching:
      final step = task.fetchStep;
      if (step == ImportFetchStep.serverPreparing ||
          step == ImportFetchStep.serverQueue) {
        if (counts.monthsDone != null && (counts.monthsTotal ?? 0) > 0) {
          return (counts.monthsDone! / counts.monthsTotal!)
              .clamp(0.0, 1.0)
              .toDouble();
        }
        if (exact && counts.prepared != null && expected > 0) {
          return ratio(counts.prepared!);
        }
        return null;
      }
      if (step == ImportFetchStep.receiving &&
          exact &&
          counts.received > 0 &&
          expected > 0) {
        return ratio(counts.received);
      }
      return null;
    case ImportPhase.parsing:
      if (task.source == ImportSource.pgnFile) return counts.readFraction;
      if (exact && expected > 0) return ratio(counts.received);
      return null;
    case ImportPhase.indexing:
    case ImportPhase.analysing:
      return counts.indexFraction ?? buildFraction;
    case ImportPhase.done:
      return building ? buildFraction : 1;
    case ImportPhase.queued:
    case ImportPhase.paused:
    case ImportPhase.failed:
    case ImportPhase.cancelled:
      return null;
  }
}
