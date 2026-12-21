import 'package:chessever2/screens/my_space/providers/repertoire_premium_gate.dart';
import 'package:flutter_test/flutter_test.dart';

/// The rules behind a free reader's preview of an opening feed: which games
/// it shows, and when scrolling on past them opens the paywall.
void main() {
  group('repertoirePreview', () {
    List<int> range(int n) => [for (var i = 0; i < n; i++) i];

    test('keeps the first games, Live first leading', () {
      final preview = repertoirePreview(
        lead: range(3),
        rest: [for (var i = 10; i < 40; i++) i],
        cap: 20,
      );
      expect(preview.lead, [0, 1, 2]);
      expect(preview.rest, [for (var i = 10; i < 27; i++) i]);
      expect(preview.hidden, isTrue);
    });

    test('a list within the cap is whole and hides nothing', () {
      final preview = repertoirePreview(
        lead: <int>[],
        rest: range(20),
        cap: 20,
      );
      expect(preview.rest, range(20));
      expect(preview.hidden, isFalse);
    });

    test('more Live games than the cap leave no room for the rest', () {
      final preview = repertoirePreview(lead: range(25), rest: [99], cap: 20);
      expect(preview.lead, range(20));
      expect(preview.rest, isEmpty);
      expect(preview.hidden, isTrue);
    });
  });

  group('RepertoireFeedScrollGate', () {
    late DateTime now;
    late RepertoireFeedScrollGate gate;
    setUp(() {
      now = DateTime(2026, 12, 20, 12);
      gate = RepertoireFeedScrollGate(clock: () => now);
    });

    test('opens once at the end, never on every frame', () {
      expect(gate.shouldOpen(extentAfter: 600, delta: 40), isFalse);
      expect(gate.shouldOpen(extentAfter: 100, delta: 40), isFalse);
      expect(gate.shouldOpen(extentAfter: 10, delta: 40), isTrue);
      expect(gate.isOpen, isTrue);
      // Further frames of the same push, open or closed: nothing more.
      expect(gate.shouldOpen(extentAfter: 0, delta: 40), isFalse);
      gate.closed();
      expect(gate.shouldOpen(extentAfter: 0, delta: 40), isFalse);
      expect(gate.shouldOpen(extentAfter: 0, delta: 12), isFalse);
    });

    test('scrolling up toward the games never opens it', () {
      expect(gate.shouldOpen(extentAfter: 0, delta: -30), isFalse);
      expect(gate.shouldOpen(extentAfter: 0, delta: 0), isFalse);
      expect(gate.shouldOpen(extentAfter: 0, delta: 5), isTrue);
    });

    test('scrolling back up re-arms it', () {
      expect(gate.shouldOpen(extentAfter: 0, delta: 5), isTrue);
      gate.closed();
      expect(gate.shouldOpen(extentAfter: 200, delta: -50), isFalse);
      expect(gate.shouldOpen(extentAfter: 0, delta: 5), isFalse);
      expect(gate.shouldOpen(extentAfter: 400, delta: -50), isFalse);
      expect(gate.shouldOpen(extentAfter: 0, delta: 5), isTrue);
    });

    test('a new drag after the cooldown re-arms it, one before does not', () {
      expect(gate.shouldOpen(extentAfter: 0, delta: 5), isTrue);
      gate.closed();
      now = now.add(const Duration(milliseconds: 400));
      gate.dragStarted();
      expect(gate.shouldOpen(extentAfter: 0, delta: 5), isFalse);
      now = now.add(const Duration(seconds: 1));
      gate.dragStarted();
      expect(gate.shouldOpen(extentAfter: 0, delta: 5), isTrue);
    });

    test('a drag while the paywall is open changes nothing', () {
      expect(gate.shouldOpen(extentAfter: 0, delta: 5), isTrue);
      now = now.add(const Duration(seconds: 5));
      gate.dragStarted();
      expect(gate.shouldOpen(extentAfter: 0, delta: 5), isFalse);
    });
  });
}
