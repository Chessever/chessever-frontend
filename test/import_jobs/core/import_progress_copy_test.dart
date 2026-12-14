// SHARED CORE TEST, byte for byte in both apps (hub folder
// `contracts/import-progress-core/test/`). It imports the core through the
// repo's own `core.dart`, which exports the four core files.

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
  test('the server step says you can leave after 60 s', () {
    final task = _task().copyWith(
      fetchStep: ImportFetchStep.serverPreparing,
      phaseStartedAtMs: 1000,
    );
    expect(importTaskSecondLine(task, nowMs: 30000), isNull);
    expect(
      importTaskSecondLine(task, nowMs: 62000),
      'This runs on our server. You can leave, it keeps going.',
    );
    expect(
      importTaskLine(
        _task(phase: ImportPhase.failed).copyWith(
          error: const ImportTaskError(
            code: ImportErrorCode.needsPremium,
            message: 'x',
          ),
        ),
        nowMs: 0,
      ),
      'Downloading games needs Premium',
    );
  });

  group('copy (contract 3.5)', () {
    test('golden lines', () {
      const now = 100000;
      expect(
        importTaskLine(
          _task(counts: const ImportCounts(prepared: 2340))
              .copyWith(fetchStep: ImportFetchStep.serverPreparing),
          nowMs: now,
        ),
        'Collecting games from Lichess · 2,340 so far',
      );
      expect(
        importTaskLine(
          _task(
            counts: const ImportCounts(
              prepared: 2340,
              expected: 5120,
              expectedKind: ImportExpectedKind.exact,
            ),
          ).copyWith(fetchStep: ImportFetchStep.serverPreparing),
          nowMs: now,
          eta: const Duration(minutes: 3),
        ),
        'Collecting games from Lichess · 2,340 of 5,120 · about 3 min left',
      );
      expect(
        importTaskLine(
          _task(
            counts: const ImportCounts(
              prepared: 2340,
              expected: 5120,
              expectedKind: ImportExpectedKind.about,
            ),
          ).copyWith(fetchStep: ImportFetchStep.serverPreparing),
          nowMs: now,
        ),
        'Collecting games from Lichess · 2,340 so far',
        reason: '"of" only with an exact total',
      );
      expect(
        importTaskLine(
          _task(
            source: ImportSource.chessever,
            counts: const ImportCounts(
              expected: 5100,
              expectedKind: ImportExpectedKind.about,
            ),
          ).copyWith(
            fetchStep: ImportFetchStep.gathering,
            phaseStartedAtMs: now - 40000,
          ),
          nowMs: now,
        ),
        'Gathering about 5,100 games on our server · 40 s',
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.paused).copyWith(
            pauseReason: ImportPauseReason.rateLimited,
            nextTryAtMs: now + 45000,
          ),
          nowMs: now,
        ),
        'Lichess asked us to slow down · trying again in 0:45',
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.paused).copyWith(
            pauseReason: ImportPauseReason.retryWait,
            nextTryAtMs: now + 90000,
            attempts: 2,
          ),
          nowMs: now,
        ),
        "Couldn't reach Lichess · trying again in 1:30 · try 2 of 6",
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.paused)
              .copyWith(pauseReason: ImportPauseReason.offline),
          nowMs: now,
        ),
        'Paused · no connection. Continues when you are back online.',
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.paused)
              .copyWith(pauseReason: ImportPauseReason.quit),
          nowMs: now,
        ),
        'Continuing where it stopped',
      );
      expect(
        importTaskLine(
          _task(phase: ImportPhase.cancelled)
              .copyWith(cursor: const ImportCursor({'committed': 2340})),
          nowMs: now,
        ),
        'Stopped · 2,340 games kept',
      );
      expect(
        importTaskLine(
          _task(
            phase: ImportPhase.done,
            counts: const ImportCounts(committed: 5120, newGames: 5120),
          ).copyWith(cursor: const ImportCursor({'firstDownload': true})),
          nowMs: now,
        ),
        '5,120 games ready',
      );
      expect(
        importTaskLine(
          _task(
            phase: ImportPhase.done,
            counts: const ImportCounts(committed: 5132, newGames: 12),
          ),
          nowMs: now,
        ),
        '12 new games',
      );
      expect(
        importTaskLine(
          _task(
            phase: ImportPhase.done,
            counts: const ImportCounts(committed: 5132, newGames: 0),
          ),
          nowMs: now,
        ),
        'No new games',
      );
      expect(
        importTaskLine(
          _task(
            source: ImportSource.pgnFile,
            phase: ImportPhase.parsing,
            counts: const ImportCounts(readFraction: 0.416),
          ).copyWith(label: 'games.pgn'),
          nowMs: now,
        ),
        'Reading games.pgn · 41%',
      );
    });

    test('titles, countdowns and thousands separators', () {
      expect(importCount(1234567), '1,234,567');
      expect(importCount(999), '999');
      expect(importCountdown(const Duration(seconds: 45)), 'in 0:45');
      expect(importCountdown(const Duration(minutes: 32)), 'in 32 min');
      expect(importCountdown(const Duration(hours: 2)), 'in about 2 h');
      expect(importTaskTitle(_task()), 'Lichess · DrNykterstein');
      expect(importJobTitle(_job([_task()])), "Magnus Carlsen's games");
      expect(importEtaText(const Duration(seconds: 40)), 'about 40 sec left');
      expect(importEtaText(const Duration(minutes: 61)), 'about 1 hour left');
    });

    test('job lines', () {
      const now = 1000;
      final ready = _task(
        phase: ImportPhase.done,
        counts: const ImportCounts(committed: 9012),
      );
      expect(importJobLine(_job([ready]), nowMs: now), 'Ready · 9,012 games');
      expect(
        importJobLine(
          _job([
            ready,
            _task(
              phase: ImportPhase.failed,
              source: ImportSource.chesscom,
              key: 'c',
            ),
          ]),
          nowMs: now,
        ),
        "1 of 2 sources ready · Chess.com didn't finish",
      );
      expect(
        importJobLine(_job([ready], building: true), nowMs: now),
        'Combining sources',
      );
    });

    test('no string contains an em or en dash', () {
      const now = 5000;
      final lines = <String>[];
      for (final phase in ImportPhase.values) {
        for (final reason in [null, ...ImportPauseReason.values]) {
          for (final code in [null, ...ImportErrorCode.values]) {
            final task = _task(phase: phase).copyWith(
              pauseReason: reason,
              nextTryAtMs: now + 1000,
              error: code == null
                  ? null
                  : ImportTaskError(code: code, message: 'x'),
            );
            lines.add(importTaskLine(task, nowMs: now));
          }
        }
      }
      for (final state in ImportJobState.values) {
        final job = _job([
          _task(
            phase: switch (state) {
              ImportJobState.running => ImportPhase.fetching,
              ImportJobState.paused => ImportPhase.paused,
              ImportJobState.failed => ImportPhase.failed,
              ImportJobState.cancelled => ImportPhase.cancelled,
              _ => ImportPhase.done,
            },
          ),
        ]);
        lines
          ..add(importJobLine(job, nowMs: now))
          ..add(importToastText(job))
          ..add(importNoticeText(job, nowMs: now).title)
          ..add(importNoticeText(job, nowMs: now).body);
      }
      for (final line in lines) {
        expect(line.contains('—'), isFalse, reason: line);
        expect(line.contains('–'), isFalse, reason: line);
      }
    });
  });
  test('per-app wording is a parameter', () {
    final job = _job([
      _task(
        phase: ImportPhase.done,
        counts: const ImportCounts(committed: 5120, newGames: 5120),
      ),
    ]);
    expect(
      importNoticeText(job, nowMs: 0).body,
      '5,120 games from Lichess are on this computer.',
    );
    expect(
      importNoticeText(job, nowMs: 0, device: kImportDevicePhone).body,
      '5,120 games from Lichess are on this phone.',
    );
    expect(
      importTaskLine(
        _task(phase: ImportPhase.indexing),
        nowMs: 0,
        buildLine: kImportBuildLinePhone,
        buildFraction: 0.62,
      ),
      'Building the opening tree · 62%',
    );
  });

  test('before-download preview (contract 13)', () {
    expect(
      importPreviewHeadline(1842, estimate: true, sinceYear: 2009),
      'About 1,842 games available · since 2009',
    );
    expect(importPreviewHeadline(912, estimate: false), '912 games available');
    expect(importPreviewHeadline(0, estimate: true), isNull);
    expect(
      importPreviewBreakdown([
        ('Rapid', 389),
        ('Blitz', 1041),
        ('Classical', 412),
      ]),
      'Blitz 1,041 · Classical 412 · Rapid 389',
    );
    expect(importPreviewPeak(3400, 'Bullet'), 'Peak 3400 in bullet');
    expect(importPreviewPeakRating(2851), 'Peak rating 2851');
    expect(
      importPreviewOpenings([('Ruy Lopez', 180), ('Sicilian Defense', 120)]),
      'Most played: Ruy Lopez 180 · Sicilian Defense 120',
    );
    expect(importPreviewStat(1842, estimate: true), '~1,842');
    expect(
      importKnownAccountLine('Lichess', '@DrNykterstein', games: 12000),
      'Lichess · @DrNykterstein · ~12,000 games',
    );
    expect(
      importKnownAccountLine('Chess.com', 'Hikaru'),
      'Chess.com · @Hikaru',
    );
  });

  test('the job line passes the app Build wording down', () {
    final job = _job([_task(phase: ImportPhase.indexing)]);
    expect(
      importJobLine(job, nowMs: 0, buildLine: kImportBuildLinePhone),
      'Building the opening tree',
    );
  });

  test('a first download that found nothing is not "No new games"', () {
    final empty = _task(
      phase: ImportPhase.done,
      counts: const ImportCounts(committed: 0, newGames: 0),
    ).copyWith(cursor: const ImportCursor({'firstDownload': true}));
    expect(importTaskLine(empty, nowMs: 0), 'No games matched');
    expect(importJobLine(_job([empty]), nowMs: 0), 'No games matched');
    expect(
      importNoticeText(_job([empty]), nowMs: 0).body,
      'No games matched your download options.',
    );
    final refresh = _task(
      phase: ImportPhase.done,
      counts: const ImportCounts(committed: 40, newGames: 0),
    );
    expect(importTaskLine(refresh, nowMs: 0), 'No new games');
  });
}
