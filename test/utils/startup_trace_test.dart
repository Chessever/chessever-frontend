import 'package:chessever2/utils/startup_trace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> lines;

  setUp(() {
    lines = <String>[];
    StartupTrace.debugReset(sink: lines.add);
  });

  tearDown(() => StartupTrace.debugReset());

  test('each phase prints once, with its time since start', () {
    StartupTrace.start();
    StartupTrace.mark('main');
    StartupTrace.mark('supabase:done');
    StartupTrace.mark('main');

    expect(lines, hasLength(2));
    expect(lines[0], matches(RegExp(r'^\[startup \+\d+ms\] main$')));
    expect(lines[1], matches(RegExp(r'^\[startup \+\d+ms\] supabase:done$')));
    expect(StartupTrace.marks.keys, ['main', 'supabase:done']);
  });

  test('times only grow', () async {
    StartupTrace.start();
    StartupTrace.mark('a');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    StartupTrace.mark('b');
    expect(
      StartupTrace.marks['b']!,
      greaterThanOrEqualTo(StartupTrace.marks['a']!),
    );
  });

  test(
    'reached completes when the phase is marked, or at once after',
    () async {
      var done = false;
      final wait = StartupTrace.reached(
        'today:published',
      ).then((_) => done = true);
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);
      StartupTrace.mark('today:published');
      await wait;
      expect(done, isTrue);
      await StartupTrace.reached('today:published');
    },
  );
}
