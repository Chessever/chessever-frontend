// SHARED CORE TEST, byte for byte in both apps (hub folder
// `contracts/import-progress-core/test/`). It imports the core through the
// repo's own `core.dart`, which exports the four core files.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'core.dart';

ImportTask _task({
  ImportPhase phase = ImportPhase.fetching,
  ImportSource source = ImportSource.lichess,
  String key = 'account:lichess',
  ImportCounts counts = const ImportCounts(),
}) => ImportTask(
  id: 't_${source.name}',
  source: source,
  accountKey: key,
  label: 'DrNykterstein',
  phase: phase,
  counts: counts,
);

ImportJob _job(List<ImportTask> tasks, {bool building = false}) => ImportJob(
  id: 'j_1',
  profileId: 'p_1',
  profileName: 'Magnus Carlsen',
  createdAtMs: 1,
  tasks: tasks,
  building: building,
);

void main() {
  group('transitions (contract 2.3)', () {
    const legal = <(ImportPhase, ImportPhase)>[
      (ImportPhase.queued, ImportPhase.fetching),
      (ImportPhase.queued, ImportPhase.parsing),
      (ImportPhase.fetching, ImportPhase.fetching),
      (ImportPhase.fetching, ImportPhase.parsing),
      (ImportPhase.parsing, ImportPhase.indexing),
      (ImportPhase.indexing, ImportPhase.analysing),
      (ImportPhase.indexing, ImportPhase.done),
      (ImportPhase.analysing, ImportPhase.done),
      (ImportPhase.fetching, ImportPhase.paused),
      (ImportPhase.parsing, ImportPhase.paused),
      (ImportPhase.indexing, ImportPhase.paused),
      (ImportPhase.paused, ImportPhase.fetching),
      (ImportPhase.paused, ImportPhase.parsing),
      (ImportPhase.failed, ImportPhase.queued),
      (ImportPhase.cancelled, ImportPhase.queued),
    ];

    test('every legal transition succeeds', () {
      for (final (from, to) in legal) {
        expect(
          canTransitionImportPhase(from, to),
          isTrue,
          reason: '$from -> $to',
        );
      }
    });

    test('any open phase can fail or be cancelled; terminal ones cannot', () {
      for (final from in ImportPhase.values) {
        expect(
          canTransitionImportPhase(from, ImportPhase.failed),
          from.isOpen,
          reason: '$from -> failed',
        );
        expect(
          canTransitionImportPhase(from, ImportPhase.cancelled),
          from.isOpen,
          reason: '$from -> cancelled',
        );
      }
    });

    test('done is terminal and running phases never move backward', () {
      for (final to in ImportPhase.values) {
        expect(canTransitionImportPhase(ImportPhase.done, to), isFalse);
      }
      expect(
        canTransitionImportPhase(ImportPhase.parsing, ImportPhase.fetching),
        isFalse,
      );
      expect(
        canTransitionImportPhase(ImportPhase.indexing, ImportPhase.parsing),
        isFalse,
      );
      expect(
        canTransitionImportPhase(ImportPhase.done, ImportPhase.queued),
        isFalse,
      );
    });

    test('failed and cancelled reopen with the cursor kept', () {
      final stopped = _task(phase: ImportPhase.cancelled)
          .copyWith(cursor: const ImportCursor({'committed': 2340}));
      final reopened = stopped.moved(ImportPhase.queued, 10);
      expect(reopened.phase, ImportPhase.queued);
      expect(reopened.cursor.committed, 2340);
    });
  });

  group('derived job state (contract 2.3)', () {
    test('every mix', () {
      expect(_job([_task()]).state, ImportJobState.running);
      expect(
        _job([_task(phase: ImportPhase.paused)]).state,
        ImportJobState.paused,
      );
      expect(_job([_task(phase: ImportPhase.done)]).state, ImportJobState.done);
      expect(
        _job([
          _task(phase: ImportPhase.done),
          _task(phase: ImportPhase.failed, key: 'b'),
        ]).state,
        ImportJobState.partial,
      );
      expect(
        _job([_task(phase: ImportPhase.failed)]).state,
        ImportJobState.failed,
      );
      expect(
        _job([_task(phase: ImportPhase.cancelled)]).state,
        ImportJobState.cancelled,
      );
      expect(
        _job([_task(phase: ImportPhase.done)], building: true).state,
        ImportJobState.running,
      );
    });
  });

  group('JSON (contract 2.4)', () {
    test('round trip keeps unknown keys', () {
      final raw = {
        'schema': 1,
        'jobs': [
          {
            'id': 'j_3f9c',
            'kind': 'download',
            'profileId': 'p_1',
            'profileName': 'Magnus Carlsen',
            'profileKind': 'opponent',
            'userVisible': true,
            'wantsNotice': true,
            'noticeSentAtMs': null,
            'createdAtMs': 1765700000000,
            'updatedAtMs': 1765700420000,
            'finishedAtMs': null,
            'futureJobKey': 'kept',
            'tasks': [
              {
                'id': 't_lichess_drnykterstein',
                'source': 'lichess',
                'accountKey': 'lichess:drnykterstein',
                'label': 'DrNykterstein',
                'scopeKey': 'blitz,rapid|m2025-12|',
                'phase': 'fetching',
                'fetchStep': 'serverPreparing',
                'attempts': 0,
                'futureTaskKey': 7,
                'counts': {
                  'expected': null,
                  'expectedKind': 'unknown',
                  'prepared': 2340,
                  'received': 0,
                  'committed': 0,
                  'futureCount': 1,
                },
                'cursor': {'sinceMs': 5, 'etag': 'abc'},
              },
            ],
          },
        ],
        'cursors': {
          'lichess:drnykterstein|x': {'committed': 1},
        },
      };
      final file = ImportJobsFile.fromJson(jsonDecode(jsonEncode(raw)));
      final again = jsonDecode(jsonEncode(file.toJson())) as Map;
      final job = (again['jobs'] as List).single as Map;
      final task = (job['tasks'] as List).single as Map;
      expect(job['futureJobKey'], 'kept');
      expect(task['futureTaskKey'], 7);
      expect((task['counts'] as Map)['futureCount'], 1);
      expect((task['counts'] as Map)['prepared'], 2340);
      expect((task['cursor'] as Map)['etag'], 'abc');
      expect(again['cursors'], raw['cursors']);
      expect(again['schema'], 1);
    });

    test('an unknown phase reads as paused/retryWait', () {
      final task = ImportTask.fromJson({
        'id': 't',
        'accountKey': 'k',
        'source': 'lichess',
        'phase': 'teleporting',
      })!;
      expect(task.phase, ImportPhase.paused);
      expect(task.pauseReason, ImportPauseReason.retryWait);
    });

    test('a newer schema and a broken file read as empty', () {
      expect(
        ImportJobsFile.fromJson({
          'schema': 2,
          'jobs': [{}],
        }).jobs,
        isEmpty,
      );
      expect(ImportJobsFile.fromJson('garbage').jobs, isEmpty);
      expect(ImportJobsFile.fromJson(null).jobs, isEmpty);
    });

    test('after a restart running tasks are paused/quit, cursor kept', () {
      final job = _job([
        _task().copyWith(cursor: const ImportCursor({'committed': 12})),
        _task(phase: ImportPhase.done, key: 'b'),
      ]);
      final restored = job.restoredAfterRestart(99);
      expect(restored.tasks.first.phase, ImportPhase.paused);
      expect(restored.tasks.first.pauseReason, ImportPauseReason.quit);
      expect(restored.tasks.first.cursor.committed, 12);
      expect(restored.tasks.last.phase, ImportPhase.done);
    });
  });

  group('cursor', () {
    test('counts only move forward', () {
      const cursor = ImportCursor({'committed': 500, 'gamesConsumed': 900});
      final merged = cursor.merged({'committed': 300, 'gamesConsumed': 1200});
      expect(merged.committed, 500);
      expect(merged.gamesConsumed, 1200);
    });
  });

  group('backoff (contract 7.2)', () {
    test('visible schedule, cap, Retry-After floor and jitter bounds', () {
      expect(importRetryDelay(1), const Duration(seconds: 15));
      expect(importRetryDelay(2), const Duration(minutes: 1));
      expect(importRetryDelay(3), const Duration(minutes: 2));
      expect(importRetryDelay(4), const Duration(minutes: 8));
      expect(importRetryDelay(5), const Duration(minutes: 32));
      expect(importRetryDelay(30), const Duration(hours: 24));
      expect(
        importRetryDelay(1, retryAfter: const Duration(minutes: 3)),
        const Duration(minutes: 3),
      );
      expect(importRetryDelay(1, jitter: 1), const Duration(seconds: 18));
      expect(importRetryDelay(1, jitter: -1), const Duration(seconds: 12));
      expect(
        importRetryDelay(1, userVisible: false),
        const Duration(minutes: 2),
      );
    });
  });

  group('classification (contract 7.1)', () {
    test('signals map to classes', () {
      expect(
        classifyImportFailure('SocketException: Failed host lookup'),
        ImportFailureClass.offline,
      );
      expect(
        classifyImportFailure(
          'Lichess is limiting downloads right now. Please wait one minute and try again.',
        ),
        ImportFailureClass.rateLimited,
      );
      expect(
        classifyImportFailure(
          'ChessEver could not load the shared Lichess game cache. Please try again shortly.',
        ),
        ImportFailureClass.serverBusy,
      );
      expect(
        classifyImportFailure(
          'This player dataset is larger than ChessEver currently supports.',
        ),
        ImportFailureClass.tooLarge,
      );
      expect(
        classifyImportFailure('No playable entries were found.'),
        ImportFailureClass.unreadable,
      );
      expect(
        classifyImportFailure('Something odd'),
        ImportFailureClass.unknown,
      );
      expect(
        classifyImportFailure('Not enough space on this device to save it.'),
        ImportFailureClass.noSpace,
      );
      expect(ImportFailureClass.serverBusy.transient, isTrue);
      expect(ImportFailureClass.tooLarge.transient, isFalse);
    });
  });

  test('steps: Collect, Download, Build; saving is Download', () {
    expect(importStepNames(ImportSource.lichess), [
      'Collect',
      'Download',
      'Build',
    ]);
    expect(importStepNames(ImportSource.pgnFile), ['Read', 'Build']);
    expect(importStepNames(ImportSource.chessever), [
      'Gather',
      'Download',
      'Build',
    ]);
    final saving = _task(phase: ImportPhase.parsing);
    expect(importTaskStep(saving).step, 1, reason: 'saving is Download');
  });

  test('fractions are games read of the body count, never committed', () {
    final task = _task(
      phase: ImportPhase.parsing,
      counts: const ImportCounts(
        expected: 1000,
        expectedKind: ImportExpectedKind.exact,
        received: 1000,
        committed: 900,
      ),
    );
    expect(importTaskStepFraction(task), 1.0);
    final months = _task(
      counts: const ImportCounts(monthsDone: 6, monthsTotal: 24, prepared: 10),
    ).copyWith(fetchStep: ImportFetchStep.serverPreparing);
    expect(importTaskStepFraction(months), 0.25);
    final unknown = _task(counts: const ImportCounts(prepared: 10))
        .copyWith(fetchStep: ImportFetchStep.serverPreparing);
    expect(importTaskStepFraction(unknown), isNull);
  });
}
