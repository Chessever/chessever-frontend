import 'package:chessever2/screens/my_prep/widgets/import_progress.dart';
import 'package:chessever2/services/import_jobs/import_job_model.dart';
import 'package:chessever2/services/import_jobs/import_jobs_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _MemoryStore implements ImportJobStore {
  @override
  Future<Object?> read() async => null;

  @override
  Future<void> write(Map<String, Object?> json) async {}
}

class _FixedJobs extends ImportJobsNotifier {
  _FixedJobs(super.ref, List<ImportJob> jobs) {
    state = jobs;
  }
}

ImportTask _task(
  ImportPhase phase, {
  String label = 'DrNykterstein',
  ImportFetchStep? step,
  ImportCounts counts = const ImportCounts(),
}) => ImportTask(
  cursor: const ImportCursor({'firstDownload': true}),
  id: 't_$label',
  source: ImportSource.lichess,
  accountKey: 'lichess:$label',
  label: label,
  phase: phase,
  fetchStep: step,
  counts: counts,
);

ImportJob _job(
  List<ImportTask> tasks, {
  ImportProfileKind kind = ImportProfileKind.mine,
  bool building = false,
  double? buildFraction,
}) => ImportJob(
  id: 'j',
  kind: ImportJobKind.download,
  profileId: 'p',
  profileName: 'Magnus Carlsen',
  profileKind: kind,
  createdAtMs: DateTime.now().millisecondsSinceEpoch,
  updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  tasks: tasks,
  building: building,
  buildFraction: buildFraction,
);

Widget _app(
  Widget child, {
  List<ImportJob> jobs = const [],
  bool still = false,
  double width = 390,
}) => ProviderScope(
  overrides: [
    importJobStoreProvider.overrideWithValue(_MemoryStore()),
    importJobsProvider.overrideWith((ref) => _FixedJobs(ref, jobs)),
    importNotificationsGrantedProvider.overrideWith((ref) async => true),
  ],
  child: MediaQuery(
    data: MediaQueryData(size: Size(width, 800), disableAnimations: still),
    child: MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  ),
);

void main() {
  setUp(() => ResponsiveHelper.initFromSize(const Size(390, 844)));

  testWidgets('the step track fills determinately against a real total and '
      'travels only without one', (tester) async {
    final exact = _task(
      ImportPhase.fetching,
      step: ImportFetchStep.serverPreparing,
      counts: const ImportCounts(monthsDone: 6, monthsTotal: 24),
    );
    await tester.pumpWidget(_app(ImportStepTrack(task: exact)));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);

    final unknown = _task(
      ImportPhase.fetching,
      step: ImportFetchStep.serverPreparing,
    );
    await tester.pumpWidget(_app(ImportStepTrack(task: unknown)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);

    // Reduced motion: a still, muted piece, nothing moving.
    await tester.pumpWidget(_app(ImportStepTrack(task: unknown), still: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the profile panel shows every source with its line and '
      'step, readable at once', (tester) async {
    final job = _job([
      _task(
        ImportPhase.fetching,
        step: ImportFetchStep.serverPreparing,
        counts: const ImportCounts(prepared: 2340),
      ),
      _task(
        ImportPhase.done,
        label: 'hikaru',
        counts: const ImportCounts(committed: 12),
      ),
    ]);
    await tester.pumpWidget(
      _app(const ImportJobPanel(profileId: 'p'), jobs: [job], still: true),
    );
    await tester.pump();
    expect(find.text('Your games'), findsOneWidget);
    expect(find.text('Lichess · DrNykterstein'), findsOneWidget);
    expect(
      find.text('Collecting games from Lichess · 2,340 so far'),
      findsOneWidget,
    );
    expect(find.text('Step 1 of 3'), findsOneWidget);
    expect(find.text('Step 3 of 3'), findsOneWidget);
    expect(find.text('12 games ready'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
  });

  testWidgets('the strip shows a running job and opens the Downloads sheet', (
    tester,
  ) async {
    final job = _job(
      [_task(ImportPhase.done, counts: const ImportCounts(committed: 50))],
      building: true,
      buildFraction: 0.4,
    );
    await tester.pumpWidget(
      _app(const ImportActivityStrip(), jobs: [job], still: true),
    );
    await tester.pump();
    expect(find.text('Your games'), findsOneWidget);
    expect(find.text('Building the opening tree · 40%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('import_activity_strip')));
    await tester.pumpAndSettle();
    expect(find.text('Downloads'), findsOneWidget);
  });

  testWidgets('nothing running: no strip at all', (tester) async {
    await tester.pumpWidget(_app(const ImportActivityStrip()));
    await tester.pump();
    expect(find.byKey(const ValueKey('import_activity_strip')), findsNothing);
  });

  testWidgets('320 px with a 30-character username does not overflow', (
    tester,
  ) async {
    final job = _job([
      _task(
        ImportPhase.fetching,
        label: 'a_very_long_lichess_username_x',
        step: ImportFetchStep.serverPreparing,
        counts: const ImportCounts(
          prepared: 123456,
          monthsDone: 14,
          monthsTotal: 24,
        ),
      ),
    ], kind: ImportProfileKind.opponent);
    await tester.pumpWidget(
      _app(
        const Column(
          children: [
            ImportJobPanel(profileId: 'p'),
            ImportActivityStrip(),
          ],
        ),
        jobs: [job],
        width: 320,
        still: true,
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
