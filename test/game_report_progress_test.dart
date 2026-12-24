import 'package:flutter_test/flutter_test.dart';

import 'package:chessever2/screens/chessboard/game_review/game_report_progress.dart';

void main() {
  test('advances between sparse callbacks without reaching completion', () {
    var now = DateTime(2026, 1, 1);
    final simulator = GameReportProgressSimulator(now: () => now);

    simulator.start(plies: 90);
    final first = simulator.observe(0.2);
    now = now.add(const Duration(seconds: 30));
    final second = simulator.tick();

    expect(second, greaterThan(first));
    expect(simulator.observe(1), lessThan(1));
  });

  test('an unstarted simulator passes local progress straight through', () {
    // The engine passes call back per analysed position, which is already an
    // honest bar — a time curve there would overstate real work.
    final simulator = GameReportProgressSimulator(
      now: () => DateTime(2026, 1, 1),
    );

    expect(simulator.observe(0.25), 0.25);
    expect(simulator.observe(0.5), 0.5);
    expect(simulator.tick(), 0.5);
    // Completion still belongs to the finished report.
    expect(simulator.observe(1), lessThan(1));
  });

  test('reset disarms the curve for the pass that follows', () {
    var now = DateTime(2026, 1, 1);
    final simulator = GameReportProgressSimulator(now: () => now);

    simulator.start(plies: 90);
    now = now.add(const Duration(seconds: 45));
    expect(simulator.tick(), greaterThan(0.1));

    simulator.reset();
    now = now.add(const Duration(seconds: 45));
    // Nothing of the abandoned curve leaks into the local passes; the
    // controller maps them onto what was left of the bar.
    expect(simulator.tick(), 0);
    expect(simulator.observe(0.05), 0.05);
  });

  test('never moves backwards when a remote callback regresses', () {
    final simulator = GameReportProgressSimulator(
      now: () => DateTime(2026, 1, 1),
    );

    simulator.start(plies: 90);
    final reported = simulator.observe(0.8);
    final regressed = simulator.observe(0.1);

    expect(regressed, greaterThanOrEqualTo(reported));
    expect(regressed, lessThan(1));
  });

  test('a report is paced for today\'s times and a long one keeps moving', () {
    var now = DateTime(2026, 1, 1);
    final simulator = GameReportProgressSimulator(now: () => now);
    simulator.start(plies: 94); // 47 moves
    final shown = <int, double>{};
    var last = 0.0;
    for (var tick = 1; tick <= 4 * 300; tick++) {
      now = now.add(const Duration(milliseconds: 250));
      final value = simulator.tick();
      expect(value, greaterThan(last), reason: 'tick $tick');
      last = value;
      if (tick % 4 == 0) shown[tick ~/ 4] = value;
    }
    expect(shown[3], inInclusiveRange(0.15, 0.35));
    expect(shown[8], inInclusiveRange(0.45, 0.65));
    expect(shown[20], inInclusiveRange(0.85, 0.95));
    expect(shown[300], lessThan(0.97));
  });

  test('a server fraction ahead of the curve does not make the bar wait', () {
    var now = DateTime(2026, 1, 1);
    final simulator = GameReportProgressSimulator(now: () => now);
    simulator.start(plies: 94);
    for (var i = 0; i < 20; i++) {
      simulator.observe(0.7);
    }
    final reached = simulator.observe(0.7);
    expect(reached, closeTo(0.7, 0.01));
    now = now.add(const Duration(seconds: 1));
    expect(simulator.observe(0.7), greaterThan(reached));
  });
}
